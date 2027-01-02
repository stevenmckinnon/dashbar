import Foundation
import Testing
@testable import Dashbar

/// Live Codex sessions, from rollout logs shaped like Codex's. The text fields hold private words, to show none get out.
struct CodexSessionsTests {
    private static let secret = "SECRET-PROMPT"
    private let now = Date()

    private func stamp(_ ago: TimeInterval) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: now.addingTimeInterval(-ago))
    }

    private func meta(_ id: String, cwd: String = "/Users/demo/Development/shop", extra: [String: Any] = [:]) -> [String: Any] {
        var payload: [String: Any] = ["id": id, "session_id": id, "cwd": cwd, "originator": "codex_cli_rs", "source": "cli",
                                      "base_instructions": ["text": Self.secret]]
        payload.merge(extra) { _, new in new }
        return ["type": "session_meta", "timestamp": stamp(600), "payload": payload]
    }

    private func event(_ type: String, ago: TimeInterval, _ extra: [String: Any] = [:]) -> [String: Any] {
        var payload: [String: Any] = ["type": type, "turn_id": "t1"]
        payload.merge(extra) { _, new in new }
        return ["type": "event_msg", "timestamp": stamp(ago), "payload": payload]
    }

    private func message(_ text: String) -> [String: Any] {
        ["type": "response_item", "timestamp": stamp(10), "payload": ["type": "message", "content": text]]
    }

    private func account(_ fx: Fixture, _ folder: String = ".codex", label: String = "Default") throws -> ResolvedAccount {
        let home = try fx.dir(folder)
        _ = try fx.dir(folder + "/sessions")
        return ResolvedAccount(kind: .codex, path: home.path, label: label, isDefault: folder == ".codex")
    }

    /// The path as the system reports an open file's: symlinks resolved (/var is /private/var).
    private func real(_ url: URL) -> String {
        guard let p = realpath(url.path, nil) else { return url.path }
        defer { free(p) }
        return String(cString: p)
    }

    private func process(_ urls: URL..., pid: Int32 = 100) -> CodexCollector.Process {
        .init(pid: pid, openFiles: urls.map(real))
    }

    private let log = ".codex/sessions/2026/11/27/rollout-2026-11-27T10-00-00-a.jsonl"

    @Test func aStartedTurnIsWorkingAndItsEndIsIdle() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let account = try account(fx)
        let url = try fx.write(log, lines: [meta("a"), event("task_started", ago: 90), message(Self.secret)])
        let collector = CodexCollector()

        var reading = collector.read(accounts: [account], processes: [process(url)])
        var s = try #require(reading.sessions.first)
        #expect(s.id == "codex-a" && s.agent == .codex && s.pid == 100 && s.isBusy && s.account == nil)
        #expect(s.cwd == "/Users/demo/Development/shop" && s.entrypoint == "cli")
        #expect(abs(s.since.timeIntervalSince(now) + 90) < 1)
        #expect(reading.warning == nil)
        #expect(!"\(reading)".contains(Self.secret))

        try fx.append(url, lines: [event("task_complete", ago: 5, ["last_agent_message": Self.secret])])
        reading = collector.read(accounts: [account], processes: [process(url)])
        s = try #require(reading.sessions.first)
        #expect(!s.isBusy && !s.isWaiting && abs(s.since.timeIntervalSince(now) + 5) < 1)
    }

    @Test func anInterruptedTurnIsIdleAndTheNewNamesAreRead() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let account = try account(fx)
        let url = try fx.write(log, lines: [meta("a"), event("turn_started", ago: 30)])
        let collector = CodexCollector()
        #expect(collector.read(accounts: [account], processes: [process(url)]).sessions.first?.isBusy == true)
        try fx.append(url, lines: [event("turn_aborted", ago: 2, ["reason": "interrupted"])])
        #expect(collector.read(accounts: [account], processes: [process(url)]).sessions.first?.isBusy == false)
    }

    @Test func aSessionWithNoTurnYetIsIdleWithoutAWarning() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let account = try account(fx)
        let url = try fx.write(log, lines: [meta("a")])
        let reading = CodexCollector().read(accounts: [account], processes: [process(url)])
        #expect(reading.sessions.map(\.status) == ["idle"] && reading.warning == nil)
    }

    @Test func aMessageNamingAnEventIsNotOne() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let account = try account(fx)
        let url = try fx.write(log, lines: [meta("a"), event("task_started", ago: 30), message(#""task_complete""#),
                                            ["type": "response_item", "payload": ["type": "task_complete"]]])
        #expect(CodexCollector().read(accounts: [account], processes: [process(url)]).sessions.first?.isBusy == true)
    }

    @Test func aTurnFarBackIsStillFound() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let account = try account(fx)
        let filler = String(repeating: "x", count: 60_000)
        let url = try fx.write(log, lines: [meta("a"), event("task_started", ago: 300)] + (0..<12).map { _ in message(filler) })
        #expect(CodexCollector().read(accounts: [account], processes: [process(url)]).sessions.first?.isBusy == true)
    }

    @Test func aHalfWrittenLineWaitsForItsEnd() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let account = try account(fx)
        let url = try fx.write(log, lines: [meta("a"), event("task_started", ago: 30)])
        let collector = CodexCollector()
        _ = collector.read(accounts: [account], processes: [process(url)])
        let end = String(decoding: try JSONSerialization.data(withJSONObject: event("task_complete", ago: 1)), as: UTF8.self)
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        try h.seekToEnd()
        h.write(Data(end.prefix(40).utf8))
        #expect(collector.read(accounts: [account], processes: [process(url)]).sessions.first?.isBusy == true)
        h.write(Data((end.dropFirst(40) + "\n").utf8))
        #expect(collector.read(accounts: [account], processes: [process(url)]).sessions.first?.isBusy == false)
    }

    @Test func subagentsAndClosedOrForeignFilesAreNotSessions() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let account = try account(fx)
        let spawned = try fx.write(".codex/sessions/rollout-b.jsonl",
                                   lines: [meta("b", extra: ["source": ["subagent": ["thread_spawn": [:]]]])])
        let child = try fx.write(".codex/sessions/rollout-c.jsonl", lines: [meta("c", extra: ["parent_thread_id": "a"])])
        let elsewhere = try fx.write("other/rollout-d.jsonl", lines: [meta("d")])
        _ = try fx.write(".codex/sessions/rollout-e.jsonl", lines: [meta("e")])   // no process has it open
        let reading = CodexCollector().read(accounts: [account], processes: [process(spawned, child, elsewhere)])
        #expect(reading == CodexSessions.Reading())
    }

    @Test func oneAppServerHoldsSeveralSessionsAndAccountsAreNamed() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let personal = try account(fx)
        let work = try account(fx, ".codex-work", label: "Work")
        let a = try fx.write(".codex/sessions/rollout-a.jsonl", lines: [meta("a", extra: ["originator": "codex_vscode"])])
        let b = try fx.write(".codex-work/sessions/rollout-b.jsonl", lines: [meta("b"), event("task_started", ago: 3)])
        let reading = CodexCollector().read(accounts: [personal, work], processes: [process(a, b)])
        #expect(reading.sessions.map(\.id) == ["codex-b", "codex-a"])
        #expect(reading.sessions.map(\.account) == ["Work", "Default"])
        #expect(reading.sessions.last?.entrypoint == "vscode")
    }

    @Test func anUnknownFormatWarns() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let account = try account(fx)
        let url = try fx.write(log, lines: [["type": "thread_header", "payload": [:]]])
        let reading = CodexCollector().read(accounts: [account], processes: [process(url)])
        #expect(reading.sessions.isEmpty && reading.warning == CodexSessions.formatWarning)

        // Turns run (tokens are reported) but under names Dashbar doesn't know.
        let renamed = try fx.write(".codex/sessions/rollout-f.jsonl",
                                   lines: [meta("f"), event("run_began", ago: 9), event("token_count", ago: 3)])
        #expect(CodexCollector().read(accounts: [account], processes: [process(renamed)]).warning == CodexSessions.formatWarning)
    }

    @Test func aDaemonsSessionTakesTheTerminalInItsFolder() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let account = try account(fx)
        let shop = real(try fx.dir("shop")), docs = real(try fx.dir("docs"))
        let a = try fx.write(".codex/sessions/rollout-a.jsonl", lines: [meta("a", cwd: shop)])
        let b = try fx.write(".codex/sessions/rollout-b.jsonl", lines: [meta("b", cwd: docs)])
        var daemon = process(a, b, pid: 50)
        daemon.isDaemon = true
        let terminal = CodexCollector.Process(pid: 60, openFiles: [], cwd: shop)
        let collector = CodexCollector()
        // Session b has no terminal and nothing running: the daemon still holding its log doesn't count.
        let reading = collector.read(accounts: [account], processes: [daemon, terminal])
        #expect(reading.sessions.map(\.id) == ["codex-a"] && reading.sessions.first?.pid == 60)
        // With no terminal left, only a running turn keeps a session, with no process of its own.
        try fx.append(b, lines: [event("task_started", ago: 1)])
        let closed = collector.read(accounts: [account], processes: [daemon])
        #expect(closed.sessions.map(\.id) == ["codex-b"] && closed.sessions.first?.pid == 0)
    }

    // MARK: Two sessions in one folder

    /// An id as Codex makes them: a version 7 UUID, whose first 48 bits are the time in milliseconds.
    private func id(_ ago: TimeInterval, _ tail: String) -> String {
        let hex = String(format: "%012llx", UInt64((now.timeIntervalSince1970 - ago) * 1000))
        return "\(hex.prefix(8))-\(hex.suffix(4))-7ac1-bea4-dd11e11a\(tail)"
    }
    private func terminal(_ pid: Int32, _ ago: TimeInterval, _ command: String = "codex") -> CodexSessions.Terminal {
        .init(pid: pid, started: now.addingTimeInterval(-ago), commandLine: command)
    }

    @Test func aSessionsIdSaysWhenItWasCreated() {
        // From a real 0.180.0 session, whose own metadata said 15:33:07.664Z.
        #expect(CodexSessions.created(id: "01a2d708-7dc9-7ac1-bea4-dd11e11af000").map { Int($0.timeIntervalSince1970) } == 1_798_903_987)
        #expect(CodexSessions.created(id: "5b1c9a52-3f0e-4d51-9a77-0c2f5d1e8b11") == nil)   // version 4: random
        #expect(CodexSessions.created(id: "a") == nil)
    }

    @Test func tabsAreMatchedOnlyWithoutDoubt() {
        let a = id(899.6, "0001"), b = id(599.6, "0002")
        let two = [terminal(61, 900), terminal(62, 600)]
        #expect(CodexSessions.tabs(shown: [b, a], others: [], terminals: two) == [a: 61, b: 62])
        // A slow first start, then a second terminal before the first had its session: by elimination.
        let slow = id(892, "0003"), quick = id(889, "0004")
        #expect(CodexSessions.tabs(shown: [slow, quick], others: [], terminals: [terminal(61, 900), terminal(62, 890)]) == [slow: 61, quick: 62])
        // Both could be either's.
        #expect(CodexSessions.tabs(shown: [id(893, "0005"), id(892, "0006")], others: [], terminals: [terminal(61, 900), terminal(62, 895)]) == nil)
        // `/new` in one of the tabs: that session fits no terminal's start, so nothing is certain, shown or not.
        let new = id(100, "0007")
        #expect(CodexSessions.tabs(shown: [b, new], others: [a], terminals: two) == nil)
        #expect(CodexSessions.tabs(shown: [a, b], others: [new], terminals: two) == nil)
        // One left behind by a terminal since closed is older than both, and changes nothing.
        #expect(CodexSessions.tabs(shown: [a, b], others: [id(5000, "0008")], terminals: two) == [a: 61, b: 62])
        // Resumed by id, it is that terminal's; resumed from the picker, no one can say.
        let old = id(90_000, "0009")
        #expect(CodexSessions.tabs(shown: [old, b], others: [], terminals: [terminal(61, 900, "codex resume \(old)"), two[1]]) == [old: 61, b: 62])
        #expect(CodexSessions.tabs(shown: [old, b], others: [], terminals: [terminal(61, 900, "codex resume"), two[1]]) == nil)
        // Forking names the session it came from, not its own.
        #expect(CodexSessions.tabs(shown: [a, b], others: [], terminals: [terminal(61, 900, "codex fork \(old)"), two[1]]) == [a: 61, b: 62])
        // No start time, no answer.
        #expect(CodexSessions.tabs(shown: [a, b], others: [], terminals: [.init(pid: 61), .init(pid: 62)]) == nil)
    }

    /// The case asked about on r/codex: one session under automatic review, the other waiting for you, in one folder.
    @Test func twoInOneFolderKeepTheirOwnStateNameAndTab() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let account = try account(fx)
        let shop = real(try fx.dir("shop")), states = try fx.dir("states")
        let yours = id(899.6, "0001"), auto = id(599.6, "0002")
        func log(_ id: String, _ reviewer: String) throws -> URL {
            try JSONSerialization.data(withJSONObject: ["sessionId": id, "cwd": shop, "state": "needsYou",
                                                        "timestamp": Int(now.timeIntervalSince1970) - 300] as [String: Any])
                .write(to: states.appendingPathComponent(id + ".json"))
            return try fx.write(".codex/sessions/rollout-\(id).jsonl", lines: [
                meta(id, cwd: shop), event("task_started", ago: 400),
                ["type": "turn_context", "timestamp": stamp(400), "payload": ["approvals_reviewer": reviewer]]])
        }
        let a = try log(yours, "user"), b = try log(auto, "auto_review")
        // The waiting one's log is the older, so the order the two are found in is not the terminals' order.
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-300)], ofItemAtPath: a.path)
        var daemon = process(a, b, pid: 50)
        daemon.isDaemon = true
        func client(_ pid: Int32, _ ago: TimeInterval) -> CodexCollector.Process {
            .init(pid: pid, openFiles: [], cwd: shop, started: now.addingTimeInterval(-ago), commandLine: "codex")
        }
        let collector = CodexCollector(hookDir: states)
        func read(_ p: [CodexCollector.Process]) -> [LiveSession] { collector.read(accounts: [account], processes: p, now: now).sessions }

        let both = read([daemon, client(61, 900), client(62, 600)])
        #expect(both.map(\.id) == ["codex-" + yours, "codex-" + auto])
        #expect(both.map(\.status) == ["waiting", "busy"])
        #expect(both.map(\.pid) == [61, 62] && !both.contains(where: \.tabUnknown))
        #expect(both.allSatisfy { $0.title.hasPrefix("Codex, started ") } && both[0].title != both[1].title)

        // The reviewed one finishes: the other still waits, since the same moment, in its own tab.
        try fx.append(b, lines: [event("task_complete", ago: 5)])
        let after = read([daemon, client(61, 900), client(62, 600)])
        #expect(after.map(\.status) == ["waiting", "idle"] && after.map(\.pid) == [61, 62])
        #expect(after[0].since == both[0].since)

        // Terminals that started at other times can't be told apart: both sessions still show, with no tab picked.
        let unsure = read([daemon, client(61, 2000), client(62, 1900)])
        #expect(unsure.count == 2 && unsure.allSatisfy { $0.tabUnknown && $0.pid > 0 })
        // One terminal needs no telling apart, and a session alone in its folder keeps its plain name.
        let alone = read([daemon, client(61, 2000)])
        #expect(alone.count == 1 && alone[0].tabUnknown == false && alone[0].title == "Codex")
    }

    @Test func codexsHelpersAreNotTerminals() {
        #expect(CodexSessions.isTerminal(commandLine: "codex", tty: "/dev/ttys003"))
        #expect(CodexSessions.isTerminal(commandLine: "/opt/homebrew/bin/codex resume", tty: "/dev/ttys003"))
        #expect(!CodexSessions.isTerminal(commandLine: "/x/bin/codex app-server daemon pid-update-loop", tty: nil))
        #expect(!CodexSessions.isTerminal(commandLine: "codex app-server", tty: "/dev/ttys003"))
    }

    @Test func startedLabelsSayOnlyWhatIsNeeded() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let noon = Date(timeIntervalSince1970: 1_798_891_200)   // 2 Jan 2027, 12:00 UTC
        func session(_ ago: TimeInterval, _ tail: String, name: String = "shop") -> LiveSession {
            let hex = String(format: "%012llx", UInt64((noon.timeIntervalSince1970 - ago) * 1000))
            var s = LiveSession(id: "codex-\(hex.prefix(8))-\(hex.suffix(4))-7ac1-bea4-dd11e11a\(tail)", pid: 1, name: name, cwd: "/p/" + name,
                                status: "idle", since: noon, entrypoint: "cli", root: "/p/" + name)
            s.agent = .codex
            return s
        }
        func labels(_ s: [LiveSession]) -> [String?] {
            CodexSessions.tellApart(s, now: noon, calendar: calendar, locale: Locale(identifier: "en_GB")).map(\.startedLabel)
        }
        #expect(labels([session(3600, "0001"), session(60, "0002")]) == ["started 11:00", "started 11:59"])
        #expect(labels([session(50, "0001"), session(20, "0002")]) == ["started 11:59:10", "started 11:59:40"])
        #expect(labels([session(3600, "0001"), session(60, "0002", name: "docs")]) == [nil, nil])
        let days = labels([session(86_400, "0001"), session(0, "0002")])
        #expect(days[0]?.contains("1 Jan") == true && days[0]?.contains("12:00") == true && days[1] == "started 12:00")
    }

    @Test func codexBinariesAreRecognised() {
        #expect(CodexSessions.isCodex(executable: "/opt/homebrew/bin/codex"))
        #expect(CodexSessions.isCodex(executable: "/x/codex-aarch64-apple-darwin"))
        #expect(!CodexSessions.isCodex(executable: "/Applications/Codex.app/Contents/MacOS/Codex"))
        #expect(!CodexSessions.isCodex(executable: "/x/codex-linux-sandbox"))
    }

    /// The real system call, on this test's own open file.
    @Test func openFilesAreListed() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let url = try fx.write("rollout-open.jsonl", lines: [meta("a")])
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        #expect(Proc.openFiles(getpid()).contains(real(url)))
    }

    @Test func hiddenCodexIsNotRead() {
        var read = false
        let out = Worker.otherSessions(ToolVisibility(hidden: [.codex]), codex: { read = true; return .init() },
                                       google: { GoogleLive() }, opencode: { [] }, copilot: { [] })
        #expect(!read && out.sessions.isEmpty)
    }
}
