import Foundation

/// Invented data for screenshots, so README and website images never show real projects or sessions.
@MainActor
enum DemoData {
    /// DASHBAR_DEMO_SUBAGENTS_OPEN=1 renders the panel's subagent line opened into its list.
    nonisolated static var subagentsOpen: Bool { ProcessInfo.processInfo.environment["DASHBAR_DEMO_SUBAGENTS_OPEN"] != nil }

    /// DASHBAR_PANEL_OPEN=docs-site renders that row opened (a workspace on Overview, "Memory" on System).
    nonisolated static var panelOpen: String? {
        CommandLine.arguments.contains("--demo") ? ProcessInfo.processInfo.environment["DASHBAR_PANEL_OPEN"] : nil
    }

    static func apply(to store: Store) {
        let now = Date()
        func minutes(_ m: Double) -> Date { now.addingTimeInterval(-m * 60) }
        let home = "/Users/demo/Development"

        // Agents
        // DASHBAR_DEMO_WAITING=1 makes billing-api's session stop for permission, to render the "needs you" state.
        // DASHBAR_DEMO_PERMISSION=1 does the same with the request answerable from Dashbar (the permission hook).
        let permission = ProcessInfo.processInfo.environment["DASHBAR_DEMO_PERMISSION"] != nil
        let waiting = permission || ProcessInfo.processInfo.environment["DASHBAR_DEMO_WAITING"] != nil
        let sessions = [
            LiveSession(id: "s1", pid: 9001, name: "Add Stripe checkout and webhooks", cwd: "\(home)/storefront-web", status: "busy",
                        since: minutes(4), entrypoint: "cli", root: "\(home)/storefront-web"),
            LiveSession(id: "s2", pid: 9002, name: "Fix flaky invoice export test", cwd: "\(home)/billing-api",
                        status: waiting ? "waiting" : "idle", since: minutes(permission ? 0.4 : waiting ? 2 : 38), entrypoint: "cli",
                        root: "\(home)/billing-api", waitingFor: waiting ? "permission prompt" : nil),
            LiveSession(id: "s3", pid: 9003, name: "Write docs for the plugin API", cwd: "\(home)/docs-site", status: "idle",
                        since: minutes(95), entrypoint: "claude-vscode", root: "\(home)/docs-site"),
            LiveSession(id: "s4", pid: 9004, name: "Migrate settings screen to SwiftUI", cwd: "\(home)/notes-ios", status: "idle",
                        since: minutes(170), entrypoint: "claude-desktop", root: "\(home)/notes-ios"),
        ]
        store.sessions = sessions
        if permission {
            store.permissionRequests = [PermissionRequest(
                id: String(repeating: "d", count: 32), sessionId: "s2", cwd: "\(home)/billing-api", tool: "Bash",
                input: ["command": "npm test -- --runInBand src/invoices/export.test.ts",
                        "description": "Run the invoice export tests"],
                agentType: nil, created: minutes(0.4), expires: minutes(0.4).addingTimeInterval(60), pid: 9002)]
        }
        store.contexts = [
            "s1": ContextInfo(used: 342_000, window: 1_000_000, model: "claude-sonnet-5-5"),
            "s2": ContextInfo(used: 118_000, window: 1_000_000, model: "claude-opus-5-5"),
            "s3": ContextInfo(used: 61_000, window: 1_000_000, model: "claude-sonnet-5-5"),
            "s4": ContextInfo(used: 204_000, window: 1_000_000, model: "claude-opus-5-5"),
        ].reduce(into: [String: ContextInfo]()) { out, pair in
            if let s = sessions.first(where: { $0.id == pair.key }) { out[s.id] = pair.value }
        }
        store.otherAgents = [AgentProcess(name: "Codex", count: 1)]
        // storefront-web's session has handed work to subagents: three running (one in the background), one just done.
        store.subagents = ["s1": [
            Subagent(id: "a1", description: "Write webhook signature tests", type: "general-purpose", model: "Opus 5.5",
                     background: false, started: minutes(3.2), lastActivity: now, finished: false, tokens: 1_840_000),
            Subagent(id: "a2", description: "Find every place prices are rounded", type: "Explore", model: "Sonnet 5.5",
                     background: false, started: minutes(2.1), lastActivity: now, finished: false, tokens: 620_000),
            Subagent(id: "a3", description: "Review the checkout diff", type: "code-reviewer", model: "Opus 5.5",
                     background: true, started: minutes(1.4), lastActivity: now, finished: false, tokens: 410_000),
            Subagent(id: "a4", description: "Look up Stripe's retry rules", type: "general-purpose", model: "Sonnet 5.5",
                     background: false, started: minutes(3.9), lastActivity: minutes(0.5), finished: true,
                     finishedAt: minutes(0.5), tokens: 280_000),
        ]].filter { id, _ in sessions.contains { $0.id == id } }

        // Servers
        func server(_ pid: Int32, _ port: Int, _ cmd: String, _ root: String?, mb: UInt64, upMinutes: Double,
                    idle: Bool = false, by: Int32? = nil) -> Listener {
            var l = Listener(pid: pid, port: port, command: cmd.split(separator: " ").first.map(String.init) ?? cmd, address: "127.0.0.1")
            l.cmdline = cmd
            l.isDev = true
            l.memory = mb * 1_048_576
            l.root = root
            l.cwd = root ?? ""
            l.started = minutes(upMinutes)
            l.isIdle = idle
            l.startedBy = by
            return l
        }
        store.listeners = [
            server(9101, 3000, "node next dev", "\(home)/storefront-web", mb: 412, upMinutes: 52, by: 9001),
            server(9102, 4000, "node server.js", "\(home)/billing-api", mb: 186, upMinutes: 60 * 20, idle: true),
            server(9103, 5173, "node vite", "\(home)/docs-site", mb: 144, upMinutes: 60 * 3, by: 9003),
            server(9104, 8888, "python jupyter-lab", "\(home)/ml-notebooks", mb: 238, upMinutes: 60 * 27, idle: true),
        ]
        store.spawned = [
            9001: SpawnedProcesses(count: 5, memory: 620 * 1_048_576, ports: [3000], names: ["node", "esbuild", "zsh"]),
            9003: SpawnedProcesses(count: 3, memory: 210 * 1_048_576, ports: [5173], names: ["node", "zsh"]),
        ]

        // What each workspace uses (its detail page)
        func usage(cpu: Double, mb: Double, watts: Double, upMinutes: Double, branch: String,
                   _ processes: [(String, Int, Double, Double)]) -> WorkspaceUsage {
            WorkspaceUsage(cpu: cpu, memory: UInt64(mb * 1_048_576), watts: watts, started: minutes(upMinutes),
                           processes: processes.map { .init(name: $0.0, count: $0.1, cpu: $0.2, memory: UInt64($0.3 * 1_048_576)) },
                           branch: branch)
        }
        store.workspaceUsage = [
            "\(home)/storefront-web": usage(cpu: 0.12, mb: 1_136, watts: 3.1, upMinutes: 52, branch: "checkout-flow", [
                ("node", 3, 0.071, 498), ("claude", 1, 0.029, 344), ("esbuild", 1, 0.014, 86), ("next-server", 1, 0.004, 182),
                ("git", 1, 0.002, 17), ("zsh", 2, 0, 9)]),
            "\(home)/billing-api": usage(cpu: 0.003, mb: 512, watts: 0.2, upMinutes: 60 * 20, branch: "main", [
                ("node", 1, 0.002, 186), ("claude", 1, 0.001, 318), ("zsh", 1, 0, 8)]),
            "\(home)/docs-site": usage(cpu: 0.02, mb: 610, watts: 0.6, upMinutes: 60 * 3, branch: "plugin-api-docs", [
                ("node", 2, 0.015, 290), ("claude", 1, 0.005, 300), ("zsh", 1, 0, 9)]),
            "\(home)/notes-ios": usage(cpu: 0.001, mb: 296, watts: 0.05, upMinutes: 60 * 4, branch: "swiftui-settings", [
                ("claude", 1, 0.001, 288), ("zsh", 1, 0, 8)]),
            "\(home)/ml-notebooks": usage(cpu: 0.002, mb: 262, watts: 0.04, upMinutes: 60 * 27, branch: "main", [
                ("python3.12", 2, 0.002, 238), ("zsh", 1, 0, 9)]),
        ]
        store.workspaceHistory = store.workspaceUsage.mapValues { u in
            var h = WorkspaceHistory()
            for i in 0..<WorkspaceHistory.length {
                var s = u
                let wave = 0.75 + 0.35 * sin(Double(i) / 3.0) + (i % 9 == 4 ? 0.9 : 0)
                s.cpu = u.cpu * (i == WorkspaceHistory.length - 1 ? 1 : wave)
                s.memory = UInt64(Double(u.memory) * (0.9 + 0.1 * Double(i) / Double(WorkspaceHistory.length)))
                s.watts = (u.watts ?? 0) * (i == WorkspaceHistory.length - 1 ? 1 : 0.8 + 0.3 * sin(Double(i) / 3.0 + 0.5))
                h.append(s)
            }
            return h
        }

        // Usage
        var today = TokenTotals(); today.input = 1_200_000; today.output = 640_000; today.cacheRead = 148_000_000; today.cacheWrite = 2_900_000; today.messages = 486
        var week = TokenTotals(); week.input = 5_100_000; week.output = 2_800_000; week.cacheRead = 668_000_000; week.cacheWrite = 11_000_000; week.messages = 2_310
        let dayTokens = [38, 91, 64, 120, 87, 15, 6, 102, 133, 96, 148, 119, 141, 152].map { $0 * 1_000_000 }
        let cal = Calendar.current
        let days = dayTokens.enumerated().map { i, t in
            let date = cal.date(byAdding: .day, value: i - 13, to: cal.startOfDay(for: now))!
            return DayPoint(id: "d\(i)", date: date, tokens: t, isToday: i == 13)
        }
        let hourTokens = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 9, 31, 22, 47, 18, 28, 44].map { $0 * 1_000_000 }
        let hourStart = cal.dateInterval(of: .hour, for: now)!.start
        let hours = hourTokens.enumerated().map { i, t in
            HourPoint(id: hourStart.addingTimeInterval(Double(i - 23) * 3600), tokens: t, messages: t / 700_000, isNow: i == 23)
        }
        var claude = UsageSummary()
        claude.found = true
        claude.today = today; claude.week = week
        claude.last14 = days
        claude.last24 = hours
        claude.tokens24 = hourTokens.reduce(0, +)
        claude.sessions24 = 6
        claude.sessionsToday = 6
        claude.topProjects = [Ranked(name: "storefront-web", value: 92_000_000), Ranked(name: "billing-api", value: 38_000_000),
                              Ranked(name: "docs-site", value: 12_000_000), Ranked(name: "notes-ios", value: 6_000_000)]
        claude.topModels = [Ranked(name: "Opus 5.5", value: 112_000_000), Ranked(name: "Sonnet 5.5", value: 36_000_000)]
        // Costs come from the real price table: each model's share of the period's tokens, priced as that model.
        let demoModelIDs = ["Opus 5.5": "claude-opus-5-5", "Sonnet 5.5": "claude-sonnet-5-5", "gpt-5-codex": "gpt-5-codex"]
        func priced(_ t: TokenTotals, _ models: [Ranked], _ projects: [Ranked], _ f: Double) -> PeriodUsage {
            let modelSum = Double(models.reduce(0) { $0 + $1.value })
            let projectSum = Double(projects.reduce(0) { $0 + $1.value })
            var usage = PeriodUsage(totals: t)
            usage.models = models.map { m in
                let share = Double(m.value) / max(modelSum, 1)
                let part = TokenTotals(input: Int(Double(t.input) * share), output: Int(Double(t.output) * share),
                                       cacheRead: Int(Double(t.cacheRead) * share), cacheWrite: Int(Double(t.cacheWrite) * share))
                let cost = Pricing.cost(part, model: demoModelIDs[m.name] ?? m.name, oneHourShare: 0.3)
                usage.cost += cost ?? 0
                return Ranked(name: m.name, value: Int(Double(m.value) * f), cost: cost)
            }
            usage.projects = projects.map { Ranked(name: $0.name, value: Int(Double($0.value) * f), cost: usage.cost * Double($0.value) / max(projectSum, 1)) }
            return usage
        }
        func period(_ t: TokenTotals, _ f: Double) -> PeriodUsage { priced(t, claude.topModels, claude.topProjects, f) }
        var fortnight = TokenTotals(); fortnight.input = 9_800_000; fortnight.output = 5_400_000; fortnight.cacheRead = 1_240_000_000; fortnight.cacheWrite = 21_000_000; fortnight.messages = 4_700
        claude.periods = [period(today, 1), period(week, 4.5), period(fortnight, 8.5)]
        for i in claude.periods.indices {   // about a quarter of it from subagents
            claude.periods[i].subagentTokens = claude.periods[i].totals.total * 27 / 100
            claude.periods[i].subagentCost = claude.periods[i].cost * 0.24
        }
        store.claude = claude

        var codex = UsageSummary()
        codex.found = true
        var cToday = TokenTotals(); cToday.input = 410_000; cToday.output = 96_000; cToday.cacheRead = 9_000_000; cToday.messages = 42
        codex.today = cToday; codex.week = cToday
        codex.last14 = days.map { DayPoint(id: $0.id, date: $0.date, tokens: $0.tokens / 14, isToday: $0.isToday) }
        codex.last24 = hours.map { HourPoint(id: $0.id, tokens: $0.tokens / 14, messages: $0.messages / 14, isNow: $0.isNow) }
        codex.tokens24 = codex.last24.reduce(0) { $0 + $1.tokens }
        codex.sessions24 = 2
        codex.topProjects = [Ranked(name: "ml-notebooks", value: 9_000_000)]
        codex.topModels = [Ranked(name: "gpt-5-codex", value: 9_500_000)]
        codex.periods = [1.0, 4.5, 8.5].map { f in
            var t = cToday; t.input = Int(Double(t.input) * f); t.output = Int(Double(t.output) * f); t.cacheRead = Int(Double(t.cacheRead) * f)
            return priced(t, codex.topModels, codex.topProjects, f)
        }
        store.codex = codex
        store.codexLimits = [
            RateLimit(label: "5-hour", usedPercent: 21, resetsAt: now.addingTimeInterval(3.4 * 3600), window: 5 * 3600),
            RateLimit(label: "Weekly", usedPercent: 34, resetsAt: now.addingTimeInterval(4.1 * 86400), window: 7 * 86400),
        ]
        store.usageLoading = false

        // Claude plan limits (only shown with the plan limits setting, which --demo switches on in memory)
        store.claudePlan = ClaudePlanLimits.Result(limits: [
            RateLimit(label: "5-hour", usedPercent: 55, resetsAt: now.addingTimeInterval(2.2 * 3600), window: 5 * 3600),
            RateLimit(label: "Weekly", usedPercent: 38, resetsAt: now.addingTimeInterval(3.5 * 86400), window: 7 * 86400),
        ], plan: "Max 5x")
        // DASHBAR_DEMO_RATE_LIMITED=1 shows the rate-limited wait with nothing to show; =stale shows earlier limits
        // kept through it (with a 5-hour limit on course to run out, to see that forecast too).
        switch ProcessInfo.processInfo.environment["DASHBAR_DEMO_RATE_LIMITED"] {
        case "stale"?:
            var kept = ClaudePlanLimits.Result(limits: [
                RateLimit(label: "5-hour", usedPercent: 80, resetsAt: now.addingTimeInterval(2.5 * 3600), window: 5 * 3600),
                RateLimit(label: "Weekly", usedPercent: 38, resetsAt: now.addingTimeInterval(3.5 * 86400), window: 7 * 86400),
            ], plan: "Pro", fetchedAt: now.addingTimeInterval(-125))
            kept.stale = .rateLimited
            store.claudePlan = kept
            store.claudePlanRetryAt = now.addingTimeInterval(190)
        case _?:
            store.claudePlan = ClaudePlanLimits.Result(plan: "Pro", problem: ClaudePlanLimits.rateLimitedMessage, transient: true)
            store.claudePlanRetryAt = now.addingTimeInterval(45)
        case nil: break
        }
        // DASHBAR_DEMO_STATUSLINE=1 shows limits read from Claude Code's status line (no plan name: only the endpoint
        // knows it); =old makes that reading 25 minutes old, to see the age line.
        // DASHBAR_DEMO_RUNS_OUT=early puts Claude's 5-hour limit at 83% three hours in, running out 1h 22m before its
        // reset; =reset at 83% with 51 minutes left, running out within a minute of its reset.
        switch ProcessInfo.processInfo.environment["DASHBAR_DEMO_RUNS_OUT"] {
        case "early"?:
            store.claudePlan?.limits[0] = RateLimit(label: "5-hour", usedPercent: 83, resetsAt: now.addingTimeInterval(2 * 3600), window: 5 * 3600)
        case "reset"?:
            // Elapsed e with 83 * (5h - e) = 17 * e + 83 * 30 s: 100% lands 30 seconds before the reset.
            store.claudePlan?.limits[0] = RateLimit(label: "5-hour", usedPercent: 83, resetsAt: now.addingTimeInterval(5 * 3600 - 14_915), window: 5 * 3600)
        default: break
        }
        if let mode = ProcessInfo.processInfo.environment["DASHBAR_DEMO_STATUSLINE"] {
            store.claudePlan = ClaudePlanLimits.Result(limits: store.claudePlan?.limits ?? [],
                                                       fetchedAt: now.addingTimeInterval(mode == "old" ? -25 * 60 : -40),
                                                       source: .statusLine)
        }

        // DASHBAR_DEMO_ACCOUNTS=2 reads two Claude Code accounts, "Personal" and "Work": sessions and usage say which,
        // and the Work account's limits sit under the Personal ones.
        if ProcessInfo.processInfo.environment["DASHBAR_DEMO_ACCOUNTS"].flatMap(Int.init).map({ $0 >= 2 }) == true {
            let work: Set<String> = ["s1", "s2"]
            store.sessions = store.sessions.map { s in
                var s = s
                s.account = work.contains(s.id) ? "Work" : "Personal"
                return s
            }
            store.claudeDefaultLabel = "Personal"
            func share(_ f: Double) -> UsageSummary {
                var s = claude
                s.periods = claude.periods.map { p in
                    var p = p
                    p.totals = TokenTotals(input: Int(Double(p.totals.input) * f), output: Int(Double(p.totals.output) * f),
                                           cacheRead: Int(Double(p.totals.cacheRead) * f), cacheWrite: Int(Double(p.totals.cacheWrite) * f),
                                           messages: Int(Double(p.totals.messages) * f))
                    p.cost *= f
                    return p
                }
                return s
            }
            store.claudeAccountUsage = [AccountUsage(label: "Work", summary: share(0.68)), AccountUsage(label: "Personal", summary: share(0.32))]
            store.claudeAccountLimits = [AccountLimits(label: "Work", path: "/Users/demo/.claude-work", limits: [
                RateLimit(label: "5-hour", usedPercent: 72, resetsAt: now.addingTimeInterval(1.4 * 3600), window: 5 * 3600),
                RateLimit(label: "Weekly", usedPercent: 51, resetsAt: now.addingTimeInterval(2.2 * 86400), window: 7 * 86400),
            ], fetchedAt: now.addingTimeInterval(-90))]
        }

        // System
        var sys = SystemSnapshot()
        sys.cpu = 0.34; sys.cpuUser = 0.24; sys.cpuSystem = 0.10; sys.load = [3.1, 2.7, 2.4]; sys.cores = 12
        sys.memTotal = 36 * 1_073_741_824
        sys.memApp = 14 * 1_073_741_824; sys.memWired = 4 * 1_073_741_824; sys.memCompressed = 3 * 1_073_741_824
        sys.memUsed = sys.memApp + sys.memWired + sys.memCompressed
        sys.swapUsed = 512 * 1_048_576; sys.pressure = .normal
        sys.netDown = 2_400_000; sys.netUp = 180_000
        sys.gpu = 0.18
        sys.diskTotal = 994 * 1_000_000_000; sys.diskFree = 421 * 1_000_000_000
        sys.battery = 82; sys.charging = false; sys.onAC = false; sys.batteryMinutes = 5 * 60 + 20
        sys.uptime = 3 * 86400 + 4 * 3600
        sys.chip = "Apple M3 Pro"
        store.system = sys
        var history = SystemHistory()
        for i in 0..<SystemHistory.length {
            var s = sys
            let wave = sin(Double(i) / 4.0)
            s.cpu = max(0.04, min(0.9, 0.32 + 0.18 * wave + (i % 7 == 0 ? 0.2 : 0)))
            s.memUsed = UInt64(Double(sys.memUsed) * (0.97 + 0.03 * sin(Double(i) / 9)))
            s.gpu = max(0.02, 0.15 + 0.1 * sin(Double(i) / 5 + 1))
            s.netDown = max(20_000, 1_800_000 + 1_500_000 * sin(Double(i) / 3))
            s.netUp = max(5_000, 150_000 + 120_000 * sin(Double(i) / 6))
            history.append(s)
        }
        store.history = history
        store.cpuHistory = history.cpu
        store.topApps = [
            AppUsage(key: "xcode", name: "Xcode", appPath: "/Applications/Xcode.app", cpu: 0.092),
            AppUsage(key: "chrome", name: "Google Chrome", appPath: "/Applications/Google Chrome.app", cpu: 0.061),
            AppUsage(key: "code", name: "Visual Studio Code", appPath: "/Applications/Visual Studio Code.app", cpu: 0.044),
            AppUsage(key: "terminal", name: "Terminal", appPath: "/System/Applications/Utilities/Terminal.app", cpu: 0.018),
        ]

        // Clean-up
        store.cleanup = [
            CleanupItem(path: "\(home)/storefront-web/node_modules", kind: "node_modules", project: "storefront-web", size: 1_480_000_000),
            CleanupItem(path: "\(home)/billing-api/node_modules", kind: "node_modules", project: "billing-api", size: 920_000_000),
            CleanupItem(path: "\(home)/storefront-web/.next", kind: ".next", project: "storefront-web", size: 610_000_000),
            CleanupItem(path: "\(home)/docs-site/node_modules", kind: "node_modules", project: "docs-site", size: 540_000_000),
            CleanupItem(path: "\(home)/notes-ios/.build", kind: ".build", project: "notes-ios", size: 1_150_000_000),
            CleanupItem(path: "~/Library/Developer/Xcode/DerivedData", kind: "DerivedData", project: "Xcode", size: 2_300_000_000),
        ]
        store.cleanupScanned = true
        store.lastCleanupScan = now.addingTimeInterval(-120)
        // DASHBAR_DEMO_CLEANUP=empty: nothing left to rebuild; =scanning: the first scan still running; =many: more
        // folders than the panel shows at once, so the list scrolls under the pinned move bar.
        switch ProcessInfo.processInfo.environment["DASHBAR_DEMO_CLEANUP"] {
        case "empty": store.cleanup = []
        case "scanning": store.cleanup = []; store.cleanupScanned = false; store.lastCleanupScan = nil
        case "many":
            let more: [(String, String, UInt64)] = [
                ("recipe-box", "node_modules", 780_000_000), ("pixel-forge", "node_modules", 660_000_000),
                ("trail-maps", "node_modules", 430_000_000), ("ledger-ui", "node_modules", 390_000_000),
                ("chat-widget", "node_modules", 310_000_000), ("design-tokens", "node_modules", 120_000_000),
                ("trail-maps", ".next", 280_000_000), ("ledger-ui", ".turbo", 95_000_000),
                ("weather-kit", ".build", 840_000_000), ("pixel-forge", ".parcel-cache", 1_020_000_000),
                ("habit-tracker", ".build", 360_000_000),
            ]
            store.cleanup += more.map { CleanupItem(path: "\(home)/\($0.0)/\($0.1)", kind: $0.1, project: $0.0, size: $0.2) }
        default: break
        }
        if ProcessInfo.processInfo.environment["DASHBAR_DEMO_GOOGLE"] != nil { applyGoogle(to: store, now: now) }
        if ProcessInfo.processInfo.environment["DASHBAR_DEMO_CODEX"] != nil { applyCodex(to: store, now: now) }
        if let mode = ProcessInfo.processInfo.environment["DASHBAR_DEMO_OPENCODE"] { applyOpenCode(to: store, now: now, waiting: mode == "waiting") }
        if let mode = ProcessInfo.processInfo.environment["DASHBAR_DEMO_COPILOT"] { applyCopilot(to: store, now: now, waiting: mode == "waiting") }
        if ProcessInfo.processInfo.environment["DASHBAR_DEMO_WORST"] != nil { applyWorstCase(to: store, now: now, home: home) }
        if let quiet = ProcessInfo.processInfo.environment["DASHBAR_DEMO_QUIET"] { applyQuiet(to: store, now: now, long: quiet == "long") }
        if ProcessInfo.processInfo.environment["DASHBAR_DEMO_LONG_NAMES"] != nil { applyLongNames(to: store, now: now, home: home) }
        // DASHBAR_DEMO_LOOSE_SERVER=1 adds a dev server outside every workspace (a Docker container), which Overview lists.
        if ProcessInfo.processInfo.environment["DASHBAR_DEMO_LOOSE_SERVER"] != nil {
            var l = Listener(pid: 9400, port: 5432, command: "com.docker.backend", address: "127.0.0.1")
            l.cmdline = "com.docker.backend postgres:16"
            l.isDev = true   // a Docker container by its command line (`isDocker`)
            l.memory = 164 * 1_048_576
            l.started = now.addingTimeInterval(-6 * 3600)
            store.listeners.append(l)
        }
        // DASHBAR_DEMO_IDLE=1: Codex is installed but unused in the period and reports no limits, so its Usage card folds.
        if ProcessInfo.processInfo.environment["DASHBAR_DEMO_IDLE"] != nil {
            store.codex = UsageSummary(found: true)
            store.codexLimits = []
            store.codexAccountLimits = []
        }
        // DASHBAR_DEMO_NO_LIMITS=1: no plan limits from any tool (nothing set up yet, or nothing reported).
        if ProcessInfo.processInfo.environment["DASHBAR_DEMO_NO_LIMITS"] != nil {
            store.claudePlan = nil
            store.claudeAccountLimits = []
            store.codexLimits = []
            store.codexAccountLimits = []
            store.antigravityLimits = nil
        }
        applyHistory(to: store, now: now)
        store.lastUpdated = now
    }

    /// DASHBAR_DEMO_QUIET=1: an ordinary quiet moment. Every agent idle, no dev servers, no subagents or prompts, and
    /// plan limits at 0% early in their windows (too early for a pace reading), with one small weekly figure. The last
    /// agent went idle 4 minutes ago, so Overview still features it; =long makes that 32 minutes, so nothing is featured.
    @MainActor static func applyQuiet(to store: Store, now: Date, long: Bool = false) {
        store.sessions = store.sessions.map { s in
            let since = long ? min(s.since, now.addingTimeInterval(-32 * 60)) : s.since
            var quiet = LiveSession(id: s.id, pid: s.pid, name: s.name, cwd: s.cwd, status: "idle", since: since,
                                    entrypoint: s.entrypoint, root: s.root)
            quiet.account = s.account; quiet.configDir = s.configDir; quiet.agent = s.agent
            return quiet
        }
        store.permissionRequests = []
        store.subagents = [:]
        store.listeners = []
        store.spawned = [:]
        store.claudePlan = ClaudePlanLimits.Result(limits: [
            RateLimit(label: "5-hour", usedPercent: 0, resetsAt: now.addingTimeInterval(4.9 * 3600), window: 5 * 3600),
            RateLimit(label: "Weekly", usedPercent: 0, resetsAt: now.addingTimeInterval(6.9 * 86400), window: 7 * 86400),
            RateLimit(label: "Extra usage", usedPercent: 27, resetsAt: nil, window: nil,
                      credits: RateLimit.Credits(spent: 10.80, limit: 40, currency: "USD")),
        ], plan: "Max 5x")
        store.codexLimits = [
            RateLimit(label: "5-hour", usedPercent: 0, resetsAt: now.addingTimeInterval(4.95 * 3600), window: 5 * 3600),
            RateLimit(label: "Weekly", usedPercent: 3, resetsAt: now.addingTimeInterval(5 * 86400), window: 7 * 86400),
        ]
    }


    /// DASHBAR_DEMO_LONG_NAMES=1: an everyday mix whose names are long enough to strain the Overview's width. One Claude
    /// session went idle 2 minutes ago in a workspace with no dev servers (so its subtitle is a path), run from T3 Code
    /// under a labelled account; an Antigravity CLI agent has been idle for hours in another; and the plan limits strip
    /// has a labelled Claude account beside Antigravity's longest limit name, as its status line names it.
    @MainActor static func applyLongNames(to store: Store, now: Date, home: String) {
        func minutes(_ m: Double) -> Date { now.addingTimeInterval(-m * 60) }
        var claude = LiveSession(id: "n1", pid: 9501, name: "Should we start thinking about creating a popout dashboard window",
                                 cwd: "\(home)/dashboard-kit", status: "idle", since: minutes(2), entrypoint: "T3 Code",
                                 root: "\(home)/dashboard-kit")
        claude.account = "Personal"
        var agy = LiveSession(id: "n2", pid: 9502, name: "Development", cwd: home, status: "idle",
                              since: minutes(10 * 60 + 47), entrypoint: "cli", root: home)
        agy.agent = .antigravityCLI
        store.sessions = [claude, agy]
        store.contexts = ["n1": ContextInfo(used: 80_000, window: 1_000_000)]
        store.permissionRequests = []
        store.subagents = [:]
        store.listeners = []
        store.spawned = [:]
        store.otherAgents = []
        store.claudeDefaultLabel = "Personal"
        store.claudeAccountLimits = []
        store.claudePlan = ClaudePlanLimits.Result(limits: [
            RateLimit(label: "5-hour", usedPercent: 11, resetsAt: now.addingTimeInterval(3.8 * 3600), window: 5 * 3600),
            RateLimit(label: "Weekly", usedPercent: 4, resetsAt: now.addingTimeInterval(6.1 * 86400), window: 7 * 86400),
        ], plan: "Max 5x")
        store.codex.found = false
        store.codexLimits = []
        store.codexAccountLimits = []
        let resetW = 5.2 * 86400
        let json = """
        {"written_at":\(now.addingTimeInterval(-60).timeIntervalSince1970),"plan_tier":"Google AI Pro","quota":{
         "gemini-weekly":{"remaining_fraction":1,"reset_in_seconds":\(resetW)},
         "gemini-argon-weekly":{"remaining_fraction":0.95,"reset_in_seconds":\(resetW)},
         "3p-weekly":{"remaining_fraction":1,"reset_in_seconds":\(resetW)}}}
        """
        store.googleSources = [.antigravityCLI]
        store.antigravityLimits = AntigravityStatusLine.parseLimits(Data(json.utf8), now: now)
    }

    /// DASHBAR_DEMO_WORST=1: data that strains the layout. Ten sessions (the island lists five), two context windows filling
    /// up, a dev server on twelve
    /// ports and, with DASHBAR_DEMO_PERMISSION=1, a long command and three more prompts (one with no session row).
    @MainActor static func applyWorstCase(to store: Store, now: Date, home: String) {
        func minutes(_ m: Double) -> Date { now.addingTimeInterval(-m * 60) }
        let names = ["Tidy up the release script", "Port the importer to async", "Bump the design tokens",
                     "Add retries to the sync job", "Write the onboarding copy", "Profile the search index"]
        let extra = names.enumerated().map { i, name in
            LiveSession(id: "w\(i)", pid: Int32(9200 + i), name: name, cwd: "\(home)/project-\(i + 1)",
                        status: i < 2 && !store.permissionRequests.isEmpty ? "waiting" : i % 2 == 0 ? "busy" : "idle",
                        since: minutes(Double(5 + i * 7)), entrypoint: "cli", root: "\(home)/project-\(i + 1)",
                        waitingFor: i < 2 && !store.permissionRequests.isEmpty ? "permission prompt" : nil)
        }
        store.sessions += extra
        store.contexts["w2"] = ContextInfo(used: 780_000, window: 1_000_000, model: "claude-opus-5-5")
        store.contexts["w4"] = ContextInfo(used: 912_000, window: 1_000_000, model: "claude-opus-5-5")
        // One process on twelve ports, outside any project (so the Servers card lists it on Overview too).
        store.listeners += (8080...8091).map { port in
            var l = Listener(pid: 9300, port: port, command: "node", address: "127.0.0.1")
            l.cmdline = "node services/gateway.js"
            l.isDev = true
            l.memory = 96 * 1_048_576
            l.started = minutes(300)
            return l
        }
        guard var first = store.permissionRequests.first else { return }
        let lines = ["set -euo pipefail", "npm ci", "npm run build", "npm test -- --runInBand",
                     "rm -rf dist/tmp", "tar -czf release.tgz dist", "scp release.tgz deploy@staging.example:/srv/app/",
                     "ssh deploy@staging.example 'cd /srv/app && tar -xzf release.tgz && ./restart.sh'",
                     "curl -fsS https://staging.example/health", "echo done"]
        first = PermissionRequest(id: first.id, sessionId: first.sessionId, cwd: first.cwd, tool: first.tool,
                                  input: ["command": lines.joined(separator: " && \\\n  "), "description": "Build, test and deploy to staging"],
                                  agentType: nil, created: first.created, expires: first.expires, pid: first.pid)
        func request(_ n: Int, session: String, cwd: String, command: String) -> PermissionRequest {
            PermissionRequest(id: String(repeating: "\(n)", count: 32), sessionId: session, cwd: cwd, tool: "Bash",
                              input: ["command": command], agentType: nil, created: minutes(0.2), expires: minutes(0.2).addingTimeInterval(60),
                              pid: Int32(9200 + n))
        }
        store.permissionRequests = [first,
                                    request(1, session: "w0", cwd: "\(home)/project-1", command: "./scripts/release.sh --dry-run"),
                                    request(2, session: "w1", cwd: "\(home)/project-2", command: "swift test"),
                                    request(3, session: "gone", cwd: "\(home)/project-9", command: "make lint")]
    }
}
