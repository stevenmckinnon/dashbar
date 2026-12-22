import Foundation
import Testing
@testable import DashbarStatus

/// `dashbar mcp`: whole sessions through `MCPServer`, a line in and lines out, on fixture status files and a fake clock.
@Suite struct MCPServerTests {
    static let now = DashbarCLITests.now
    static let fixture = DashbarCLITests.fixture
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("dashbar-mcp-\(UUID().uuidString)")

    static var format: StatusFormat {
        StatusFormat(now: now, timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "en_GB"), isAlive: { _ in true })
    }

    /// One session: what the server sent, as parsed messages.
    final class Session {
        let lock = NSLock()
        var raw: [String] = []
        var server: MCPServer!

        init(home: URL, running: Bool = true, clock: @escaping () -> Date = { MCPServerTests.now },
             spawn: ((@escaping () -> Void) -> Void)? = nil,
             sleep: ((TimeInterval, MCPServer.Cancellation) -> Void)? = nil) {
            let reader = StatusReader(home: home, isRunning: { pid, _ in running && pid == 4242 })
            let context = DashbarCLI.Context(reader: reader, format: MCPServerTests.format, environment: [:],
                                             version: "1.2.3 (Dashbar)", clock: clock, sleep: { _ in })
            server = MCPServer(context: context, send: { [unowned self] line in
                lock.lock(); raw.append(line); lock.unlock()
            }, spawn: spawn ?? { $0() }, sleep: sleep)
        }

        func send(_ message: [String: Any]) {
            let data = try! JSONSerialization.data(withJSONObject: message)
            server.receive(String(decoding: data, as: UTF8.self))
        }

        func request(_ id: Any, _ method: String, _ params: [String: Any]? = nil) {
            var m: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method]
            if let params { m["params"] = params }
            send(m)
        }

        func call(_ id: Any, _ tool: String, _ arguments: [String: Any] = [:]) {
            request(id, "tools/call", ["name": tool, "arguments": arguments])
        }

        var messages: [[String: Any]] {
            lock.lock(); defer { lock.unlock() }
            return raw.map { try! JSONSerialization.jsonObject(with: Data($0.utf8)) as! [String: Any] }
        }

        func response(_ id: Int) -> [String: Any]? {
            messages.first { ($0["id"] as? NSNumber)?.intValue == id && !($0["id"] is String) }
        }

        func result(_ id: Int) -> [String: Any]? { response(id)?["result"] as? [String: Any] }

        /// Waits up to 5 seconds for the response to `id`, sent from another thread.
        func awaitResponse(_ id: Int) -> Bool {
            let deadline = Date().addingTimeInterval(5)
            while response(id) == nil && Date() < deadline { Thread.sleep(forTimeInterval: 0.005) }
            return response(id) != nil
        }
        func errorCode(_ id: Int) -> Int? { (response(id)?["error"] as? [String: Any])?["code"] as? Int }

        /// A tools/call result: its text, whether it's an error, and its result word.
        func tool(_ id: Int) -> (text: String, isError: Bool, result: String?)? {
            guard let r = result(id), let content = r["content"] as? [[String: Any]], content.count == 1,
                  content[0]["type"] as? String == "text", let text = content[0]["text"] as? String else { return nil }
            let structured = r["structuredContent"] as? [String: Any]
            return (text, r["isError"] as? Bool ?? false, structured?["result"] as? String)
        }
    }

    func save(_ snapshot: StatusSnapshot = Self.fixture) throws {
        let url = StatusSnapshot.fileURL(appName: "Dashbar", home: home)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try StatusSnapshot.encoder().encode(snapshot).write(to: url)
    }

    /// The command's own output for the same file.
    func command(_ args: [String]) -> DashbarCLI.Output {
        let reader = StatusReader(home: home, isRunning: { pid, _ in pid == 4242 })
        return DashbarCLI.run(args, context: .init(reader: reader, format: Self.format, environment: [:]))
    }

    // MARK: Lifecycle

    @Test func initializeWithAKnownVersion() throws {
        let s = Session(home: home)
        s.request(1, "initialize", ["protocolVersion": "2025-06-18", "capabilities": [:], "clientInfo": ["name": "test", "version": "1"]])
        s.send(["jsonrpc": "2.0", "method": "notifications/initialized"])
        let r = try #require(s.result(1))
        #expect(r["protocolVersion"] as? String == "2025-06-18")
        #expect((r["serverInfo"] as? [String: Any])?["name"] as? String == "dashbar")
        #expect((r["serverInfo"] as? [String: Any])?["version"] as? String == "1.2.3 (Dashbar)")
        let capabilities = try #require(r["capabilities"] as? [String: Any])
        #expect(Set(capabilities.keys) == ["tools"])
        #expect(r["instructions"] is String)
        #expect(r["resultType"] == nil)
        #expect(s.messages.count == 1, "the notification gets no reply")
    }

    @Test func initializeWithAnUnknownVersionGetsTheNewest() throws {
        let s = Session(home: home)
        s.request(1, "initialize", ["protocolVersion": "2099-01-01", "capabilities": [:]])
        #expect(s.result(1)?["protocolVersion"] as? String == "2025-11-25")
    }

    @Test func statelessRequestsCarryTheirVersion() throws {
        try save()
        defer { try? FileManager.default.removeItem(at: home) }
        let s = Session(home: home)
        let meta: [String: Any] = ["io.modelcontextprotocol/protocolVersion": "2026-07-28",
                                   "io.modelcontextprotocol/clientCapabilities": [:]]
        s.request(1, "server/discover", ["_meta": meta])
        let d = try #require(s.result(1))
        #expect(d["supportedVersions"] as? [String] == ["2026-07-28"])
        #expect(d["resultType"] as? String == "complete")
        #expect(d["cacheScope"] as? String == "public" && d["ttlMs"] is Int)
        #expect(((d["_meta"] as? [String: Any])?["io.modelcontextprotocol/serverInfo"] as? [String: Any])?["name"] as? String == "dashbar")

        s.request(2, "tools/list", ["_meta": meta])
        #expect(s.result(2)?["resultType"] as? String == "complete")
        #expect(s.result(2)?["ttlMs"] is Int)
        s.request(3, "tools/call", ["name": "check", "arguments": [:], "_meta": meta])
        #expect(s.tool(3)?.result == "room")
        #expect(s.result(3)?["resultType"] as? String == "complete")

        // An unknown version, and a request missing the client's capabilities.
        s.request(4, "tools/list", ["_meta": ["io.modelcontextprotocol/protocolVersion": "2030-01-01",
                                               "io.modelcontextprotocol/clientCapabilities": [:]]])
        #expect(s.errorCode(4) == -32022)
        let data = (s.response(4)?["error"] as? [String: Any])?["data"] as? [String: Any]
        #expect(data?["requested"] as? String == "2030-01-01")
        #expect((data?["supported"] as? [String])?.contains("2026-07-28") == true)
        s.request(5, "server/discover", ["_meta": ["io.modelcontextprotocol/protocolVersion": "2026-07-28"]])
        #expect(s.errorCode(5) == -32602)
    }

    @Test func pingAndUnknownMethods() {
        let s = Session(home: home)
        s.request(1, "ping")
        #expect(s.result(1)?.isEmpty == true)
        s.request(2, "resources/list")
        #expect(s.errorCode(2) == -32601)
        s.send(["jsonrpc": "2.0", "method": "notifications/something", "params": ["x": 1]])
        s.send(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": 99]])
        #expect(s.messages.count == 2, "notifications get no reply")
        s.request("abc", "ping")
        #expect(s.messages.last?["id"] as? String == "abc")
    }

    @Test func malformedLinesGetAnErrorAndTheServerCarriesOn() {
        let s = Session(home: home)
        s.server.receive("{not json")
        s.server.receive("[{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"ping\"}]")
        s.server.receive("{\"jsonrpc\":\"1.0\",\"id\":3,\"method\":\"ping\"}")
        s.server.receive("   ")
        s.request(4, "ping")
        let m = s.messages
        #expect(m.count == 4)
        #expect((m[0]["error"] as? [String: Any])?["code"] as? Int == -32700)
        #expect(m[0]["id"] is NSNull)
        #expect((m[1]["error"] as? [String: Any])?["code"] as? Int == -32600)
        #expect(s.errorCode(3) == -32600)
        #expect(s.result(4) != nil)
        #expect(s.raw.allSatisfy { !$0.contains("\n") })
    }

    // MARK: tools/list

    @Test func listsThreeReadOnlyTools() throws {
        let s = Session(home: home)
        s.request(1, "initialize", ["protocolVersion": "2025-11-25", "capabilities": [:]])
        s.request(2, "tools/list")
        let tools = try #require(s.result(2)?["tools"] as? [[String: Any]])
        #expect(tools.map { $0["name"] as? String } == ["status", "check", "wait"])
        for tool in tools {
            #expect((tool["description"] as? String)?.isEmpty == false)
            let schema = try #require(tool["inputSchema"] as? [String: Any])
            #expect(schema["type"] as? String == "object")
            let properties = try #require(schema["properties"] as? [String: Any])
            #expect(schema["additionalProperties"] as? Bool == false)
            for key in schema["required"] as? [String] ?? [] { #expect(properties[key] != nil) }
            for (_, property) in properties { #expect((property as? [String: Any])?["type"] is String) }
            let annotations = try #require(tool["annotations"] as? [String: Any])
            #expect(annotations["readOnlyHint"] as? Bool == true)
            #expect(annotations["destructiveHint"] as? Bool == false)
            #expect(annotations["openWorldHint"] as? Bool == false)
        }
        let check = try #require(tools[1]["outputSchema"] as? [String: Any])
        #expect(((check["properties"] as? [String: Any])?["result"] as? [String: Any])?["enum"] as? [String] == ["room", "not-enough", "cant-tell"])
        let wait = try #require(tools[2]["outputSchema"] as? [String: Any])
        #expect(((wait["properties"] as? [String: Any])?["result"] as? [String: Any])?["enum"] as? [String] == ["done", "timed-out", "cant-tell"])
        #expect(tools[0]["outputSchema"] == nil)
        // The descriptions carry the skill's guidance.
        #expect((tools[1]["description"] as? String)?.contains("never refuse the work") == true)
        #expect((tools[2]["description"] as? String)?.contains("don't wait for idle in your own folder") == true)
        #expect((tools[0]["description"] as? String)?.contains("no prompts, session titles, session ids or sign-ins") == true)
    }

    @Test func olderClientsGetTextOnly() throws {
        try save()
        defer { try? FileManager.default.removeItem(at: home) }
        let s = Session(home: home)
        s.request(1, "initialize", ["protocolVersion": "2025-03-26", "capabilities": [:]])
        s.request(2, "tools/list")
        let tools = try #require(s.result(2)?["tools"] as? [[String: Any]])
        #expect(tools.allSatisfy { $0["outputSchema"] == nil && $0["title"] == nil })
        s.call(3, "check")
        #expect(s.result(3)?["structuredContent"] == nil)
        #expect(s.tool(3)?.text.hasPrefix("There's room") == true)
    }

    // MARK: status

    @Test func statusIsWhatTheCommandPrints() throws {
        try save()
        defer { try? FileManager.default.removeItem(at: home) }
        let s = Session(home: home)
        s.call(1, "status")
        let out = command(["status", "--json"])
        #expect(out.code == 0)
        let tool = try #require(s.tool(1))
        #expect(!tool.isError)
        #expect(tool.text + "\n" == out.stdout)
        let structured = try #require(s.result(1)?["structuredContent"] as? NSDictionary)
        let expected = try #require(try JSONSerialization.jsonObject(with: Data(out.stdout.utf8)) as? NSDictionary)
        #expect(structured == expected)
    }

    /// Dashbar not running, never run or its file unreadable: status is a tool error (there's no status to give), while
    /// check and wait still answer cant-tell, as their output schema promises, under both protocol eras.
    @Test func withoutDashbarCheckAndWaitCantTell() throws {
        try save()
        defer { try? FileManager.default.removeItem(at: home) }
        let notRunning = "Dashbar isn't running, so there's nothing current to show (last update 1m ago). Open Dashbar and try again."
        let s = Session(home: home, running: false)
        s.call(1, "status")
        s.call(2, "check")
        s.call(3, "wait", ["until": "idle"])
        s.call(4, "wait", ["until": "limit", "limit": "claude/5h", "below": 50])
        let status = try #require(s.tool(1))
        #expect(status.isError && status.text == notRunning)
        #expect(s.result(1)?["structuredContent"] == nil)
        for id in 2...4 {
            let tool = try #require(s.tool(id))
            #expect(!tool.isError, "\(id)")
            #expect(tool.result == "cant-tell", "\(id)")
            #expect(tool.text == notRunning, "\(id)")
            #expect((s.result(id)?["structuredContent"] as? [String: Any])?["message"] as? String == notRunning)
        }
        let meta: [String: Any] = ["io.modelcontextprotocol/protocolVersion": "2026-07-28",
                                   "io.modelcontextprotocol/clientCapabilities": [:]]
        s.request(5, "tools/call", ["name": "check", "arguments": [:], "_meta": meta])
        #expect(s.tool(5)?.result == "cant-tell")
        #expect(s.result(5)?["resultType"] as? String == "complete")

        let missing = Session(home: home.appendingPathComponent("nothing"))
        missing.call(6, "status")
        #expect(missing.tool(6)?.isError == true)
        #expect(missing.tool(6)?.text.contains("hasn't saved a status yet") == true)
        missing.call(7, "check")
        #expect(missing.tool(7)?.result == "cant-tell")
        #expect(missing.tool(7)?.text.contains("hasn't saved a status yet") == true)
        missing.call(8, "wait", ["until": "reset", "limit": "claude/5h"])
        #expect(missing.tool(8)?.result == "cant-tell")

        let url = StatusSnapshot.fileURL(appName: "Dashbar", home: home)
        try Data("not json".utf8).write(to: url)
        let unreadable = Session(home: home)
        unreadable.call(9, "check")
        #expect(unreadable.tool(9)?.result == "cant-tell")
        #expect(unreadable.tool(9)?.text.hasPrefix("Can't read ") == true)
    }

    // MARK: check

    @Test func checkAnswersAsTheCommandDoes() throws {
        var stale = Self.fixture
        stale.limits[0].stale = true
        try save()
        defer { try? FileManager.default.removeItem(at: home) }
        let s = Session(home: home)
        s.call(1, "check")
        #expect(s.tool(1)?.result == "room")
        #expect(s.tool(1)?.text == MCPServer.words(command(["check"]).stdout))
        #expect(s.tool(1)?.text.hasPrefix("There's room: the tightest limit is Claude 5-hour at 55%. It's on course to be about 97% used at reset") == true)

        s.call(2, "check", ["limit": "claude/5h", "needs": 50])
        let notEnough = try #require(s.tool(2))
        #expect(notEnough.result == "not-enough" && !notEnough.isError)
        #expect(notEnough.text == MCPServer.words(command(["check", "claude/5h", "--needs", "50"]).stdout))
        #expect(notEnough.text.hasPrefix("Claude 5-hour at 55%: 45% left, less than the 50% asked for"))
        #expect((s.result(2)?["structuredContent"] as? [String: Any])?["message"] as? String == notEnough.text)

        s.call(3, "check", ["limit": "nope"])
        #expect(s.tool(3)?.result == "cant-tell")
        #expect(s.tool(3)?.isError == false)
        #expect(s.tool(3)?.text == MCPServer.words(command(["check", "nope"]).stderr))

        try save(stale)
        s.call(4, "check", ["limit": "claude"])
        #expect(s.tool(4)?.result == "cant-tell")
        #expect(s.tool(4)?.text.contains("earlier reading") == true)
    }

    @Test func badArgumentsSayWhatToPass() throws {
        try save()
        defer { try? FileManager.default.removeItem(at: home) }
        let s = Session(home: home)
        let cases: [(String, [String: Any], String)] = [
            ("check", ["needs": 150], "needs takes a percentage from 0 to 100, like 20."),
            ("check", ["needs": true], "needs takes a percentage from 0 to 100, like 20."),
            ("check", ["limit": 5], "limit takes a limit, like claude or claude/5h."),
            ("check", ["window": "5h"], "check takes limit, needs, account, not window."),
            ("status", ["json": true], "status takes no arguments, so leave out json."),
            ("wait", [:], "wait needs until: reset, limit or idle."),
            ("wait", ["until": "soon"], "until takes reset, limit or idle, not soon."),
            ("wait", ["until": "limit", "limit": "claude/5h"], "wait until limit needs below, a percentage like 50."),
            ("wait", ["until": "reset"], "wait until reset needs limit, like claude/5h."),
            ("wait", ["until": "reset", "limit": "claude"], "wait until reset needs one limit with its window, like claude/5h or codex/weekly."),
            ("wait", ["until": "idle", "below": 5], "wait until idle takes only folder and timeout_seconds."),
            ("wait", ["until": "idle", "timeout_seconds": 601], "timeout_seconds takes a number of seconds from 0 to 600, like 50."),
        ]
        for (i, c) in cases.enumerated() {
            s.call(i + 1, c.0, c.1)
            let tool = try #require(s.tool(i + 1))
            #expect(tool.isError, "\(c)")
            #expect(tool.text == c.2)
        }
        // Numbers may come as strings.
        s.call(100, "check", ["needs": "50%", "limit": "claude/5h"])
        #expect(s.tool(100)?.result == "not-enough")
        // An unknown tool is a protocol error.
        s.call(101, "delete")
        #expect(s.errorCode(101) == -32602)
        s.request(102, "tools/call", ["arguments": [:]])
        #expect(s.errorCode(102) == -32602)
    }

    // MARK: wait

    @Test func waitDoneAndTimedOut() throws {
        try save()
        defer { try? FileManager.default.removeItem(at: home) }
        var clock = Self.now
        var slept: [TimeInterval] = []
        let s = Session(home: home, clock: { clock }, sleep: { seconds, _ in
            slept.append(seconds)
            clock = clock.addingTimeInterval(seconds)
        })
        s.call(1, "wait", ["until": "limit", "limit": "claude/5h", "below": 60])
        #expect(s.tool(1)?.result == "done")
        #expect(s.tool(1)?.text == "Claude 5-hour is at 55%, below 60%.")

        s.call(2, "wait", ["until": "limit", "limit": "claude/5h", "below": 50])
        let timedOut = try #require(s.tool(2))
        #expect(timedOut.result == "timed-out" && !timedOut.isError)
        #expect(timedOut.text == "Gave up after 50s: Claude 5-hour is still at 55%. Call wait again with the same arguments to keep waiting.")
        #expect(slept.reduce(0, +) == 50)

        s.call(3, "wait", ["until": "limit", "limit": "nope", "below": 50])
        #expect(s.tool(3)?.result == "cant-tell")

        slept = []
        s.call(4, "wait", ["until": "idle", "folder": "/Users/demo/Development/storefront-web", "timeout_seconds": 6])
        #expect(s.tool(4)?.result == "timed-out")
        #expect(slept == [3, 3])
        s.call(5, "wait", ["until": "idle", "folder": "/Users/demo/Development/notes-ios"])
        #expect(s.tool(5)?.text == "No agents are working in /Users/demo/Development/notes-ios.")
    }

    @Test func waitSeesTheFileChange() throws {
        try save()
        defer { try? FileManager.default.removeItem(at: home) }
        var lower = Self.fixture
        lower.limits[0].limits[0].usedPercent = 20
        var clock = Self.now
        var polls = 0
        let s = Session(home: home, clock: { clock }, sleep: { [self] seconds, _ in
            clock = clock.addingTimeInterval(seconds)
            polls += 1
            if polls == 2 { try? save(lower) }
        })
        s.call(1, "wait", ["until": "limit", "limit": "claude/5h", "below": 50, "timeout_seconds": 600])
        #expect(s.tool(1)?.result == "done")
        #expect(s.tool(1)?.text == "Claude 5-hour is at 20%, below 50%.")
        #expect(polls == 2)
    }

    /// A wait runs off the reading thread: the server answers a ping meanwhile, and a cancel stops the wait with no reply.
    @Test func pingWhileWaitingThenCancel() throws {
        try save()
        defer { try? FileManager.default.removeItem(at: home) }
        let sleeping = DispatchSemaphore(value: 0)
        let s = Session(home: home, spawn: { work in Thread.detachNewThread(work) }, sleep: { _, cancellation in
            sleeping.signal()
            cancellation.sleep(60)   // the clock stands still, so only a cancel ends this wait
        })
        s.call(7, "wait", ["until": "limit", "limit": "claude/5h", "below": 50, "timeout_seconds": 600])
        #expect(sleeping.wait(timeout: .now() + 5) == .success)
        s.request(8, "ping")
        s.call(9, "check")
        #expect(s.result(8) != nil)
        #expect(s.awaitResponse(9), "another call runs while the wait does")
        let started = Date()
        s.send(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": 7, "reason": "test"]])
        s.server.finish(timeout: 5)
        #expect(Date().timeIntervalSince(started) < 2)
        #expect(s.response(7) == nil, "a cancelled request gets no response")
        #expect(s.tool(9)?.result == "room")
    }

    @Test func closingStandardInputStopsAWait() throws {
        try save()
        defer { try? FileManager.default.removeItem(at: home) }
        let sleeping = DispatchSemaphore(value: 0)
        let s = Session(home: home, spawn: { work in Thread.detachNewThread(work) }, sleep: { _, cancellation in
            sleeping.signal()
            cancellation.sleep(60)
        })
        s.call("w", "wait", ["until": "reset", "limit": "claude/5h"])
        #expect(sleeping.wait(timeout: .now() + 5) == .success)
        // A call sent just before standard input closes still gets its answer.
        s.call(2, "status")
        let started = Date()
        s.server.finish(timeout: 5)
        #expect(Date().timeIntervalSince(started) < 2)
        #expect(s.messages.count == 1)
        #expect(s.tool(2)?.isError == false)
    }

    @Test func realSleepWakesOnCancel() {
        let c = MCPServer.Cancellation()
        // Its own thread: on a small CI machine the other tests can fill the global queue and hold this up for seconds.
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: 0.1)
            c.cancel()
        }
        let started = Date()
        c.sleep(30)
        #expect(Date().timeIntervalSince(started) < 5)
        #expect(c.isCancelled)
        c.sleep(30)   // returns at once once cancelled
        #expect(Date().timeIntervalSince(started) < 5)
    }
}
