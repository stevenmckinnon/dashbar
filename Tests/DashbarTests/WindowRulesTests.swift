import Foundation
import Testing
@testable import Dashbar

/// The Dashbar window's words: its sidebar's figures and what Overview's rows say. All data is invented.
@Suite struct WindowRulesTests {
    let now = Date(timeIntervalSince1970: 1_796_308_320)
    private func ago(_ s: TimeInterval) -> Date { now.addingTimeInterval(-s) }

    /// What a row says when the pointer or the keyboard is on it: only what is known, never a dash.
    @Test func rowDetailSaysOnlyWhatIsKnown() {
        #expect(ReadoutRules.windowRowDetail(what: "Claude · Sonnet", context: 6, others: nil, cpu: 0.02, memory: 610_000_000)
                == "Claude Sonnet · context 6% · CPU 2% · " + Fmt.bytes(610_000_000))
        #expect(ReadoutRules.windowRowDetail(what: "Codex", context: nil, others: "+ 2 idle", cpu: 0.003, memory: 420_000_000)
                == "Codex + 2 idle · CPU 0.3% · " + Fmt.bytes(420_000_000))
        #expect(ReadoutRules.windowRowDetail(what: "python jupyter-lab", context: nil, others: nil, cpu: nil, memory: nil) == "python jupyter-lab")
        #expect(ReadoutRules.windowRowDetail(what: nil, context: nil, others: nil, cpu: nil, memory: nil) == "")
    }

    @Test func rowCaptionKeepsTheTailWhole() {
        var c = ReadoutRules.windowCaption(title: "Add Stripe checkout", subagentsRunning: 3, account: nil)
        #expect(c.text == "Add Stripe checkout" && c.tail == "· 3 subagents")
        c = ReadoutRules.windowCaption(title: "Add Stripe checkout", subagentsRunning: 1, account: "Work")
        #expect(c.tail == "· Work · 1 subagent")
        #expect(ReadoutRules.windowCaption(title: "Codex", subagentsRunning: 0, account: nil).tail == nil)
    }

    /// A context window that is filling up shows without pointing at the row; a roomy one doesn't.
    @Test func onlyAFillingContextShowsByItself() {
        #expect(ReadoutRules.windowContextNote(nil) == nil)
        #expect(ReadoutRules.windowContextNote(0.34) == nil)
        #expect(ReadoutRules.windowContextNote(0.72)?.text == "context 72%" && ReadoutRules.windowContextNote(0.72)?.tone == .attention)
        #expect(ReadoutRules.windowContextNote(0.91)?.text == "context 91%" && ReadoutRules.windowContextNote(0.91)?.tone == .problem)
    }

    @Test func otherAgentsInAWorkspaceAreNamedOrCounted() {
        #expect(ReadoutRules.windowOthers([]) == nil)
        #expect(ReadoutRules.windowOthers([("Codex", "idle")]) == "+ Codex, idle")
        #expect(ReadoutRules.windowOthers([("Codex", "idle"), ("Claude Code", "idle")]) == "+ 2 idle")
        #expect(ReadoutRules.windowOthers([("Codex", "idle"), ("Claude Code", "working")]) == "+ 2 more")
    }

    @Test func agentStateWords() {
        #expect(ReadoutRules.agentStateWord(.needsYou) == "needs you")
        #expect(ReadoutRules.agentStateWord(.working) == "working")
        #expect(ReadoutRules.agentStateWord(.finished) == "idle")
        #expect(ReadoutRules.agentStateWord(.idle) == "idle")
    }

    @Test func sidebarValues() {
        #expect(ReadoutRules.sidebarValue(.needsYou, prompts: 1, since: ago(34), ports: [], now: now) == Fmt.span(34))
        #expect(ReadoutRules.sidebarValue(.needsYou, prompts: 2, since: ago(34), ports: [], now: now) == "2 · " + Fmt.span(34))
        #expect(ReadoutRules.sidebarValue(.working, prompts: 0, since: ago(249), ports: [3000], now: now) == "4:09")
        #expect(ReadoutRules.sidebarValue(.idle, prompts: 0, since: nil, ports: [5173], now: now) == ":5173")
        #expect(ReadoutRules.sidebarValue(.justFinished, prompts: 0, since: ago(60), ports: Array(8080..<8092), now: now) == ":8080 +11")
        #expect(ReadoutRules.sidebarValue(.idle, prompts: 0, since: nil, ports: [], now: now) == "")
        #expect(ReadoutRules.sidebarValue(.working, prompts: 0, since: nil, ports: [], now: now) == "")
    }
}
