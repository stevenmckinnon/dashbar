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
}
