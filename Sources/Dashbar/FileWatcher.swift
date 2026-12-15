import Foundation
import CoreServices

/// Calls `onChange` (on `queue`) when anything under the watched folders changes, with FSEvents
/// coalescing bursts into one callback per `latency` seconds. Missing folders are skipped,
/// and `restart()` picks them up once they exist (e.g. Codex installed later).
///
/// Each callback says which paths changed (file-level events), so a caller can hand each change to the one reader that
/// owns its folder. When FSEvents can't say exactly what changed (events dropped, a folder moved or removed), the
/// change is marked `needsFullScan`.
final class FileWatcher {
    /// What changed in one callback.
    struct Change: Equatable {
        /// Changed files and folders, as FSEvents reports them (real paths: symbolic links in the watched path resolved).
        var paths: [String] = []
        /// FSEvents lost track (events dropped, a folder renamed or removed, a watched folder itself changed):
        /// whoever reads these folders should look at all of them.
        var needsFullScan = false

        /// One event's flags: whether they mean the exact paths can't be trusted.
        static func needsFullScan(flags: FSEventStreamEventFlags) -> Bool {
            let lost = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagUserDropped
                | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagRootChanged | kFSEventStreamEventFlagEventIdsWrapped)
            if flags & lost != 0 { return true }
            // A folder moved or removed takes the files inside with it, and FSEvents reports only the folder.
            let isDir = flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemIsDir) != 0
            let gone = flags & FSEventStreamEventFlags(kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemRemoved) != 0
            return isDir && gone
        }
    }

    private let paths: [String]
    private let latency: CFTimeInterval
    private let queue: DispatchQueue
    private let onChange: (Change) -> Void
    private var stream: FSEventStreamRef?
    private(set) var watching: [String] = []

    init(paths: [String], latency: CFTimeInterval = 1.5, queue: DispatchQueue, onChange: @escaping () -> Void) {
        self.paths = paths
        self.latency = latency
        self.queue = queue
        self.onChange = { _ in onChange() }
        start()
    }

    init(paths: [String], latency: CFTimeInterval = 1.5, queue: DispatchQueue, onChanges: @escaping (Change) -> Void) {
        self.paths = paths
        self.latency = latency
        self.queue = queue
        self.onChange = onChanges
        start()
    }

    deinit { stop() }

    func restart() {
        let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
        guard existing != watching else { return }
        stop()
        start()
    }

    private func start() {
        let existing = paths.filter { FileManager.default.fileExists(atPath: $0) }
        guard !existing.isEmpty else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, eventFlags, _ in
            guard let info else { return }
            var change = Change()
            // `UseCFTypes`: the paths arrive as a CFArray of CFStrings.
            let list = unsafeBitCast(eventPaths, to: NSArray.self)
            for i in 0..<count {
                if let path = list[i] as? String { change.paths.append(path) }
                if Change.needsFullScan(flags: eventFlags[i]) { change.needsFullScan = true }
            }
            Unmanaged<FileWatcher>.fromOpaque(info).takeUnretainedValue().onChange(change)
        }
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
        guard let s = FSEventStreamCreate(nil, callback, &context, existing as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency,
                                          FSEventStreamCreateFlags(flags)) else { return }
        FSEventStreamSetDispatchQueue(s, queue)
        FSEventStreamStart(s)
        stream = s
        watching = existing
    }

    private func stop() {
        guard let s = stream else { return }
        FSEventStreamStop(s)
        FSEventStreamInvalidate(s)
        FSEventStreamRelease(s)
        stream = nil
        watching = []
    }
}

// MARK: - Which usage reader a change belongs to

/// A batch of usage work: everything (`full`), or only the files that changed, each given to the reader of its folder.
struct UsageRequest: Equatable {
    /// Walk every folder of every tool: the first scan, the minute's safety pass, or a change FSEvents lost track of.
    var full = false
    /// Changed transcripts per Claude Code account, keyed by the account's projects folder, spelled as that folder is.
    var claude: [String: Set<String>] = [:]
    /// Changed rollouts per Codex account, keyed by the account's sessions folder.
    var codex: [String: Set<String>] = [:]
    /// Gemini CLI's logs or the Antigravity CLI's bridge changed.
    var google = false
    /// GitHub Copilot's session folders or its bridge changed.
    var copilot = false
    /// OpenCode's plugin wrote a state: its database has likely changed too.
    var opencode = false

    static let everything = UsageRequest(full: true)

    /// Nothing for any usage reader to do.
    var isEmpty: Bool { !full && claude.isEmpty && codex.isEmpty && !google && !copilot && !opencode }

    func merged(with o: UsageRequest) -> UsageRequest {
        UsageRequest(full: full || o.full, claude: claude.merging(o.claude) { $0.union($1) },
                     codex: codex.merging(o.codex) { $0.union($1) }, google: google || o.google, copilot: copilot || o.copilot,
                     opencode: opencode || o.opencode)
    }
}

/// Which reader owns each watched folder, and so which scan a changed path needs. Pure: tests drive it with plain paths.
struct UsageRoutes: Equatable {
    enum Owner: Equatable {
        /// A Claude Code account's projects folder (its transcripts), by that folder's path.
        case claude(String)
        /// A Codex account's sessions folder (its rollouts), by that folder's path.
        case codex(String)
        case google
        case copilot
        case opencode
        /// Watched for live sessions only (session files, hook states): no usage is read from it.
        case liveOnly
    }

    struct Root: Equatable {
        /// The folder as Dashbar names it (what the scanners use as their root, and their saved offsets start with).
        let path: String
        /// The same folder with symbolic links resolved: how FSEvents reports paths inside it.
        let real: String
        let owner: Owner

        init(path: String, real: String? = nil, owner: Owner) {
            self.path = Self.trimmed(path)
            self.real = Self.trimmed(real ?? path)
            self.owner = owner
        }

        static func trimmed(_ p: String) -> String { p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p }
    }

    var roots: [Root] = []

    /// `realPath` resolves symbolic links; replaced by tests.
    static func make(_ folders: [(path: String, owner: Owner)], realPath: (String) -> String = UsageRoutes.realPath) -> UsageRoutes {
        UsageRoutes(roots: folders.map { Root(path: $0.path, real: realPath($0.path), owner: $0.owner) })
    }

    static func realPath(_ path: String) -> String {
        guard let p = Darwin.realpath(path, nil) else { return path }
        defer { free(p) }
        return String(cString: p)
    }

    /// The usage work a change needs. A path inside a Claude Code or Codex folder goes to that account's scanner as a
    /// file (only `.jsonl` files hold usage, and none under a hidden folder, as a full walk skips those too); a path in
    /// Google's, Copilot's or OpenCode's folders asks for that tool's scan (each reads its own folders); a change to a
    /// Claude Code or Codex folder itself (made, moved, replaced), or one FSEvents lost track of, asks for everything.
    func route(_ change: FileWatcher.Change) -> UsageRequest {
        if change.needsFullScan { return .everything }
        var out = UsageRequest()
        for path in change.paths {
            guard let (root, relative) = locate(path) else { continue }
            switch root.owner {
            case .claude where relative.isEmpty, .codex where relative.isEmpty: return .everything
            case .claude(let key):
                guard Self.holdsUsage(relative) else { continue }
                out.claude[key, default: []].insert(root.path + "/" + relative)
            case .codex(let key):
                guard Self.holdsUsage(relative) else { continue }
                out.codex[key, default: []].insert(root.path + "/" + relative)
            case .google: out.google = true
            case .copilot: out.copilot = true
            case .opencode: out.opencode = true
            case .liveOnly: break
            }
        }
        return out
    }

    /// The watched folder a path is in (the deepest, when one is inside another) and the rest of the path below it.
    func locate(_ path: String) -> (Root, String)? {
        let path = Root.trimmed(path)
        var best: (root: Root, relative: String, depth: Int)?
        for root in roots {
            for prefix in Set([root.path, root.real]) {
                let relative: String
                if path == prefix { relative = "" }
                else if path.hasPrefix(prefix + "/") { relative = String(path.dropFirst(prefix.count + 1)) }
                else { continue }
                if best == nil || prefix.count > best!.depth { best = (root, relative, prefix.count) }
            }
        }
        return best.map { ($0.root, $0.relative) }
    }

    /// A transcript or rollout a full walk would read: a `.jsonl` file with no hidden component below the root.
    static func holdsUsage(_ relative: String) -> Bool {
        relative.hasSuffix(".jsonl") && !relative.split(separator: "/").contains { $0.hasPrefix(".") }
    }
}
