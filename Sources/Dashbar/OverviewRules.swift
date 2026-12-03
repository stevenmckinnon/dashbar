import Foundation

/// What the panel's Overview shows, and when. Kept apart from the views so the rules are tested.
///
/// The Overview answers three questions in order: does anything need me, what is working, will I run out of plan.
/// On a quiet day it should say so in one look, so anything that only restates "nothing is happening" stays hidden.
enum OverviewRules {
    /// How long after its agents go idle a workspace stays under "Just finished", so a finished turn is still in view.
    static let recentIdle: TimeInterval = 10 * 60
    /// The clean-up line shows from 1 GB (decimal, as the Clean-up tab counts it).
    static let cleanupThreshold: UInt64 = 1_000_000_000

    /// Overview's groups of workspaces, in the order they show. Every workspace in a group gets the same treatment, so
    /// two working workspaces always look like equals; the group's label says the state in words.
    enum Group: Int, CaseIterable, Identifiable {
        /// An agent here is waiting for you (a permission prompt, a question).
        case needsYou
        /// An agent is busy, or its subagents are running while it waits for them.
        case working
        /// Every agent idle, the latest change under `recentIdle` ago.
        case justFinished
        /// Everything else, including workspaces with only dev servers.
        case idle

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .needsYou: return "Needs you"
            case .working: return "Working"
            case .justFinished: return "Just finished"
            case .idle: return "Idle"
            }
        }

        /// Shown as a card per workspace, with its sessions and actions; idle ones share one card of compact rows.
        var isActive: Bool { self != .idle }
    }

    /// One group and its workspaces, in the order they came in.
    struct GroupedWorkspaces: Identifiable {
        let group: Group
        var workspaces: [Workspace]
        var id: Group { group }
    }

    /// Which group a workspace belongs in. Waiting beats working (someone has to act), working beats a recent finish.
    /// `working` says whether it counts as working: its agent busy, or its subagents running (the store's rule).
    static func group(of w: Workspace, now: Date, working: (Workspace) -> Bool = { $0.isBusy }) -> Group {
        if w.isWaiting { return .needsYou }
        if working(w) { return .working }
        if !w.sessions.isEmpty, now.timeIntervalSince(latest(w)) < recentIdle { return .justFinished }
        return .idle
    }

    /// The workspaces in their groups, in `Group` order, leaving out empty groups. Within a group the input order is
    /// kept, so a workspace doesn't jump about between refreshes.
    static func groups(_ workspaces: [Workspace], now: Date,
                       working: (Workspace) -> Bool = { $0.isBusy }) -> [GroupedWorkspaces] {
        var buckets: [Group: [Workspace]] = [:]
        for w in workspaces { buckets[group(of: w, now: now, working: working), default: []].append(w) }
        return Group.allCases.compactMap { g in buckets[g].map { GroupedWorkspaces(group: g, workspaces: $0) } }
    }

    /// How many sessions an active workspace's card lists before a "2 more agents" line takes over.
    static let cardSessions = 3

    /// The sessions an active workspace's card lists: waiting first, then working, then the rest (each kept in its own
    /// order), up to `limit`. A session with a permission prompt is always listed, past the limit if need be, since its
    /// prompt sits under it and every prompt must be in view.
    static func shownSessions(_ w: Workspace, prompted: Set<String>, limit: Int = cardSessions) -> [LiveSession] {
        let sorted = w.sessions.enumerated()
            .sorted { ($0.element.urgency, $0.offset) < ($1.element.urgency, $1.offset) }
            .map(\.element)
        var shown = Set(sorted.filter { prompted.contains($0.id) }.map(\.id))
        for s in sorted where shown.count < limit { shown.insert(s.id) }
        return sorted.filter { shown.contains($0.id) }
    }

    /// When the workspace's agents last changed state.
    static func latest(_ w: Workspace) -> Date { w.sessions.map(\.since).max() ?? .distantPast }

    /// The Servers card shows on Overview only for dev servers no workspace row already shows (Docker, servers started
    /// from / or ~). An empty card, or one kept alive only by other apps listening, belongs to the Servers tab.
    static func showsServersCard(looseServers: [Listener]) -> Bool { !looseServers.isEmpty }

    /// The clean-up line shows once the caches are scanned and add up to 1 GB or more.
    static func showsCleanupLine(scanned: Bool, total: UInt64) -> Bool { scanned && total >= cleanupThreshold }

    // MARK: Instrument

    /// Idle folds at this many rows or more.
    static let idleFoldAt = 5
    /// Rows Idle shows while folded.
    static let idleFoldShows = 3

    /// How many Idle rows show, and how many sit behind the "N more idle" row. Five or more fold to three; four or
    /// fewer always all show, so a fold never hides a single row. Opened, or while filtering, every row shows.
    static func idleFold(count: Int, opened: Bool = false, filtering: Bool = false) -> (shown: Int, hidden: Int) {
        guard count >= idleFoldAt, !opened, !filtering else { return (count, 0) }
        return (idleFoldShows, count - idleFoldShows)
    }

    /// The fold row's words: "2 more idle", or "Show fewer" once opened.
    static func idleFoldTitle(hidden: Int, opened: Bool) -> String { opened ? "Show fewer" : "\(hidden) more idle" }

    /// Ports as a row shows them: up to three, then the rest as a count ("+9").
    static func shownPorts(_ ports: [Int], limit: Int = 3) -> (shown: [Int], more: Int) {
        ports.count > limit ? (Array(ports.prefix(limit)), ports.count - limit) : (ports, 0)
    }

    /// One agent's state, for the readout and the header: waiting beats working, working beats a recent finish.
    /// `working` is the store's rule (its agent busy, or its subagents running).
    static func agentState(_ s: LiveSession, now: Date, working: (LiveSession) -> Bool = { $0.isBusy }) -> OverviewInput.AgentState {
        if s.isWaiting { return .needsYou }
        if working(s) { return .working }
        return now.timeIntervalSince(s.since) < recentIdle ? .finished : .idle
    }

    /// Agents (sessions, not workspaces) per state.
    struct AgentCounts: Equatable {
        var needsYou = 0, working = 0, finished = 0, idle = 0
    }

    static func agentCounts(_ sessions: [LiveSession], now: Date, working: (LiveSession) -> Bool = { $0.isBusy }) -> AgentCounts {
        var c = AgentCounts()
        for s in sessions {
            switch agentState(s, now: now, working: working) {
            case .needsYou: c.needsYou += 1
            case .working: c.working += 1
            case .finished: c.finished += 1
            case .idle: c.idle += 1
            }
        }
        return c
    }
}

/// The Overview's plan limits strip: one row per account, each with its tightest limit.
enum PlanStrip {
    /// The limit most at risk: one on course to run out (or used up) before one that isn't, then the highest share
    /// used. Ties keep the provider's own order, so "5-hour" comes before "Weekly". Only limits that reset on a window
    /// (5-hour, Weekly…) count, since they are what "how much plan is left" means; one with no window (Claude's extra
    /// usage) headlines only when the provider reports nothing else.
    static func tightest(_ limits: [RateLimit], now: Date = Date()) -> RateLimit? {
        let windowed = limits.filter(isWindowed)
        var best: (limit: RateLimit, risk: Bool)?
        for l in windowed.isEmpty ? limits : windowed {
            let risk = atRisk(l.pace(now: now))
            guard let b = best else { best = (l, risk); continue }
            if (risk && !b.risk) || (risk == b.risk && l.usedPercent > b.limit.usedPercent) { best = (l, risk) }
        }
        return best?.limit
    }

    /// A limit that resets: it has a window length or a reset time.
    static func isWindowed(_ l: RateLimit) -> Bool { l.window != nil || l.resetsAt != nil }

    static func atRisk(_ pace: RateLimit.Pace?) -> Bool {
        switch pace {
        case .runsOut?, .usedUp?: return true
        default: return false
        }
    }

    /// A limit's name when its own is too long for the strip: its window's name, the way every tool names its rows
    /// ("Gemini Argon · Weekly" → "Weekly"), or else the part after its group's name, or else its own name.
    static func shortLabel(_ l: RateLimit) -> String {
        if let window = l.window { return RateLimit.name(window: window) }
        if let last = l.label.components(separatedBy: " · ").last, !last.isEmpty { return last }
        return l.label
    }

    /// The strip keeps a row to one line unless its limit is on course to run out (or used up): only then does it
    /// carry the pace caption the full row has.
    static func showsCaption(_ pace: RateLimit.Pace?) -> Bool { atRisk(pace) }

    /// What VoiceOver reads for a row: "Claude, 5-hour limit, 55 percent used, resets in 2h 11m".
    static func spoken(provider: String, limit: RateLimit, now: Date = Date()) -> String {
        var parts = [provider, "\(limit.label) limit", "\(Int(max(0, limit.usedPercent).rounded())) percent used"]
        if let r = limit.resetsAt { parts.append(Fmt.resets(r, now: now)) }
        if let pace = limit.pace(now: now), showsCaption(pace) { parts.append(LimitBar.text(pace)) }
        return parts.joined(separator: ", ")
    }
}
