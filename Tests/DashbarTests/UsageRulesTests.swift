import Foundation
import Testing
@testable import Dashbar

/// The Usage tab's rules: which tool's card comes first, when the line across tools shows, and when a card folds.
@Suite struct UsageRulesTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A 5-hour limit `elapsed` hours into its window.
    func fiveHour(_ used: Double, elapsed: Double = 2.5) -> RateLimit {
        RateLimit(label: "5-hour", usedPercent: used, resetsAt: now.addingTimeInterval((5 - elapsed) * 3600), window: 5 * 3600)
    }

    func weekly(_ used: Double) -> RateLimit {
        RateLimit(label: "Weekly", usedPercent: used, resetsAt: now.addingTimeInterval(3.5 * 86400), window: 7 * 86400)
    }

    func digest(_ s: UsageRules.Service, _ limits: [RateLimit] = [], tokens: Int = 0, notice: Bool = false) -> UsageRules.Digest {
        UsageRules.Digest(service: s, limits: limits, tokens: tokens, cost: Double(tokens) / 1_000_000, hasNotice: notice)
    }

    func order(_ d: [UsageRules.Digest]) -> [UsageRules.Service] { UsageRules.order(d, now: now).map(\.service) }

    @Test func limitLineWords() {
        let f = ReadoutFormat.current
        func words(_ l: RateLimit, _ v: RunwayModel.Verdict?) -> String { UsageRules.limitWords(l, verdict: v, now: now).text }
        func tone(_ l: RateLimit, _ v: RunwayModel.Verdict?) -> UsageRules.LimitTone { UsageRules.limitWords(l, verdict: v, now: now).tone }
        let five = fiveHour(55), week = weekly(38)
        #expect(words(five, .onCourse(atReset: 90)) == "resets in 2h 30m" && tone(five, .tooEarly) == .plain)
        #expect(words(week, .onCourse(atReset: 90)) == "resets \(f.dayAndTime(week.resetsAt!))")
        let at = now.addingTimeInterval(60)
        #expect(words(five, .runsOut(at: at, held: false)) == "runs out \(f.time(at))" && tone(five, .runsOut(at: at, held: false)) == .attention)
        #expect(words(five, .runsOut(at: at, held: true)) == "runs out at the reset")
        #expect(words(five, .usedUp) == "used up · resets in 2h 30m" && tone(five, .usedUp) == .problem)
        // No window: the money behind it.
        let extra = RateLimit(label: "Extra usage", usedPercent: 100, resetsAt: nil, window: nil)
        #expect(words(extra, nil) == "" && tone(extra, nil) == .problem)
    }

    /// The same project in two tools is one line; a plan-billed tool adds tokens and never a cost.
    @Test func toolsAreMerged() {
        let m = UsageRules.merged([
            (items: [Ranked(name: "site", value: 5, cost: 1), Ranked(name: "api", value: 9, cost: nil)], priced: true),
            (items: [Ranked(name: "site", value: 6, cost: 2)], priced: true),
            (items: [Ranked(name: "site", value: 1, cost: nil), Ranked(name: "notes", value: 2, cost: nil)], priced: false),
        ])
        #expect(m == [.init(name: "site", tokens: 12, cost: 3, priced: true), .init(name: "api", tokens: 9, cost: nil, priced: true),
                      .init(name: "notes", tokens: 2, cost: nil, priced: false)])
    }

    /// A tool's own list keeps its top four projects; the full list is there to add across tools.
    @Test func everyProjectIsKeptForMerging() {
        var book = UsageBook()
        for i in 1...6 {
            book.add(TokenTotals(input: i, output: 0, cacheRead: 0, cacheWrite: 0), at: Date(), model: "m\(i)", project: "p\(i)")
        }
        let today = book.summary(found: true).period(.today)
        #expect(today.projects.count == 4 && today.allProjects.map(\.name) == ["p6", "p5", "p4", "p3", "p2", "p1"])
        #expect(today.models.count == 3 && today.allModels.count == 6)
    }

    @Test func tightestLimitLeads() {
        // Codex's weekly is the tightest limit on the tab, so Codex leads though Claude used far more tokens.
        let claude = digest(.claude, [fiveHour(20), weekly(30)], tokens: 150_000_000)
        let codex = digest(.codex, [fiveHour(10), weekly(45)], tokens: 9_000_000)
        #expect(order([claude, codex]) == [.codex, .claude])
    }

    @Test func runningOutOutranksAHigherShareUsed() {
        // 60% used halfway through a 5-hour window runs out before the reset (120% by then); 70% of a fresh week doesn't.
        let fast = fiveHour(60, elapsed: 2.5)
        #expect(UsageRules.urgency(fast, now: now) > 100)
        let claude = digest(.claude, [fast], tokens: 1)
        let codex = digest(.codex, [RateLimit(label: "Weekly", usedPercent: 70, resetsAt: now.addingTimeInterval(6.9 * 86400), window: 7 * 86400)], tokens: 1)
        #expect(order([codex, claude]) == [.claude, .codex])
    }

    @Test func usedUpLeads() {
        let claude = digest(.claude, [fiveHour(100)], tokens: 1)
        let codex = digest(.codex, [fiveHour(95, elapsed: 4.9)], tokens: 1_000)
        #expect(order([codex, claude]) == [.claude, .codex])
    }

    @Test func tiesGoToTokenVolume() {
        // 40.2% and 39.8% print as 40%: a tie, so the busier tool leads.
        let claude = digest(.claude, [weekly(40.2)], tokens: 5)
        let codex = digest(.codex, [weekly(39.8)], tokens: 50)
        #expect(order([claude, codex]) == [.codex, .claude])
    }

    @Test func limitsWithoutAWindowDontCount() {
        // Claude's extra usage at 80% says nothing about running out soon; Codex's 10% weekly does.
        let extra = RateLimit(label: "Extra usage", usedPercent: 80, resetsAt: nil, window: nil)
        #expect(UsageRules.urgency([extra], now: now) == nil)
        let claude = digest(.claude, [extra], tokens: 100)
        let codex = digest(.codex, [weekly(10)], tokens: 1)
        #expect(order([claude, codex]) == [.codex, .claude])
    }

    @Test func toolsWithoutLimitsFollowByVolume() {
        let claude = digest(.claude, [weekly(5)], tokens: 1)
        let google = digest(.google, tokens: 900)
        let codex = digest(.codex, tokens: 100)
        #expect(order([google, codex, claude]) == [.claude, .google, .codex])
    }

    @Test func equalEverythingKeepsTheUsualOrder() {
        #expect(order([digest(.google, tokens: 1), digest(.codex, tokens: 1), digest(.claude, tokens: 1)]) == [.claude, .codex, .google])
    }

    @Test func idleFoldsAndGoesLast() {
        let idle = digest(.claude)
        #expect(UsageRules.isIdle(idle))
        #expect(!UsageRules.isIdle(digest(.claude, tokens: 1)))
        #expect(!UsageRules.isIdle(digest(.codex, [weekly(0)])))   // a limit to show, even at 0%
        // Never a quiet zero: scanning, unreadable logs, no transcripts or a setup step keep the card open.
        #expect(!UsageRules.isIdle(digest(.claude, notice: true)))
        #expect(order([idle, digest(.google, tokens: 1)]) == [.google, .claude])
    }

    @Test func summaryNeedsTwoToolsInUse() {
        #expect(!UsageRules.showsSummary([digest(.claude, tokens: 10)]))
        // An idle second tool would make the total repeat the first card's figure.
        #expect(!UsageRules.showsSummary([digest(.claude, tokens: 10), digest(.codex, [weekly(3)])]))
        #expect(UsageRules.showsSummary([digest(.claude, tokens: 10), digest(.codex, tokens: 2)]))
        let totals = UsageRules.totals([digest(.claude, tokens: 3_000_000), digest(.codex, tokens: 1_000_000), digest(.google)])
        #expect(totals.tokens == 4_000_000)
        #expect(totals.cost == 4)
        #expect(totals.tools == 2)
    }

    @Test func periodWording() {
        #expect(UsagePeriod.today.noUsage == "No usage today")
        #expect(UsagePeriod.week.noUsage == "No usage in 7 days")
        #expect(UsagePeriod.fortnight.span == "in 14 days")
        #expect(ServiceUsageCard.split(TokenTotals(input: 1_200_000, output: 640_000, cacheRead: 148_000_000, cacheWrite: 2_900_000))
                == "In 1.2M · Out 640K · Cache read 148M · Cache write 2.9M")
        #expect(ServiceUsageCard.sessions(1) == "1 session")
    }

    // MARK: The panel's words (Instrument)

    @Test func todayRowWords() {
        // One way of writing an estimated cost everywhere: "≈", cents under $10, whole dollars from there.
        #expect(UsageRules.estimate(56.2) == "≈ $56")
        #expect(UsageRules.estimate(2.6) == "≈ $2.60")
        #expect(UsageRules.estimate(1_204.4) == "≈ $1,204")
        #expect(UsageRules.costLabel == "At API prices")
        #expect(UsageRules.todayTail(cost: 56.2, showCost: true, planBilled: false, premium: nil) == "≈ $56")
        // Cost switched off in Settings, or nothing priced: nothing after the tokens.
        #expect(UsageRules.todayTail(cost: 56.2, showCost: false, planBilled: false, premium: nil) == nil)
        #expect(UsageRules.todayTail(cost: 0, showCost: true, planBilled: false, premium: nil) == nil)
        // Billed by plan (Copilot): its premium requests, never a cost; none yet says nothing rather than zero.
        #expect(UsageRules.todayTail(cost: 3, showCost: true, planBilled: true, premium: 14) == "14 premium requests")
        #expect(UsageRules.todayTail(cost: 3, showCost: true, planBilled: true, premium: 1) == "1 premium request")
        #expect(UsageRules.todayTail(cost: 3, showCost: true, planBilled: true, premium: 2.5) == "2.5 premium requests")
        #expect(UsageRules.todayTail(cost: 3, showCost: true, planBilled: true, premium: 0) == nil)
    }

    @Test func busiestHourIsTodaysAcrossTools() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let day = cal.startOfDay(for: now)
        let at = { (h: Int) in day.addingTimeInterval(Double(h) * 3600) }
        let clock = at(14).addingTimeInterval(20 * 60)
        // Yesterday's 23:00 was the biggest, but only today counts; 11:00 wins once both tools are added together.
        let claude = [HourPoint(id: at(-1), tokens: 900, messages: 1, isNow: false), HourPoint(id: at(10), tokens: 300, messages: 1, isNow: false),
                      HourPoint(id: at(11), tokens: 200, messages: 1, isNow: false)]
        let codex = [HourPoint(id: at(11), tokens: 150, messages: 1, isNow: false)]
        #expect(UsageRules.busiestHour(claude + codex, now: clock, calendar: cal) == 11)
        #expect(UsageRules.busiestHour([HourPoint(id: at(-2), tokens: 5, messages: 1, isNow: false)], now: clock, calendar: cal) == nil)
    }

    /// The panel's limit lines end in a few words: when it resets, or in its own tone when it runs out or comes back.
    @Test func shortLimitWords() {
        let now = Date(timeIntervalSince1970: 1_796_308_320)   // Thu 3 Dec 2026 14:32 UTC
        let fmt = ReadoutFormat(locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!)
        func words(_ v: RunwayModel.Verdict?, used: Double = 40, resets: TimeInterval?) -> (String, UsageRules.LimitTone) {
            let l = RateLimit(label: "5-hour", usedPercent: used, resetsAt: resets.map { now.addingTimeInterval($0) })
            let w = UsageRules.shortLimitWords(l, verdict: v, now: now, format: fmt)
            return (w.text, w.tone)
        }
        #expect(words(.onCourse(atReset: 80), resets: 131 * 60) == ("2h 11m", .plain))
        #expect(words(.tooEarly, resets: 3 * 86400) == ("Sun 14:32", .plain))
        #expect(words(.runsOut(at: now.addingTimeInterval(3600), held: false), resets: 131 * 60) == ("runs out 15:32", .attention))
        #expect(words(.usedUp, used: 100, resets: 72 * 60) == ("back in 1h 12m", .problem))
        #expect(words(.usedUp, used: 100, resets: 3 * 86400) == ("back Sun 14:32", .problem))
        #expect(words(.usedUp, used: 100, resets: nil) == ("used up", .problem))
        #expect(words(nil, resets: nil) == ("", .plain))
    }

    /// Every bar in a list starts and ends together: the columns are as wide as the widest line, never narrower than usual.
    @MainActor @Test func limitColumnsFitTheWidestLine() {
        typealias C = PanelLimitLine.Columns
        let short = C.fitting([(.claude, nil, "5-hour", "2h 11m")])
        #expect(short == C())
        let long = C.fitting([(.claude, nil, "5-hour", "2h 11m"), (.google, nil, "Claude and GPT · Weekly", "runs out Mon 08:08")])
        #expect(long.name > short.name && long.words > short.words)
        #expect(PanelLimitLine.names(.claude, "Work", "5-hour") == ("Claude", "Work · 5-hour"))
        #expect(PanelLimitLine.names(.google, nil, "Claude and GPT · Weekly") == ("Claude and GPT", "Weekly"))
        // However long the names, the bar keeps its least width.
        let worst = C.fitting([(.google, "A very long account name indeed", "Claude and GPT · Weekly", "runs out Mon 08:08")])
        let P = UI.Instrument.Panel.self
        #expect(UI.Instrument.contentWidth - P.indent - worst.name - worst.words - P.limitPercent - 3 * UI.Instrument.Step.s8 >= P.limitBarLeast)
    }

    @Test func rangeWords() {
        #expect(UsagePeriod.allCases.map(\.short) == ["Today", "7d", "14d"])
        #expect(UsagePeriod.allCases.map(UsageRules.rangeLead) == ["Today", "Last 7 days", "Last 14 days"])
        #expect(UsagePeriod.allCases.map(UsageRules.figureCaption) == ["tokens today", "tokens in 7 days", "tokens in 14 days"])
        #expect(UsagePeriod.allCases.map(\.noUsage) == ["No usage today", "No usage in 7 days", "No usage in 14 days"])
        #expect(UsageRules.chartTitle(.today, sessions24: 6) == "By hour, last 24 hours · 6 sessions")
        #expect(UsageRules.chartTitle(.today, sessions24: 1) == "By hour, last 24 hours · 1 session")
        #expect(UsageRules.chartTitle(.week, sessions24: 6) == "By day, last 7 days")
        #expect(UsageRules.rowHint(isOpen: false) == "Shows its models and sessions" && UsageRules.rowHint(isOpen: true) == "Hides the details")
        // ← → stop at either end rather than wrapping round.
        #expect(UsageRules.step(.today, by: 1) == .week)
        #expect(UsageRules.step(.fortnight, by: 1) == .fortnight)
        #expect(UsageRules.step(.today, by: -1) == .today)
        #expect(UsageRules.step(.fortnight, by: -1) == .week)
    }

    @Test func busiestDayIsTheRangesAcrossTools() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let today = cal.startOfDay(for: now)
        func day(_ back: Int, _ tokens: Int) -> DayPoint {
            let d = today.addingTimeInterval(Double(-back) * 86400)
            return DayPoint(id: "\(back)", date: d, tokens: tokens, isToday: back == 0)
        }
        // Ten days ago was the biggest, but it's outside 7 days; 3 days ago wins once both tools are added together.
        let claude = [day(10, 900), day(3, 300), day(1, 350), day(0, 100)]
        let codex = [day(3, 100), day(1, 20)]
        #expect(UsageRules.busiestDay(claude + codex, period: .week, now: now, calendar: cal) == today.addingTimeInterval(-3 * 86400))
        #expect(UsageRules.busiestDay(claude + codex, period: .fortnight, now: now, calendar: cal) == today.addingTimeInterval(-10 * 86400))
        #expect(UsageRules.busiestDay([day(9, 5)], period: .week, now: now, calendar: cal) == nil)
    }

    @Test func readoutInputFollowsTheRange() {
        let days = [DayPoint(id: "a", date: now, tokens: 5, isToday: true)]
        let tools = [UsageRules.ToolToday(name: "Claude", tokens: 1_000_000_000, cost: 400, sessions: 6, subagentTokens: 250_000_000, days: days)]
        let week = UsageRules.readoutInput(tools: tools, limits: [], showCost: true, now: now, period: .week)
        #expect(week.period == .week && week.tokensToday == 1_000_000_000 && week.busiestDay != nil)
        #expect(UsageRules.readoutInput(tools: tools, limits: [], showCost: true, now: now).busiestDay == nil)
    }

    @Test func shareLineNamesTheLimit() {
        let share = TodayShare(startOfDay: 37, share: 18, usedToday: 1)
        #expect(UsageRules.shareLine(share, pace: .under, limit: "Weekly", now: now)
                == "Today 1% of about 18% of the weekly limit \u{00B7} plenty left at this rate")
        #expect(UsageRules.shareLine(share, pace: nil, limit: "Weekly", now: now) == "Today 1% of about 18% of the weekly limit")
        let over = TodayShare(startOfDay: 20, share: 21, usedToday: 26)
        #expect(UsageRules.shareLine(over, pace: .onPace, limit: "Weekly", now: now)
                == "Today 26%, over today's 21% of the weekly limit \u{00B7} lasts until it resets")
    }

    @Test func staleLineSaysWhenAndWhy() {
        let fmt = ReadoutFormat(locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!)
        let fetched = now.addingTimeInterval(-125)
        let asOf = fmt.time(fetched)
        #expect(UsageRules.staleLine(fetched: fetched, stale: .rateLimited, retryAt: now.addingTimeInterval(190), now: now, format: fmt)
                == "As of \(asOf) · Claude asked Dashbar to wait before checking again · trying again in 3m")
        #expect(UsageRules.staleLine(fetched: fetched, stale: .failed, retryAt: nil, now: now, format: fmt)
                == "As of \(asOf) · The last check failed (no connection, or a problem at Anthropic)")
        #expect(UsageRules.staleLine(fetched: fetched, stale: .rateLimited, retryAt: now.addingTimeInterval(-1), now: now, format: fmt)
                .hasSuffix(" · refreshing…"))
    }

    @Test func readoutInputAddsToolsUp() {
        let tools = [UsageRules.ToolToday(name: "Claude", tokens: 153_000_000, cost: 56, sessions: 6, subagentTokens: 41_000_000),
                     UsageRules.ToolToday(name: "Codex", tokens: 9_500_000, cost: 2.6, sessions: 2),
                     UsageRules.ToolToday(name: "OpenCode")]
        let i = UsageRules.readoutInput(tools: tools, limits: [], showCost: true, now: now)
        #expect(i.tokensToday == 162_500_000)
        #expect(i.toolTokens.map(\.tool) == ["Claude", "Codex"])   // a tool unused today takes no share
        #expect(abs((i.costToday ?? 0) - 58.6) < 0.001)
        #expect(i.sessionsToday == 8)
        #expect(abs((i.subagentShare ?? 0) - 41.0 / 162.5) < 0.0001)
        // Cost switched off shows a dash, not $0; nothing used today has no subagent share.
        #expect(UsageRules.readoutInput(tools: tools, limits: [], showCost: false, now: now).costToday == nil)
        #expect(UsageRules.readoutInput(tools: [UsageRules.ToolToday(name: "Claude")], limits: [], showCost: true, now: now).subagentShare == nil)
        let r = ReadoutRules.usage(i, now: now)
        #expect(r.sentence == .init(line1: "No plan limits to show.", line2: "Claude did 94% of today's work."))
    }
}
