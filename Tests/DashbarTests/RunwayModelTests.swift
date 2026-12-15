import Foundation
import Testing
@testable import Dashbar

/// Plan limits drawn as runways: points, forecast, verdict and words. Invented readings only.
@Suite struct RunwayModelTests {
    /// Thu 3 Dec 2026 14:32:00 UTC.
    let now = Date(timeIntervalSince1970: 1_796_308_320)
    let fmt = ReadoutFormat(locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!)
    let fiveHours: TimeInterval = 5 * 3600
    let series = PlanHistory.Series(.claude, .fiveHour)

    /// A 5-hour limit `elapsedMinutes` into its window.
    private func limit(used: Double, elapsedMinutes: Double, window: TimeInterval? = nil) -> RateLimit {
        let w = window ?? fiveHours
        return RateLimit(label: "5-hour", usedPercent: used, resetsAt: now.addingTimeInterval(w - elapsedMinutes * 60), window: w)
    }
    private func readings(_ l: RateLimit, _ pairs: [(minutes: Double, used: Double)]) -> [PlanHistory.Sample] {
        let start = l.resetsAt!.addingTimeInterval(-l.window!)
        return pairs.map { PlanHistory.Sample(series: series, at: start.addingTimeInterval($0.minutes * 60), used: $0.used, resetsAt: l.resetsAt) }
    }
    private func make(_ l: RateLimit, _ r: [PlanHistory.Sample] = [], previous: RunwayModel.Verdict? = nil) -> RunwayModel {
        RunwayModel.make(limit: l, readings: r, now: now, previous: previous, format: fmt)!
    }

    @Test func onCourseWords() {
        // 62.5% of the window gone, 55% used: about 88% at reset.
        let l = limit(used: 55, elapsedMinutes: 187.5)
        let m = make(l, readings(l, [(30, 10), (90, 30), (150, 45)]))
        // "used", so "88%" is never read as what is left.
        #expect(m.verdictText == "On course · about 88% used at reset")
        #expect(m.verdictLead == "On course" && m.usedText == "55% used")
        #expect(m.verdict == .onCourse(atReset: 88))
        #expect(m.forecastEnd == .init(x: 1, y: 0.88))
        #expect(m.resetText == "resets 16:24 · in 1h 52m")
    }

    @Test func resetWordsAsTheMock() {
        #expect(RunwayModel.resetWords(now.addingTimeInterval(131 * 60), now: now, format: fmt) == "resets 16:43 · in 2h 11m")
        // Sun 6 Dec 12:31, Thu 10 Dec 11:44.
        let sunday = now.addingTimeInterval(2 * 86400 + 22 * 3600 - 60)
        #expect(RunwayModel.resetWords(sunday, now: now, format: fmt) == "resets Sun 12:31")
        let nextThursday = now.addingTimeInterval(6 * 86400 + 21 * 3600 + 12 * 60)
        #expect(RunwayModel.resetWords(nextThursday, now: now, format: fmt) == "resets Thu 11:44 next week")
    }

    @Test func runsOutWordsAsTheMock() {
        // 169 minutes in, 131 left, 65% used: 100% in 91 minutes, 40 before the reset.
        let l = limit(used: 65, elapsedMinutes: 169)
        let m = make(l)
        // The clock time of 100% is in the words (the drawing carries none).
        #expect(m.verdictText == "Runs out at 16:03 · 40m before reset")
        #expect(m.verdictLead == "Runs out at 16:03")
        #expect(m.resetText == "resets 16:43 · in 2h 11m")
        guard case let .runsOut(at, held)? = Optional(m.verdict) else { Issue.record("expected runsOut"); return }
        #expect(!held && abs(at.timeIntervalSince(now) - 91 * 60) < 1)
        #expect(m.forecastEnd!.y == 1 && abs(m.forecastEnd!.x - 260.0 / 300) < 0.001)
        #expect(m.isRunningOut)
        // A weekly limit running out on another day names the day: 3 of 7 days gone at 60% runs out 2 days on, Sat 14:32.
        let weekly = make(limit(used: 60, elapsedMinutes: 3 * 1440, window: 7 * 86400))
        #expect(weekly.verdictText == "Runs out Sat 14:32 · 2d before reset")
        #expect(weekly.resetText == "resets Mon 14:32")
    }

    /// Reaching 100% within a minute of the reset has no separate time to state: the words say "about when it resets"
    /// and the mark stands at the reset (x 1), with nothing to hatch.
    @Test func runsOutAtTheResetSaysSo() {
        // 83% used, 100% lands 30 seconds before the reset (Demo's DASHBAR_DEMO_RUNS_OUT=reset).
        let l = RateLimit(label: "5-hour", usedPercent: 83, resetsAt: now.addingTimeInterval(fiveHours - 14_915), window: fiveHours)
        let m = make(l)
        guard case let .runsOut(at, held)? = Optional(m.verdict) else { Issue.record("expected runsOut"); return }
        #expect(!held && l.resetsAt!.timeIntervalSince(at) < 60)
        #expect(m.verdictText == "Runs out about when it resets" && m.verdictRest == "")
        #expect(m.resetText == "resets 15:23 · in 51m")
        #expect(m.forecastEnd == .init(x: 1, y: 1))
        // Two minutes before the reset is a time of its own.
        let earlier = make(RateLimit(label: "5-hour", usedPercent: 83, resetsAt: now.addingTimeInterval(fiveHours - 14_800), window: fiveHours))
        #expect(earlier.verdictRest.hasSuffix("m before reset") && earlier.forecastEnd!.x < 1)
    }

    /// The longest runs-out words still leave the lead short enough to stand alone beside the reset.
    @Test func runsOutLeadIsShort() {
        let twelveHour = ReadoutFormat(locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!)
        let week: TimeInterval = 7 * 86400
        let cases: [(used: Double, elapsed: Double, window: TimeInterval)] = [(40, 78, fiveHours), (60, 4320, week), (30, 2592, week)]
        let longest = "Runs out Wed 12:20 PM".count
        for c in cases {
            let m = RunwayModel.make(limit: limit(used: c.used, elapsedMinutes: c.elapsed, window: c.window), readings: [], now: now,
                                     format: twelveHour)!
            #expect(m.isRunningOut)
            let lead: String = m.verdictLead
            #expect(lead.count <= longest, "\(lead)")
            #expect(m.verdictRest.hasPrefix(" · ") && m.verdictRest.hasSuffix(" before reset"))
        }
    }

    /// The runway's forecast is pace's: wherever pace says runs out or used up, so does the runway, and the other way.
    @Test func agreesWithPaceEverywhere() {
        for elapsed in stride(from: 1.0, through: 299, by: 7) {
            for used in stride(from: 0.0, through: 100, by: 3.5) {
                let l = limit(used: used, elapsedMinutes: elapsed)
                let m = make(l)
                switch l.pace(now: now) {
                case .runsOut(let at)?: #expect(m.verdict == .runsOut(at: at, held: false))
                case .usedUp?: #expect(m.verdict == .usedUp)
                default:
                    #expect(!m.isRunningOut && !m.isUsedUp)
                    if case .onCourse(let p) = m.verdict { #expect(p <= 100) }
                }
            }
        }
    }

    /// No forecast before a quarter of the window: a burst early on is "too early", not a false alarm.
    @Test func noForecastBeforeAQuarter() {
        let early = limit(used: 40, elapsedMinutes: 72)   // 24%
        let m = make(early)
        #expect(m.verdict == .tooEarly && m.forecastEnd == nil && m.resetText == "")
        #expect(m.verdictText == "Too early to forecast · resets in 3h 48m")
        // Even a share that would be on course waits for the quarter.
        #expect(make(limit(used: 4, elapsedMinutes: 48)).verdictText == "Too early to forecast · resets in 4h 12m")
        let later = limit(used: 40, elapsedMinutes: 78)   // 26%
        #expect(make(later).isRunningOut)
        if case .runsOut? = later.pace(now: now) {} else { Issue.record("pace should say runs out at 26%") }
    }

    @Test func usedUp() {
        let l = limit(used: 100, elapsedMinutes: 228)
        let m = make(l, readings(l, [(60, 40), (150, 90), (182, 100), (200, 100)]))
        #expect(m.verdict == .usedUp && m.isUsedUp)
        #expect(m.verdictText == "Used up · resets in 1h 12m" && m.resetText == "")
        #expect(m.forecastEnd == nil)
        #expect(abs(m.usedUpAt! - 182.0 / 300) < 0.001)
        #expect(m.usedText == "100% used")
    }

    /// One reading on either side of 100% must not flip the verdict back: it holds until the projection is under by the margin.
    @Test func verdictDoesNotFlipOnOneReading() {
        // 60% of the window gone: projected = used / 0.6.
        let justUnder = limit(used: 59.1, elapsedMinutes: 180)   // 98.5% at reset
        #expect(make(justUnder).verdict == .onCourse(atReset: 98.5))
        let held = make(justUnder, previous: .runsOut(at: now.addingTimeInterval(600), held: false))
        #expect(held.verdict == .runsOut(at: justUnder.resetsAt!, held: true))
        #expect(held.verdictText == "Runs out about when it resets")
        let wellUnder = limit(used: 57.6, elapsedMinutes: 180)  // 96% at reset
        #expect(make(wellUnder, previous: .runsOut(at: now, held: true)).verdict == .onCourse(atReset: 96))
        // Into runs out it follows pace at once, as the alerts do.
        #expect(make(limit(used: 61, elapsedMinutes: 180), previous: .onCourse(atReset: 98)).isRunningOut)
    }

    @Test func oneReadingIsStillDrawable() {
        let l = limit(used: 20, elapsedMinutes: 120)
        let m = make(l, readings(l, [(60, 12)]))
        #expect(m.points.count == 3)
        #expect(m.points.first == .init(x: 0, y: 0))
        #expect(m.points.last == m.current && m.current == .init(x: 0.4, y: 0.2))
        let none = make(l)
        #expect(none.points == [.init(x: 0, y: 0), .init(x: 0.4, y: 0.2)])
    }

    @Test func pointsAreThinned() {
        let l = limit(used: 60, elapsedMinutes: 290)
        let r = readings(l, (1..<290).map { (Double($0), Double($0) / 290 * 60) })
        let m = make(l, r)
        #expect(m.points.count <= RunwayModel.maxPoints && m.points.count > 50)
        #expect(m.points.first == .init(x: 0, y: 0) && m.points.last == m.current)
        #expect(zip(m.points, m.points.dropFirst()).allSatisfy { $0.x <= $1.x })
    }

    @Test func staleKeepsItsVerdictAndSaysWhen() {
        let l = limit(used: 55, elapsedMinutes: 187.5)
        let asOf = now.addingTimeInterval(-30 * 60)
        let m = RunwayModel.make(limit: l, readings: [], now: now, staleSince: asOf, format: fmt)!
        #expect(m.staleSince == asOf && m.verdict == .onCourse(atReset: 88))
        #expect(RunwayModel.staleLine(asOf: asOf, reason: "Claude is rate limiting the check", format: fmt)
                == "As of 14:02 · Claude is rate limiting the check")
    }

    @Test func nothingToDrawWithoutAWindowOrAfterTheReset() {
        #expect(RunwayModel.make(limit: RateLimit(label: "Extra usage", usedPercent: 10, resetsAt: nil), readings: [], now: now) == nil)
        let past = RateLimit(label: "5-hour", usedPercent: 10, resetsAt: now.addingTimeInterval(-60), window: fiveHours)
        #expect(RunwayModel.make(limit: past, readings: [], now: now) == nil)
    }

    @Test func weeklyHasDayTicksAndToday() {
        let week: TimeInterval = 7 * 86400
        let l = RateLimit(label: "Weekly", usedPercent: 38, resetsAt: now.addingTimeInterval(70 * 3600), window: week)
        let m = RunwayModel.make(limit: l, readings: [], now: now, format: fmt)!
        #expect(m.dayTicks.count == 7)
        #expect(m.today!.contains(m.current.x))
        #expect(abs((m.today!.upperBound - m.today!.lowerBound) - 1.0 / 7) < 0.0001)
        #expect(make(limit(used: 10, elapsedMinutes: 100)).today == nil)
    }

    /// Readings straight out of PlanHistory's current window draw as they were recorded.
    @Test func readsTheCurrentWindowFromPlanHistory() {
        let l = limit(used: 30, elapsedMinutes: 150)
        var h = PlanHistory()
        let start = l.resetsAt!.addingTimeInterval(-fiveHours)
        for (m, u) in [(30.0, 5.0), (90.0, 18.0), (140.0, 28.0)] {
            h.record([RateLimit(label: "5-hour", usedPercent: u, resetsAt: l.resetsAt, window: fiveHours)], provider: .claude,
                     at: start.addingTimeInterval(m * 60))
        }
        let m = make(l, h.current(series, now: now))
        #expect(m.points.map(\.y) == [0, 0.05, 0.18, 0.28, 0.3])
    }
}
