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

    /// The workspaces in their groups, in `Group` order, leaving out empty groups. Needs you and Working keep the input
    /// order, so a workspace doesn't jump about between refreshes. Just finished and Idle follow their "finished" and
    /// "idle for" column: the most recently idle first, so the times grow down the page from Just finished into Idle.
    /// That order holds between refreshes (every idle time grows alike); ties go by folder, and a workspace with only
    /// dev servers (no idle time) comes last.
    static func groups(_ workspaces: [Workspace], now: Date,
                       working: (Workspace) -> Bool = { $0.isBusy }) -> [GroupedWorkspaces] {
        var buckets: [Group: [Workspace]] = [:]
        for w in workspaces { buckets[group(of: w, now: now, working: working), default: []].append(w) }
        return Group.allCases.compactMap { g in
            buckets[g].map { GroupedWorkspaces(group: g, workspaces: g == .justFinished || g == .idle ? byIdleTime($0) : $0) }
        }
    }

    /// Most recently idle first; equal times by folder, so the order never depends on the input's.
    static func byIdleTime(_ workspaces: [Workspace]) -> [Workspace] {
        workspaces.sorted { a, b in
            let la = latest(a), lb = latest(b)
            return la != lb ? la > lb : a.root < b.root
        }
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

// MARK: - The Instrument table

extension OverviewRules {
    /// A waiting prompt as the table places it: a permission prompt Dashbar can answer, or a session waiting for an
    /// answer in its own app (a question, or a permission prompt without the hook).
    struct TablePrompt: Equatable {
        var id: String
        /// The workspace it belongs under (`Fmt.root(fromCwd:)` of its session).
        var root: String
        var asked: Date
        var answerable: Bool
    }

    /// One workspace row: its place in the table (01, 02…) and the prompts that sit under it, oldest first.
    struct TableRow: Identifiable {
        var workspace: Workspace
        var number: Int
        var prompts: [TablePrompt]
        var id: String { workspace.root }
    }

    /// A group under its heading. `count` is agents (sessions), as the readout's "Idle agents" cell counts them; a
    /// workspace with only dev servers has no agent and adds nothing. `hidden` rows sit behind the Idle fold; `foldShown` says there is a fold row at all (folded or opened).
    struct TableGroup: Identifiable {
        var group: Group
        var rows: [TableRow]
        var count: Int
        var hidden = 0
        var foldShown = false
        var id: Group { group }
    }

    struct Table {
        var groups: [TableGroup]
        /// Keyboard stops in page order: each row, then its prompts; the Idle fold row last.
        var stops: [PromptFocus.Stop]
        /// Rows the filter kept, and every row there is ("2 of 10").
        var matched: Int
        var total: Int
    }

    /// The Idle fold row's keyboard stop.
    static let foldStop = "fold:idle"

    /// The column note on a group heading.
    static func column(_ g: Group) -> String {
        switch g {
        case .needsYou: return "waiting"
        case .working: return "running for"
        case .justFinished: return "finished"
        case .idle: return "idle for"
        }
    }

    /// Lays the table out. Prompts go under their workspace's row; a prompt whose workspace has no row (its session file
    /// isn't read) gets a row of its own under Needs you, so every prompt is on screen. While filtering, rows that don't
    /// match leave, but a row with a prompt never does. Rows are numbered in page order; hidden Idle rows keep the
    /// numbers they'd have.
    static func table(_ groups: [GroupedWorkspaces], prompts: [TablePrompt], query: String = "", idleOpened: Bool = false,
                      working: (LiveSession) -> Bool = { $0.isBusy }) -> Table {
        let filtering = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let byRoot = Dictionary(grouping: prompts.sorted { ($0.asked, $0.id) < ($1.asked, $1.id) }, by: \.root)
        let known = Set(groups.flatMap { $0.workspaces.map(\.root) })
        var groups = groups
        // Prompts with no row: a row each, under Needs you.
        let orphans = byRoot.keys.filter { !known.contains($0) }.sorted { (byRoot[$0]?.first?.asked ?? .distantPast) < (byRoot[$1]?.first?.asked ?? .distantPast) }
        if !orphans.isEmpty {
            let extra = orphans.map { Workspace(root: $0) }
            if let i = groups.firstIndex(where: { $0.group == .needsYou }) { groups[i].workspaces += extra }
            else { groups.insert(GroupedWorkspaces(group: .needsYou, workspaces: extra), at: 0) }
        }
        let total = groups.reduce(0) { $0 + $1.workspaces.count }
        var out: [TableGroup] = []
        var stops: [PromptFocus.Stop] = []
        var number = 0, matched = 0
        for g in groups {
            let kept = g.workspaces.filter { !filtering || $0.matches(query) || byRoot[$0.root] != nil }
            guard !kept.isEmpty else { continue }
            matched += kept.count
            var rows: [TableRow] = []
            for w in kept {
                number += 1
                rows.append(TableRow(workspace: w, number: number, prompts: byRoot[w.root] ?? []))
            }
            var tg = TableGroup(group: g.group, rows: rows, count: kept.reduce(0) { $0 + groupCount($1, g.group, working: working) })
            if g.group == .idle {
                // Never fold away a prompt (one whose session isn't read can land under an idle workspace).
                let prompted = rows.contains { !$0.prompts.isEmpty }
                let fold = idleFold(count: rows.count, opened: idleOpened, filtering: filtering || prompted)
                tg.hidden = fold.hidden
                tg.foldShown = !filtering && !prompted && rows.count >= idleFoldAt
            }
            for r in tg.rows.prefix(tg.rows.count - tg.hidden) {
                stops.append(.row(r.id))
                stops += r.prompts.map { .prompt($0.id) }
            }
            if tg.foldShown { stops.append(.row(foldStop)) }
            out.append(tg)
        }
        return Table(groups: out, stops: stops, matched: matched, total: total)
    }

    /// What a row adds to its group's count, so the heading counts what the readout counts (agents): under Needs you
    /// the agents waiting, under Working those working (an idle agent beside them isn't), elsewhere every agent. Under
    /// Needs you and Working a row with none of those (a prompt whose session isn't read, subagents running for an
    /// agent that waits on them) still counts once, as the agent it is; under Just finished and Idle a workspace with
    /// only dev servers has no agent, so it adds nothing and "Idle 3" agrees with the readout's "Idle agents 3".
    static func groupCount(_ w: Workspace, _ g: Group, working: (LiveSession) -> Bool = { $0.isBusy }) -> Int {
        switch g {
        case .needsYou: return max(1, w.sessions.filter(\.isWaiting).count)
        case .working: return max(1, w.sessions.filter { !$0.isWaiting && working($0) }.count)
        case .justFinished, .idle: return w.sessions.count
        }
    }

    /// "2 of 10" in the footer while filtering.
    static func filterCount(matched: Int, total: Int) -> String { "\(matched) of \(total)" }

    /// A model's family as a row names it: "claude-opus-4-5" → "Opus". Nil for a model it doesn't know.
    static func modelFamily(_ model: String?) -> String? {
        guard let m = model?.lowercased() else { return nil }
        for (key, name) in [("opus", "Opus"), ("sonnet", "Sonnet"), ("haiku", "Haiku")] where m.contains(key) { return name }
        return nil
    }

    /// What a row says the agent is: the Claude model's family ("Opus"), or another tool's short name ("Codex").
    static func agentModel(_ agent: SessionAgent, model: String?) -> String? {
        switch agent {
        case .claude: return modelFamily(model)
        case .codex: return "Codex"
        case .opencode: return "OpenCode"
        case .copilot: return "Copilot"
        case .geminiCLI: return "Gemini CLI"
        case .antigravityCLI, .antigravity: return "Antigravity"
        }
    }

    /// "Claude · Opus", "Codex": who asks, on a prompt's owner line and the readout's Agent cell.
    static func agentLabel(_ agent: SessionAgent, model: String?) -> String {
        guard agent == .claude, let family = modelFamily(model) else { return agent.name }
        return "\(agent.name) · \(family)"
    }

    /// A two-line row's caption: the lead session's title, "+3 subagents" running (green, kept whole), then the tail
    /// (kept whole): the account, the model, the context used ("34% context", so it isn't read as plan used), how many
    /// agents when there are more than one, and the app it runs in when there is no model or context to show.
    static func caption(title: String, subagentsRunning: Int, account: String?, model: String?, context: Int?, agents: Int,
                        host: String?) -> (text: String, plus: String?, tail: String?) {
        var tail: [String] = []
        // A session with no title of its own is named after its tool ("Copilot"): don't say it twice.
        let model = model == title ? nil : model
        if let account { tail.append(account) }
        if let model { tail.append(model) }
        if let context { tail.append("\(context)% context") }
        if agents > 1 { tail.append("\(agents) agents") }
        if model == nil, context == nil, let host, host != title { tail.append(host) }
        let plus = subagentsRunning > 0 ? "+\(subagentsRunning) \(subagentsRunning == 1 ? "subagent" : "subagents")" : nil
        return (title, plus, tail.isEmpty ? nil : "· " + tail.joined(separator: " · "))
    }

    /// The time on a row's right: how long it has waited ("35s"), run ("4:09"), been finished or idle ("1h 35m"); "—"
    /// for a workspace with only dev servers.
    static func rowValue(_ g: Group, since: Date?, now: Date) -> String {
        guard let since else { return "—" }
        let s = now.timeIntervalSince(since)
        return g == .working ? Words.clock(s) : Fmt.span(Int(s))
    }

    /// The footer's key hints on Overview: what Return and Delete do depends on where the keyboard is.
    static func keyHints(target: PromptFocus.Prompt?, cursorOnRow: Bool) -> [(key: String, word: String)] {
        if let target, !cursorOnRow {
            if target.answerable { return [("⏎", "allow once"), ("⌫", "deny"), ("↑↓", "select"), ("⌘K", "filter")] }
            return [("⌘O", "open session"), ("↑↓", "select"), ("⌘K", "filter")]
        }
        return [("↑↓", "select"), ("⏎", "open"), ("1–5", "tabs"), ("⌘K", "filter")]
    }

    /// A warning split for one line under the readout: its first sentence, and the rest behind "Details".
    static func warningParts(_ text: String) -> (lead: String, rest: String?) {
        guard let r = text.range(of: ". ") else { return (text, nil) }
        let rest = text[r.upperBound...].trimmingCharacters(in: .whitespaces)
        return (String(text[..<r.lowerBound]) + ".", rest.isEmpty ? nil : rest)
    }

    /// Why Claude's limits are an earlier reading, for "As of 14:02 · Claude is rate limiting the check".
    static func staleReason(rateLimited: Bool) -> String {
        rateLimited ? "Claude asked Dashbar to wait before checking again" : "the last check failed (no connection, or a problem at Anthropic)"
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
