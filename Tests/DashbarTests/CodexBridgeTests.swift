import Foundation
import Testing
@testable import Dashbar

/// Dashbar's Codex hook: editing hooks.json beside other hooks, the script, and what the collector makes of its states.
/// Temp folders only, never the real `~/.codex`.
@Suite struct CodexBridgeTests {
    static let secret = "PRIVATE-TEXT"

    func paths(_ fx: Fixture) -> CodexBridge.Paths {
        CodexBridge.Paths(home: fx.root.appendingPathComponent("home/.codex"), support: fx.root.appendingPathComponent("support"),
                          states: fx.root.appendingPathComponent("states"))
    }

    func hooks(_ p: CodexBridge.Paths) throws -> [String: Any] {
        try CodexBridge.parse(try Data(contentsOf: p.hooksFile))
    }

    /// Someone's own hook, which must survive every add and remove.
    let theirs = #"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"lint.sh"}]}]}}"#

    @Test func addingKeepsOtherHooksAndRemoveTakesOutOnlyDashbars() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let p = paths(fx)
        try FileManager.default.createDirectory(at: p.home, withIntermediateDirectories: true)
        try Data(theirs.utf8).write(to: p.hooksFile)
        #expect(CodexBridge.status(p) == .notInstalled)

        try CodexBridge.install(p)
        #expect(CodexBridge.status(p) == .installed)
        var o = try hooks(p)
        #expect(CodexBridge.ourHandlerCount(o) == CodexBridge.events.count)
        let events = try #require(o["hooks"] as? [String: Any])
        #expect(Set(events.keys) == Set(CodexBridge.events + ["PreToolUse"]))
        // Every handler of Dashbar's is async, so Codex can't act on it.
        for name in CodexBridge.events {
            let groups = try #require(events[name] as? [[String: Any]])
            let ours: [[String: Any]] = groups.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.filter { CodexBridge.isOurs($0) }
            #expect(ours.count == 1 && ours[0]["async"] as? Bool == true && ours[0]["type"] as? String == "command")
            #expect((ours[0]["command"] as? String)?.hasSuffix(" " + name) == true)
        }
        // Theirs is still there, Stop's first.
        let stop = try #require(events["Stop"] as? [[String: Any]])
        #expect(((stop[0]["hooks"] as? [[String: Any]])?[0]["command"] as? String) == "say done")

        // Adding again changes nothing.
        let before = try Data(contentsOf: p.hooksFile)
        try CodexBridge.install(p)
        #expect(try Data(contentsOf: p.hooksFile) == before)

        try CodexBridge.uninstall(p)
        o = try hooks(p)
        #expect(NSDictionary(dictionary: o).isEqual(to: try CodexBridge.parse(Data(theirs.utf8))))
        #expect(CodexBridge.status(p) == .notInstalled)
        #expect(!FileManager.default.fileExists(atPath: p.script.path))
        // The old file was backed up before each change.
        let backups = try FileManager.default.contentsOfDirectory(atPath: p.backups.path)
        #expect(!backups.isEmpty && backups.allSatisfy { $0.hasPrefix("codex-hooks-") })
    }

    @Test func aSymlinkedHooksFileKeepsItsLinkThroughAddAndRemove() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let p = paths(fx)
        let fm = FileManager.default
        try fm.createDirectory(at: p.home, withIntermediateDirectories: true)
        let real = try fx.dir("dotfiles/codex").appendingPathComponent("hooks.json")
        try Data(theirs.utf8).write(to: real)
        // A relative link, as `ln -s ../../dotfiles/codex/hooks.json` makes.
        try fm.createSymbolicLink(atPath: p.hooksFile.path, withDestinationPath: "../../dotfiles/codex/hooks.json")

        try CodexBridge.install(p)
        #expect(try fm.destinationOfSymbolicLink(atPath: p.hooksFile.path) == "../../dotfiles/codex/hooks.json")
        #expect(CodexBridge.ourHandlerCount(try CodexBridge.parse(Data(contentsOf: real))) == CodexBridge.events.count)
        #expect(CodexBridge.status(p) == .installed)

        try CodexBridge.uninstall(p)
        #expect(try fm.destinationOfSymbolicLink(atPath: p.hooksFile.path) == "../../dotfiles/codex/hooks.json")
        let back = try CodexBridge.parse(Data(contentsOf: real))
        #expect(NSDictionary(dictionary: back).isEqual(to: try CodexBridge.parse(Data(theirs.utf8))))

        // Dashbar's alone in a linked file: the link and its file stay (emptied), never deleted.
        try Data("{}".utf8).write(to: real)
        try CodexBridge.install(p)
        try CodexBridge.uninstall(p)
        #expect(try fm.destinationOfSymbolicLink(atPath: p.hooksFile.path) == "../../dotfiles/codex/hooks.json")
        #expect(CodexBridge.ourHandlerCount(try CodexBridge.parse(Data(contentsOf: real))) == 0)
    }

    @Test func onlyTheChangedEventsAreRewritten() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let p = paths(fx)
        try FileManager.default.createDirectory(at: p.home, withIntermediateDirectories: true)
        // Keys out of alphabetical order, four-space indents, and an event Dashbar never touches.
        let original = """
        {
            "zeta": true,
            "hooks": {
                "SessionStart": [ { "hooks": [ { "type": "command", "command": "hello.sh" } ] } ],
                "Stop": [{"hooks": [{"type": "command", "command": "say done"}]}]
            },
            "alpha": 1
        }

        """
        try Data(original.utf8).write(to: p.hooksFile)
        try CodexBridge.install(p)
        let text = try String(contentsOf: p.hooksFile, encoding: .utf8)
        #expect(text.hasPrefix("{\n    \"zeta\": true,\n    \"hooks\": {\n        \"SessionStart\": [ { \"hooks\": [ { \"type\": \"command\", \"command\": \"hello.sh\" } ] } ],\n"))
        #expect(text.hasSuffix("    },\n    \"alpha\": 1\n}\n"))
        #expect(CodexBridge.ourHandlerCount(try hooks(p)) == CodexBridge.events.count)

        try CodexBridge.uninstall(p)
        let after = try String(contentsOf: p.hooksFile, encoding: .utf8)
        #expect(NSDictionary(dictionary: try hooks(p)).isEqual(to: try CodexBridge.parse(Data(original.utf8))))
        #expect(after.hasPrefix("{\n    \"zeta\": true,\n    \"hooks\": {\n        \"SessionStart\": [ { \"hooks\": [ { \"type\": \"command\", \"command\": \"hello.sh\" } ] } ],\n"))
        #expect(after.hasSuffix("    },\n    \"alpha\": 1\n}\n"))
    }

    @Test func theFirstBackupOutlivesTheRotation() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let p = paths(fx)
        try FileManager.default.createDirectory(at: p.home, withIntermediateDirectories: true)
        try Data(theirs.utf8).write(to: p.hooksFile)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<8 {
            // All in the same second: no backup replaces another.
            let at = now.addingTimeInterval(Double(i) * 0.001)
            try i.isMultiple(of: 2) ? CodexBridge.install(p, now: at) : CodexBridge.uninstall(p, now: at)
        }
        let original = StatusLineBridge.originalBackup(of: p.hooksFile, in: p.backups, prefix: "codex-hooks-")
        #expect(try Data(contentsOf: original) == Data(theirs.utf8))
        let names = try FileManager.default.contentsOfDirectory(atPath: p.backups.path)
        #expect(names.filter { $0 != original.lastPathComponent }.count == StatusLineBridge.recentBackups)
    }

    @Test func withNoBackupAddAndRemoveChangeNothingAndSaySo() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let p = paths(fx)
        let fm = FileManager.default
        try fm.createDirectory(at: p.home, withIntermediateDirectories: true)
        try Data(theirs.utf8).write(to: p.hooksFile)
        try fm.createDirectory(at: p.support, withIntermediateDirectories: true)
        try Data("not a folder".utf8).write(to: p.backups)
        #expect(throws: CodexBridge.Failure.self) { try CodexBridge.install(p) }
        #expect(try Data(contentsOf: p.hooksFile) == Data(theirs.utf8))
        do { try CodexBridge.install(p) } catch {
            #expect(error.localizedDescription.contains("Couldn't back up Codex's hooks.json"))
            #expect(error.localizedDescription.contains("didn't change it"))
        }

        try fm.removeItem(at: p.backups)
        try CodexBridge.install(p)
        let installed = try Data(contentsOf: p.hooksFile)
        try fm.removeItem(at: p.backups)
        try Data("not a folder".utf8).write(to: p.backups)
        #expect(throws: CodexBridge.Failure.self) { try CodexBridge.uninstall(p) }
        #expect(try Data(contentsOf: p.hooksFile) == installed)
        #expect(fm.fileExists(atPath: p.script.path))
    }

    @Test func backupsAreReadableOnlyByTheUser() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let p = paths(fx)
        let fm = FileManager.default
        try fm.createDirectory(at: p.home, withIntermediateDirectories: true)
        try Data(theirs.utf8).write(to: p.hooksFile)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: p.hooksFile.path)
        try CodexBridge.install(p)
        try CodexBridge.uninstall(p)
        #expect(fm.fileExists(atPath: p.backups.path))
        #expect(try fm.attributesOfItem(atPath: p.backups.path)[.posixPermissions] as? Int == 0o700)
        let names = try fm.contentsOfDirectory(atPath: p.backups.path)
        #expect(names.count == 2)
        for name in names {
            #expect(try fm.attributesOfItem(atPath: p.backups.appendingPathComponent(name).path)[.posixPermissions] as? Int == 0o600)
        }
    }

    @Test func aSymlinkLoopIsRefusedAndNothingIsWritten() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let p = paths(fx)
        let fm = FileManager.default
        try fm.createDirectory(at: p.home, withIntermediateDirectories: true)
        let loop = p.home.appendingPathComponent("loop.json")
        try fm.createSymbolicLink(atPath: p.hooksFile.path, withDestinationPath: "loop.json")
        try fm.createSymbolicLink(atPath: loop.path, withDestinationPath: "hooks.json")
        #expect(throws: CodexBridge.Failure.self) { try CodexBridge.install(p) }
        do { try CodexBridge.install(p) } catch { #expect(error.localizedDescription.contains("symlink")) }
        #expect(try fm.destinationOfSymbolicLink(atPath: p.hooksFile.path) == "loop.json")
        #expect(try fm.destinationOfSymbolicLink(atPath: loop.path) == "hooks.json")
        #expect(CodexBridge.status(p) == .invalid)
    }

    @Test func aFileDashbarCreatedIsDeletedOnRemove() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let p = paths(fx)
        try FileManager.default.createDirectory(at: p.home, withIntermediateDirectories: true)
        try CodexBridge.install(p)
        #expect(FileManager.default.fileExists(atPath: p.hooksFile.path))
        try CodexBridge.uninstall(p)
        #expect(!FileManager.default.fileExists(atPath: p.hooksFile.path))
    }

    @Test func anInvalidFileIsLeftAlone() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let p = paths(fx)
        try FileManager.default.createDirectory(at: p.home, withIntermediateDirectories: true)
        for text in ["{not json", "[1,2]", #"{"hooks":[]}"#, #"{"hooks":{"Stop":{}}}"#] {
            try Data(text.utf8).write(to: p.hooksFile)
            #expect(CodexBridge.status(p) == .invalid)
            #expect(throws: CodexBridge.Failure.self) { try CodexBridge.install(p) }
            #expect(try Data(contentsOf: p.hooksFile) == Data(text.utf8))
        }
    }

    @Test func absentWithoutCodex() throws {
        let fx = try Fixture(); defer { fx.remove() }
        #expect(CodexBridge.status(paths(fx)) == .absent)
    }

    // MARK: The script

    func run(_ p: CodexBridge.Paths, event: String, stdin: String) throws -> (output: String, status: Int32) {
        try CodexBridge.writeScript(p)
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = [p.script.path, event]
        proc.environment = ["HOME": fx_home(p), "PATH": "/usr/bin:/bin", "DASHBAR_CODEX_DIR": p.states.path]
        let input = Pipe(), output = Pipe()
        proc.standardInput = input
        proc.standardOutput = output
        proc.standardError = FileHandle.nullDevice
        try proc.run()
        try input.fileHandleForWriting.write(contentsOf: Data(stdin.utf8))
        try input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return (String(decoding: data, as: UTF8.self), proc.terminationStatus)
    }

    private func fx_home(_ p: CodexBridge.Paths) -> String { p.home.deletingLastPathComponent().path }

    /// What Codex sends, with private text everywhere it can be.
    let payload = """
    {"session_id":"019a-abc","turn_id":"t1","cwd":"/Users/x/dev/shop","hook_event_name":"PermissionRequest",
     "model":"gpt","permission_mode":"default","prompt":"\(secret)","tool_name":"Bash",
     "tool_input":{"command":"cat \(secret)"},"tool_response":"\(secret)","last_assistant_message":"\(secret)",
     "transcript_path":"/Users/x/.codex/sessions/\(secret).jsonl"}
    """

    @Test func savesOnlyTheFourFields() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let p = paths(fx)
        for (event, state) in [("UserPromptSubmit", "working"), ("PermissionRequest", "needsYou"), ("PostToolUse", "working"),
                               ("Stop", "idle"), ("Interrupt", "idle")] {
            let r = try run(p, event: event, stdin: payload)
            #expect(r.status == 0 && r.output.isEmpty)   // never a decision
            let data = try Data(contentsOf: p.states.appendingPathComponent("019a-abc.json"))
            let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(Set(json.keys) == ["sessionId", "cwd", "state", "timestamp"])
            #expect(json["state"] as? String == state && json["cwd"] as? String == "/Users/x/dev/shop")
            #expect(!String(decoding: data, as: UTF8.self).contains(Self.secret))
        }
        let fileMode = try FileManager.default.attributesOfItem(atPath: p.states.appendingPathComponent("019a-abc.json").path)[.posixPermissions] as? Int
        let dirMode = try FileManager.default.attributesOfItem(atPath: p.states.path)[.posixPermissions] as? Int
        #expect(fileMode == 0o600 && dirMode == 0o700)
        #expect(try FileManager.default.contentsOfDirectory(atPath: p.states.path) == ["019a-abc.json"])
    }

    @Test func anythingElseWritesNothingAndStillExitsZero() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let p = paths(fx)
        for (event, input) in [("PreToolUse", payload), ("Stop", "not json"), ("Stop", #"{"cwd":"/x"}"#),
                               ("Stop", #"{"session_id":"../../etc"}"#)] {
            let r = try run(p, event: event, stdin: input)
            #expect(r.status == 0 && r.output.isEmpty)
        }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: p.states.path)) ?? []
        #expect(names.allSatisfy { !$0.contains("/") && !$0.hasPrefix(".") })
        #expect(names == [] || names == ["etc.json"])   // the id is stripped to safe characters
    }

    // MARK: The collector

    @Test func aPromptDuringTheTurnIsWaitingAndEndsWithIt() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let home = try fx.dir(".codex")
        _ = try fx.dir(".codex/sessions")
        let account = ResolvedAccount(kind: .codex, path: home.path, label: "Default", isDefault: true)
        let states = try fx.dir("states")
        let now = Date()
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let log = try fx.write(".codex/sessions/rollout-a.jsonl", lines: [
            ["type": "session_meta", "payload": ["id": "019a-abc", "cwd": "/Users/x/dev/shop", "originator": "codex-tui"]],
            ["type": "event_msg", "timestamp": f.string(from: now.addingTimeInterval(-30)), "payload": ["type": "task_started"]],
        ])
        func state(_ s: String, ago: TimeInterval) throws {
            let o: [String: Any] = ["sessionId": "019a-abc", "cwd": "/Users/x/dev/shop", "state": s,
                                    "timestamp": Int(now.addingTimeInterval(-ago).timeIntervalSince1970)]
            try JSONSerialization.data(withJSONObject: o).write(to: states.appendingPathComponent("019a-abc.json"))
        }
        let real = realpath(log.path, nil).map { p -> String in defer { free(p) }; return String(cString: p) } ?? log.path
        let collector = CodexCollector(hookDir: states)
        func read() -> LiveSession? {
            collector.read(accounts: [account], processes: [.init(pid: 10, openFiles: [real])], now: now).sessions.first
        }

        // A prompt from an earlier turn doesn't count.
        try state("needsYou", ago: 300)
        #expect(read()?.isBusy == true)

        try state("needsYou", ago: 5)
        let s = try #require(read())
        #expect(s.isWaiting && s.waitingFor == "permission prompt" && s.waitingLabel == "Needs permission")

        // Approved: work goes on.
        try state("working", ago: 2)
        #expect(read()?.isBusy == true)

        // Waiting, then the turn ends in the log: idle, whatever the hook said last.
        try state("needsYou", ago: 1)
        try fx.append(log, lines: [["type": "event_msg", "timestamp": f.string(from: now), "payload": ["type": "turn_aborted"]]])
        #expect(read().map { !$0.isBusy && !$0.isWaiting } == true)
    }

    /// Under automatic review the hook fires before the reviewer decides, so its state says nothing about you.
    @Test func aPromptCodexReviewsItselfIsNotWaitingForYou() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let home = try fx.dir(".codex")
        let account = ResolvedAccount(kind: .codex, path: home.path, label: "Default", isDefault: true)
        let states = try fx.dir("states")
        let now = Date()
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func started(_ ago: TimeInterval) -> [String: Any] {
            ["type": "event_msg", "timestamp": f.string(from: now.addingTimeInterval(-ago)), "payload": ["type": "task_started"]]
        }
        func context(_ reviewer: String?) -> [String: Any] {
            var payload: [String: Any] = ["cwd": "/Users/x/dev/shop", "model": "gpt-6.1-sol", "approval_policy": "on-request"]
            payload["approvals_reviewer"] = reviewer
            return ["type": "turn_context", "timestamp": f.string(from: now), "payload": payload]
        }
        let log = try fx.write(".codex/sessions/rollout-a.jsonl", lines: [
            ["type": "session_meta", "payload": ["id": "019a-abc", "cwd": "/Users/x/dev/shop", "originator": "codex-tui"]],
            started(30), context("auto_review"),
        ])
        let o: [String: Any] = ["sessionId": "019a-abc", "cwd": "/Users/x/dev/shop", "state": "needsYou",
                                "timestamp": Int(now.addingTimeInterval(-5).timeIntervalSince1970)]
        try JSONSerialization.data(withJSONObject: o).write(to: states.appendingPathComponent("019a-abc.json"))
        let real = realpath(log.path, nil).map { p -> String in defer { free(p) }; return String(cString: p) } ?? log.path
        let collector = CodexCollector(hookDir: states)
        func read(_ c: CodexCollector) -> LiveSession? {
            c.read(accounts: [account], processes: [.init(pid: 10, openFiles: [real])], now: now).sessions.first
        }
        #expect(read(collector)?.isBusy == true)

        // The setting is each turn's own: the next is yours to answer, the one after is reviewed again (by its older name),
        // and a log that names no reviewer is yours. Followed as it grows, or read fresh, the answer is the same.
        for (reviewer, waits) in [("user", true), ("guardian_subagent", false), (nil, true)] as [(String?, Bool)] {
            try fx.append(log, lines: [started(20), context(reviewer)])
            #expect(read(collector)?.isWaiting == waits)
            #expect(read(CodexCollector(hookDir: states))?.isWaiting == waits)
        }

        // Words in a message are not the setting.
        try fx.append(log, lines: [["type": "response_item", "payload": ["text": "\"turn_context\" approvals_reviewer auto_review"]]])
        #expect(read(collector)?.isWaiting == true)
    }
}
