import SwiftUI
import AppKit

// MARK: - Workspaces, grouped by state

/// Overview's workspaces in groups that say their state in words: Needs you, Working, Just finished (each workspace a
/// card of its own, so two working at once look like the equals they are), then Idle (one card of compact rows). With a
/// filter, or with Settings' "Active workspaces as cards" off, every workspace is a compact row in one list, in the same
/// order. Every permission prompt is on screen once: in its workspace's card, or else listed at the top.
struct OverviewWorkspaces: View {
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let query: String
    var clearQuery: () -> Void = {}
    /// Settings → Overview in the panel → "Active workspaces as cards" (`showNow`).
    let showsActive: Bool

    var body: some View {
        let groups = store.workspaceGroups
        let filtering = !query.isEmpty
        let full = showsActive && !filtering
        let active = full ? groups.filter(\.group.isActive) : []
        let rows = full ? groups.first { $0.group == .idle }?.workspaces ?? []
                        : groups.flatMap(\.workspaces).filter { $0.matches(query) }
        let prompted = Set(store.permissionRequests.map(\.sessionId))
        let inCards = Set(active.flatMap(\.workspaces).flatMap { OverviewRules.shownSessions($0, prompted: prompted) }.map(\.id))
        let chips = filtering ? [] : AgentChips.items(store.otherAgents, sessions: store.sessions)
        VStack(spacing: UI.sectionGap) {
            PermissionPromptList(requests: store.permissionRequests.filter { !inCards.contains($0.sessionId) })
            ForEach(active) { g in
                VStack(alignment: .leading, spacing: UI.labelGap) {
                    SectionHeader(title: g.group.title, count: g.workspaces.count)
                    VStack(spacing: UI.gap) {
                        ForEach(g.workspaces) { ActiveWorkspaceCard(workspace: $0).transition(.opacity) }
                    }
                }
                .transition(.opacity)
            }
            if !rows.isEmpty || filtering || active.isEmpty {
                WorkspaceList(title: full && !rows.isEmpty ? OverviewRules.Group.idle.title : "Workspaces", workspaces: rows,
                              query: query, clearQuery: clearQuery, chips: chips)
            } else if !chips.isEmpty {
                // No idle card to hold them: under the groups, on the labels' edge.
                AgentChips(items: chips)
                    .padding(.horizontal, UI.cardPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // A workspace moving between groups fades across. Keyed on which workspace is in which group, so the clock
        // ticking inside the cards never animates anything.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2),
                   value: groups.flatMap { g in g.workspaces.map { "\(g.group.rawValue):\($0.root)" } })
    }
}

/// An active workspace (needing you, working or just finished) as a card of its own: its row (tile, name, dev servers or
/// folder) that opens the Dashbar window, up to three sessions with their subagents and prompts, and its actions in one
/// slim row. No status pill: the group's label and the session lines say the state.
struct ActiveWorkspaceCard: View {
    @EnvironmentObject var store: Store
    @Environment(\.openWorkspace) private var openWorkspace
    let workspace: Workspace

    var body: some View {
        let shown = OverviewRules.shownSessions(workspace, prompted: Set(store.permissionRequests.map(\.sessionId)))
        let more = workspace.sessions.count - shown.count
        VStack(alignment: .leading, spacing: 0) {
            Button { openWorkspace?(workspace.root) } label: { header }
                .buttonStyle(PressStyle())
                .help("Show \(workspace.name) in the Dashbar window")
                .accessibilityHint("Shows it in the Dashbar window")
            ForEach(shown) { SessionBlock(session: $0, titleLines: 2) }
            if more > 0 { moreLine(more) }
            // Labelled, and without the window button: the header does that. With one session, its line names the app
            // it runs in and opens it, so the host button would only repeat it.
            QuickActions(workspace: workspace, showDetails: false, labelled: true, hostTile: workspace.sessions.count > 1)
                .padding(.top, UI.cardStack)
        }
        // The header row carries its own `UI.Row.vertical` above its content (room for its hover fill), and its name over
        // its caption stands about 4 pt taller than the tile, which centres 2 pt down. The card takes both back at the
        // top, so the tile sits `cardPadding` from the top edge, as it does from the left and the actions from the bottom.
        .padding(.horizontal, UI.cardPadding)
        .padding(.top, UI.cardPadding - UI.Row.vertical - UI.Space.xxs)
        .padding(.bottom, UI.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        ListRow(title: workspace.name, titleTruncation: .middle) {
            // No status dot: the group's label already says it.
            Monogram(name: workspace.name, root: workspace.root, active: false, size: UI.Row.leading)
        } caption: {
            Text(subtitle)
                .help(workspace.memory > 0 ? "Its dev servers and the memory they use. The Dashbar window shows the whole workspace's." : "")
        } trailing: {
            // Not a chevron: a row's chevron opens it in place, this opens the Dashbar window (the header's glyph for it).
            Image(systemName: "arrow.up.forward")
                .font(.system(size: UI.Size.micro, weight: .semibold))
                .frame(width: UI.Row.chevron)
                .accessibilityHidden(true)
        }
    }

    /// "node :3000 · 412 MB", or its folder when it runs no dev server.
    private var subtitle: String {
        var parts = workspace.servers.prefix(2).map { l -> String in
            let name = l.hint.split(separator: " ").first.map(String.init) ?? l.command
            return "\(name) :" + String(l.port)
        }
        // Straight after the server's name, so it reads as that server's memory (the tooltip says so too).
        if workspace.memory > 0 { parts.append(Fmt.bytes(workspace.memory)) }
        return parts.isEmpty ? Fmt.tilde(workspace.root) : parts.joined(separator: " · ")
    }

    /// "2 more agents ↗": the rest are on the workspace's page in the Dashbar window.
    private func moreLine(_ n: Int) -> some View {
        MoreAgentsLine(count: n) { openWorkspace?(workspace.root) }
    }
}

/// The line under an active workspace's sessions when it has more than the card lists. Starts where their titles do.
private struct MoreAgentsLine: View {
    let count: Int
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: open) {
            HStack(spacing: UI.Space.xs) {
                Text(SessionLine.moreAgents(count)).font(.system(size: UI.Size.caption, weight: .medium))
                Image(systemName: "arrow.up.forward").font(.system(size: UI.Size.micro, weight: .semibold))
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(hover ? AnyShapeStyle(.primary) : AnyShapeStyle(UI.textSecondary))
            .padding(.leading, UI.Row.textInset)
            .padding(.vertical, UI.Row.vertical)
            .background(RoundedRectangle(cornerRadius: UI.innerRadius, style: .continuous)
                .fill(Color.primary.opacity(hover ? UI.rowHover : 0))
                .padding(.horizontal, -UI.Row.bleed))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help("Show every agent in the Dashbar window")
        .accessibilityLabel(SessionLine.moreAgents(count))
        .accessibilityHint("Shows them in the Dashbar window")
    }
}

struct StatusPill: View {
    let workspace: Workspace
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let waiting = workspace.sessions.first(where: \.isWaiting)
            let busy = workspace.sessions.first(where: \.isBusy)
            let s = waiting ?? busy ?? workspace.sessions.first
            HStack(spacing: 5) {
                StatusDot(active: waiting == nil && busy != nil, waiting: waiting != nil, size: 6)
                Text(waiting.map(\.waitingLabel) ?? (busy != nil ? "Working" : "Idle"))
                    .foregroundStyle(waiting != nil ? AnyShapeStyle(UI.textAttention) : AnyShapeStyle(.primary))
                if let s { Text(Fmt.ago(s.since, now: ctx.date)).foregroundStyle(UI.textSecondary) }
            }
            .font(.system(size: UI.Size.caption, weight: .medium).monospacedDigit())
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(waiting != nil ? UI.attention.opacity(0.14)
                                       : (busy != nil ? UI.working : Color.primary).opacity(busy != nil ? 0.12 : 0.06)))
            .accessibilityElement(children: .combine)   // "Working, 4m" as one, not a bare time
        }
    }
}

// MARK: - Widgets: context, last 5 hours, today

struct WidgetRow: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let days = store.claude.last14
        let recent = days.suffix(7).reduce(0) { $0 + $1.tokens }
        let before = days.prefix(7).reduce(0) { $0 + $1.tokens }
        HStack(spacing: UI.gap) {
            // Claude Code's usage only: the title says so, as the plan limits card's "Claude · Max 5x" does.
            Widget(title: "Claude · today") {
                BigNumber(Fmt.tokens(store.claude.today.total), unit: "tokens")
                Spacer(minLength: 4)
                DayBars(points: Array(days.suffix(7)), tint: UI.claudeFill)
                Spacer(minLength: 4)
                Footnote(Self.sessionsText(store.claude.sessionsToday))
                    .help(Self.messagesHelp(store.claude.today.messages))
            }
            Widget(title: "Claude · last 7 days") {
                BigNumber(Fmt.tokens(recent), unit: "tokens")
                Spacer(minLength: 4)
                WeekCompare(this: recent, last: before)
                Spacer(minLength: 4)
                Footnote(Self.changeText(this: recent, last: before))
            }
        }
    }

    static func sessionsText(_ n: Int) -> String { n == 1 ? "1 session today" : "\(n) sessions today" }

    /// The message count counts each of Claude's replies and tool steps, not what you typed, so it lives in the tooltip.
    static func messagesHelp(_ n: Int) -> String {
        "Claude Code tokens since midnight. Claude sent \(n.formatted()) \(n == 1 ? "message" : "messages") today, "
            + "counting each step of its tool use."
    }

    /// Direction in words, so the change never rests on colour. The span is a rolling 7 days, not a calendar week.
    static func changeText(this: Int, last: Int) -> String {
        guard last > 0 else { return "No usage the 7 days before" }
        let pct = Int((Double(this - last) / Double(last) * 100).rounded())
        if pct == 0 { return "Same as the 7 days before" }
        return "\(pct > 0 ? "Up" : "Down") \(abs(pct))% on the 7 days before"
    }
}

struct WeekCompare: View {
    let this: Int
    let last: Int

    var body: some View {
        let maxV = Double(max(this, last, 1))
        VStack(alignment: .leading, spacing: 5) {
            bar("Last 7", value: this, maxV: maxV, fill: UI.claudeFill)
            bar("Prior 7", value: last, maxV: maxV, fill: UI.dataPast)
        }
        .accessibilityElement()
        .accessibilityLabel("Last 7 days \(Fmt.tokens(this)) tokens, the 7 days before \(Fmt.tokens(last))")
    }

    private func bar(_ label: String, value: Int, maxV: Double, fill: Color) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: UI.Size.micro)).foregroundStyle(UI.textSecondary).fixedSize()
                .frame(minWidth: 34, alignment: .leading)
            GeometryReader { g in
                // Nothing drawn for nothing used; a tiny week still shows as a sliver.
                Capsule().fill(fill).frame(width: Meter.width(Double(value) / maxV, in: g.size.width, minimum: 3))
            }
            .frame(height: 5)
            // Sized to its text, so "12.4B" or "1.20T" never truncates; the bar takes what is left.
            Text(Fmt.tokens(value)).font(.system(size: UI.Size.micro).monospacedDigit()).foregroundStyle(UI.textSecondary)
                .fixedSize().frame(minWidth: 34, alignment: .trailing)
        }
    }
}

struct Widget<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "asterisk").font(.system(size: UI.Size.micro, weight: .bold)).foregroundStyle(UI.claude)
                    .accessibilityHidden(true)
                Text(title).font(.system(size: UI.Size.caption, weight: .medium)).foregroundStyle(UI.textSecondary)
            }
            .padding(.bottom, 8)
            content
        }
        .padding(UI.cardPadding)
        .frame(maxWidth: .infinity, minHeight: 130, maxHeight: 130, alignment: .topLeading)
        .surface()
    }
}

/// A tool's tokens for each day, today last and in the tool's colour (earlier days neutral), each bar over its
/// weekday's initial in the user's language. Bars keep a bar's width however wide the widget is, unless `stretch`
/// shares the width out between them (the Usage tab's cards).
struct DayBars: View {
    let points: [DayPoint]
    let tint: Color
    var height: CGFloat = 20
    var stretch = false
    /// What VoiceOver calls the chart.
    var label = "Claude tokens by day, last 7 days"

    var body: some View {
        let maxV = Double(points.map(\.tokens).max() ?? 0)
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(points) { p in
                VStack(spacing: 2) {
                    ZStack(alignment: .bottom) {
                        // A hairline baseline, so a day with nothing still has its place.
                        Capsule().fill(Color.primary.opacity(0.12)).frame(height: 1)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(p.isToday ? tint : UI.dataPast)
                            .frame(height: maxV > 0 ? Meter.width(Double(p.tokens) / maxV, in: height, minimum: 2) : 0)
                    }
                    .frame(width: stretch ? nil : 10, height: height, alignment: .bottom)
                    .frame(maxWidth: stretch ? 22 : nil)
                    Text(Self.initial(p.date)).font(.system(size: UI.Size.micro, weight: p.isToday ? .semibold : .regular))
                        .foregroundStyle(p.isToday ? AnyShapeStyle(.primary) : AnyShapeStyle(UI.textSecondary))
                        .fixedSize()
                }
                .frame(minWidth: 12, maxWidth: stretch ? .infinity : nil)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(points.map { "\($0.isToday ? "today" : Self.dayName($0.date)) \(Fmt.tokens($0.tokens))" }.joined(separator: ", "))
    }

    /// The weekday's narrow form in the user's language: "M", "T"… in English, "L", "M"… in French.
    static func initial(_ date: Date, locale: Locale = .current) -> String {
        date.formatted(Date.FormatStyle(locale: locale).weekday(.narrow))
    }

    static func dayName(_ date: Date) -> String { date.formatted(.dateTime.weekday(.wide)) }
}

/// A widget's figure, with its unit small and secondary beside it, as the Clean-up tile sets "GB".
struct BigNumber: View {
    let text: String
    var unit: String? = nil
    init(_ text: String, unit: String? = nil) { self.text = text; self.unit = unit }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(text).font(.system(size: UI.Size.numeral, weight: .semibold, design: .rounded).monospacedDigit()).lineLimit(1)
            if let unit {
                Text(unit).font(.system(size: UI.Size.caption, weight: .semibold)).foregroundStyle(UI.textSecondary).fixedSize()
            }
        }
    }
}

struct Footnote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: UI.Size.caption).monospacedDigit()).foregroundStyle(UI.textSecondary).lineLimit(1).truncationMode(.tail)
    }
}
