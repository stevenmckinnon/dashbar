import AppKit
import Foundation
import Testing
@testable import Dashbar

// MARK: - Formatting

@Suite struct FormattingTests {
    @Test func tokenCounts() {
        #expect(Fmt.tokens(999) == "999")
        #expect(Fmt.tokens(1_234) == "1.2K")
        #expect(Fmt.tokens(12_345) == "12K")
        #expect(Fmt.tokens(1_500_000) == "1.5M")
        #expect(Fmt.tokens(25_000_000) == "25M")
        #expect(Fmt.tokens(2_340_000_000) == "2.34B")
    }

    @Test func modelNames() {
        #expect(Fmt.model("claude-opus-5-5") == "Opus 5.5")
        #expect(Fmt.model("claude-sonnet-4-5-20250929") == "Sonnet 4.5")
        #expect(Fmt.model("claude-haiku-5-5") == "Haiku 5.5")
        #expect(Fmt.model("gpt-5-codex") == "gpt-5-codex")
    }

    @Test func worktreesCollapseToTheirRepo() {
        #expect(Fmt.project(fromCwd: "/Users/x/dev/app/.claude/worktrees/festive-yalow-0d796e") == "app")
        #expect(Fmt.root(fromCwd: "/Users/x/dev/app/.claude/worktrees/festive-yalow-0d796e") == "/Users/x/dev/app")
        #expect(Fmt.project(fromCwd: "/Users/x/dev/app") == "app")
    }

    @Test func rootWalksUpToTheNearestGitFolder() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let repo = try fx.dir("monorepo")
        try fx.dir("monorepo/.git")
        let pkg = try fx.dir("monorepo/apps/web")
        #expect(Fmt.root(fromCwd: pkg.path) == repo.path)
    }

    @Test func bytesSplitIntoValueAndUnit() {
        let (value, unit) = Fmt.bytesSplit(47_100_000_000)
        #expect(value == "47.1")
        #expect(unit == "GB")
    }
}

// MARK: - Claude Code usage

@Suite struct ClaudeUsageTests {
    @Test func streamedLinesCountOnceAtTheirLargestUsage() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("-Users-x-dev-app/s1.jsonl", lines: [
            // One message written per content block, usage growing as it streams.
            Fixture.claude(id: "m1", request: "r1", input: 5, output: 10, cacheRead: 100),
            Fixture.claude(id: "m1", request: "r1", input: 5, output: 50, cacheRead: 100),
            // Synthetic placeholder messages are not real usage.
            Fixture.claude(id: "m2", model: "<synthetic>", output: 999),
            Fixture.claude(id: "m3", request: "r3", input: 1, output: 7, cacheWrite: 20),
            ["type": "user", "timestamp": Fixture.now, "message": ["role": "user", "content": "hi"]],
        ])
        let s = ClaudeUsageScanner(root: fx.root).scan()
        #expect(s.found)
        #expect(s.today.input == 6)
        #expect(s.today.output == 57)
        #expect(s.today.cacheRead == 100)
        #expect(s.today.cacheWrite == 20)
        #expect(s.today.messages == 2)
        #expect(s.topProjects.first?.name == "app")
        #expect(s.topModels.first?.name == "Opus 5.5")
        #expect(s.sessions24 == 1)
        #expect(s.warning == nil)
    }

    @Test func rescansOnlyReadAppendedLines() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let file = try fx.write("-p/s1.jsonl", lines: [Fixture.claude(id: "a", output: 10)])
        let scanner = ClaudeUsageScanner(root: fx.root)
        #expect(scanner.scan().today.output == 10)
        try fx.append(file, lines: [Fixture.claude(id: "b", output: 5)])
        let s = scanner.scan()
        #expect(s.today.output == 15)
        #expect(s.today.messages == 2)
    }

    @Test func subagentTranscriptsCount() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("-p/s1.jsonl", lines: [Fixture.claude(id: "a", output: 10)])
        try fx.write("-p/s1/subagents/agent-1.jsonl", lines: [Fixture.claude(id: "b", output: 4, sidechain: true)])
        #expect(ClaudeUsageScanner(root: fx.root).scan().today.output == 14)
    }

    @Test func missingFolderReportsNotFound() {
        let s = ClaudeUsageScanner(root: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")).scan()
        #expect(!s.found)
        #expect(s.warning == nil)
    }

    @Test func unrecognisedFormatRaisesAWarningInsteadOfZero() throws {
        let fx = try Fixture(); defer { fx.remove() }
        // Lines that mention output_tokens but no longer have the message.usage shape.
        let changed: [[String: Any]] = (0..<25).map { i in
            ["type": "assistant", "timestamp": Fixture.now, "turn": ["id": "t\(i)", "tokens": ["output_tokens": 10]]]
        }
        try fx.write("-p/s1.jsonl", lines: changed)
        let s = ClaudeUsageScanner(root: fx.root).scan()
        #expect(s.today.total == 0)
        #expect(s.warning?.contains("Claude Code") == true)
    }
}

// MARK: - Codex usage

@Suite struct CodexUsageTests {
    @Test func cumulativeEventsBecomeDeltasAndDuplicatesDontDoubleCount() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("2026/11/06/rollout-1.jsonl", lines: [
            ["timestamp": Fixture.now, "type": "session_meta", "payload": ["cwd": "/Users/x/dev/api"]],
            ["timestamp": Fixture.now, "type": "turn_context", "payload": ["model": "gpt-5-codex"]],
            ["timestamp": Fixture.now, "type": "event_msg", "payload": ["type": "token_count", "info": NSNull()]],
            Fixture.codexTokens(input: 1_000, cached: 400, output: 100),
            Fixture.codexTokens(input: 1_000, cached: 400, output: 100), // repeated, unchanged
            Fixture.codexTokens(input: 2_500, cached: 1_400, output: 300, rateUsed: 42),
        ])
        let scanner = CodexUsageScanner(root: fx.root)
        let s = scanner.scan()
        #expect(s.today.input == 1_100)      // 2,500 total input minus 1,400 cached
        #expect(s.today.cacheRead == 1_400)
        #expect(s.today.output == 300)
        #expect(s.today.messages == 2)
        #expect(s.topProjects.first?.name == "api")
        #expect(s.topModels.first?.name == "gpt-5-codex")
        #expect(scanner.limits.first?.usedPercent == 42)
        #expect(scanner.limits.first?.label == "5-hour")
        #expect(s.warning == nil)
    }
}

// MARK: - Live sessions and context

@Suite struct SessionTests {
    @Test func onlyLiveProcessesAreListedAndWorkingSortsFirst() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let me = Int(ProcessInfo.processInfo.processIdentifier)
        let now = Date().timeIntervalSince1970 * 1000
        try JSONSerialization.data(withJSONObject: [
            "pid": me, "sessionId": "idle", "cwd": "/Users/x/dev/a", "status": "idle", "statusUpdatedAt": now, "name": "Idle one",
        ]).write(to: fx.root.appendingPathComponent("1.json"))
        try JSONSerialization.data(withJSONObject: [
            "pid": me, "sessionId": "busy", "cwd": "/Users/x/dev/b", "status": "busy", "statusUpdatedAt": now - 5_000,
        ]).write(to: fx.root.appendingPathComponent("2.json"))
        try JSONSerialization.data(withJSONObject: [
            "pid": 999_999, "sessionId": "dead", "cwd": "/Users/x/dev/c", "status": "busy",
        ]).write(to: fx.root.appendingPathComponent("3.json"))

        let sessions = ClaudeSessions.read(dir: fx.root)
        #expect(sessions.map(\.id) == ["busy", "idle"])
        #expect(sessions.first?.name == "b")            // falls back to the folder name
        #expect(sessions.last?.name == "Idle one")
    }

    @Test func contextComesFromTheLastMainThreadTurn() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("-p/abc.jsonl", lines: [
            Fixture.claude(id: "1", input: 10, output: 10, cacheRead: 1_000),
            Fixture.claude(id: "2", input: 1_000, output: 500, cacheRead: 150_000),
            Fixture.claude(id: "3", input: 1, output: 1, cacheRead: 5, sidechain: true), // subagent, ignored
        ])
        let ctx = ContextReader(projects: fx.root).read([session(id: "abc")])["abc"]
        #expect(ctx?.used == 151_500)
        #expect(ctx?.window == 1_000_000)               // Opus 5.5 has a 1M window
    }

    @Test func windowSizeFollowsTheModel() {
        for m in ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-fable-5-1", "claude-opus-4-6", "claude-sonnet-4-6"] {
            #expect(ContextInfo.window(model: m, used: 1_000) == 1_000_000, "\(m)")
        }
        for m in ["claude-haiku-4-5", "claude-sonnet-4-5", "claude-opus-4-5-20251101", "claude-3-7-sonnet-20250219"] {
            #expect(ContextInfo.window(model: m, used: 1_000) == 200_000, "\(m)")
        }
        #expect(ContextInfo.window(model: "claude-sonnet-4-5[1m]", used: 1_000) == 1_000_000)
        #expect(ContextInfo.window(model: "claude-sonnet-4-5", used: 250_000) == 1_000_000)
    }

    @Test func usagePastTwoHundredThousandImpliesTheLargeWindow() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("-p/big.jsonl", lines: [Fixture.claude(id: "1", input: 10, cacheRead: 450_000)])
        let ctx = ContextReader(projects: fx.root).read([session(id: "big")])["big"]
        #expect(ctx?.window == 1_000_000)
        #expect(abs((ctx?.fraction ?? 0) - 0.45) < 0.001)
    }
}

// MARK: - Workspaces

@Suite struct WorkspaceTests {
    @Test func sessionsAndServersGroupByRepoWithWorkingFirst() {
        let sessions = [
            session(id: "1", root: "/dev/zeta", busy: false),
            session(id: "2", root: "/dev/alpha", busy: false),
            session(id: "3", root: "/dev/zeta", busy: true),
        ]
        var server = Listener(pid: 42, port: 3000, command: "node", address: "*")
        server.root = "/dev/alpha"
        var otherPort = Listener(pid: 42, port: 3001, command: "node", address: "*")
        otherPort.root = "/dev/alpha"
        server.memory = 100; otherPort.memory = 100

        let ws = Workspace.build(sessions: sessions, servers: [server, otherPort])
        #expect(ws.map(\.name) == ["zeta", "alpha"])
        #expect(ws[0].isBusy)
        #expect(ws[1].ports == [3000, 3001])
        #expect(ws[1].memory == 100)      // one process, counted once
    }

    @Test func filterMatchesNamesSessionsAndPorts() {
        var server = Listener(pid: 1, port: 5173, command: "node", address: "*")
        server.root = "/dev/site"
        let w = Workspace(root: "/dev/site", sessions: [session(id: "1", root: "/dev/site", name: "Fix the header")], servers: [server])
        #expect(w.matches("site"))
        #expect(w.matches("header"))
        #expect(w.matches(":517"))
        #expect(!w.matches("api"))
    }
}

// MARK: - Clean-up

@Suite struct CleanupTests {
    @Test func findsCachesAndSkipsHiddenFolders() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let modules = try fx.dir("app/node_modules/react")
        try Data(count: 1_500_000).write(to: modules.appendingPathComponent("blob"))
        let hidden = try fx.dir(".cache/node_modules")
        try Data(count: 1_500_000).write(to: hidden.appendingPathComponent("blob"))
        let tiny = try fx.dir("small/.next")
        try Data(count: 10).write(to: tiny.appendingPathComponent("blob"))

        let items = Cleanup.scan(roots: [fx.root], includeDerivedData: false)
        #expect(items.count == 1)                       // hidden skipped, sub-1 MB dropped
        #expect(items.first?.kind == "node_modules")
        #expect(items.first?.project == "app")
        #expect((items.first?.size ?? 0) >= 1_500_000)
    }
}

// MARK: - Helpers

private func session(id: String, root: String = "/dev/app", busy: Bool = false, name: String? = nil) -> LiveSession {
    LiveSession(id: id, pid: 1, name: name ?? id, cwd: root, status: busy ? "busy" : "idle",
                since: Date(), entrypoint: "cli", root: root)
}

// MARK: - Saved scan progress

@Suite struct PersistenceTests {
    @Test func relaunchFromSavedProgressMatchesAndOnlyReadsNewLines() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let logs = try fx.dir("logs")
        let file = try fx.write("logs/-p/s1.jsonl", lines: [Fixture.claude(id: "a", output: 10), Fixture.claude(id: "b", output: 20)])
        let cache = fx.root.appendingPathComponent("cache.json")

        let first = ClaudeUsageScanner(root: logs, cache: cache)
        let before = first.scan()
        first.save()

        let relaunched = ClaudeUsageScanner(root: logs, cache: cache)
        #expect(relaunched.scan().today == before.today)          // nothing re-read, nothing lost
        try fx.append(file, lines: [Fixture.claude(id: "c", output: 5)])
        #expect(relaunched.scan().today.output == 35)
    }

    @Test func restartMidStreamDoesNotDoubleCountTheMessage() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let logs = try fx.dir("logs")
        let file = try fx.write("logs/-p/s1.jsonl", lines: [Fixture.claude(id: "m", request: "r", output: 10)])
        let cache = fx.root.appendingPathComponent("cache.json")
        let first = ClaudeUsageScanner(root: logs, cache: cache)
        _ = first.scan()
        first.save()
        // The same message keeps streaming after the restart.
        try fx.append(file, lines: [Fixture.claude(id: "m", request: "r", output: 40)])
        let s = ClaudeUsageScanner(root: logs, cache: cache).scan()
        #expect(s.today.output == 40)
        #expect(s.today.messages == 1)
    }

    @Test func savedProgressForADifferentFolderIsIgnored() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let a = try fx.dir("a"), b = try fx.dir("b")
        try fx.write("a/-p/s.jsonl", lines: [Fixture.claude(id: "x", output: 10)])
        try fx.write("b/-p/s.jsonl", lines: [Fixture.claude(id: "y", output: 3)])
        let cache = fx.root.appendingPathComponent("cache.json")
        let scanA = ClaudeUsageScanner(root: a, cache: cache)
        _ = scanA.scan(); scanA.save()
        #expect(ClaudeUsageScanner(root: b, cache: cache).scan().today.output == 3)
    }

    @Test func corruptOrOldCacheStartsFresh() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let logs = try fx.dir("logs")
        try fx.write("logs/-p/s.jsonl", lines: [Fixture.claude(id: "x", output: 10)])
        let cache = fx.root.appendingPathComponent("cache.json")
        try Data("{not json".utf8).write(to: cache)
        #expect(ClaudeUsageScanner(root: logs, cache: cache).scan().today.output == 10)
    }

    @Test func codexProgressSurvivesARelaunch() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let logs = try fx.dir("logs")
        let file = try fx.write("logs/r.jsonl", lines: [
            ["timestamp": Fixture.now, "type": "turn_context", "payload": ["model": "gpt-5-codex"]],
            Fixture.codexTokens(input: 1_000, cached: 0, output: 100, rateUsed: 10),
        ])
        let cache = fx.root.appendingPathComponent("codex.json")
        let first = CodexUsageScanner(root: logs, cache: cache)
        _ = first.scan(); first.save()
        try fx.append(file, lines: [Fixture.codexTokens(input: 1_500, cached: 0, output: 160)])
        let again = CodexUsageScanner(root: logs, cache: cache)
        let s = again.scan()
        #expect(s.today.input == 1_500)                  // cumulative carried over: only the +500 is new
        #expect(s.today.output == 160)
        #expect(s.topModels.first?.name == "gpt-5-codex")
        #expect(again.limits.first?.usedPercent == 10)
    }
}

// MARK: - Process inspection (libproc)

@Suite struct ProcTests {
    @Test func seesAListeningSocketWithItsPort() throws {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #expect(fd >= 0)
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        addr.sin_port = 0 // any free port
        let bound = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        #expect(bound == 0)
        #expect(listen(fd, 1) == 0)
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) } }
        let port = Int(UInt16(bigEndian: addr.sin_port))

        let sockets = Proc.listeningSockets(getpid())
        #expect(sockets.contains(Proc.ListeningSocket(port: port, address: "127.0.0.1")))
    }

    @Test func readsThisProcessesDetails() {
        let me = getpid()
        #expect(Proc.allPIDs().contains(me))
        #expect(Proc.path(me) != nil)
        #expect(!Proc.name(me).isEmpty)
        #expect(Proc.residentBytes(me) > 0)
        #expect(Proc.cwd(me) == FileManager.default.currentDirectoryPath)
        #expect(Proc.commandLine(me)?.isEmpty == false)
    }

    @Test func agentToolsAreRecognisedByExecutableName() {
        let found = AgentProcesses.read(executables: ["/usr/local/bin/codex", "/opt/homebrew/bin/codex", "/bin/zsh",
                                                      "/Applications/Cursor.app/Contents/MacOS/Cursor"])
        #expect(found.map(\.name) == ["Codex", "Cursor"])
        #expect(found.first?.count == 2)
    }

    @Test func supersetIsRecognised() {
        let found = AgentProcesses.read(executables: ["/Applications/Superset.app/Contents/MacOS/Superset"])
        #expect(found.map(\.name) == ["Superset"])
    }

    @Test func t3CodeShowsOnceEvenThoughItRunsItsBinaryTwice() {
        let app = "/Applications/T3 Code (Beta).app/Contents/MacOS/T3 Code (Beta)"
        let found = AgentProcesses.read(executables: [app, app,
            "/Applications/T3 Code (Beta).app/Contents/Frameworks/T3 Code (Beta) Helper.app/Contents/MacOS/T3 Code (Beta) Helper"])
        #expect(found.map(\.name) == ["T3 Code"])
        #expect(found.first?.count == 1)
    }
}

// MARK: - The app a session runs in

@Suite struct HostAppTests {
    @Test func anAppsOwnExecutableIsItsBundleAndAHelperInsideAnotherAppIsNot() {
        #expect(HostApp.mainBundle(of: "/Applications/T3 Code (Beta).app/Contents/MacOS/T3 Code (Beta)") == "/Applications/T3 Code (Beta).app")
        #expect(HostApp.mainBundle(of: "/Applications/T3 Code (Beta).app/Contents/Frameworks/T3 Code (Beta) Helper.app/Contents/MacOS/T3 Code (Beta) Helper") == nil)
        #expect(HostApp.mainBundle(of: "/Users/me/.local/share/claude/versions/2.1.318") == nil)
        #expect(HostApp.mainBundle(of: "/bin/zsh") == nil)
    }

    @Test func theNearestAppAboveTheSessionWins() {
        // claude in T3 Code: the CLI, run by T3 Code's helper, run by T3 Code
        #expect(HostApp.nearest(in: [
            "/Users/me/.local/share/claude/versions/2.1.318",
            "/Applications/T3 Code (Beta).app/Contents/Frameworks/T3 Code (Beta) Helper.app/Contents/MacOS/T3 Code (Beta) Helper",
            "/Applications/T3 Code (Beta).app/Contents/MacOS/T3 Code (Beta)",
        ]) == "/Applications/T3 Code (Beta).app")
        // claude in VS Code's terminal, where VS Code itself was started from Ghostty
        #expect(HostApp.nearest(in: [
            "/Users/me/.local/share/claude/versions/2.1.318", "/bin/zsh",
            "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper (Plugin).app/Contents/MacOS/Code Helper (Plugin)",
            "/Applications/Visual Studio Code.app/Contents/MacOS/Electron",
            "/Applications/Ghostty.app/Contents/MacOS/ghostty",
        ]) == "/Applications/Visual Studio Code.app")
        // under tmux: no app at all
        #expect(HostApp.nearest(in: ["/Users/me/.local/share/claude/versions/2.1.318", "/bin/zsh", "/opt/homebrew/bin/tmux"]) == nil)
    }

    @Test func orcaOpensTheSessionsWorkspaceWithItsOwnCommand() {
        let all: (String) -> Bool = { _ in true }
        #expect(OrcaJump.command(bundleID: "com.stablyai.orca", bundle: "/Applications/Orca.app", root: "/Users/me/orca/workspaces/shop/main web", exists: all)
                == OrcaJump.Command(executable: "/Applications/Orca.app/Contents/Resources/bin/orca",
                                    arguments: ["worktree", "activate", "--worktree", "path:/Users/me/orca/workspaces/shop/main web", "--json"]))
        // any other app, an Orca without the command, or a root that isn't a path: just bring the app forward
        #expect(OrcaJump.command(bundleID: "com.t3tools.t3code", bundle: "/Applications/T3 Code.app", root: "/Users/me/x", exists: all) == nil)
        #expect(OrcaJump.command(bundleID: "com.stablyai.orca", bundle: "/Applications/Orca.app", root: "/Users/me/x", exists: { _ in false }) == nil)
        #expect(OrcaJump.command(bundleID: "com.stablyai.orca", bundle: "/Applications/Orca.app", root: "", exists: all) == nil)
    }

    @Test func orcaTerminalPanesResolveToOrcaNotItsBackgroundDaemon() {
        let daemon = "/Users/me/Library/Application Support/orca/daemon-host/macos/terminal-host-abc/app.noindex/Orca Agents.app/Contents/MacOS/Orca Agents"
        let claude = "/Users/me/.local/bin/claude"
        // a pane: claude, zsh, login, the daemon (which has no parent)
        let here = FileManager.default.temporaryDirectory.path   // any folder that exists stands in for Orca.app
        #expect(HostApp.nearest(in: [claude, "/bin/zsh", "/usr/bin/login", daemon], orcaApp: here) == here)
        // Orca not installed: no host, so the editor fallback applies instead of opening the daemon
        #expect(HostApp.nearest(in: [claude, "/bin/zsh", "/usr/bin/login", daemon], orcaApp: "/nonexistent/Orca.app") == nil)
        // a chat session runs under Orca's own provider executable: Orca itself, untouched
        #expect(HostApp.nearest(in: [claude, "/Applications/Orca.app/Contents/MacOS/orca-provider-exec", daemon]) == "/Applications/Orca.app")
        // another app that happens to be called Orca Agents is left alone
        #expect(HostApp.nearest(in: ["/Applications/Orca Agents.app/Contents/MacOS/Orca Agents"], orcaApp: here) == "/Applications/Orca Agents.app")
    }
}

// MARK: - Reading the sign-in with the security tool

@Suite struct SecurityToolOutputTests {
    @Test func trailingNewlineIsDroppedAndTheSignInParses() {
        let json = #"{"claudeAiOauth":{"accessToken":"fixture-token","expiresAt":1800000000000,"subscriptionType":"max","rateLimitTier":"default_claude_max_20x"}}"#
        let out = ClaudePlanLimits.trimmedOutput(Data((json + "\n").utf8))
        #expect(out == Data(json.utf8))
        let creds = out.flatMap(ClaudePlanLimits.parseCredentials)
        #expect(creds?.token == "fixture-token")
        #expect(creds?.plan == "Max 20x")
        #expect(creds?.expiresAt == Date(timeIntervalSince1970: 1_800_000_000))
    }

    @Test func emptyOutputIsNothing() {
        #expect(ClaudePlanLimits.trimmedOutput(Data("\n".utf8)) == nil)
        #expect(ClaudePlanLimits.trimmedOutput(Data()) == nil)
    }
}

// MARK: - Waiting out plan limit failures

@Suite struct PlanLimitBackoffTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func retryAfterReadsSecondsOrADate() {
        #expect(ClaudePlanLimits.retryAfter("120", now: now) == 120)
        #expect(ClaudePlanLimits.retryAfter(" 30 ", now: now) == 30)
        let date = "Fri, 15 Jan 2027 08:05:00 GMT"   // 1_800_000_000 is 08:00:00 that day
        #expect(ClaudePlanLimits.retryAfter(date, now: now) == 300)
        #expect(ClaudePlanLimits.retryAfter("soon", now: now) == nil)
        #expect(ClaudePlanLimits.retryAfter(nil, now: now) == nil)
    }

    @Test func backoffDoublesUpToHalfAnHourAndHonoursTheServer() {
        #expect(ClaudePlanLimits.backoff(failures: 1, retryAfter: nil) == 120)
        #expect(ClaudePlanLimits.backoff(failures: 2, retryAfter: nil) == 240)
        #expect(ClaudePlanLimits.backoff(failures: 3, retryAfter: nil) == 480)
        #expect(ClaudePlanLimits.backoff(failures: 10, retryAfter: nil) == 1800)
        #expect(ClaudePlanLimits.backoff(failures: 1, retryAfter: 900) == 900)
        #expect(ClaudePlanLimits.backoff(failures: 1, retryAfter: 5) == 60)   // never sooner than a minute
    }

    @Test func aRateLimitKeepsTheLastGoodLimits() {
        let good = ClaudePlanLimits.Result(limits: [RateLimit(label: "5-hour", usedPercent: 40, resetsAt: now.addingTimeInterval(3600), window: 5 * 3600)],
                                           plan: "Pro", fetchedAt: now.addingTimeInterval(-180))
        let limited = ClaudePlanLimits.Result(plan: "Pro", problem: ClaudePlanLimits.rateLimitedMessage, transient: true)
        let shown = ClaudePlanLimits.keepingLastGood(good, limited, now: now)
        #expect(shown.problem == nil)
        #expect(shown.limits.first?.usedPercent == 40)
        #expect(shown.stale == .rateLimited)
    }

    @Test func keptLimitsWhoseWindowHasResetAreDropped() {
        let good = ClaudePlanLimits.Result(limits: [
            RateLimit(label: "5-hour", usedPercent: 100, resetsAt: now.addingTimeInterval(-60), window: 5 * 3600),
            RateLimit(label: "Weekly", usedPercent: 30, resetsAt: now.addingTimeInterval(86400), window: 7 * 86400),
        ], plan: "Max 5x", fetchedAt: now.addingTimeInterval(-3000))
        let limited = ClaudePlanLimits.Result(plan: "Max 5x", problem: ClaudePlanLimits.rateLimitedMessage, transient: true)
        let shown = ClaudePlanLimits.keepingLastGood(good, limited, now: now)
        #expect(shown.limits.map(\.label) == ["Weekly"])
        #expect(shown.stale == .rateLimited)
        // Every window over: nothing left worth keeping, so the problem shows.
        let allOver = ClaudePlanLimits.Result(limits: [good.limits[0]], plan: "Max 5x")
        #expect(ClaudePlanLimits.keepingLastGood(allOver, limited, now: now).problem == ClaudePlanLimits.rateLimitedMessage)
    }

    @Test func withNothingToKeepTheProblemShows() {
        let limited = ClaudePlanLimits.Result(problem: ClaudePlanLimits.rateLimitedMessage, transient: true)
        #expect(ClaudePlanLimits.keepingLastGood(nil, limited, now: now).problem == ClaudePlanLimits.rateLimitedMessage)
    }

    @Test @MainActor func theWaitingNoteKeepsItsFirstSentence() {
        #expect(OverviewLimitView.firstSentence(ClaudePlanLimits.rateLimitedMessage)
                == "Claude is limiting how often plan usage can be read.")
        #expect(OverviewLimitView.firstSentence("One sentence.") == "One sentence.")
    }

    typealias Shared = ClaudePlanLimits.Shared
    var reading: [RateLimit] { [RateLimit(label: "5-hour", usedPercent: 40, resetsAt: now.addingTimeInterval(3600), window: 5 * 3600)] }

    @Test func anotherCopysRecentReadingIsUsedInsteadOfAsking() {
        let fresh = Shared(fetchedAt: now.addingTimeInterval(-90), plan: "Pro", limits: reading)
        #expect(fresh.decide(now: now, force: false) == .useShared)
        #expect(fresh.decide(now: now, force: true) == .fetch)            // Retry wants newer than 90s
        let justNow = Shared(fetchedAt: now.addingTimeInterval(-20), plan: "Pro", limits: reading)
        #expect(justNow.decide(now: now, force: true) == .useShared)
        let old = Shared(fetchedAt: now.addingTimeInterval(-300), plan: "Pro", limits: reading)
        #expect(old.decide(now: now, force: false) == .fetch)
    }

    @Test func anotherCopysBackoffIsWaitedOut() {
        let waiting = Shared(fetchedAt: now.addingTimeInterval(-600), limits: reading, retryAt: now.addingTimeInterval(120))
        #expect(waiting.decide(now: now, force: true) == .wait(now.addingTimeInterval(120)))
        let over = Shared(fetchedAt: now.addingTimeInterval(-600), limits: reading, retryAt: now.addingTimeInterval(-1))
        #expect(over.decide(now: now, force: false) == .fetch)
    }

    @Test func theSharedFileRoundTrips() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let url = fx.root.appendingPathComponent("caches/claude-plan.json")
        Shared(fetchedAt: now, plan: "Pro", limits: reading, retryAt: now.addingTimeInterval(60)).save(to: url)
        let back = try #require(Shared.load(from: url))
        #expect(back.plan == "Pro")
        #expect(back.limits.first?.usedPercent == 40)
        #expect(back.retryAt == now.addingTimeInterval(60))
        #expect(Shared.load(from: fx.root.appendingPathComponent("missing.json")) == nil)
    }

    @Test func aProblemTheUserMustFixIsNeverHidden() {
        let good = ClaudePlanLimits.Result(limits: [RateLimit(label: "5-hour", usedPercent: 40, resetsAt: now, window: 5 * 3600)])
        let signIn = ClaudePlanLimits.Result(problem: "Claude didn't accept the sign-in.", needsSignIn: true)
        #expect(ClaudePlanLimits.keepingLastGood(good, signIn, now: now).problem == "Claude didn't accept the sign-in.")
    }
}

// MARK: - Waiting for you

/// The sign-in refresh's timeout, with a stand-in for `zsh -ilc "claude …"`: a shell whose child outlives it unless the
/// whole group is stopped. An interactive zsh ignores SIGTERM, so the stand-ins can ignore it too. Never runs `claude`.
@Suite struct SignInRefreshTimeoutTests {
    func isGone(_ pid: pid_t) -> Bool {
        // An orphan is reaped by launchd soon after it dies; give it a moment.
        for _ in 0..<40 {
            if kill(pid, 0) != 0 { return true }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return false
    }

    @Test(arguments: ["", "trap '' TERM; "])
    func theTimeoutStopsTheShellAndItsChild(_ setup: String) throws {
        let fx = try Fixture(); defer { fx.remove() }
        let pids = fx.root.appendingPathComponent("pids")
        let started = Date()
        let outcome = ClaudePlanLimits.runInOwnGroup(
            "/bin/sh", ["-c", "\(setup)/bin/sleep 600 & echo $$ $! > '\(pids.path)'; wait; /bin/sleep 600"],
            directory: fx.root.path, timeout: 1, grace: 0.3)
        #expect(outcome == .timedOut)
        #expect(Date().timeIntervalSince(started) < 10)
        let both = try String(contentsOf: pids, encoding: .utf8).split(separator: " ")
            .compactMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        try #require(both.count == 2)
        for pid in both {
            let gone = isGone(pid)
            #expect(gone, "process \(pid) kept running after the timeout")
            if !gone { kill(pid, SIGKILL) }
        }
    }

    @Test func anExitBeforeTheTimeoutReportsItsStatus() {
        #expect(ClaudePlanLimits.runInOwnGroup("/bin/sh", ["-c", "exit 0"], directory: "/", timeout: 10) == .exited(0))
        #expect(ClaudePlanLimits.runInOwnGroup("/bin/sh", ["-c", "exit 3"], directory: "/", timeout: 10) == .exited(3))
        #expect(ClaudePlanLimits.runInOwnGroup("/nonexistent/zsh", [], directory: "/", timeout: 10) == .couldNotStart)
    }
}

@Suite struct WaitingTests {
    func live(_ id: String, _ status: String, waitingFor: String? = nil) -> LiveSession {
        LiveSession(id: id, pid: 1, name: id, cwd: "/dev/\(id)", status: status, since: Date(), entrypoint: "cli",
                    root: "/dev/\(id)", waitingFor: waitingFor)
    }

    @Test func aWaitingSessionIsReadFromItsFileAndSortsFirst() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let me = Int(ProcessInfo.processInfo.processIdentifier)
        let now = Date().timeIntervalSince1970 * 1000
        try JSONSerialization.data(withJSONObject: [
            "pid": me, "sessionId": "busy", "cwd": "/Users/x/dev/a", "status": "busy", "statusUpdatedAt": now,
        ]).write(to: fx.root.appendingPathComponent("1.json"))
        try JSONSerialization.data(withJSONObject: [   // the shape Claude Code writes when it stops to ask
            "pid": me, "sessionId": "asks", "cwd": "/Users/x/dev/b", "status": "waiting",
            "waitingFor": "permission prompt", "statusUpdatedAt": now - 60_000,
        ]).write(to: fx.root.appendingPathComponent("2.json"))
        let sessions = ClaudeSessions.read(dir: fx.root)
        #expect(sessions.map(\.id) == ["asks", "busy"])
        #expect(sessions.first?.isWaiting == true)
        #expect(sessions.first?.isBusy == false)
        #expect(sessions.first?.waitingLabel == "Needs permission")
    }

    @Test func labelsFollowWhatItIsWaitingFor() {
        #expect(live("a", "waiting", waitingFor: "permission prompt").waitingSentence == "Claude needs permission")
        #expect(live("a", "waiting", waitingFor: "input needed").waitingLabel == "Needs input")
        #expect(live("a", "waiting", waitingFor: "dialog open").waitingSentence == "Claude is waiting for you")
        #expect(live("a", "waiting").waitingLabel == "Waiting for you")
    }

    @Test func workspacesWithAWaitingAgentComeFirst() {
        let ws = Workspace.build(sessions: [live("busy", "busy"), live("asks", "waiting")], servers: [])
        #expect(ws.map(\.name) == ["asks", "busy"])
        #expect(ws.first?.isWaiting == true)
    }

    @Test func stoppingToAskIsNotFinishing() {
        var t = SessionTransitions()
        let start = Date(timeIntervalSince1970: 1_000)
        _ = t.update([live("s", "idle")], now: start)                            // baseline
        #expect(t.update([live("s", "busy")], now: start.addingTimeInterval(1)).isEmpty)
        let asks = t.update([live("s", "waiting", waitingFor: "permission prompt")], now: start.addingTimeInterval(60))
        #expect(asks == [.waiting(id: "s")])                                     // not "finished"
        #expect(t.update([live("s", "waiting")], now: start.addingTimeInterval(61)).isEmpty)   // once per ask
        #expect(t.update([live("s", "busy")], now: start.addingTimeInterval(90)).isEmpty)      // answered: work resumes
        let done = t.update([live("s", "idle")], now: start.addingTimeInterval(121))
        #expect(done == [.finished(id: "s", after: 120)])                        // timed from when the work began
    }

    @Test func sessionsAlreadyWaitingAtLaunchDontNotify() {
        var t = SessionTransitions()
        #expect(t.update([live("s", "waiting")], now: Date()).isEmpty)
    }

    @Test func shortTurnsDontCountAsFinished() {
        var t = SessionTransitions()
        let start = Date(timeIntervalSince1970: 1_000)
        _ = t.update([], now: start)
        _ = t.update([live("s", "busy")], now: start)
        #expect(t.update([live("s", "idle")], now: start.addingTimeInterval(3)).isEmpty)
        _ = t.update([live("s", "busy")], now: start.addingTimeInterval(10))
        #expect(t.update([live("s", "idle")], now: start.addingTimeInterval(16)) == [.finished(id: "s", after: 6)])
    }
}

// MARK: - Plan limit alerts

@Suite struct LimitAlertTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    /// A 5-hour window with `left` seconds to go.
    func fiveHour(_ used: Double, left: TimeInterval) -> RateLimit {
        RateLimit(label: "5-hour", usedPercent: used, resetsAt: now.addingTimeInterval(left), window: 5 * 3600)
    }

    @Test func nearlyUsedFiresOnceAt80Percent() {
        let limit = fiveHour(82, left: 600)   // nearly the end of the window, so it's on pace, not running out
        let first = LimitAlerts.check(provider: "Claude", limits: [limit], sent: [], now: now)
        #expect(first.map(\.kind) == [.nearlyUsed])
        #expect(first.first?.title == "Claude 5-hour")
        #expect(first.first?.body == "82% used. It resets in 10m.")
        let again = LimitAlerts.check(provider: "Claude", limits: [limit], sent: Set(first.map(\.sentKey)), now: now)
        #expect(again.isEmpty)
    }

    @Test func belowTheThresholdAndOnPaceSaysNothing() {
        #expect(LimitAlerts.check(provider: "Codex", limits: [fiveHour(40, left: 2.5 * 3600)], sent: [], now: now).isEmpty)
    }

    @Test func onlyEscalates() {
        let nearly = LimitAlerts.check(provider: "Claude", limits: [fiveHour(85, left: 600)], sent: [], now: now)
        let sent = Set(nearly.map(\.sentKey))
        let usedUp = LimitAlerts.check(provider: "Claude", limits: [fiveHour(100, left: 300)], sent: sent, now: now)
        #expect(usedUp.map(\.kind) == [.usedUp])
        #expect(usedUp.first?.body == "Used up. It resets in 5m.")
        // After "used up", a reading back under 100% (rounding, a late sample) doesn't send "nearly used" again.
        let after = LimitAlerts.check(provider: "Claude", limits: [fiveHour(90, left: 240)],
                                      sent: sent.union(usedUp.map(\.sentKey)), now: now)
        #expect(after.isEmpty)
    }

    @Test func runsOutWaitsForAQuarterOfTheWindow() {
        // 10% of the window gone and already 30% used: on course to run out, but too early to say.
        let early = fiveHour(30, left: 4.5 * 3600)
        #expect(LimitAlerts.kind(for: early, now: now) == nil)
        // Half the window gone and 70% used: 28% an hour, so the last 30% lasts ~64m, 1h 25m before the reset.
        let later = fiveHour(70, left: 2.5 * 3600)
        let alerts = LimitAlerts.check(provider: "Codex", limits: [later], sent: [], now: now)
        #expect(alerts.map(\.kind) == [.runsOut])
        #expect(alerts.first?.body.hasPrefix("At this rate it runs out at") == true)
        #expect(alerts.first?.body.hasSuffix(", 1h 25m before it resets.") == true)
    }

    @Test func aNewWindowStartsAfresh() {
        let sent = Set(LimitAlerts.check(provider: "Claude", limits: [fiveHour(85, left: 600)], sent: [], now: now).map(\.sentKey))
        let next = fiveHour(85, left: 5 * 3600 - 60)   // the window after: a new reset time
        #expect(LimitAlerts.check(provider: "Claude", limits: [next], sent: sent, now: now).map(\.kind) == [.nearlyUsed])
    }

    @Test func readingsThatDriftBySecondsAreTheSameWindow() {
        let sent = Set(LimitAlerts.check(provider: "Codex", limits: [fiveHour(85, left: 600)], sent: [], now: now).map(\.sentKey))
        #expect(LimitAlerts.check(provider: "Codex", limits: [fiveHour(86, left: 607)], sent: sent, now: now).isEmpty)
    }

    @Test func noResetTimeNoAlert() {
        let limit = RateLimit(label: "Weekly", usedPercent: 95, resetsAt: nil, window: 7 * 86400)
        #expect(LimitAlerts.check(provider: "Claude", limits: [limit], sent: [], now: now).isEmpty)
    }

    @Test func pruneForgetsWindowsThatHaveReset() {
        let old = LimitAlerts.check(provider: "Claude", limits: [fiveHour(85, left: 600)], sent: [], now: now).map(\.sentKey)
        let kept = LimitAlerts.prune(Set(old), now: now)
        #expect(kept == Set(old))
        #expect(LimitAlerts.prune(Set(old), now: now.addingTimeInterval(3 * 3600)).isEmpty)
    }

    @Test func durationsReadNaturally() {
        #expect(Fmt.duration(30) == "less than a minute")
        #expect(Fmt.duration(45 * 60) == "45m")
        #expect(Fmt.duration(2 * 3600) == "2h")
        #expect(Fmt.duration(2 * 3600 + 5 * 60) == "2h 5m")
        #expect(Fmt.duration(3 * 86400 + 4 * 3600) == "3d 4h")
    }

    @Test func limitAlertClaimsHoldNoNames() {
        let key = LimitAlerts.claimKey("Claude (Work)|5-hour|2000000#3")
        #expect(key.hasPrefix("limit-") && !key.contains("Work") && key.count == "limit-".count + 8)
        #expect(key == LimitAlerts.claimKey("Claude (Work)|5-hour|2000000#3"))   // the same in every copy
    }
}

// MARK: - Plan limit resets

@Suite struct LimitResetTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var resetAt: Date { start.addingTimeInterval(3600) }
    func fiveHour(_ used: Double, resetsAt: Date?) -> RateLimit {
        RateLimit(label: "5-hour", usedPercent: used, resetsAt: resetsAt, window: 5 * 3600)
    }

    /// Follows a used-up window at `start`, then checks again at `later` with `reading`.
    func usedUpThen(_ reading: [RateLimit], at later: Date, provider: String = "Claude") -> [LimitReset] {
        let first = LimitResets.check(provider: provider, limits: [fiveHour(100, resetsAt: resetAt)], followed: [], now: start)
        #expect(first.resets.isEmpty)
        return LimitResets.check(provider: provider, limits: reading, followed: first.followed, now: later).resets
    }

    @Test func aUsedUpLimitThatResetsSaysSoOnce() {
        let after = resetAt.addingTimeInterval(120)
        let next = fiveHour(3, resetsAt: resetAt.addingTimeInterval(5 * 3600))
        let first = LimitResets.check(provider: "Claude", limits: [fiveHour(100, resetsAt: resetAt)], followed: [], now: start)
        let reset = LimitResets.check(provider: "Claude", limits: [next], followed: first.followed, now: after)
        #expect(reset.resets.map(\.title) == ["Claude 5-hour"])
        #expect(reset.resets.first?.body == "It has reset. You can pick up where you left off.")
        #expect(reset.followed.isEmpty)
        // Once per window: the next check has nothing to say.
        #expect(LimitResets.check(provider: "Claude", limits: [next], followed: reset.followed, now: after).resets.isEmpty)
    }

    @Test func theResetTimeAloneIsEnoughEvenBeforeANewReading() {
        // Codex only reports a new reading when it next runs; the old window still ended at its reset time.
        #expect(usedUpThen([fiveHour(100, resetsAt: resetAt)], at: resetAt.addingTimeInterval(90)).count == 1)
        #expect(usedUpThen([], at: resetAt.addingTimeInterval(90)).count == 1)
    }

    @Test func waitsForTheResetAndAMinuteMore() {
        #expect(usedUpThen([fiveHour(100, resetsAt: resetAt)], at: resetAt.addingTimeInterval(-60)).isEmpty)
        #expect(usedUpThen([fiveHour(100, resetsAt: resetAt)], at: resetAt.addingTimeInterval(30)).isEmpty)
    }

    @Test func aLimitThatWasNeverUsedUpNeverAnnouncesItsReset() {
        let first = LimitResets.check(provider: "Claude", limits: [fiveHour(95, resetsAt: resetAt)], followed: [], now: start)
        #expect(first.followed.isEmpty)
        let later = LimitResets.check(provider: "Claude", limits: [fiveHour(0, resetsAt: resetAt.addingTimeInterval(5 * 3600))],
                                      followed: first.followed, now: resetAt.addingTimeInterval(120))
        #expect(later.resets.isEmpty)
    }

    @Test func aResetTimeThatMovesLaterIsStillTheSameWindow() {
        // The reading drifts by seconds: one followed window, not two.
        let first = LimitResets.check(provider: "Codex", limits: [fiveHour(100, resetsAt: resetAt)], followed: [], now: start)
        let drifted = LimitResets.check(provider: "Codex", limits: [fiveHour(100, resetsAt: resetAt.addingTimeInterval(40))],
                                        followed: first.followed, now: start.addingTimeInterval(60))
        #expect(drifted.followed.count == 1)
        // Past the first reset time but the window, now ending later, is still used up: not yet.
        let moved = fiveHour(100, resetsAt: resetAt.addingTimeInterval(10 * 60))
        #expect(usedUpThen([moved], at: resetAt.addingTimeInterval(120), provider: "Codex").isEmpty)
    }

    @Test func theNextWindowAlreadyUsedUpIsNotAReset() {
        let next = fiveHour(100, resetsAt: resetAt.addingTimeInterval(5 * 3600))
        #expect(usedUpThen([next], at: resetAt.addingTimeInterval(2 * 3600)).isEmpty)
    }

    @Test func aResetLongAgoIsOldNews() {
        // Dashbar was quit when it reset, and opens again the next day.
        let later = resetAt.addingTimeInterval(LimitResets.staleAfter + 60)
        let result = LimitResets.check(provider: "Claude", limits: [], followed: ["Claude|5-hour@\(Int(resetAt.timeIntervalSince1970))"], now: later)
        #expect(result.resets.isEmpty && result.followed.isEmpty)
        // A few hours after is still worth saying: it was seen used up before Dashbar quit.
        #expect(usedUpThen([], at: resetAt.addingTimeInterval(3 * 3600)).count == 1)
    }

    @Test func otherProvidersAndAccountsAreLeftAlone() {
        let saved: Set<String> = ["Claude (Work)|5-hour@\(Int(resetAt.timeIntervalSince1970))", "Codex|Weekly@\(Int(resetAt.timeIntervalSince1970))"]
        let result = LimitResets.check(provider: "Claude", limits: [], followed: saved, now: resetAt.addingTimeInterval(120))
        #expect(result.resets.isEmpty)
        #expect(result.followed == saved)
        let work = LimitResets.check(provider: "Claude (Work)", limits: [], followed: saved, now: resetAt.addingTimeInterval(120))
        #expect(work.resets.map(\.title) == ["Claude (Work) 5-hour"])
        #expect(!work.resets[0].claimKey.contains("Work"))
    }

    @Test func pruneDropsOldNewsAndJunk() {
        let fresh = "Codex|Weekly@\(Int(resetAt.timeIntervalSince1970))"
        let old = "Codex|5-hour@\(Int(start.timeIntervalSince1970) - 86400)"
        #expect(LimitResets.prune([fresh, old, "nonsense"], now: start) == [fresh])
    }

    @Test func onlyOneCopyPostsAReset() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dashbar-claims-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let resets = usedUpThen([], at: resetAt.addingTimeInterval(120))
        // The release and a local build each follow the same window and see it reset.
        var posted: [String] = []
        LimitResets.deliver(resets, claims: AnnouncementClaims(folder: folder)) { posted.append("release: " + $0.title) }
        LimitResets.deliver(resets, claims: AnnouncementClaims(folder: folder)) { posted.append("local: " + $0.title) }
        #expect(posted == ["release: Claude 5-hour"])
    }
}

// MARK: - Window visibility

@Suite struct SurfaceVisibilityTests {
    /// The store only reacts when "is anything visible" flips, so each report returns whether it did.
    private func report(_ v: inout SurfaceVisibility, _ visible: Bool, _ surface: String) -> Bool {
        v.set(visible, surface: surface)
    }

    @Test func theStoreOnlyReactsWhenTheFirstWindowOpensOrTheLastCloses() {
        var v = SurfaceVisibility()
        let panelOpens = report(&v, true, "panel")        // first window opens: updates start
        let popoutOpens = report(&v, true, "popout")      // a second one changes nothing
        let panelCloses = report(&v, false, "panel")      // closing the panel must not pause the popout
        #expect(panelOpens)
        #expect(!popoutOpens)
        #expect(!panelCloses)
        #expect(v.anyVisible)
        let popoutCloses = report(&v, false, "popout")    // the last one closes: updates can slow down
        #expect(popoutCloses)
        #expect(!v.anyVisible)
    }

    @Test func repeatedReportsAreHarmless() {
        var v = SurfaceVisibility()
        let neverOpened = report(&v, false, "panel")      // closing something that never opened
        let opens = report(&v, true, "panel")
        let again = report(&v, true, "panel")             // onAppear and the occlusion callback both report
        let closes = report(&v, false, "panel")
        #expect(!neverOpened)
        #expect(opens)
        #expect(!again)
        #expect(closes)
    }

    /// The first run checks the menu bar panel itself opened, so the popout being open must not count.
    @Test func eachWindowIsTrackedOnItsOwn() {
        var v = SurfaceVisibility()
        _ = report(&v, true, "window")
        #expect(!v.isVisible("panel"))
        _ = report(&v, true, "panel")
        #expect(v.isVisible("panel"))
        _ = report(&v, false, "panel")
        #expect(!v.isVisible("panel"))
        #expect(v.isVisible("window"))
    }
}

// MARK: - Plan limits (experimental Claude, parsing only)

@Suite struct PlanLimitTests {
    @Test func parsesUsageWindowsInAStableOrder() {
        let json = """
        {"seven_day": {"utilization": 28.0, "resets_at": "2026-11-10T09:00:00Z"},
         "five_hour": {"utilization": 62, "resets_at": "2026-11-06T22:40:00.000Z"},
         "seven_day_opus": {"utilization": 4.5, "resets_at": null},
         "extra_usage": null}
        """
        let limits = ClaudePlanLimits.parse(Data(json.utf8))
        #expect(limits.map(\.label) == ["5-hour", "Weekly", "Weekly · Opus"])
        #expect(limits[0].usedPercent == 62)
        #expect(limits[0].resetsAt != nil)
        #expect(limits[2].resetsAt == nil)
    }

    @Test func readsPerModelWeeklyLimitsFromTheLimitsList() {
        let json = """
        {"five_hour": {"utilization": 10, "resets_at": "2026-11-27T15:00:00Z"},
         "seven_day": {"utilization": 6, "resets_at": "2026-11-29T00:00:00Z"},
         "seven_day_fable": {"utilization": 99, "resets_at": null},
         "limits": [
           {"kind": "weekly_scoped", "percent": 3, "resets_at": "2026-11-29T00:00:00Z",
            "scope": {"model": {"display_name": "Fable"}}},
           {"kind": "weekly_scoped", "percent": 1, "resets_at": 1796083200,
            "scope": {"model": {"display_name": " Opus "}}},
           {"kind": "something_new", "percent": 50, "scope": {"model": {"display_name": "Haiku"}}},
           {"kind": "weekly_scoped", "percent": 7, "scope": {"model": null}}
         ]}
        """
        let limits = ClaudePlanLimits.parse(Data(json.utf8))
        #expect(limits.map(\.label) == ["5-hour", "Weekly", "Weekly · Opus", "Weekly · Fable"])
        // The list wins over the older top-level field for the same limit.
        let fable = limits[3]
        #expect(fable.usedPercent == 3)
        #expect(fable.window == TimeInterval(7 * 86400))
        #expect(fable.resetsAt == Date.fromISO("2026-11-29T00:00:00Z"))
        // A numeric reset is epoch seconds.
        #expect(limits[2].resetsAt == Date(timeIntervalSince1970: 1_796_083_200))
    }

    @Test func fableUnderItsOlderTopLevelNames() {
        for key in ["seven_day_fable", "fable_weekly", "fable_seven_day"] {
            let limits = ClaudePlanLimits.parse(Data(#"{"\#(key)": {"utilization": 12, "resets_at": "2026-11-29T00:00:00Z"}}"#.utf8))
            #expect(limits.map(\.label) == ["Weekly · Fable"])
            #expect(limits.first?.window == TimeInterval(7 * 86400))
        }
    }

    @Test func epochResetsInSecondsOrMilliseconds() {
        #expect(ClaudePlanLimits.resetDate(1_796_083_200) == Date(timeIntervalSince1970: 1_796_083_200))
        #expect(ClaudePlanLimits.resetDate(1_796_083_200_000) == Date(timeIntervalSince1970: 1_796_083_200))
        #expect(ClaudePlanLimits.resetDate("1796083200") == Date(timeIntervalSince1970: 1_796_083_200))
        #expect(ClaudePlanLimits.resetDate(nil) == nil)
        #expect(ClaudePlanLimits.resetDate("soon") == nil)
    }

    @Test func extraUsageFromSpendCarriesItsAmounts() {
        let json = """
        {"five_hour": {"utilization": 10, "resets_at": null},
         "spend": {"used": {"amount_minor": 1080, "currency": "GBP", "exponent": 2},
                   "limit": {"amount_minor": 4000, "currency": "GBP", "exponent": 2},
                   "percent": 27, "enabled": true},
         "extra_usage": {"is_enabled": true, "monthly_limit": 9999, "used_credits": 1, "utilization": 0.01}}
        """
        let limits = ClaudePlanLimits.parse(Data(json.utf8))
        #expect(limits.map(\.label) == ["5-hour", "Extra usage"])
        let extra = limits[1]
        #expect(extra.usedPercent == 27)
        #expect(extra.window == nil && extra.resetsAt == nil)
        #expect(extra.credits == RateLimit.Credits(spent: 10.8, limit: 40, currency: "GBP"))
    }

    @Test func extraUsageFromTheOlderFieldWorksOutThePercentFromAmounts() {
        // utilization as a fraction would read as 0.27%; the amounts say 27%.
        let json = #"{"extra_usage": {"is_enabled": true, "monthly_limit": 4000, "used_credits": 1080, "utilization": 0.27, "currency": "USD"}}"#
        let extra = ClaudePlanLimits.parse(Data(json.utf8)).first
        #expect(extra?.label == "Extra usage")
        #expect(abs((extra?.usedPercent ?? 0) - 27) < 0.001)
        #expect(extra?.credits == RateLimit.Credits(spent: 10.8, limit: 40, currency: "USD"))
        // Without amounts, the percentage is used as before, with no money to show.
        let plain = ClaudePlanLimits.parse(Data(#"{"extra_usage": {"utilization": 27}}"#.utf8)).first
        #expect(plain?.usedPercent == 27)
        #expect(plain?.credits == nil)
    }

    @Test func extraUsageTurnedOffHasNoRow() {
        #expect(ClaudePlanLimits.parse(Data(#"{"extra_usage": {"is_enabled": false, "monthly_limit": 4000, "used_credits": 0, "utilization": 0}}"#.utf8)).isEmpty)
        #expect(ClaudePlanLimits.parse(Data(#"{"spend": {"enabled": false, "limit": {"amount_minor": 4000}, "percent": 0}}"#.utf8)).isEmpty)
        // A spend with only a balance falls back to extra_usage.
        let json = #"{"spend": {"balance": {"amount_minor": 500}}, "extra_usage": {"is_enabled": true, "utilization": 40}}"#
        #expect(ClaudePlanLimits.parse(Data(json.utf8)).map(\.usedPercent) == [40])
    }

    @Test func creditsWording() {
        #expect(RateLimit.Credits(spent: 10.8, limit: 40, currency: nil).text == "10.80 of 40.00")
        #expect(RateLimit.Credits(spent: nil, limit: 40, currency: nil).text == "40.00 a month")
        #expect(RateLimit.Credits(spent: 10.8, limit: 40, currency: "USD").text.contains("10.80"))
    }

    @Test func unrecognisedResponsesYieldNothingRatherThanGarbage() {
        #expect(ClaudePlanLimits.parse(Data("[]".utf8)).isEmpty)
        #expect(ClaudePlanLimits.parse(Data("not json".utf8)).isEmpty)
        #expect(ClaudePlanLimits.parse(Data(#"{"five_hour": {"pct": 3}}"#.utf8)).isEmpty)
    }

    @Test func readsTheTokenExpiryAndPlanFromTheSignIn() {
        let json = #"{"claudeAiOauth": {"accessToken": "tok", "refreshToken": "r", "expiresAt": 1793990000000, "subscriptionType": "max", "rateLimitTier": "default_claude_max_20x"}}"#
        let c = ClaudePlanLimits.parseCredentials(Data(json.utf8))
        #expect(c?.token == "tok")
        #expect(c?.plan == "Max 20x")
        #expect(c?.expiresAt == Date(timeIntervalSince1970: 1_793_990_000))
        #expect(ClaudePlanLimits.parseCredentials(Data(#"{"other": {}}"#.utf8)) == nil)
    }

    @Test func planNamesWithoutATier() {
        #expect(ClaudePlanLimits.planName(["subscriptionType": "pro"]) == "Pro")
        #expect(ClaudePlanLimits.planName([:]) == nil)
    }
}

// MARK: - System stats

@Suite struct SystemStatsTests {
    @Test func samplerReportsSaneValues() throws {
        let sampler = SystemSampler()
        _ = sampler.sample()
        Thread.sleep(forTimeInterval: 0.4)
        let s = sampler.sample()
        #expect((0...1).contains(s.cpu))
        #expect(abs(s.cpu - (s.cpuUser + s.cpuSystem)) < 0.02)
        #expect(s.memUsed > 0 && s.memUsed <= s.memTotal)
        #expect(s.memApp + s.memWired + s.memCompressed == s.memUsed)
        #expect(s.netDown >= 0 && s.netUp >= 0)
        #expect(s.diskTotal > 0)
        #expect(!s.chip.isEmpty)
        #expect(SystemSampler.interfaceBytes() != nil)
    }

    @Test func historyKeepsTheMostRecentSamples() {
        var h = SystemHistory()
        for i in 0..<(SystemHistory.length + 10) {
            var s = SystemSnapshot(); s.cpu = Double(i) / 100; s.netDown = Double(i)
            h.append(s)
        }
        #expect(h.cpu.count == SystemHistory.length)
        #expect(h.down.last == Double(SystemHistory.length + 9))
    }

    @Test func helperProcessesGroupUnderTheirApp() {
        let me = SystemSampler.group(for: getpid())
        #expect(!me.name.isEmpty)
        #expect(me.appPath == nil || me.appPath!.hasSuffix(".app"))
    }

    @Test func rateFormatting() {
        #expect(Fmt.shortRate(628_000) == "628K")
        #expect(Fmt.shortRate(1_900_000) == "1.9M")
        #expect(Fmt.shortRate(12) == "12B")
        #expect(Fmt.minutes(147) == "2h 27m")
        #expect(Fmt.minutes(45) == "45m")
    }
}

@Suite struct RateFormatTests {
    @Test func zeroIsANumber() {
        #expect(!Fmt.rate(0).lowercased().contains("zero"))
        #expect(Fmt.rate(1_900_000).hasSuffix("/s"))
    }
}

@Suite struct PlanCredentialChoiceTests {
    private func creds(_ token: String, expiresIn: TimeInterval?) -> ClaudePlanLimits.Credentials {
        ClaudePlanLimits.Credentials(token: token, expiresAt: expiresIn.map { Date().addingTimeInterval($0) }, plan: nil)
    }

    @Test func prefersAValidSignInOverAStaleOne() {
        let pick = ClaudePlanLimits.best(of: [creds("old", expiresIn: -86_400 * 20), creds("fresh", expiresIn: 3_600)])
        #expect(pick?.token == "fresh")
    }

    @Test func amongExpiredPicksTheMostRecentSoTheMessageIsAccurate() {
        let pick = ClaudePlanLimits.best(of: [creds("ancient", expiresIn: -86_400 * 90), creds("recent", expiresIn: -60)])
        #expect(pick?.token == "recent")
        #expect(ClaudePlanLimits.best(of: []) == nil)
    }

    @Test func expiredMessageSaysWhenAndHowToFix() {
        let msg = ClaudePlanLimits.expiredMessage(Date().addingTimeInterval(-86_400 * 21))
        #expect(msg.contains("ago"))
        #expect(msg.contains("claude"))
    }
}

@Suite struct PlanLabelTests {
    @Test func unknownWindowsGetSentenceCaseLabels() {
        #expect(ClaudePlanLimits.label(for: "extra_usage") == "Extra usage")
        #expect(ClaudePlanLimits.label(for: "five_hour") == "5-hour")
    }
}

@Suite("Plan limit pace")
struct PaceTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func limit(used: Double, hoursLeft: Double, window: Double = 5) -> RateLimit {
        RateLimit(label: "5-hour", usedPercent: used, resetsAt: now.addingTimeInterval(hoursLeft * 3600), window: window * 3600)
    }

    @Test func expectedFollowsElapsedTime() {
        #expect(limit(used: 0, hoursLeft: 2.5).expectedPercent(now: now) == 50)
    }

    @Test func projectsRunningOut() {
        // 80% used halfway through: at that rate 100% arrives 37.5 minutes later, before the reset.
        guard case .runsOut(let date)? = limit(used: 80, hoursLeft: 2.5).pace(now: now) else {
            Issue.record("expected runsOut"); return
        }
        #expect(abs(date.timeIntervalSince(now) - 37.5 * 60) < 1)
    }

    @Test func underAndOnPace() {
        #expect(limit(used: 20, hoursLeft: 2.5).pace(now: now) == .under)
        #expect(limit(used: 45, hoursLeft: 2.5).pace(now: now) == .onPace)
        #expect(limit(used: 100, hoursLeft: 2.5).pace(now: now) == .usedUp)
    }

    @Test func tooEarlyOrUnknownWindowHasNoPace() {
        #expect(limit(used: 3, hoursLeft: 4.9).pace(now: now) == nil)
        // 20 minutes into a 5-hour window at 17%: on course to run out, but too early to say so.
        #expect(limit(used: 17, hoursLeft: 4 + 40.0 / 60).pace(now: now) == nil)
        // Light use early still gets a reading.
        #expect(limit(used: 2, hoursLeft: 4 + 40.0 / 60).pace(now: now) == .onPace)
        let unknown = RateLimit(label: "Extra usage", usedPercent: 50, resetsAt: now.addingTimeInterval(3600))
        #expect(unknown.pace(now: now) == nil)
    }

    @Test func claudeWindowsByKey() {
        #expect(ClaudePlanLimits.window(for: "five_hour") == TimeInterval(5 * 3600))
        #expect(ClaudePlanLimits.window(for: "seven_day_opus") == TimeInterval(7 * 86400))
        #expect(ClaudePlanLimits.window(for: "extra_usage") == nil)
    }
}

@Suite("Idle dev servers")
struct IdleServerTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func newServersAreNeverIdle() {
        #expect(!ServerActivity.isIdle(uptime: 30 * 60, cpu: 0, watched: [], now: now))
    }

    @Test func fallsBackToLifetimeAverage() {
        #expect(ServerActivity.isIdle(uptime: 86400, cpu: 60, watched: [], now: now))        // 0.07% of a core
        #expect(!ServerActivity.isIdle(uptime: 86400, cpu: 3600, watched: [], now: now))     // 4%
    }

    @Test func recentActivityWins() {
        // Busy all day, then quiet for the last 20 minutes: idle.
        let quiet = [(at: now.addingTimeInterval(-20 * 60), cpu: 5000.0)]
        #expect(ServerActivity.isIdle(uptime: 86400, cpu: 5001, watched: quiet, now: now))
        // Quiet on average, but busy in the last 20 minutes: not idle.
        let busy = [(at: now.addingTimeInterval(-20 * 60), cpu: 10.0)]
        #expect(!ServerActivity.isIdle(uptime: 86400, cpu: 130, watched: busy, now: now))
    }
}

@Suite("Agent process tree")
struct ProcessTreeTests {
    @Test func attributesDescendantsAndServers() {
        // 100 is a Claude session; 101 its shell; 102 a dev server under it; 200 an unrelated server.
        let parents: [Int32: Int32] = [100: 50, 101: 100, 102: 101, 103: 100, 200: 1, 50: 1]
        var listeners = [
            Listener(pid: 102, port: 3000, command: "node", address: "*"),
            Listener(pid: 200, port: 8080, command: "nginx", address: "*"),
        ]
        let spawned = ProcessTree.spawned(roots: [100], parents: parents, listeners: &listeners,
                                          memory: { $0 == 102 ? 300 : 10 }, name: { $0 == 102 ? "node" : "zsh" })
        #expect(spawned[100]?.count == 3)
        #expect(spawned[100]?.memory == 320)
        #expect(spawned[100]?.ports == [3000])
        #expect(spawned[100]?.names.first == "node")
        #expect(listeners[0].startedBy == 100)
        #expect(listeners[1].startedBy == nil)
    }
}

@Suite("Menu bar plan reading")
struct MenuBarReadingTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func limit(_ label: String, used: Double, hoursLeft: Double, window: Double) -> RateLimit {
        RateLimit(label: label, usedPercent: used, resetsAt: now.addingTimeInterval(hoursLeft * 3600), window: window * 3600)
    }

    @Test func showsTheChosenWindowEvenWhenTheOtherIsMoreUsed() {
        let limits = [limit("5-hour", used: 3, hoursLeft: 4.5, window: 5), limit("Weekly", used: 8, hoursLeft: 84, window: 168)]
        #expect(ClaudePlanLimits.menuBarReadings(limits, now: now) == [.init(name: "5h", leftPercent: 97, atRisk: false)])
        #expect(ClaudePlanLimits.menuBarReadings(limits, window: .weekly, now: now) == [.init(name: "week", leftPercent: 92, atRisk: false)])
        #expect(ClaudePlanLimits.menuBarReadings(limits, window: .both, now: now).map(\.name) == ["5h", "week"])
    }

    @Test func readsAnyToolsWindowsByLengthAndNamesThemWhenAsked() {
        let codex = [limit("5h window", used: 40, hoursLeft: 3, window: 5), limit("7d window", used: 20, hoursLeft: 100, window: 168)]
        #expect(ClaudePlanLimits.menuBarReadings(codex, window: .both, prefix: "Codex", now: now)
                == [.init(name: "Codex 5h", leftPercent: 60, atRisk: false), .init(name: "Codex week", leftPercent: 80, atRisk: false)])
        let perModel = [limit("Weekly · Opus", used: 70, hoursLeft: 100, window: 168)]
        #expect(ClaudePlanLimits.menuBarReadings(perModel, window: .weekly, now: now).isEmpty)
    }

    @Test func theOtherWindowTakesOverWhenOnlyItIsAtRisk() {
        let limits = [limit("5-hour", used: 10, hoursLeft: 4, window: 5), limit("Weekly", used: 95, hoursLeft: 84, window: 168)]
        #expect(ClaudePlanLimits.menuBarReadings(limits, window: .fiveHour, now: now) == [.init(name: "week", leftPercent: 5, atRisk: true)])
    }

    @Test func warnsWhenOnCourseToRunOut() {
        let r = ClaudePlanLimits.menuBarReadings([limit("5-hour", used: 80, hoursLeft: 2.5, window: 5)], now: now).first
        #expect(r == .init(name: "5h", leftPercent: 20, atRisk: true))
    }

    @Test func warnsWhenNearlyUsedUpEvenWithoutPace() {
        let unknown = RateLimit(label: "Weekly", usedPercent: 93, resetsAt: nil)
        #expect(ClaudePlanLimits.menuBarReadings([unknown], now: now).first?.atRisk == true)
    }

    @Test func aWindowThatHasResetSinceItsReadingIsLeftOut() {
        // Codex's 5-hour used up, then reset with no Codex use since: its reading no longer applies.
        let over = RateLimit(label: "5h window", usedPercent: 100, resetsAt: now.addingTimeInterval(-60), window: 5 * 3600)
        #expect(ClaudePlanLimits.menuBarReadings([over], now: now).isEmpty)
        let week = limit("7d window", used: 20, hoursLeft: 100, window: 168)
        #expect(ClaudePlanLimits.menuBarReadings([over, week], window: .fiveHour, now: now) == [.init(name: "week", leftPercent: 80, atRisk: false)])
        #expect(ClaudePlanLimits.menuBarReadings([over, week], window: .both, now: now).map(\.name) == ["week"])
    }

    @Test func ignoresOtherWindowsAndEmptyInput() {
        #expect(ClaudePlanLimits.menuBarReadings([], now: now).isEmpty)
        #expect(ClaudePlanLimits.menuBarReadings([RateLimit(label: "Extra usage", usedPercent: 50, resetsAt: nil)], now: now).isEmpty)
    }
}

// MARK: - Usage periods

@Suite struct UsagePeriodTests {
    @Test func eachPeriodSumsItsOwnDays() {
        var book = UsageBook()
        let now = Date()
        func add(_ daysAgo: Int, _ out: Int, project: String) {
            var t = TokenTotals(); t.output = out; t.messages = 1
            book.add(t, at: now.addingTimeInterval(-Double(daysAgo) * 86_400), model: "m", project: project)
        }
        add(0, 10, project: "a")
        add(3, 20, project: "b")
        add(10, 40, project: "b")

        let s = book.summary(found: true)
        #expect(s.period(.today).totals.output == 10)
        #expect(s.period(.week).totals.output == 30)
        #expect(s.period(.fortnight).totals.output == 70)
        #expect(s.period(.today).projects.map(\.name) == ["a"])
        #expect(s.period(.week).projects.first?.name == "b")
        #expect(s.period(.fortnight).projects.first?.value == 60)
    }
}

// MARK: - Project icons

@Suite struct ProjectIconTests {
    private func writePNG(_ url: URL, side: Int) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        try rep.representation(using: .png, properties: [:])!.write(to: url)
    }

    @Test func findsTheProjectsOwnIconAndIgnoresTinyOnes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("icon-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try writePNG(root.appendingPathComponent("public/favicon.png"), side: 16)   // too small to show crisply
        #expect(ProjectIcon.find(in: root.path) == nil)

        let root2 = FileManager.default.temporaryDirectory.appendingPathComponent("icon-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root2) }
        try writePNG(root2.appendingPathComponent("app/icon.png"), side: 64)
        #expect(ProjectIcon.find(in: root2.path) != nil)
    }

    @Test func findsTheLargestXcodeAppIcon() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("icon-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let set = root.appendingPathComponent("MyApp/Assets.xcassets/AppIcon.appiconset")
        try writePNG(set.appendingPathComponent("small.png"), side: 40)
        try writePNG(set.appendingPathComponent("big.png"), side: 256)
        let image = try #require(ProjectIcon.find(in: root.path))
        #expect((image.representations.map(\.pixelsWide).max() ?? 0) == 256)
    }
}

// MARK: - Workspace detail

@Suite("Workspace usage")
struct WorkspaceUsageTests {
    let root = "/Users/me/code/shop"
    let other = "/Users/me/code/shop-admin"

    /// pid → (parent, cwd, executable path)
    func assign(_ table: [pid_t: (pid_t, String?, String)], anchors: [pid_t: String], exclude: pid_t = 999) -> [pid_t: String] {
        WorkspaceSampler.assign(pids: Array(table.keys), parents: table.mapValues(\.0), roots: [root, other], anchors: anchors,
                                exclude: exclude, cwd: { table[$0]?.1 }, path: { table[$0]?.2 })
    }

    @Test func agentsServersAndWhatTheyStartedBelongToTheirWorkspace() {
        let owners = assign([
            10: (1, root, "/usr/local/bin/claude"),           // the agent session
            11: (10, "/Users/me", "/usr/local/bin/gotemail"), // an MCP server it started, working elsewhere
            12: (11, "/tmp", "/usr/bin/python3"),             // and that one's child
            20: (1, other, "/usr/local/bin/node"),            // a dev server in the other workspace
        ], anchors: [10: root, 20: other])
        #expect(owners == [10: root, 11: root, 12: root, 20: other])
    }

    @Test func otherProcessesGoByTheirFolderDeepestMatchFirst() {
        let owners = assign([
            30: (1, root + "/packages/web", "/bin/zsh"),
            31: (1, other, "/bin/zsh"),             // "shop-admin" is not inside "shop"
            32: (1, "/Users/me/code", "/bin/zsh"),  // above both: nobody's
            33: (1, "/", "/usr/sbin/syslogd"),
        ], anchors: [:])
        #expect(owners == [30: root, 31: other])
    }

    @Test func appHelpersAndDashbarItselfAreLeftOut() {
        let owners = assign([
            40: (1, root, "/Applications/Cursor.app/Contents/Frameworks/Cursor Helper.app/Contents/MacOS/Cursor Helper"),
            41: (40, root, "/bin/zsh"),   // a terminal inside the editor still counts: it works in the project
            999: (1, root, "/Applications/Dashbar.app/Contents/MacOS/Dashbar"),
        ], anchors: [:])
        #expect(owners == [41: root])
    }

    @Test func branchFromHead() {
        #expect(WorkspaceSampler.parseHead("ref: refs/heads/main\n") == "main")
        #expect(WorkspaceSampler.parseHead("ref: refs/heads/feature/checkout") == "feature/checkout")
        #expect(WorkspaceSampler.parseHead("3f2a9c81d0e4b5a6c7d8e9f00112233445566778\n") == "3f2a9c8")
        #expect(WorkspaceSampler.parseHead("") == nil)
    }

    @Test func branchFollowsAWorktreeGitFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dashbar-git-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let main = dir.appendingPathComponent("main"), tree = dir.appendingPathComponent("tree")
        let gitDir = main.appendingPathComponent(".git/worktrees/tree")
        try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tree, withIntermediateDirectories: true)
        try "ref: refs/heads/main\n".write(to: main.appendingPathComponent(".git/HEAD"), atomically: true, encoding: .utf8)
        try "ref: refs/heads/fix-login\n".write(to: gitDir.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        try "gitdir: \(gitDir.path)\n".write(to: tree.appendingPathComponent(".git"), atomically: true, encoding: .utf8)
        #expect(WorkspaceSampler.branch(in: main.path) == "main")
        #expect(WorkspaceSampler.branch(in: tree.path) == "fix-login")
        #expect(WorkspaceSampler.branch(in: dir.path) == nil)
    }

    @Test func versionNamedBinariesTakeTheToolsName() {
        #expect(WorkspaceSampler.displayName("2.1.318", path: "/Users/me/.local/share/claude/versions/2.1.318") == "claude")
        #expect(WorkspaceSampler.displayName("node", path: "/opt/homebrew/bin/node") == "node")
        #expect(WorkspaceSampler.displayName("2.1.318", path: nil) == "2.1.318")
    }

    @Test func historyKeepsTheLatestSamples() {
        var h = WorkspaceHistory()
        for i in 0..<(WorkspaceHistory.length + 5) {
            h.append(WorkspaceUsage(cpu: Double(i), memory: UInt64(i), watts: i.isMultiple(of: 2) ? Double(i) : nil))
        }
        #expect(h.cpu.count == WorkspaceHistory.length)
        #expect(h.cpu.last == Double(WorkspaceHistory.length + 4))
        #expect(h.watts.allSatisfy { Int($0).isMultiple(of: 2) })   // missing readings are skipped, not zeroed
    }

    @Test func energyWords() {
        #expect(WorkspaceUsage.energyWord(0.02) == "Very low")
        #expect(WorkspaceUsage.energyWord(1.5) == "Low")
        #expect(WorkspaceUsage.energyWord(3.1) == "Moderate")
        #expect(WorkspaceUsage.energyWord(12) == "High")
    }
}
