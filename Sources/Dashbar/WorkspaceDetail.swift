import SwiftUI
import AppKit

// MARK: - Workspace detail

/// A figure with its recent history underneath, labelled above its surface as the System tab's metrics are.
struct UsageTile: View {
    let title: String
    let value: String
    let unit: String
    let values: [Double]
    var style: Sparkbars.Style = .bars
    let caption: String
    let help: String

    var body: some View {
        VStack(alignment: .leading, spacing: UI.labelGap) {
            SectionHeader(title: title)
            VStack(alignment: .leading, spacing: UI.cardStack) {
                HStack(alignment: .lastTextBaseline, spacing: UI.Space.xs) {
                    Text(value).font(.system(size: UI.Size.numeral, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1).minimumScaleFactor(0.7)
                    if !unit.isEmpty {
                        Text(unit).font(.system(size: UI.Size.caption, weight: .semibold)).foregroundStyle(UI.textSecondary).fixedSize()
                    }
                }
                if style == .none {
                    Color.clear.frame(height: Sparkbars.defaultHeight)   // keeps a row of tiles level
                } else {
                    Sparkbars(values: Array(values.suffix(Sparkbars.count)), style: style)
                }
                Text(caption).font(.system(size: UI.Size.caption).monospacedDigit()).foregroundStyle(UI.textSecondary)
                    .lineLimit(1).minimumScaleFactor(0.85)
            }
            .padding(UI.cardPadding)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .surface()
        }
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title) \(value) \(unit), \(caption)")
    }
}

/// Recent samples, newest on the right and darkest. Bars suit bursty figures (CPU, energy) and are scaled to their own
/// peak: they show the shape of the last few minutes, the figure above gives the size. A line suits figures that drift
/// (memory): its scale spans at least 10% either side of the average, so a small drift draws as a small slope.
struct Sparkbars: View {
    enum Style { case bars, line, none }
    static let count = 24
    /// The chart's height in a tile.
    static let defaultHeight: CGFloat = 18
    let values: [Double]
    var style: Style = .bars
    var height: CGFloat = Sparkbars.defaultHeight

    var body: some View {
        switch style {
        case .bars: bars
        case .line: line
        case .none: EmptyView()
        }
    }

    private var line: some View {
        let domain = Self.lineDomain(values)
        let lo = domain.lowerBound, hi = domain.upperBound
        let flat = hi <= lo
        return GeometryReader { g in
            let step = g.size.width / CGFloat(Self.count - 1)
            let offset = CGFloat(Self.count - values.count)
            let point: (Int) -> CGPoint = { i in
                let y = flat ? 0.5 : (values[i] - lo) / (hi - lo)
                return CGPoint(x: (offset + CGFloat(i)) * step, y: 2 + (height - 4) * (1 - y))
            }
            ZStack(alignment: .topLeading) {
                Capsule().fill(UI.track).frame(height: 1).offset(y: height - 1)
                if values.count > 1 {
                    Path { p in
                        p.move(to: point(0))
                        for i in 1..<values.count { p.addLine(to: point(i)) }
                    }
                    .stroke(Color.secondary.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
                if !values.isEmpty {
                    let last = point(values.count - 1)
                    Circle().fill(UI.dataNow).frame(width: 5, height: 5).position(last)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    /// The line's vertical scale: the samples' range, widened to at least ±10% of their average, so the slope is
    /// honest about how big a change is. Empty or all-zero samples give an empty range (drawn flat).
    static func lineDomain(_ values: [Double]) -> ClosedRange<Double> {
        guard let lo = values.min(), let hi = values.max(), hi > 0 else { return 0...0 }
        let mean = values.reduce(0, +) / Double(values.count)
        return min(lo, mean * 0.9)...max(hi, mean * 1.1)
    }

    private var bars: some View {
        let peak = values.max() ?? 0
        return GeometryReader { g in
            let spacing: CGFloat = 1.5
            let w = max(1, (g.size.width - spacing * CGFloat(Self.count - 1)) / CGFloat(Self.count))
            ZStack(alignment: .bottom) {
                Capsule().fill(UI.track).frame(height: 1)
                HStack(alignment: .bottom, spacing: spacing) {
                    ForEach(0..<Self.count, id: \.self) { i in
                        let index = i - (Self.count - values.count)
                        let v = index >= 0 ? values[index] : 0
                        RoundedRectangle(cornerRadius: min(1, w / 2))
                            .fill(index == values.count - 1 ? UI.dataNow : UI.dataPast)
                            .frame(width: w, height: index >= 0 && peak > 0 ? max(2, height * v / peak) : 0)
                    }
                }
            }
            .frame(height: height, alignment: .bottom)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// What the workspace's figures are made of, busiest first: a table, since it has CPU and Memory columns, with rows on
/// the `ListRow` rhythm and type (title in `UI.Size.emphasis`, figures in caption digits, `UI.Row` spacing and hover).
struct ProcessList: View {
    let groups: [WorkspaceUsage.ProcessGroup]
    var shown = 6
    @State private var showAll = false

    /// The table's columns, shared by the heading and the rows.
    enum Column {
        static let cpu: CGFloat = 48
        static let memory: CGFloat = 64
        /// The quit button's room, kept on rows that can't be quit so the figures line up.
        static let action: CGFloat = 22
    }

    var body: some View {
        let list = showAll ? groups : Array(groups.prefix(shown))
        Card(title: "Processes", count: groups.reduce(0) { $0 + $1.count }, trailing: nil, accessory: AnyView(heading)) {
            VStack(spacing: 0) {
                ForEach(list) { ProcessRow(group: $0) }
            }
            if groups.count > shown {
                Button(showAll ? "Show fewer" : "Show \(groups.count - shown) more") { showAll.toggle() }
                    .buttonStyle(PressStyle())
                    .font(.system(size: UI.Size.caption, weight: .medium)).foregroundStyle(UI.textInfo)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// "CPU  Memory" over the figures, in the section's label row (whose right edge is the rows'), so the card holds
    /// only rows.
    private var heading: some View {
        HStack(spacing: UI.Row.trailingGap) {
            Text("CPU").frame(width: Column.cpu, alignment: .trailing)
            Text("Memory").frame(width: Column.memory, alignment: .trailing)
            Color.clear.frame(width: Column.action, height: 1)
        }
        .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
        .accessibilityHidden(true)
    }
}

/// One process group, with "Quit…" behind a confirm that names it. Offered only where `QuitPolicy` allows: the
/// user's own processes, never the system's or Dashbar's.
struct ProcessRow: View {
    @EnvironmentObject var store: Store
    let group: WorkspaceUsage.ProcessGroup
    @State private var confirm = false
    @State private var hover = false

    static func confirmTitle(_ g: WorkspaceUsage.ProcessGroup) -> String {
        g.pids.count > 1 ? "Quit \(g.pids.count) \(g.name) processes" : "Quit \(g.name)"
    }

    var body: some View {
        let quittable = group.pids.contains(where: QuitPolicy.allows)
        HStack(spacing: UI.Row.trailingGap) {
            HStack(alignment: .firstTextBaseline, spacing: UI.Space.xs + UI.Space.xxs) {
                Text(group.name).font(.system(size: UI.Size.emphasis, weight: .semibold, design: .monospaced))
                    .lineLimit(1).truncationMode(.middle)
                if group.count > 1 {
                    Text("×\(group.count)").font(.system(size: UI.Size.caption).monospacedDigit()).foregroundStyle(UI.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if confirm {
                ConfirmButton(title: Self.confirmTitle(group)) { store.quit(group); confirm = false }
                IconButton(symbol: "xmark", help: "Cancel") { confirm = false }
            } else {
                Group {
                    Text(UsageText.percent(group.cpu) + "%").frame(width: ProcessList.Column.cpu, alignment: .trailing)
                    Text(Fmt.bytes(group.memory)).frame(width: ProcessList.Column.memory, alignment: .trailing)
                        .foregroundStyle(UI.textSecondary)
                }
                .font(.system(size: UI.Size.caption).monospacedDigit())
                if quittable {
                    IconButton(symbol: "xmark.circle", help: "Quit \(group.name)…") { confirm = true }
                } else {
                    Color.clear.frame(width: ProcessList.Column.action, height: ProcessList.Column.action)
                        .touchTarget()   // keeps the columns lined up with the buttons
                }
            }
        }
        .padding(.vertical, UI.Row.vertical)
        .padding(.horizontal, UI.Row.bleed)
        .background(RoundedRectangle(cornerRadius: UI.innerRadius, style: .continuous)
            .fill(Color.primary.opacity(hover ? UI.rowHover : 0)))
        .contentShape(Rectangle())
        .padding(.horizontal, -UI.Row.bleed)
        .onHover { hover = $0 }
        .contextMenu {
            if quittable { Button("Quit \(group.name)…", role: .destructive) { confirm = true } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Quit \(group.name)") { if quittable { confirm = true } }
    }
}

// MARK: - Instrument: the window's pages

private typealias T = UI.Instrument

/// Measures the window's Instrument pages add to `UI.Instrument` (from the Spec in `dashbar-design/instrument/window.html`).
/// Kept here until the window's shell moves them into `DesignTokens.swift`; every value is a width, a height or a gap.
enum WindowPage {
    /// Between side-by-side columns (the workspace page's lower band, History's Claude | Codex).
    static let columnGap: CGFloat = T.Step.s24
    /// Column headers over the window's tables.
    static let columnHeader: CGFloat = 22
    /// The workspace page's sessions table: Agent, Tokens, Context and For.
    static let agentColumn: CGFloat = 168
    static let tokensColumn: CGFloat = 72
    static let contextColumn: CGFloat = 64
    static let forColumn: CGFloat = 64
    /// Between table columns.
    static let columnSpacing: CGFloat = T.Step.s8
    /// A session's context bar under its percentage.
    static let contextBar = CGSize(width: 24, height: 2)
    /// A subagent's state square, and its tree line's inset.
    static let subagentMark: CGFloat = 5
    /// The action row under the workspace readout.
    static let actionRow: CGFloat = 36
    static let actionGlyph: CGFloat = 12
    /// Processes: the CPU level line, CPU %, memory.
    static let levelLine: CGFloat = 48
    static let cpuColumn: CGFloat = 56
    static let memoryColumn: CGFloat = 72
    /// A small trace in a 24-tall line (the workspace's memory and energy).
    static let lineTrace = CGSize(width: 64, height: 12)
    /// History: the per-day chart, its cost trace, a date axis, a runway's drawing, a peaks strip, a share line.
    static let dayChart: CGFloat = 64
    static let costTrace: CGFloat = 22
    static let axis: CGFloat = 13
    static let historyRunway: CGFloat = 32
    static let peaks: CGFloat = 24
    static let shareLine: CGFloat = 64
    static let shareLineHeight: CGFloat = 2
    /// The range control: 22 tall, radius 6, a strong hairline.
    static let rangeHeight: CGFloat = 22
    static let rangeRadius: CGFloat = 6
    static let rangeSegment: CGFloat = 9
    /// History's day table and ranks: figure columns, the day column.
    static let figureColumn: CGFloat = 72
    static let dayColumn: CGFloat = 88
    /// A tool block's heading (glyph, name, plan).
    static let toolHeading: CGFloat = 24
    /// Between a block's 5-hour and weekly runways.
    static let runwayGap: CGFloat = T.Step.s12
}

/// A `Readout` drawn the window's way: the panel's sentence, figure and band (`ReadoutView`) at the page's own edge,
/// then cells that carry their note after the value ("52m since 13:40"), which the panel's cells have no room for.
struct WindowReadout<Band: View>: View {
    let readout: Readout
    @ViewBuilder var band: () -> Band

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ReadoutView(first: readout.sentence.line1, second: readout.sentence.line2.isEmpty ? nil : readout.sentence.line2,
                        figure: Self.figure(readout.figure), tone: Self.tone(readout.figure.tone), band: band)
                .padding(.horizontal, -T.gutter)   // the page has its own margin
            WindowReadoutCells(cells: readout.cells)
                .padding(.bottom, T.Readout.vertical)
        }
    }

    static func figure(_ f: Readout.Figure) -> ReadoutFigure {
        if let e = f.emphasis, f.caption.hasPrefix(e) {
            return ReadoutFigure(value: f.value, dim: f.tenths, unit: f.unit, caption: String(f.caption.dropFirst(e.count)), captionLead: e)
        }
        return ReadoutFigure(value: f.value, dim: f.tenths, unit: f.unit, caption: f.caption)
    }

    static func tone(_ t: Readout.Tone) -> ReadoutTone {
        switch t {
        case .needsYou: return .needsYou
        case .working: return .working
        case .neutral, .problem: return .plain
        }
    }
}

extension WindowReadout where Band == EmptyView {
    init(readout: Readout) { self.init(readout: readout) { EmptyView() } }
}

/// Four cells split by hairlines, the first 1.2 times as wide: label over value, unit and note.
struct WindowReadoutCells: View {
    let cells: [Readout.Cell]

    var body: some View {
        WeightedColumns(weights: cells.indices.map { $0 == 0 ? T.Readout.firstCellWeight : 1 }) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, cell in
                HStack(spacing: 0) {
                    if i > 0 { Hairline(axis: .vertical).padding(.trailing, T.Readout.cellInset) }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(cell.label).font(T.Font.l1).foregroundStyle(T.text3).lineLimit(1).frame(height: T.Size.l1Line)
                        Spacer(minLength: 0)
                        HStack(spacing: 0) {
                            if let tool = cell.tool.flatMap(InstrumentTool.init(rawValue:)) {
                                ToolGlyph(tool: tool, size: T.Size.cellGlyph).padding(.trailing, T.Step.s4)
                            }
                            Text(cell.value).font(T.Font.f1).foregroundStyle(cell.isLink ? T.link : T.text)
                                .lineLimit(1).layoutPriority(1)
                            if let unit = cell.unit {
                                Text(unit).font(T.Font.l2).foregroundStyle(T.text3).padding(.leading, T.Step.s2).lineLimit(1).fixedSize()
                            }
                            if let note = cell.note {
                                Text(note).font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3)
                                    .padding(.leading, T.Step.s8).lineLimit(1).truncationMode(.tail)
                            }
                        }
                        .frame(height: T.Size.f1Line)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: T.Readout.cellHeight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([cell.label, cell.value + (cell.unit.map { " " + $0 } ?? ""), cell.note.map(InstrumentSpeech.expand)]
                    .compactMap { $0 }.joined(separator: ", "))
            }
        }
    }
}

/// A table's column header: 22 tall, l1 tertiary, hairlines above and below.
struct WindowColumnHeader<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 0) { content }
            .font(T.Font.l1).foregroundStyle(T.text3).lineLimit(1)
            .frame(height: WindowPage.columnHeader)
            .overlay(alignment: .top) { Hairline() }
            .overlay(alignment: .bottom) { Hairline() }
            .accessibilityHidden(true)
    }
}

/// A text action with its glyph (the workspace page's action row): secondary, primary on hover, a hover fill; blue
/// when it opens a page in the browser; red on hover when it stops something.
struct WindowActionPill: View {
    let symbol: String
    let title: String
    var help: String? = nil
    var link = false
    var danger = false
    let action: () -> Void
    @State private var hover = false

    private var color: Color { link ? T.link : danger && hover ? T.red : hover ? T.text : T.text2 }

    var body: some View {
        Button(action: action) {
            HStack(spacing: T.Step.s6) {
                Image(systemName: symbol).font(.system(size: WindowPage.actionGlyph, weight: .medium)).accessibilityHidden(true)
                Text(title).font(T.Font.l2).lineLimit(1)
            }
            .foregroundStyle(color)
            .padding(.horizontal, T.Step.s8)
            .frame(height: T.Pill.height)
            .background(Capsule().fill(hover ? T.fillHover : Color.clear))
            .touchTarget()
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .fixedSize()
        .help(help ?? title)
        .accessibilityLabel(help ?? title)
    }
}

// MARK: Workspace page

/// One workspace on its own, in the window: the readout (its state in words from state and counts only, its working
/// time, the CPU trace of the last two minutes, uptime, CPU, memory and energy), the action row, its sessions with their
/// subagents and any waiting prompt (answered exactly as on the panel's Overview), then its dev servers, recent memory
/// and energy, its rebuildable folders and its processes.
struct WorkspaceDetailPage: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    let workspace: Workspace
    /// The page's own prompt focus: which prompt the keys answer (`PromptFocus`, as on Overview).
    @StateObject private var keys = OverviewKeys()
    @FocusState private var tableFocused: Bool

    var body: some View {
        let usage = store.workspaceUsage[workspace.root]
        let history = store.workspaceHistory[workspace.root] ?? WorkspaceHistory()
        VStack(alignment: .leading, spacing: 0) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in readout(usage, history, now: ctx.date) }
            WorkspaceActionRow(workspace: workspace)
            sessions
            lower(usage, history)
            Text("Counts its agents, its dev servers, everything they started (MCP servers too) and anything else running inside this folder.")
                .font(T.Font.l2).foregroundStyle(T.text3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, T.Step.s12)
        }
    }

    // MARK: Readout

    @ViewBuilder private func readout(_ usage: WorkspaceUsage?, _ history: WorkspaceHistory, now: Date) -> some View {
        let trace = ReadoutRules.cpuTrace(history.cpu, interval: settings.refreshSeconds)
        let r = ReadoutRules.workspace(input(usage, history, now: now), now: now)
        WindowReadout(readout: r) {
            TraceBand(values: trace.values, range: 0...max(trace.values.max() ?? 0, 0.02), startLabel: trace.startLabel,
                      accessibilityText: ReadoutRules.cpuTraceSpoken(trace.startLabel, now: usage?.cpu ?? 0))
        }
    }

    private func input(_ usage: WorkspaceUsage?, _ history: WorkspaceHistory, now: Date) -> ReadoutRules.WorkspaceInput {
        let working = OverviewInputs.working(store)
        let subagents = workspace.sessions.flatMap { store.subagents(for: $0) }
        var i = ReadoutRules.WorkspaceInput()
        i.agents = workspace.sessions.map { s in
            .init(tool: s.agent.name, state: OverviewRules.agentState(s, now: now, working: working), since: s.since)
        }
        i.subagentsRunning = subagents.running.count
        i.subagentsDone = subagents.count - subagents.running.count
        i.started = usage?.started
        i.cpu = (usage?.cpu ?? 0) * 100
        i.cpuPeak = (history.cpu.max() ?? 0) * 100
        i.memory = usage?.memory ?? 0
        i.processes = usage?.processes.reduce(0) { $0 + $1.count } ?? 0
        i.watts = usage?.watts
        i.averageWatts = history.watts.isEmpty ? nil : history.watts.reduce(0, +) / Double(history.watts.count)
        i.measuring = history.cpu.count < 2
        return i
    }

    // MARK: Sessions

    private var prompts: [OverviewPrompt] {
        let ids = Set(workspace.sessions.map(\.id))
        return OverviewInputs.prompts(store).filter { p in p.root == workspace.root || p.session.map { ids.contains($0.id) } == true }
    }

    /// The sessions table. While it has the keyboard (it takes it when a prompt waits, or on a click), ↑↓ move the ring
    /// between prompts, Return allows and Delete denies the ringed one, ⌘O opens its session: the panel's `PromptFocus`
    /// rules. Never while the sidebar's filter has the keyboard, since the keys are only this table's.
    @ViewBuilder private var sessions: some View {
        let prompts = prompts
        let signature = prompts.map { "\($0.id):\($0.clamped)" }
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            sessionTable(prompts: prompts, now: ctx.date)
        }
        // The keys go to an empty view behind the table, not the table itself: a focused container would draw a focus
        // ring round every button in it.
        .background {
            Color.clear
                .focusable()
                .focused($tableFocused)
                .focusEffectDisabled()
                .onKeyPress(keys: [.upArrow, .downArrow, .return, .delete]) { press in
                    guard !prompts.isEmpty else { return .ignored }
                    let key: PromptFocus.Key = press.key == .upArrow ? .up : press.key == .downArrow ? .down : press.key == .return ? .returnKey : .delete
                    let action = keys.focus.press(key, stops: prompts.map { .prompt($0.id) }, textFieldFocused: false, now: Date())
                    OverviewActions.perform(action, store: store, keys: keys, prompts: prompts)
                    return .handled
                }
                .onKeyPress(characters: ["o"]) { press in
                    guard press.modifiers.contains(.command), let t = keys.focus.target,
                          let p = prompts.first(where: { $0.id == t.id }) else { return .ignored }
                    OverviewActions.openSession(p, store: store)
                    return .handled
                }
                .accessibilityHidden(true)
        }
        .simultaneousGesture(TapGesture().onEnded { tableFocused = true })
        .onChange(of: signature, initial: true) { _, _ in keys.focus.update(prompts: prompts.map(\.focusPrompt), now: Date()) }
        .onAppear { if !prompts.isEmpty { tableFocused = true } }
    }

    private struct SessionGroup: Identifiable {
        let group: OverviewRules.Group
        let sessions: [LiveSession]
        var id: Int { group.rawValue }
    }

    private func groups(now: Date) -> [SessionGroup] {
        let working = OverviewInputs.working(store)
        let byState = Dictionary(grouping: workspace.sessions) { OverviewRules.agentState($0, now: now, working: working) }
        let order: [(OverviewInput.AgentState, OverviewRules.Group)] = [(.needsYou, .needsYou), (.working, .working),
                                                                       (.finished, .justFinished), (.idle, .idle)]
        return order.compactMap { state, g in byState[state].map { SessionGroup(group: g, sessions: $0) } }
    }

    @ViewBuilder private func sessionTable(prompts: [OverviewPrompt], now: Date) -> some View {
        let groups = groups(now: now)
        let shownSessions = Set(workspace.sessions.map(\.id))
        let orphans = prompts.filter { p in p.session.map { !shownSessions.contains($0.id) } ?? true }
        let several = prompts.count > 1
        let numbered = Dictionary(groups.flatMap(\.sessions).enumerated().map { ($0.element.id, $0.offset + 1) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 0) {
            WindowColumnHeader {
                Text("#").frame(width: T.Row.number + T.Row.glyph, alignment: .leading)
                Text("Session").frame(maxWidth: .infinity, alignment: .leading)
                Text("Agent").frame(width: WindowPage.agentColumn, alignment: .leading).padding(.leading, WindowPage.columnSpacing)
                Text("Tokens").frame(width: WindowPage.tokensColumn, alignment: .trailing)
                Text("Context").frame(width: WindowPage.contextColumn, alignment: .trailing)
                Text("For").frame(width: WindowPage.forColumn, alignment: .trailing)
            }
            if groups.isEmpty && orphans.isEmpty {
                Text(workspace.servers.isEmpty ? "No agents running here." : "No agents running here. Its dev servers are below.")
                    .font(T.Font.l2).foregroundStyle(T.text2)
                    .frame(maxWidth: .infinity, minHeight: T.Row.oneLine, alignment: .leading)
                    .padding(.bottom, T.Group.bottom)
            }
            if !orphans.isEmpty, !groups.contains(where: { $0.group == .needsYou }) {
                GroupHeading(title: OverviewRules.Group.needsYou.title, count: orphans.count, tone: .needsYou, column: OverviewRules.column(.needsYou))
                promptBlocks(orphans, several: several, now: now)
            }
            ForEach(Array(groups.enumerated()), id: \.element.id) { gi, g in
                VStack(alignment: .leading, spacing: 0) {
                    GroupHeading(title: g.group.title, count: g.sessions.count, tone: tone(g.group), column: column(g),
                                 rule: gi > 0 || !orphans.isEmpty)
                    if g.group == .needsYou { promptBlocks(orphans, several: several, now: now) }
                    ForEach(g.sessions) { s in
                        WorkspaceSessionRow(session: s, number: numbered[s.id] ?? 0, group: g.group, now: now)
                        ForEach(store.subagents(for: s)) { WorkspaceSubagentLine(agent: $0, now: now) }
                        promptBlocks(prompts.filter { $0.session?.id == s.id }, several: several, now: now)
                    }
                }
                .padding(.bottom, T.Group.bottom)
            }
        }
    }

    private func promptBlocks(_ ps: [OverviewPrompt], several: Bool, now: Date) -> some View {
        ForEach(ps) { p in
            OverviewPromptBlock(prompt: p, keys: keys, several: several, now: now)
                .padding(.leading, T.Row.belowIndent)
        }
    }

    private func tone(_ g: OverviewRules.Group) -> GroupTone {
        g == .needsYou ? .needsYou : g == .working ? .working : .plain
    }

    /// The working group says its subagents ("3 subagents running · 1 done"); the others what the For column means.
    private func column(_ g: SessionGroup) -> String {
        if g.group == .working {
            let agents = g.sessions.flatMap { store.subagents(for: $0) }
            if !agents.isEmpty { return agents.summary }
        }
        return OverviewRules.column(g.group)
    }

    // MARK: Lower band

    @ViewBuilder private func lower(_ usage: WorkspaceUsage?, _ history: WorkspaceHistory) -> some View {
        HStack(alignment: .top, spacing: WindowPage.columnGap) {
            VStack(alignment: .leading, spacing: 0) {
                if !workspace.servers.isEmpty { WorkspaceServers(workspace: workspace) }
                WorkspaceRecent(usage: usage, history: history, rule: !workspace.servers.isEmpty)
                WorkspaceCleanupTable(root: workspace.root, name: workspace.name)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            WorkspaceProcesses(groups: usage?.processes ?? [])
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .overlay(alignment: .top) { Hairline() }
    }
}

/// Open the project in the agent's app, the editor, a terminal, Finder or the browser, or copy its path; on the right,
/// Stop server where the workspace runs exactly one (several each have their own Stop below). No keys: none are wired.
struct WorkspaceActionRow: View {
    @EnvironmentObject var store: Store
    let workspace: Workspace
    @State private var confirmStop = false

    var body: some View {
        let servers = Set(workspace.servers.map(\.pid))
        HStack(spacing: T.Step.s2) {
            ForEach(HostApp.shortcuts(for: workspace, limit: 2), id: \.name) { host in
                WindowActionPill(symbol: "bubble.left", title: host.name, help: "Open in \(host.name)") { HostApp.open(host, in: workspace) }
            }
            if let editor = Launcher.editor {
                WindowActionPill(symbol: "curlybraces", title: editor.name, help: "Open in \(editor.name)") { Launcher.open(workspace.root, in: editor) }
            }
            if let term = Launcher.terminal {
                WindowActionPill(symbol: "terminal", title: term.name, help: "Open in \(term.name)") { Launcher.open(workspace.root, in: term) }
            }
            WindowActionPill(symbol: "folder", title: "Finder", help: "Reveal in Finder") { Launcher.reveal(workspace.root) }
            ForEach(workspace.ports.prefix(2), id: \.self) { port in
                WindowActionPill(symbol: "globe", title: "localhost:" + String(port), help: "Open localhost:" + String(port), link: true) {
                    Launcher.browse(port: port)
                }
                .linkPointer()
            }
            WindowActionPill(symbol: "doc.on.doc", title: "Copy path", help: "Copy path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(workspace.root, forType: .string)
            }
            Spacer(minLength: T.Step.s8)
            if servers.count == 1, let l = workspace.servers.first {
                if confirmStop {
                    let q = ReadoutRules.serverStopQuestion(command: l.hint, pid: l.pid)
                    (Text(q.question).foregroundStyle(T.text) + Text(" " + q.detail).foregroundStyle(T.text3))
                        .font(T.Font.l2).lineLimit(1)
                    InstrumentPill(title: ReadoutRules.ServerWords.stop, style: .danger) { store.stop(l); confirmStop = false }
                    InstrumentPill(title: ReadoutRules.ServerWords.cancel, style: .text) { confirmStop = false }
                } else {
                    WindowActionPill(symbol: "stop.circle", title: "Stop server", help: "Stop process \(l.pid) on port \(l.port)…", danger: true) {
                        confirmStop = true
                    }
                }
            }
        }
        .padding(.horizontal, -T.Step.s8)   // the first word sits on the page's edge
        .frame(height: WindowPage.actionRow)
        .overlay(alignment: .top) { Hairline() }
    }
}

/// A session in the workspace table: its number and glyph, its title over where it runs, then the agent and model,
/// tokens (not counted per session), its context, and how long it has been in its state. A click goes back to it.
private struct WorkspaceSessionRow: View {
    @EnvironmentObject var store: Store
    let session: LiveSession
    let number: Int
    let group: OverviewRules.Group
    let now: Date
    @State private var hover = false

    var body: some View {
        let host = HostApp.info(for: session)
        let editor = Launcher.editor
        let agentLabel = OverviewRules.agentLabel(session.agent, model: store.contexts[session.id]?.model)
        Button { HostApp.open(session) } label: {
            HStack(alignment: .top, spacing: 0) {
                Text(String(format: "%02d", number)).font(T.Font.l1Mono).foregroundStyle(T.text3)
                    .frame(width: T.Row.number, height: T.Size.l3Line, alignment: .leading)
                ToolGlyph(tool: OverviewInputs.tool(session.agent))
                    .frame(width: T.Row.glyph, height: T.Size.l3Line, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    Text(session.title).font(T.Font.l3Medium).foregroundStyle(T.text).lineLimit(1).truncationMode(.tail)
                        .frame(height: T.Size.l3Line)
                    Text(caption(host: host?.name)).font(T.Font.l2).monospacedDigit().foregroundStyle(T.text2)
                        .lineLimit(1).truncationMode(.tail).frame(height: T.Size.l2Line)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    Text(agentLabel).font(T.Font.l2).foregroundStyle(T.text2).frame(height: T.Size.l3Line)
                    Text(session.account ?? (store.subagents(for: session).isEmpty ? "" : "main session"))
                        .font(T.Font.l2).foregroundStyle(T.text3).frame(height: T.Size.l2Line)
                }
                .lineLimit(1)
                .frame(width: WindowPage.agentColumn, alignment: .leading)
                .padding(.leading, WindowPage.columnSpacing)
                Text("—").font(T.Font.f1).foregroundStyle(T.text3)
                    .frame(width: WindowPage.tokensColumn, height: T.Size.l3Line, alignment: .trailing)
                    .help("Dashbar counts tokens by day, project and model, not by session.")
                contextCell
                    .frame(width: WindowPage.contextColumn, alignment: .trailing)
                Text(OverviewRules.rowValue(group, since: session.since, now: now))
                    .font(T.Font.f1).foregroundStyle(group == .needsYou ? T.amber : group == .working ? T.text : T.text2)
                    .frame(width: WindowPage.forColumn, height: T.Size.l3Line, alignment: .trailing)
            }
            .padding(.vertical, T.Row.vertical)
            .background(RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
                .fill(hover ? T.fillHover : Color.clear).padding(.horizontal, -T.Row.hoverInset))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help("\(session.name)\n\(Fmt.tilde(session.cwd))\n\(OpenSession.hint(session))")
        .contextMenu {
            if let host { Button("Open in \(host.name)") { HostApp.open(session) } }
            if let editor { Button("Open folder in \(editor.name)") { Launcher.open(session.root, in: editor) } }
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: session.root)]) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([session.spokenTitle, group.title, caption(host: host?.name), agentLabel,
                             store.contexts[session.id]?.accessibilityText,
                             OverviewRules.rowValue(group, since: session.since, now: now)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(OpenSession.hint(session))
        .accessibilityAction(named: "Reveal in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: session.root)])
        }
    }

    /// "Terminal · runs :3000": the agent's note, the app it runs in (unless that repeats the agent) and the ports it
    /// opened. The state is the group's heading, the time the For column, the account the Agent column.
    private func caption(host: String?) -> String {
        let h = host ?? session.surface
        let parts = [session.agentNote, h == session.agent.name || h == session.agentNote ? nil : h, store.spawned[session.pid]?.portsText]
        let text = parts.compactMap { $0 }.joined(separator: " · ")
        return text.isEmpty ? Fmt.tilde(session.cwd) : text
    }

    @ViewBuilder private var contextCell: some View {
        if let c = store.contexts[session.id] {
            let level = ContextRing.level(c.fraction)
            let color: Color = level == .nearlyFull ? T.red : level == .filling ? T.amber : T.text
            VStack(alignment: .trailing, spacing: T.Step.s2) {
                (Text("\(Int((c.fraction * 100).rounded()))").foregroundStyle(color) + Text("\u{2009}%").font(T.Font.l2).foregroundStyle(T.text3))
                    .font(T.Font.f1).frame(height: T.Size.l3Line)
                ZStack(alignment: .leading) {
                    Capsule().fill(T.hairStrong)
                    Capsule().fill(level == .fine ? T.text2 : color).frame(width: WindowPage.contextBar.width * c.fraction)
                }
                .frame(width: WindowPage.contextBar.width, height: WindowPage.contextBar.height)
            }
            .help(c.explanation)
        } else {
            Text("—").font(T.Font.f1).foregroundStyle(T.text3).frame(height: T.Size.l3Line)
        }
    }
}

/// A subagent under its session: on a tree line, a square (green running, grey done), what it was asked to do, its
/// type and model, its tokens and how long it has run.
private struct WorkspaceSubagentLine: View {
    let agent: Subagent
    let now: Date

    var body: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: T.Row.number + T.Row.glyph)
            HStack(spacing: T.Step.s8) {
                RoundedRectangle(cornerRadius: 1).fill(agent.isRunning ? T.green : T.text3)
                    .frame(width: WindowPage.subagentMark, height: WindowPage.subagentMark)
                Text(agent.description).font(T.Font.l2).foregroundStyle(agent.isRunning ? T.text : T.text3)
                    .lineLimit(1).truncationMode(.tail)
            }
            .padding(.leading, T.Step.s10 + WindowPage.subagentMark)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .overlay(alignment: .leading) { Hairline(axis: .vertical).padding(.leading, WindowPage.subagentMark) }
            Text(agent.detail)
                .font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1)
                .frame(width: WindowPage.agentColumn, alignment: .leading).padding(.leading, WindowPage.columnSpacing)
            Text(agent.tokens > 0 ? Fmt.tokens(agent.tokens) : "—").font(T.Font.l2).monospacedDigit().foregroundStyle(T.text2)
                .frame(width: WindowPage.tokensColumn, alignment: .trailing)
            Text("—").font(T.Font.l2).foregroundStyle(T.text3).frame(width: WindowPage.contextColumn, alignment: .trailing)
            Text(agent.isRunning ? Fmt.span(Int(now.timeIntervalSince(agent.started))) : "done")
                .font(T.Font.l2).monospacedDigit().foregroundStyle(agent.isRunning ? T.text2 : T.text3)
                .frame(width: WindowPage.forColumn, alignment: .trailing)
        }
        .frame(height: T.Row.oneLine)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Subagent: \(agent.description), \(agent.detail), \(agent.isRunning ? "running" : "done")"
                            + (agent.tokens > 0 ? ", \(Fmt.tokens(agent.tokens)) tokens" : ""))
    }
}

/// The workspace's dev servers: one row per process, its command over who started it, how long it has been up and its
/// pid; its ports as links; its memory; open and Stop (asks first) as quick actions, always shown on a touch Mac.
private struct WorkspaceServers: View {
    let workspace: Workspace

    var body: some View {
        let groups = Self.byProcess(workspace.servers)
        VStack(alignment: .leading, spacing: 0) {
            GroupHeading(title: groups.count == 1 ? "Dev server" : "Dev servers", count: groups.count, column: ReadoutRules.ServerWords.memoryColumn)
            ForEach(groups, id: \.first!.id) { WorkspaceServerRow(listeners: $0) }
        }
        .padding(.bottom, T.Group.bottom)
    }

    static func byProcess(_ ls: [Listener]) -> [[Listener]] {
        var order: [Int32] = []
        var groups: [Int32: [Listener]] = [:]
        for l in ls {
            if groups[l.pid] == nil { order.append(l.pid) }
            groups[l.pid, default: []].append(l)
        }
        return order.compactMap { groups[$0]?.sorted { $0.port < $1.port } }
    }
}

private struct WorkspaceServerRow: View {
    @EnvironmentObject var store: Store
    let listeners: [Listener]
    @State private var confirm = false

    var body: some View {
        let l = listeners[0]
        let ports = OverviewRules.shownPorts(listeners.map(\.port))
        let starter = l.startedBy.flatMap { pid in store.sessions.first { $0.pid == pid } }
        let caption = ReadoutRules.serverCaption(barelyUsed: l.isIdle, startedBy: starter?.agent.name ?? (l.startedBy != nil ? "Claude" : nil),
                                                 started: l.started, command: nil, now: Date())
        InstrumentRow(glyph: .tool(starter.map { OverviewInputs.tool($0.agent) } ?? .server), title: l.hint,
                      inlineLinks: AnyView(HStack(spacing: 0) {
                          ForEach(ports.shown, id: \.self) { p in PortLink(port: p) { Launcher.browse(port: p) } }
                          if ports.more > 0 { Text(verbatim: "+\(ports.more)").font(T.Font.l2).foregroundStyle(T.text3) }
                      }),
                      caption: RowCaption(text: caption.isEmpty ? "pid \(l.pid)" : caption, tail: caption.isEmpty ? nil : "· pid \(l.pid)"),
                      value: l.memory > 0 ? Fmt.bytes(l.memory) : "—", isSelected: confirm, compact: false,
                      actions: AnyView(actions(l)),
                      accessibilityText: "\(l.hint), ports \(listeners.map { String($0.port) }.joined(separator: ", ")), \(caption)")
            .help(ReadoutRules.serverDetail(cmdline: l.cmdline, folder: l.cwd, pid: l.pid, address: l.address, ports: listeners.map(\.port),
                                            starter: starter?.name, barelyUsed: l.isIdle).joined(separator: "\n"))
            .contextMenu {
                Button("Open localhost:" + String(l.port)) { Launcher.browse(port: l.port) }
                Divider()
                Button("Stop process…", role: .destructive) { confirm = true }
            }
            .accessibilityAction(named: "Open in browser") { Launcher.browse(port: l.port) }
            .accessibilityAction(named: "Stop process") { confirm = true }
    }

    @ViewBuilder private func actions(_ l: Listener) -> some View {
        if confirm {
            InstrumentPill(title: ReadoutRules.ServerWords.stop, style: .danger) { store.stop(l); confirm = false }
            InstrumentIconButton(symbol: "xmark", help: ReadoutRules.ServerWords.cancel) { confirm = false }
        } else {
            InstrumentIconButton(symbol: "safari", help: "Open localhost:" + String(l.port)) { Launcher.browse(port: l.port) }
            InstrumentIconButton(symbol: "stop.circle", help: "Stop process \(l.pid) on port \(l.port)") { confirm = true }
        }
    }
}

/// Memory and energy over the last few minutes (the CPU trace is the readout's band): a small trace and the figure.
private struct WorkspaceRecent: View {
    @ObservedObject private var settings = AppSettings.shared
    let usage: WorkspaceUsage?
    let history: WorkspaceHistory
    let rule: Bool

    var body: some View {
        let window = Fmt.minutes(max(1, Int((Double(history.cpu.count) * settings.refreshSeconds / 60).rounded())))
        let measuring = history.cpu.count < 2
        VStack(alignment: .leading, spacing: 0) {
            GroupHeading(title: "Recent", column: "last \(window)", rule: rule)
            line("Memory", values: history.memory, value: usage.map { Fmt.bytes($0.memory) } ?? "—",
                 help: "Memory its processes are holding, added up.")
            Hairline()
            line("Energy", values: history.watts,
                 value: usage?.watts.map { UsageText.watts($0) + " W · " + WorkspaceUsage.energyWord($0).lowercased() }
                    ?? (measuring ? "Measuring…" : "Not reported"),
                 help: "Power its processes are drawing, as macOS estimates it.")
        }
        .padding(.bottom, T.Group.bottom)
    }

    private func line(_ title: String, values: [Double], value: String, help: String) -> some View {
        let domain = Sparkbars.lineDomain(values)
        return HStack(spacing: T.Step.s8) {
            Text(title).font(T.Font.l3).foregroundStyle(T.text2)
            Spacer(minLength: T.Step.s8)
            Trace(values: values, range: domain.upperBound > domain.lowerBound ? domain : nil, endDot: true)
                .frame(width: WindowPage.lineTrace.width, height: WindowPage.lineTrace.height)
            Text(value).font(T.Font.f1).foregroundStyle(T.text).lineLimit(1)
                .frame(minWidth: WindowPage.memoryColumn + WindowPage.cpuColumn, alignment: .trailing)
        }
        .frame(height: T.Row.oneLine)
        .help(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(value)")
    }
}

/// This workspace's rebuildable folders, from the clean-up scan: each with its own Trash button, or all at once after
/// a confirm. Only ever moves them to the Trash. Hidden when the scan found nothing here.
private struct WorkspaceCleanupTable: View {
    @EnvironmentObject var store: Store
    let root: String
    let name: String
    @State private var confirmAll = false

    var body: some View {
        let items = Cleanup.items(in: root, from: store.cleanup)
        if store.cleanupScanned, !items.isEmpty {
            let total = items.reduce(0) { $0 + $1.size }
            VStack(alignment: .leading, spacing: 0) {
                GroupHeading(title: "Clean-up", count: items.count, column: Fmt.diskBytes(total), rule: true)
                ForEach(items) { WorkspaceCleanupRow(item: $0) }
                HStack(alignment: .firstTextBaseline, spacing: T.Step.s8) {
                    Text(CleanupNote.text).font(T.Font.l2).foregroundStyle(T.text3).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if confirmAll {
                        InstrumentPill(title: "Move \(items.count == 1 ? "it" : "all \(items.count)") to Trash (\(Fmt.diskBytes(total)))", style: .danger) {
                            for item in items { store.trash(item) }
                            confirmAll = false
                        }
                        InstrumentIconButton(symbol: "xmark", help: "Cancel") { confirmAll = false }
                    } else if items.count > 1 {
                        InstrumentPill(title: "Clean up \(name)…", style: .text) { confirmAll = true }
                            .help("Move all \(items.count) folders here to the Trash, after you confirm")
                    }
                }
                .padding(.vertical, T.Step.s4)
            }
            .padding(.bottom, T.Group.bottom)
        }
    }
}

private struct WorkspaceCleanupRow: View {
    @EnvironmentObject var store: Store
    let item: CleanupItem
    @State private var confirm = false

    var body: some View {
        let folder = URL(fileURLWithPath: item.path).deletingLastPathComponent().lastPathComponent
        InstrumentRow(glyph: .symbol("folder"), title: item.kind, inline: folder == item.project ? nil : "in " + folder,
                      value: Fmt.diskBytes(item.size), isSelected: confirm, compact: true,
                      actions: AnyView(actions),
                      accessibilityText: "\(item.kind), \(Fmt.diskBytes(item.size))")
            .help(item.path)
            .accessibilityAction(named: "Move to Trash") { confirm = true }
    }

    @ViewBuilder private var actions: some View {
        if confirm {
            InstrumentPill(title: ReadoutRules.CleanupWords.moveToTrash, style: .danger) { store.trash(item); confirm = false }
            InstrumentIconButton(symbol: "xmark", help: ReadoutRules.CleanupWords.cancel) { confirm = false }
        } else {
            InstrumentIconButton(symbol: "trash", help: "Move \(item.kind) in \(item.project) to the Trash") { confirm = true }
        }
    }
}

/// What the workspace's figures are made of, busiest first: name (×count), a CPU level line, CPU and memory. Quit sits
/// behind a confirm that names it, only where `QuitPolicy` allows (the user's own processes, never the system's or
/// Dashbar's).
private struct WorkspaceProcesses: View {
    let groups: [WorkspaceUsage.ProcessGroup]
    var shown = 10
    @State private var showAll = false

    var body: some View {
        let list = showAll ? groups : Array(groups.prefix(shown))
        let top = groups.map(\.cpu).max() ?? 0
        VStack(alignment: .leading, spacing: 0) {
            GroupHeading(title: "Processes", count: groups.reduce(0) { $0 + $1.count })
            if groups.isEmpty {
                Text("Measuring…").font(T.Font.l2).foregroundStyle(T.text3).frame(height: T.Row.oneLine)
            } else {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    Text("CPU").frame(width: WindowPage.cpuColumn, alignment: .trailing)
                    Text("Memory").frame(width: WindowPage.memoryColumn, alignment: .trailing)
                }
                .font(T.Font.l1).foregroundStyle(T.text3)
                .frame(height: T.Size.l1Line + T.Step.s4)
                .overlay(alignment: .bottom) { Hairline() }
                .accessibilityHidden(true)
                ForEach(Array(list.enumerated()), id: \.element.id) { i, g in
                    if i > 0 { Hairline() }
                    WorkspaceProcessRow(group: g, top: top)
                }
                if groups.count > shown {
                    InstrumentPill(title: showAll ? "Show fewer" : "Show \(groups.count - shown) more", style: .text) { showAll.toggle() }
                        .padding(.leading, -T.Pill.textHorizontal)
                }
            }
        }
    }
}

private struct WorkspaceProcessRow: View {
    @EnvironmentObject var store: Store
    @Environment(\.touchFriendly) private var touch
    let group: WorkspaceUsage.ProcessGroup
    let top: Double
    @State private var confirm = false
    @State private var hover = false

    var body: some View {
        let quittable = group.pids.contains(where: QuitPolicy.allows)
        HStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: T.Step.s4) {
                Text(group.name).font(T.Font.l2Mono).foregroundStyle(T.text).lineLimit(1).truncationMode(.middle)
                if group.count > 1 { Text("×\(group.count)").font(T.Font.l1).monospacedDigit().foregroundStyle(T.text3) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if confirm {
                InstrumentPill(title: ProcessRow.confirmTitle(group), style: .danger) { store.quit(group); confirm = false }
                InstrumentIconButton(symbol: "xmark", help: "Cancel") { confirm = false }
            } else {
                if quittable && (hover || touch) {
                    InstrumentIconButton(symbol: "xmark.circle", help: "Quit \(group.name)…") { confirm = true }
                }
                ZStack(alignment: .leading) {
                    Capsule().fill(T.hairStrong).frame(height: T.hairline)
                    Capsule().fill(T.text2).frame(width: top > 0 ? WindowPage.levelLine * group.cpu / top : 0, height: WindowPage.contextBar.height)
                }
                .frame(width: WindowPage.levelLine)
                .accessibilityHidden(true)
                Text(UsageText.percent(group.cpu) + "%").font(T.Font.f1).foregroundStyle(T.text2)
                    .frame(width: WindowPage.cpuColumn, alignment: .trailing)
                Text(Fmt.bytes(group.memory)).font(T.Font.f1).foregroundStyle(T.text2)
                    .frame(width: WindowPage.memoryColumn, alignment: .trailing)
            }
        }
        .frame(height: T.Row.oneLine)
        .background(RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
            .fill(hover || confirm ? T.fillHover : Color.clear).padding(.horizontal, -T.Row.hoverInset))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .contextMenu {
            if quittable { Button("Quit \(group.name)…", role: .destructive) { confirm = true } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(group.name)\(group.count > 1 ? ", \(group.count) processes" : ""), CPU \(UsageText.percent(group.cpu)) percent, memory \(Fmt.bytes(group.memory))")
        .accessibilityAction(named: "Quit \(group.name)") { if quittable { confirm = true } }
    }
}
