import SwiftUI
import AppKit

// MARK: - Workspace detail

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
private typealias P = UI.Instrument.Page

/// A table's column header: 22 tall, l1 tertiary, hairlines above and below.
struct WindowColumnHeader<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 0) { content }
            .font(T.Font.l1).foregroundStyle(T.text3).lineLimit(1)
            .frame(height: UI.Instrument.Page.columnHeader)
            .overlay(alignment: .top) { Hairline() }
            .overlay(alignment: .bottom) { Hairline() }
            .accessibilityHidden(true)
    }
}

/// A quiet text action (the workspace page's action row): secondary, primary on hover, a hover fill.
struct WindowActionPill: View {
    let title: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title).font(T.Font.l2).lineLimit(1)
                .foregroundStyle(hover ? T.text : T.text2)
                .padding(.horizontal, T.Step.s8)
                .frame(height: T.Pill.height)
                .background(Capsule().fill(hover ? T.fillHover : Color.clear))
                .touchTarget()
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .fixedSize()
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: Workspace page

/// One workspace on its own, in the window: what is happening here, and what is it using?
///
/// From the top: the readout (its state in words from state and counts only, and for how long), the action row, its
/// sessions with their running subagents and any waiting prompt (answered exactly as on the panel's Overview), its dev
/// servers, its CPU, memory and energy, and its rebuildable folders. A row's details and actions show while the pointer is
/// on it (always on a touch Mac); finished subagents and the processes behind the figures are each one line to open.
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
            SurfaceClock(by: 1) { ctx in readout(now: ctx.date) }
            WorkspaceActionRow(workspace: workspace)
            VStack(alignment: .leading, spacing: P.groupGap) {
                sessions
                if !workspace.servers.isEmpty { WorkspaceServers(workspace: workspace) }
                if let usage { WorkspaceUsing(usage: usage, history: history) }   // nothing measured yet takes no space
                WorkspaceCleanup(root: workspace.root)
            }
            .padding(.top, T.Step.s24)
        }
    }

    // MARK: Readout

    private func readout(now: Date) -> some View {
        RulesReadout(readout: ReadoutRules.workspace(input(now: now), now: now), hairline: false)
            .padding(.horizontal, -T.gutter)   // the page has its own margin
    }

    private func input(now: Date) -> ReadoutRules.WorkspaceInput {
        let working = OverviewInputs.working(store)
        let subagents = workspace.sessions.flatMap { store.subagents(for: $0) }
        var i = ReadoutRules.WorkspaceInput()
        i.agents = workspace.sessions.map { s in
            .init(tool: s.agent.name, state: OverviewRules.agentState(s, now: now, working: working), since: s.since)
        } + orphans(prompts).map { .init(tool: $0.agent.name, state: .needsYou, since: $0.asked) }
        i.subagentsRunning = subagents.running.count
        i.subagentsDone = subagents.count - subagents.running.count
        i.servers = Set(workspace.servers.map(\.pid)).count
        i.serversBarelyUsed = !workspace.servers.isEmpty && workspace.servers.allSatisfy(\.isIdle)
        i.serversStarted = workspace.servers.compactMap(\.started).min()
        return i
    }

    // MARK: Sessions

    private var prompts: [OverviewPrompt] {
        let ids = Set(workspace.sessions.map(\.id))
        return OverviewInputs.prompts(store).filter { p in p.root == workspace.root || p.session.map { ids.contains($0.id) } == true }
    }

    /// Prompts whose session isn't in the list (it ended, or was never seen).
    private func orphans(_ prompts: [OverviewPrompt]) -> [OverviewPrompt] {
        let shown = Set(workspace.sessions.map(\.id))
        return prompts.filter { p in p.session.map { !shown.contains($0.id) } ?? true }
    }

    /// The sessions. While it has the keyboard (it takes it when a prompt waits, or on a click), ↑↓ move the ring
    /// between prompts, Return allows and Delete denies the ringed one, ⌘O opens its session: the panel's `PromptFocus`
    /// rules. Never while the sidebar's filter has the keyboard, since the keys are only this list's.
    @ViewBuilder private var sessions: some View {
        let prompts = prompts
        if !workspace.sessions.isEmpty || !prompts.isEmpty { sessionList(prompts) }
    }

    private func sessionList(_ prompts: [OverviewPrompt]) -> some View {
        let signature = prompts.map { "\($0.id):\($0.clamped)" }
        return SurfaceClock(by: 1) { ctx in
            sessionGroups(prompts: prompts, now: ctx.date)
        }
        // The keys go to an empty view behind the list, not the list itself: a focused container would draw a focus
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

    private func sessionGroups(prompts: [OverviewPrompt], now: Date) -> some View {
        let groups = groups(now: now)
        let orphans = orphans(prompts)
        let several = prompts.count > 1
        return VStack(alignment: .leading, spacing: P.groupGap) {
            if !orphans.isEmpty, !groups.contains(where: { $0.group == .needsYou }) {
                VStack(alignment: .leading, spacing: 0) {
                    heading(.needsYou, count: orphans.count)
                    promptBlocks(orphans, several: several, now: now)
                }
            }
            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 0) {
                    heading(g.group, count: g.sessions.count)
                    if g.group == .needsYou { promptBlocks(orphans, several: several, now: now) }
                    ForEach(g.sessions) { s in
                        // One session's time is the readout's figure.
                        WorkspaceSessionRow(session: s, group: g.group, now: now, showsTime: workspace.sessions.count > 1)
                        WorkspaceSubagents(agents: store.subagents(for: s), now: now)
                        promptBlocks(prompts.filter { $0.session?.id == s.id }, several: several, now: now)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ g: OverviewRules.Group, count: Int) -> some View {
        PageHeading(title: g.title, color: g == .needsYou ? T.amber : g == .working ? T.green : T.text)
            .accessibilityLabel("\(g.title), \(count)")
            .padding(.bottom, T.Step.s4)
    }

    private func promptBlocks(_ ps: [OverviewPrompt], several: Bool, now: Date) -> some View {
        ForEach(ps) { p in
            OverviewPromptBlock(prompt: p, keys: keys, several: several, now: now)
                .padding(.vertical, several ? T.Step.s6 : 0)   // room for the ring, as on Overview
        }
    }
}

/// How a render shows what a click or the pointer would: `DASHBAR_WORKSPACE_OPEN=1` opens the finished subagents and the
/// processes, `DASHBAR_WORKSPACE_LIT=1` shows every row's details.
private enum WorkspaceDemo {
    static let open = ProcessInfo.processInfo.environment["DASHBAR_WORKSPACE_OPEN"] != nil
    static let lit = ProcessInfo.processInfo.environment["DASHBAR_WORKSPACE_LIT"] != nil
}

/// A row of the workspace page: its words, its details and actions while the pointer is on it (always on a touch Mac),
/// then its figure.
private struct WorkspaceLine<Words: View, Detail: View, Figure: View>: View {
    @Environment(\.touchFriendly) private var touch
    var height: CGFloat = P.limitRow
    /// Asking something: the row stays lit.
    var held = false
    @ViewBuilder let words: Words
    @ViewBuilder let detail: (_ lit: Bool) -> Detail
    @ViewBuilder let figure: Figure
    @State private var hover = false

    var body: some View {
        let lit = hover || held || WorkspaceDemo.lit
        HStack(spacing: T.Step.s16) {
            words.frame(maxWidth: .infinity, alignment: .leading)
            // Kept whole while the words beside it can give way.
            detail(lit || touch).font(T.Font.l2).monospacedDigit().foregroundStyle(T.text2).lineLimit(1).truncationMode(.tail)
                .layoutPriority(1)
            figure
        }
        .frame(height: height)
        .background {
            RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
                .fill(lit ? T.fillHover : Color.clear).padding(.horizontal, -T.Row.hoverInset)
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

/// Open the project in the agent's app, the editor, a terminal or Finder, or copy its path. A server's port and Stop are
/// on its own row. No keys: none are wired.
struct WorkspaceActionRow: View {
    let workspace: Workspace

    var body: some View {
        HStack(spacing: T.Step.s2) {
            ForEach(HostApp.shortcuts(for: workspace, limit: 2), id: \.name) { host in
                WindowActionPill(title: host.name, help: "Open in \(host.name)") { HostApp.open(host, in: workspace) }
            }
            if let editor = Launcher.editor {
                WindowActionPill(title: editor.name, help: "Open in \(editor.name)") { Launcher.open(workspace.root, in: editor) }
            }
            if let term = Launcher.terminal {
                WindowActionPill(title: term.name, help: "Open in \(term.name)") { Launcher.open(workspace.root, in: term) }
            }
            WindowActionPill(title: "Finder", help: "Reveal in Finder") { Launcher.reveal(workspace.root) }
            WindowActionPill(title: "Copy path", help: "Copy path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(workspace.root, forType: .string)
            }
        }
        .padding(.horizontal, -T.Step.s8)   // the first word sits on the page's edge
    }
}

/// A session: its title (and account), and while the pointer is on it the agent and model, its context, the app it runs in
/// and the ports it opened. A context window that is filling up shows always. No tokens: Dashbar counts them by day,
/// project and model, not by session. A click goes back to it.
private struct WorkspaceSessionRow: View {
    @EnvironmentObject var store: Store
    let session: LiveSession
    let group: OverviewRules.Group
    let now: Date
    let showsTime: Bool

    var body: some View {
        let host = HostApp.info(for: session)
        let editor = Launcher.editor
        let context = store.contexts[session.id]
        let time = OverviewRules.rowValue(group, since: session.since, now: now)
        let detail = ReadoutRules.workspaceSessionDetail(
            agent: OverviewRules.agentLabel(session.agent, model: context?.model), context: OverviewInputs.contextPercent(context),
            note: session.agentNote, host: host?.name ?? session.surface, tool: session.agent.name, ports: store.spawned[session.pid]?.portsText)
        Button { HostApp.open(session) } label: {
            WorkspaceLine {
                HStack(alignment: .firstTextBaseline, spacing: T.Step.s10) {
                    Text(session.title).font(T.Font.l3Medium).foregroundStyle(T.text).lineLimit(1).truncationMode(.tail)
                    if let account = session.account { Text(account).font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1).layoutPriority(1) }
                }
            } detail: { lit in
                if lit {
                    Text(detail).help(context?.explanation ?? "")
                } else if let note = ReadoutRules.windowContextNote(context?.fraction) {
                    Text(note.text).foregroundStyle(note.tone == .problem ? T.red : T.amber)
                }
            } figure: {
                if showsTime {
                    Text(time).font(T.Font.l3).monospacedDigit().lineLimit(1)
                        .foregroundStyle(group == .needsYou ? T.amber : group == .working ? T.text : T.text2)
                        .frame(width: P.forColumn, alignment: .trailing)
                }
            }
        }
        .buttonStyle(PressStyle())
        .help("\(session.name)\n\(Fmt.tilde(session.cwd))\n\(OpenSession.hint(session))")
        .contextMenu {
            if let host { Button("Open in \(host.name)") { HostApp.open(session) } }
            if let editor { Button("Open folder in \(editor.name)") { Launcher.open(session.root, in: editor) } }
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: session.root)]) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([session.spokenTitle, group.title, session.account, detail, time].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(OpenSession.hint(session))
        .accessibilityAction(named: "Reveal in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: session.root)])
        }
    }
}

/// A session's subagents: the running ones, then the finished ones behind "2 done".
private struct WorkspaceSubagents: View {
    let agents: [Subagent]
    let now: Date
    @State private var open = WorkspaceDemo.open

    var body: some View {
        let done = agents.filter { !$0.isRunning }
        VStack(alignment: .leading, spacing: 0) {
            ForEach(agents.running) { WorkspaceSubagentLine(agent: $0, now: now) }
            if !done.isEmpty {
                Disclosure(title: "\(done.count) done", isOpen: open) { open.toggle() }
                    .accessibilityLabel(done.summary)
                    .frame(height: P.calmRow)
                if open { ForEach(done) { WorkspaceSubagentLine(agent: $0, now: now) } }
            }
        }
        .padding(.leading, T.Step.s16)
    }
}

/// A subagent under its session: a square (green running, grey done), what it was asked to do and how long it has run; its
/// type, model and tokens while the pointer is on it.
private struct WorkspaceSubagentLine: View {
    let agent: Subagent
    let now: Date

    var body: some View {
        let detail = agent.detail + (agent.tokens > 0 ? " · \(Fmt.tokens(agent.tokens)) tokens" : "")
        WorkspaceLine(height: P.calmRow) {
            HStack(spacing: T.Step.s8) {
                RoundedRectangle(cornerRadius: P.subagentCorner).fill(agent.isRunning ? T.green : T.text3)
                    .frame(width: P.subagentMark, height: P.subagentMark)
                Text(agent.description).font(T.Font.l3).foregroundStyle(agent.isRunning ? T.text : T.text2)
                    .lineLimit(1).truncationMode(.tail)
            }
        } detail: { lit in
            if lit { Text(detail) }
        } figure: {
            if agent.isRunning {
                Text(Fmt.span(Int(now.timeIntervalSince(agent.started)))).font(T.Font.l3).monospacedDigit().foregroundStyle(T.text2)
                    .frame(width: P.forColumn, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Subagent: \(agent.description), \(detail), \(agent.isRunning ? "running" : "done")")
    }
}

/// The workspace's dev servers: one row per process, its command and ports, and how long it has been up.
private struct WorkspaceServers: View {
    let workspace: Workspace

    var body: some View {
        let groups = Self.byProcess(workspace.servers)
        VStack(alignment: .leading, spacing: T.Step.s4) {
            PageHeading(title: groups.count == 1 ? "Dev server" : "Dev servers")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(groups, id: \.first!.id) {
                    // With no agent, one server's uptime is the readout's figure.
                    WorkspaceServerRow(listeners: $0, showsTime: groups.count > 1 || !workspace.sessions.isEmpty)
                }
            }
        }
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

/// A dev server. Who started it, its memory, its pid and Stop… (which asks first) show while the pointer is on it.
private struct WorkspaceServerRow: View {
    @EnvironmentObject var store: Store
    let listeners: [Listener]
    let showsTime: Bool
    @State private var confirm = false

    var body: some View {
        let l = listeners[0]
        let ports = OverviewRules.shownPorts(listeners.map(\.port))
        let starter = l.startedBy.flatMap { pid in store.sessions.first { $0.pid == pid } }
        let detail = ReadoutRules.workspaceServerDetail(barelyUsed: l.isIdle, startedBy: starter?.agent.name ?? (l.startedBy != nil ? "Claude" : nil),
                                                        memory: l.memory, pid: l.pid)
        let up = l.started.map { "up " + Fmt.span(Int(Date().timeIntervalSince($0))) } ?? ""
        WorkspaceLine(held: confirm) {
            HStack(spacing: T.Step.s6) {
                Text(l.hint).font(T.Font.l3).foregroundStyle(T.text).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 0) {
                    ForEach(ports.shown, id: \.self) { p in PortLink(port: p) { Launcher.browse(port: p) } }
                    if ports.more > 0 { Text(verbatim: "+\(ports.more)").font(T.Font.l2).foregroundStyle(T.text3) }
                }
                .fixedSize()
            }
        } detail: { lit in
            if confirm {
                let q = ReadoutRules.serverStopQuestion(command: l.hint, pid: l.pid)
                HStack(spacing: T.Step.s8) {
                    (Text(q.question).foregroundStyle(T.text) + Text(" " + q.detail).foregroundStyle(T.text3))
                    InstrumentPill(title: ReadoutRules.ServerWords.stop, style: .danger) { store.stop(l); confirm = false }
                    InstrumentPill(title: ReadoutRules.ServerWords.cancel, style: .text) { confirm = false }
                }
            } else if lit {
                HStack(spacing: T.Step.s8) {
                    Text(detail)
                    InstrumentPill(title: ReadoutRules.ServerWords.stop + "…", style: .text) { confirm = true }
                }
            }
        } figure: {
            if showsTime && !confirm {
                Text(up).font(T.Font.l3).monospacedDigit().foregroundStyle(T.text2).lineLimit(1).fixedSize()
                    .frame(minWidth: P.forColumn, alignment: .trailing)
            }
        }
        .help(ReadoutRules.serverDetail(cmdline: l.cmdline, folder: l.cwd, pid: l.pid, address: l.address, ports: listeners.map(\.port),
                                        starter: starter?.name, barelyUsed: l.isIdle).joined(separator: "\n"))
        .contextMenu {
            Button("Open localhost:" + String(l.port)) { Launcher.browse(port: l.port) }
            Divider()
            Button("Stop process…", role: .destructive) { confirm = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel([l.hint, "ports " + listeners.map { String($0.port) }.joined(separator: ", "), detail, up].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAction(named: "Open in browser") { Launcher.browse(port: l.port) }
        .accessibilityAction(named: "Stop process") { confirm = true }
    }
}

/// CPU, memory and energy now, each over its last few minutes, then the processes they come from behind one line.
private struct WorkspaceUsing: View {
    @ObservedObject private var settings = AppSettings.shared
    let usage: WorkspaceUsage
    let history: WorkspaceHistory
    @State private var open = WorkspaceDemo.open

    var body: some View {
        let figures = ReadoutRules.workspaceUsing(input)
        let count = input.processes
        VStack(alignment: .leading, spacing: T.Step.s8) {
            PageHeading(title: ReadoutRules.WorkspaceWords.using)
            HStack(alignment: .top, spacing: P.columnGap) {
                figure(figures[0], values: cpu, range: 0...max(cpu.max() ?? 0, 0.02))   // from zero, so a quiet project draws flat
                figure(figures[1], values: history.memory, range: drift(history.memory))
                figure(figures[2], values: history.watts, range: drift(history.watts))
            }
            if count > 0 {
                Disclosure(title: ReadoutRules.WorkspaceWords.processes(count), isOpen: open) { open.toggle() }
                    .frame(height: P.calmRow)
                if open {
                    WorkspaceProcesses(groups: usage.processes)
                    Text(ReadoutRules.workspaceCounts(started: usage.started, now: Date()))
                        .font(T.Font.l2).foregroundStyle(T.text2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var cpu: [Double] { ReadoutRules.cpuTrace(history.cpu, interval: settings.refreshSeconds).values }

    private var input: ReadoutRules.WorkspaceUsingInput {
        .init(cpu: usage.cpu * 100, cpuPeak: (history.cpu.max() ?? 0) * 100, memory: usage.memory,
              processes: usage.processes.reduce(0) { $0 + $1.count }, watts: usage.watts,
              averageWatts: history.watts.isEmpty ? nil : history.watts.reduce(0, +) / Double(history.watts.count),
              measuring: history.cpu.count < 2)
    }

    private func drift(_ values: [Double]) -> ClosedRange<Double>? {
        let d = Sparkbars.lineDomain(values)
        return d.upperBound > d.lowerBound ? d : nil
    }

    private func figure(_ c: Readout.Cell, values: [Double], range: ClosedRange<Double>?) -> some View {
        VStack(alignment: .leading, spacing: T.Step.s2) {
            Text(c.label).font(T.Font.l2).foregroundStyle(T.text2)
            Text(c.value + UnitGap.joined(c.unit ?? "")).font(P.usingFont).foregroundStyle(T.text).lineLimit(1)
            Trace(values: values, range: range, endDot: true, endInset: T.Runway.dot).frame(height: P.usingTrace)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .help(c.note ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InstrumentSpeech.expand([c.label, c.value + UnitGap.joined(c.unit ?? ""), c.note].compactMap { $0 }.joined(separator: ", ")))
    }
}

/// The processes behind the figures, busiest first. Quit… sits behind a confirm that names it, only where `QuitPolicy`
/// allows (the user's own processes, never the system's or Dashbar's).
private struct WorkspaceProcesses: View {
    let groups: [WorkspaceUsage.ProcessGroup]
    var shown = 10
    @State private var showAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(showAll ? groups : Array(groups.prefix(shown))) { WorkspaceProcessRow(group: $0) }
            if groups.count > shown {
                Disclosure(title: showAll ? "Show fewer" : "Show \(groups.count - shown) more", isOpen: showAll) { showAll.toggle() }
                    .frame(height: P.calmRow)
            }
        }
    }
}

private struct WorkspaceProcessRow: View {
    @EnvironmentObject var store: Store
    let group: WorkspaceUsage.ProcessGroup
    @State private var confirm = false

    var body: some View {
        let quittable = group.pids.contains(where: QuitPolicy.allows)
        WorkspaceLine(height: P.calmRow, held: confirm) {
            HStack(alignment: .firstTextBaseline, spacing: T.Step.s4) {
                Text(group.name).font(T.Font.l3).foregroundStyle(T.text).lineLimit(1).truncationMode(.middle)
                if group.count > 1 { Text("×\(group.count)").font(T.Font.l2).monospacedDigit().foregroundStyle(T.text2) }
            }
        } detail: { lit in
            if confirm {
                HStack(spacing: T.Step.s8) {
                    InstrumentPill(title: ProcessRow.confirmTitle(group), style: .danger) { store.quit(group); confirm = false }
                    InstrumentPill(title: ReadoutRules.ServerWords.cancel, style: .text) { confirm = false }
                }
            } else if lit && quittable {
                InstrumentPill(title: "Quit…", style: .text) { confirm = true }
            }
        } figure: {
            HStack(spacing: 0) {
                Text(UsageText.percent(group.cpu) + "%").frame(width: P.cpuColumn, alignment: .trailing)
                Text(Fmt.bytes(group.memory)).frame(width: P.memoryColumn, alignment: .trailing)
            }
            .font(T.Font.f1).foregroundStyle(T.text2)
        }
        .contextMenu {
            if quittable { Button("Quit \(group.name)…", role: .destructive) { confirm = true } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(group.name)\(group.count > 1 ? ", \(group.count) processes" : ""), CPU \(UsageText.percent(group.cpu)) percent, memory \(Fmt.bytes(group.memory))")
        .accessibilityAction(named: "Quit \(group.name)") { if quittable { confirm = true } }
    }
}

/// This workspace's rebuildable folders, from the clean-up scan, as one line: moved to the Trash together, after a
/// confirm. One at a time is the Clean-up page's. Only ever moves them to the Trash. Hidden when the scan found nothing.
private struct WorkspaceCleanup: View {
    @EnvironmentObject var store: Store
    let root: String
    @State private var confirm = false

    var body: some View {
        let items = Cleanup.items(in: root, from: store.cleanup)
        if store.cleanupScanned, !items.isEmpty {
            let total = items.reduce(0) { $0 + $1.size }
            let ids = store.cleanupInUse
            let inUse = items.filter { ids.contains($0.id) }.count
            let names = ReadoutRules.workspaceFolders(items.map(\.kind))
            VStack(alignment: .leading, spacing: T.Step.s4) {
                PageHeading(title: "Clean-up")
                WorkspaceLine(held: confirm) {
                    HStack(alignment: .firstTextBaseline, spacing: T.Step.s10) {
                        Text(names).font(T.Font.l3).foregroundStyle(T.text).lineLimit(1).truncationMode(.tail)
                        if inUse > 0 { Text(ReadoutRules.WorkspaceWords.inUse).font(T.Font.l2).foregroundStyle(T.text2).fixedSize() }
                    }
                } detail: { lit in
                    if confirm {
                        HStack(spacing: T.Step.s8) {
                            InstrumentPill(title: ReadoutRules.CleanupWords.moveToTrash, style: .danger) {
                                _ = store.trash(items)
                                confirm = false
                            }
                            InstrumentPill(title: ReadoutRules.CleanupWords.cancel, style: .text) { confirm = false }
                        }
                    } else if lit {
                        InstrumentPill(title: ReadoutRules.CleanupWords.moveToTrash + "…", style: .text) { confirm = true }
                    }
                } figure: {
                    Text(Fmt.diskBytes(total)).font(T.Font.l3).monospacedDigit().foregroundStyle(T.text2)
                        .frame(minWidth: P.forColumn, alignment: .trailing)
                }
                .help(items.map { "\($0.path) · \(Fmt.diskBytes($0.size))" }.joined(separator: "\n"))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("\(names)\(inUse > 0 ? ", in use" : ""), \(Fmt.diskBytes(total))")
                .accessibilityAction(named: "Move to Trash") { confirm = true }
                if confirm {
                    Text(ReadoutRules.CleanupWords.confirm(count: items.count, size: total, inUse: inUse) + " " + CleanupNote.text)
                        .font(T.Font.l2).foregroundStyle(T.text2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
