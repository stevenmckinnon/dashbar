import Foundation
import Darwin

// `dashbar mcp`: a Model Context Protocol server over standard input and output, offering what the command offers
// (the status, `check` and `wait`) as three read-only tools. It reads only the status file, through the same functions
// the command uses, and writes nothing to disk. No socket and no network: the agent that starts it talks to it through
// its standard input and output, one JSON-RPC message per line.
//
// `MCPServer` takes lines in (`receive`) and hands lines out (`send`), so tests run whole sessions without a process.
// Tool calls run off the reading thread, so a long `wait` never stops the server answering `ping`, other calls or
// `notifications/cancelled`; `send` is serialised, so two messages never interleave.

public final class MCPServer {
    /// The stateless revision: no handshake; each request names it in `_meta`, and `server/discover` describes the server.
    public static let modernVersion = "2026-07-28"
    /// Revisions that open with `initialize`, newest first. A client asking for another gets the newest.
    public static let protocolVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]
    /// The first revision with `structuredContent` and `outputSchema`; older clients get text only.
    static let structuredSince = "2025-06-18"
    static let versionKey = "io.modelcontextprotocol/protocolVersion"
    static let capabilitiesKey = "io.modelcontextprotocol/clientCapabilities"
    static let serverInfoKey = "io.modelcontextprotocol/serverInfo"

    /// Which revision a request is served under: the one `initialize` agreed (or the newest of those, before any), or the
    /// stateless one when the request carries its `_meta`.
    enum Era: Equatable {
        case legacy(String)
        case modern

        var structured: Bool {
            if case .legacy(let v) = self { return v >= MCPServer.structuredSince }
            return true
        }
    }

    /// One call's cancellation: set by `notifications/cancelled` or standard input closing, and wakes its sleep.
    public final class Cancellation {
        private let lock = NSLock()
        private var cancelled = false
        private let semaphore = DispatchSemaphore(value: 0)

        public init() {}

        public var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }

        public func cancel() {
            lock.lock()
            let first = !cancelled
            cancelled = true
            lock.unlock()
            if first { semaphore.signal() }
        }

        /// Sleeps for `seconds`, or until cancelled.
        public func sleep(_ seconds: TimeInterval) {
            guard !isCancelled else { return }
            if semaphore.wait(timeout: .now() + max(0, seconds)) == .success { semaphore.signal() }
        }
    }

    let context: DashbarCLI.Context
    let read: () -> Result<StatusSnapshot, StatusReader.Failure>
    let send: (String) -> Void
    let spawn: (@escaping () -> Void) -> Void
    let sleep: (TimeInterval, Cancellation) -> Void

    private let lock = NSLock()
    /// Calls not yet answered, by request id, and whether each is a wait.
    private var running: [String: (cancellation: Cancellation, isWait: Bool)] = [:]
    private var version = MCPServer.protocolVersions[0]
    private let group = DispatchGroup()

    /// - Parameters:
    ///   - context: the reader, format, environment (`DASHBAR_STATUS_FILE`, `DASHBAR_LOCAL`), version and clock, as the
    ///     command takes them. Its `sleep` isn't used: a wait sleeps through `sleep`, so a cancel can wake it.
    ///   - local: read the local build's status (`--local`).
    ///   - send: writes one message, a line without its newline. Calls to it are serialised.
    ///   - spawn: runs a tool call off the reading thread.
    ///   - sleep: a wait's sleep between readings; the default sleeps until the time passes or the call is cancelled.
    public init(context: DashbarCLI.Context, local: Bool = false, send: @escaping (String) -> Void,
                spawn: @escaping (@escaping () -> Void) -> Void = { work in Thread.detachNewThread(work) },
                sleep: ((TimeInterval, Cancellation) -> Void)? = nil) {
        self.context = context
        self.read = DashbarCLI.statusRead(context: context, local: local || context.environment["DASHBAR_LOCAL"] == "1")
        let sendLock = NSLock()
        self.send = { line in
            sendLock.lock()
            defer { sendLock.unlock() }
            send(line)
        }
        self.spawn = spawn
        self.sleep = sleep ?? { seconds, cancellation in cancellation.sleep(seconds) }
    }

    // MARK: Messages in

    /// Handles one line from the client.
    public func receive(_ line: String) {
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.fragmentsAllowed]) else {
            return reply(error: -32700, "Parse error: the line isn't JSON.", id: nil)
        }
        guard let message = object as? [String: Any] else {
            return reply(error: -32600, "Invalid request: send one JSON-RPC object per line; batches aren't supported.", id: nil)
        }
        let id = Self.requestID(message["id"])
        guard message["jsonrpc"] as? String == "2.0" else {
            return reply(error: -32600, "Invalid request: jsonrpc must be \"2.0\".", id: id)
        }
        guard let method = message["method"] as? String else {
            // A response to a request: this server sends none, so there's nothing to match it with.
            if message["result"] != nil || message["error"] != nil { return }
            return reply(error: -32600, "Invalid request: no method.", id: id)
        }
        let params = message["params"] as? [String: Any] ?? [:]
        guard let id else { return notification(method, params: params) }

        let era: Era
        let meta = params["_meta"] as? [String: Any]
        if method != "initialize", meta?[Self.versionKey] != nil || method == "server/discover" {
            // The stateless revision: every request names its version and the client's capabilities.
            guard let asked = meta?[Self.versionKey] as? String, meta?[Self.capabilitiesKey] is [String: Any] else {
                return reply(error: -32602, "Invalid params: _meta needs \(Self.versionKey) and \(Self.capabilitiesKey).", id: id)
            }
            guard asked == Self.modernVersion else {
                return reply(error: -32022, "Unsupported protocol version", id: id,
                             data: ["supported": [Self.modernVersion] + Self.protocolVersions, "requested": asked])
            }
            era = .modern
        } else {
            lock.lock()
            era = .legacy(version)
            lock.unlock()
        }

        switch method {
        case "initialize":
            reply(result: initialize(params), id: id, era: .legacy(Self.protocolVersions[0]))
        case "server/discover":
            reply(result: discover(), id: id, era: era)
        case "ping":
            reply(result: [:], id: id, era: era)
        case "tools/list":
            var result: [String: Any] = ["tools": tools(era: era)]
            if era == .modern { result["ttlMs"] = 3_600_000; result["cacheScope"] = "public" }
            reply(result: result, id: id, era: era)
        case "tools/call":
            call(params, id: id, era: era)
        default:
            reply(error: -32601, "Method not found: \(method).", id: id)
        }
    }

    /// Standard input has closed: stops every running wait (with no reply, as a cancel), lets the other calls finish and
    /// answer, and waits up to `timeout` for them.
    public func finish(timeout: TimeInterval = 5) {
        lock.lock()
        let waits = running.values.filter(\.isWait).map(\.cancellation)
        lock.unlock()
        waits.forEach { $0.cancel() }
        _ = group.wait(timeout: .now() + timeout)
    }

    private func notification(_ method: String, params: [String: Any]) {
        guard method == "notifications/cancelled", let key = Self.key(Self.requestID(params["requestId"])) else { return }
        lock.lock()
        let call = running[key]
        lock.unlock()
        call?.cancellation.cancel()
    }

    private func initialize(_ params: [String: Any]) -> [String: Any] {
        let asked = params["protocolVersion"] as? String
        let chosen = asked.flatMap { Self.protocolVersions.contains($0) ? $0 : nil } ?? Self.protocolVersions[0]
        lock.lock()
        version = chosen
        lock.unlock()
        return [
            "protocolVersion": chosen,
            "capabilities": ["tools": ["listChanged": false]],
            "serverInfo": serverInfo,
            "instructions": Self.instructions,
        ]
    }

    private var serverInfo: [String: Any] {
        ["name": "dashbar", "title": "Dashbar", "version": context.version ?? "unknown"]
    }

    private func discover() -> [String: Any] {
        [
            "supportedVersions": [Self.modernVersion],
            "capabilities": ["tools": [String: Any]()],
            "instructions": Self.instructions,
            "ttlMs": 3_600_000,
            "cacheScope": "public",
        ]
    }

    private func call(_ params: [String: Any], id: Any, era: Era) {
        guard let name = params["name"] as? String else {
            return reply(error: -32602, "Invalid params: tools/call needs a tool name.", id: id)
        }
        guard Self.toolNames.contains(name) else {
            return reply(error: -32602, "Unknown tool: \(name). The tools are status, check and wait.", id: id)
        }
        guard let key = Self.key(id) else { return }
        let arguments = params["arguments"] as? [String: Any] ?? [:]
        let cancellation = Cancellation()
        lock.lock()
        running[key] = (cancellation, name == "wait")
        lock.unlock()
        group.enter()
        spawn { [self] in
            defer { group.leave() }
            let result = run(name, arguments, cancellation: cancellation)
            lock.lock()
            if running[key]?.cancellation === cancellation { running[key] = nil }
            let silent = cancellation.isCancelled
            lock.unlock()
            // A cancelled request gets no response.
            if !silent { reply(result: result.json(structured: era.structured), id: id, era: era) }
        }
    }

    // MARK: Messages out

    private func reply(result: [String: Any], id: Any, era: Era) {
        var result = result
        if era == .modern {
            result["resultType"] = "complete"
            result["_meta"] = [Self.serverInfoKey: serverInfo]
        }
        write(["jsonrpc": "2.0", "id": id, "result": result])
    }

    private func reply(error code: Int, _ message: String, id: Any?, data: [String: Any]? = nil) {
        var error: [String: Any] = ["code": code, "message": message]
        if let data { error["data"] = data }
        write(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": error])
    }

    private func write(_ message: [String: Any]) {
        // JSONSerialization without .prettyPrinted writes no newlines; any inside strings are escaped.
        guard let data = try? JSONSerialization.data(withJSONObject: message, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return }
        send(String(decoding: data, as: UTF8.self))
    }

    /// A request's id: a string or a number, never null or a boolean.
    static func requestID(_ value: Any?) -> Any? {
        if let s = value as? String { return s }
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return n }
        return nil
    }

    static func key(_ id: Any?) -> String? {
        if let s = id as? String { return "s:" + s }
        if let n = id as? NSNumber { return "n:" + n.stringValue }
        return nil
    }
}

// MARK: - The tools

extension MCPServer {
    static let toolNames = ["status", "check", "wait"]

    /// What a tool call returns: words for the agent, whether it's an error, and for answers the result word.
    struct ToolResult: Equatable {
        var text: String
        var isError = false
        var structured: [String: String]?
        /// `status`: the JSON object itself, as structured content.
        var json: String?

        static func error(_ text: String) -> ToolResult { ToolResult(text: text, isError: true) }
        static func answer(_ result: String, _ text: String) -> ToolResult {
            ToolResult(text: text, structured: ["result": result, "message": text])
        }

        func json(structured: Bool) -> [String: Any] {
            var out: [String: Any] = ["content": [["type": "text", "text": text]], "isError": isError]
            if structured, !isError {
                if let fields = self.structured { out["structuredContent"] = fields }
                if let json, let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) { out["structuredContent"] = object }
            }
            return out
        }
    }

    /// The command's words without its "dashbar: " and final newline.
    static func words(_ text: String) -> String {
        text.split(separator: "\n").map { line in
            line.hasPrefix("dashbar: ") ? String(line.dropFirst(9)) : String(line)
        }.joined(separator: "\n")
    }

    func run(_ name: String, _ arguments: [String: Any], cancellation: Cancellation) -> ToolResult {
        var format = context.format
        format.now = context.clock()
        switch name {
        case "status": return status(arguments, format: format)
        case "check": return check(arguments, format: format)
        default: return wait(arguments, format: format, cancellation: cancellation)
        }
    }

    private func status(_ arguments: [String: Any], format: StatusFormat) -> ToolResult {
        if let problem = Arguments(arguments, tool: "status", allowed: []).unknown { return .error(problem) }
        switch read() {
        case .failure(let failure): return .error(Self.words(DashbarCLI.failure(failure, format: format).stderr))
        case .success(let snapshot):
            let json = DashbarCLI.statusJSON(snapshot, now: format.now)
            return ToolResult(text: json, json: json)
        }
    }

    private func check(_ arguments: [String: Any], format: StatusFormat) -> ToolResult {
        let args = Arguments(arguments, tool: "check", allowed: ["limit", "needs", "account"])
        if let problem = args.unknown { return .error(problem) }
        let limit: String?, account: String?, needs: Double?
        do {
            limit = try args.string("limit", "a limit, like claude or claude/5h")
            account = try args.string("account", "an account's name")
            needs = try args.number("needs", "a percentage from 0 to 100, like 20", in: 0...100)
        } catch { return .error((error as! Arguments.Problem).message) }

        switch read() {
        // No status, Dashbar not running or an unreadable file: still one of the declared answers, as the schema says.
        case .failure(let failure): return .answer("cant-tell", Self.words(DashbarCLI.failure(failure, format: format).stderr))
        case .success(let snapshot):
            let out = DashbarCLI.check(snapshot, selector: limit.map(DashbarCLI.LimitSelector.init), account: account,
                                       needs: needs, format: format)
            switch out.code {
            case DashbarCLI.Exit.ok.rawValue: return .answer("room", Self.words(out.stdout))
            case DashbarCLI.Exit.notYet.rawValue: return .answer("not-enough", Self.words(out.stdout))
            case DashbarCLI.Exit.cantTell.rawValue: return .answer("cant-tell", Self.words(out.stderr))
            default: return .error(Self.words(out.stderr + out.stdout))
            }
        }
    }

    private func wait(_ arguments: [String: Any], format: StatusFormat, cancellation: Cancellation) -> ToolResult {
        let args = Arguments(arguments, tool: "wait", allowed: ["until", "limit", "below", "folder", "account", "timeout_seconds"])
        if let problem = args.unknown { return .error(problem) }
        let condition: DashbarCLI.WaitCondition
        let timeout: Double
        do {
            guard let until = try args.string("until", "reset, limit or idle") else {
                return .error("wait needs until: reset, limit or idle.")
            }
            let limit = try args.string("limit", "a limit, like claude/5h")
            let below = try args.number("below", "a percentage above 0 and up to 100, like 50", in: 0...100)
            let folder = try args.string("folder", "a folder's path")
            let account = try args.string("account", "an account's name")
            timeout = try args.number("timeout_seconds", "a number of seconds from 0 to 600, like 50", in: 0...600) ?? 50
            switch until {
            case "reset", "limit":
                if folder != nil { return .error("folder goes with until: idle.") }
                guard let limit else { return .error("wait until \(until) needs limit, like claude/5h.") }
                let selector = DashbarCLI.LimitSelector(limit)
                if until == "reset" {
                    if below != nil { return .error("below goes with until: limit.") }
                    guard selector.window != nil else {
                        return .error("wait until reset needs one limit with its window, like claude/5h or codex/weekly.")
                    }
                    condition = .reset(selector, account: account)
                } else {
                    guard let below else { return .error("wait until limit needs below, a percentage like 50.") }
                    guard below > 0 else { return .error("below takes a percentage above 0 and up to 100, like 50.") }
                    condition = .below(selector, account: account, percent: below)
                }
            case "idle":
                if limit != nil || below != nil || account != nil {
                    return .error("wait until idle takes only folder and timeout_seconds.")
                }
                condition = .idle(folder: folder.map(DashbarCLI.standardPath))
            default:
                return .error("until takes reset, limit or idle, not \(until).")
            }
        } catch { return .error((error as! Arguments.Problem).message) }

        let waiter = DashbarCLI.Waiter(read: read, now: context.clock, sleep: { [sleep] in sleep($0, cancellation) },
                                       isCancelled: { cancellation.isCancelled })
        let out = waiter.wait(for: condition, timeout: timeout, format: format)
        switch out.code {
        case DashbarCLI.Exit.ok.rawValue: return .answer("done", Self.words(out.stdout))
        case DashbarCLI.Exit.notYet.rawValue:
            return .answer("timed-out", Self.words(out.stderr) + " Call wait again with the same arguments to keep waiting.")
        case DashbarCLI.Exit.cantTell.rawValue, DashbarCLI.Exit.missing.rawValue, DashbarCLI.Exit.notRunning.rawValue,
             DashbarCLI.Exit.unreadable.rawValue:
            // Dashbar not there (or quitting mid-wait) is can't tell too, so the answer always fits the schema.
            return .answer("cant-tell", Self.words(out.stderr))
        default: return .error(Self.words(out.stderr + out.stdout))
        }
    }

    /// A tool call's arguments, checked one by one, with words for what's wrong.
    struct Arguments {
        struct Problem: Error { var message: String }

        var values: [String: Any]
        var unknown: String?

        init(_ values: [String: Any], tool: String, allowed: [String]) {
            self.values = values
            if let extra = values.keys.sorted().first(where: { !allowed.contains($0) }) {
                unknown = allowed.isEmpty
                    ? "\(tool) takes no arguments, so leave out \(extra)."
                    : "\(tool) takes \(allowed.joined(separator: ", ")), not \(extra)."
            }
        }

        func string(_ name: String, _ what: String) throws -> String? {
            guard let value = values[name], !(value is NSNull) else { return nil }
            guard let s = value as? String, !s.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw Problem(message: "\(name) takes \(what).")
            }
            return s
        }

        /// A JSON number, or a string like "20" or "20%".
        func number(_ name: String, _ what: String, in range: ClosedRange<Double>) throws -> Double? {
            guard let value = values[name], !(value is NSNull) else { return nil }
            var n: Double?
            if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { n = number.doubleValue }
            else if let s = value as? String { n = DashbarCLI.parsePercent(s) }
            guard let n, n.isFinite, range.contains(n) else { throw Problem(message: "\(name) takes \(what).") }
            return n
        }
    }
}

// MARK: - What the client reads

extension MCPServer {
    static let instructions = """
    Dashbar is a macOS menu bar app that watches the person's coding agents, their plan limits and dev servers. These \
    tools read the status it saves on this Mac and change nothing. Call check before heavy or parallel work, and wait \
    to hold off until a limit resets or agents finish.
    """

    static let readOnly: [String: Any] = [
        "readOnlyHint": true, "destructiveHint": false, "idempotentHint": true, "openWorldHint": false,
    ]

    static let answerSchema: [String: Any] = [
        "type": "object",
        "properties": [
            "result": ["type": "string"],
            "message": ["type": "string", "description": "The same words as the text content."],
        ],
        "required": ["result", "message"],
    ]

    static func answerSchema(_ results: [String], _ description: String) -> [String: Any] {
        var schema = answerSchema
        schema["properties"] = [
            "result": ["type": "string", "enum": results, "description": description],
            "message": ["type": "string", "description": "The same words as the text content."],
        ]
        return schema
    }

    func tools(era: Era) -> [[String: Any]] {
        let structured = era.structured
        let selector: [String: Any] = [
            "type": "string",
            "description": "A provider (claude, codex or antigravity), or a provider and a window, like claude/5h, claude/weekly or codex/5-hour.",
        ]
        let account: [String: Any] = [
            "type": "string",
            "description": "Read only this account's limits. Leave it out to read every account's; the answer names the accounts it read.",
        ]
        var list: [[String: Any]] = [
            [
                "name": "status",
                "title": "Dashbar status",
                "description": """
                What Dashbar knows right now: each agent's tool, workspace, folder and state (working, waiting for the \
                person, idle), plan limits with how much is used, when they reset and whether each is on course to run \
                out, today's tokens per tool, and local dev servers. The same JSON as `dashbar status --json`. It holds \
                no prompts, session titles, session ids or sign-ins. Use check rather than reading limits yourself when \
                deciding whether there's room for heavy work.
                """,
                "inputSchema": ["type": "object", "properties": [String: Any](), "additionalProperties": false],
                "annotations": Self.readOnly.merging(["title": "Dashbar status"]) { a, _ in a },
            ],
            [
                "name": "check",
                "title": "Check room on plan limits",
                "description": """
                Whether there's room on the person's plan limits for heavy work. Call it before heavy or parallel work, \
                like spawning several agents, a long refactor or a big test run. The result is room, not-enough or \
                cant-tell. On not-enough, tell the person which limit is short (the text says) and offer a lighter plan \
                or waiting for the reset (the wait tool can wait); never refuse the work. On cant-tell, say you couldn't \
                check the limits and don't treat it as room (the text says why, and what the person can set up). With no limit, \
                every limit counts; every account counts unless account names one.
                """,
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "limit": selector,
                        "needs": [
                            "type": "number", "minimum": 0, "maximum": 100, "default": 10,
                            "description": "How much must be left on each limit, as a percentage. 10 by default, so 90% used is too much.",
                        ],
                        "account": account,
                    ],
                    "additionalProperties": false,
                ],
                "annotations": Self.readOnly.merging(["title": "Check room on plan limits"]) { a, _ in a },
            ],
            [
                "name": "wait",
                "title": "Wait for a reset, a limit or idle agents",
                "description": """
                Waits until a plan limit resets (until: reset, with one limit and its window, like claude/5h), until \
                every chosen limit is below a share used (until: limit, with limit and below), or until no agent is \
                working (until: idle, optionally in one folder). The result is done, timed-out or cant-tell. It gives up \
                after timeout_seconds (50 by default, at most 600); on timed-out, call it again with the same arguments \
                to keep waiting. idle counts every agent, including you, so don't wait for idle in your own folder.
                """,
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "until": ["type": "string", "enum": ["reset", "limit", "idle"], "description": "What to wait for."],
                        "limit": selector.merging(["description": "For reset and limit: the limit to wait on. reset needs one limit with its window, like claude/5h."]) { _, b in b },
                        "below": [
                            "type": "number", "exclusiveMinimum": 0, "maximum": 100,
                            "description": "For limit: wait until every chosen limit is below this share used, like 50.",
                        ],
                        "folder": ["type": "string", "description": "For idle: only agents working in this folder."],
                        "account": account,
                        "timeout_seconds": [
                            "type": "number", "minimum": 0, "maximum": 600, "default": 50,
                            "description": "Give up after this many seconds. 50 by default, so a client's own time limit doesn't cut the call off.",
                        ],
                    ],
                    "required": ["until"],
                    "additionalProperties": false,
                ],
                "annotations": Self.readOnly.merging(["title": "Wait for a reset, a limit or idle agents"]) { a, _ in a },
            ],
        ]
        if structured {
            list[1]["outputSchema"] = Self.answerSchema(["room", "not-enough", "cant-tell"], "room: no chosen limit is at risk. not-enough: one is. cant-tell: Dashbar can't say.")
            list[2]["outputSchema"] = Self.answerSchema(["done", "timed-out", "cant-tell"], "done: what was waited for happened. timed-out: not yet. cant-tell: Dashbar can't say.")
        } else {
            for i in list.indices { list[i]["title"] = nil }
        }
        return list
    }
}

// MARK: - Standard input and output

extension MCPServer {
    public static let help = """
    Usage: dashbar mcp [--local]

    Runs a Model Context Protocol server on standard input and output, for an agent to start. Its tools are status,
    check and wait, the same as the commands. It reads only the status Dashbar saves, sends nothing over a network and
    stops when standard input closes.
    """

    /// `dashbar mcp`: serves until standard input closes, then returns 0. `arguments` are the command's, `mcp` included.
    public static func runOverStdio(arguments: [String], context: DashbarCLI.Context) -> Int32 {
        var local = false
        for arg in arguments where arg != "mcp" {
            switch arg {
            case "--local": local = true
            case "-h", "--help", "help":
                FileHandle.standardOutput.write(Data((help + "\n").utf8))
                return DashbarCLI.Exit.ok.rawValue
            default:
                let problem = arg.hasPrefix("-") ? "\(arg) isn't an option of dashbar mcp." : "dashbar mcp takes no \(arg)."
                FileHandle.standardError.write(Data("dashbar: \(problem) Run dashbar mcp --help to see what it takes.\n".utf8))
                return DashbarCLI.Exit.usage.rawValue
            }
        }
        // A client that goes away mid-reply must not kill the server with SIGPIPE; the write just fails.
        signal(SIGPIPE, SIG_IGN)
        let server = MCPServer(context: context, local: local, send: { line in
            let bytes = Array((line + "\n").utf8)
            var offset = 0
            while offset < bytes.count {
                let n = bytes[offset...].withUnsafeBytes { Darwin.write(STDOUT_FILENO, $0.baseAddress, $0.count) }
                if n > 0 { offset += n } else if n < 0 && errno == EINTR { continue } else { return }
            }
        })
        while let line = readLine(strippingNewline: true) { server.receive(line) }
        server.finish()
        return DashbarCLI.Exit.ok.rawValue
    }
}
