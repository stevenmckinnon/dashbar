import SwiftUI
import AppKit

private typealias T = UI.Instrument

// MARK: - Overview: keyboard state

/// Overview's keyboard and open state, kept by the panel so the footer's hints can follow the ring: which prompt is
/// ringed and where the keyboard is (`PromptFocus`), which rows are open, and whether Idle's fold is open.
@MainActor final class OverviewKeys: ObservableObject {
    @Published var focus = PromptFocus(now: Date())
    @Published var opened: Set<String> = []
    @Published var idleOpened = false

    /// The footer's hints for where the keyboard is now.
    var hints: [KeyHint] {
        let onRow: Bool = { if case .row? = focus.cursor { return true }; return false }()
        return OverviewRules.keyHints(target: focus.target, cursorOnRow: onRow).map { KeyHint(key: $0.key, word: $0.word) }
    }

    func toggle(_ root: String) {
        if opened.contains(root) { opened.remove(root) } else { opened.insert(root) }
    }
}

// MARK: - Overview: what waits for you

/// Something waiting for you on Overview: a permission prompt Dashbar can answer, or a session waiting for an answer in
/// its own app (a question, or a permission prompt without the hook).
enum OverviewPrompt: Identifiable {
    case permission(PermissionRequest, LiveSession?)
    case waiting(LiveSession)

    var id: String {
        switch self {
        case .permission(let r, _): return r.id
        case .waiting(let s): return "q:" + s.id
        }
    }
    var session: LiveSession? {
        switch self {
        case .permission(_, let s): return s
        case .waiting(let s): return s
        }
    }
    var root: String {
        switch self {
        case .permission(let r, let s): return s?.root ?? (r.cwd.isEmpty ? homeDir.path : Fmt.root(fromCwd: r.cwd))
        case .waiting(let s): return s.root
        }
    }
    var asked: Date {
        switch self {
        case .permission(let r, _): return r.created
        case .waiting(let s): return s.since
        }
    }
    var request: PermissionRequest? { if case .permission(let r, _) = self { return r }; return nil }
    var agent: SessionAgent { session?.agent ?? .claude }
    /// Its command shown cut short until expanded (`PromptFocus.clamps`).
    var clamped: Bool { request?.shownDetail.map(PromptFocus.clamps) ?? false }

    var focusPrompt: PromptFocus.Prompt { PromptFocus.Prompt(id: id, asked: asked, answerable: request != nil, clamped: clamped) }
    var tablePrompt: OverviewRules.TablePrompt { .init(id: id, root: root, asked: asked, answerable: request != nil) }
}

/// The store's sessions, prompts and limits as the readout's plain input (`OverviewInput`).
@MainActor enum OverviewInputs {
    /// Every prompt, oldest first: permission prompts, then sessions waiting without one.
    static func prompts(_ store: Store) -> [OverviewPrompt] {
        let byID = Dictionary(store.sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out = store.permissionRequests.map { OverviewPrompt.permission($0, byID[$0.sessionId]) }
        let asked = Set(store.permissionRequests.map(\.sessionId))
        out += store.sessions.filter { $0.isWaiting && !asked.contains($0.id) }.map { .waiting($0) }
        return out.sorted { ($0.asked, $0.id) < ($1.asked, $1.id) }
    }

    /// The store's rule for working: its agent busy, or its subagents running.
    static func working(_ store: Store) -> (LiveSession) -> Bool {
        { s in s.isBusy || !store.subagents(for: s).running.isEmpty }
    }

    static func contextPercent(_ c: ContextInfo?) -> Int? { c.map { Int(($0.fraction * 100).rounded()) } }

    static func tool(_ a: SessionAgent) -> InstrumentTool {
        switch a {
        case .claude: return .claude
        case .codex: return .codex
        case .opencode: return .opencode
        case .copilot: return .copilot
        case .geminiCLI, .antigravityCLI, .antigravity: return .google
        }
    }

    static func input(_ store: Store, now: Date) -> OverviewInput {
        let working = working(store)
        let name = { (root: String) in URL(fileURLWithPath: root).lastPathComponent }
        let ports = Dictionary(store.workspaces.map { ($0.root, $0.ports.first) }, uniquingKeysWith: { a, _ in a })
        var i = OverviewInput()
        i.agents = store.sessions.map { s in
            .init(id: s.id, workspace: name(s.root), state: OverviewRules.agentState(s, now: now, working: working), since: s.since)
        }
        i.asks = prompts(store).map { p in
            let s = p.session
            let model = s.flatMap { store.contexts[$0.id]?.model }
            let kind: OverviewInput.Ask.Kind
            switch p {
            case .permission(let r, _): kind = .permission(action: r.action)
            case .waiting(let s): kind = s.waitingFor == "permission prompt" ? .needsPermission : .question
            }
            return .init(id: p.id, sessionID: s?.id ?? p.request?.sessionId ?? p.id, workspace: name(p.root), kind: kind,
                         agent: OverviewRules.agentLabel(p.agent, model: model), tool: tool(p.agent).rawValue,
                         asked: p.asked, expires: p.request?.expires,
                         context: contextPercent(s.flatMap { store.contexts[$0.id] }), port: ports[p.root] ?? nil)
        }
        i.subagentsRunning = store.sessions.reduce(0) { $0 + store.subagents(for: $1).running.count }
        i.servers = Set(store.devListeners.map(\.pid)).count
        i.limits = OverviewLimitRow.rows(store).compactMap { row in
            guard let l = row.limit else { return nil }
            return .init(tool: row.toolName, window: PlanStrip.shortLabel(l), usedPercent: l.usedPercent,
                         verdict: row.runway(store, now: now)?.verdict, resetsAt: l.resetsAt)
        }
        i.tokensToday = store.claude.today.total + store.codex.today.total + store.google.today.total
            + store.opencode.today.total + store.copilot.summary.today.total
        i.paused = store.paused
        i.lastReading = store.lastUpdated
        return i
    }
}

// MARK: - Overview: the readout

/// Overview's fixed top: the readout (`ReadoutRules.overview`), a red line under it while a log can't be read, and the
/// hairline that holds under it while the table scrolls. Ticks every tenth of a second while a prompt's countdown runs
/// (every second under Reduce Motion, without the tenths), every second otherwise.
struct OverviewReadoutArea: View {
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let counting = !store.paused && !store.permissionRequests.isEmpty
        VStack(alignment: .leading, spacing: 0) {
            TimelineView(.periodic(from: .now, by: counting && !reduceMotion ? 0.1 : 1)) { ctx in
                InstrumentReadout(readout: readout(ctx.date))
            }
            if let warning = store.formatWarning { WarningLine(text: warning) }
            Hairline()
        }
    }

    private func readout(_ now: Date) -> Readout {
        var r = ReadoutRules.overview(OverviewInputs.input(store, now: now), now: now)
        if reduceMotion { r.figure.tenths = nil }
        return r
    }
}

/// A `Readout` drawn as a `ReadoutView`.
struct InstrumentReadout: View {
    let readout: Readout

    var body: some View {
        let s = readout.sentence
        // "billing-api wants" / "to run a command.": the name gives way, the verb never does.
        let split = !s.line1.hasSuffix(".") && !s.line2.isEmpty ? s.line1.range(of: " ", options: .backwards) : nil
        let first = split.map { String(s.line1[..<$0.lowerBound]) } ?? s.line1
        let keep = split.map { String(s.line1[$0.lowerBound...]) }
        let second = s.line2.isEmpty ? nil : s.line2
        if case let .countdown(waited, total, endLabel)? = readout.band {
            ReadoutView(first: first, second: second, firstKeep: keep, figure: figure, tone: tone, cells: cells) {
                CountdownRuler(waited: waited, total: total, endLabel: endLabel)
            }
        } else {
            ReadoutView(first: first, second: second, firstKeep: keep, figure: figure, tone: tone, cells: cells)
        }
    }

    private var figure: ReadoutFigure {
        let f = readout.figure
        if let e = f.emphasis, f.caption.hasPrefix(e) {
            return ReadoutFigure(value: f.value, dim: f.tenths, unit: f.unit, caption: String(f.caption.dropFirst(e.count)), captionLead: e)
        }
        return ReadoutFigure(value: f.value, dim: f.tenths, unit: f.unit, caption: f.caption)
    }

    private var tone: ReadoutTone {
        switch readout.figure.tone {
        case .needsYou: return .needsYou
        case .working: return .working
        case .neutral, .problem: return .plain
        }
    }

    private var cells: [ReadoutCell] {
        readout.cells.map { c in
            ReadoutCell(label: c.label, value: c.value, unit: c.unit, tool: c.tool.flatMap(InstrumentTool.init(rawValue:)),
                        color: c.isLink ? T.link : nil)
        }
    }
}

/// A log or session format Dashbar can no longer read: one red line under the readout (it wraps, never truncates), its
/// first sentence, with the rest behind "Details". The Dashbar window's Overview shows it under its readout too.
struct WarningLine: View {
    let text: String
    @State private var open = false

    var body: some View {
        let parts = OverviewRules.warningParts(text)
        HStack(alignment: .firstTextBaseline, spacing: T.Step.s6) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: T.Size.l1)).foregroundStyle(T.red)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: T.Step.s2) {
                Text(parts.lead).font(T.Font.l2).foregroundStyle(T.red).fixedSize(horizontal: false, vertical: true)
                if let rest = parts.rest {
                    if open { Text(rest).font(T.Font.l2).foregroundStyle(T.text2).fixedSize(horizontal: false, vertical: true) }
                    Button(open ? "Hide details" : "Details") { open.toggle() }
                        .buttonStyle(PressStyle())
                        .font(T.Font.l2Medium).foregroundStyle(T.text2)
                        .accessibilityHint(open ? "Hides the rest of the warning" : "Shows the rest of the warning")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, T.gutter)
        .padding(.bottom, T.Step.s8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Warning: \(text)")
    }
}

// MARK: - Overview: the table

/// Overview's body under the readout: the workspaces in their state groups (Needs you, Working, Just finished, Idle) as
/// one hairline table, each waiting prompt under its workspace's row, then dev servers outside every workspace, "Also
/// running", and the plan limits as runways. ↑↓ move through rows and prompts, Return and Delete answer the ringed
/// prompt (`PromptFocus`), ⌘O opens its session; none of them while the filter field has the keyboard.
struct OverviewTab: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject var keys: OverviewKeys
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let query: String
    var clearQuery: () -> Void = {}
    /// The filter field has the keyboard: the keys are the field's.
    var filterFocused = false
    var openUsage: () -> Void = {}

    private var filtering: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// "2 of 10" for the footer while filtering.
    @MainActor static func filterCount(_ store: Store, query: String) -> String {
        let t = OverviewRules.table(store.workspaceGroups, prompts: OverviewInputs.prompts(store).map(\.tablePrompt), query: query)
        return OverviewRules.filterCount(matched: t.matched, total: t.total)
    }

    var body: some View {
        let prompts = OverviewInputs.prompts(store)
        let table = OverviewRules.table(store.workspaceGroups, prompts: prompts.map(\.tablePrompt), query: query,
                                        idleOpened: keys.idleOpened, working: OverviewInputs.working(store))
        let signature = prompts.map { "\($0.id):\($0.clamped)" }
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    VStack(alignment: .leading, spacing: 0) {
                        if table.groups.isEmpty { empty }
                        ForEach(Array(table.groups.enumerated()), id: \.element.id) { i, g in
                            group(g, rule: i > 0, prompts: prompts, now: ctx.date)
                        }
                    }
                }
                LooseServers(query: query, rule: !table.groups.isEmpty)
                alsoRunning
                if !filtering { OverviewPlanLimits(openUsage: openUsage) }
            }
            .background { shortcuts(table: table, prompts: prompts, proxy: proxy) }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2),
                   value: table.groups.flatMap { g in g.rows.map { "\(g.group.rawValue):\($0.id)" } })
        .onChange(of: signature, initial: true) { _, _ in keys.focus.update(prompts: prompts.map(\.focusPrompt), now: Date()) }
        // The panel's content has a 12 gutter and room above it; the table sits flush under the readout at 16.
        .padding(.horizontal, T.gutter - UI.gutter)
        .padding(.top, -UI.Space.m)
    }

    // MARK: Groups

    @ViewBuilder private func group(_ g: OverviewRules.TableGroup, rule: Bool, prompts: [OverviewPrompt], now: Date) -> some View {
        let tone: GroupTone = g.group == .needsYou ? .needsYou : g.group == .working ? .working : .plain
        VStack(alignment: .leading, spacing: 0) {
            GroupHeading(title: g.group.title, count: g.count, tone: tone, column: OverviewRules.column(g.group), rule: rule)
            ForEach(g.rows.prefix(g.rows.count - g.hidden)) { row in
                OverviewWorkspaceRow(keys: keys, row: row, group: g.group, now: now,
                                     compact: g.group == .idle || !settings.showNow,
                                     prompts: row.prompts.compactMap { p in prompts.first { $0.id == p.id } },
                                     severalPrompts: prompts.count > 1)
                    .id(row.id)
            }
            if g.foldShown { foldRow(hidden: g.hidden) }
        }
        .padding(.bottom, T.Group.bottom)
    }

    private func foldRow(hidden: Int) -> some View {
        InstrumentRow(title: OverviewRules.idleFoldTitle(hidden: hidden, opened: keys.idleOpened), chevron: true,
                      isOpen: keys.idleOpened, isSelected: keys.focus.cursor == .row(OverviewRules.foldStop), compact: true,
                      accessibilityText: keys.idleOpened ? "Show fewer idle workspaces" : "\(hidden) more idle workspaces") {
            toggleFold()
        }
        .id(OverviewRules.foldStop)
    }

    private func toggleFold() {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { keys.idleOpened.toggle() }
    }

    @ViewBuilder private var empty: some View {
        if filtering {
            HStack(spacing: T.Step.s8) {
                Text("No workspaces match “\(query)”").font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1)
                Spacer(minLength: 0)
                InstrumentPill(title: "Clear filter", style: .text, action: clearQuery)
            }
            .frame(minHeight: T.Row.twoLine)
        } else {
            Text("No agents or dev servers running. Start Claude Code or a dev server and it shows up here.")
                .font(T.Font.l2).foregroundStyle(T.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, T.Step.s12)
        }
    }

    /// "Also running: Cursor": agent apps Dashbar sees but doesn't read, one quiet line at the table's end.
    @ViewBuilder private var alsoRunning: some View {
        let items = filtering ? [] : AgentChips.items(store.otherAgents, sessions: store.sessions)
        if !items.isEmpty {
            Text("Also running: " + items.joined(separator: ", "))
                .font(T.Font.l2).foregroundStyle(T.text3).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, minHeight: T.Row.oneLine, alignment: .leading)
                .overlay(alignment: .top) { Hairline() }
                .padding(.bottom, T.Group.bottom)
                .help("Running on this Mac. Dashbar doesn't list their sessions by workspace.")
        }
    }

    // MARK: Keys

    /// Invisible carriers for ↑ ↓ Return Delete and ⌘O, off while the filter has the keyboard.
    private func shortcuts(table: OverviewRules.Table, prompts: [OverviewPrompt], proxy: ScrollViewProxy) -> some View {
        Group {
            Button("") { press(.up, table, prompts, proxy) }.keyboardShortcut(.upArrow, modifiers: [])
            Button("") { press(.down, table, prompts, proxy) }.keyboardShortcut(.downArrow, modifiers: [])
            Button("") { press(.returnKey, table, prompts, proxy) }.keyboardShortcut(.return, modifiers: [])
            Button("") { press(.delete, table, prompts, proxy) }.keyboardShortcut(.delete, modifiers: [])
            Button("") { openRinged(prompts) }.keyboardShortcut("o", modifiers: .command)
        }
        .disabled(filterFocused)
        .opacity(0)
        .focusable(false)
        .accessibilityHidden(true)
    }

    private func press(_ key: PromptFocus.Key, _ table: OverviewRules.Table, _ prompts: [OverviewPrompt], _ proxy: ScrollViewProxy) {
        let action = keys.focus.press(key, stops: table.stops, textFieldFocused: filterFocused, now: Date())
        OverviewActions.perform(action, store: store, keys: keys, prompts: prompts) { toggleFold() }
        if case .moved = action, let c = keys.focus.cursor {
            let id: String = { switch c { case .row(let r): return r; case .prompt(let p): return p } }()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { proxy.scrollTo(id) }
        }
    }

    private func openRinged(_ prompts: [OverviewPrompt]) {
        guard !filterFocused, let t = keys.focus.target, let p = prompts.first(where: { $0.id == t.id }) else { return }
        OverviewActions.openSession(p, store: store)
    }
}

/// What the keys and the prompt buttons do once `PromptFocus` has decided. Answers go through the store exactly as
/// before (`Store.answer`, Allow once only); nothing here answers by itself.
@MainActor enum OverviewActions {
    static func perform(_ action: PromptFocus.Action, store: Store, keys: OverviewKeys, prompts: [OverviewPrompt],
                        toggleFold: () -> Void = {}) {
        switch action {
        case .none, .moved, .expand: break
        case .openRow(let id):
            if id == OverviewRules.foldStop { toggleFold() } else { keys.toggle(id) }
        case .allow(let id):
            if let r = prompts.first(where: { $0.id == id })?.request { store.answer(r, .allow) }
        case .deny(let id):
            if let r = prompts.first(where: { $0.id == id })?.request { store.answer(r, .deny) }
        }
    }

    /// Back to the prompt's session: a permission prompt is handed back to its terminal; a waiting session's app comes
    /// forward.
    static func openSession(_ p: OverviewPrompt, store: Store) {
        switch p {
        case .permission(let r, _): store.openSession(for: r)
        case .waiting(let s): HostApp.open(s)
        }
    }
}

// MARK: - The window's widgets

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
