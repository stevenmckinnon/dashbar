import Foundation
import Testing
@testable import Dashbar

/// The Instrument readouts: each tab's sentence, figure and cells, worded as the design's mock words them for its demo
/// situation (Thu 3 Dec 2026, 14:32). All data is invented.
@Suite struct ReadoutRulesTests {
    /// Thu 3 Dec 2026 14:32:00 UTC.
    let now = Date(timeIntervalSince1970: 1_796_308_320)
    let fmt = ReadoutFormat(locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!)

    typealias Agent = OverviewInput.Agent
    typealias Ask = OverviewInput.Ask

    private func ago(_ s: TimeInterval) -> Date { now.addingTimeInterval(-s) }
    private func agent(_ id: String, _ ws: String, _ state: OverviewInput.AgentState, _ secondsAgo: TimeInterval) -> Agent {
        Agent(id: id, workspace: ws, state: state, since: ago(secondsAgo))
    }
    private func permission(_ id: String, session: String, _ ws: String, waited: TimeInterval, wait: TimeInterval,
                            agent: String = "Claude · Opus", context: Int? = nil, port: Int? = nil) -> Ask {
        Ask(id: id, sessionID: session, workspace: ws, kind: .permission(action: "Run a command"), agent: agent, tool: "claude",
            asked: ago(waited), expires: ago(waited).addingTimeInterval(wait), context: context, port: port)
    }
    private func question(_ id: String, session: String, _ ws: String, waited: TimeInterval) -> Ask {
        Ask(id: id, sessionID: session, workspace: ws, kind: .question, agent: "Codex", tool: "codex", asked: ago(waited), expires: nil)
    }
    private func lines(_ r: Readout) -> [String] { [r.sentence.line1, r.sentence.line2] }
    private func cells(_ r: Readout) -> [String] {
        r.cells.map { "\($0.label)=\($0.value)\($0.unit.map { " " + $0 } ?? "")\($0.note.map { " (" + $0 + ")" } ?? "")" }
    }

    /// The mock's limits: Claude 5-hour 55% and Codex weekly 34%, both on course.
    var limits: [OverviewInput.Limit] {
        [.init(tool: "Claude", window: "5-hour", usedPercent: 55, verdict: .onCourse(atReset: 88), resetsAt: now.addingTimeInterval(131 * 60)),
         .init(tool: "Codex", window: "Weekly", usedPercent: 34, verdict: .onCourse(atReset: 61), resetsAt: now.addingTimeInterval(4 * 86400))]
    }

    /// The working frame's agents: two working, three idle.
    var workingAgents: [Agent] {
        [agent("s-store", "storefront-web", .working, 249), agent("s-mobile", "mobile-app", .working, 183),
         agent("s-bill", "billing-api", .idle, 95 * 60), agent("s-docs", "docs-site", .idle, 95 * 60), agent("s-notes", "notes-ios", .idle, 170 * 60)]
    }

    // MARK: Overview: needs you

    @Test func onePromptWordedAsTheMock() {
        var agents = workingAgents
        agents[2] = agent("s-bill", "billing-api", .needsYou, 35)
        let i = OverviewInput(agents: agents, asks: [permission("p1", session: "s-bill", "billing-api", waited: 35.125, wait: 60, context: 12, port: 4000)],
                              subagentsRunning: 3, servers: 4, limits: limits)
        let r = ReadoutRules.overview(i, now: now, format: fmt)
        #expect(lines(r) == ["billing-api wants", "to run a command."])
        #expect(r.figure.value == "0:24" && r.figure.tenths == ".8" && r.figure.caption == "left to answer here")
        #expect(r.figure.tone == .needsYou)
        // The wait as the row writes it, unit set tight ("35s", never "35 s").
        #expect(cells(r) == ["Agent=Claude · Opus", "Waiting=35s", "Context=12 %", "Server=:4000"])
        #expect(r.cells[0].tool == "claude" && r.cells[3].isLink)
        // When the time is up the prompt is answered in its session: nothing is denied.
        #expect(r.band == .countdown(waited: 35.125, total: 60, endLabel: "then in the session"))
        #expect(ReadoutRules.headerCounts(i).map(\.text) == ["1 needs you", "2 working"])
    }

    @Test func oneQuestionAsksAndCountsUp() {
        let i = OverviewInput(agents: [agent("s2", "billing-api", .needsYou, 65)], asks: [question("q", session: "s2", "billing-api", waited: 65)])
        let r = ReadoutRules.overview(i, now: now, format: fmt)
        #expect(lines(r) == ["billing-api asks", "you a question."])
        #expect(r.figure.value == "1:05" && r.figure.tenths == nil && r.figure.caption == "waiting")
        #expect(r.band == nil)
        // Unknown or not applicable is a dash, never "None".
        #expect(cells(r) == ["Agent=Codex", "Waiting=1m", "Context=—", "Server=—"])
    }

    /// The mock's "several prompts" frame: two in billing-api (one a question), one in storefront-web.
    var threeAsks: [Ask] {
        [permission("p1", session: "s-bill", "billing-api", waited: 130, wait: 180),
         question("p2", session: "s-bill-codex", "billing-api", waited: 65),
         permission("p3", session: "s-store", "storefront-web", waited: 40, wait: 180, agent: "Claude · Sonnet")]
    }

    @Test func severalPromptsWordedAsTheMock() {
        let agents = [agent("s-bill", "billing-api", .needsYou, 130), agent("s-bill-codex", "billing-api", .needsYou, 65),
                      agent("s-store", "storefront-web", .needsYou, 40), agent("s-mobile", "mobile-app", .working, 281)]
        let i = OverviewInput(agents: agents, asks: threeAsks)
        let r = ReadoutRules.overview(i, now: now, format: fmt)
        #expect(lines(r) == ["Three agents need you.", "billing-api has waited longest."])
        #expect(r.figure.value == "0:50" && r.figure.caption == "left on the oldest")
        #expect(r.band == .countdown(waited: 130, total: 180, endLabel: "then in the session"))
        #expect(cells(r) == ["Oldest waited=2m 10s", "Workspaces=2", "Permissions=2", "Questions=1"])
        #expect(ReadoutRules.headerCounts(i).map(\.text) == ["3 need you", "1 working"])
    }

    @Test func aQuestionOldestHasNoCountdown() {
        let asks = [question("q", session: "a", "billing-api", waited: 65), permission("p", session: "b", "storefront-web", waited: 10, wait: 180)]
        let r = ReadoutRules.overview(OverviewInput(asks: asks), now: now, format: fmt)
        #expect(r.figure.value == "1:05" && r.figure.caption == "the oldest has waited" && r.figure.tenths == nil)
        #expect(r.band == nil)
        #expect(lines(r) == ["Two agents need you.", "billing-api has waited longest."])
    }

    // MARK: Overview: working, quiet, paused, nothing

    @Test func workingWordedAsTheMock() {
        let i = OverviewInput(agents: workingAgents, subagentsRunning: 3, servers: 4, limits: limits)
        let r = ReadoutRules.overview(i, now: now, format: fmt)
        #expect(lines(r) == ["Two agents working.", "Nothing needs you."])
        #expect(r.figure.value == "4:09" && r.figure.caption == "storefront-web, the longest" && r.figure.emphasis == "storefront-web")
        #expect(r.figure.tone == .working)
        #expect(cells(r) == ["Subagents=3 running", "Idle agents=3", "Servers=4", "Claude 5-hour=55 %"])
        #expect(ReadoutRules.headerCounts(i).map(\.text) == ["2 working"])
    }

    @Test func workingWithoutPlanLimitsShowsTokensToday() {
        let i = OverviewInput(agents: workingAgents, subagentsRunning: 3, servers: 4, tokensToday: 167_000_000)
        #expect(cells(ReadoutRules.overview(i, now: now, format: fmt)).last == "Tokens today=167 M")
    }

    @Test func aLimitRunningOutTakesTheReadoutWhenNothingNeedsYou() {
        var ls = limits
        ls[0].verdict = .runsOut(at: now.addingTimeInterval(91 * 60), held: false)
        let i = OverviewInput(agents: workingAgents, servers: 4, limits: ls)
        let r = ReadoutRules.overview(i, now: now, format: fmt)
        #expect(lines(r) == ["Claude runs out 40m before its reset.", ""])
        // A span as the verdict writes it, never "1:31", which reads as a running clock or a time of day.
        #expect(r.figure.value == "1h 31m" && r.figure.caption == "until the 5-hour limit is used up" && r.figure.tone == .needsYou)
        #expect(cells(r) == ["Used=55 %", "Resets=16:43", "Working=2", "Codex Weekly=On course"])
        var soon = ls
        soon[0].verdict = .runsOut(at: now.addingTimeInterval(37 * 60 + 40), held: false)
        #expect(ReadoutRules.overview(OverviewInput(agents: workingAgents, limits: soon), now: now, format: fmt).figure.value == "37m")
        soon[0].verdict = .runsOut(at: now.addingTimeInterval(30), held: false)
        #expect(ReadoutRules.overview(OverviewInput(agents: workingAgents, limits: soon), now: now, format: fmt).figure.value == "<1m")
        // Within a minute of the reset, or held there, there is no "0s before" to say.
        for at in [ls[0].resetsAt!.addingTimeInterval(-30), ls[0].resetsAt!] {
            var near = ls
            near[0].verdict = .runsOut(at: at, held: at == ls[0].resetsAt!)
            let n = ReadoutRules.overview(OverviewInput(agents: workingAgents, servers: 4, limits: near), now: now, format: fmt)
            #expect(lines(n) == ["Claude runs out about when it resets.", ""])
        }
        // A prompt still comes first.
        let asked = OverviewInput(agents: workingAgents, asks: [permission("p", session: "s-bill", "billing-api", waited: 5, wait: 60)], limits: ls)
        #expect(ReadoutRules.overview(asked, now: now, format: fmt).sentence.line1 == "billing-api wants")
    }

    @Test func quietWordedAsTheMock() {
        let agents = [agent("s-store", "storefront-web", .finished, 252), agent("s-bill", "billing-api", .idle, 38 * 60 + 5),
                      agent("s-mobile", "mobile-app", .idle, 52 * 60), agent("s-docs", "docs-site", .idle, 95 * 60),
                      agent("s-notes", "notes-ios", .idle, 170 * 60)]
        let quietLimits: [OverviewInput.Limit] = [.init(tool: "Claude", window: "5-hour", usedPercent: 2, verdict: .tooEarly),
                                                  .init(tool: "Codex", window: "Weekly", usedPercent: 3, verdict: .tooEarly)]
        let i = OverviewInput(agents: agents, servers: 0, limits: quietLimits, tokensToday: 162_000_000)
        let r = ReadoutRules.overview(i, now: now, format: fmt)
        #expect(lines(r) == ["All quiet.", "Five agents idle."])
        #expect(r.figure.value == "4:12" && r.figure.caption == "since storefront-web finished" && r.figure.tone == .neutral)
        // No servers is a count of none: "0", as the Servers tab writes it.
        #expect(cells(r) == ["Claude 5-hour=2 %", "Codex Weekly=3 %", "Servers=0", "Tokens today=162 M"])
        #expect(ReadoutRules.headerCounts(i).map(\.text) == ["5 idle"])
        #expect(ReadoutRules.headerCounts(i, showsIdle: false).isEmpty)
    }

    /// A limit whose name is too long for a cell ("Antigravity Weekly") is labelled by its window, with the tool's
    /// glyph before the value and the whole name for VoiceOver; short ones keep their runway title.
    @Test func aLongLimitNameIsShortenedNotCut() {
        let quiet: [OverviewInput.Limit] = [.init(tool: "Claude", window: "5-hour", usedPercent: 11, verdict: .tooEarly),
                                            .init(tool: "Antigravity", window: "Weekly", usedPercent: 5, verdict: .onCourse(atReset: 19))]
        let r = ReadoutRules.overview(OverviewInput(agents: [agent("a", "docs-site", .idle, 600)], limits: quiet), now: now, format: fmt)
        #expect(r.cells[0].label == "Claude 5-hour" && r.cells[0].tool == nil && r.cells[0].spokenLabel == nil)
        #expect(r.cells[1].label == "Weekly" && r.cells[1].tool == "google" && r.cells[1].spokenLabel == "Antigravity Weekly")
        #expect(r.cells[1].value == "5" && r.cells[1].unit == "%")
        for c in r.cells { #expect(c.label.count <= ReadoutRules.limitLabelFits) }
        #expect(ReadoutRules.limitCell(.init(tool: "Codex", window: "Weekly", usedPercent: 0), value: "On course").label == "Codex Weekly")
    }

    /// "%" sits tight against its figure ("55%"); word and quantity units keep their gap ("3 running", "7.0 GB").
    @Test func percentSitsTightOtherUnitsKeepTheirGap() {
        #expect(UnitGap.joined("%") == "%")
        #expect(UnitGap.padding("%") == 0)
        #expect(UnitGap.joined("GB") == "\u{2009}GB")
        #expect(UnitGap.padding("running") == UI.Instrument.Step.s2)
        #expect(UnitGap.joined(nil) == "")
    }

    /// VoiceOver says an estimate as "about", in the one form the rule writes.
    @Test func anEstimateIsSpokenAsAbout() {
        #expect(InstrumentSpeech.estimate(56.49) == "about $56")
        #expect(InstrumentSpeech.estimate(4.584) == "about $4.58")
        #expect(InstrumentSpeech.expand("Today, 12M tokens, " + UsageRules.estimate(1_204.4)) == "Today, 12M tokens, about $1,204")
    }

    @Test func pausedHoldsTheCells() {
        let live = OverviewInput(agents: workingAgents, subagentsRunning: 3, servers: 4, limits: limits)
        var i = live
        i.paused = true
        i.lastReading = now
        let r = ReadoutRules.overview(i, now: now.addingTimeInterval(600), format: fmt)
        #expect(lines(r) == ["Paused.", "Readings are on hold. Press ▶ to resume."])
        #expect(r.figure.value == "14:32" && r.figure.caption == "last reading")
        #expect(r.cells == ReadoutRules.overview(live, now: now.addingTimeInterval(600), format: fmt).cells)
        #expect(ReadoutRules.headerCounts(i).map(\.text) == ["Paused"])
    }

    @Test func nothingRunningAtAll() {
        let r = ReadoutRules.overview(OverviewInput(tokensToday: 4_200_000), now: now, format: fmt)
        #expect(lines(r) == ["No agents running.", "They show here when one starts."])
        #expect(r.figure.value == "4.2" && r.figure.unit == "M" && r.figure.caption == "tokens today")
        #expect(ReadoutRules.headerCounts(OverviewInput()).isEmpty)
    }

    // MARK: Counting

    @Test func singularAndPlural() {
        let one = OverviewInput(agents: [agent("a", "storefront-web", .working, 60)])
        let r1 = ReadoutRules.overview(one, now: now, format: fmt)
        #expect(r1.sentence.line1 == "One agent working." && r1.figure.caption == "in storefront-web")
        let idle = OverviewInput(agents: [agent("a", "docs-site", .idle, 3600)])
        #expect(ReadoutRules.overview(idle, now: now, format: fmt).sentence.line2 == "One agent idle.")
        #expect(ReadoutRules.headerCounts(OverviewInput(asks: [permission("p", session: "a", "x", waited: 1, wait: 60)])).map(\.text) == ["1 needs you"])
        let two = OverviewInput(asks: [permission("p", session: "a", "x", waited: 1, wait: 60), permission("q", session: "b", "y", waited: 2, wait: 60)])
        #expect(ReadoutRules.headerCounts(two).map(\.text) == ["2 need you"])
        let thirteen = OverviewInput(agents: (0..<13).map { agent("a\($0)", "w\($0)", .working, Double($0)) })
        #expect(ReadoutRules.overview(thirteen, now: now, format: fmt).sentence.line1 == "13 agents working.")
        let twelve = OverviewInput(agents: (0..<12).map { agent("a\($0)", "w\($0)", .working, Double($0)) })
        #expect(ReadoutRules.overview(twelve, now: now, format: fmt).sentence.line1 == "Twelve agents working.")
    }

    /// Counts are agents, not workspaces: two agents asking in one workspace are two.
    @Test func countsAreAgentsNotWorkspaces() {
        let asks = [permission("p1", session: "a", "billing-api", waited: 30, wait: 60),
                    permission("p2", session: "b", "billing-api", waited: 20, wait: 60)]
        let i = OverviewInput(agents: [agent("a", "billing-api", .needsYou, 30), agent("b", "billing-api", .needsYou, 20)], asks: asks)
        #expect(ReadoutRules.overview(i, now: now, format: fmt).sentence.line1 == "Two agents need you.")
        #expect(ReadoutRules.headerCounts(i).map(\.text) == ["2 need you"])
    }

    /// The header and the sentence come from the same counts: an asking session the agent list hasn't caught up with
    /// still counts once in both, and isn't also counted as working.
    @Test func headerAndSentenceAgree() {
        let asks = [permission("p1", session: "a", "billing-api", waited: 30, wait: 60), question("q", session: "c", "docs-site", waited: 10)]
        let i = OverviewInput(agents: [agent("a", "billing-api", .working, 300), agent("b", "storefront-web", .working, 60)], asks: asks)
        #expect(ReadoutRules.needsYouCount(i) == 2 && ReadoutRules.workingCount(i) == 1)
        #expect(ReadoutRules.overview(i, now: now, format: fmt).sentence.line1 == "Two agents need you.")
        #expect(ReadoutRules.headerCounts(i).map(\.text) == ["2 need you", "1 working"])
    }

    /// An agent waiting without a prompt passed in still reads as needing you, never "Nothing needs you".
    @Test func aWaitingAgentWithoutAnAskStillNeedsYou() {
        let i = OverviewInput(agents: [agent("a", "billing-api", .needsYou, 90), agent("b", "storefront-web", .working, 60)])
        let r = ReadoutRules.overview(i, now: now, format: fmt)
        #expect(lines(r) == ["One agent needs you.", "billing-api has waited longest."])
        #expect(r.figure.value == "1:30" && r.figure.tone == .needsYou)
        #expect(ReadoutRules.headerCounts(i).map(\.text) == ["1 needs you", "1 working"])
    }

    @Test func aLongWorkspaceNameIsCappedInTheMiddle() {
        let long = "customer-onboarding-identity-checks-v2"
        #expect(Words.middleTruncated(long) == "customer-onb…y-checks-v2")
        #expect(Words.middleTruncated(long).count == 24)
        #expect(Words.middleTruncated("billing-api") == "billing-api")
        #expect(Words.middleTruncated(String(repeating: "a", count: 24)).count == 24)
        #expect(Words.middleTruncated(String(repeating: "a", count: 25)).count == 24)
        let i = OverviewInput(asks: [permission("p", session: "a", long, waited: 5, wait: 60)])
        #expect(ReadoutRules.overview(i, now: now, format: fmt).sentence.line1 == "customer-onb…y-checks-v2 wants")
        let w = OverviewInput(agents: [agent("a", long, .working, 60), agent("b", "x", .working, 30)])
        #expect(ReadoutRules.overview(w, now: now, format: fmt).figure.emphasis == "customer-onb…y-checks-v2")
    }

    @Test func numbersInWords() {
        #expect((0...13).map { Words.number($0) } == ["no", "one", "two", "three", "four", "five", "six", "seven", "eight",
                                                     "nine", "ten", "eleven", "twelve", "13"])
        #expect(Words.count(1, "folder") == "One folder" && Words.count(6, "folder") == "Six folders")
        #expect(Words.clock(249) == "4:09" && Words.clock(3727) == "1:02:07" && Words.clock(24.9) == "0:24")
        #expect(Words.waited(35) == "35s" && Words.waited(130) == "2m 10s")
        #expect(Words.minutes(91 * 60 + 20) == "1h 31m" && Words.minutes(40 * 60) == "40m")
    }

    // MARK: Window: Overview

    @Test func windowOverviewWordsAsTheWindowMock() {
        var i = OverviewInput(asks: [permission("p1", session: "a", "billing-api", waited: 34, wait: 60, context: 12, port: 4000)], host: "Terminal")
        var r = ReadoutRules.windowOverview(i, now: now, format: fmt)
        #expect(lines(r) == ["billing-api wants to run a command.", "Answer here, or in Terminal."])
        #expect(r.figure.caption == "left to answer here" && r.figure.value == "0:26")

        i.asks = [question("q", session: "a", "billing-api", waited: 21)]
        r = ReadoutRules.windowOverview(i, now: now, format: fmt)
        #expect(lines(r) == ["billing-api is waiting for input.", "Answer it in Terminal."])
        #expect(r.figure.caption == "waiting for input" && r.band == nil)

        let three = OverviewInput(asks: [permission("p1", session: "a", "billing-api", waited: 34, wait: 60),
                                         question("p2", session: "b", "billing-api", waited: 21),
                                         permission("p3", session: "c", "storefront-web", waited: 8, wait: 60, agent: "Claude · Sonnet")])
        r = ReadoutRules.windowOverview(three, now: now, format: fmt)
        #expect(lines(r) == ["Three agents need you.", "billing-api has waited longest."])
        #expect(r.figure.caption == "left on the oldest, in billing-api" && r.figure.emphasis == "billing-api")
        #expect(ReadoutRules.headerCounts(three, showsIdle: false).map(\.text) == ["3 need you"])

        let working = OverviewInput(agents: workingAgents, subagentsRunning: 3, servers: 4, limits: limits)
        r = ReadoutRules.windowOverview(working, now: now, format: fmt)
        #expect(lines(r) == ["Two agents working.", "Nothing needs you."])
        #expect(cells(r).isEmpty)   // the list, the sidebar and Plan limits say it

        // One waiting while others work: the second line is about them, since the prompt says where to answer.
        i.agents = workingAgents
        r = ReadoutRules.windowOverview(i, now: now, format: fmt)
        #expect(lines(r) == ["billing-api is waiting for input.", "Two other agents are working."])
        i.agents = [agent("w", "storefront-web", .working, 60)]
        r = ReadoutRules.windowOverview(i, now: now, format: fmt)
        #expect(lines(r)[1] == "One other agent is working.")

        let quiet = OverviewInput(agents: [agent("a", "docs-site", .idle, 600)], servers: 4, limits: limits, tokensToday: 162_000_000)
        r = ReadoutRules.windowOverview(quiet, now: now, format: fmt)
        #expect(lines(r) == ["All quiet.", "Every agent is idle."])
        // As the panel's quiet figure: the time since the last agent finished, never a bare "0 working".
        #expect(r.figure.value == "10:00" && r.figure.caption == "since docs-site finished" && r.figure.emphasis == "docs-site")
        r = ReadoutRules.windowOverview(OverviewInput(tokensToday: 162_000_000), now: now, format: fmt)
        #expect(lines(r) == ["No agents running.", "They show here when one starts."])
    }

    /// A permission prompt Dashbar can't answer (no hook): it asks for permission, answered in the session.
    @Test func aPermissionWithoutTheHookIsAnsweredInTheSession() {
        let ask = Ask(id: "q:s", sessionID: "s", workspace: "billing-api", kind: .needsPermission, agent: "Claude · Opus", tool: "claude",
                      asked: ago(40), expires: nil)
        let i = OverviewInput(agents: [agent("s", "billing-api", .needsYou, 40)], asks: [ask], host: "Terminal")
        var r = ReadoutRules.overview(i, now: now, format: fmt)
        #expect(lines(r) == ["billing-api needs", "your permission."])
        #expect(r.band == nil)   // no countdown: Dashbar doesn't hold the prompt
        r = ReadoutRules.windowOverview(i, now: now, format: fmt)
        #expect(lines(r) == ["billing-api needs your permission.", "Answer it in Terminal."])
    }

    // MARK: Usage

    var todayTools: [(tool: String, tokens: Int)] { [("Claude", 154_000_000), ("Codex", 9_500_000), ("OpenCode", 3_500_000)] }

    private func usage(_ verdicts: [RunwayModel.Verdict], tokens: Int = 167_000_000) -> Readout {
        let names = [("Claude", "5-hour"), ("Claude", "Weekly"), ("Codex", "5-hour"), ("Codex", "Weekly")]
        let ls = zip(names, verdicts).map { ReadoutRules.UsageInput.Limit(tool: $0.0.0, window: $0.0.1, verdict: $0.1, resetsAt: now.addingTimeInterval(72 * 60)) }
        return ReadoutRules.usage(.init(limits: ls, tokensToday: tokens, toolTokens: tokens == 0 ? [] : todayTools, costToday: 77.09,
                                        sessionsToday: 9, subagentShare: 0.25, busiestHour: 11), now: now)
    }

    @Test func usageWordedAsTheMock() {
        let ok = RunwayModel.Verdict.onCourse(atReset: 60)
        let r = usage([ok, ok, ok, ok])
        #expect(lines(r) == ["Every limit is on course.", "Claude did 92% of today's work."])
        #expect(r.figure.value == "167" && r.figure.unit == "M" && r.figure.caption == "tokens today")
        #expect(cells(r) == ["At API prices=≈ $77", "Sessions=9", "Subagents=25 %", "Busiest hour=11:00"])

        let out = usage([.runsOut(at: now.addingTimeInterval(3600), held: false), ok, ok, ok])
        #expect(lines(out) == ["Claude's 5-hour runs out early.", "Codex has room to spare."])

        // At the reset (72 minutes away here) or held, it isn't early.
        let atReset = usage([.runsOut(at: now.addingTimeInterval(72 * 60 - 30), held: false), ok, ok, ok])
        #expect(lines(atReset) == ["Claude's 5-hour runs out", "about when it resets."])
        let held = usage([.runsOut(at: now.addingTimeInterval(3600), held: true), ok, ok, ok])
        #expect(lines(held) == ["Claude's 5-hour runs out", "about when it resets."])
    }

    @Test func usageAwkwardStates() {
        let ok = RunwayModel.Verdict.onCourse(atReset: 60)
        #expect(lines(usage([.usedUp, ok, ok, ok])) == ["Claude's 5-hour is used up.", "It resets in 1h 12m."])
        #expect(lines(usage([])) == ["No plan limits to show.", "Claude did 92% of today's work."])
        let idle = usage([ok, ok], tokens: 0)
        #expect(lines(idle) == ["Every limit is on course.", "Nothing used today."])
        #expect(idle.figure.value == "0" && idle.figure.unit == nil)
        #expect(lines(usage([.tooEarly, ok])) == ["No limit is running out.", "Claude did 92% of today's work."])
        let two = usage([.runsOut(at: now.addingTimeInterval(7200), held: false), ok, .runsOut(at: now.addingTimeInterval(3600), held: false), ok])
        #expect(lines(two) == ["Two limits run out early.", "Codex's 5-hour runs out first."])
    }

    @Test func usageShareOfTodaysWork() {
        func line2(_ tools: [(tool: String, tokens: Int)]) -> String {
            ReadoutRules.usage(.init(tokensToday: tools.reduce(0) { $0 + $1.tokens }, toolTokens: tools), now: now).sentence.line2
        }
        // One tool alone did all of it: said in words, short enough to sit beside the figure.
        #expect(line2([("Claude", 153_000_000)]) == "Claude did all of today's work.")
        // Another tool's sliver never rounds the leader up to 100%.
        #expect(line2([("Claude", 999_000), ("Codex", 1_000)]) == "Claude did 99% of today's work.")
        #expect(line2([("Claude", 920), ("Codex", 80)]) == "Claude did 92% of today's work.")
    }

    /// A longer range changes the figure's caption, the work line and the cells; the limits' line stays the same.
    @Test func usageOverLongerRange() {
        let ok = RunwayModel.Verdict.onCourse(atReset: 60)
        let ls = [ReadoutRules.UsageInput.Limit(tool: "Claude", window: "5-hour", verdict: ok, resetsAt: nil)]
        func range(_ p: UsagePeriod, tokens: Int = 1_140_000_000, tools: [(tool: String, tokens: Int)]? = nil,
                   busiest: Date? = nil) -> Readout {
            ReadoutRules.usage(.init(limits: ls, tokensToday: tokens,
                                     toolTokens: tools ?? [("Claude", 1_050_000_000), ("Codex", 90_000_000)],
                                     costToday: 410.5, sessionsToday: 9, subagentShare: 0.27, busiestHour: 11,
                                     period: p, busiestDay: busiest), now: now, format: fmt)
        }
        let week = range(.week, busiest: now.addingTimeInterval(-2 * 86400))
        #expect(lines(week) == ["Every limit is on course.", "Claude did 92% of the work."])
        #expect(week.figure.value == "1.14" && week.figure.unit == "B" && week.figure.caption == "tokens, last 7 days")
        // Sessions and the busiest hour are only known for the last day: per day and the busiest day instead.
        #expect(cells(week) == ["At API prices=≈ $411", "Per day=163 M", "Subagents=27 %", "Busiest day=Tue"])
        let fortnight = range(.fortnight, tokens: 2_000_000_000, tools: [("Claude", 2_000_000_000)], busiest: now)
        #expect(lines(fortnight) == ["Every limit is on course.", "Claude did all of the work."])
        #expect(fortnight.figure.caption == "tokens, last 14 days")
        #expect(cells(fortnight).last == "Busiest day=Today")
        #expect(cells(fortnight)[1] == "Per day=143 M")
        let none = range(.week, tokens: 0, tools: [])
        #expect(lines(none) == ["Every limit is on course.", "Nothing used in 7 days."])
        #expect(cells(none).last == "Busiest day=—")
        // Every line still fits beside the figure.
        #expect([week, fortnight, none].flatMap(lines).allSatisfy { $0.count <= ReadoutRules.usageLineFits })
        // Today keeps its own words.
        #expect(lines(range(.today)) == ["Every limit is on course.", "Claude did 92% of today's work."])
        #expect(range(.today).figure.caption == "tokens today")
    }

    /// A long tool name would wrap the first line into the second: the limit is named on the second line instead.
    @Test func usageLongNameRunsOutEarly() {
        let ok = RunwayModel.Verdict.onCourse(atReset: 60)
        let ls = [ReadoutRules.UsageInput.Limit(tool: "Antigravity", window: "Weekly", verdict: .runsOut(at: now.addingTimeInterval(3600), held: false), resetsAt: nil),
                  ReadoutRules.UsageInput.Limit(tool: "Claude", window: "5-hour", verdict: ok, resetsAt: nil)]
        let r = ReadoutRules.usage(.init(limits: ls, tokensToday: 1, toolTokens: [("Claude", 1)]), now: now)
        #expect(lines(r) == ["One limit runs out early.", "It's Antigravity's weekly."])
        #expect(lines(r).allSatisfy { $0.count <= ReadoutRules.usageLineFits })
    }

    /// The window's page: no cells, the cost under the total, and the time a limit runs out.
    @Test func usagePageWords() {
        func page(_ verdicts: [RunwayModel.Verdict], cost: Double? = 58.6, period: UsagePeriod = .today) -> Readout {
            let names = [("Claude", "5-hour"), ("Claude", "Weekly")]
            let ls = zip(names, verdicts).map { ReadoutRules.UsageInput.Limit(tool: $0.0.0, window: $0.0.1, verdict: $0.1, resetsAt: now.addingTimeInterval(72 * 60)) }
            return ReadoutRules.usagePage(.init(limits: ls, tokensToday: 167_000_000, toolTokens: todayTools, costToday: cost, period: period), now: now, format: fmt)
        }
        let ok = RunwayModel.Verdict.onCourse(atReset: 60)
        let r = page([ok, ok])
        #expect(lines(r) == ["Every limit is on course.", "Claude did 92% of today's work."])
        #expect(r.cells.isEmpty && r.figure.caption == "tokens today · ≈ $59 at API prices")
        #expect(page([ok], cost: nil).figure.caption == "tokens today")
        #expect(page([ok], period: .week).figure.caption == "tokens in 7 days · ≈ $59 at API prices")

        let at = now.addingTimeInterval(30 * 60)
        let out = RunwayModel.Verdict.runsOut(at: at, held: false)
        #expect(lines(page([out, ok])) == ["Claude's 5-hour limit runs out at \(fmt.time(at)).", "That's 42m before it resets."])
        // At the reset, with a second limit in trouble or one used up, the panel's words stand.
        #expect(lines(page([.runsOut(at: at, held: true), ok])) == ["Claude's 5-hour runs out", "about when it resets."])
        #expect(lines(page([out, out])).first == "Two limits run out early.")
        #expect(lines(page([out, .usedUp])).first == "Claude's weekly is used up.")
    }

    // MARK: Servers

    private func mb(_ n: UInt64) -> UInt64 { n * 1_048_576 }

    @Test func serversWordedAsTheMock() {
        typealias S = ReadoutRules.ServersInput.Server
        let servers = [S(memory: mb(412), ports: 1, startedBy: "Claude", outsideProjects: false, barelyUsed: false, started: ago(52 * 60)),
                       S(memory: mb(186), ports: 1, startedBy: nil, outsideProjects: false, barelyUsed: true, started: ago(20 * 3600)),
                       S(memory: mb(144), ports: 1, startedBy: "Claude", outsideProjects: false, barelyUsed: false, started: ago(3 * 3600)),
                       S(memory: mb(238), ports: 1, startedBy: nil, outsideProjects: false, barelyUsed: true, started: ago(27 * 3600)),
                       S(memory: mb(96), ports: 12, startedBy: nil, outsideProjects: true, barelyUsed: false, started: ago(5 * 3600))]
        let r = ReadoutRules.servers(.init(servers: servers, otherApps: 3), now: now)
        #expect(lines(r) == ["Five servers running.", "Two are barely used."])
        #expect(r.figure.value == "1.1" && r.figure.unit == "GB" && r.figure.caption == "memory in all")
        #expect(cells(r) == ["Started by Claude=2", "Outside projects=1", "Ports=16", "Oldest=1d 3h"])

        let one = ReadoutRules.servers(.init(servers: [servers[1]]), now: now)
        #expect(lines(one) == ["One server running.", "It's barely used."])
        #expect(one.figure.value == "186" && one.figure.unit == "MB")
        #expect(lines(ReadoutRules.servers(.init(servers: [servers[0], servers[2]]), now: now)) == ["Two servers running.", "All of them busy."])

        let none = ReadoutRules.servers(.init(otherApps: 3), now: now)
        #expect(lines(none) == ["No dev servers running.", "They show here when one starts."])
        #expect(cells(none).last == "Other apps=3")
        // No agent started any: never "Started by Claude 0".
        #expect(cells(none).first == "Started by agents=0")
        #expect(cells(ReadoutRules.servers(.init(servers: [servers[1]]), now: now)).first == "Started by agents=0")
        // Codex alone started them: named as Codex.
        var codex = servers[0]; codex.startedBy = "Codex"
        #expect(cells(ReadoutRules.servers(.init(servers: [codex]), now: now)).first == "Started by Codex=1")
        // Two agents: "agents".
        #expect(cells(ReadoutRules.servers(.init(servers: [codex, servers[2]]), now: now)).first == "Started by agents=2")
    }

    // MARK: System

    @Test func systemWordedAsTheMock() {
        let s = ReadoutRules.SystemInput(cpu: 0.34, cpuUser: 0.24, cpuSystem: 0.10, cores: 12, load1: 3.1,
                                         uptime: 3 * 86400 + 4 * 3600, pressure: .normal, cpuTrace: [0.3, 0.34])
        let r = ReadoutRules.system(s)
        #expect(lines(r) == ["Your Mac has headroom.", "Memory pressure is normal."])
        #expect(r.figure.value == "34" && r.figure.unit == "%" && r.figure.caption == "CPU of 12 cores")
        #expect(cells(r) == ["User=24 %", "System=10 %", "Load=3.10", "Uptime=3d 4h"])
        #expect(r.band == .cpuTrace([0.3, 0.34]))
        var busy = s
        busy.cpu = 0.9
        busy.pressure = .critical
        #expect(lines(ReadoutRules.system(busy)) == ["Your Mac is busy.", "Memory pressure is critical."])
    }

    // MARK: Clean-up

    var cleanupItems: [ReadoutRules.CleanupInput.Item] {
        [.init(size: 2_300_000_000, group: .of(kind: "DerivedData"), project: "Xcode", selected: false),
         .init(size: 1_480_000_000, group: .of(kind: "node_modules"), project: "storefront-web", selected: false),
         .init(size: 920_000_000, group: .of(kind: "node_modules"), project: "billing-api", selected: false),
         .init(size: 540_000_000, group: .of(kind: "node_modules"), project: "docs-site", selected: false),
         .init(size: 1_150_000_000, group: .of(kind: ".build"), project: "notes-ios", selected: false),
         .init(size: 610_000_000, group: .of(kind: ".next"), project: "storefront-web", selected: false)]
    }

    @Test func cleanupWordedAsTheMock() {
        let r = ReadoutRules.cleanup(.init(items: cleanupItems, lastScan: ago(120)), now: now)
        #expect(lines(r) == ["Six folders can be rebuilt.", "Tick the ones to move."])
        // One decimal for every size in gigabytes (`Fmt.sized`), the figure and the cells alike.
        #expect(r.figure.value == "7.0" && r.figure.unit == "GB" && r.figure.caption == "rebuildable")
        #expect(cells(r) == ["Largest=2.3 GB", "Packages=2.9 GB", "Build output=1.8 GB", "Last scan=2m ago"])
    }

    @Test func cleanupSelectedAndEmpty() {
        var items = cleanupItems
        items[1].selected = true
        items[2].selected = true
        let two = ReadoutRules.cleanup(.init(items: items, lastScan: ago(120)), now: now)
        #expect(lines(two) == ["Two folders selected.", "Move them to the Trash?"])
        #expect(two.figure.value == "2.4" && two.figure.unit == "GB" && two.figure.caption == "selected")
        items[2].selected = false
        #expect(lines(ReadoutRules.cleanup(.init(items: items), now: now)) == ["One folder selected.", "Move it to the Trash?"])
        let empty = ReadoutRules.cleanup(.init(items: [], lastScan: ago(120), movedToTrash: 2_300_000_000), now: now)
        #expect(lines(empty) == ["Nothing to rebuild.", "Caches come back as you work."])
        #expect(cells(empty) == ["Folders=0", "Projects=0", "In the Trash=2.3 GB", "Last scan=2m ago"])
        #expect(ReadoutRules.cleanup(.init(scanned: false), now: now).sentence.line1 == "Looking for caches.")
    }

    // MARK: Window: workspace page

    @Test func workspacePageWordedAsTheMock() {
        typealias Input = ReadoutRules.WorkspaceInput
        func page(_ i: Input) -> Readout { ReadoutRules.workspace(i, now: now, format: fmt) }
        func agent(_ tool: String, _ state: OverviewInput.AgentState, _ since: TimeInterval) -> Input.Agent { .init(tool: tool, state: state, since: ago(since)) }

        let r = page(Input(agents: [agent("Claude", .working, 4 * 60), agent("Codex", .idle, 900)], subagentsRunning: 3, subagentsDone: 1, servers: 1))
        #expect(lines(r) == ["Claude is working.", "Three subagents running, one done."])
        #expect(r.figure.value == "4:00" && r.figure.caption == "since 14:28" && r.figure.tone == .working)
        #expect(r.cells.isEmpty && r.band == nil)

        let n = page(Input(agents: [agent("Claude", .needsYou, 34)]))
        #expect(n.sentence.line1 == "Claude needs you." && n.figure.value == "34s" && n.figure.caption == "waiting")

        // Nobody working: who is here, and the servers that are still running.
        #expect(lines(page(Input(agents: [agent("Codex", .idle, 600)], servers: 1))) == ["Codex is idle.", "One dev server running."])
        #expect(lines(page(Input(agents: [agent("Codex", .idle, 600), agent("Claude", .finished, 60)]))) == ["Claude just finished.", ""])
        #expect(lines(page(Input(agents: [agent("Codex", .idle, 600), agent("Claude", .idle, 700)]))) == ["Two agents idle.", ""])
        let server = page(Input(servers: 1, serversBarelyUsed: true, serversStarted: ago(27 * 3600)))
        #expect(lines(server) == ["No agent here.", "One dev server running, barely used."])
        #expect(server.figure.value == "1d 3h" && server.figure.caption == "server up")
        #expect(lines(page(Input(servers: 2)))[1] == "Two dev servers running.")
        #expect(page(Input()).figure.caption == "nothing running")

        #expect(ReadoutRules.subagentLine(running: 1, done: 0) == "One subagent running.")
        #expect(ReadoutRules.subagentLine(running: 0, done: 2) == "Two subagents done.")
        #expect(ReadoutRules.subagentLine(running: 0, done: 0) == "")
    }

    @Test func workspaceUsingSaysEachFigureOnceWithTheRestInItsNote() {
        let u = ReadoutRules.workspaceUsing(.init(cpu: 12, cpuPeak: 24, memory: UInt64(1.11 * 1_073_741_824), processes: 9, watts: 3.1, averageWatts: 2.5))
        #expect(u.map { "\($0.label)=\($0.value) \($0.unit ?? "")" } == ["CPU=12 %", "Memory=1.1 GB", "Energy=3.1 W"])
        #expect(u.map(\.note) == ["Peaked at 24% in the last few minutes", "What its 9 processes are holding, added up",
                                   "Moderate, averaging 2.5 W, as macOS estimates it"])
        // Before two samples exist it says it is measuring, never "0%"; a Mac with no energy figures says that.
        let fresh = ReadoutRules.workspaceUsing(.init(measuring: true))
        #expect(fresh[0].value == "—" && fresh[0].note == "Measuring…" && fresh[2].note == "Measuring…")
        #expect(fresh[1].value == "—" && fresh[1].unit == nil && fresh[1].note == "Measuring…")   // never "Zero KB"
        #expect(ReadoutRules.workspaceUsing(.init(processes: 1))[2].note == "Not reported by this Mac")
        #expect(ReadoutRules.WorkspaceWords.processes(1) == "1 process")
        #expect(ReadoutRules.workspaceCounts(started: ago(52 * 60), now: now, format: fmt).hasPrefix("Running for 52m, since 13:40. Counts its agents"))
    }

    @Test func workspaceRowDetails() {
        #expect(ReadoutRules.workspaceSessionDetail(agent: "Claude · Sonnet", context: 34, note: nil, host: "Terminal", tool: "Claude", ports: "runs :3000")
                == "Claude Sonnet · context 34% · Terminal · runs :3000")
        #expect(ReadoutRules.workspaceSessionDetail(agent: "Codex", context: nil, note: "ChatGPT", host: "ChatGPT", tool: "Codex", ports: nil) == "Codex · ChatGPT")
        #expect(ReadoutRules.workspaceServerDetail(barelyUsed: false, startedBy: "Claude", memory: 412 * 1_048_576, pid: 9101)
                == "Started by Claude · 412 MB · pid 9101")
        #expect(ReadoutRules.workspaceServerDetail(barelyUsed: false, startedBy: nil, memory: 0, pid: 7) == "pid 7")
        #expect(ReadoutRules.workspaceFolders(["node_modules", ".next"]) == "node_modules and .next")
        #expect(ReadoutRules.workspaceFolders(["node_modules", "node_modules", ".next", "dist", "build"]) == "node_modules ×2, .next and 2 more")
    }

    @Test func historyDaysFromEachToolsLedger() {
        func ledger(_ tokens: [Int], cost: Double) -> UsageHistory {
            var h = UsageHistory()
            h.days = tokens.enumerated().map { i, t in
                .init(key: "\(i)", date: now.addingTimeInterval(Double(i - tokens.count + 1) * 86400), tokens: t, cost: cost)
            }
            return h
        }
        let days = ReadoutRules.HistoryInput.days([("Claude Code", ledger([1, 2, 3], cost: 1), true),
                                                   ("GitHub Copilot", ledger([0, 5, 7], cost: 9), false)])
        #expect(days.map(\.total) == [10, 7, 1])   // newest first
        #expect(days[0].tools.map(\.name) == ["Claude Code", "GitHub Copilot"])
        #expect(days[0].cost == 1 && days[0].tools[1].cost == 0)   // plan-billed: no cost
        #expect(days[0].date == now)
    }

    // MARK: Window: History

    private func days(_ n: Int) -> [ReadoutRules.HistoryInput.Day] {
        (0..<n).map { i in
            .init(date: now.addingTimeInterval(-Double(i) * 86400),
                  tools: [.init(name: "Claude Code", tokens: 72_210_000, cost: 30), .init(name: "Codex", tokens: 10_790_000, cost: 3)],
                  cost: 33)
        }
    }

    @Test func historySaysEachFactOnce() {
        let r = ReadoutRules.history(.init(rangeDays: 30, days: days(30)), format: fmt)
        #expect(lines(r) == ["Claude Code did most of the work.", "Today is your busiest day."])
        #expect(r.figure.value == "2.49" && r.figure.unit == "B" && r.figure.caption == "tokens · ≈ $990 at API prices")
        #expect(r.cells.isEmpty)

        var earlier = days(30)
        earlier[6].tools[0].tokens *= 2
        #expect(ReadoutRules.history(.init(rangeDays: 30, days: earlier), format: fmt).sentence.line2 == "Your busiest day was Fri 27 Nov.")

        let none = ReadoutRules.history(.init(rangeDays: 7, days: []), format: fmt)
        #expect(lines(none) == ["No tokens in the last 7 days.", ""])
        #expect(none.figure.caption == "tokens")
    }

    @Test func historyPickedDay() {
        let today = ReadoutRules.history(.init(rangeDays: 30, days: days(30), selected: 0), format: fmt)
        #expect(lines(today) == ["Today so far.", "72M Claude Code, 11M Codex"])
        let friday = ReadoutRules.history(.init(rangeDays: 30, days: days(30), selected: 6), format: fmt)
        #expect(friday.sentence.line1 == "Fri 27 Nov.")
        #expect(friday.figure.value == "83" && friday.figure.caption == "tokens · ≈ $33 at API prices")
        #expect(friday.cells.isEmpty)

        // One tool: the figure already says how much, so the line only names it. A day without use says so.
        let one = ReadoutRules.HistoryInput.Day(date: now, tools: [.init(name: "Claude Code", tokens: 5, cost: 0), .init(name: "Codex", tokens: 0, cost: 0)], cost: 0)
        #expect(ReadoutRules.history(.init(rangeDays: 7, days: [one], selected: 0), format: fmt).sentence.line2 == "All Claude Code")
        let quiet = ReadoutRules.HistoryInput.Day(date: now, tools: [], cost: 0)
        #expect(ReadoutRules.history(.init(rangeDays: 7, days: [one, quiet], selected: 1), format: fmt).sentence.line2 == "No tokens that day")
        // Many tools: the three largest, then how many more.
        let many = ReadoutRules.HistoryInput.Day(date: now, tools: [("A", 1), ("B", 5), ("C", 4), ("D", 3), ("E", 2)].map { .init(name: $0.0, tokens: $0.1, cost: 0) }, cost: 0)
        #expect(ReadoutRules.history(.init(rangeDays: 7, days: [many], selected: 0), format: fmt).sentence.line2 == "5 B, 4 C, 3 D and 2 more")
    }

    @Test func historyLeadToolIsNeverRoundedUpToAll() {
        #expect(ReadoutRules.historyLead("Claude Code", tokens: 100, of: 100) == "Claude Code did all of the work.")
        #expect(ReadoutRules.historyLead("Claude Code", tokens: 9_999, of: 10_000) == "Claude Code did nearly all of the work.")
        #expect(ReadoutRules.historyLead("Claude Code", tokens: 95, of: 100) == "Claude Code did nearly all of the work.")
        #expect(ReadoutRules.historyLead("Claude Code", tokens: 94, of: 100) == "Claude Code did most of the work.")
        #expect(ReadoutRules.historyLead("Codex", tokens: 40, of: 100) == "Codex did the largest share.")
    }

    @Test func historyKeyLeavesOutToolsTooSmallToSee() {
        var d = days(3)
        #expect(ReadoutRules.historyKey(d) == [0, 1])
        for i in d.indices { d[i].tools[1].tokens = 1000 }
        #expect(ReadoutRules.historyKey(d).isEmpty)   // one visible tool needs no key
        #expect(ReadoutRules.historyKey([]).isEmpty)
    }
}
