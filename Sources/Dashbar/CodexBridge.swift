import Foundation
import SwiftUI

/// When a Codex session is waiting for you, from Codex's own hooks. Codex's logs never record an approval prompt, so this
/// is the only way to see one. Checked against Codex 0.163.0 and openai/codex's source (27 Nov 2026):
///
/// - Codex reads user hooks from `hooks.json` in its folder (`$CODEX_HOME`, else `~/.codex`): `{"hooks": {<Event>:
///   [{"matcher": …, "hooks": [{"type": "command", "command": …, "async": true, "timeout": …}]}]}}`. It's one shared file,
///   so Dashbar adds its own entries beside anyone else's and Remove takes out only those.
/// - Every handler is `async`: Codex runs it without waiting and ignores anything it prints (`can_apply_control_effects`
///   is false for async handlers), so the hook can never approve, deny or hold up anything.
/// - Codex asks you to trust any new or changed hook when it next starts ("Hooks need review"). Dashbar never writes that
///   trust: you give it in Codex. The trust covers the hook's command, which stays the same across Dashbar versions.
/// - The ChatGPT app's Codex (0.171.0-alpha, 27 Nov 2026) doesn't load `hooks.json`: its Hooks settings page said "No
///   hooks found" with Dashbar's in the file, though the same binary run in a terminal found them.
/// - The events, as seen on a real prompt: `PermissionRequest` fires as the prompt appears; approving gives `PostToolUse`,
///   declining or interrupting gives `Interrupt`; a turn ends with `Stop`. `UserPromptSubmit` starts one. `PreToolUse`
///   is left out: it fires alongside `PermissionRequest`, and the two scripts racing could hide the prompt.
///
/// The script keeps only the session id and folder from what Codex passes it, and writes exactly four fields
/// (`sessionId`, `cwd`, `state`, `timestamp`) to `~/Library/Caches/Dashbar/codex-sessions/<id>.json` (folder 0700, file
/// 0600). It never reads the prompt, tool input or output, or the transcript path. It prints nothing and always exits 0.
enum CodexBridge {
    static let scriptName = "dashbar-codex-hook.sh"
    static let timeout = 5
    /// Event → state: needsYou for a prompt, idle when a turn ends or is interrupted, working otherwise.
    static let events = ["UserPromptSubmit", "PermissionRequest", "PostToolUse", "Stop", "Interrupt"]
    /// Tool events need a matcher; `*` is every tool.
    private static let toolEvents: Set<String> = ["PermissionRequest", "PostToolUse"]

    /// Where the hook saves states. Shared by every copy of Dashbar (the release and a local build).
    static let statesDir = homeDir.appendingPathComponent("Library/Caches/Dashbar/codex-sessions")

    /// `$DASHBAR_CODEX_DIR` overrides the folder (tests use it). Like Copilot's: only tools every Mac has, and `plutil`
    /// reads the payload and writes the file, so text is always escaped properly.
    static let script = #"""
    #!/bin/sh
    # Dashbar's Codex hook (version 1). Dashbar added it with your consent, from Settings > Integrations.
    # Codex runs it at a few moments in each session, without waiting for it. It saves four things (the session's id, its
    # folder, whether it is working, idle or waiting for you, and the time) to a file on this Mac that only you can read,
    # so Dashbar can show it. It never saves prompts, commands, tool output or transcripts, never answers an approval,
    # prints nothing, always exits 0 and sends nothing anywhere. Remove it in Dashbar's Settings.
    dir="${DASHBAR_CODEX_DIR:-$HOME/Library/Caches/Dashbar/codex-sessions}"
    umask 077

    field() { printf '%s' "$input" | /usr/bin/plutil -extract "$1" raw -o - - 2>/dev/null; }

    main() {
      input=$(/bin/cat)   # read it all, so Codex never writes to a closed pipe
      case $1 in
        UserPromptSubmit|PostToolUse) state=working ;;
        PermissionRequest) state=needsYou ;;
        Stop|Interrupt) state=idle ;;
        *) return 0 ;;
      esac
      id=$(field session_id | LC_ALL=C /usr/bin/tr -cd 'A-Za-z0-9_-' | /usr/bin/cut -c1-128)
      [ -n "$id" ] || return 0
      cwd=$(field cwd)
      case $cwd in /*) ;; *) cwd= ;; esac
      [ ${#cwd} -lt 4096 ] || cwd=
      /bin/mkdir -p "$dir" && /bin/chmod 700 "$dir" || return 0
      tmp="$dir/.$id.$$"
      printf '{"state":"%s"}' "$state" >"$tmp" || return 0
      /usr/bin/plutil -insert sessionId -string "$id" "$tmp" &&
        /usr/bin/plutil -insert cwd -string "$cwd" "$tmp" &&
        /usr/bin/plutil -insert timestamp -integer "$(/bin/date +%s)" "$tmp" &&
        /bin/chmod 600 "$tmp" &&
        /bin/mv -f "$tmp" "$dir/$id.json" || /bin/rm -f "$tmp"
    }

    main "$1" >/dev/null 2>&1
    exit 0
    """#

    // MARK: Paths

    struct Paths {
        /// Codex's folder (`~/.codex`, or `$CODEX_HOME`).
        var home: URL
        /// Dashbar's own folder (`~/Library/Application Support/Dashbar`), for the script and backups.
        var support: URL
        var states: URL = CodexBridge.statesDir

        var hooksFile: URL { home.appendingPathComponent("hooks.json") }
        var script: URL { support.appendingPathComponent(CodexBridge.scriptName) }
        var backups: URL { support.appendingPathComponent("Backups") }

        static func `default`() -> Paths {
            let home = AgentAccounts.resolve(.codex, saved: []).first { $0.isDefault }?.url
                ?? homeDir.appendingPathComponent(".codex")
            return Paths(home: home, support: homeDir.appendingPathComponent("Library/Application Support/Dashbar"))
        }
    }

    static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
    static func command(_ paths: Paths, event: String) -> String { "/bin/sh \(quote(paths.script.path)) \(event)" }

    // MARK: Editing hooks.json

    enum Failure: LocalizedError, Equatable {
        case invalid(String)
        case changed
        case writeFailed(String)
        /// No backup could be written in this folder, for this reason, so nothing was changed.
        case backupFailed(folder: String, why: String)

        var errorDescription: String? {
            switch self {
            case .invalid(let why):
                return "Codex's hooks.json \(why), so Dashbar left it alone. Fix it, then try again."
            case .changed:
                return "Codex's hooks.json changed while Dashbar was editing it. Nothing was changed; try again."
            case .writeFailed(let why):
                return "Couldn't save Codex's hooks.json (\(why)). Nothing was changed."
            case .backupFailed(let folder, let why):
                return StatusLineBridge.Failure.backupMessage(file: "Codex's hooks.json", folder: folder, why: why)
            }
        }
    }

    /// The file as an object; missing or empty is `{}`.
    static func parse(_ data: Data?) throws -> [String: Any] {
        guard let data, !String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return [:] }
        guard let o = try? JSONSerialization.jsonObject(with: data) else { throw Failure.invalid("isn't valid JSON") }
        guard let object = o as? [String: Any] else { throw Failure.invalid("isn't a JSON object") }
        if let hooks = object["hooks"] {
            guard let events = hooks as? [String: Any] else { throw Failure.invalid("has a hooks setting that isn't an object") }
            for (name, groups) in events where !(groups is [Any]) { throw Failure.invalid("has \(name) hooks that aren't a list") }
        }
        return object
    }

    static func isOurs(_ handler: Any) -> Bool {
        ((handler as? [String: Any])?["command"] as? String)?.contains(scriptName) == true
    }

    /// How many of Dashbar's handlers the file holds.
    static func ourHandlerCount(_ object: [String: Any]) -> Int {
        let events = object["hooks"] as? [String: Any] ?? [:]
        return events.values.reduce(0) { total, groups in
            total + ((groups as? [Any]) ?? []).reduce(0) { n, group in
                n + (((group as? [String: Any])?["hooks"] as? [Any]) ?? []).filter(isOurs).count
            }
        }
    }

    /// The file with Dashbar's handlers taken out: every handler running its script, then any group or event left empty.
    static func removing(_ object: [String: Any]) -> [String: Any] {
        guard var events = object["hooks"] as? [String: Any] else { return object }
        for (name, value) in events {
            let groups = ((value as? [Any]) ?? []).compactMap { g -> Any? in
                guard var group = g as? [String: Any], let handlers = group["hooks"] as? [Any] else { return g }
                let kept = handlers.filter { !isOurs($0) }
                if kept.isEmpty && !handlers.isEmpty { return nil }
                group["hooks"] = kept
                return group
            }
            events[name] = groups.isEmpty ? nil : groups
        }
        var out = object
        out["hooks"] = events
        return out
    }

    /// The file with Dashbar's handlers in (after removing any older ones, so there is only ever one of each).
    static func adding(_ object: [String: Any], paths: Paths) -> [String: Any] {
        var out = removing(object)
        var events = out["hooks"] as? [String: Any] ?? [:]
        for e in Self.events {
            var group: [String: Any] = ["hooks": [["type": "command", "command": command(paths, event: e), "async": true,
                                                    "timeout": timeout] as [String: Any]]]
            if toolEvents.contains(e) { group["matcher"] = "*" }
            events[e] = ((events[e] as? [Any]) ?? []) + [group]
        }
        out["hooks"] = events
        return out
    }

    static func encode(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]))
            .map { $0 + Data("\n".utf8) } ?? Data()
    }

    // MARK: Status

    enum Status: Equatable {
        /// Codex isn't on this Mac: Settings shows no row.
        case absent
        case notInstalled
        case installed
        /// hooks.json can't be read, so Dashbar won't touch it.
        case invalid

        var isInstalled: Bool { self == .installed }
    }

    static func status(_ paths: Paths) -> Status {
        let data: Data?
        do { data = try read(try target(paths.hooksFile)) } catch { return .invalid }
        guard let object = try? parse(data) else { return .invalid }
        if ourHandlerCount(object) > 0 { return .installed }
        return FileManager.default.fileExists(atPath: paths.home.path) ? .notInstalled : .absent
    }

    // MARK: Install and remove

    static func install(_ paths: Paths, now: Date = Date()) throws {
        try writeScript(paths)
        try edit(paths, now: now) { adding($0, paths: paths) }
    }

    /// Takes Dashbar's handlers out of hooks.json (deleting the file if Dashbar's were all it held), then the script and
    /// the states it saved. Nothing else of Codex's is touched.
    static func uninstall(_ paths: Paths, now: Date = Date()) throws {
        try edit(paths, now: now) { removing($0) }
        try? FileManager.default.removeItem(at: paths.script)
        try? FileManager.default.removeItem(at: paths.states)
    }

    /// The file a path names, following symlinks (a `hooks.json` linked from a dotfiles repo) to the real file, even one
    /// that doesn't exist yet. Writing there keeps the link. A symlink loop is refused: nothing is read or written.
    static func target(_ url: URL) throws -> URL {
        guard let file = StatusLineBridge.linkTarget(url) else { throw Failure.invalid("is a symlink that leads back to itself") }
        return file
    }

    /// The file's bytes, nil when there is none. A file that is there but can't be read is an error, so it is left alone.
    static func read(_ url: URL) throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do { return try Data(contentsOf: url) } catch { throw Failure.invalid("can't be read") }
    }

    /// The new text of the file: only the hook events that changed are rewritten, in place, so the user's key order,
    /// spacing and other settings stay as they were. A new file, or one this can't follow, is written whole.
    static func text(_ changed: [String: Any], from before: Data?, object: [String: Any]) -> Data {
        guard let before, let text = String(data: before, encoding: .utf8),
              let doc = try? StatusLineBridge.Document(text) else { return encode(changed) }
        func value(_ v: Any) -> String? {
            (try? JSONSerialization.data(withJSONObject: v, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]))
                .map { String(decoding: $0, as: UTF8.self) }
        }
        let newEvents = changed["hooks"] as? [String: Any] ?? [:]
        var out: String?
        if let member = doc.member("hooks"), let oldEvents = object["hooks"] as? [String: Any],
           var hooksDoc = try? StatusLineBridge.Document(member.raw) {
            var hooksText = member.raw
            var ok = true
            for name in Set(oldEvents.keys).union(newEvents.keys).sorted() {
                let old = oldEvents[name], new = newEvents[name]
                if let old, let new, NSArray(array: old as? [Any] ?? []).isEqual(to: new as? [Any] ?? []) { continue }
                if new == nil {
                    hooksText = hooksDoc.removing(name)
                } else if let v = value(new!) {
                    hooksText = hooksDoc.setting(name, to: v)
                } else { ok = false; break }
                guard let next = try? StatusLineBridge.Document(hooksText) else { ok = false; break }
                hooksDoc = next
            }
            if ok { out = doc.setting("hooks", to: hooksText, verbatim: true) }
        } else if doc.member("hooks") == nil, let v = value(newEvents) {
            out = doc.setting("hooks", to: v)
        }
        // Only if it says exactly what was meant; otherwise the whole file, which is always right.
        guard let out, let parsed = try? parse(Data(out.utf8)), NSDictionary(dictionary: parsed).isEqual(to: changed)
        else { return encode(changed) }
        return Data(out.utf8)
    }

    /// Reads hooks.json, changes it, backs up the old copy and writes the new one, re-reading just before the write.
    /// A symlinked hooks.json stays a link: its target is read and written.
    private static func edit(_ paths: Paths, now: Date, _ change: ([String: Any]) -> [String: Any]) throws {
        let fm = FileManager.default
        let file = try target(paths.hooksFile)
        let linked = file.path != paths.hooksFile.standardizedFileURL.path
        let before = try read(file)
        let object = try parse(before)
        let changed = change(object)
        let emptied = (changed["hooks"] as? [String: Any])?.isEmpty == true && changed.count == 1
        if NSDictionary(dictionary: changed).isEqual(to: object) { return }
        do {
            guard try read(file) == before else { throw Failure.changed }
            if let before {   // a file that isn't there yet has nothing to back up
                try StatusLineBridge.keepBackup(before, of: file, in: paths.backups, prefix: "codex-hooks-", now: now)
            }
            if emptied, before != nil, !linked {
                try fm.removeItem(at: file)   // Dashbar's were all it held
            } else if !emptied || before != nil {
                try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try StatusLineBridge.write(String(decoding: text(changed, from: before, object: object), as: UTF8.self), to: file)
            }
        } catch let f as Failure {
            throw f
        } catch StatusLineBridge.Failure.backupFailed(let folder, let why) {
            throw Failure.backupFailed(folder: folder, why: why)
        } catch StatusLineBridge.Failure.writeFailed(let why) {
            throw Failure.writeFailed(why)
        } catch {
            throw Failure.writeFailed(error.localizedDescription)
        }
    }

    /// Writes the script if it is missing or from another version of Dashbar. Called at launch while the hook is in.
    static func writeScript(_ paths: Paths) throws {
        let data = Data(script.utf8)
        if (try? Data(contentsOf: paths.script)) == data { return }
        do {
            try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true)
            try data.write(to: paths.script, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.script.path)
        } catch {
            throw Failure.writeFailed(error.localizedDescription)
        }
    }
}

// MARK: - Settings

/// Whether Dashbar's hook is in Codex's hooks.json, re-read at launch, every few minutes and when Settings opens.
@MainActor
final class CodexHookSettings: ObservableObject {
    static let shared = CodexHookSettings()
    @Published private(set) var status: CodexBridge.Status = .absent

    private init() {
        if CommandLine.arguments.contains("--demo") { status = .notInstalled }
    }

    func refresh(paths: CodexBridge.Paths = .default()) {
        guard !CommandLine.arguments.contains("--demo") else { return }
        let s = CodexBridge.status(paths)
        if s.isInstalled { try? CodexBridge.writeScript(paths) }
        if s != status { status = s }
    }

    func set(_ on: Bool, paths: CodexBridge.Paths = .default()) -> String? {
        var problem: String?
        do { on ? try CodexBridge.install(paths) : try CodexBridge.uninstall(paths) }
        catch { problem = error.localizedDescription }
        refresh(paths: paths)
        return problem
    }
}

/// Integrations → Codex: show it or not, and add or remove the hook.
struct CodexSection: View {
    @ObservedObject private var app = AppSettings.shared
    @ObservedObject private var presence = ToolPresence.shared
    @ObservedObject private var hook = CodexHookSettings.shared
    @State private var problem: String?

    var body: some View {
        if presence.found.contains(.codex) || !app.visibility.shows(.codex) || hook.status.isInstalled {
            Section {
                ShowInDashbarToggle(tool: .codex)
                if app.visibility.shows(.codex) {
                    row
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    IntegrationDetails(text: explanation, label: "How it works")
                }
            } header: {
                Text("Codex")
            }
        }
    }

    @ViewBuilder private var row: some View {
        switch hook.status {
        case .installed:
            LabeledContent {
                Button("Remove") { problem = hook.set(false) }
            } label: {
                Text("In Codex's hooks")
                Text("Shows when a session in the terminal needs you. Codex asks you to trust it the next time it starts.")
            }
        case .notInstalled, .absent:
            LabeledContent {
                Button("Add to Codex") { problem = hook.set(true) }
            } label: {
                Text("Show when Codex needs you")
                Text("For Codex in the terminal. Never answers a prompt. Sends nothing.")
            }
        case .invalid:
            LabeledContent {
                Button("Check Again") { problem = nil; hook.refresh() }
            } label: {
                Text("Show when Codex needs you")
                Text("Codex's hooks.json can't be read, so Dashbar left it alone.")
            }
        }
    }

    private var explanation: String {
        "Dashbar reads Codex's session logs in each Codex folder (Settings → Accounts) for tokens, plan limits and whether "
            + "a session is working. The logs don't say when Codex is waiting for you to approve something: adding Dashbar "
            + "puts a hook in \(Fmt.tilde(CodexBridge.Paths.default().hooksFile.path)), beside any of yours. Codex runs it "
            + "without waiting for it and ignores anything it prints, so it can't approve or deny anything. It saves each "
            + "session's state and folder to files on this Mac, never prompts, commands or output. Remove takes out only "
            + "Dashbar's part. The ChatGPT app's Codex doesn't load it yet, so its sessions show working or idle only. Switched off, Dashbar leaves Codex out everywhere and reads none of its files."
    }
}
