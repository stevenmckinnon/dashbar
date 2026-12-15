import Foundation
import Testing
@testable import Dashbar

/// The Dashbar window's words: its sidebar's figures, the Overview table's columns and the Today column. All data is
/// invented.
@Suite struct WindowRulesTests {
    let now = Date(timeIntervalSince1970: 1_796_308_320)
    private func ago(_ s: TimeInterval) -> Date { now.addingTimeInterval(-s) }

    @Test func tableHeadingCountsWorkspacesAndSessions() {
        #expect(ReadoutRules.windowTableHeading(workspaces: 6, sessions: 7) == "6 workspaces · 7 sessions")
        #expect(ReadoutRules.windowTableHeading(workspaces: 1, sessions: 1) == "1 workspace · 1 session")
        #expect(ReadoutRules.windowTableHeading(workspaces: 0, sessions: 0) == "0 workspaces · 0 sessions")
        #expect(ReadoutRules.windowTableHeading(workspaces: 1, sessions: 3) == "1 workspace · 3 sessions")
        #expect(ReadoutRules.windowTableHeading(workspaces: 5, sessions: 1) == "5 workspaces · 1 session")
    }

    @Test func energyGoesBeforeCPU() {
        // 100 fixed, 50 each, the Workspace column needs 180.
        #expect(ReadoutRules.windowColumns(content: 380, fixed: 100, cpu: 50, energy: 50, minWorkspace: 180) == (true, true))
        #expect(ReadoutRules.windowColumns(content: 379, fixed: 100, cpu: 50, energy: 50, minWorkspace: 180) == (true, false))
        #expect(ReadoutRules.windowColumns(content: 330, fixed: 100, cpu: 50, energy: 50, minWorkspace: 180) == (true, false))
        #expect(ReadoutRules.windowColumns(content: 329, fixed: 100, cpu: 50, energy: 50, minWorkspace: 180) == (false, false))
    }

    @Test func agentNoteNamesTheHostOrTheOthers() {
        #expect(ReadoutRules.windowAgentNote(host: nil, others: []) == nil)
        #expect(ReadoutRules.windowAgentNote(host: "Ghostty", others: []) == "Ghostty")
        #expect(ReadoutRules.windowAgentNote(host: "Ghostty", others: [("Codex", "idle")]) == "+ Codex, idle")
        #expect(ReadoutRules.windowAgentNote(host: nil, others: [("Codex", "idle"), ("Claude Code", "idle")]) == "+ 2 idle")
        #expect(ReadoutRules.windowAgentNote(host: nil, others: [("Codex", "idle"), ("Claude Code", "working")]) == "+ 2 more")
    }

    @Test func agentStateWords() {
        #expect(ReadoutRules.agentStateWord(.needsYou) == "needs you")
        #expect(ReadoutRules.agentStateWord(.working) == "working")
        #expect(ReadoutRules.agentStateWord(.finished) == "idle")
        #expect(ReadoutRules.agentStateWord(.idle) == "idle")
    }

    @Test func subagentsColumn() {
        #expect(ReadoutRules.windowSubagents(running: 0, done: 0) == nil)
        let both = ReadoutRules.windowSubagents(running: 3, done: 1)
        #expect(both?.value == "3" && both?.unit == "running" && both?.note == "+1 done")
        let running = ReadoutRules.windowSubagents(running: 2, done: 0)
        #expect(running?.value == "2" && running?.unit == "running" && running?.note == nil)
        let done = ReadoutRules.windowSubagents(running: 0, done: 2)
        #expect(done?.value == "2" && done?.unit == "done" && done?.note == nil)
    }

    @Test func serverColumn() {
        #expect(ReadoutRules.windowServer(ports: []) == (nil, nil))
        #expect(ReadoutRules.windowServer(ports: [5173]) == (5173, nil))
        #expect(ReadoutRules.windowServer(ports: Array(3000..<3012)) == (nil, "12 ports"))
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

    @Test func compactResetIsShorter() {
        let fmt = ReadoutFormat(locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!)
        let soon = now.addingTimeInterval(2 * 3600 + 11 * 60)
        #expect(ReadoutRules.compactReset("resets 16:43 · in 2h 11m", resetsAt: soon, now: now, format: fmt)
                == "resets in " + Words.minutes(soon.timeIntervalSince(now)))
        let later = now.addingTimeInterval(3 * 86400)
        #expect(ReadoutRules.compactReset("resets Sun 14:32", resetsAt: later, now: now, format: fmt)
                == "resets " + fmt.dayAndTime(later))
        #expect(ReadoutRules.compactReset("", resetsAt: soon, now: now, format: fmt) == "")
        #expect(ReadoutRules.compactReset("resets 16:43", resetsAt: nil, now: now, format: fmt) == "resets 16:43")
    }

    private func today(_ t: ReadoutRules.TodayInput) -> [String] {
        ReadoutRules.windowToday(t).map { l in
            let c = l.cell
            return "\(c.label)=\(c.value)\(c.unit.map { " " + $0 } ?? "")\(c.note.map { " (" + $0 + ")" } ?? "")"
        }
    }

    @Test func todayWithEverything() {
        let lines = today(.init(tokens: 4_200_000, sessions: 7, cost: 12.4, subagentShare: 0.31, servers: 3,
                                serverMemory: 900_000_000, rebuildable: 7_000_000_000, largest: ("Xcode", 2_300_000_000)))
        #expect(lines.count == 5)
        #expect(lines[0].hasPrefix("Tokens=") && lines[0].hasSuffix("(7 sessions)"))
        #expect(lines[1] == "At API prices=≈ $12")
        #expect(lines[2] == "Subagents' share=31 %")
        #expect(lines[3] == "Servers ›=3 (" + Fmt.bytes(900_000_000) + ")")
        #expect(lines[4].hasPrefix("Rebuildable ›=") && lines[4].hasSuffix("(Xcode " + Fmt.diskBytes(2_300_000_000) + ")"))
        #expect(ReadoutRules.windowToday(.init()).map(\.line) == [.tokens, .subagents, .servers, .rebuildable])
    }

    @Test func todayNeverSaysZeroForUnknown() {
        let lines = today(.init(tokens: 0, sessions: 1, cost: nil, subagentShare: nil, servers: 0, rebuildable: nil))
        #expect(lines.count == 4)   // no cost line when cost is hidden
        #expect(lines[0].hasSuffix("(1 session)"))
        #expect(lines[1] == "Subagents' share=—")
        // A count of none is "0"; unknown is "—"; the word "None" is in no cell.
        #expect(lines[2] == "Servers ›=0")
        #expect(lines[3] == "Rebuildable ›=—")
        #expect(today(.init(rebuildable: 0))[3] == "Rebuildable ›=0 GB")
    }
}
