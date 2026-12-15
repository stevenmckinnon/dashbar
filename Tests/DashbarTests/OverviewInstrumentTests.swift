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

/// The Overview table: rows numbered in page order, prompts under their row, the Idle fold, and the filter.
@Suite struct OverviewTableTests {
    let now = Date(timeIntervalSince1970: 1_796_308_320)
    typealias G = OverviewRules.GroupedWorkspaces
    typealias TP = OverviewRules.TablePrompt

    private func ws(_ name: String, _ statuses: [String] = ["idle"]) -> Workspace {
        let root = "/tmp/demo/" + name
        return Workspace(root: root, sessions: statuses.enumerated().map { i, st in
            LiveSession(id: "\(name)-\(i)", pid: 1, name: "\(name) task \(i)", cwd: root, status: st,
                        since: now.addingTimeInterval(-60), entrypoint: "cli", root: root)
        })
    }
    private func prompt(_ id: String, _ name: String, secondsAgo: TimeInterval, answerable: Bool = true) -> TP {
        TP(id: id, root: "/tmp/demo/" + name, asked: now.addingTimeInterval(-secondsAgo), answerable: answerable)
    }
    private var groups: [G] {
        [G(group: .needsYou, workspaces: [ws("billing-api", ["waiting", "busy"])]),
         G(group: .working, workspaces: [ws("storefront-web", ["busy"]), ws("mobile-app", ["busy"])]),
         G(group: .idle, workspaces: ["a", "b", "c", "d", "e"].map { ws("idle-" + $0) })]
    }

    @Test func rowsAreNumberedAndPromptsFollowTheirRowOldestFirst() {
        let t = OverviewRules.table(groups, prompts: [prompt("p2", "billing-api", secondsAgo: 20), prompt("p1", "billing-api", secondsAgo: 90)])
        #expect(t.groups.map(\.group) == [.needsYou, .working, .idle])
        #expect(t.groups.flatMap { $0.rows.map(\.number) } == Array(1...8))
        #expect(t.groups[0].rows[0].prompts.map(\.id) == ["p1", "p2"])
        // Counts are agents in the group's state: billing-api's working agent counts under neither heading.
        #expect(t.groups.map(\.count) == [1, 2, 5])
        let mixed = ws("storefront-web", ["busy", "idle"])
        #expect(OverviewRules.groupCount(mixed, .working) == 1)
        #expect(OverviewRules.groupCount(mixed, .working, working: { _ in true }) == 2)   // the store's rule: subagents running
        #expect(OverviewRules.groupCount(ws("two-idle", ["idle", "idle"]), .idle) == 2)
        // A workspace with only dev servers has no agent: it adds nothing, so "Idle 3" agrees with "Idle agents 3".
        #expect(OverviewRules.groupCount(Workspace(root: "/tmp/demo/servers-only"), .idle) == 0)
        #expect(OverviewRules.groupCount(Workspace(root: "/tmp/demo/servers-only"), .justFinished) == 0)
        // A prompt whose session isn't read is still one agent waiting.
        #expect(OverviewRules.groupCount(Workspace(root: "/tmp/demo/ghost"), .needsYou) == 1)
        // Idle folds to three; the hidden rows have no stops, the fold row is last.
        #expect(t.groups[2].hidden == 2 && t.groups[2].foldShown)
        #expect(t.stops == [.row("/tmp/demo/billing-api"), .prompt("p1"), .prompt("p2"), .row("/tmp/demo/storefront-web"),
                            .row("/tmp/demo/mobile-app"), .row("/tmp/demo/idle-a"), .row("/tmp/demo/idle-b"), .row("/tmp/demo/idle-c"),
                            .row(OverviewRules.foldStop)])
        #expect(t.matched == 8 && t.total == 8)
        // Opened, every Idle row has a stop and the fold row stays (it says "Show fewer").
        let opened = OverviewRules.table(groups, prompts: [], idleOpened: true)
        #expect(opened.groups[2].hidden == 0 && opened.groups[2].foldShown && opened.stops.count == 9)
    }

    @Test func aPromptWithNoRowGetsOneUnderNeedsYou() {
        let quiet = [G(group: .idle, workspaces: [ws("docs-site")])]
        let t = OverviewRules.table(quiet, prompts: [prompt("p", "ghost", secondsAgo: 30)])
        #expect(t.groups.map(\.group) == [.needsYou, .idle])
        #expect(t.groups[0].rows.map(\.id) == ["/tmp/demo/ghost"] && t.groups[0].rows[0].prompts.map(\.id) == ["p"])
        #expect(t.groups[0].count == 1)   // no sessions read: it still counts once
        // Appended after Needs you's own rows when that group exists.
        let u = OverviewRules.table(groups, prompts: [prompt("p", "ghost", secondsAgo: 30)])
        #expect(u.groups[0].rows.map(\.workspace.name) == ["billing-api", "ghost"])
    }

    @Test func aPromptUnderAnIdleRowIsNeverFoldedAway() {
        let t = OverviewRules.table(groups, prompts: [prompt("p", "idle-e", secondsAgo: 30)])
        #expect(t.groups[2].hidden == 0 && !t.groups[2].foldShown)
        #expect(t.stops.contains(.prompt("p")))
    }

    @Test func theFilterKeepsGroupsAndPromptedRows() {
        let t = OverviewRules.table(groups, prompts: [prompt("p", "billing-api", secondsAgo: 30)], query: "store")
        #expect(t.groups.map(\.group) == [.needsYou, .working])
        #expect(t.groups[1].rows.map(\.workspace.name) == ["storefront-web"])
        #expect(t.matched == 2 && t.total == 8)
        #expect(OverviewRules.filterCount(matched: t.matched, total: t.total) == "2 of 8")
        // Filtering never folds.
        let idle = OverviewRules.table(groups, prompts: [], query: "idle")
        #expect(idle.groups.map(\.group) == [.idle] && idle.groups[0].hidden == 0 && !idle.groups[0].foldShown)
        // Numbers follow what shows.
        #expect(idle.groups[0].rows.map(\.number) == [1, 2, 3, 4, 5])
    }

    @Test func columnsSayWhatTheTimeIs() {
        #expect(OverviewRules.Group.allCases.map(OverviewRules.column) == ["waiting", "running for", "finished", "idle for"])
    }

    @Test func modelsAndAgentsAsARowNamesThem() {
        #expect(OverviewRules.modelFamily("claude-opus-5-5") == "Opus")
        #expect(OverviewRules.modelFamily("claude-sonnet-4-5-20250929") == "Sonnet")
        #expect(OverviewRules.modelFamily("claude-haiku-4-5") == "Haiku")
        #expect(OverviewRules.modelFamily("gpt-5-codex") == nil && OverviewRules.modelFamily(nil) == nil)
        #expect(OverviewRules.agentModel(.claude, model: "claude-opus-5-5") == "Opus")
        #expect(OverviewRules.agentModel(.claude, model: nil) == nil)
        #expect(OverviewRules.agentModel(.codex, model: "gpt-5") == "Codex")
        #expect(OverviewRules.agentModel(.copilot, model: nil) == "Copilot")
        #expect(OverviewRules.agentLabel(.claude, model: "claude-sonnet-5-5") == "Claude · Sonnet")
        #expect(OverviewRules.agentLabel(.claude, model: nil) == "Claude")
        #expect(OverviewRules.agentLabel(.codex, model: "claude-opus-5-5") == "Codex")
    }

    @Test func captionKeepsTheTailWhole() {
        let c = OverviewRules.caption(title: "Fix invoice rounding", subagentsRunning: 3, account: "Work", model: "Opus", context: 42,
                                      agents: 2, host: "Terminal")
        // Both numbers say what they count: subagents, and the context window's use (not plan used).
        #expect(c.text == "Fix invoice rounding" && c.plus == "+3 subagents" && c.tail == "· Work · Opus · 42% context · 2 agents")
        #expect(OverviewRules.caption(title: "T", subagentsRunning: 1, account: nil, model: nil, context: nil, agents: 1, host: nil).plus
                == "+1 subagent")
        // No model or context: the app it runs in, unless the title already is it.
        let bare = OverviewRules.caption(title: "Codex", subagentsRunning: 0, account: nil, model: nil, context: nil, agents: 1, host: "Terminal")
        #expect(bare.plus == nil && bare.tail == "· Terminal")
        #expect(OverviewRules.caption(title: "Terminal", subagentsRunning: 0, account: nil, model: nil, context: nil, agents: 1,
                                      host: "Terminal").tail == nil)
        // A session named after its tool doesn't repeat it as the model.
        #expect(OverviewRules.caption(title: "Copilot", subagentsRunning: 0, account: nil, model: "Copilot", context: nil, agents: 1,
                                      host: nil).tail == nil)
    }

    @Test func rowTimes() {
        #expect(OverviewRules.rowValue(.working, since: now.addingTimeInterval(-249), now: now) == "4:09")
        #expect(OverviewRules.rowValue(.needsYou, since: now.addingTimeInterval(-35), now: now) == "35s")
        #expect(OverviewRules.rowValue(.idle, since: now.addingTimeInterval(-95 * 60), now: now) == "1h 35m")
        #expect(OverviewRules.rowValue(.idle, since: nil, now: now) == "—")
    }

    @Test func footerHintsFollowTheKeyboard() {
        let p = PromptFocus.Prompt(id: "p", asked: now, answerable: true)
        let q = PromptFocus.Prompt(id: "q", asked: now, answerable: false)
        func keys(_ h: [(key: String, word: String)]) -> [String] { h.map { "\($0.key) \($0.word)" } }
        #expect(keys(OverviewRules.keyHints(target: nil, cursorOnRow: true)) == ["↑↓ select", "⏎ open", "1–5 tabs", "⌘K filter"])
        #expect(keys(OverviewRules.keyHints(target: p, cursorOnRow: false)) == ["⏎ allow once", "⌫ deny", "↑↓ select", "⌘K filter"])
        #expect(keys(OverviewRules.keyHints(target: q, cursorOnRow: false)) == ["⌘O open session", "↑↓ select", "⌘K filter"])
        // On a row, Return opens it even while a prompt is ringed.
        #expect(keys(OverviewRules.keyHints(target: p, cursorOnRow: true)).contains("⏎ open"))
    }

    @Test func warningsSplitAtTheFirstSentence() {
        let w = OverviewRules.warningParts("Claude Code's log format changed. Usage may be incomplete until Dashbar is updated.")
        #expect(w.lead == "Claude Code's log format changed." && w.rest == "Usage may be incomplete until Dashbar is updated.")
        #expect(OverviewRules.warningParts("One sentence only").rest == nil)
        #expect(OverviewRules.staleReason(rateLimited: true) == "Claude asked Dashbar to wait before checking again")
        #expect(OverviewRules.staleReason(rateLimited: false) == "the last check failed (no connection, or a problem at Anthropic)")
    }
}
