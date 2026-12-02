import Foundation
import Testing
import SwiftUI
@testable import Dashbar

/// What the panel's Overview shows, and when: workspaces grouped by state, the Servers card, the clean-up line and the plan strip.
@Suite struct OverviewRulesTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func session(_ id: String, _ status: String, minutesAgo: Double, root: String) -> LiveSession {
        LiveSession(id: id, pid: 1, name: id, cwd: root, status: status, since: now.addingTimeInterval(-minutesAgo * 60),
                    entrypoint: "cli", root: root,
                    waitingFor: status == "waiting" ? "permission prompt" : nil)
    }

    private func workspace(_ name: String, _ status: String, minutesAgo: Double) -> Workspace {
        let root = "/tmp/demo/\(name)"
        return Workspace(root: root, sessions: [session(name, status, minutesAgo: minutesAgo, root: root)])
    }

    // MARK: Workspace groups

    /// Each group's title and its workspaces' names, in order.
    private func grouped(_ ws: [Workspace], working: (Workspace) -> Bool = { $0.isBusy }) -> [String: [String]] {
        Dictionary(uniqueKeysWithValues: OverviewRules.groups(ws, now: now, working: working).map {
            ($0.group.title, $0.workspaces.map(\.name))
        })
    }

    @Test func groupsComeInStateOrderAndEmptyOnesAreLeftOut() {
        let ws = [workspace("idle", "idle", minutesAgo: 60), workspace("busy", "busy", minutesAgo: 1),
                  workspace("waits", "waiting", minutesAgo: 5), workspace("done", "idle", minutesAgo: 2)]
        #expect(OverviewRules.groups(ws, now: now).map(\.group) == [.needsYou, .working, .justFinished, .idle])
        let quiet = [workspace("a", "idle", minutesAgo: 30), workspace("b", "idle", minutesAgo: 45)]
        #expect(OverviewRules.groups(quiet, now: now).map(\.group) == [.idle])
        #expect(OverviewRules.groups([], now: now).isEmpty)
        #expect(OverviewRules.Group.allCases.map(\.title) == ["Needs you", "Working", "Just finished", "Idle"])
        #expect(OverviewRules.Group.allCases.filter(\.isActive) == [.needsYou, .working, .justFinished])
    }

    /// The complaint this design answers: two workspaces working at once must be equals, not one featured over the other.
    @Test func twoWorkingWorkspacesShareTheWorkingGroup() {
        let ws = [workspace("storefront", "busy", minutesAgo: 4), workspace("billing", "busy", minutesAgo: 1)]
        #expect(grouped(ws) == ["Working": ["storefront", "billing"]])
    }

    @Test func waitingBeatsWorkingInTheSameWorkspace() {
        let root = "/tmp/demo/both"
        let both = Workspace(root: root, sessions: [session("x", "busy", minutesAgo: 1, root: root),
                                                    session("y", "waiting", minutesAgo: 3, root: root)])
        #expect(OverviewRules.group(of: both, now: now) == .needsYou)
        // Waiting comes first even when another workspace is working.
        #expect(grouped([workspace("other", "busy", minutesAgo: 1), both]) == ["Needs you": ["both"], "Working": ["other"]])
    }

    @Test func subagentsAtWorkCountAsWorking() {
        let ws = [workspace("recent", "idle", minutesAgo: 1), workspace("helpers", "idle", minutesAgo: 50)]
        let groups = grouped(ws) { $0.isBusy || $0.name == "helpers" }
        #expect(groups == ["Working": ["helpers"], "Just finished": ["recent"]])
    }

    @Test func justFinishedLastsTenMinutes() {
        #expect(OverviewRules.group(of: workspace("a", "idle", minutesAgo: 0.5), now: now) == .justFinished)
        #expect(OverviewRules.group(of: workspace("b", "idle", minutesAgo: 9.9), now: now) == .justFinished)
        #expect(OverviewRules.group(of: workspace("c", "idle", minutesAgo: 10), now: now) == .idle)
        #expect(OverviewRules.group(of: workspace("d", "idle", minutesAgo: 95), now: now) == .idle)
        // The latest change in the workspace counts: one recent session keeps it in view.
        let root = "/tmp/demo/mixed"
        let mixed = Workspace(root: root, sessions: [session("old", "idle", minutesAgo: 80, root: root),
                                                     session("new", "idle", minutesAgo: 4, root: root)])
        #expect(OverviewRules.group(of: mixed, now: now) == .justFinished)
    }

    @Test func aWorkspaceWithOnlyDevServersIsIdle() {
        var server = Listener(pid: 2, port: 3000, command: "node", address: "127.0.0.1")
        server.isDev = true
        let w = Workspace(root: "/tmp/demo/server-only", servers: [server])
        #expect(OverviewRules.group(of: w, now: now) == .idle)
    }

    @Test func orderWithinAGroupIsTheOrderTheyCameIn() {
        let ws = [workspace("zeta", "busy", minutesAgo: 1), workspace("alpha", "busy", minutesAgo: 30),
                  workspace("mid", "idle", minutesAgo: 90), workspace("beta", "busy", minutesAgo: 5),
                  workspace("aaa", "idle", minutesAgo: 60)]
        #expect(grouped(ws) == ["Working": ["zeta", "alpha", "beta"], "Idle": ["mid", "aaa"]])
    }

    @Test func aCardListsThreeSessionsWaitingFirstAndEverySessionWithAPrompt() {
        let root = "/tmp/demo/many"
        let statuses = ["idle", "busy", "idle", "waiting", "busy", "idle"]
        let w = Workspace(root: root, sessions: statuses.enumerated().map { i, st in
            session("s\(i)", st, minutesAgo: Double(i), root: root)
        })
        #expect(OverviewRules.shownSessions(w, prompted: []).map(\.id) == ["s3", "s1", "s4"])
        // A prompt under an idle-looking session (its status not written yet) still gets its line.
        #expect(OverviewRules.shownSessions(w, prompted: ["s5"]).map(\.id) == ["s3", "s1", "s5"])
        let prompted: Set<String> = ["s0", "s2", "s3", "s5"]
        #expect(OverviewRules.shownSessions(w, prompted: prompted).map(\.id) == ["s3", "s0", "s2", "s5"])
        #expect(OverviewRules.shownSessions(workspace("one", "busy", minutesAgo: 1), prompted: []).count == 1)
    }

    // MARK: Servers card and clean-up line

    @Test func serversCardOnlyForServersOutsideEveryWorkspace() {
        #expect(!OverviewRules.showsServersCard(looseServers: []))
        var docker = Listener(pid: 2, port: 5432, command: "com.docker.backend", address: "127.0.0.1")
        docker.isDev = true
        #expect(OverviewRules.showsServersCard(looseServers: [docker]))
    }

    @Test func cleanupLineFromOneGigabyteOnceScanned() {
        #expect(!OverviewRules.showsCleanupLine(scanned: false, total: 7_000_000_000))
        #expect(!OverviewRules.showsCleanupLine(scanned: true, total: 999_999_999))
        #expect(OverviewRules.showsCleanupLine(scanned: true, total: 1_000_000_000))
        #expect(CleanupLine.text(7_000_000_000) == "7 GB of rebuildable caches")
    }

    // MARK: Plan strip

    private func limit(_ label: String, _ used: Double, hoursLeft: Double?, windowHours: Double?) -> RateLimit {
        RateLimit(label: label, usedPercent: used, resetsAt: hoursLeft.map { now.addingTimeInterval($0 * 3600) },
                  window: windowHours.map { $0 * 3600 })
    }

    @Test func tightestIsTheHighestShareWhenNothingIsRunningOut() {
        let fiveHour = limit("5-hour", 21, hoursLeft: 3.4, windowHours: 5)
        let weekly = limit("Weekly", 34, hoursLeft: 4.1 * 24, windowHours: 168)
        #expect(PlanStrip.tightest([fiveHour, weekly], now: now)?.label == "Weekly")
        // A tie keeps the provider's order.
        let a = limit("5-hour", 0, hoursLeft: 4.9, windowHours: 5), b = limit("Weekly", 0, hoursLeft: 160, windowHours: 168)
        #expect(PlanStrip.tightest([a, b], now: now)?.label == "5-hour")
        #expect(PlanStrip.tightest([], now: now) == nil)
    }

    @Test func tightestPrefersALimitOnCourseToRunOut() {
        // Half the 5-hour window gone with 60% used: on course to run out. The weekly is fuller but on pace.
        let fiveHour = limit("5-hour", 60, hoursLeft: 2.5, windowHours: 5)
        let weekly = limit("Weekly", 75, hoursLeft: 24, windowHours: 168)
        #expect(PlanStrip.atRisk(fiveHour.pace(now: now)))
        #expect(!PlanStrip.atRisk(weekly.pace(now: now)))
        #expect(PlanStrip.tightest([weekly, fiveHour], now: now)?.label == "5-hour")
        // Used up counts as at risk too, and shows its real figure.
        let usedUp = limit("Weekly", 104, hoursLeft: 24, windowHours: 168)
        #expect(PlanStrip.tightest([fiveHour, usedUp], now: now)?.label == "Weekly")
        #expect(Fmt.usedPercent(usedUp.usedPercent) == "104% used")
    }

    @Test func tightestLeavesOutLimitsWithNoWindowUnlessThereIsNothingElse() {
        // The owner's real quiet day: 5-hour 7%, Weekly 0%, Extra usage 27%. The strip headlines the 5-hour limit.
        let fiveHour = limit("5-hour", 7, hoursLeft: 4.6, windowHours: 5)
        let weekly = limit("Weekly", 0, hoursLeft: 6.9 * 24, windowHours: 168)
        let extra = limit("Extra usage", 27, hoursLeft: nil, windowHours: nil)
        #expect(!PlanStrip.isWindowed(extra))
        #expect(PlanStrip.tightest([fiveHour, weekly, extra], now: now)?.label == "5-hour")
        #expect(PlanStrip.tightest([extra, weekly], now: now)?.label == "Weekly")
        // A reset time alone (a status line reading with no window length) still counts as a window.
        let resetOnly = limit("Weekly", 2, hoursLeft: 30, windowHours: nil)
        #expect(PlanStrip.tightest([extra, resetOnly], now: now)?.label == "Weekly")
        // Extra usage on its own is still shown rather than nothing.
        #expect(PlanStrip.tightest([extra], now: now)?.label == "Extra usage")
    }

    @Test func stripCaptionOnlyWhenRunningOutOrUsedUp() {
        #expect(PlanStrip.showsCaption(.runsOut(now)))
        #expect(PlanStrip.showsCaption(.usedUp))
        #expect(!PlanStrip.showsCaption(.under))
        #expect(!PlanStrip.showsCaption(.onPace))
        #expect(!PlanStrip.showsCaption(nil))
    }

    @Test func stripRowReadsAsOneSentence() {
        let l = limit("5-hour", 55, hoursLeft: 2.2, windowHours: 5)
        #expect(PlanStrip.spoken(provider: "Claude", limit: l, now: now) == "Claude, 5-hour limit, 55 percent used, resets in 2h 12m")
        let out = limit("5-hour", 80, hoursLeft: 2.5, windowHours: 5)
        #expect(PlanStrip.spoken(provider: "Claude", limit: out, now: now).contains("At this rate, runs out"))
    }

    @Test func secondTabIsCalledUsageButKeepsItsKey() {
        #expect(PanelTab.agents.title == "Usage")
        #expect(PanelTab.agents.rawValue == "agents")
        #expect(PanelTab.allCases.firstIndex(of: .agents) == 1)   // still ⌘2
    }

    @Test func stripShortLabelUsesTheWindowName() {
        let argon = RateLimit(label: "Gemini Argon · Weekly", usedPercent: 5, resetsAt: nil, window: 7 * 86400)
        #expect(PlanStrip.shortLabel(argon) == "Weekly")
        let noWindow = RateLimit(label: "Claude and GPT · Daily", usedPercent: 5, resetsAt: nil)
        #expect(PlanStrip.shortLabel(noWindow) == "Daily")
        let plain = RateLimit(label: "Extra usage", usedPercent: 27, resetsAt: nil)
        #expect(PlanStrip.shortLabel(plain) == "Extra usage")
    }

    /// The owner's panel: a labelled Claude account beside Antigravity's longest limit name pushed the card (and with it
    /// the whole Overview) wider than the panel. Every row must fit the card, however long the names.
    @MainActor @Test(arguments: [
        ["Claude", "Codex"],
        ["Claude · Personal", "Antigravity"],
        ["Claude · A very long account name indeed", "Codex · Another long account name", "Antigravity"],
    ])
    func stripRowsFitTheCard(names: [String]) {
        let now = Date()
        let limits = [
            RateLimit(label: "5-hour", usedPercent: 11, resetsAt: now.addingTimeInterval(3.8 * 3600), window: 5 * 3600),
            RateLimit(label: "Gemini Argon · Weekly", usedPercent: 5, resetsAt: now.addingTimeInterval(5 * 86400), window: 7 * 86400),
        ]
        let rows = names.enumerated().map { i, name in
            PlanStripRow.Model(id: name, name: name, symbol: "asterisk", tint: .orange, fill: .orange,
                               limit: limits[i % limits.count], note: nil)
        }
        let columns = PlanStripRow.Columns(rows, now: now)
        #expect(columns.lineWidth <= PlanStripRow.Columns.contentWidth)
        #expect(columns.name > 0 && columns.label > 0)
        // A one-line row never shows a limit name cut in the middle: a long one gives way to its window's name.
        if !columns.stacked {
            #expect(columns.labels.values.allSatisfy { !$0.contains("Argon") })
        }
    }

    @MainActor @Test func stripStacksForALabelledAccountAndKeepsTheFullLimitName() {
        let now = Date()
        let rows = [
            PlanStripRow.Model(id: "claude", name: "Claude · Personal", symbol: "asterisk", tint: .orange, fill: .orange,
                               limit: RateLimit(label: "5-hour", usedPercent: 11, resetsAt: now.addingTimeInterval(3.8 * 3600), window: 5 * 3600),
                               note: nil),
            PlanStripRow.Model(id: "antigravity", name: "Antigravity", symbol: "sparkle", tint: .indigo, fill: .indigo,
                               limit: RateLimit(label: "Gemini Argon · Weekly", usedPercent: 5, resetsAt: now.addingTimeInterval(5 * 86400), window: 7 * 86400),
                               note: nil),
        ]
        let columns = PlanStripRow.Columns(rows, now: now)
        #expect(columns.stacked)
        #expect(columns.labels["antigravity"] == "Gemini Argon · Weekly")
        #expect(columns.labels["claude"] == "5-hour")
        #expect(columns.lineWidth <= PlanStripRow.Columns.contentWidth)
    }
}
