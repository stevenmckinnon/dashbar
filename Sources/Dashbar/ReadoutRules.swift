import Foundation

// MARK: - The readout

/// What the top of every tab says (the "Instrument" design): a sentence of at most two lines and one large figure with
/// a caption. The views only draw what these rules return, so every word is tested here.
///
/// Sentences use only what the app knows (tool, state, counts, names, times), never what an agent is doing.
struct Readout: Equatable {
    struct Sentence: Equatable {
        /// Primary colour. On a single prompt it is the workspace name and the verb ("billing-api wants").
        var line1: String
        /// Secondary colour. Empty when there is no second line.
        var line2: String
    }

    enum Tone: Equatable {
        /// Amber: an agent waits for you, or a limit is running out.
        case needsYou
        /// Green: an agent is working.
        case working
        /// Primary text.
        case neutral
        /// Red: a limit used up, something broken.
        case problem
    }

    struct Figure: Equatable {
        /// "0:24", "167", "1.05", "14:32".
        var value: String
        /// The tenths of a countdown (".8"), drawn dimmer. Nil when there are none; leave them out under reduced motion.
        var tenths: String? = nil
        /// "M", "GB", "%": drawn smaller after the value.
        var unit: String? = nil
        /// "left to answer", "storefront-web, the longest".
        var caption: String
        /// The part of the caption drawn in the primary colour (a workspace name), when there is one.
        var emphasis: String? = nil
        var tone: Tone
        /// More about the figure, said when it is pointed at: "User 24% · System 10% · Load 3.10 · Up 3d 4h".
        var detail: String? = nil
    }

    /// A small labelled figure (the workspace page's "Using now").
    struct Cell: Equatable {
        var label: String
        var value: String
        /// Drawn smaller after the value: "%", "s", "running", "GB".
        var unit: String? = nil
        /// What pointing at it says.
        var note: String? = nil
    }

    /// What sits under the figure, on the tabs that have one.
    enum Band: Equatable {
        /// The prompt's countdown bar. `endLabel` is what happens when it runs out ("then in the session"), as VoiceOver says it.
        case countdown(waited: TimeInterval, total: TimeInterval, endLabel: String)
        /// System's CPU trace over the last two minutes, 0...1 per reading, oldest first.
        case cpuTrace([Double])
    }

    var sentence: Sentence
    var figure: Figure
    var band: Band? = nil
}

/// How times and dates are written. Defaults to the Mac's settings; tests pass a fixed locale and time zone.
struct ReadoutFormat {
    var locale: Locale = .autoupdatingCurrent
    var timeZone: TimeZone = .autoupdatingCurrent

    static var current: ReadoutFormat { ReadoutFormat() }

    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = locale
        c.timeZone = timeZone
        return c
    }
    private var style: Date.FormatStyle { Date.FormatStyle(locale: locale, timeZone: timeZone) }
    /// "16:43" (or "4:43 PM" on a 12-hour Mac).
    func time(_ d: Date) -> String { d.formatted(style.hour().minute()) }
    /// "Sun 12:31".
    func dayAndTime(_ d: Date) -> String { d.formatted(style.weekday(.abbreviated).hour().minute()) }
    /// "28 Nov".
    func dayMonth(_ d: Date) -> String { d.formatted(style.day().month(.abbreviated)) }
    /// "Fri".
    func weekday(_ d: Date) -> String { d.formatted(style.weekday(.abbreviated)) }
    /// "Fri 27 Nov".
    func weekdayDayMonth(_ d: Date) -> String { d.formatted(style.weekday(.abbreviated).day().month(.abbreviated)) }
}

/// Counts and names as sentences say them.
enum Words {
    private static let small = ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                                "eleven", "twelve"]

    /// Counts in words up to twelve ("Three"), digits after ("13").
    static func number(_ n: Int, capitalized: Bool = false) -> String {
        guard n >= 0, n < small.count else { return "\(n)" }
        let w = small[n]
        return capitalized ? w.prefix(1).uppercased() + w.dropFirst() : w
    }

    /// "One agent", "Three agents", "13 agents".
    static func count(_ n: Int, _ singular: String, _ plural: String? = nil, capitalized: Bool = true) -> String {
        "\(number(n, capitalized: capitalized)) \(n == 1 ? singular : plural ?? singular + "s")"
    }

    /// The longest a workspace name gets inside a sentence.
    static let nameCap = 24

    /// A name shortened in the middle, keeping its start and end (which tell similar names apart):
    /// "customer-onboarding-identity-checks-v2" → "customer-onb…y-checks-v2". Never longer than `limit` characters.
    static func middleTruncated(_ s: String, limit: Int = nameCap) -> String {
        guard s.count > limit, limit >= 2 else { return s }
        let keep = limit - 1
        let head = (keep + 1) / 2, tail = keep / 2
        return String(s.prefix(head)) + "…" + String(s.suffix(tail))
    }

    /// "4:09", "1:02:07": a running time, as the figure shows it.
    static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        let h = s / 3600, m = s / 60 % 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    /// "35s", "2m 10s", "1h 4m": how long a prompt has waited, to the second while under an hour.
    static func waited(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return Fmt.span(s)
    }

    /// A span in whole minutes, for verdicts and resets: "1h 31m", "40m". Cut down to the minute (a hair's tolerance
    /// for arithmetic), as a clock time is, so "resets 16:24 · in 1h 52m" add up.
    static func minutes(_ seconds: TimeInterval) -> String {
        Fmt.span(Int((max(0, seconds) / 60 + 0.001).rounded(.down)) * 60)
    }

    /// "Run a command" → "run a command".
    static func lowerFirst(_ s: String) -> String { s.prefix(1).lowercased() + s.dropFirst() }

    /// Splits "167M" into ("167", "M"), "2.49B" into ("2.49", "B").
    static func splitUnit(_ s: String) -> (String, String?) {
        let digits = s.prefix { $0.isNumber || $0 == "." || $0 == "," }
        let rest = s.dropFirst(digits.count).trimmingCharacters(in: .whitespaces)
        return (String(digits.isEmpty ? Substring(s) : digits), rest.isEmpty || digits.isEmpty ? nil : rest)
    }
}

/// One header count: "1 needs you" (amber), "2 working" (green), "5 idle", "Paused".
struct HeaderCount: Equatable {
    var text: String
    var tone: Readout.Tone
}

// MARK: - Inputs

/// Plain values for the Overview readout and header (panel and window). The Store maps its sessions and prompts in.
struct OverviewInput {
    enum AgentState: Equatable { case needsYou, working, finished, idle }

    /// One agent (session) Dashbar sees.
    struct Agent: Equatable {
        var id: String
        var workspace: String
        var state: AgentState
        /// When it entered that state.
        var since: Date
    }

    /// Something an agent asks: a permission prompt Dashbar can answer, or a question it can't.
    struct Ask: Equatable {
        enum Kind: Equatable {
            /// `action` as `PermissionRequest.action` words it: "Run a command".
            case permission(action: String)
            /// Needs input Dashbar can't give ("input needed", or any other reason the session waits).
            case question
            /// A permission prompt Dashbar can't answer (the permission hook isn't added): answered in the session.
            case needsPermission
        }
        var id: String
        var sessionID: String
        var workspace: String
        var kind: Kind
        var asked: Date
        /// When Dashbar stops waiting (permission prompts only).
        var expires: Date?
    }

    /// A plan limit as Overview mentions it.
    struct Limit: Equatable {
        /// "Claude", "Codex".
        var tool: String
        /// "5-hour", "Weekly".
        var window: String
        var usedPercent: Double
        var verdict: RunwayModel.Verdict?
        var resetsAt: Date?
        /// "Claude 5-hour", "Codex Weekly": as the runway's title names it.
        var label: String { "\(tool) \(window)" }
    }

    var agents: [Agent] = []
    var asks: [Ask] = []
    /// The limits shown under Plan limits, in order.
    var limits: [Limit] = []
    var tokensToday = 0
    var paused = false
    /// When the readings were last taken (the paused figure).
    var lastReading: Date = .distantPast
    /// Where the prompt's session runs ("Terminal"), for the window's sentence.
    var host: String? = nil
}

// MARK: - Rules

enum ReadoutRules {
    // MARK: Counts shared by the header and the sentence

    /// Agents that need you: every session with an ask, and every agent whose state says so.
    static func needsYouCount(_ i: OverviewInput) -> Int {
        Set(i.asks.map(\.sessionID)).union(i.agents.filter { $0.state == .needsYou }.map(\.id)).count
    }
    static func workingCount(_ i: OverviewInput) -> Int {
        let needs = Set(i.asks.map(\.sessionID))
        return i.agents.filter { $0.state == .working && !needs.contains($0.id) }.count
    }
    /// Idle and just finished agents.
    static func idleCount(_ i: OverviewInput) -> Int {
        let needs = Set(i.asks.map(\.sessionID))
        return i.agents.filter { ($0.state == .idle || $0.state == .finished) && !needs.contains($0.id) }.count
    }

    /// The header's counts, from the same inputs as the sentence: "1 needs you" "2 need you" (amber), "2 working"
    /// (green); with neither, "5 idle" (the panel only; the window shows nothing then). "Paused" while paused.
    static func headerCounts(_ i: OverviewInput, showsIdle: Bool = true) -> [HeaderCount] {
        if i.paused { return [HeaderCount(text: "Paused", tone: .neutral)] }
        let n = needsYouCount(i), w = workingCount(i), idle = idleCount(i)
        var out: [HeaderCount] = []
        if n > 0 { out.append(HeaderCount(text: "\(n) \(n == 1 ? "needs" : "need") you", tone: .needsYou)) }
        if w > 0 { out.append(HeaderCount(text: "\(w) working", tone: .working)) }
        if out.isEmpty, showsIdle, idle > 0 { out.append(HeaderCount(text: "\(idle) idle", tone: .neutral)) }
        return out
    }

    /// The ask the readout follows: the one waiting longest.
    static func oldest(_ asks: [OverviewInput.Ask]) -> OverviewInput.Ask? { asks.min { ($0.asked, $0.id) < ($1.asked, $1.id) } }

    private static func name(_ s: String) -> String { Words.middleTruncated(s) }

    /// A limit on course to run out (or used up) that no one needs to hear about through a prompt: Overview says it.
    private static func runningOut(_ limits: [OverviewInput.Limit], now: Date) -> (OverviewInput.Limit, Date)? {
        for l in limits { if case let .runsOut(at, _)? = l.verdict, at > now { return (l, at) } }
        return nil
    }

    // MARK: Overview (panel)

    /// The panel's Overview readout.
    static func overview(_ i: OverviewInput, now: Date, format: ReadoutFormat = .current) -> Readout {
        i.paused ? paused(i, format: format) : overviewLive(i, now: now, format: format, window: false)
    }

    /// The window's Overview readout: the same states, worded for a page with room for a full sentence.
    static func windowOverview(_ i: OverviewInput, now: Date, format: ReadoutFormat = .current) -> Readout {
        i.paused ? paused(i, format: format) : overviewLive(i, now: now, format: format, window: true)
    }

    /// Paused: the readings hold. The figure says when they were taken.
    private static func paused(_ i: OverviewInput, format: ReadoutFormat) -> Readout {
        Readout(sentence: .init(line1: "Paused.", line2: "Readings are on hold. Press ▶ to resume."),
                figure: .init(value: format.time(i.lastReading), caption: "last reading", tone: .neutral))
    }

    private static func overviewLive(_ i: OverviewInput, now: Date, format: ReadoutFormat, window: Bool) -> Readout {
        if let o = oldest(i.asks) { return needsYou(i, oldest: o, now: now, window: window) }
        // An agent waiting with no ask passed in: still never "Nothing needs you".
        if let w = i.agents.filter({ $0.state == .needsYou }).min(by: { ($0.since, $0.id) < ($1.since, $1.id) }) {
            let n = needsYouCount(i)
            let ws = name(w.workspace)
            return Readout(sentence: .init(line1: n == 1 ? "One agent needs you." : "\(Words.number(n, capitalized: true)) agents need you.",
                                           line2: "\(ws) has waited longest."),
                           figure: .init(value: Words.clock(now.timeIntervalSince(w.since)), caption: "waiting", tone: .needsYou))
        }
        let working = i.agents.filter { $0.state == .working }
        let idle = idleCount(i)

        if let (l, at) = runningOut(i.limits, now: now), !window {
            let before = (l.resetsAt ?? at).timeIntervalSince(at)
            let left = at.timeIntervalSince(now)
            let line1 = l.resetsAt.map { RunwayModel.runsOutAtReset(at, resetsAt: $0) } == true
                ? "\(l.tool) runs out about when it resets." : "\(l.tool) runs out \(Words.minutes(before)) before its reset."
            // A span, as the verdict line writes it ("37m", "1h 22m"), never "0:37", which reads as a running clock.
            return Readout(sentence: .init(line1: line1, line2: ""),
                           figure: .init(value: left < 60 ? "<1m" : Words.minutes(left),
                                         caption: "until the \(l.window == "5-hour" ? l.window : l.window.lowercased()) limit is used up",
                                         tone: .needsYou))
        }

        if let lead = working.min(by: { ($0.since, $0.id) < ($1.since, $1.id) }) {
            let n = working.count
            let ws = name(lead.workspace)
            return Readout(sentence: .init(line1: "\(Words.count(n, "agent")) working.", line2: "Nothing needs you."),
                           figure: .init(value: Words.clock(now.timeIntervalSince(lead.since)),
                                         caption: n > 1 ? "\(ws), the longest" : "in \(ws)", emphasis: ws, tone: .working))
        }

        // Quiet: no prompt, nothing working.
        // The panel and the window alike: the figure is the time since the last agent finished, never a bare "0".
        guard let last = i.agents.max(by: { ($0.since, $0.id) < ($1.since, $1.id) }) else { return nothingRunning(i) }
        let ws = name(last.workspace)
        return Readout(sentence: .init(line1: "All quiet.", line2: window ? "Every agent is idle." : "\(Words.count(idle, "agent")) idle."),
                       figure: .init(value: Words.clock(now.timeIntervalSince(last.since)), caption: "since \(ws) finished",
                                     emphasis: ws, tone: .neutral))
    }

    /// No agents at all: today's tokens are the figure.
    private static func nothingRunning(_ i: OverviewInput) -> Readout {
        let (v, u) = Words.splitUnit(Fmt.tokens(i.tokensToday))
        return Readout(sentence: .init(line1: "No agents running.", line2: "They show here when one starts."),
                       figure: .init(value: v, unit: u, caption: "tokens today", tone: .neutral))
    }

    private static func needsYou(_ i: OverviewInput, oldest o: OverviewInput.Ask, now: Date, window: Bool) -> Readout {
        let waited = max(0, now.timeIntervalSince(o.asked))
        let single = i.asks.count == 1
        let ws = name(o.workspace)
        var figure: Readout.Figure
        var band: Readout.Band?
        if case .permission = o.kind, let expires = o.expires {
            let left = max(0, expires.timeIntervalSince(now))
            let total = max(1, expires.timeIntervalSince(o.asked))
            let tenths = Int((left * 10).rounded(.down)) % 10
            let caption = single ? "left to answer here" : (window ? "left on the oldest, in \(ws)" : "left on the oldest")
            figure = .init(value: Words.clock(left), tenths: ".\(tenths)", caption: caption,
                           emphasis: window && !single ? ws : nil, tone: .needsYou)
            // When the time is up Dashbar stops offering an answer; the session's own prompt was up all along and
            // still is (`PermissionBridge`), so nothing is denied.
            band = .countdown(waited: min(waited, total), total: total, endLabel: "then in the session")
        } else {
            // A question has no timeout here: its wait counts up, and there is no countdown bar.
            figure = .init(value: Words.clock(waited),
                           caption: window ? "waiting for input" : (single ? "waiting" : "the oldest has waited"), tone: .needsYou)
        }

        let sentence: Readout.Sentence
        if single {
            let host = i.host ?? "its session"
            // The prompt under its row says where to answer, so with others at work the line is about them.
            let n = workingCount(i)
            let others = n == 0 ? nil : n == 1 ? "One other agent is working." : "\(Words.number(n, capitalized: true)) other agents are working."
            switch o.kind {
            case .permission(let action):
                sentence = window ? .init(line1: "\(ws) wants to \(Words.lowerFirst(action)).", line2: others ?? "Answer here, or in \(host).")
                                  : .init(line1: "\(ws) wants", line2: "to \(Words.lowerFirst(action)).")
            case .question:
                sentence = window ? .init(line1: "\(ws) is waiting for input.", line2: others ?? "Answer it in \(host).")
                                  : .init(line1: "\(ws) asks", line2: "you a question.")
            case .needsPermission:
                sentence = window ? .init(line1: "\(ws) needs your permission.", line2: others ?? "Answer it in \(host).")
                                  : .init(line1: "\(ws) needs", line2: "your permission.")
            }
        } else {
            let n = needsYouCount(i)
            let line1 = n == 1 ? "One agent needs you." : "\(Words.number(n, capitalized: true)) agents need you."
            sentence = .init(line1: line1, line2: "\(ws) has waited longest.")
        }
        return Readout(sentence: sentence, figure: figure, band: band)
    }

    // MARK: Usage

    struct UsageInput {
        /// One tool's plan limit as Usage words it.
        struct Limit: Equatable {
            /// "Claude", "Codex".
            var tool: String
            /// "5-hour", "Weekly".
            var window: String
            var verdict: RunwayModel.Verdict
            var resetsAt: Date?
        }
        var limits: [Limit] = []
        /// Tokens in the chosen range (`period`), today's by default.
        var tokensToday = 0
        /// The range's tokens per tool ("Claude", "Codex"), for the share of the work.
        var toolTokens: [(tool: String, tokens: Int)] = []
        /// The range's estimated cost.
        var costToday: Double? = nil
        /// Sessions today. Shown for Today only: sessions are counted over the last day.
        var sessionsToday = 0
        /// Subagents' share of the range's tokens, 0...1.
        var subagentShare: Double? = nil
        /// The hour of the day with the most tokens (0...23), for Today.
        var busiestHour: Int? = nil
        /// The range the figures cover. The limits never follow it: they are always the current window.
        var period: UsagePeriod = .today
        /// For a longer range, its day with the most tokens.
        var busiestDay: Date? = nil
    }

    /// The sentence's second line about who did the work: "Claude did 92% of today's work.", and for a longer range
    /// "Claude did 92% of the work." (the caption under the figure names the range, and the line stays short).
    static func workLine(_ u: UsageInput) -> String {
        let top = u.toolTokens.max { $0.tokens < $1.tokens }
        guard u.tokensToday > 0, let top, top.tokens > 0 else { return "Nothing used \(u.period.span)." }
        let work = u.period == .today ? "today's work" : "the work"
        // One tool alone says so ("100%" runs past the figure); with others, never rounded up to 100%.
        if top.tokens >= u.tokensToday { return "\(top.tool) did all of \(work)." }
        return "\(top.tool) did \(min(99, Int((Double(top.tokens) / Double(u.tokensToday) * 100).rounded())))% of \(work)."
    }

    /// "Claude's 5-hour".
    private static func possessive(_ l: UsageInput.Limit) -> String { "\(l.tool)'s \(l.window == "5-hour" ? l.window : l.window.lowercased())" }

    /// The most characters a Usage sentence line holds beside a three-digit figure ("Claude did 94% of today's work.").
    static let usageLineFits = 31

    static func usage(_ u: UsageInput, now: Date, format: ReadoutFormat = .current) -> Readout {
        let usedUp = u.limits.filter { $0.verdict == .usedUp }
        let out = u.limits.filter { if case .runsOut = $0.verdict { return true }; return false }
        let todayLine = workLine(u)

        let line1: String, line2: String
        if let first = usedUp.first {
            line1 = usedUp.count == 1 ? "\(possessive(first)) is used up." : "\(Words.count(usedUp.count, "limit", capitalized: true)) are used up."
            line2 = first.resetsAt.map { "It resets in \(Words.minutes($0.timeIntervalSince(now)))." } ?? todayLine
        } else if let first = out.first {
            if out.count == 1, case let .runsOut(at, held) = first.verdict,
               held || first.resetsAt.map({ RunwayModel.runsOutAtReset(at, resetsAt: $0) }) == true {
                // Not early: the sentence runs over both lines, as the runway's verdict says it.
                line1 = "\(possessive(first)) runs out"
                line2 = "about when it resets."
            } else if out.count == 1 {
                let named = "\(possessive(first)) runs out early."
                let others = Set(u.limits.map(\.tool)).subtracting([first.tool]).sorted()
                if named.count <= usageLineFits {
                    line1 = named
                    line2 = others.count == 1 ? "\(others[0]) has room to spare." : todayLine
                } else {
                    // A long name would wrap into the second line beside the figure: the limit is named there instead.
                    line1 = "One limit runs out early."
                    line2 = "It's \(possessive(first))."
                }
            } else {
                line1 = "\(Words.count(out.count, "limit", capitalized: true)) run out early."
                let soonest = out.min { a, b in
                    if case let .runsOut(x, _) = a.verdict, case let .runsOut(y, _) = b.verdict { return x < y }
                    return false
                } ?? first
                line2 = "\(possessive(soonest)) runs out first."
            }
        } else if u.limits.isEmpty {
            line1 = "No plan limits to show."; line2 = todayLine
        } else if u.limits.allSatisfy({ if case .onCourse = $0.verdict { return true }; return false }) {
            line1 = "Every limit is on course."; line2 = todayLine
        } else {
            line1 = "No limit is running out."; line2 = todayLine
        }

        let (v, unit) = Words.splitUnit(Fmt.tokens(u.tokensToday))
        return Readout(sentence: .init(line1: line1, line2: line2),
                       figure: .init(value: v, unit: unit, caption: UsageRules.figureCaption(u.period), tone: .neutral,
                                     detail: usageDetail(u, now: now, format: format)))
    }

    /// What pointing at the Usage figure adds: what the tokens would cost, and for Today the sessions and the busiest
    /// hour, for a longer range (where neither is counted) the daily average and the busiest day. Then subagents' share.
    static func usageDetail(_ u: UsageInput, now: Date, format: ReadoutFormat = .current) -> String? {
        guard u.tokensToday > 0 else { return nil }
        var parts: [String?] = [u.costToday.map { "\(UsageRules.estimate($0)) at API prices" }]
        if u.period == .today {
            parts += [u.sessionsToday > 0 ? "\(u.sessionsToday) \(u.sessionsToday == 1 ? "session" : "sessions")" : nil,
                      u.busiestHour.map { "busiest at \(String(format: "%02d:00", $0))" }]
        } else {
            parts += ["\(Fmt.tokens(u.tokensToday / u.period.days)) a day",
                      u.busiestDay.map { "busiest \(format.calendar.isDate($0, inSameDayAs: now) ? "today" : "on \(format.weekday($0))")" }]
        }
        parts.append(u.subagentShare.flatMap { $0 >= 0.005 ? "\(Int(($0 * 100).rounded()))% by subagents" : nil })
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    /// The window's Usage page: the panel's sentence and figure, with the estimated cost under the total. It has
    /// room to say when a limit runs out, so with one running out early the sentence names the time.
    static func usagePage(_ u: UsageInput, now: Date, format: ReadoutFormat = .current) -> Readout {
        var r = usage(u, now: now, format: format)
        r.figure.caption = UsageRules.figureCaption(u.period)
            + (u.costToday.map { " · \(UsageRules.estimate($0)) at API prices" } ?? "")
        let out = u.limits.compactMap { l -> (limit: UsageInput.Limit, at: Date)? in
            if case let .runsOut(at, false) = l.verdict { return (l, at) }
            return nil
        }
        let trouble = u.limits.filter { l in
            if case .runsOut = l.verdict { return true }
            return l.verdict == .usedUp
        }
        if trouble.count == 1, let (l, at) = out.first, let resets = l.resetsAt, !RunwayModel.runsOutAtReset(at, resetsAt: resets) {
            let when = format.calendar.isDate(at, inSameDayAs: now) ? "at \(format.time(at))" : format.dayAndTime(at)
            r.sentence = .init(line1: "\(possessive(l)) limit runs out \(when).",
                               line2: "That's \(Words.minutes(resets.timeIntervalSince(at))) before it resets.")
        }
        return r
    }

    // MARK: Servers

    struct ServersInput {
        struct Server: Equatable {
            var memory: UInt64
            var ports: Int
            var barelyUsed: Bool
            var started: Date?
        }
        var servers: [Server] = []
    }

    static func servers(_ s: ServersInput, now: Date) -> Readout {
        let n = s.servers.count
        if n == 0 {
            return Readout(sentence: .init(line1: "No dev servers running.", line2: "They show here when one starts."),
                           figure: .init(value: "0", unit: "MB", caption: "memory in all", tone: .neutral))
        }
        let idle = s.servers.filter(\.barelyUsed).count
        let line2: String
        if n == 1 { line2 = idle == 1 ? "It's barely used." : "It's in use." }
        else if idle == 0 { line2 = "All of them busy." }
        else { line2 = "\(Words.number(idle, capitalized: true)) \(idle == 1 ? "is" : "are") barely used." }
        let (v, unit) = Fmt.bytesSplit(s.servers.reduce(0) { $0 + $1.memory }, style: .memory)
        let ports = s.servers.reduce(0) { $0 + $1.ports }
        let oldest = s.servers.compactMap(\.started).min()
        let detail = ["\(ports) \(ports == 1 ? "port" : "ports")",
                      oldest.map { "\(n == 1 ? "Up" : "Oldest up") \(Fmt.span(Int(now.timeIntervalSince($0))))" }]
        return Readout(sentence: .init(line1: "\(Words.count(n, "server")) running.", line2: line2),
                       figure: .init(value: v, unit: unit, caption: "memory in all", tone: .neutral,
                                     detail: detail.compactMap { $0 }.joined(separator: " · ")))
    }

    // MARK: System

    struct SystemInput {
        /// 0...1 of all cores.
        var cpu: Double = 0
        var cpuUser: Double = 0
        var cpuSystem: Double = 0
        var cores = 1
        var load1: Double = 0
        var uptime: TimeInterval = 0
        var pressure: MemoryPressure = .normal
        /// The last two minutes of CPU, 0...1, oldest first.
        var cpuTrace: [Double] = []
    }

    /// CPU at or over this share of all cores reads as busy.
    static let busyCPU = 0.85

    static func system(_ s: SystemInput) -> Readout {
        let pct = { (v: Double) in "\(Int((max(0, v) * 100).rounded()))" }
        let line2: String
        switch s.pressure {
        case .normal: line2 = "Memory pressure is normal."
        case .warning: line2 = "Memory pressure is elevated."
        case .critical: line2 = "Memory pressure is critical."
        }
        return Readout(sentence: .init(line1: s.cpu >= busyCPU ? "Your Mac is busy." : "Your Mac has headroom.", line2: line2),
                       figure: .init(value: pct(s.cpu), unit: "%", caption: "CPU of \(s.cores) \(s.cores == 1 ? "core" : "cores")",
                                     tone: .neutral,
                                     detail: "User \(pct(s.cpuUser))% · System \(pct(s.cpuSystem))% · Load \(String(format: "%.2f", s.load1)) · Up \(Fmt.span(Int(s.uptime)))"),
                       band: .cpuTrace(s.cpuTrace))
    }

    // MARK: Clean-up

    struct CleanupInput {
        struct Item: Equatable {
            var size: UInt64
            var project: String
            var selected: Bool
        }
        var items: [Item] = []
        var scanned = true
        var lastScan: Date? = nil
        /// Moved to the Trash since the panel opened.
        var movedToTrash: UInt64 = 0
        /// No folders are chosen to scan, so "nothing to rebuild" wouldn't be true.
        var noFolders = false
    }

    static func cleanup(_ c: CleanupInput, now: Date) -> Readout {
        let detail = [c.lastScan.map { "Last scan \(Fmt.ago($0, now: now)) ago" },
                      c.movedToTrash > 0 ? "\(Fmt.diskBytes(c.movedToTrash)) moved to the Trash" : nil].compactMap { $0 }
        let hover = detail.isEmpty ? nil : detail.joined(separator: " · ")
        if c.scanned, c.items.isEmpty, c.noFolders {
            return Readout(sentence: .init(line1: "No folders to scan.", line2: "Add your projects' folders in Settings."),
                           figure: .init(value: "0", unit: "GB", caption: "rebuildable", tone: .neutral, detail: hover))
        }
        if !c.scanned {
            // No size until the scan has measured one: a dash, never a zero.
            return Readout(sentence: .init(line1: "Looking for caches.", line2: "This takes a moment."),
                           figure: .init(value: "—", caption: "rebuildable", tone: .neutral, detail: hover))
        }
        if c.items.isEmpty {
            return Readout(sentence: .init(line1: "Nothing to rebuild.", line2: "Caches come back as you work."),
                           figure: .init(value: "0", unit: "GB", caption: "rebuildable", tone: .neutral, detail: hover))
        }
        let selected = c.items.filter(\.selected)
        let size = { (xs: [CleanupInput.Item]) in xs.reduce(UInt64(0)) { $0 + $1.size } }
        let (v, unit) = Fmt.bytesSplit(selected.isEmpty ? size(c.items) : size(selected))
        let k = selected.count
        let sentence: Readout.Sentence = k == 0
            ? .init(line1: "\(Words.count(c.items.count, "folder")) can be rebuilt.", line2: "Tick the ones to move.")
            : .init(line1: "\(Words.count(k, "folder")) selected.", line2: "Move \(k == 1 ? "it" : "them") to the Trash?")
        return Readout(sentence: sentence,
                       figure: .init(value: v, unit: unit, caption: k == 0 ? "rebuildable" : "selected", tone: .neutral,
                                     detail: hover))
    }

    // MARK: Window: workspace page

    struct WorkspaceInput {
        struct Agent: Equatable {
            /// "Claude", "Codex".
            var tool: String
            var state: OverviewInput.AgentState
            var since: Date
        }
        var agents: [Agent] = []
        var subagentsRunning = 0
        var subagentsDone = 0
        /// Dev servers, by process, and whether every one is barely used.
        var servers = 0
        var serversBarelyUsed = false
        /// When the oldest of them started.
        var serversStarted: Date? = nil
    }

    /// "Three subagents running, one done.", "One subagent running.", "Two subagents done.", or "".
    static func subagentLine(running: Int, done: Int) -> String {
        switch (running, done) {
        case (0, 0): return ""
        case (_, 0): return "\(Words.count(running, "subagent")) running."
        case (0, _): return "\(Words.count(done, "subagent")) done."
        default: return "\(Words.count(running, "subagent")) running, \(Words.number(done)) done."
        }
    }

    private static func watts(_ w: Double) -> String {
        w >= 10 ? String(format: "%.0f", w) : w >= 1 ? String(format: "%.1f", w) : String(format: "%.2f", w)
    }

    /// "One dev server running.", "Two dev servers running, barely used.", or "".
    static func serverLine(_ n: Int, barelyUsed: Bool) -> String {
        n == 0 ? "" : "\(Words.count(n, "dev server")) running\(barelyUsed ? ", barely used" : "")."
    }

    static func workspace(_ w: WorkspaceInput, now: Date, format: ReadoutFormat = .current) -> Readout {
        let needs = w.agents.filter { $0.state == .needsYou }
        let working = w.agents.filter { $0.state == .working }
        let finished = w.agents.filter { $0.state == .finished }
        let servers = serverLine(w.servers, barelyUsed: w.serversBarelyUsed)
        let subagents = subagentLine(running: w.subagentsRunning, done: w.subagentsDone)
        let line1: String, line2: String, figure: Readout.Figure
        if !needs.isEmpty {
            line1 = needs.count == 1 ? "\(needs[0].tool) needs you." : "\(Words.count(needs.count, "agent")) need you."
            line2 = subagents
            let since = needs.map(\.since).min()!
            figure = .init(value: Fmt.span(Int(now.timeIntervalSince(since))), caption: "waiting", tone: .needsYou)
        } else if !working.isEmpty {
            line1 = working.count == 1 ? "\(working[0].tool) is working." : "\(Words.count(working.count, "agent")) working."
            line2 = subagents
            let since = working.map(\.since).min()!
            figure = .init(value: Words.clock(now.timeIntervalSince(since)), caption: "since \(format.time(since))", tone: .working)
        } else if let since = w.agents.map(\.since).max() {
            line1 = finished.count == 1 ? "\(finished[0].tool) just finished."
                : w.agents.count == 1 ? "\(w.agents[0].tool) is idle." : "\(Words.count(w.agents.count, "agent")) idle."
            line2 = servers
            figure = .init(value: Fmt.span(Int(now.timeIntervalSince(since))), caption: "since \(format.time(since))", tone: .neutral)
        } else {
            line1 = "No agent here."
            line2 = servers
            figure = .init(value: w.serversStarted.map { Fmt.span(Int(now.timeIntervalSince($0))) } ?? "—",
                           caption: w.servers == 0 ? "nothing running" : w.servers == 1 ? "server up" : "first server up", tone: .neutral)
        }
        return Readout(sentence: .init(line1: line1, line2: line2), figure: figure)
    }

    enum WorkspaceWords {
        static let using = "Using now"
        static let inUse = "in use"
        static func processes(_ n: Int) -> String { "\(n) \(n == 1 ? "process" : "processes")" }
    }

    struct WorkspaceUsingInput {
        /// Percent of the Mac's CPU, as the System tab counts it.
        var cpu: Double = 0
        var cpuPeak: Double = 0
        var memory: UInt64 = 0
        var processes = 0
        var watts: Double? = nil
        var averageWatts: Double? = nil
        /// Fewer than two samples yet: CPU and energy say so rather than show a zero, as memory does until it is read.
        var measuring = false
    }

    /// CPU, memory and energy now; the note is what pointing at each says.
    static func workspaceUsing(_ u: WorkspaceUsingInput) -> [Readout.Cell] {
        let (mv, mu) = Fmt.bytesSplit(u.memory, style: .memory)
        return [
            u.measuring ? .init(label: "CPU", value: "—", note: "Measuring…")
                : .init(label: "CPU", value: "\(Int(u.cpu.rounded()))", unit: "%", note: "Peaked at \(Int(u.cpuPeak.rounded()))% in the last few minutes"),
            u.memory == 0 ? .init(label: "Memory", value: "—", note: "Measuring…")
                : .init(label: "Memory", value: mv, unit: mu, note: "What its \(WorkspaceWords.processes(u.processes)) \(u.processes == 1 ? "is" : "are") holding, added up"),
            u.watts.map { w in
                .init(label: "Energy", value: watts(w), unit: "W",
                      note: "\(WorkspaceUsage.energyWord(w))\(u.averageWatts.map { ", averaging \(watts($0)) W" } ?? ""), as macOS estimates it")
            } ?? .init(label: "Energy", value: "—", note: u.measuring ? "Measuring…" : "Not reported by this Mac"),
        ]
    }

    /// Under the open process list: since when, and what is counted.
    static func workspaceCounts(started: Date?, now: Date, format: ReadoutFormat = .current) -> String {
        let up = started.map { "Running for \(Fmt.span(Int(now.timeIntervalSince($0)))), since \(format.time($0)). " } ?? ""
        return up + "Counts its agents, its dev servers, everything they started (MCP servers too) and anything else running inside this folder."
    }

    /// "Claude Sonnet · context 34% · Terminal · runs :3000". The app isn't said when it repeats the tool or its note.
    static func workspaceSessionDetail(agent: String, context: Int?, note: String?, host: String?, tool: String, ports: String?) -> String {
        [agent.replacingOccurrences(of: " · ", with: " "), context.map { "context \($0)%" }, note,
         host == tool || host == note ? nil : host, ports].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "Started by Claude · 412 MB · pid 9101".
    static func workspaceServerDetail(barelyUsed: Bool, startedBy: String?, memory: UInt64, pid: Int32) -> String {
        [serverCaption(barelyUsed: barelyUsed, startedBy: startedBy, started: nil, command: nil, now: Date()),
         memory > 0 ? Fmt.bytes(memory) : "", "pid \(pid)"].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "node_modules and .next", "node_modules ×3, .next and 2 more".
    static func workspaceFolders(_ kinds: [String]) -> String {
        var order: [String] = [], counts: [String: Int] = [:]
        for k in kinds { if counts[k] == nil { order.append(k) }; counts[k, default: 0] += 1 }
        let names = order.map { counts[$0]! > 1 ? "\($0) ×\(counts[$0]!)" : $0 }
        if names.count <= 2 { return names.joined(separator: " and ") }
        let rest = order.dropFirst(2).reduce(0) { $0 + counts[$1]! }
        return "\(names[0]), \(names[1]) and \(rest) more"
    }

    // MARK: Window: History

    struct HistoryInput {
        struct Day: Equatable {
            var date: Date
            /// Tokens per tool that day ("Claude Code", "Codex"), in the order the page lists tools.
            var tools: [Tool]
            var cost: Double
            var total: Int { tools.reduce(0) { $0 + $1.tokens } }
        }
        struct Tool: Equatable {
            var name: String
            var tokens: Int
            var cost: Double
        }
        /// 7, 30 or 90.
        var rangeDays: Int
        /// Newest first: index 0 is today.
        var days: [Day]
        /// The day picked on the chart (an index into `days`), or nil for the whole range.
        var selected: Int? = nil

        /// The days, newest first, from each shown tool's day ledger (`UsageHistory.days`, oldest first), in the order
        /// given. `priced` false is a plan-billed tool (GitHub Copilot): its tokens count, its cost is always 0.
        static func days(_ tools: [(name: String, history: UsageHistory, priced: Bool)]) -> [Day] {
            let longest = tools.map(\.history.days.count).max() ?? 0
            return (0..<longest).map { back in
                var date: Date?
                let parts = tools.map { t -> Tool in
                    let d = t.history.days.count > back ? t.history.days[t.history.days.count - 1 - back] : nil
                    if date == nil { date = d?.date }
                    return Tool(name: t.name, tokens: d?.tokens ?? 0, cost: t.priced ? d?.cost ?? 0 : 0)
                }
                return Day(date: date ?? .distantPast, tools: parts, cost: parts.reduce(0) { $0 + $1.cost })
            }
        }
    }

    /// Who did the work and the busiest day, with the total and its estimated cost: each fact once. With a day picked,
    /// that day and which tools did it.
    static func history(_ h: HistoryInput, format: ReadoutFormat = .current) -> Readout {
        let days = Array(h.days.prefix(h.rangeDays))
        func readout(_ line1: String, _ line2: String, tokens: Int, cost: Double) -> Readout {
            let (v, unit) = Words.splitUnit(Fmt.tokens(tokens))
            return Readout(sentence: .init(line1: line1, line2: line2),
                           figure: .init(value: v, unit: unit,
                                         caption: cost > 0 ? "tokens · \(UsageRules.estimate(cost)) at API prices" : "tokens", tone: .neutral))
        }

        if let i = h.selected, i < days.count {
            let d = days[i]
            let used = d.tools.filter { $0.tokens > 0 }.sorted { $0.tokens > $1.tokens }
            let line2: String
            switch used.count {
            case 0: line2 = i == 0 ? "No tokens yet" : "No tokens that day"
            case 1: line2 = "All \(used[0].name)"
            default:
                line2 = used.prefix(3).map { "\(Fmt.tokens($0.tokens)) \($0.name)" }.joined(separator: ", ")
                    + (used.count > 3 ? " and \(used.count - 3) more" : "")
            }
            return readout(i == 0 ? "Today so far." : format.weekdayDayMonth(d.date) + ".", line2, tokens: d.total, cost: d.cost)
        }

        let total = days.reduce(0) { $0 + $1.total }
        guard total > 0, let busiest = days.indices.max(by: { (days[$0].total, -$0) < (days[$1].total, -$1) }) else {
            return readout("No tokens in the last \(h.rangeDays) days.", "", tokens: 0, cost: 0)
        }
        let byTool = historyTokens(days)
        let lead = byTool.indices.max { (byTool[$0].tokens, -$0) < (byTool[$1].tokens, -$1) } ?? 0
        return readout(historyLead(byTool[lead].name, tokens: byTool[lead].tokens, of: total),
                       busiest == 0 ? "Today is your busiest day." : "Your busiest day was \(format.weekdayDayMonth(days[busiest].date)).",
                       tokens: total, cost: days.reduce(0) { $0 + $1.cost })
    }

    /// "Claude Code did most of the work." "All" only when nothing else did any.
    static func historyLead(_ tool: String, tokens: Int, of total: Int) -> String {
        if tokens >= total { return "\(tool) did all of the work." }
        let share = Double(tokens) / Double(max(total, 1))
        if share >= 0.95 { return "\(tool) did nearly all of the work." }
        return share > 0.5 ? "\(tool) did most of the work." : "\(tool) did the largest share."
    }

    /// The tools the chart's colour key names, as indexes into each day's tools: those with at least 0.5% of the
    /// tokens (less can't be seen in the bars), and none when only one is left.
    static func historyKey(_ days: [HistoryInput.Day]) -> [Int] {
        let byTool = historyTokens(days)
        let total = byTool.reduce(0) { $0 + $1.tokens }
        let seen = byTool.indices.filter { total > 0 && Double(byTool[$0].tokens) / Double(total) >= 0.005 }
        return seen.count > 1 ? seen : []
    }

    /// Each tool's tokens over the days, in the page's order.
    private static func historyTokens(_ days: [HistoryInput.Day]) -> [(name: String, tokens: Int)] {
        (days.first?.tools ?? []).enumerated().map { i, t in
            (t.name, days.reduce(0) { $0 + (i < $1.tools.count ? $1.tools[i].tokens : 0) })
        }
    }

    enum HistoryWords {
        static let perDay = "Per day"
        static let limits = "How close you came to your limits"
        static let noLimits = "Limits show here once you've used some of one."
        static let setup = "To keep Claude's limits here, let Dashbar read them from Claude Code's status line."
        static let projects = "Projects"
        static let models = "Models"
        static let everyDay = "Show every day"
        static let hideDays = "Hide days"
        static let allDays = "Show all days"
    }

    /// A project's or model's hover: what its tokens would cost.
    static func historyCost(_ cost: Double?, priced: Bool) -> String {
        guard let cost else { return priced ? "No price is known for this model" : "Billed by your plan, not by token" }
        return "\(UsageRules.estimate(cost)) at API prices"
    }
}

// MARK: - Servers, System and Clean-up: the words under the readout

extension ReadoutRules {
    /// "No servers match “vite”.": a filter that matched nothing. `noun` is plural ("servers", "folders", "apps").
    static func noMatch(_ noun: String, query: String) -> String { "No \(noun) match “\(query)”." }

    // MARK: Servers

    enum ServerWords {
        static let barelyUsed = "barely used"
        static let open = "Open in browser"
        static let stop = "Stop process"
        static let cancel = "Cancel"
        static let stopShort = "Stop…"
        /// "3 other apps listening": the fold under the servers.
        static func others(_ n: Int) -> String { "\(n) other \(n == 1 ? "app" : "apps") listening" }
        /// "up 52m": what a row adds when it is pointed at.
        static func up(_ started: Date?, now: Date) -> String? { started.map { "up " + Fmt.span(Int(now.timeIntervalSince($0))) } }
    }

    /// A server's caption, status first so truncation only eats the command:
    /// "Barely used · Started by Claude · up 52m · node next dev".
    static func serverCaption(barelyUsed: Bool, startedBy: String?, started: Date?, command: String?, now: Date) -> String {
        var parts: [String] = []
        if barelyUsed { parts.append("Barely used") }
        if let startedBy { parts.append("Started by \(startedBy)") }
        if let started { parts.append("up " + Fmt.span(Int(now.timeIntervalSince(started)))) }
        if let command, !command.isEmpty { parts.append(command) }
        return parts.joined(separator: " · ")
    }

    /// An open server row's lines: the command, the folder, the process and its ports, who started it, and why a
    /// barely used one is probably safe to stop.
    static func serverDetail(cmdline: String, folder: String, pid: Int32, address: String, ports: [Int],
                             starter: String?, barelyUsed: Bool) -> [String] {
        var lines: [String] = []
        if !cmdline.isEmpty { lines.append(cmdline) }
        if !folder.isEmpty { lines.append(folder) }
        let portWords = ports.count == 1 ? "port :\(ports[0])" : "ports " + ports.map { ":\($0)" }.joined(separator: " ")
        lines.append("pid \(pid) · \(address) · \(portWords)")
        if let starter { lines.append("Started by \(starter)") }
        if barelyUsed { lines.append("Up over an hour and barely using any CPU, so it's probably safe to stop.") }
        return lines
    }

    /// The question before a server is stopped: "Stop node next dev?" with "pid 4182" after it.
    static func serverStopQuestion(command: String, pid: Int32) -> (question: String, detail: String) {
        ("Stop \(Words.middleTruncated(command, limit: 32))?", "pid \(pid)")
    }

    // MARK: System

    /// The CPU band covers the last two minutes: as many of the newest samples as two minutes of refreshes hold.
    static let cpuTraceSpan: TimeInterval = 120

    /// The CPU readings the band draws, and its start tag ("CPU, 2 min ago", or "CPU, 9s ago" just after opening).
    static func cpuTrace(_ samples: [Double], interval: TimeInterval) -> (values: [Double], startLabel: String) {
        let step = max(interval, 0.1)
        let n = max(2, Int((cpuTraceSpan / step).rounded()))
        let values = Array(samples.suffix(n))
        let seconds = Double(values.count) * step
        let label = seconds < 60 ? "CPU, \(Int(seconds.rounded()))s ago" : "CPU, \(Int((seconds / 60).rounded())) min ago"
        return (values, label)
    }

    /// What VoiceOver hears for the CPU band: "CPU over the last 2 minutes, now 34%".
    static func cpuTraceSpoken(_ startLabel: String, now cpu: Double) -> String {
        let span = startLabel.replacingOccurrences(of: "CPU, ", with: "").replacingOccurrences(of: " ago", with: "")
            .replacingOccurrences(of: " min", with: " minutes")
        return "CPU over the last \(span), now \(Int((max(0, cpu) * 100).rounded()))%"
    }

    /// One row of the System tab: a name with a quiet note after it, a small trace, the figure, and what a click opens.
    struct MetricLine: Equatable {
        var title: String
        var inline: String? = nil
        var caption: String
        var value: String
        var unit: String? = nil
        var tone: Readout.Tone = .neutral
        /// Recent samples, oldest first, scaled from zero to their peak.
        var trace: [Double] = []
        /// The whole row, as VoiceOver reads it.
        var spoken: String {
            [title, [value, unit].compactMap { $0 }.joined(separator: " "), inline, caption]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
        }
    }

    private static func pct(_ v: Double) -> String { "\(Int((max(0, v) * 100).rounded()))" }
    private static func split(_ s: String) -> (String, String?) {
        let parts = s.split(separator: " ", maxSplits: 1)
        return (String(parts.first ?? ""), parts.count > 1 ? String(parts[1]) : nil)
    }

    /// The System tab's rows under the readout, in order: Memory, Network, GPU (or the chip where there's no GPU
    /// reading), Disk, Battery. Every figure the tab has shown: memory used of total, app, wired, compressed and swap,
    /// pressure (the figure's colour and a word when it isn't normal; always in the readout); download, upload and peak
    /// download; GPU now, average and peak, with the chip; disk free and total (and now used); battery charge, charging,
    /// and the time left or to full.
    static func systemRows(_ s: SystemSnapshot, history h: SystemHistory) -> [MetricLine] {
        var rows: [MetricLine] = []
        let (used, usedUnit) = Fmt.bytesSplit(s.memUsed, style: .memory)
        var memCaption = "App \(Fmt.bytes(s.memApp)) · Wired \(Fmt.bytes(s.memWired)) · Compressed \(Fmt.bytes(s.memCompressed))"
            + (s.swapUsed > 0 ? " · Swap \(Fmt.bytes(s.swapUsed))" : "")
        if s.pressure != .normal { memCaption = "Pressure \(s.pressure.label.lowercased()) · " + memCaption }
        rows.append(MetricLine(title: "Memory", inline: "of \(Fmt.bytes(s.memTotal))", caption: memCaption,
                               value: used, unit: usedUnit,
                               tone: s.pressure == .critical ? .problem : s.pressure == .warning ? .needsYou : .neutral,
                               trace: h.memory))
        let (down, downUnit) = split(Fmt.rate(s.netDown))
        rows.append(MetricLine(title: "Network", inline: "down", caption: "Up \(Fmt.rate(s.netUp)) · Peak down \(Fmt.rate(h.down.max() ?? s.netDown))",
                               value: down, unit: downUnit, trace: h.down))
        if let gpu = s.gpu {
            let avg = h.gpu.isEmpty ? gpu : h.gpu.reduce(0, +) / Double(h.gpu.count)
            rows.append(MetricLine(title: "GPU",
                                   caption: "Average \(pct(avg))% · Peak \(pct(h.gpu.max() ?? gpu))%" + (s.chip.isEmpty ? "" : " · \(s.chip)"),
                                   value: pct(gpu), unit: "%", trace: h.gpu))
        } else if !s.chip.isEmpty {
            rows.append(MetricLine(title: "Chip", caption: s.chip, value: "\(s.cores)", unit: s.cores == 1 ? "core" : "cores"))
        }
        if s.diskTotal > 0 {
            let free = Double(s.diskFree) / Double(s.diskTotal)
            let (v, u) = split(Fmt.driveBytes(s.diskFree))
            rows.append(MetricLine(title: "Disk", inline: "free of \(Fmt.driveBytes(s.diskTotal))",
                                   caption: "\(Fmt.driveBytes(s.diskTotal - min(s.diskFree, s.diskTotal))) used",
                                   value: v, unit: u, tone: free < 0.10 ? .problem : .neutral))
        }
        if let b = s.battery {
            let caption: String
            if let m = s.batteryMinutes { caption = s.charging ? "Charging · \(Fmt.minutes(m)) to full" : "\(Fmt.minutes(m)) left at this rate" }
            else if s.charging { caption = "Charging" }
            else { caption = s.onAC ? "On power" : "Estimating…" }
            rows.append(MetricLine(title: "Battery", inline: s.charging ? "charging" : nil, caption: caption, value: "\(b)", unit: "%",
                                   tone: b < 20 && !s.charging ? .problem : .neutral))
        }
        return rows
    }

    enum SystemWords {
        static let busiest = "Busiest right now"
        /// Pointing at a share says what it is a share of.
        static let shareHelp = "Share of all CPU"
        static let measuring = "Measuring… this fills in after a few seconds."
        /// "9.2%".
        static func share(_ cpu: Double) -> String { String(format: "%.1f%%", max(0, cpu) * 100) }
    }

    // MARK: Clean-up

    enum CleanupWords {
        static let moveToTrash = "Move to Trash"
        static let cancel = "Cancel"
        static let heading = "Largest first"
        static func selectAll(allTicked: Bool) -> String { allTicked ? "Clear" : "Select all" }
        /// The move bar, there once something is ticked: its note, and its button ("Move 3, 3.4 GB").
        static let barNote = "To the Trash, never deleted for good"
        static func moveButton(ticked: Int, size: UInt64) -> String { "Move \(ticked), \(Fmt.diskBytes(size))" }
        /// "Move three folders, 3.4 GB, to the Trash?", or for one row's own button "Move node_modules in billing-api,
        /// 920 MB, to the Trash?"
        /// With `inUse` of the ticked folders in projects in use, it says so: "Move three folders, 3.4 GB, to the Trash?
        /// Two are in use."
        static func confirm(count: Int, size: UInt64, single: (kind: String, project: String)? = nil, inUse: Int = 0) -> String {
            if count == 1, let single { return "Move \(single.kind) in \(single.project), \(Fmt.diskBytes(size)), to the Trash?" }
            let q = "Move \(Words.count(count, "folder", capitalized: false)), \(Fmt.diskBytes(size)), to the Trash?"
            guard inUse > 0 else { return q }
            if count == 1 { return q + " " + inUseDetail }
            return q + " " + (inUse == count ? (count == 2 ? "Both are in use." : "All are in use.")
                              : "\(Words.number(inUse, capitalized: true)) \(inUse == 1 ? "is" : "are") in use.")
        }
        /// After a single in-use folder's own question.
        static let inUseDetail = "It's in use."
        /// On a folder's row, after its kind, when an agent is working or waiting in its project or a dev server runs
        /// from it.
        static let inUse = "in use"
        /// Under the readout while the list is empty (scanning, nothing found, no folders chosen): what Clean-up looks for.
        static let looksFor = "Looks for node_modules, build output and DerivedData."
        /// What went wrong in a move, or nil when every folder went to the Trash. `refused` stopped the move: it and the
        /// `notTried` folders after it are still where they were.
        static func failure(failed: [(kind: String, project: String)], refused: (kind: String, project: String)?,
                            notTried: Int, total: Int) -> String? {
            var out: [String] = []
            if let r = refused {
                var s = "Stopped at \(r.kind) in \(r.project): it no longer looks like a rebuildable folder, so it was left alone."
                if notTried > 0 { s += " \(Words.count(notTried, "folder")) after it \(notTried == 1 ? "wasn't" : "weren't") moved." }
                out.append(s + " Rescan, then try again.")
            }
            if failed.count == 1, total == 1 {
                out.append("Couldn't move \(failed[0].kind) in \(failed[0].project) to the Trash. Check you can edit that folder in Finder, then try again.")
            } else if !failed.isEmpty {
                let names = failed.prefix(3).map { "\($0.kind) in \($0.project)" }.joined(separator: ", ")
                    + (failed.count > 3 ? " and \(failed.count - 3) more" : "")
                out.append("Couldn't move \(failed.count) of \(total) folders to the Trash: \(names). Check you can edit them in Finder, then try again.")
            }
            return out.isEmpty ? nil : out.joined(separator: " ")
        }
    }
}

// MARK: - The Dashbar window: its sidebar and Overview's rows

extension ReadoutRules {
    enum WindowWords {
        static let filter = "Filter"
        static let workspaces = "Workspaces"
        static let noneRunning = "None running"
        static let noneMatch = "None match"
        static let planLimits = "Plan limits"
        static let usageLink = "Usage ›"
        /// A workspace with dev servers and no agent.
        static let serverOnly = "Server only"
    }

    /// A row's second line: the lead session's title, then what must not be cut short (its account, its subagents).
    static func windowCaption(title: String, subagentsRunning n: Int, account: String?) -> (text: String, tail: String?) {
        let tail = [account, n > 0 ? "\(n) \(n == 1 ? "subagent" : "subagents")" : nil].compactMap { $0 }
        return (title, tail.isEmpty ? nil : "· " + tail.joined(separator: " · "))
    }

    /// What a row adds while the pointer or the keyboard is on it: "Claude Sonnet · context 6% · CPU 2% · 610 MB". A
    /// figure Dashbar doesn't have is left out. `what` is the agent, or a server's command; `cpu` is a share (0.02).
    static func windowRowDetail(what: String?, context: Int?, others: String?, cpu: Double?, memory: UInt64?) -> String {
        let who = [what?.replacingOccurrences(of: " · ", with: " "), others].compactMap { $0 }.joined(separator: " ")
        return [who.isEmpty ? nil : who, context.map { "context \($0)%" }, cpu.map { "CPU \(UsageText.percent($0))%" },
                memory.map { Fmt.bytes($0) }].compactMap { $0 }.joined(separator: " · ")
    }

    /// A context window that is filling up is said without pointing at the row: amber from 70%, red from 85%.
    static func windowContextNote(_ fraction: Double?) -> (text: String, tone: UsageRules.LimitTone)? {
        guard let f = fraction, ContextRing.level(f) != .fine else { return nil }
        return ("context \(Int((f * 100).rounded()))%", ContextRing.level(f) == .filling ? .attention : .problem)
    }

    /// The workspace's agents beside the one its row leads with: "+ Codex, idle" for one, "+ 2 idle", or "+ 2 more" when
    /// their states differ.
    static func windowOthers(_ others: [(tool: String, state: String)]) -> String? {
        guard let first = others.first else { return nil }
        if others.count == 1 { return "+ \(first.tool), \(first.state)" }
        if others.allSatisfy({ $0.state == first.state }) { return "+ \(others.count) \(first.state)" }
        return "+ \(others.count) more"
    }

    /// An agent's state in `windowOthers`: "needs you", "working", "idle" (a recent finish is idle there).
    static func agentStateWord(_ s: OverviewInput.AgentState) -> String {
        switch s {
        case .needsYou: return "needs you"
        case .working: return "working"
        case .finished, .idle: return "idle"
        }
    }

    /// A workspace's figure in the sidebar: how long it has waited ("34s", "2 · 34s" with two prompts), how long it has
    /// run ("4:09"), or its ports when nothing runs (":5173", ":8080 +11").
    static func sidebarValue(_ g: OverviewRules.Group, prompts: Int, since: Date?, ports: [Int], now: Date) -> String {
        switch g {
        case .needsYou:
            let wait = since.map { Fmt.span(Int(now.timeIntervalSince($0))) } ?? ""
            return prompts > 1 ? "\(prompts) · \(wait)" : wait
        case .working:
            return since.map { Words.clock(now.timeIntervalSince($0)) } ?? ""
        case .justFinished, .idle:
            guard let first = ports.first else { return "" }
            return ":\(first)" + (ports.count > 1 ? " +\(ports.count - 1)" : "")
        }
    }
}
