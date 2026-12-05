import Foundation

// `dashbar check` and `dashbar wait`: both read only the status file, as `status` does. `check` is pure (a snapshot and a
// clock in, an Output out); `wait` polls through a `Waiter`, whose reading, clock and sleep tests replace.

// MARK: - Choosing limits

extension DashbarCLI {
    /// `claude`, `claude/5h`, `codex/weekly`, `antigravity/"Gemini · Weekly"`: a provider and, optionally, one window.
    public struct LimitSelector: Equatable, Sendable {
        public static let providers = ["claude", "codex", "antigravity"]

        public var provider: String
        public var window: String?

        public init(provider: String, window: String? = nil) {
            self.provider = provider
            self.window = window
        }

        public init(_ text: String) {
            let parts = text.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            provider = parts[0].trimmingCharacters(in: .whitespaces).lowercased()
            let window = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
            self.window = window.isEmpty ? nil : window
        }

        public var description: String { window.map { "\(provider)/\($0)" } ?? provider }

        /// Whether `window` names `limit`'s label ("Weekly · Opus"), ignoring case.
        func namesLabel(of limit: StatusSnapshot.Limit) -> Bool {
            guard let window else { return true }
            return limit.label.lowercased() == window.lowercased()
        }

        /// Whether `window` names `limit`'s window: "5-hour", "weekly", or the short forms `dashbar line` prints ("5h",
        /// "wk"), ignoring case.
        func namesWindow(of limit: StatusSnapshot.Limit) -> Bool {
            guard let window else { return true }
            let asked = window.lowercased()
            var names = [limit.label.lowercased(), StatusFormat.shortWindow(limit).lowercased()]
            if let w = limit.window?.lowercased() { names.append(w) }
            return names.contains(asked) || names.contains(Self.expand(asked))
        }

        /// "5h" → "5-hour", "3d" → "3-day".
        static func expand(_ window: String) -> String {
            guard let last = window.last, Int(window.dropLast()) != nil else { return window }
            switch last {
            case "h": return window.dropLast() + "-hour"
            case "d": return window.dropLast() + "-day"
            default: return window
            }
        }
    }

    /// The limits a selector chose, with the groups they came from (a group with a problem has no limits, but is here so
    /// the caller can say why).
    struct Selection {
        var groups: [StatusSnapshot.LimitGroup]
        var limits: [StatusSnapshot.RankedLimit]

        var problem: StatusSnapshot.LimitGroup? { groups.first { $0.problem != nil } }
        var stale: StatusSnapshot.LimitGroup? { groups.first { $0.stale } }
    }

    /// Why a selector chose nothing, in words for standard error.
    struct SelectionFailure: Error {
        var message: String
    }

    /// The groups and limits `selector` names. With no selector, every limit of every group (or of `account`'s); with a
    /// provider alone, all of that provider's; with a window, the limits whose label it names, else those whose window it
    /// names. Only the main account's groups unless `account` names another: the group with no account name, or when
    /// every group of the provider has one (the app names the main account once there are others), its first.
    static func select(_ selector: LimitSelector?, account: String?, in snapshot: StatusSnapshot,
                       now: Date) -> Result<Selection, SelectionFailure> {
        if let selector, snapshot.hides(selector.provider) {
            let name = StatusFormat.toolName(selector.provider)
            return .failure(.init(message: "\(name) is switched off in Dashbar (Settings → Integrations → Show in Dashbar), so its plan limits aren't read."))
        }
        let groups = scope(selector?.provider, account: account, in: snapshot)

        guard !groups.isEmpty else {
            if let account {
                let named = Set(snapshot.limits.compactMap(\.account)).sorted()
                return .failure(.init(message: "Dashbar has no plan limits for an account named \(account)."
                                      + (named.isEmpty ? "" : " Accounts with limits: \(named.joined(separator: ", ")).")))
            }
            guard let selector else { return .failure(.init(message: "Dashbar has no plan limits to check.")) }
            let known = LimitSelector.providers.contains(selector.provider)
            let what = known ? "Dashbar has no plan limits for \(StatusFormat.toolName(selector.provider))."
                             : "\(selector.provider) isn't a provider with plan limits: use claude, codex or antigravity."
            return .failure(.init(message: what + existing(account: nil, in: snapshot)))
        }

        var picked: [StatusSnapshot.RankedLimit] = []
        for group in groups where group.problem == nil {
            if let selector, selector.window != nil {
                let byLabel = group.limits.filter(selector.namesLabel(of:))
                let chosen = byLabel.isEmpty ? group.limits.filter(selector.namesWindow(of:)) : byLabel
                picked += chosen.map { .init(group: group, limit: $0.withPace(now: now)) }
            } else {
                // As the app's strip: a limit with no window (Claude's extra usage) only when there's nothing else.
                let windowed = group.limits.filter(\.isWindowed)
                picked += (windowed.isEmpty ? group.limits : windowed).map { .init(group: group, limit: $0.withPace(now: now)) }
            }
        }
        if picked.isEmpty, !groups.contains(where: { $0.problem != nil }) {
            let message = selector?.window != nil
                ? "No plan limit matches \(selector!.description)."
                : selector.map { "Dashbar has no plan limits for \(StatusFormat.toolName($0.provider)) yet." } ?? "Dashbar has no plan limits to check."
            return .failure(.init(message: message + existing(account: account, in: snapshot)))
        }
        return .success(Selection(groups: groups, limits: picked))
    }

    /// The groups of `provider` (every provider when nil) for `account`, or else the main account's. With neither, every
    /// group.
    static func scope(_ provider: String?, account: String?, in snapshot: StatusSnapshot) -> [StatusSnapshot.LimitGroup] {
        snapshot.limits.filter { group in
            if let provider, group.provider != provider { return false }
            if let account { return group.account?.lowercased() == account.lowercased() }
            if provider == nil { return true }
            let mine = snapshot.limits.filter { $0.provider == group.provider }
            return group.account == nil || (!mine.contains { $0.account == nil } && mine.first == group)
        }
    }

    /// " These exist: claude/5-hour, claude/weekly, codex/weekly." for the account asked about (or the main one).
    static func existing(account: String?, in snapshot: StatusSnapshot) -> String {
        let names = selectors(account: account, in: snapshot)
        return names.isEmpty ? "" : " These exist: \(names.joined(separator: ", "))."
    }

    /// Every selector that names one limit in `snapshot`, for the main account or `account`.
    public static func selectors(account: String?, in snapshot: StatusSnapshot) -> [String] {
        var out: [String] = []
        for p in LimitSelector.providers where !snapshot.hides(p) {
            for group in scope(p, account: account, in: snapshot) where group.problem == nil {
                for limit in group.limits {
                    let shared = group.limits.filter { $0.window != nil && $0.window == limit.window }.count > 1
                    let name = (shared ? nil : limit.window) ?? limit.label
                    let text = "\(p)/\(name.lowercased())"
                    let shown = text.contains(" ") ? "\"\(text)\"" : text
                    if !out.contains(shown) { out.append(shown) }
                }
            }
        }
        return out
    }
}

// MARK: - dashbar check

extension DashbarCLI {
    /// `dashbar check`: 0 when no chosen limit is at risk, 1 with a line for each that is, 5 when Dashbar can't tell.
    static func check(_ snapshot: StatusSnapshot, selector: LimitSelector?, account: String?, needs: Double,
                      format: StatusFormat) -> Output {
        let now = format.now
        if snapshot.app.paused {
            return cantTell("Updates are paused in \(snapshot.app.name), so its plan limits may be out of date. Resume them and try again.")
        }
        let selection: Selection
        switch select(selector, account: account, in: snapshot, now: now) {
        case .failure(let failure): return cantTell(failure.message)
        case .success(let s): selection = s
        }
        if let group = selection.problem {
            return cantTell("Dashbar can't read \(owner(group, in: snapshot))'s plan limits: \(group.problem ?? "")")
        }
        if let group = selection.stale {
            let when = group.readAt.map { " (" + format.clock($0, withDay: true) + ")" } ?? ""
            return cantTell("\(owner(group, in: snapshot))'s plan limits are kept from an earlier reading\(when), so Dashbar can't tell if there's room.")
        }

        // A window that has reset since the reading has room again, whatever its old figure said.
        let current = selection.limits.filter { !$0.limit.hasReset(now: now) }
        let atRisk = current.filter { isAtRisk($0.limit, needs: needs) }
        if atRisk.isEmpty {
            guard let tightest = current.max(by: { $0.limit.usedPercent < $1.limit.usedPercent }) else {
                return Output(code: Exit.ok.rawValue, stdout: "There's room: the chosen limits have reset since the last reading.\n", stderr: "")
            }
            return Output(code: Exit.ok.rawValue,
                          stdout: "There's room: the tightest limit is \(name(tightest, in: snapshot)) at \(StatusFormat.percent(tightest.limit.usedPercent)).\n",
                          stderr: "")
        }
        let lines = atRisk.sorted { $0.limit.usedPercent > $1.limit.usedPercent }.map { ranked -> String in
            let l = ranked.limit
            var why: [String] = []
            switch l.pace {
            case .usedUp?: why.append("used up")
            case .runsOut?:
                if 100 - l.usedPercent <= needs { why.append("\(StatusFormat.percent(100 - l.usedPercent)) left") }
                if let at = l.runsOutAt { why.append("on course to run out " + format.at(at)) }
                else { why.append("on course to run out before it resets") }
            default:
                why.append("\(StatusFormat.percent(100 - l.usedPercent)) left")
            }
            if let resets = l.resetsAt { why.append("resets " + format.reset(resets)) }
            return "\(name(ranked, in: snapshot)) at \(StatusFormat.percent(l.usedPercent)): \(why.joined(separator: ", "))."
        }
        return Output(code: Exit.notYet.rawValue, stdout: lines.joined(separator: "\n") + "\n", stderr: "")
    }

    /// On course to run out, used up, or `needs` points or fewer left (so 90% used is at risk with the default 10).
    static func isAtRisk(_ limit: StatusSnapshot.Limit, needs: Double) -> Bool {
        limit.pace?.atRisk == true || limit.usedPercent >= 100 || 100 - limit.usedPercent <= needs
    }

    static func owner(_ group: StatusSnapshot.LimitGroup, in snapshot: StatusSnapshot) -> String {
        StatusFormat.owner(group.provider, account: group.account, in: snapshot)
    }

    /// "Claude 5-hour", or "Claude · Work 5-hour" while more than one account shows.
    static func name(_ ranked: StatusSnapshot.RankedLimit, in snapshot: StatusSnapshot) -> String {
        "\(owner(ranked.group, in: snapshot)) \(ranked.limit.label)"
    }

    static func cantTell(_ message: String) -> Output {
        Output(code: Exit.cantTell.rawValue, stdout: "", stderr: "dashbar: \(message)\n")
    }
}

extension StatusFormat {
    /// "about 18:20" today, "about Thu 18:20" on a later day.
    func at(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return "about " + clock(date, withDay: !cal.isDate(date, inSameDayAs: now))
    }
}

// MARK: - dashbar wait

extension DashbarCLI {
    /// What `dashbar wait` waits for.
    public enum WaitCondition: Equatable, Sendable {
        /// Until the one limit `selector` names has reset.
        case reset(LimitSelector, account: String?)
        /// Until every limit `selector` names is below `percent`.
        case below(LimitSelector, account: String?, percent: Double)
        /// Until no agent is working, or none in `folder` (a standardised path).
        case idle(folder: String?)
    }

    /// The loop behind `dashbar wait`: reads the status every `interval` seconds until the condition holds, the timeout
    /// passes or Dashbar stops being there. `main.swift` passes the real clock and sleep; tests pass fakes.
    public struct Waiter {
        public var read: () -> Result<StatusSnapshot, StatusReader.Failure>
        public var now: () -> Date
        public var sleep: (TimeInterval) -> Void
        /// The app rewrites the status at most every 3 seconds.
        public var interval: TimeInterval = 3
        /// Whether to stop waiting (`dashbar mcp`, when the client cancels the call). Asked after every sleep.
        public var isCancelled: () -> Bool

        public init(read: @escaping () -> Result<StatusSnapshot, StatusReader.Failure>, now: @escaping () -> Date,
                    sleep: @escaping (TimeInterval) -> Void, interval: TimeInterval = 3,
                    isCancelled: @escaping () -> Bool = { false }) {
            self.read = read
            self.now = now
            self.sleep = sleep
            self.interval = interval
            self.isCancelled = isCancelled
        }

        /// What a cancelled wait returns; nobody reads it.
        static let cancelled = Output(code: Exit.notYet.rawValue, stdout: "", stderr: "dashbar: The wait was cancelled.\n")

        /// A reading, tried once more after a second if the file couldn't be read (it may have been mid-write).
        func readOnce() -> Result<StatusSnapshot, StatusReader.Failure> {
            let first = read()
            guard case .failure(.unreadable) = first else { return first }
            sleep(1)
            return read()
        }

        public func wait(for condition: WaitCondition, timeout: TimeInterval?, format: StatusFormat) -> Output {
            let start = now()
            var progress = WaitProgress()
            var first = true
            while true {
                var f = format
                f.now = now()
                let snapshot: StatusSnapshot
                switch readOnce() {
                case .failure(let failure): return DashbarCLI.failure(failure, format: f)
                case .success(let s): snapshot = s
                }
                switch DashbarCLI.evaluate(condition, snapshot, format: f, progress: &progress, first: first) {
                case .done(let line): return Output(code: Exit.ok.rawValue, stdout: line + "\n", stderr: "")
                case .fail(let output): return output
                case .waiting(let still):
                    first = false
                    let waited = now().timeIntervalSince(start)
                    if let timeout, waited >= timeout {
                        return Output(code: Exit.notYet.rawValue, stdout: "",
                                      stderr: "dashbar: Gave up after \(StatusFormat.duration(timeout)): \(still)\n")
                    }
                    sleep(timeout.map { min(interval, max(0, $0 - waited)) } ?? interval)
                    if isCancelled() { return Self.cancelled }
                }
            }
        }
    }

    /// What a wait remembers between readings.
    struct WaitProgress {
        /// `wait reset`: the reset time seen at the start, and the limit's name.
        var resetsAt: Date?
        var label = ""
    }

    enum WaitStep {
        case done(String)
        case waiting(String)
        case fail(Output)
    }

    static func evaluate(_ condition: WaitCondition, _ snapshot: StatusSnapshot, format: StatusFormat,
                         progress: inout WaitProgress, first: Bool) -> WaitStep {
        let now = format.now
        switch condition {
        case .reset(let selector, let account):
            if first || snapshot.hides(selector.provider) {
                let selection: Selection
                switch select(selector, account: account, in: snapshot, now: now) {
                case .failure(let failure): return .fail(cantTell(failure.message))
                case .success(let s): selection = s
                }
                if selection.limits.isEmpty, let group = selection.problem {
                    return .fail(cantTell("Dashbar can't read \(owner(group, in: snapshot))'s plan limits: \(group.problem ?? "")"))
                }
                guard selection.limits.count == 1, let only = selection.limits.first else {
                    let names = selection.limits.map { name($0, in: snapshot) }.joined(separator: ", ")
                    return .fail(usage("\(selector.description) names more than one limit (\(names)), and wait reset needs one."))
                }
                progress.label = name(only, in: snapshot)
                guard let resets = only.limit.resetsAt else {
                    return .done("\(progress.label) has no reset coming: nothing is counting down in its window.")
                }
                progress.resetsAt = resets
            }
            guard let resets = progress.resetsAt else { return .done("\(progress.label) has no reset coming.") }
            if now >= resets { return .done("\(progress.label) reset at \(format.clock(resets, withDay: false)).") }
            // A later reset time means the window has already rolled over (the app read it after the reset).
            if case .success(let selection) = select(selector, account: account, in: snapshot, now: now),
               selection.limits.count == 1, let later = selection.limits[0].limit.resetsAt, later > resets {
                return .done("\(progress.label) reset at \(format.clock(min(now, resets), withDay: false)).")
            }
            return .waiting("\(progress.label) hasn't reset yet (it resets \(format.reset(resets))).")

        case .below(let selector, let account, let percent):
            if snapshot.hides(selector.provider), case .failure(let failure) = select(selector, account: account, in: snapshot, now: now) {
                return .fail(cantTell(failure.message))
            }
            if snapshot.app.paused { return .waiting("updates are paused in \(snapshot.app.name).") }
            let selection: Selection
            switch select(selector, account: account, in: snapshot, now: now) {
            case .failure(let failure):
                return first ? .fail(cantTell(failure.message)) : .waiting("no limit matches \(selector.description) now.")
            case .success(let s): selection = s
            }
            if let group = selection.problem { return .waiting("Dashbar can't read \(owner(group, in: snapshot))'s plan limits.") }
            if let group = selection.stale {
                return .waiting("\(owner(group, in: snapshot))'s plan limits are kept from an earlier reading.")
            }
            let current = selection.limits.filter { !$0.limit.hasReset(now: now) }
            let over = current.filter { $0.limit.usedPercent >= percent }.sorted { $0.limit.usedPercent > $1.limit.usedPercent }
            if let top = over.first {
                return .waiting("\(name(top, in: snapshot)) is still at \(StatusFormat.percent(top.limit.usedPercent)).")
            }
            let limit = StatusFormat.percent(percent)
            guard let tightest = current.max(by: { $0.limit.usedPercent < $1.limit.usedPercent }) else {
                return .done("\(selector.description) has reset since the last reading, so it's below \(limit).")
            }
            let used = StatusFormat.percent(tightest.limit.usedPercent)
            return selection.limits.count == 1
                ? .done("\(name(tightest, in: snapshot)) is at \(used), below \(limit).")
                : .done("All \(selection.limits.count) limits are below \(limit); the tightest is \(name(tightest, in: snapshot)) at \(used).")

        case .idle(let folder):
            if snapshot.app.paused { return .waiting("updates are paused in \(snapshot.app.name).") }
            let working = snapshot.sessions.filter { s in
                s.state == .working && folder.map { standardPath(s.folder) == $0 } ?? true
            }
            let place = folder.map { " in \($0)" } ?? ""
            if working.isEmpty { return .done("No agents are working\(place).") }
            return .waiting("\(working.count) agent\(working.count == 1 ? " is" : "s are") still working\(place).")
        }
    }

    /// A folder as a comparable path: absolute, `.` and `..` resolved, no trailing slash.
    public static func standardPath(_ path: String) -> String {
        let p = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path
        return p.count > 1 && p.hasSuffix("/") ? String(p.dropLast()) : p
    }

    /// "90" or "90s" seconds, "30m", "2h", "1.5h". Nil for anything else, or a negative or endless time.
    public static func parseDuration(_ text: String) -> TimeInterval? {
        var t = text.trimmingCharacters(in: .whitespaces).lowercased()
        var unit: Double = 1
        switch t.last {
        case "s"?: t.removeLast()
        case "m"?: t.removeLast(); unit = 60
        case "h"?: t.removeLast(); unit = 3600
        default: break
        }
        guard !t.isEmpty, t.allSatisfy({ $0.isNumber || $0 == "." }), let n = Double(t), n.isFinite, n >= 0 else { return nil }
        return n * unit
    }

    /// "10" or "10%". Nil for anything else.
    static func parsePercent(_ text: String) -> Double? {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix("%") { t.removeLast() }
        guard !t.isEmpty, t.allSatisfy({ $0.isNumber || $0 == "." }), let n = Double(t), n.isFinite else { return nil }
        return n
    }
}
