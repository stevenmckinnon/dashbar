import Foundation

/// What the Usage tab shows, and in what order. Kept apart from the views so the rules are tested.
///
/// The tab has one card per tool (Claude Code, Codex, Google's, opencode, GitHub Copilot CLI). The tool closest to running
/// out of plan comes first, so the card that may need you is the one in view; a tool with nothing to say for the period
/// folds to one line. opencode reports no plan limits (people bring their own provider), and Copilot's live only on
/// GitHub, so their cards rank by tokens among the tools without limits. A tool switched off in Settings has no card.
enum UsageRules {
    enum Service: String, CaseIterable, Identifiable {
        case claude, codex, google, opencode, copilot
        var id: String { rawValue }
    }

    /// What the rules need to know about one tool's card.
    struct Digest: Equatable {
        let service: Service
        /// Every limit the card shows, across its accounts.
        var limits: [RateLimit] = []
        /// Tokens in the chosen period.
        var tokens = 0
        /// Estimated cost of those tokens at API prices.
        var cost: Double = 0
        /// The card has something it must say: transcripts still scanning, logs it can't read, no transcripts at all,
        /// a limits problem or a setup step. Such a card never folds, so nothing is ever quietly shown as zero.
        var hasNotice = false
    }

    /// How close a limit is to running out, in percent of the plan: the share used, or, when the current rate runs
    /// it out before the reset, the share it would reach by then (over 100). A used-up limit outranks everything.
    static func urgency(_ limit: RateLimit, now: Date) -> Double {
        let used = max(0, limit.usedPercent)
        if used >= 100 { return .infinity }
        if case .runsOut? = limit.pace(now: now), let expected = limit.expectedPercent(now: now), expected > 0 {
            return max(used, used / expected * 100)
        }
        return used
    }

    /// The urgency of the tightest limit that resets on a window (5-hour, Weekly…). Nil when the tool reports none:
    /// a limit with no window (Claude's extra usage) says nothing about running out soon.
    static func urgency(_ limits: [RateLimit], now: Date) -> Double? {
        limits.filter(PlanStrip.isWindowed).map { urgency($0, now: now) }.max()
    }

    /// No usage in the period, no limits and nothing to say: the card folds to a single line.
    static func isIdle(_ d: Digest) -> Bool { d.tokens == 0 && d.limits.isEmpty && !d.hasNotice }

    /// Cards in order: the tool whose tightest windowed limit is closest to running out first (whole percents, as the
    /// rows print them), then by tokens in the period, then Claude Code, Codex, Google, opencode, Copilot. Tools with no limits follow
    /// every tool with one, and idle tools come last.
    static func order(_ digests: [Digest], now: Date) -> [Digest] {
        func rank(_ d: Digest) -> Int {
            guard let u = urgency(d.limits, now: now) else { return -1 }
            return u.isInfinite ? Int.max : Int(u.rounded())
        }
        func position(_ s: Service) -> Int { Service.allCases.firstIndex(of: s) ?? 0 }
        return digests.map { ($0, isIdle($0), rank($0)) }
            .sorted { a, b in
                if a.1 != b.1 { return !a.1 }
                if a.2 != b.2 { return a.2 > b.2 }
                if a.0.tokens != b.0.tokens { return a.0.tokens > b.0.tokens }
                return position(a.0.service) < position(b.0.service)
            }
            .map(\.0)
    }

    /// The line across tools shows only when at least two used tokens in the period; with one, it would repeat that card.
    static func showsSummary(_ digests: [Digest]) -> Bool { digests.filter { $0.tokens > 0 }.count >= 2 }

    /// The summary's figures: tokens and estimated cost across every tool.
    static func totals(_ digests: [Digest]) -> (tokens: Int, cost: Double, tools: Int) {
        let used = digests.filter { $0.tokens > 0 }
        return (used.reduce(0) { $0 + $1.tokens }, used.reduce(0) { $0 + $1.cost }, used.count)
    }

    // MARK: The panel's words (Instrument)
    //
    // In the panel each tool is a heading, a runway per plan limit, and one "Today" row that folds everything about
    // today. The words those rows say are here, so they are tested.

    /// What the tokens would cost at API prices, written one way everywhere (the Usage readout, each tool's row, the
    /// window's Today column and History): "≈ $2.60" under $10, whole dollars from there ("≈ $56", "≈ $1,204"). The
    /// readout's cell says once, in words, that it is at API prices (`costLabel`).
    static func estimate(_ cost: Double) -> String {
        if cost >= 10 && cost < 100 { return "≈ $\(Int(cost.rounded()))" }
        return "≈ " + Fmt.usd(cost)
    }

    /// The label over an estimated cost: it is what the tokens would cost at API prices, not what a plan bills.
    static let costLabel = "At API prices"

    /// "14 premium requests", "1 premium request", "2.5 premium requests". Nil for none: Copilot saves the count when a
    /// session ends, so mid-session a zero means "not known yet", never "none used".
    static func premium(_ n: Double) -> String? {
        guard n > 0 else { return nil }
        let figure = n == n.rounded() ? String(Int(n)) : String(format: "%.1f", n)
        return "\(figure) premium request\(n == 1 ? "" : "s")"
    }

    // MARK: The range (Today, 7d, 14d)
    //
    // The panel's Usage tab, like the window's, shows one range at a time (`UsagePeriod`, kept under its storage key, so
    // both follow one choice). The range drives the readout's figure and each tool's row. It never touches the plan
    // limits, which are always the current window's.

    /// A tool's row lead, and the range as VoiceOver says it: "Today", "Last 7 days", "Last 14 days".
    static func rangeLead(_ p: UsagePeriod) -> String { p == .today ? "Today" : "Last \(p.days) days" }

    /// Under the readout's figure: "tokens today", "tokens in 7 days".
    static func figureCaption(_ p: UsagePeriod) -> String { "tokens \(p.span)" }

    /// What opening or closing a tool's row does, for VoiceOver.
    static func rowHint(isOpen: Bool) -> String { isOpen ? "Hides the details" : "Shows its models and sessions" }

    /// Above the chart in a tool's fold: "By hour, last 24 hours · 6 sessions", "By day, last 7 days".
    static func chartTitle(_ p: UsagePeriod, sessions24: Int) -> String {
        p == .today ? "By hour, last 24 hours · " + (sessions24 == 1 ? "1 session" : "\(sessions24) sessions")
            : "By day, last \(p.days) days"
    }

    /// The step the ← and → keys take through the ranges, stopping at either end.
    static func step(_ p: UsagePeriod, by: Int) -> UsagePeriod {
        let all = UsagePeriod.allCases
        return all[min(max(0, p.rawValue + by), all.count - 1)]
    }

    /// The day in the range with the most tokens across tools, from each tool's last 14 days. Nil before any.
    static func busiestDay(_ days: [DayPoint], period: UsagePeriod, now: Date, calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        guard let first = calendar.date(byAdding: .day, value: -(period.days - 1), to: today) else { return nil }
        var byDay: [Date: Int] = [:]
        for d in days {
            let day = calendar.startOfDay(for: d.date)
            if day >= first && day <= today { byDay[day, default: 0] += d.tokens }
        }
        guard let top = byDay.filter({ $0.value > 0 }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return nil }
        return top.key
    }

    /// What a tool's row says after "Today · 153M tokens": the estimated cost ("≈ $56"), or for a tool billed by
    /// plan its premium requests. Nil when there is nothing to add (cost hidden in Settings, nothing priced, no count).
    /// The same for a longer range ("Last 7 days · 1.1B tokens · ≈ $410"), with that range's figures.
    static func todayTail(cost: Double, showCost: Bool, planBilled: Bool, premium requests: Double?) -> String? {
        if planBilled { return requests.flatMap(premium) }
        return showCost && cost > 0 ? estimate(cost) : nil
    }

    /// The hour of today (0...23) with the most tokens across tools, from each tool's last 24 hours. Nil before any.
    static func busiestHour(_ hours: [HourPoint], now: Date, calendar: Calendar = .current) -> Int? {
        let midnight = calendar.startOfDay(for: now)
        var byHour: [Date: Int] = [:]
        for h in hours where h.date >= midnight && h.date <= now { byHour[h.date, default: 0] += h.tokens }
        guard let top = byHour.filter({ $0.value > 0 }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return nil }
        return calendar.component(.hour, from: top.key)
    }

    /// Today's share of a weekly limit, in that tool's Today fold: "Today 1% of about 18% of the weekly limit · plenty
    /// left at this rate". The same words as the share's caption, with the limit named.
    static func shareLine(_ share: TodayShare, pace: RateLimit.Pace?, limit: String, now: Date) -> String {
        let caption = share.caption(pace: pace, now: now)
        let named = " of the \(limit.lowercased()) limit"
        if let dot = caption.range(of: " \u{00B7} ") {
            return String(caption[..<dot.lowerBound]) + named + String(caption[dot.lowerBound...])
        }
        return caption + named
    }

    /// Why Claude's limits are an earlier reading, after "As of 14:02 · ".
    static func staleReason(_ stale: ClaudePlanLimits.Stale) -> String {
        switch stale {
        case .rateLimited: return "Claude asked Dashbar to wait before checking again"
        case .failed: return "The last check failed (no connection, or a problem at Anthropic)"
        }
    }

    /// The line under Claude's heading while its limits are kept from an earlier reading: "As of 14:02 · Claude is rate
    /// limiting the check · trying again in 3m". The countdown is today's (`PlanLimitsText`).
    static func staleLine(fetched: Date, stale: ClaudePlanLimits.Stale, retryAt: Date?, now: Date,
                          format: ReadoutFormat = .current) -> String {
        var line = RunwayModel.staleLine(asOf: fetched, reason: staleReason(stale), format: format)
        if let retryAt {
            line += retryAt > now ? " · trying again in \(PlanLimitsText.countdown(retryAt.timeIntervalSince(now)))" : " · refreshing…"
        }
        return line
    }

    // MARK: The window's page
    //
    // One line per limit, then projects and models with every tool's tokens together. A limit on course only says when
    // it resets: the headline already says every limit is on course.

    enum PageWords {
        static let limits = "Plan limits", tokens = "Tokens", history = "History ›"
        static let whereItWent = "Where it went"
        static let projects = "Projects", models = "Models"
        static let eachTool = "Show each tool", hideTools = "Hide each tool"
        static let scanning = "Scanning transcripts…"
    }

    enum LimitTone { case plain, attention, problem }

    /// The end of a limit's line: "resets in 2h 11m", "resets Mon 08:08", "runs out 20:58" (amber), "used up · resets in
    /// 1h 12m" (red). A limit with no window says the money behind it, or its reset.
    static func limitWords(_ limit: RateLimit, verdict: RunwayModel.Verdict?, now: Date,
                           format: ReadoutFormat = .current) -> (text: String, tone: LimitTone) {
        let reset = limit.resetsAt.map { at -> String in
            let left = at.timeIntervalSince(now)
            return left < 86400 ? "resets in \(Words.minutes(max(0, left)))" : "resets \(format.dayAndTime(at))"
        }
        switch verdict {
        case .usedUp?:
            return (["used up", reset].compactMap { $0 }.joined(separator: " · "), .problem)
        case let .runsOut(at, held)?:
            if held || limit.resetsAt.map({ RunwayModel.runsOutAtReset(at, resetsAt: $0) }) == true { return ("runs out at the reset", .attention) }
            return ("runs out " + (format.calendar.isDate(at, inSameDayAs: now) ? format.time(at) : format.dayAndTime(at)), .attention)
        case .onCourse?, .tooEarly?:
            return (reset ?? "", .plain)
        case nil:
            return (limit.credits?.text ?? reset ?? "", limit.usedPercent >= 100 ? .problem : .plain)
        }
    }

    /// The end of a limit's line in the panel, beside its percentage and its bar: when it resets ("2h 11m", "Mon 08:08"),
    /// "runs out 20:58" in amber, or once used up when it is back ("back in 1h 12m", in red).
    static func shortLimitWords(_ limit: RateLimit, verdict: RunwayModel.Verdict?, now: Date,
                                format: ReadoutFormat = .current) -> (text: String, tone: LimitTone) {
        let left = limit.resetsAt.map { $0.timeIntervalSince(now) }
        let reset = limit.resetsAt.map { left! < 86400 ? Words.minutes(max(0, left!)) : format.dayAndTime($0) }
        switch verdict {
        case .usedUp?:
            return (reset.map { (left! < 86400 ? "back in " : "back ") + $0 } ?? "used up", .problem)
        case .runsOut?:
            return limitWords(limit, verdict: verdict, now: now, format: format)
        case .onCourse?, .tooEarly?:
            return (reset ?? "", .plain)
        case nil:
            return (limit.credits?.text ?? reset ?? "", limit.usedPercent >= 100 ? .problem : .plain)
        }
    }

    /// One project or model with every tool's tokens for it.
    struct MergedRank: Equatable {
        var name: String
        var tokens: Int
        /// The known cost, of the tools that are paid by token.
        var cost: Double?
        /// Some of it came from a tool paid by token, so a missing cost means no known price.
        var priced: Bool
    }

    /// The tools' lists as one: the same name is one line, largest first. A plan-billed tool (`priced` false) adds its
    /// tokens and no cost.
    static func merged(_ lists: [(items: [Ranked], priced: Bool)]) -> [MergedRank] {
        var out: [String: MergedRank] = [:]
        for l in lists {
            for i in l.items {
                var m = out[i.name] ?? MergedRank(name: i.name, tokens: 0, cost: nil, priced: false)
                m.tokens += i.value
                if l.priced {
                    m.priced = true
                    if let c = i.cost { m.cost = (m.cost ?? 0) + c }
                }
                out[i.name] = m
            }
        }
        return out.values.sorted { ($0.tokens, $1.name) > ($1.tokens, $0.name) }
    }

    /// One tool's figures for the chosen range, as the readout needs them. `sessions` and `hours` are today's whatever
    /// the range (sessions are only counted over the last day); `days` are the last 14.
    struct ToolToday: Equatable {
        /// "Claude", "Codex": as the sentence names it ("Claude did 92% of today's work").
        var name: String
        var tokens = 0
        var cost: Double = 0
        var sessions = 0
        var subagentTokens = 0
        var hours: [HourPoint] = []
        var days: [DayPoint] = []
    }

    /// The Usage readout's input from each tool's figures for the range and the limits the runways show.
    static func readoutInput(tools: [ToolToday], limits: [ReadoutRules.UsageInput.Limit], showCost: Bool, now: Date,
                             period: UsagePeriod = .today, calendar: Calendar = .current) -> ReadoutRules.UsageInput {
        let tokens = tools.reduce(0) { $0 + $1.tokens }
        let cost = tools.reduce(0) { $0 + $1.cost }
        let subagents = tools.reduce(0) { $0 + $1.subagentTokens }
        return ReadoutRules.UsageInput(
            limits: limits, tokensToday: tokens,
            toolTokens: tools.filter { $0.tokens > 0 }.map { ($0.name, $0.tokens) },
            costToday: showCost && cost > 0 ? cost : nil,
            sessionsToday: tools.reduce(0) { $0 + $1.sessions },
            subagentShare: tokens > 0 ? Double(subagents) / Double(tokens) : nil,
            busiestHour: busiestHour(tools.flatMap(\.hours), now: now, calendar: calendar),
            period: period,
            busiestDay: period == .today ? nil : busiestDay(tools.flatMap(\.days), period: period, now: now, calendar: calendar))
    }
}
