import Foundation
import Testing
@testable import Dashbar
@testable import DashbarStatus

/// The status file the app saves for the `dashbar` command: what goes in it, and nothing else.
@Suite struct CLIStatusSnapshotTests {
    /// Every key the file may hold. A new field is added here on purpose, after checking it carries no prompt, title,
    /// session id, transcript text or sign-in.
    static let allowedKeys: Set<String> = [
        "schema", "generatedAt", "app", "warning", "sessions", "limits", "usageToday", "servers",
        "name", "version", "pid", "paused",
        "tool", "account", "workspace", "folder", "state", "since", "subagents",
        "provider", "plan", "readAt", "stale", "problem",
        "label", "window", "windowSeconds", "usedPercent", "resetsAt", "pace", "runsOutAt",
        // While on course: about how much (%) will be used at reset, a number.
        "atReset",
        // Providers whose plan limits aren't set up ("claude"): fixed ids only.
        "notSetUp",
        // Weekly limits' share for today and what today has used, both percents.
        "todayShare", "usedToday",
        "day", "tools", "input", "output", "cacheRead", "cacheWrite", "total",
        "port", "command", "title",
        // The widget's copy (`forWidget()`): how many agents there are (`total`) and how many are working.
        "agents", "working",
        // Which Show in Dashbar switches are off; per tool today, the estimated cost, Copilot's premium requests and
        // OpenCode's top model (in `usageToday`); and in the widget's copy only each tool's totals (`usageTotals`).
        "hidden", "cost", "premiumRequests", "model", "usageTotals",
    ]

    static func keys(_ value: Any) -> Set<String> {
        if let dict = value as? [String: Any] {
            return dict.reduce(into: Set(dict.keys)) { $0.formUnion(keys($1.value)) }
        }
        if let array = value as? [Any] { return array.reduce(into: Set<String>()) { $0.formUnion(keys($1)) } }
        return []
    }

    @MainActor func demoJSON() throws -> (data: Data, text: String, store: Store) {
        let store = Store(demo: true)
        // A permission prompt with a command in it: the command must not reach the file.
        store.permissionRequests = [PermissionRequest(
            id: String(repeating: "e", count: 32), sessionId: "s2", cwd: "/Users/demo/Development/billing-api", tool: "Bash",
            input: ["command": "rm -rf secret-folder"], agentType: nil, created: Date(), expires: Date().addingTimeInterval(60), pid: 9002)]
        let snapshot = CLIStatus.snapshot(of: store, showsClaudeLimits: true)
        let data = try StatusSnapshot.encoder().encode(snapshot)
        return (data, String(decoding: data, as: UTF8.self), store)
    }

    @MainActor @Test func onlyAllowedFields() throws {
        let (data, _, _) = try demoJSON()
        let keys = Self.keys(try JSONSerialization.jsonObject(with: data))
        #expect(keys.subtracting(Self.allowedKeys).isEmpty, "unexpected keys: \(keys.subtracting(Self.allowedKeys))")
    }

    @MainActor @Test func noSessionIdsTitlesOrPrompts() throws {
        let (_, text, store) = try demoJSON()
        #expect(!store.sessions.isEmpty)
        for s in store.sessions {
            #expect(!text.contains("\"\(s.id)\""), "session id \(s.id) leaked")
            #expect(!text.contains(s.name), "session title \(s.name) leaked")
        }
        for subagent in store.subagents.values.flatMap({ $0 }) {
            #expect(!text.contains(subagent.description), "subagent task leaked")
        }
        #expect(!text.contains("rm -rf"))
        #expect(!text.contains("sessionId"))
        #expect(!text.contains(String(repeating: "e", count: 32)))
    }

    @MainActor @Test func demoStateReadsBack() throws {
        let (data, _, store) = try demoJSON()
        let snapshot = try StatusSnapshot.decoder().decode(StatusSnapshot.self, from: data)
        #expect(snapshot.schema == StatusSnapshot.currentSchema)
        #expect(snapshot.sessions.count == store.sessions.count)
        let working = try #require(snapshot.sessions.first { $0.workspace == "storefront-web" })
        #expect(working.state == .working)
        #expect(working.subagents == 3)
        #expect(working.folder == "/Users/demo/Development/storefront-web")
        #expect(snapshot.limits.contains { $0.provider == "claude" && !$0.limits.isEmpty })
        #expect(snapshot.limits.flatMap(\.limits).allSatisfy { $0.window == nil || $0.windowSeconds != nil })
        #expect(snapshot.usageToday?.tools.contains { $0.tool == "claude" && $0.total > 0 } == true)
        #expect(snapshot.servers.contains { $0.port > 0 })
    }

    /// Claude in use with neither way of reading its limits on: the file says so (a fixed id, nothing else), so the
    /// tool can say what to set up. Not with the limits on, and never in the widget's copy.
    @MainActor @Test func claudeLimitsNotSetUp() throws {
        let store = Store(demo: true)
        let off = CLIStatus.snapshot(of: store, showsClaudeLimits: false)
        #expect(off.notSetUp == ["claude"])
        #expect(!off.limits.contains { $0.provider == "claude" })
        #expect(off.forWidget().notSetUp == nil)
        #expect(CLIStatus.snapshot(of: store, showsClaudeLimits: true).notSetUp == nil)
        let keys = Self.keys(try JSONSerialization.jsonObject(with: StatusSnapshot.encoder().encode(off)))
        #expect(keys.subtracting(Self.allowedKeys).isEmpty, "unexpected keys: \(keys.subtracting(Self.allowedKeys))")

        // Someone who doesn't use Claude Code isn't told to set it up.
        store.claude = UsageSummary()
        store.sessions = store.sessions.filter { $0.agent != .claude }
        #expect(CLIStatus.snapshot(of: store, showsClaudeLimits: false).notSetUp == nil)
    }

    @Test func permissionPromptIsItsOwnState() {
        let base = LiveSession(id: "x", pid: 1, name: "n", cwd: "/p", status: "waiting", since: Date(), entrypoint: "cli", root: "/p")
        var permission = base
        permission.waitingFor = "permission prompt"
        #expect(CLIStatus.state(permission) == .permission)
        #expect(CLIStatus.state(base) == .needsYou)
        let busy = LiveSession(id: "x", pid: 1, name: "n", cwd: "/p", status: "busy", since: Date(), entrypoint: "cli", root: "/p")
        #expect(CLIStatus.state(busy) == .working)
    }

    /// The tool works out pace itself (it can't link the app), so its rule must match `RateLimit.pace` everywhere.
    @Test func paceMatchesTheApp() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let windows: [Double] = [5 * 3600, 7 * 86400]
        let shares: [Double] = [0, 1, 3, 10, 20, 35, 50, 65, 80, 95, 99.5, 100, 120]
        for window in windows {
            for elapsed in stride(from: 0.0, through: 1.05, by: 0.05) {
                for used in shares {
                    let resets = now.addingTimeInterval(window * (1 - elapsed))
                    let app = RateLimit(label: "x", usedPercent: used, resetsAt: resets, window: window).pace(now: now)
                    let tool = StatusSnapshot.Limit(label: "x", windowSeconds: window, usedPercent: used, resetsAt: resets).pace(now: now)
                    let expected: (StatusSnapshot.Pace, Date?)? = switch app {
                    case nil: nil
                    case .under?: (.under, nil)
                    case .onPace?: (.onPace, nil)
                    case .runsOut(let at)?: (.runsOut, at)
                    case .usedUp?: (.usedUp, nil)
                    }
                    #expect(tool?.pace == expected?.0 && tool?.runsOutAt == expected?.1,
                            "window \(window) elapsed \(elapsed) used \(used)")
                }
            }
        }
    }

    /// `atReset` is the figure the app's runway says ("about 98% used at reset"), whenever its verdict is on course.
    @Test func atResetMatchesTheRunway() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for window in [5 * 3600.0, 7 * 86400.0] {
            for elapsed in stride(from: 0.05, through: 1.0, by: 0.05) {
                for used in [0.0, 3, 10, 20, 35, 50, 65, 80, 95, 99.5, 100] {
                    let resets = now.addingTimeInterval(window * (1 - elapsed))
                    let app = RunwayModel.make(limit: RateLimit(label: "x", usedPercent: used, resetsAt: resets, window: window),
                                               readings: [], now: now)
                    let tool = StatusSnapshot.Limit(label: "x", windowSeconds: window, usedPercent: used, resetsAt: resets)
                        .withPace(now: now).atReset
                    if case .onCourse(let p)? = app?.verdict {
                        #expect(tool == p.rounded(), "window \(window) elapsed \(elapsed) used \(used)")
                    } else {
                        #expect(tool == nil, "window \(window) elapsed \(elapsed) used \(used)")
                    }
                }
            }
        }
    }
}

/// Writing the file: only on change, atomically, readable only by you.
@Suite struct StatusSnapshotWriterTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dashbar-cli-\(UUID().uuidString)")
    var url: URL { folder.appendingPathComponent("CLI/status.json") }

    func snapshot(_ sessions: Int) -> StatusSnapshot {
        StatusSnapshot(generatedAt: Date(), app: .init(name: "Dashbar", version: "1", pid: 1),
                       sessions: (0..<sessions).map {
                           .init(tool: "claude", workspace: "w\($0)", folder: "/w\($0)", state: .idle,
                                 since: Date(timeIntervalSince1970: 1_800_000_000))
                       })
    }

    @Test func writesOnlyWhenTheContentChanges() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let writer = StatusSnapshotWriter(url: url)
        #expect(writer.write(snapshot(1), now: Date(timeIntervalSince1970: 1)))
        #expect(!writer.write(snapshot(1), now: Date(timeIntervalSince1970: 2)), "only generatedAt differs")
        #expect(writer.write(snapshot(2), now: Date(timeIntervalSince1970: 3)))
        #expect(writer.writeCount == 2)
        let saved = try StatusSnapshot.decoder().decode(StatusSnapshot.self, from: Data(contentsOf: url))
        #expect(saved.sessions.count == 2)
        #expect(saved.generatedAt == Date(timeIntervalSince1970: 3))
        // A cache clean-up removed it: the next reading puts it back, even unchanged.
        try FileManager.default.removeItem(at: url)
        #expect(writer.write(snapshot(2), now: Date(timeIntervalSince1970: 4)))
    }

    @Test func privateFileInPrivateFolder() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        StatusSnapshotWriter(url: url).write(snapshot(1))
        let file = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        let dir = try FileManager.default.attributesOfItem(atPath: url.deletingLastPathComponent().path)[.posixPermissions] as? Int
        #expect(file == 0o600)
        #expect(dir == 0o700)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        #expect(leftovers == ["status.json"], "no temporary file left behind")
    }

    @Test func eachCopyHasItsOwnFile() {
        let home = URL(fileURLWithPath: "/Users/demo")
        #expect(StatusSnapshot.fileURL(appName: "Dashbar", home: home).path == "/Users/demo/Library/Caches/Dashbar/CLI/status.json")
        #expect(StatusSnapshot.fileURL(appName: "Dashbar Local", home: home).path
                == "/Users/demo/Library/Caches/Dashbar Local/CLI/status.json")
    }
}

/// The `dashbar` command, run against fixture snapshots with a fixed clock.
@Suite struct DashbarCLITests {
    static let now = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15 08:00 UTC
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("dashbar-cli-home-\(UUID().uuidString)")

    static func minutes(_ m: Double) -> Date { now.addingTimeInterval(-m * 60) }

    static let fixture = StatusSnapshot(
        generatedAt: minutes(1),
        app: .init(name: "Dashbar", version: "0.7.1", pid: 4242),
        sessions: [
            .init(tool: "claude", workspace: "billing-api", folder: "/Users/demo/Development/billing-api", state: .permission,
                  since: minutes(2)),
            .init(tool: "claude", workspace: "storefront-web", folder: "/Users/demo/Development/storefront-web", state: .working,
                  since: minutes(4), subagents: 3),
            .init(tool: "gemini-cli", workspace: "docs-site", folder: "/Users/demo/Development/docs-site", state: .working,
                  since: minutes(12)),
            .init(tool: "claude", workspace: "notes-ios", folder: "/Users/demo/Development/notes-ios", state: .idle,
                  since: minutes(95)),
        ],
        limits: [
            .init(provider: "claude", plan: "Max 5x", readAt: minutes(3), limits: [
                .init(label: "5-hour", window: "5-hour", windowSeconds: 5 * 3600, usedPercent: 55,
                      resetsAt: now.addingTimeInterval(2 * 3600 + 10 * 60)),
                .init(label: "Weekly", window: "Weekly", windowSeconds: 7 * 86400, usedPercent: 31,
                      resetsAt: now.addingTimeInterval(4 * 86400 + 3600)),
            ]),
            .init(provider: "codex", readAt: minutes(30), limits: [
                .init(label: "5-hour", window: "5-hour", windowSeconds: 5 * 3600, usedPercent: 12,
                      resetsAt: now.addingTimeInterval(-600)),   // reset since: left out of the ranking
                .init(label: "Weekly", window: "Weekly", windowSeconds: 7 * 86400, usedPercent: 20,
                      resetsAt: now.addingTimeInterval(5 * 86400)),
            ]),
        ],
        usageToday: .init(day: "2027-01-15", tools: [
            .init(tool: "claude", name: "Claude", input: 1_000_000, output: 400_000, cacheRead: 11_000_000, cacheWrite: 0),
            .init(tool: "codex", name: "Codex", input: 3_100_000, output: 0, cacheRead: 0, cacheWrite: 0),
        ]),
        servers: [
            .init(workspace: "storefront-web", folder: "/Users/demo/Development/storefront-web", port: 3000, command: "node", pid: 4300),
            .init(workspace: "billing-api", folder: "/Users/demo/Development/billing-api", port: 8080, command: "python3", pid: 4301),
        ])

    func save(_ snapshot: StatusSnapshot, as copy: StatusSnapshot.Copy) throws {
        let url = StatusSnapshot.fileURL(appName: copy.appName, home: home)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try StatusSnapshot.encoder().encode(snapshot).write(to: url)
    }

    /// Runs the command with `running` as the pids Dashbar copies are running under (4300 is the only live server).
    func run(_ args: [String], running: Set<Int32> = [4242], env: [String: String] = [:]) -> DashbarCLI.Output {
        let reader = StatusReader(home: home, isRunning: { pid, _ in running.contains(pid) })
        let format = StatusFormat(now: Self.now, timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "en_GB"),
                                  isAlive: { $0 == 4300 })
        return DashbarCLI.run(args, context: .init(reader: reader, format: format, environment: env, version: "0.7.1 (Dashbar)"))
    }

    @Test func status() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try save(Self.fixture, as: .release)
        let out = run([])
        #expect(out.code == 0)
        #expect(out.stderr.isEmpty)
        #expect(out.stdout == """
        Needs you
          billing-api  Claude · needs permission · 2m
        Working
          storefront-web  Claude · 4m · 3 subagents
          docs-site       Gemini CLI · 12m
        Idle
          notes-ios  Claude · 1h 35m
        Plan limits
          Claude 5-hour  55% · resets in 2h 10m · about 97% used at reset
          Claude Weekly  31% · resets Tue 09:00 · about 73% used at reset
          Codex Weekly   20% · resets Wed 08:00 · about 70% used at reset
          Codex 5-hour   reset since the last reading
        Today
          Claude 12.4M tokens · Codex 3.1M tokens
        Servers
          storefront-web  :3000 node

        """)
        #expect(run(["status"]) == out)
    }

    @Test func line() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try save(Self.fixture, as: .release)
        #expect(run(["line"]).stdout == "⚠ 1 needs you · 2 working · Claude 5h 55%\n")
        #expect(run(["line", "--ascii"]).stdout == "! 1 needs you | 2 working | Claude 5h 55%\n")
        let ascii = run(["line", "--ascii"]).stdout.unicodeScalars.allSatisfy { $0.isASCII }
        #expect(ascii)
    }

    @Test func lineWhenQuietOrAtRisk() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var quiet = Self.fixture
        quiet.sessions = quiet.sessions.map { var s = $0; s.state = .idle; return s }
        quiet.limits = []
        try save(quiet, as: .release)
        #expect(run(["line"]).stdout == "idle\n")
        quiet.sessions = []
        // 90% used 3 hours into 5: on course to run out.
        quiet.limits = [.init(provider: "codex", limits: [.init(label: "5-hour", window: "5-hour", windowSeconds: 5 * 3600,
                                                                 usedPercent: 90, resetsAt: Self.now.addingTimeInterval(2 * 3600))])]
        quiet.app.paused = true
        try save(quiet, as: .release)
        #expect(run(["line"]).stdout == "no agents · Codex 5h 90% ↑ · paused\n")
        #expect(run(["line", "--ascii"]).stdout == "no agents | Codex 5h 90% (!) | paused\n")
        let status = run(["status"]).stdout
        #expect(status.hasPrefix("Updates are paused in Dashbar, so this may be out of date.\nNo agents running.\n"))
        #expect(status.contains(#/\n  Codex 5-hour +90% · resets in 2h · runs out about 08:20\n/#))
    }

    @Test func jsonPassesTheSnapshotThrough() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try save(Self.fixture, as: .release)
        let out = run(["status", "--json"])
        #expect(out.code == 0)
        let decoded = try StatusSnapshot.decoder().decode(StatusSnapshot.self, from: Data(out.stdout.utf8))
        #expect(decoded == Self.fixture.withPaces(now: Self.now))
        #expect(decoded.limits[0].limits[0].pace == .onPace)
        #expect(decoded.limits[0].limits[0].atReset == 97)
        #expect(decoded.limits[1].limits[0].atReset == nil, "a window that has reset has no forecast")
    }

    /// A failed reading shows in the line rather than dropping out, and a kept one is marked: never a lower figure in
    /// its place, or an old one as if fresh.
    @Test func lineMarksFailedAndKeptReadings() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var failed = Self.fixture
        failed.limits[0] = .init(provider: "claude", problem: "Claude is limiting how often plan usage can be read.")
        try save(failed, as: .release)
        #expect(run(["line"]).stdout == "⚠ 1 needs you · 2 working · Codex wk 20% · Claude: no reading\n")
        #expect(run(["line", "--ascii"]).stdout == "! 1 needs you | 2 working | Codex wk 20% | Claude: no reading\n")

        var kept = Self.fixture
        kept.limits[0].stale = true
        try save(kept, as: .release)
        #expect(run(["line"]).stdout == "⚠ 1 needs you · 2 working · Claude 5h 55% (old)\n")
        #expect(run(["line", "--ascii"]).stdout == "! 1 needs you | 2 working | Claude 5h 55% (old)\n")

        // A fresh Codex figure on top isn't marked, though Claude's kept reading is beneath it.
        kept.limits[0].limits[0].usedPercent = 10
        kept.limits[0].limits[1].usedPercent = 5
        try save(kept, as: .release)
        #expect(run(["line"]).stdout == "⚠ 1 needs you · 2 working · Codex wk 20%\n")
    }

    /// Claude in use but its limits not set up: status says what to press, and the line stays as it was.
    @Test func statusSaysWhatToSetUp() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var unset = Self.fixture
        unset.limits = [unset.limits[1]]
        unset.notSetUp = ["claude"]
        try save(unset, as: .release)
        #expect(run([]).stdout.contains("""
        Plan limits
          Codex Weekly  20% · resets Wed 08:00 · about 70% used at reset
          Codex 5-hour  reset since the last reading
          Claude        not set up: Settings → Integrations → Add to Status Line

        """))
        #expect(run(["line"]).stdout == "⚠ 1 needs you · 2 working · Codex wk 20%\n")
    }

    @Test func warningIsShownNotHidden() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var broken = Self.fixture
        broken.warning = "Couldn't read Claude Code's live sessions."
        broken.limits = [.init(provider: "claude", problem: "Open Claude Code to renew its sign-in.")]
        try save(broken, as: .release)
        let status = run([]).stdout
        #expect(status.hasPrefix("Warning: Couldn't read Claude Code's live sessions.\n"))
        #expect(status.contains(#/\n  Claude +Open Claude Code to renew its sign-in\.\n/#))
    }

    /// An account is named only while more than one of the tool's accounts shows up, as with only one set up.
    @Test func accountNamedOnlyWithMoreThanOne() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var one = Self.fixture
        one.sessions = one.sessions.map { var s = $0; if s.tool == "claude" { s.account = "Personal" }; return s }
        one.limits[0].account = "Personal"
        try save(one, as: .release)
        var status = run([]).stdout
        #expect(!status.contains("Personal"))
        #expect(status.contains("  storefront-web  Claude · 4m · 3 subagents\n"))
        #expect(status.contains("  Claude 5-hour  55%"))
        #expect(run(["line"]).stdout == "⚠ 1 needs you · 2 working · Claude 5h 55%\n")

        var two = one
        two.sessions[1].account = "Work"
        try save(two, as: .release)
        status = run([]).stdout
        #expect(status.contains("  storefront-web  Claude · Work · 4m · 3 subagents\n"))
        #expect(status.contains("  billing-api  Claude · Personal · needs permission · 2m\n"))
        #expect(status.contains("  Claude · Personal 5-hour  55%"))
        #expect(run(["line"]).stdout == "⚠ 1 needs you · 2 working · Claude · Personal 5h 55%\n")

        // The second account only in the plan limits counts too.
        var limitsOnly = one
        limitsOnly.limits.append(.init(provider: "claude", account: "Work", limits: [.init(label: "5-hour", usedPercent: 3)]))
        try save(limitsOnly, as: .release)
        #expect(run([]).stdout.contains("  billing-api  Claude · Personal · needs permission · 2m\n"))
    }

    @Test func toolsWithNoTokensTodayAreLeftOut() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var some = Self.fixture
        some.usageToday?.tools.append(.init(tool: "google", name: "Antigravity CLI", input: 0, output: 0, cacheRead: 0, cacheWrite: 0))
        some.usageToday?.tools[1] = .init(tool: "codex", name: "Codex", input: 0, output: 0, cacheRead: 0, cacheWrite: 0)
        try save(some, as: .release)
        var status = run([]).stdout
        #expect(status.contains("Today\n  Claude 12.4M tokens\nServers"))
        #expect(!status.contains("0 tokens"))

        var none = some
        none.usageToday?.tools[0] = .init(tool: "claude", name: "Claude", input: 0, output: 0, cacheRead: 0, cacheWrite: 0)
        try save(none, as: .release)
        status = run([]).stdout
        #expect(!status.contains("Today"))
        #expect(!status.contains("tokens"))
    }

    /// Rows at 0% fold as in the panel: only in a list of more than three, and never the tightest.
    @Test func limitsAtZeroFoldOnlyInALongList() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        func weekly(_ label: String, _ used: Double) -> StatusSnapshot.Limit {
            .init(label: label, window: "Weekly", windowSeconds: 7 * 86400, usedPercent: used,
                  resetsAt: Self.now.addingTimeInterval(6 * 86400))
        }
        var short = Self.fixture
        short.limits = [.init(provider: "antigravity", limits: [weekly("Gemini · Weekly", 0), weekly("Argon · Weekly", 5),
                                                                 weekly("Other models · Weekly", 0)])]
        try save(short, as: .release)
        var status = run([]).stdout
        #expect(status.contains("  Antigravity Gemini · Weekly        0%"))
        #expect(status.contains("  Antigravity Other models · Weekly  0%"))
        #expect(!status.contains("more at 0%"))

        var long = short
        long.limits[0].limits += [weekly("Flash · Weekly", 0), weekly("Image · Weekly", 12)]
        try save(long, as: .release)
        status = run([]).stdout
        #expect(status.contains("""
        Plan limits
          Antigravity Image · Weekly  12% · resets Thu 08:00
          Antigravity Argon · Weekly  5% · resets Thu 08:00
          Antigravity                 3 more at 0%

        """))

        // All at 0%: the first keeps its row.
        var idle = long
        idle.limits[0].limits = idle.limits[0].limits.map { var l = $0; l.usedPercent = 0; return l }
        try save(idle, as: .release)
        status = run([]).stdout
        #expect(status.contains("  Antigravity Gemini · Weekly  0%"))
        #expect(status.contains("  Antigravity                  4 more at 0%"))
        #expect(run(["line"]).stdout.hasSuffix("Antigravity wk 0%\n"))
    }

    /// Servers read as the panel's Servers card: one row per process, Docker named as such, two ports and a count.
    @Test func serversAsThePanelNamesThem() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var fixture = Self.fixture
        fixture.servers = [
            .init(workspace: "storefront-web", folder: "/Users/demo/Development/storefront-web", port: 3000, command: "node",
                  pid: 4300, title: "storefront-web"),
            .init(workspace: nil, folder: nil, port: 55433, command: "com.docker.backend", pid: 4400, title: "Docker container"),
            .init(workspace: nil, folder: nil, port: 55432, command: "com.docker.backend", pid: 4400, title: "Docker container"),
            .init(workspace: nil, folder: nil, port: 5173, command: "vite", pid: 4500, title: "vite"),
            .init(workspace: nil, folder: nil, port: 8000, command: "python3", pid: 4600),
            .init(workspace: nil, folder: nil, port: 8001, command: "python3", pid: 4600),
            .init(workspace: nil, folder: nil, port: 8002, command: "python3", pid: 4600),
            .init(workspace: nil, folder: nil, port: 8003, command: "python3", pid: 4600),
        ]
        try save(fixture, as: .release)
        let reader = StatusReader(home: home, isRunning: { pid, _ in pid == 4242 })
        let format = StatusFormat(now: Self.now, timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "en_GB"),
                                  isAlive: { _ in true })
        let status = DashbarCLI.run([], context: .init(reader: reader, format: format, environment: [:], version: nil)).stdout
        #expect(status.hasSuffix("""
        Servers
          storefront-web    :3000 node
          Docker container  :55432 :55433 com.docker.backend
          vite              :5173
          python3           :8000 :8001 +2

        """))

        // A snapshot from before titles: Docker is still named, never by its process name.
        var old = fixture
        old.servers = old.servers.map { var s = $0; s.title = nil; return s }
        #expect(old.servers[1].name == "Docker container")
        #expect(old.servers[0].name == "storefront-web")
    }

    /// The tool folds limit rows itself (it can't link the app), so its rule must match `RateLimit.fold`.
    @Test func foldMatchesTheApp() {
        let shares: [Double] = [0, 0.4, 0.6, 5, 40]
        for count in 1...6 {
            var combos: [[Double]] = [[]]
            for _ in 0..<count { combos = combos.flatMap { c in shares.map { c + [$0] } } }
            for used in combos {
                let app = RateLimit.fold(used.enumerated().map { RateLimit(label: "\($0.offset)", usedPercent: $0.element, resetsAt: nil) })
                let tool = StatusSnapshot.Limit.folded(used.enumerated().map { .init(label: "\($0.offset)", usedPercent: $0.element) })
                #expect(Set(app.folded.map { Int($0.label)! }) == tool, "\(used)")
            }
        }
        #expect(StatusSnapshot.Limit.foldAbove == RateLimit.foldAbove)
    }

    @Test func tokensFromAnotherDayAreLeftOut() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var old = Self.fixture
        old.usageToday?.day = "2027-01-14"
        try save(old, as: .release)
        #expect(!run([]).stdout.contains("Today"))
    }

    @Test func missingSnapshot() {
        let out = run([])
        #expect(out.code == 2)
        #expect(out.stdout.isEmpty)
        #expect(out.stderr == "dashbar: Dashbar hasn't saved a status yet. Open Dashbar 0.7.1 or later and try again.\n")
        #expect(run(["--local"]).stderr.hasPrefix("dashbar: Dashbar Local hasn't saved a status yet."))
    }

    @Test func appNotRunning() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try save(Self.fixture, as: .release)
        let out = run(["line"], running: [])
        #expect(out.code == 3)
        #expect(out.stdout.isEmpty, "never print old figures as if current")
        #expect(out.stderr == "dashbar: Dashbar isn't running, so there's nothing current to show (last update 1m ago). Open Dashbar and try again.\n")
    }

    @Test func unreadableSnapshot() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let url = StatusSnapshot.fileURL(appName: "Dashbar", home: home)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{\"schema\": 99}".utf8).write(to: url)
        let newer = run([])
        #expect(newer.code == 4)
        #expect(newer.stderr.contains("a newer Dashbar wrote it"))
        try Data("not json".utf8).write(to: url)
        #expect(run([]).code == 4)
    }

    @Test func choosesTheRunningCopy() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var local = Self.fixture
        local.app = .init(name: "Dashbar Local", version: "0.7.0-3-gabc1234", pid: 5555)
        local.sessions = []
        try save(Self.fixture, as: .release)
        try save(local, as: .local)
        // Both running: the release, unless asked for the local build.
        #expect(run(["line"], running: [4242, 5555]).stdout.hasPrefix("⚠ 1 needs you"))
        #expect(run(["line", "--local"], running: [4242, 5555]).stdout.hasPrefix("no agents"))
        #expect(run(["line"], running: [4242, 5555], env: ["DASHBAR_LOCAL": "1"]).stdout.hasPrefix("no agents"))
        // Only the local build running: it is used.
        #expect(run(["line"], running: [5555]).stdout.hasPrefix("no agents"))
        // Asked for the local build while only the release runs: say so rather than show the release.
        #expect(run(["line", "--local"], running: [4242]).code == 3)
    }

    @Test func statusFileOverride() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appendingPathComponent("demo.json")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try StatusSnapshot.encoder().encode(Self.fixture).write(to: file)
        #expect(run(["line"], running: [], env: ["DASHBAR_STATUS_FILE": file.path]).code == 0)
    }

    /// `<command> --help` is that command's help alone; `--help` alone the overview.
    @Test func eachCommandHasItsOwnHelp() {
        let overview = run(["--help"]).stdout
        #expect(overview.contains("dashbar <command> --help"))
        #expect(run(["help"]).stdout == overview)
        for (args, usage) in [(["check", "--help"], "Usage: dashbar check"), (["help", "check"], "Usage: dashbar check"),
                              (["wait", "idle", "-h"], "Usage: dashbar wait reset"), (["line", "--help"], "Usage: dashbar line"),
                              (["status", "--help"], "Usage: dashbar [status]"), (["help", "mcp"], "Usage: dashbar mcp")] {
            let out = run(args)
            #expect(out.code == 0, "\(args)")
            #expect(out.stdout.hasPrefix(usage), "\(args)")
            #expect(out.stdout.count < overview.count / 2, "\(args) is short")
        }
        #expect(run(["check", "--help"]).stdout.contains("--needs"))
        #expect(!run(["check", "--help"]).stdout.contains("--folder"))
        #expect(run(["wait", "--help"]).stdout.contains("--folder"))
    }

    @Test func arguments() {
        #expect(run(["--help"]).stdout.hasPrefix("Usage: dashbar"))
        #expect(run(["--version"]).stdout == "dashbar 0.7.1 (Dashbar)\n")
        for bad in [["--nope"], ["limits"], ["line", "--json"], ["status", "--ascii"], ["status", "line"]] {
            let out = run(bad)
            #expect(out.code == 64, "\(bad)")
            #expect(out.stderr.contains("--help to see what it takes"))
        }
        #expect(run(["--nope"]).stderr == "dashbar: There's no option --nope. Run dashbar --help to see what it takes.\n")
        #expect(run(["line", "--json"]).stderr == "dashbar: Use --json with status only. Run dashbar line --help to see what it takes.\n")
    }

    @Test func bundleVersionFollowsTheSymlink() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let contents = home.appendingPathComponent("Dashbar.app/Contents")
        try FileManager.default.createDirectory(at: contents.appendingPathComponent("Helpers"), withIntermediateDirectories: true)
        let plist: NSDictionary = ["CFBundleShortVersionString": "0.7.1", "CFBundleName": "Dashbar"]
        plist.write(to: contents.appendingPathComponent("Info.plist"), atomically: true)
        let tool = contents.appendingPathComponent("Helpers/dashbar")
        FileManager.default.createFile(atPath: tool.path, contents: Data())
        let link = home.appendingPathComponent("dashbar")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: tool)
        #expect(DashbarCLI.bundleVersion(executable: link) == "0.7.1 (Dashbar)")
        #expect(DashbarCLI.bundleVersion(executable: home.appendingPathComponent("nowhere")) == nil)
    }
}

/// `dashbar check` and `dashbar wait`, on fixture snapshots with a fake clock and a sleep that only moves it.
@Suite struct DashbarCheckWaitTests {
    static let now = DashbarCLITests.now   // 2027-01-15 08:00 UTC, a Friday
    static let fixture = DashbarCLITests.fixture
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("dashbar-check-\(UUID().uuidString)")

    static var format: StatusFormat {
        StatusFormat(now: now, timeZone: TimeZone(identifier: "UTC")!, locale: Locale(identifier: "en_GB"), isAlive: { _ in true })
    }

    static func limit(_ label: String, window: String? = nil, hours: Double = 5, used: Double, resetsIn: Double?) -> StatusSnapshot.Limit {
        .init(label: label, window: window ?? label, windowSeconds: hours * 3600, usedPercent: used,
              resetsAt: resetsIn.map { now.addingTimeInterval($0 * 3600) })
    }

    /// Runs the command on `snapshot` as if Dashbar were running.
    func run(_ args: [String], _ snapshot: StatusSnapshot = Self.fixture, env: [String: String] = [:],
             clock: @escaping () -> Date = { Self.now }, sleep: @escaping (TimeInterval) -> Void = { _ in }) throws -> DashbarCLI.Output {
        let url = StatusSnapshot.fileURL(appName: "Dashbar", home: home)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try StatusSnapshot.encoder().encode(snapshot).write(to: url)
        let reader = StatusReader(home: home, isRunning: { pid, _ in pid == 4242 })
        return DashbarCLI.run(args, context: .init(reader: reader, format: Self.format, environment: env, version: nil,
                                                   clock: clock, sleep: sleep))
    }

    func select(_ text: String?, account: String? = nil, in snapshot: StatusSnapshot = Self.fixture) -> [String] {
        switch DashbarCLI.select(text.map(DashbarCLI.LimitSelector.init), account: account, in: snapshot, now: Self.now) {
        case .success(let s): return s.limits.map { "\($0.group.provider)/\($0.group.account ?? "-")/\($0.limit.label)" }
        case .failure(let f): return ["error: " + f.message]
        }
    }

    // MARK: Choosing limits

    @Test func selectorsMatchProviderWindowAndLabel() {
        #expect(select("claude") == ["claude/-/5-hour", "claude/-/Weekly"])
        #expect(select("claude/5-hour") == ["claude/-/5-hour"])
        #expect(select("claude/5h") == ["claude/-/5-hour"])
        #expect(select("Claude/WEEKLY") == ["claude/-/Weekly"])
        #expect(select("claude/wk") == ["claude/-/Weekly"])
        #expect(select("codex/5h") == ["codex/-/5-hour"])
        #expect(select(nil).count == 4)

        // A label beats a window: claude/weekly is the plain Weekly, not Weekly · Opus as well.
        var opus = Self.fixture
        opus.limits[0].limits.append(Self.limit("Weekly · Opus", window: "Weekly", hours: 168, used: 10, resetsIn: 90))
        #expect(select("claude/weekly", in: opus) == ["claude/-/Weekly"])
        #expect(select("claude/weekly · opus", in: opus) == ["claude/-/Weekly · Opus"])
        var ag = Self.fixture
        ag.limits = [.init(provider: "antigravity", limits: [
            Self.limit("Gemini · Weekly", window: "Weekly", hours: 168, used: 10, resetsIn: 90),
            Self.limit("Claude · Weekly", window: "Weekly", hours: 168, used: 30, resetsIn: 90)])]
        #expect(select("antigravity/weekly", in: ag).count == 2, "a window shared by two labels picks both")
        #expect(DashbarCLI.selectors(account: nil, in: ag) == ["\"antigravity/gemini · weekly\"", "\"antigravity/claude · weekly\""])
    }

    /// One rule however it's asked: every account's limits, unless --account names one.
    @Test func selectorsReadEveryAccountUnlessAsked() {
        var accounts = Self.fixture
        accounts.limits.insert(.init(provider: "claude", account: "Work", limits: [Self.limit("5-hour", used: 80, resetsIn: 1)]), at: 1)
        #expect(select("claude/5h", in: accounts) == ["claude/-/5-hour", "claude/Work/5-hour"])
        #expect(select("claude", in: accounts) == ["claude/-/5-hour", "claude/-/Weekly", "claude/Work/5-hour"])
        #expect(select(nil, in: accounts).count == 5)
        #expect(select("claude/5h", account: "work", in: accounts) == ["claude/Work/5-hour"])
        #expect(select(nil, account: "Work", in: accounts) == ["claude/Work/5-hour"])
        #expect(select("claude", account: "Home", in: accounts) == ["error: Dashbar has no plan limits for an account named Home. Accounts with limits: Work."])

        // Every account labelled, as the app does once there are others: list order picks nothing.
        var named = accounts
        named.limits[0].account = "Personal"
        #expect(select("claude/5h", in: named) == ["claude/Personal/5-hour", "claude/Work/5-hour"])
    }

    /// The audit's case: Work's 5-hour has 28% left, so every form of check says so, and a room answer names the
    /// accounts it read.
    @Test func checkReadsEveryAccountAndSaysWhich() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var two = Self.fixture
        two.limits[0].account = "Personal"
        two.limits.insert(.init(provider: "claude", account: "Work", limits: [Self.limit("5-hour", used: 72, resetsIn: 4)]), at: 1)
        let short = "Claude · Work 5-hour at 72%: 28% left, less than the 30% asked for, resets in 4h.\n"
        #expect(try run(["check", "claude/5h", "--needs", "30"], two) == .init(code: 1, stdout: short, stderr: ""))
        #expect(try run(["check", "claude", "--needs", "30"], two).stdout == short)
        #expect(try run(["check", "--needs", "30"], two).stdout == short)
        #expect(try run(["check", "--needs", "30", "--account", "Work"], two).stdout == short)

        let room = try run(["check", "claude"], two)
        #expect(room.code == 0)
        #expect(room.stdout.hasPrefix("There's room: the tightest limit is Claude · Work 5-hour at 72%."))
        #expect(room.stdout.hasSuffix(" Both Claude accounts were read (Personal and Work).\n"))
        #expect(try run(["check", "claude", "--account", "personal"], two).stdout.hasSuffix(" Only the Personal account was read.\n"))
        // One account: nothing to say.
        #expect(try run(["check", "codex"]).stdout == "There's room: the tightest limit is Codex Weekly at 20%.\n")

        // wait limit counts every account too; wait reset needs one, and says how to name it.
        #expect(FakeWait(two).wait(.below(.init("claude/5h"), account: nil, percent: 60), timeout: 0).stderr
                == "dashbar: Gave up after 0s: Claude · Work 5-hour is still at 72%.\n")
        let reset = FakeWait(two).wait(.reset(.init("claude/5h"), account: nil))
        #expect(reset.code == 64)
        #expect(reset.stderr.hasPrefix("dashbar: The limit claude/5h is on more than one account (Personal and Work), and wait reset waits for one: name its account, like --account Personal."))
        #expect(FakeWait(two).wait(.reset(.init("claude/5h"), account: "Work")).stdout == "Claude · Work 5-hour reset at 12:00.\n")
    }

    @Test func selectorThatMatchesNothingListsWhatExists() {
        #expect(select("claude/monthly") == ["error: No plan limit matches claude/monthly. These exist: claude/5-hour, claude/weekly, codex/5-hour, codex/weekly."])
        #expect(select("antigravity").first?.hasPrefix("error: Dashbar has no plan limits for Antigravity. These exist: claude/5-hour") == true)
        #expect(select("cluade").first?.hasPrefix("error: There's no provider called cluade: use claude, codex or antigravity.") == true)
    }

    @Test func hiddenToolSaysItIsSwitchedOff() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var hidden = Self.fixture
        hidden.limits.removeLast()
        hidden.hidden = ["codex", "google"]
        #expect(select("codex", in: hidden) == ["error: Codex is switched off in Dashbar (Settings → Integrations → Show in Dashbar), so its plan limits aren't read."])
        #expect(select("antigravity/weekly", in: hidden).first?.contains("Antigravity is switched off") == true)
        let out = try run(["check", "codex"], hidden)
        #expect(out.code == 5)
        #expect(out.stdout.isEmpty)
        #expect(out.stderr.contains("switched off"))
    }

    // MARK: check

    @Test func checkFindsRoom() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let out = try run(["check"])
        // 55% used with 43% of the window gone: room, but about 97% used at reset, so it says so.
        #expect(out == .init(code: 0, stdout: "There's room: the tightest limit is Claude 5-hour at 55%. It's on course to be about 97% used at reset, so there's little to spare.\n", stderr: ""))
        var calm = Self.fixture
        calm.limits[0].limits[0].usedPercent = 40
        #expect(try run(["check", "claude"], calm).stdout == "There's room: the tightest limit is Claude 5-hour at 40%.\n",
                "about 71% and 73% used at reset: nothing to mention")
        var weekly = Self.fixture
        weekly.limits[0].limits[0].usedPercent = 20
        weekly.limits[0].limits[1].usedPercent = 40
        #expect(try run(["check", "claude"], weekly).stdout == "There's room: the tightest limit is Claude Weekly at 40%. It's on course to be about 95% used at reset, so there's little to spare.\n")
        weekly.limits[0].limits[1].usedPercent = 10
        weekly.limits[0].limits[0].usedPercent = 52
        #expect(try run(["check", "claude"], weekly).stdout.hasPrefix("There's room: the tightest limit is Claude 5-hour at 52%. It's on course to be about 92% used at reset"))
        #expect(try run(["check", "codex"]).stdout == "There's room: the tightest limit is Codex Weekly at 20%.\n",
                "the 5-hour that reset since the reading has room")
    }

    @Test func checkNeedsTenPointsLeftByDefault() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var full = Self.fixture
        // 90% used with half a day of the week left: on pace, but too full.
        full.limits[0].limits[1].usedPercent = 90
        full.limits[0].limits[1].resetsAt = Self.now.addingTimeInterval(12 * 3600)
        var out = try run(["check", "claude"], full)
        #expect(out.code == 1)
        #expect(out.stderr.isEmpty)
        #expect(out.stdout == "Claude Weekly at 90%: 10% left, resets in 12h.\n")
        full.limits[0].limits[1].usedPercent = 89.4
        #expect(try run(["check", "claude"], full).code == 0)
        // --needs asks for more room: 55% used leaves 45.
        out = try run(["check", "claude/5h", "--needs", "50"])
        #expect(out == .init(code: 1, stdout: "Claude 5-hour at 55%: 45% left, less than the 50% asked for, resets in 2h 10m.\n", stderr: ""))
        #expect(try run(["check", "claude/5h", "--needs", "45"]).stdout
                == "Claude 5-hour at 55%: 45% left, no more than the 45% asked for, resets in 2h 10m.\n")
        #expect(try run(["check", "claude/5h", "--needs=40%"]).code == 0)
    }

    @Test func checkCatchesAPaceAtRiskUnderNinety() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var fast = Self.fixture
        // 70% used 3 hours into 5: on course to run out at about 09:17.
        fast.limits[1].limits[0] = Self.limit("5-hour", used: 70, resetsIn: 2)
        fast.limits[0].limits[0].usedPercent = 100
        let out = try run(["check"], fast)
        #expect(out.code == 1)
        #expect(out.stdout == """
        Claude 5-hour at 100%: used up, resets in 2h 10m.
        Codex 5-hour at 70%: on course to run out about 09:17, resets in 2h.

        """)
    }

    @Test func checkCantTell() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        var stale = Self.fixture
        stale.limits[0].stale = true
        var out = try run(["check"], stale)
        #expect(out.code == 5)
        #expect(out.stdout.isEmpty, "a kept reading must never read as fine")
        #expect(out.stderr == "dashbar: Claude's plan limits are kept from an earlier reading (Fri 07:57), so Dashbar can't tell if there's room.\n")
        #expect(try run(["check", "codex"], stale).code == 0, "only the chosen limits' readings count")

        var problem = Self.fixture
        problem.limits[0] = .init(provider: "claude", problem: "Open Claude Code to renew its sign-in.")
        out = try run(["check", "claude/5h"], problem)
        #expect(out.code == 5)
        #expect(out.stderr == "dashbar: Dashbar can't read Claude's plan limits: Open Claude Code to renew its sign-in.\n")

        var paused = Self.fixture
        paused.app.paused = true
        out = try run(["check"], paused)
        #expect(out.code == 5)
        #expect(out.stderr.contains("Updates are paused in Dashbar"))

        var none = Self.fixture
        none.limits = []
        out = try run(["check"], none)
        #expect(out.code == 5)
        #expect(out.stderr == "dashbar: Dashbar has no plan limits to check.\n")
        #expect(try run(["check", "claude/monthly"]).code == 5)
    }

    /// No Claude limits because they aren't set up: every form says what to press in Dashbar.
    @Test func checkSaysWhatToSetUp() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let hint = "To read Claude's plan limits, open Dashbar's Settings → Integrations and press Add to Status Line under Claude Code; they show after Claude Code's next reply."
        var none = Self.fixture
        none.limits = []
        none.notSetUp = ["claude"]
        var out = try run(["check"], none)
        #expect(out == .init(code: 5, stdout: "", stderr: "dashbar: Dashbar has no plan limits to check. \(hint)\n"))
        out = try run(["check", "claude/5h"], none)
        #expect(out.stderr == "dashbar: Dashbar has no plan limits for Claude. \(hint)\n")
        #expect(FakeWait(none).wait(.reset(Self.claude5h, account: nil)).stderr == out.stderr)
        #expect(!(try run(["check", "codex"], none).stderr.contains("Add to Status Line")), "only for Claude")

        // Codex's limits read, Claude's not set up: room on what's read, and says Claude's isn't.
        var codex = none
        codex.limits = [Self.fixture.limits[1]]
        out = try run(["check"], codex)
        #expect(out == .init(code: 0, stdout: "There's room: the tightest limit is Codex Weekly at 20%. Claude's plan limits aren't read: to add them, press Add to Status Line in Dashbar's Settings → Integrations.\n", stderr: ""))
        #expect(try run(["check", "codex"], codex).stdout == "There's room: the tightest limit is Codex Weekly at 20%.\n")
        #expect(try run(["check", "claude"], codex).stderr.hasPrefix("dashbar: Dashbar has no plan limits for Claude. \(hint) These exist: codex/"))
    }

    @Test func checkWithoutDashbar() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = StatusReader(home: home, isRunning: { _, _ in false })
        let out = DashbarCLI.run(["check"], context: .init(reader: reader, format: Self.format, environment: [:]))
        #expect(out.code == 2)
    }

    // MARK: wait

    /// A wait driven by a list of readings (the last repeats) and a clock that only `sleep` moves.
    final class FakeWait {
        var now = DashbarCheckWaitTests.now
        var readings: [Result<StatusSnapshot, StatusReader.Failure>]
        var reads = 0
        var slept: [TimeInterval] = []

        init(_ readings: [Result<StatusSnapshot, StatusReader.Failure>]) { self.readings = readings }
        convenience init(_ snapshots: StatusSnapshot...) { self.init(snapshots.map { .success($0) }) }

        func wait(_ condition: DashbarCLI.WaitCondition, timeout: TimeInterval? = nil) -> DashbarCLI.Output {
            let waiter = DashbarCLI.Waiter(
                read: { [self] in
                    defer { reads += 1 }
                    return readings[min(reads, readings.count - 1)]
                },
                now: { [self] in now },
                sleep: { [self] seconds in
                    slept.append(seconds)
                    now = now.addingTimeInterval(seconds)
                })
            var format = DashbarCheckWaitTests.format
            format.now = now
            return waiter.wait(for: condition, timeout: timeout, format: format)
        }
    }

    static let claude5h = DashbarCLI.LimitSelector("claude/5h")

    @Test func waitResetWhenTheClockPasses() {
        // Resets in 2h 10m: 2,600 polls later, at 3 s each.
        let fake = FakeWait(Self.fixture)
        let out = fake.wait(.reset(Self.claude5h, account: nil))
        #expect(out == .init(code: 0, stdout: "Claude 5-hour reset at 10:10.\n", stderr: ""))
        #expect(fake.slept.allSatisfy { $0 == 3 })
        #expect(fake.slept.count == 2600)
    }

    @Test func waitResetWhenALaterResetShows() {
        var after = Self.fixture
        after.limits[0].limits[0].usedPercent = 2
        after.limits[0].limits[0].resetsAt = Self.now.addingTimeInterval(5 * 3600)
        let fake = FakeWait(Self.fixture, Self.fixture, after)
        let out = fake.wait(.reset(Self.claude5h, account: nil))
        #expect(out.code == 0)
        #expect(out.stdout == "Claude 5-hour reset at 08:00.\n")
        #expect(fake.reads == 3)
    }

    @Test func waitResetWithNothingCountingDown() {
        var idle = Self.fixture
        idle.limits[0].limits[0].resetsAt = nil
        idle.limits[0].limits[0].usedPercent = 0
        let fake = FakeWait(idle)
        let out = fake.wait(.reset(Self.claude5h, account: nil))
        #expect(out.code == 0)
        #expect(out.stdout == "Claude 5-hour has no reset coming: nothing is counting down in its window.\n")
        #expect(fake.slept.isEmpty)
    }

    @Test func waitResetNeedsOneLimit() {
        var ag = Self.fixture
        ag.limits = [.init(provider: "antigravity", limits: [
            Self.limit("Gemini · Weekly", window: "Weekly", hours: 168, used: 10, resetsIn: 90),
            Self.limit("Claude · Weekly", window: "Weekly", hours: 168, used: 30, resetsIn: 90)])]
        let out = FakeWait(ag).wait(.reset(.init("antigravity/weekly"), account: nil))
        #expect(out.code == 64)
        #expect(out.stderr.hasPrefix("dashbar: The limit antigravity/weekly names more than one (Antigravity Gemini · Weekly, Antigravity Claude · Weekly), and wait reset waits for one."))
        #expect(out.stderr.hasSuffix("Run dashbar wait --help to see what it takes.\n"))
        #expect(FakeWait(Self.fixture).wait(.reset(.init("claude/monthly"), account: nil)).code == 5)
    }

    @Test func waitLimitAlreadyBelow() {
        let fake = FakeWait(Self.fixture)
        let out = fake.wait(.below(.init("claude"), account: nil, percent: 60))
        #expect(out == .init(code: 0, stdout: "All 2 limits are below 60%; the tightest is Claude 5-hour at 55%.\n", stderr: ""))
        #expect(fake.slept.isEmpty)
        #expect(FakeWait(Self.fixture).wait(.below(Self.claude5h, account: nil, percent: 60)).stdout
                == "Claude 5-hour is at 55%, below 60%.\n")
    }

    @Test func waitLimitBecomesTrueAndWaitsOutStaleReadings() {
        var stale = Self.fixture
        stale.limits[0].limits[0].usedPercent = 10
        stale.limits[0].stale = true
        var paused = stale
        paused.limits[0].stale = false
        paused.app.paused = true
        var fresh = paused
        fresh.app.paused = false
        let fake = FakeWait(Self.fixture, stale, paused, fresh)
        let out = fake.wait(.below(Self.claude5h, account: nil, percent: 50))
        #expect(out.stdout == "Claude 5-hour is at 10%, below 50%.\n")
        #expect(fake.reads == 4, "neither the kept reading nor the paused one counts")
    }

    @Test func waitIdle() {
        var quiet = Self.fixture
        quiet.sessions = quiet.sessions.map { var s = $0; if s.tool == "gemini-cli" { s.state = .idle }; return s }
        var done = quiet
        done.sessions = done.sessions.map { var s = $0; if s.state == .working { s.state = .idle }; return s }

        let anyFolder = FakeWait(Self.fixture, quiet, done)
        #expect(anyFolder.wait(.idle(folder: nil)).stdout == "No agents are working.\n")
        #expect(anyFolder.reads == 3, "an agent that needs you doesn't count as working")

        let docs = FakeWait(Self.fixture, quiet)
        let folder = DashbarCLI.standardPath("/Users/demo/Development/docs-site/")
        #expect(docs.wait(.idle(folder: folder)).stdout == "No agents are working in /Users/demo/Development/docs-site.\n")
        #expect(docs.reads == 2)
    }

    @Test func waitGivesUpAtTheTimeout() {
        let fake = FakeWait(Self.fixture)
        let out = fake.wait(.idle(folder: nil), timeout: 10)
        #expect(out == .init(code: 1, stdout: "", stderr: "dashbar: Gave up after 10s: 2 agents are still working: 1 Claude, 1 Gemini CLI.\n"))
        #expect(fake.slept == [3, 3, 3, 1], "the last sleep stops at the timeout")
        let limit = FakeWait(Self.fixture).wait(.below(Self.claude5h, account: nil, percent: 50), timeout: 0)
        #expect(limit.stderr == "dashbar: Gave up after 0s: Claude 5-hour is still at 55%.\n")
        let reset = FakeWait(Self.fixture).wait(.reset(Self.claude5h, account: nil), timeout: 1800)
        #expect(reset.stderr == "dashbar: Gave up after 30m: Claude 5-hour hasn't reset yet (it resets in 1h 40m).\n")
    }

    /// Which tools are still working, most first: names only, never a workspace.
    @Test func waitIdleSaysWhichToolsAreWorking() {
        var busy = Self.fixture
        busy.sessions.append(.init(tool: "codex", workspace: "secret-project", folder: "/x/secret-project", state: .working, since: Self.now))
        busy.sessions.append(.init(tool: "codex", workspace: "secret-project", folder: "/x/secret-project", state: .working, since: Self.now))
        let out = FakeWait(busy).wait(.idle(folder: nil), timeout: 0)
        #expect(out.stderr == "dashbar: Gave up after 0s: 4 agents are still working: 2 Codex, 1 Claude, 1 Gemini CLI.\n")
        #expect(!out.stderr.contains("secret-project"))
        let docs = FakeWait(Self.fixture).wait(.idle(folder: "/Users/demo/Development/docs-site"), timeout: 0)
        #expect(docs.stderr == "dashbar: Gave up after 0s: 1 agent is still working in /Users/demo/Development/docs-site: Gemini CLI.\n")
    }

    @Test func waitStopsWhenDashbarQuits() {
        let fake = FakeWait([.success(Self.fixture), .success(Self.fixture),
                             .failure(.notRunning(appName: "Dashbar", lastWritten: Self.now))])
        let out = fake.wait(.idle(folder: nil))
        #expect(out.code == 3)
        #expect(out.stdout.isEmpty)
        #expect(out.stderr == "dashbar: Dashbar isn't running, so there's nothing current to show (last update 6s ago). Open Dashbar and try again.\n")
        #expect(FakeWait([.failure(.missing(appName: "Dashbar"))]).wait(.idle(folder: nil)).code == 2)
    }

    @Test func waitTriesAnUnreadableFileOnceMore() {
        let bad = StatusReader.Failure.unreadable(path: "/x/status.json", reason: "it isn't a Dashbar status file")
        let once = FakeWait([.failure(bad), .success(Self.fixture)])
        #expect(once.wait(.below(Self.claude5h, account: nil, percent: 60)).code == 0)
        #expect(once.slept == [1])
        let twice = FakeWait([.failure(bad), .failure(bad), .success(Self.fixture)])
        let out = twice.wait(.idle(folder: nil))
        #expect(out.code == 4)
        #expect(out.stderr == "dashbar: Can't read /x/status.json: it isn't a Dashbar status file.\n")
    }

    /// Through the command itself: DASHBAR_STATUS_FILE is read again on every poll.
    @Test func waitRereadsTheStatusFile() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let file = home.appendingPathComponent("demo.json")
        try StatusSnapshot.encoder().encode(Self.fixture).write(to: file)
        var lower = Self.fixture
        lower.limits[0].limits[0].usedPercent = 20
        var clock = Self.now
        var polls = 0
        let reader = StatusReader(home: home, isRunning: { _, _ in false })
        let out = DashbarCLI.run(["wait", "limit", "claude/5h", "--below", "50", "--timeout", "1m"], context: .init(
            reader: reader, format: Self.format, environment: ["DASHBAR_STATUS_FILE": file.path], clock: { clock },
            sleep: { seconds in
                clock = clock.addingTimeInterval(seconds)
                polls += 1
                if polls == 2 { try? StatusSnapshot.encoder().encode(lower).write(to: file) }
            }))
        #expect(out == .init(code: 0, stdout: "Claude 5-hour is at 20%, below 50%.\n", stderr: ""))
        #expect(polls == 2)
    }

    // MARK: Arguments

    @Test func durations() {
        #expect(DashbarCLI.parseDuration("90") == 90)
        #expect(DashbarCLI.parseDuration("45s") == 45)
        #expect(DashbarCLI.parseDuration("30m") == 1800)
        #expect(DashbarCLI.parseDuration("2h") == 7200)
        #expect(DashbarCLI.parseDuration("1.5H") == 5400)
        #expect(DashbarCLI.parseDuration("0") == 0)
        for bad in ["", "m", "-5", "2d", "1h30m", "soon", "inf", "nan"] {
            #expect(DashbarCLI.parseDuration(bad) == nil, "\(bad)")
        }
    }

    @Test func usageErrors() throws {
        defer { try? FileManager.default.removeItem(at: home) }
        let bad: [[String]] = [
            ["wait"], ["wait", "forever"], ["wait", "reset"], ["wait", "reset", "claude"], ["wait", "limit", "claude"],
            ["wait", "limit", "claude", "--below"], ["wait", "limit", "claude", "--below", "0"],
            ["wait", "limit", "claude", "--below", "half"], ["wait", "idle", "claude"], ["wait", "idle", "--timeout", "soon"],
            ["wait", "idle", "--needs", "5"], ["wait", "idle", "--account", "Work"], ["check", "--below", "50"],
            ["check", "--needs", "120"], ["check", "--timeout", "1m"], ["check", "--folder", "/tmp"], ["check", "claude", "codex"],
            ["check", "--json"], ["line", "--needs", "5"], ["status", "claude"],
        ]
        for args in bad {
            let out = try run(args)
            #expect(out.code == 64, "\(args)")
            #expect(out.stdout.isEmpty, "\(args)")
            #expect(out.stderr.contains("--help to see what it takes"), "\(args)")
            // Every error is a sentence: a capital first, a full stop before the pointer to the help.
            let problem = out.stderr.dropFirst("dashbar: ".count)
            #expect(problem.first?.isUppercase == true, "\(args): \(problem)")
            #expect(problem.contains(". Run dashbar"), "\(args): \(problem)")
        }
        #expect(try run(["wait", "reset", "claude"]).stderr
                == "dashbar: Give wait reset one limit with its window, like claude/5h or codex/weekly. Run dashbar wait --help to see what it takes.\n")
        // The help names the new commands and codes.
        let help = try run(["--help"]).stdout
        for word in ["dashbar check", "dashbar wait reset", "dashbar wait limit", "dashbar wait idle", "--timeout", "\n  5   "] {
            #expect(help.contains(word), "\(word)")
        }
    }
}
