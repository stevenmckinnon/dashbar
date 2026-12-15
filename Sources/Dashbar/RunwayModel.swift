import Foundation

/// A plan limit drawn as a runway: the use so far across the limit's window, a dashed forecast to the reset, and a
/// verdict in words. Pure: the view draws the points and prints the words.
///
/// The forecast is `RateLimit.pace(now:)`'s, so a runway never contradicts a limit alert: "runs out" appears exactly
/// when the alerts would say it, and never before a quarter of the window has passed.
struct RunwayModel: Equatable {
    /// A point on the drawing: `x` the fraction of the window elapsed, `y` the fraction of the limit used (0...1).
    struct Point: Equatable {
        var x: Double
        var y: Double
    }

    enum Verdict: Equatable {
        /// About this share used (percent, 0...100) at the reset.
        case onCourse(atReset: Double)
        /// Reaches 100% at `at`, before the reset. `held` when the newest projection is back under 100% but within the
        /// margin, so the verdict waits rather than flip back on one reading.
        case runsOut(at: Date, held: Bool)
        /// Under a quarter of the window gone: no forecast.
        case tooEarly
        case usedUp
    }

    /// Readings across the window, thinned to at most `maxPoints`, starting at the window's start (0 used) and ending
    /// at the current position.
    var points: [Point]
    /// Where the window is now (the now line and its dot).
    var current: Point
    /// Where the dashed forecast ends: (1, share at reset) on course, (when, 1) when it runs out early; nil when there
    /// is no forecast (too early, used up).
    var forecastEnd: Point?
    var verdict: Verdict
    /// The time of the last reading when the limits check can't be refreshed: the drawing fades, the verdict dims.
    var staleSince: Date?
    /// Where along the window it reached 100% (used up): the red line runs from here, the red hatch to the reset.
    var usedUpAt: Double?
    /// Midnights inside the window (fractions), for a window over a day long.
    var dayTicks: [Double]
    /// Today, from midnight to midnight, inside the window (a weekly runway shades it). Nil for windows of a day or less.
    var today: ClosedRange<Double>?

    /// "55% used".
    var usedText: String
    /// The verdict's first words, drawn primary: "On course", "Runs out at 16:03", "Runs out Sat 14:32",
    /// "Runs out about when it resets", "Too early to forecast", "Used up".
    var verdictLead: String
    /// The rest: " · about 88% used at reset", " · 40m before reset", " · resets in 4h 12m". A narrow row may leave it out
    /// (`RunwayVerdict`), so the lead must stand alone.
    var verdictRest: String
    /// "resets 16:43 · in 2h 11m", "resets Sun 12:31"; empty when the verdict already says when it resets.
    var resetText: String

    var verdictText: String { verdictLead + verdictRest }
    var isRunningOut: Bool { if case .runsOut = verdict { return true }; return false }
    var isUsedUp: Bool { verdict == .usedUp }

    static let maxPoints = 60
    /// How far (percentage points) the projection at reset must fall under 100% before "runs out" turns back to
    /// "on course", so one reading can't flip the verdict back and forth.
    static let holdMargin = 3.0
    /// A quarter of the window must have passed before any forecast (`RateLimit.minimumElapsedForRunsOut`).
    static let forecastFrom = RateLimit.minimumElapsedForRunsOut
    /// Reaching 100% this close to the reset (seconds) is "about when it resets": no separate time to state, and the
    /// red mark stands at the reset with no hatch.
    static let atResetWithin: TimeInterval = 60

    /// Whether running out at `at` is, for the words and the drawing, the same as at the reset.
    static func runsOutAtReset(_ at: Date, resetsAt: Date) -> Bool {
        resetsAt.timeIntervalSince(at) < atResetWithin
    }

    /// The runway for `limit` from its readings in the current window (`PlanHistory.current(series, now:)`).
    /// `previous` is the verdict shown last time, for the margin. Nil when the limit has no window or reset time to
    /// draw against, or its reset has passed (the next reading starts a new window).
    static func make(limit: RateLimit, readings: [PlanHistory.Sample], now: Date, previous: Verdict? = nil,
                     staleSince: Date? = nil, format: ReadoutFormat = .current) -> RunwayModel? {
        guard let window = limit.window, window > 0, let resetsAt = limit.resetsAt, resetsAt > now else { return nil }
        let start = resetsAt.addingTimeInterval(-window)
        let x = { (d: Date) in min(1, max(0, d.timeIntervalSince(start) / window)) }
        let used = max(0, limit.usedPercent)
        let current = Point(x: x(now), y: min(1, used / 100))

        // Points: the window's start at 0, each reading, then now.
        var pts: [Point] = readings.filter { $0.at >= start && $0.at <= now }.sorted { $0.at < $1.at }
            .map { Point(x: x($0.at), y: min(1, max(0, $0.used / 100))) }
        if pts.first.map({ $0.x > 0 }) ?? true { pts.insert(Point(x: 0, y: 0), at: 0) }
        if let last = pts.last, last.x >= current.x { pts.removeLast() }
        pts.append(current)
        pts = thin(pts, to: maxPoints)

        // The verdict, from pace.
        let expected = limit.expectedPercent(now: now) ?? 0
        var verdict: Verdict
        switch limit.pace(now: now) {
        case .usedUp?:
            verdict = .usedUp
        case .runsOut(let at)?:
            verdict = .runsOut(at: at, held: false)
        default:
            if expected < forecastFrom {
                verdict = .tooEarly
            } else {
                let projected = min(100, used * 100 / max(expected, 0.0001))
                if case .runsOut? = previous, projected > 100 - holdMargin {
                    verdict = .runsOut(at: resetsAt, held: true)
                } else {
                    verdict = .onCourse(atReset: projected)
                }
            }
        }

        var forecastEnd: Point?
        var usedUpAt: Double?
        switch verdict {
        case .onCourse(let p): forecastEnd = Point(x: 1, y: p / 100)
        case .runsOut(let at, _): forecastEnd = Point(x: runsOutAtReset(at, resetsAt: resetsAt) ? 1 : x(at), y: 1)
        case .usedUp: usedUpAt = pts.first { $0.y >= PlanHistory.limitHit / 100 }?.x ?? current.x
        case .tooEarly: break
        }

        // Words.
        let left = resetsAt.timeIntervalSince(now)
        let lead: String, rest: String
        var reset = resetWords(resetsAt, now: now, format: format)
        switch verdict {
        case .onCourse(let p):
            lead = "On course"; rest = " · about \(Int(p.rounded()))% used at reset"
        case .runsOut(let at, let held):
            if held || runsOutAtReset(at, resetsAt: resetsAt) {
                lead = "Runs out about when it resets"; rest = ""
            } else {
                // A weekly limit can run out days away: then the day says which ("Runs out Sat 23:32").
                lead = format.calendar.isDate(at, inSameDayAs: now) ? "Runs out at \(format.time(at))" : "Runs out \(format.dayAndTime(at))"
                rest = " · \(Words.minutes(resetsAt.timeIntervalSince(at))) before reset"
            }
        case .tooEarly:
            lead = "Too early to forecast"; rest = " · resets in \(Words.minutes(left))"; reset = ""
        case .usedUp:
            lead = "Used up"; rest = " · resets in \(Words.minutes(left))"; reset = ""
        }

        // Day ticks and today, for windows over a day.
        var ticks: [Double] = []
        var today: ClosedRange<Double>?
        if window > 86400 {
            let cal = format.calendar
            var day = cal.startOfDay(for: start)
            while let next = cal.date(byAdding: .day, value: 1, to: day), next < resetsAt {
                if next > start { ticks.append(x(next)) }
                day = next
            }
            let midnight = cal.startOfDay(for: now)
            let tomorrow = cal.date(byAdding: .day, value: 1, to: midnight) ?? now
            today = x(midnight)...x(tomorrow)
        }

        return RunwayModel(points: pts, current: current, forecastEnd: forecastEnd, verdict: verdict,
                           staleSince: staleSince, usedUpAt: usedUpAt, dayTicks: ticks, today: today,
                           usedText: Fmt.usedPercent(used), verdictLead: lead, verdictRest: rest, resetText: reset)
    }

    /// "resets 16:43 · in 2h 11m" within a day, "resets Sun 12:31" within six days, "resets Thu 11:44 next week" after.
    static func resetWords(_ resetsAt: Date, now: Date, format: ReadoutFormat = .current) -> String {
        let left = resetsAt.timeIntervalSince(now)
        if left < 86400 { return "resets \(format.time(resetsAt)) · in \(Words.minutes(left))" }
        if left < 6 * 86400 { return "resets \(format.dayAndTime(resetsAt))" }
        return "resets \(format.dayAndTime(resetsAt)) next week"
    }

    /// The line under the Plan limits heading while a check is refused: "As of 14:02 · Claude is rate limiting the check".
    static func staleLine(asOf: Date, reason: String, format: ReadoutFormat = .current) -> String {
        "As of \(format.time(asOf)) · \(reason)"
    }

    /// At most `limit` points, evenly through the list, always keeping the first and the last.
    static func thin(_ pts: [Point], to limit: Int) -> [Point] {
        guard pts.count > limit, limit >= 2 else { return pts }
        var out: [Point] = []
        var lastIndex = -1
        for k in 0..<limit {
            let i = Int((Double(k) * Double(pts.count - 1) / Double(limit - 1)).rounded())
            if i != lastIndex { out.append(pts[i]); lastIndex = i }
        }
        return out
    }
}
