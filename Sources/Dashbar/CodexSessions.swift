import Foundation
import Darwin

// MARK: - Live Codex sessions

/// Codex's live sessions, from the logs Dashbar already reads for usage. Checked against openai/codex's source
/// (27 Nov 2026):
///
/// - A session is live while a `codex` process holds its `sessions/**/rollout-*.jsonl` open (`codex-rs/rollout`'s
///   writer keeps the file for as long as the thread is loaded). One app server (VS Code, T3 Code, the Codex app) holds
///   one per thread. Dashbar only lists the process's open files: it never opens or locks Codex's `thread-writer-locks`,
///   which could make Codex think another process is writing.
/// - The terminal UI doesn't hold the file itself: it talks to a background app server (`--managed-daemon`) that
///   outlives it and, seen on 0.163.0, still held a quit session's log four minutes later. So a daemon's open file
///   alone means nothing: its session shows while a turn runs, or while a `codex` with no log of its own (the terminal)
///   is running in its folder, whose process it takes. Each terminal vouches for one session, the latest.
/// - Every history mode saves `task_started`, `task_complete` and `turn_aborted` (`rollout/src/policy.rs`; v2 names
///   `turn_started` and `turn_complete` are accepted too). Approval requests and questions are never saved, so a session
///   waiting for you reads as working.
///
/// Read, and kept: from the first line (`session_meta`) only `id`, `cwd`, `originator`, `source` and `parent_thread_id`;
/// from the rest, only the `type` and `timestamp` of turn events, and from `turn_context` only `approvals_reviewer` (who
/// answers approvals: you, or Codex's automatic review; checked in 0.180.0's source, 2 Jan 2027). Never message text, prompts or tool input or output.
enum CodexSessions {
    static let formatWarning = "Couldn't read Codex's live sessions. Its session log format may have changed, so check for a Dashbar update."

    struct Reading: Equatable {
        var sessions: [LiveSession] = []
        var warning: String?
    }

    struct Meta: Equatable {
        var id: String
        var cwd: String
        var originator: String
        /// Started by another thread (a spawned or review subagent), or by Codex itself: not a session of yours.
        var isSubagent: Bool
    }

    struct Turn: Equatable {
        var working: Bool
        var at: Date?
    }

    /// A Codex binary: `codex` (Homebrew, npm's native binary, the apps' bundled copy) or a release download's
    /// `codex-aarch64-apple-darwin`.
    static func isCodex(executable: String) -> Bool {
        let name = URL(fileURLWithPath: executable).lastPathComponent
        return name == "codex" || name.hasPrefix("codex-aarch64") || name.hasPrefix("codex-x86_64")
    }

    static func isRollout(_ path: String) -> Bool {
        let name = URL(fileURLWithPath: path).lastPathComponent
        return name.hasPrefix("rollout-") && name.hasSuffix(".jsonl")
    }

    /// The session's metadata from the log's first line. Nil when that line isn't a `session_meta` Dashbar understands.
    static func meta(firstLine: Data) -> Meta? {
        guard let o = try? JSONSerialization.jsonObject(with: firstLine) as? [String: Any],
              o["type"] as? String == "session_meta", let p = o["payload"] as? [String: Any],
              let id = (p["id"] ?? p["session_id"]) as? String, let cwd = p["cwd"] as? String else { return nil }
        let source = p["source"] as? [String: Any]
        return Meta(id: id, cwd: cwd, originator: p["originator"] as? String ?? "",
                    isSubagent: p["parent_thread_id"] is String || source?["subagent"] != nil || source?["internal"] != nil)
    }

    private static let starts: Set<String> = ["task_started", "turn_started"]
    private static let ends: Set<String> = ["task_complete", "turn_complete", "turn_aborted"]
    private static let needles = ["\"task_", "\"turn_"].map { Data($0.utf8) }

    /// The turn boundary a log line marks, if it is one. Lines are parsed only when they mention one by name, and a
    /// mention inside a message doesn't count: the line itself has to be the event.
    static func turn(line: Data) -> Turn? {
        guard needles.contains(where: { line.range(of: $0) != nil }),
              let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              o["type"] as? String == "event_msg", let type = (o["payload"] as? [String: Any])?["type"] as? String,
              starts.contains(type) || ends.contains(type) else { return nil }
        return Turn(working: starts.contains(type), at: (o["timestamp"] as? String).flatMap(Date.fromISO))
    }

    private static let context = Data("\"turn_context\"".utf8)

    /// Whether a `turn_context` line gives the turn's approvals to Codex's automatic review; nil for any other line. One
    /// naming no reviewer (before automatic review) leaves them to you.
    static func autoReview(line: Data) -> Bool? {
        guard line.range(of: context) != nil,
              let o = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              o["type"] as? String == "turn_context" else { return nil }
        let reviewer = (o["payload"] as? [String: Any])?["approvals_reviewer"] as? String
        return reviewer == "auto_review" || reviewer == "guardian_subagent"   // its older name
    }

    /// Where a session was started from, as `LiveSession.entrypoint`.
    static func entrypoint(originator: String) -> String {
        let o = originator.lowercased()
        if o.contains("vscode") { return "vscode" }
        if o.contains("codex desktop") { return "Codex app" }
        return "cli"
    }

    // MARK: Which is which

    /// When a session was created, from its id alone: Codex's ids are version 7 UUIDs, which begin with the time in
    /// milliseconds. Nil for any other id.
    static func created(id: String) -> Date? {
        let hex = id.replacingOccurrences(of: "-", with: "")
        guard UUID(uuidString: id) != nil, hex.dropFirst(12).first == "7", let ms = UInt64(hex.prefix(12), radix: 16) else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
    }

    /// Two or more sessions in one workspace would all read just "Codex", so each says when it started: "started 14:02",
    /// with the seconds when two share the minute, and the day when it wasn't today. Never Codex's own thread titles,
    /// which can be made from a prompt.
    static func tellApart(_ sessions: [LiveSession], now: Date, calendar: Calendar = .current, locale: Locale = .current) -> [LiveSession] {
        var out = sessions
        for (_, group) in Dictionary(grouping: sessions.indices.filter { !sessions[$0].hasOwnTitle }, by: { sessions[$0].root }) where group.count > 1 {
            func label(_ i: Int, seconds: Bool) -> String? {
                guard let d = created(id: String(sessions[i].id.dropFirst("codex-".count))) else { return nil }
                var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).hour().minute()
                if seconds { style = style.second() }
                if !calendar.isDate(d, inSameDayAs: now) { style = style.day().month(.abbreviated) }
                return "started " + d.formatted(style)
            }
            let short = group.map { label($0, seconds: false) }
            for (n, i) in group.enumerated() {
                out[i].startedLabel = short.filter { $0 == short[n] }.count > 1 ? label(i, seconds: true) : short[n]
            }
        }
        return out
    }

    /// A terminal running `codex`, as `tabs` weighs it.
    struct Terminal: Equatable {
        var pid: Int32
        var started: Date?
        var commandLine: String?
    }

    /// A `codex` someone sees in a terminal. Codex's own helpers run in the same folder with no log open too
    /// (`codex app-server daemon pid-update-loop`, seen with 0.180.0), and none of them shows a session.
    static func isTerminal(commandLine: String?, tty: String?) -> Bool {
        tty != nil && commandLine?.split(separator: " ").dropFirst().first != "app-server"
    }

    /// How long after a terminal starts it may still be creating its first session: 0.4 seconds as a rule, 8 when it had
    /// to set up Codex's background process first (measured with 0.180.0, 2 Jan 2027).
    static let launchWindow: TimeInterval = 10

    /// Which terminal shows each of `shown`, sessions of one folder that all live in Codex's background process, or nil
    /// when the evidence leaves any doubt. Nothing on disk says it outright, but a terminal creates a session as it
    /// starts, before anything is typed, and `codex resume <id>` names one. Each session must be left with exactly one
    /// terminal. One made later (`/new` in some tab) fits none, and then some tab has moved on from the session it
    /// started with, so none of them is certain. `others` are the folder's sessions that aren't shown.
    static func tabs(shown: [String], others: [String], terminals: [Terminal]) -> [String: Int32]? {
        var options: [String: Set<Int32>] = [:]
        for id in shown + others {
            options[id] = Set(terminals.filter { t in
                let words = (t.commandLine ?? "").split(separator: " ")
                if words.contains("resume") { return words.contains { $0 == id } }
                guard let started = t.started, let made = created(id: id) else { return false }
                return (-1...launchWindow).contains(made.timeIntervalSince(started))
            }.map(\.pid))
        }
        // A session left by a tab since closed is older than every terminal here. A newer one that fits none isn't.
        let first = terminals.compactMap(\.started).min() ?? .distantPast
        guard !others.contains(where: { options[$0]!.isEmpty && (created(id: $0) ?? .distantFuture) > first }) else { return nil }
        options = options.filter { !$0.value.isEmpty || shown.contains($0.key) }
        var out: [String: Int32] = [:]
        while let (id, pids) = options.first(where: { $0.value.count == 1 }) {
            out[id] = pids.first!
            options[id] = nil
            for k in options.keys { options[k]!.subtract(pids) }
        }
        return options.isEmpty ? out : nil
    }
}

// MARK: - Following one log

/// One open rollout: its metadata, read once, and its latest turn boundary, followed as the file grows.
struct CodexRollout {
    private(set) var meta: CodexSessions.Meta?
    private(set) var turn: CodexSessions.Turn?
    /// Codex's automatic review answers the latest turn's approvals, not you.
    private(set) var autoReview = false
    /// The first line is complete and isn't metadata Dashbar understands.
    private(set) var unreadable = false
    /// The whole log has been read, it reports tokens (so turns have run), and none of its turns could be found.
    private(set) var missingTurns = false
    /// Where the next read starts: just after the last complete line seen.
    private var offset: UInt64?
    private var sawTokens = false

    /// A first line can be long (it carries the base instructions).
    static let metaLimit = 4 * 1024 * 1024
    /// How far back a first read looks for the latest turn boundary, in growing steps.
    static let lookBack: [UInt64] = [256 * 1024, 2 * 1024 * 1024, 16 * 1024 * 1024]

    mutating func update(_ url: URL) {
        guard let h = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? h.close() }
        if meta == nil, !unreadable { readMeta(h) }
        guard meta?.isSubagent == false, let size = try? h.seekToEnd() else { return }
        if let offset, offset <= size {
            read(h, from: offset, to: size, skipFirst: false)
        } else {
            // First sight (or the file was replaced): look back from the end until a turn boundary turns up.
            turn = nil
            autoReview = false
            for window in Self.lookBack {
                let start = size > window ? size - window : 0
                read(h, from: start, to: size, skipFirst: start > 0)
                if turn != nil || start == 0 {
                    missingTurns = turn == nil && start == 0 && sawTokens
                    break
                }
            }
        }
        if turn != nil { missingTurns = false }
    }

    private mutating func readMeta(_ h: FileHandle) {
        var data = Data()
        guard (try? h.seek(toOffset: 0)) != nil else { return }
        while data.count < Self.metaLimit {
            guard let chunk = try? h.read(upToCount: 64 * 1024), !chunk.isEmpty else { return }   // still being written
            data.append(chunk)
            if let end = data.firstIndex(of: 0x0A) {
                meta = CodexSessions.meta(firstLine: data[data.startIndex..<end])
                unreadable = meta == nil
                return
            }
        }
        unreadable = true
    }

    private mutating func read(_ h: FileHandle, from start: UInt64, to size: UInt64, skipFirst: Bool) {
        offset = start
        guard size > start, (try? h.seek(toOffset: start)) != nil,
              let data = try? h.read(upToCount: Int(size - start)), let last = data.lastIndex(of: 0x0A) else { return }
        offset = start + UInt64(last - data.startIndex) + 1
        var lines = data[data.startIndex..<last].split(separator: 0x0A)
        if skipFirst, !lines.isEmpty { lines.removeFirst() }   // cut mid-line
        let tokens = Data("\"token_count\"".utf8)
        for line in lines {
            if let t = CodexSessions.turn(line: line) { turn = t }
            else if let auto = CodexSessions.autoReview(line: line) { autoReview = auto }
            else if turn == nil, !sawTokens, line.range(of: tokens) != nil { sawTokens = true }
        }
    }
}

// MARK: - Collecting

/// Live queue only. Keeps each open log's state, so a refresh reads only what was added.
final class CodexCollector {
    struct Process: Equatable {
        var pid: Int32
        var openFiles: [String]
        /// Only filled in for the daemon and for a client with no log open, which are paired by folder.
        var cwd: String? = nil
        var isDaemon = false
        /// For a client with no log open: what tells its session from another's in the same folder (`CodexSessions.tabs`).
        var started: Date? = nil
        var commandLine: String? = nil
    }

    private var rollouts: [String: CodexRollout] = [:]
    /// Where Dashbar's Codex hook saves states (`CodexBridge`).
    let hookDir: URL

    init(hookDir: URL = CodexBridge.statesDir) { self.hookDir = hookDir }

    private struct Found {
        var meta: CodexSessions.Meta
        var turn: CodexSessions.Turn?
        var autoReview: Bool
        var modified: Date
        var account: ResolvedAccount
        var process: Process
    }

    /// Codex's processes in the refresh's process list. Only this user's processes named like Codex are looked at (another user's open
    /// files, folder and command line can't be read, so one could never be paired with a session), and each one's
    /// executable path and command line come from the snapshot's cache, so only processes new since the last refresh
    /// are asked about.
    static func processes(_ snapshot: ProcessSnapshot = .take()) -> [Process] {
        snapshot.entries.compactMap { e in
            let pid = e.pid
            // A process's name is its executable's file name (cut to 32 characters), so every Codex binary's starts
            // "codex": only those are asked for their path, which then decides.
            guard e.started != nil, e.name.hasPrefix("codex"), let path = snapshot.path(pid),
                  CodexSessions.isCodex(executable: path) else { return nil }
            let files = Proc.openFiles(pid).filter(CodexSessions.isRollout)
            let commandLine = snapshot.commandLine(pid)
            let isDaemon = commandLine?.contains(" --managed-daemon") ?? false
            let isClient = !isDaemon && files.isEmpty && CodexSessions.isTerminal(commandLine: commandLine, tty: TerminalFocus.tty(of: pid))
            return Process(pid: pid, openFiles: files, cwd: isClient ? Proc.cwd(pid) : nil, isDaemon: isDaemon,
                           started: e.started, commandLine: isClient ? commandLine : nil)
        }
    }

    private static func realPath(_ path: String) -> String {
        guard let p = realpath(path, nil) else { return path }
        defer { free(p) }
        return String(cString: p)
    }

    func read(accounts: [ResolvedAccount], processes: [Process] = CodexCollector.processes(), now: Date = Date()) -> CodexSessions.Reading {
        // Open files are reported by their real paths, so compare against each account's real sessions folder.
        let dirs: [(prefix: String, account: ResolvedAccount)] = accounts.map { account in
            (Self.realPath(account.sessionsDir.path) + "/", account)
        }
        var out = CodexSessions.Reading()
        let hooked = FileManager.default.fileExists(atPath: hookDir.path)
            ? Dictionary(CopilotBridge.readStates(dir: hookDir, maxAge: 12 * 3600, now: now).map { ($0.id, $0) },
                         uniquingKeysWith: { $0.writtenAt > $1.writtenAt ? $0 : $1 })
            : [:]
        var seen = Set<String>(), ids = Set<String>()
        var found: [Found] = []
        for process in processes.sorted(by: { $0.pid < $1.pid }) {
            for path in process.openFiles {
                guard let account = dirs.first(where: { path.hasPrefix($0.prefix) })?.account, seen.insert(path).inserted else { continue }
                var rollout = rollouts[path] ?? CodexRollout()
                rollout.update(URL(fileURLWithPath: path))
                rollouts[path] = rollout
                if rollout.unreadable || rollout.missingTurns { out.warning = CodexSessions.formatWarning }
                guard let meta = rollout.meta, !meta.isSubagent, ids.insert(meta.id).inserted else { continue }
                let modified = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date ?? now
                found.append(Found(meta: meta, turn: rollout.turn, autoReview: rollout.autoReview, modified: modified, account: account, process: process))
            }
        }
        // Terminals attached to a daemon: running `codex` with no log of their own. Each is paired with one session,
        // working ones first, then the most recently written.
        var terminals = processes.filter { !$0.isDaemon && $0.openFiles.isEmpty && $0.cwd != nil }.sorted { $0.pid < $1.pid }
        found.sort { a, b in
            let aw = a.turn?.working ?? false, bw = b.turn?.working ?? false
            return aw != bw ? aw : a.modified > b.modified
        }
        let all = terminals
        /// Shown sessions of the daemon's that took a terminal, and every one it holds, by folder.
        var paired: [String: [String]] = [:], held: [String: [String]] = [:]
        for f in found {
            let working = f.turn?.working ?? false
            var pid = f.process.pid
            if f.process.isDaemon {
                let cwd = Self.realPath(f.meta.cwd)
                let terminal = terminals.firstIndex { $0.cwd.map(Self.realPath) == cwd }.map { terminals.remove(at: $0).pid }
                held[cwd, default: []].append(f.meta.id)
                guard working || terminal != nil else { continue }
                // 0: no process of its own, so nothing is walked, quit or measured through the shared daemon.
                pid = terminal ?? 0
                if terminal != nil { paired[cwd, default: []].append(f.meta.id) }
            }
            let root = f.meta.cwd.isEmpty ? homeDir.path : Fmt.root(fromCwd: f.meta.cwd)
            var s = LiveSession(id: "codex-" + f.meta.id, pid: pid, name: Fmt.project(fromCwd: root), cwd: f.meta.cwd,
                                status: working ? "busy" : "idle", since: f.turn?.at ?? f.modified,
                                entrypoint: CodexSessions.entrypoint(originator: f.meta.originator), root: root)
            s.agent = .codex
            s.account = accounts.count > 1 ? f.account.label : nil
            // The hook saw an approval prompt during this turn, with nothing since: Codex is waiting for you. Under
            // automatic review the hook fires just the same, before the reviewer decides, so there it says nothing about
            // you (and an approval the review passes on to you reads as working).
            if working, !f.autoReview, let h = hooked[f.meta.id], h.state == "needsYou",
               h.writtenAt >= (f.turn?.at ?? .distantPast).addingTimeInterval(-1) {
                s = LiveSession(id: s.id, pid: s.pid, name: s.name, cwd: s.cwd, status: "waiting", since: h.writtenAt,
                                entrypoint: s.entrypoint, root: s.root, waitingFor: "permission prompt")
                s.agent = .codex
                s.account = accounts.count > 1 ? f.account.label : nil
            }
            out.sessions.append(s)
        }
        rollouts = rollouts.filter { seen.contains($0.key) }
        // Which sessions show is settled above. With several terminals in one folder, which of them each is in takes
        // evidence, or a click would bring forward another session's tab.
        for (cwd, ids) in paired {
            let here = all.filter { $0.cwd.map(Self.realPath) == cwd }
            guard here.count > 1 else { continue }
            let tabs = CodexSessions.tabs(shown: ids, others: (held[cwd] ?? []).filter { !ids.contains($0) },
                                          terminals: here.map { .init(pid: $0.pid, started: $0.started, commandLine: $0.commandLine) })
            for i in out.sessions.indices {
                guard let id = ids.first(where: { "codex-" + $0 == out.sessions[i].id }) else { continue }
                if let pid = tabs?[id] { out.sessions[i].pid = pid } else { out.sessions[i].tabUnknown = true }
            }
        }
        out.sessions = CodexSessions.tellApart(out.sessions, now: now)
        out.sessions.sort { ($0.urgency, $1.since) < ($1.urgency, $0.since) }
        return out
    }
}
