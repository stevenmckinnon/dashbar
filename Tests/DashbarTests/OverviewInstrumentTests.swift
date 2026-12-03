import Foundation
import Testing
@testable import Dashbar

/// The Instrument additions to Overview's rules: the Idle fold, ports, and agent counts per state.
@Suite struct OverviewInstrumentTests {
    let now = Date(timeIntervalSince1970: 1_796_308_320)

    @Test func idleFoldsAtFiveRowsOrMore() {
        #expect(OverviewRules.idleFold(count: 4) == (4, 0))   // a fold never hides a single row
        #expect(OverviewRules.idleFold(count: 5) == (3, 2))
        #expect(OverviewRules.idleFold(count: 9) == (3, 6))
        #expect(OverviewRules.idleFold(count: 9, opened: true) == (9, 0))
        #expect(OverviewRules.idleFold(count: 9, filtering: true) == (9, 0))
        #expect(OverviewRules.idleFold(count: 0) == (0, 0))
        #expect(OverviewRules.idleFoldTitle(hidden: 2, opened: false) == "2 more idle")
        #expect(OverviewRules.idleFoldTitle(hidden: 2, opened: true) == "Show fewer")
    }

    @Test func portsShowTheFirstThreeThenACount() {
        let twelve = Array(8080...8091)
        #expect(OverviewRules.shownPorts(twelve) == ([8080, 8081, 8082], 9))
        #expect(OverviewRules.shownPorts([3000, 3001, 3002]) == ([3000, 3001, 3002], 0))
        #expect(OverviewRules.shownPorts([]) == ([], 0))
    }

    private func session(_ id: String, _ status: String, minutesAgo: Double) -> LiveSession {
        LiveSession(id: id, pid: 1, name: id, cwd: "/tmp/demo/\(id)", status: status, since: now.addingTimeInterval(-minutesAgo * 60),
                    entrypoint: "cli", root: "/tmp/demo/\(id)")
    }

    @Test func agentCountsPerState() {
        let sessions = [session("a", "waiting", minutesAgo: 1), session("b", "busy", minutesAgo: 4), session("c", "busy", minutesAgo: 2),
                        session("d", "idle", minutesAgo: 4), session("e", "idle", minutesAgo: 40)]
        #expect(OverviewRules.agentCounts(sessions, now: now) == .init(needsYou: 1, working: 2, finished: 1, idle: 1))
        // The store's working rule (subagents running) counts an idle agent as working.
        #expect(OverviewRules.agentCounts(sessions, now: now, working: { $0.isBusy || $0.id == "e" })
                == .init(needsYou: 1, working: 3, finished: 1, idle: 0))
        #expect(OverviewRules.agentState(session("w", "waiting", minutesAgo: 1), now: now, working: { _ in true }) == .needsYou)
    }
}
