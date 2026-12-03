import SwiftUI
import AppKit

struct WorkspaceStatus: View {
    @EnvironmentObject var store: Store
    let workspace: Workspace
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            Text(text(now: ctx.date))
                .font(.system(size: UI.Size.caption).monospacedDigit())
                .foregroundStyle(workspace.isWaiting ? AnyShapeStyle(UI.textAttention)
                                 : workspace.isBusy || subagentsRunning ? AnyShapeStyle(UI.textSuccess) : AnyShapeStyle(UI.textSecondary))
                .lineLimit(1)
        }
    }

    private var subagentsRunning: Bool {
        workspace.sessions.contains { !store.subagents(for: $0).running.isEmpty }
    }

    private func text(now: Date) -> String {
        let s = workspace.sessions
        let more = s.count > 1 ? " · " + SessionLine.moreAgents(s.count - 1) : ""
        if let waiting = s.first(where: \.isWaiting) {
            return "\(waiting.waitingSentence) · \(Fmt.ago(waiting.since, now: now))" + more
        }
        let subagents = s.reduce(0) { $0 + store.subagents(for: $1).running.count }
        let helpers = subagents == 0 ? "" : subagents == 1 ? " · 1 subagent" : " · \(subagents) subagents"
        if let busy = s.first(where: \.isBusy) {
            return "\(busy.agent.name) working · \(Fmt.ago(busy.since, now: now))" + helpers + more
        }
        if subagents > 0 {   // the session waits while its background subagents work
            return (subagents == 1 ? "1 subagent working" : "\(subagents) subagents working") + more
        }
        if let idle = s.first {
            return "\(idle.agent.name) idle · \(Fmt.ago(idle.since, now: now))" + more
        }
        return workspace.servers.map(\.hint).uniqued().prefix(2).joined(separator: " · ")
    }
}

// MARK: - A session, the one way it is drawn

/// A session, drawn the same way everywhere: in an active workspace's card, in an opened workspace row, and on the
/// Dashbar window's workspace page. The agent's own symbol in its colour, the title, then a caption that starts with the
/// state and how long it has held ("Working 4m", in the state's colour) followed by the account, the agent's note, the
/// app it runs in and the ports it opened; at the trailing edge, how full its context is. A click goes back to it.
struct SessionLine: View {
    @EnvironmentObject var store: Store
    let session: LiveSession
    let context: ContextInfo?
    /// Two in an active workspace's card, where the title has room to finish; one in a list.
    var titleLines = 1

    /// "1 more agent", "2 more agents".
    static func moreAgents(_ n: Int) -> String { n == 1 ? "1 more agent" : "\(n) more agents" }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: UI.Row.leadingGap) {
                Image(systemName: session.agent.symbol)
                    .font(.system(size: UI.Size.emphasis, weight: .semibold))
                    .foregroundStyle(session.agent.tint)
                    .frame(width: UI.Row.leading)
                    .help(session.agent.name)
                    .accessibilityHidden(true)   // the title says the agent's name to VoiceOver (`spokenTitle`)
                VStack(alignment: .leading, spacing: UI.Row.lineSpacing) {
                    Text(session.title).font(.system(size: UI.Size.body, weight: .medium))
                        .lineLimit(titleLines)
                        .fixedSize(horizontal: false, vertical: titleLines > 1)
                        .help("\(session.name)\n\(Fmt.tilde(session.cwd))\n\(OpenSession.hint(session))")
                        .accessibilityLabel(session.spokenTitle)
                    caption(now: ctx.date)
                        .font(.system(size: UI.Size.caption).monospacedDigit())
                        .lineLimit(1)
                        .help(store.spawned[session.pid]?.tooltip ?? "")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let context {
                    HStack(spacing: UI.Space.xs + UI.Space.xxs) {
                        ContextLabel(context: context)
                        ContextRing(fraction: context.fraction)
                    }
                    .help(context.explanation)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(context.accessibilityText)
                }
            }
            .padding(.vertical, UI.Row.vertical)
        }
        .modifier(OpenSession(session: session))
    }

    /// "Working 4m · Work · Terminal · runs :3000": the state and its time first, in the state's colour, so it survives
    /// a narrow panel; then the account, the agent's note, the app it runs in (unless that only repeats the agent) and
    /// its ports, in secondary ink.
    private func caption(now: Date) -> Text {
        let state = state
        let host = HostApp.info(for: session)?.name ?? session.surface
        let rest = [session.account, session.agentNote,
                    host == session.agent.name || host == session.agentNote ? nil : host,
                    store.spawned[session.pid]?.portsText].compactMap { $0 }
        let lead = Text(verbatim: "\(state.words) \(Fmt.ago(session.since, now: now))").foregroundColor(state.tint)
        return rest.isEmpty ? lead : lead + Text(verbatim: " · " + rest.joined(separator: " · ")).foregroundColor(UI.textSecondary)
    }

    private var state: (words: String, tint: Color) {
        if session.isWaiting { return (session.waitingLabel, UI.textAttention) }
        if session.isBusy { return ("Working", UI.textSuccess) }
        // Idle while its background subagents work: it is still working, through them.
        if !store.subagents(for: session).running.isEmpty { return ("Subagents working", UI.textSuccess) }
        return (session.status.capitalized, UI.textSecondary)
    }
}

/// A session row's actions: a click goes back to the app the session runs in (its terminal, VS Code, T3 Code, the
/// Desktop app); the context menu also opens its folder in the editor or Finder.
struct OpenSession: ViewModifier {
    let session: LiveSession
    @State private var hover = false

    /// "Click to open in Ghostty"
    @MainActor static func hint(_ s: LiveSession) -> String {
        if let host = HostApp.info(for: s) { return "Click to open in \(host.name)" }
        if let editor = Launcher.editor { return "Click to open its folder in \(editor.name)" }
        return "Click to show its folder in Finder"
    }

    func body(content: Content) -> some View {
        let host = HostApp.info(for: session)
        let editor = Launcher.editor
        Button { HostApp.open(session) } label: {
            content
                .background(RoundedRectangle(cornerRadius: UI.innerRadius, style: .continuous)
                    .fill(Color.primary.opacity(hover ? UI.rowHover : 0))
                    .padding(.horizontal, -UI.Row.bleed))   // past the content as far as a `ListRow`'s fill reaches
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .contextMenu {
            if let host { Button("Open in \(host.name)") { HostApp.open(session) } }
            if let editor { Button("Open folder in \(editor.name)") { Launcher.open(session.root, in: editor) } }
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: session.root)]) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(Self.hint(session))
        .accessibilityAction(named: host.map { "Open in \($0.name)" } ?? "Open") { HostApp.open(session) }
        .accessibilityAction(named: "Reveal in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: session.root)])
        }
    }
}

/// "22%" over "context used", so the number explains itself.
struct ContextLabel: View {
    let context: ContextInfo
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text("\(Int((context.fraction * 100).rounded()))%")
                .font(.system(size: UI.Size.caption, weight: .semibold).monospacedDigit())
                .foregroundStyle(ContextRing.textColor(context.fraction))
            Text("context used")
                .font(.system(size: UI.Size.micro))
                .foregroundStyle(UI.textSecondary)
        }
        .fixedSize()
    }
}

extension LiveSession {
    /// "Claude: Fix flaky invoice export test": which agent a row belongs to, for VoiceOver, unless the row already
    /// says it (a Google agent's note, or a title that is the agent's name).
    var spokenTitle: String {
        agentNote != nil || title == agent.name ? title : "\(agent.name): \(title)"
    }
}

extension SpawnedProcesses {
    /// "runs :3000, :5173"
    var portsText: String? {
        ports.isEmpty ? nil : "runs " + ports.prefix(3).map { ":" + String($0) }.joined(separator: ", ")
    }

    var tooltip: String {
        guard count > 0 else { return "" }
        let processes = count == 1 ? "1 process" : "\(count) processes"
        let names = names.isEmpty ? "" : " (\(names.joined(separator: ", ")))"
        return "This session started \(processes) using \(Fmt.bytes(memory))\(names)."
    }
}

extension ContextInfo {
    var explanation: String {
        "Context window: \(Fmt.tokens(used)) of \(Fmt.tokens(window)) tokens used.\n"
            + "This is how much of the conversation Claude is holding. When it fills up, Claude Code compacts older messages into a summary."
    }
    var accessibilityText: String { "\(Int((fraction * 100).rounded())) percent of context window used" }
}

struct ContextRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fraction: Double
    var size: CGFloat = 16
    var lineWidth: CGFloat = 2.5
    enum Level: Equatable { case fine, filling, nearlyFull }
    /// Fine (neutral), getting full (amber, from 70%: compaction is coming soon) and nearly full (red, from 85%).
    static func level(_ f: Double) -> Level { f >= 0.85 ? .nearlyFull : f >= 0.70 ? .filling : .fine }
    static func color(_ f: Double) -> Color {
        switch level(f) {
        case .fine: return UI.meterFill
        case .filling: return UI.attention
        case .nearlyFull: return UI.textDanger
        }
    }
    /// The same levels in text ink, for the percentage beside the bar.
    static func textColor(_ f: Double) -> Color {
        switch level(f) {
        case .fine: return .primary
        case .filling: return UI.textAttention
        case .nearlyFull: return UI.textDanger
        }
    }

    var body: some View {
        ZStack {
            Circle().stroke(UI.track, lineWidth: lineWidth)
            Circle().trim(from: 0, to: fraction)
                .stroke(Self.color(fraction), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.5), value: fraction)
    }
}

/// One workspace action: an icon, with its short name on the same line in an active workspace's card. A quiet fill that
/// darkens on hover; the tooltip and VoiceOver say the whole action ("Open in VS Code").
struct ActionTile: View {
    /// Some symbols draw bigger and heavier than their neighbours at the same point size (the braces fill their whole
    /// box, the copy icon is two pages): a little smaller, judged by eye, so a row of tiles reads as one size.
    static func opticalScale(_ symbol: String) -> CGFloat {
        switch symbol {
        case "curlybraces", "doc.on.doc": return 0.88
        default: return 1
        }
    }
    /// A tile's height, and an icon-only tile's least width.
    static let height: CGFloat = 28
    let symbol: String
    let help: String
    /// A short visible name beside the icon; without one the tile is the icon alone, named by its tooltip.
    var title: String? = nil
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: UI.Space.xs + UI.Space.xxs) {
                Image(systemName: symbol)
                    .font(.system(size: (title == nil ? UI.Size.body : UI.Size.caption) * Self.opticalScale(symbol), weight: .medium))
                if let title {
                    Text(title).font(.system(size: UI.Size.caption, weight: .medium)).lineLimit(1)
                }
            }
            // Its own width at least, so a name is never cut; the row shares out what is left.
            .fixedSize()
            .padding(.horizontal, title == nil ? 0 : UI.Space.s)
            .frame(width: title == nil ? Self.height : nil)
            // A 30-point target on a touch Mac (the tile draws 30 high there). Inside the stretching frame, so the
            // row still sees each tile's own width as its least and never squeezes a name.
            .touchTarget()
            .fixedSize()   // the touch target's frame would otherwise take a squeezed width
            .frame(maxWidth: .infinity, minHeight: Self.height)
            .background(RoundedRectangle(cornerRadius: UI.innerRadius, style: .continuous)
                .fill(Color.primary.opacity(hover ? UI.buttonHover : UI.rowHover)))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .foregroundStyle(hover ? AnyShapeStyle(.primary) : AnyShapeStyle(UI.textSecondary))
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Instrument: a workspace as a table row

private typealias T = UI.Instrument

/// One workspace as Overview's table row: its number, the lead agent's glyph, the name, and (two-line form) a caption
/// with the lead session's title, its subagents, model and context; the time on the right. Idle rows are the one-line
/// form: the model and ports beside the name. Every workspace in a group is drawn the same way. A click (or Return when
/// the keyboard is on it) opens it in place into its sessions, subagents and servers; its quick actions show on hover,
/// selection or while open (always on a touch Mac). Its waiting prompts sit under it.
struct OverviewWorkspaceRow: View {
    @EnvironmentObject var store: Store
    @ObservedObject var keys: OverviewKeys
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let row: OverviewRules.TableRow
    let group: OverviewRules.Group
    let now: Date
    /// The one-line form (Idle, or every row with Settings' "Active workspaces as cards" off).
    let compact: Bool
    let prompts: [OverviewPrompt]
    /// More than one prompt waits on Overview: each prompt names its agent and wait, and the ringed one has the ring.
    let severalPrompts: Bool

    private var w: Workspace { row.workspace }
    private var isOpen: Bool { keys.opened.contains(w.root) }
    private var lead: LiveSession? {
        OverviewRules.shownSessions(w, prompted: Set(prompts.compactMap { $0.session?.id }), limit: 1).first
    }

    var body: some View {
        let lead = lead
        InstrumentRow(number: row.number, glyph: glyph(lead), title: w.name, inline: compact ? inline(lead) : nil,
                      inlineLinks: compact ? portLinks : nil, caption: compact ? nil : caption(lead),
                      value: OverviewRules.rowValue(group, since: since, now: now), chevron: true, isOpen: isOpen,
                      isSelected: keys.focus.cursor == .row(w.root), compact: compact,
                      actions: AnyView(OverviewQuickActions(workspace: w)), below: below,
                      accessibilityText: spoken(lead)) {
            keys.focus.focus(row: w.root)
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { keys.toggle(w.root) }
        }
        .help("\(w.name) — \(Fmt.tilde(w.root))")
    }

    private var below: AnyView? {
        guard isOpen || !prompts.isEmpty else { return nil }
        return AnyView(VStack(alignment: .leading, spacing: 0) {
            if isOpen { WorkspaceOpenDetail(workspace: w, now: now) }
            ForEach(prompts) { p in
                OverviewPromptBlock(prompt: p, keys: keys, several: severalPrompts, now: now)
                    .id(p.id)
            }
        })
    }

    private func glyph(_ s: LiveSession?) -> RowGlyph {
        if let s { return .tool(OverviewInputs.tool(s.agent)) }
        if let p = prompts.first { return .tool(OverviewInputs.tool(p.agent)) }
        return .tool(.server)
    }

    /// When its state began: the oldest prompt's ask, the longest-running agent's start, the latest finish.
    private var since: Date? {
        switch group {
        case .needsYou:
            return prompts.map(\.asked).min() ?? w.sessions.filter(\.isWaiting).map(\.since).min()
        case .working:
            let working = OverviewInputs.working(store)
            return w.sessions.filter(working).map(\.since).min()
        case .justFinished, .idle:
            return w.sessions.isEmpty ? nil : OverviewRules.latest(w)
        }
    }

    private func model(_ s: LiveSession) -> String? {
        OverviewRules.agentModel(s.agent, model: store.contexts[s.id]?.model)
    }

    private func caption(_ s: LiveSession?) -> RowCaption {
        guard let s else {
            // A prompt whose session Dashbar doesn't read, or a workspace with only dev servers.
            if let p = prompts.first { return RowCaption(text: "\(p.agent.name) session") }
            return RowCaption(text: w.servers.first?.hint ?? Fmt.tilde(w.root), mono: !w.servers.isEmpty)
        }
        let c = OverviewRules.caption(title: s.title,
                                      subagentsRunning: w.sessions.reduce(0) { $0 + store.subagents(for: $1).running.count },
                                      account: s.account, model: model(s),
                                      context: OverviewInputs.contextPercent(store.contexts[s.id]), agents: w.sessions.count,
                                      host: HostApp.info(for: s)?.name ?? s.surface)
        return RowCaption(text: c.text, plus: c.plus, tail: c.tail)
    }

    /// The one-line form's words after the name: the model ("Opus"), or a server's command; the account first.
    private func inline(_ s: LiveSession?) -> String? {
        guard let s else {
            guard let server = w.servers.first else { return nil }
            return server.hint + " ·"
        }
        return [s.account, model(s)].compactMap { $0 }.joined(separator: " · ").nilIfEmpty
    }

    /// Up to three ports as links, then "+9".
    private var portLinks: AnyView? {
        let ports = OverviewRules.shownPorts(w.ports)
        guard !ports.shown.isEmpty else { return nil }
        return AnyView(HStack(spacing: 0) {
            ForEach(ports.shown, id: \.self) { port in PortLink(port: port) { Launcher.browse(port: port) } }
            if ports.more > 0 {
                Text(verbatim: "+\(ports.more)").font(T.Font.l2).foregroundStyle(T.text3).padding(.leading, T.Step.s2)
                    .help("Ports " + w.ports.map { ":" + String($0) }.joined(separator: ", "))
                    .accessibilityLabel("and \(ports.more) more ports")
            }
        })
    }

    private func spoken(_ s: LiveSession?) -> String {
        var parts = [w.name, group.title]
        if let s { parts.append(s.spokenTitle) }
        if compact, let m = s.flatMap(model) { parts.append(m) }
        if !w.ports.isEmpty { parts.append("ports " + w.ports.prefix(3).map(String.init).joined(separator: ", ")) }
        parts.append(OverviewRules.rowValue(group, since: since, now: now))
        parts.append(isOpen ? "open" : "closed")
        return parts.joined(separator: ", ")
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// A workspace's quick actions, in one order: the app its agent runs in, the editor, the terminal, Finder, its dev
/// server in the browser (or, with none, Copy path), then the Dashbar window.
struct OverviewQuickActions: View {
    let workspace: Workspace
    @Environment(\.openWorkspace) private var openWorkspace

    var body: some View {
        HStack(spacing: T.IconButton.spacing) {
            ForEach(HostApp.shortcuts(for: workspace, limit: 1), id: \.name) { host in
                InstrumentIconButton(symbol: "bubble.left", help: "Open in \(host.name)") { HostApp.open(host, in: workspace) }
            }
            if let editor = Launcher.editor {
                InstrumentIconButton(symbol: "chevron.left.forwardslash.chevron.right", help: "Open in \(editor.name)") {
                    Launcher.open(workspace.root, in: editor)
                }
            }
            if let term = Launcher.terminal {
                InstrumentIconButton(symbol: "terminal", help: "Open in \(term.name)") { Launcher.open(workspace.root, in: term) }
            }
            InstrumentIconButton(symbol: "folder", help: "Reveal in Finder") { Launcher.reveal(workspace.root) }
            if let port = workspace.ports.first {
                PortLink(port: port) { Launcher.browse(port: port) }
            } else {
                InstrumentIconButton(symbol: "doc.on.doc", help: "Copy path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(workspace.root, forType: .string)
                }
            }
            if let openWorkspace {
                InstrumentIconButton(symbol: "arrow.up.forward.app", help: "Show in the Dashbar window") { openWorkspace(workspace.root) }
            }
        }
    }
}

/// An open row's detail lines (22 tall, on a tree line): each session (a click goes back to it), its subagents, and
/// each dev server with its ports, memory and Stop.
struct WorkspaceOpenDetail: View {
    @EnvironmentObject var store: Store
    let workspace: Workspace
    let now: Date

    var body: some View {
        let sessions = workspace.sessions.enumerated().sorted { ($0.element.urgency, $0.offset) < ($1.element.urgency, $1.offset) }.map(\.element)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(sessions) { s in
                SessionDetailLine(session: s, now: now)
                let agents = store.subagents(for: s)
                if !agents.isEmpty { SubagentSummary(agents: agents, startsExpanded: DemoData.subagentsOpen) }
            }
            ForEach(serverGroups, id: \.first!.id) { ServerDetailLine(listeners: $0) }
        }
        .padding(.leading, T.Step.s10)
        .overlay(alignment: .leading) { Hairline(axis: .vertical) }
        .padding(.leading, T.Row.detailIndent - T.Row.belowIndent)
        .padding(.bottom, T.Step.s6)
    }

    /// One entry per server process, its ports together.
    private var serverGroups: [[Listener]] {
        var order: [Int32] = []
        var groups: [Int32: [Listener]] = [:]
        for l in workspace.servers {
            if groups[l.pid] == nil { order.append(l.pid) }
            groups[l.pid, default: []].append(l)
        }
        return order.compactMap { groups[$0]?.sorted { $0.port < $1.port } }
    }
}

/// A session in an open row: its title, then its state and how long, the account, the app it runs in and the ports it
/// opened; its context on the right. A click goes back to it; the context menu also opens its folder.
struct SessionDetailLine: View {
    @EnvironmentObject var store: Store
    let session: LiveSession
    let now: Date
    @State private var hover = false

    var body: some View {
        let host = HostApp.info(for: session)
        let editor = Launcher.editor
        Button { HostApp.open(session) } label: {
            HStack(spacing: T.Step.s6) {
                ToolGlyph(tool: OverviewInputs.tool(session.agent), size: T.Size.cellGlyph)
                (Text(session.title).foregroundStyle(T.text) + Text(verbatim: "  " + rest(host: host?.name)).foregroundStyle(state.color))
                    .font(T.Font.l2).monospacedDigit()
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: T.Step.s4)
                if let c = OverviewInputs.contextPercent(store.contexts[session.id]) {
                    Text("\(c)%").font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3)
                        .help(store.contexts[session.id]?.explanation ?? "")
                }
            }
            .frame(height: T.Row.detailLine)
            .background(RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
                .fill(hover ? T.fillHover : Color.clear).padding(.horizontal, -T.Step.s4))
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
        .accessibilityLabel(session.spokenTitle + ", " + rest(host: host?.name)
                            + (store.contexts[session.id].map { ", " + $0.accessibilityText } ?? ""))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(OpenSession.hint(session))
        .accessibilityAction(named: "Reveal in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: session.root)])
        }
    }

    private var state: (words: String, color: Color) {
        if session.isWaiting { return (session.waitingLabel, T.amber) }
        if session.isBusy { return ("Working", T.green) }
        if !store.subagents(for: session).running.isEmpty { return ("Subagents working", T.green) }
        return (session.status.capitalized, T.text3)
    }

    /// "Working 4m · Work · Terminal · runs :3000".
    private func rest(host: String?) -> String {
        let h = host ?? session.surface
        let parts = ["\(state.words) \(Fmt.ago(session.since, now: now))", session.account, session.agentNote,
                     h == session.agent.name || h == session.agentNote ? nil : h, store.spawned[session.pid]?.portsText]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }
}

/// A dev server in an open row: its command, its ports as links, its memory, and Stop (asks first).
struct ServerDetailLine: View {
    @EnvironmentObject var store: Store
    @Environment(\.touchFriendly) private var touch
    let listeners: [Listener]
    @State private var confirm = false
    @State private var hover = false

    var body: some View {
        let l = listeners[0]
        let ports = OverviewRules.shownPorts(listeners.map(\.port))
        HStack(spacing: T.Step.s6) {
            ToolGlyph(tool: .server, size: T.Size.cellGlyph)
            Text(l.hint).font(T.Font.l2Mono).foregroundStyle(T.text2).lineLimit(1).truncationMode(.middle)
            HStack(spacing: 0) {
                ForEach(ports.shown, id: \.self) { p in PortLink(port: p) { Launcher.browse(port: p) } }
                if ports.more > 0 { Text(verbatim: "+\(ports.more)").font(T.Font.l2).foregroundStyle(T.text3) }
            }
            .fixedSize()
            Spacer(minLength: T.Step.s4)
            if l.memory > 0 && !confirm {
                Text(Fmt.bytes(l.memory)).font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3).fixedSize()
                    .help("Memory this server is using")
            }
            if confirm {
                InstrumentPill(title: "Stop process", style: .danger) { store.stop(l); confirm = false }
                InstrumentIconButton(symbol: "xmark", help: "Cancel") { confirm = false }
            } else if hover || touch {
                InstrumentIconButton(symbol: "stop.circle", help: "Stop process \(l.pid) on port \(l.port)") { confirm = true }
            }
        }
        .frame(minHeight: T.Row.detailLine)
        .contentShape(Rectangle())
        .onHover { hover = $0; if !$0 { confirm = false } }
        .help("\(l.cmdline)\n\(l.cwd)\nPID \(l.pid) · \(l.address)")
        .contextMenu {
            Button("Open localhost:" + String(l.port)) { Launcher.browse(port: l.port) }
            Divider()
            Button("Stop process…", role: .destructive) { confirm = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(l.hint), ports \(listeners.map { String($0.port) }.joined(separator: ", "))")
        .accessibilityAction(named: "Stop process") { confirm = true }
    }
}

/// Dev servers outside every workspace (Docker, servers started from / or ~): one quiet line each at the table's end,
/// with the browser and Stop as quick actions. Settings → "Servers outside projects" turns them off.
struct LooseServers: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    let query: String
    var rule = true

    var body: some View {
        let groups = self.groups
        if settings.showServers || !query.isEmpty, !groups.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                GroupHeading(title: "Outside projects", count: groups.count, column: "memory", rule: rule)
                ForEach(groups, id: \.first!.id) { LooseServerRow(listeners: $0) }
            }
            .padding(.bottom, T.Group.bottom)
        }
    }

    private var groups: [[Listener]] {
        let q = query.lowercased().trimmingCharacters(in: .whitespaces)
        let port = q.hasPrefix(":") ? String(q.dropFirst()) : q
        let ls = store.looseServers.filter { l in
            q.isEmpty || l.title.lowercased().contains(q) || l.hint.lowercased().contains(q) || String(l.port).hasPrefix(port)
        }
        var order: [Int32] = []
        var groups: [Int32: [Listener]] = [:]
        for l in ls {
            if groups[l.pid] == nil { order.append(l.pid) }
            groups[l.pid, default: []].append(l)
        }
        return order.compactMap { groups[$0]?.sorted { $0.port < $1.port } }
    }
}

private struct LooseServerRow: View {
    @EnvironmentObject var store: Store
    let listeners: [Listener]
    @State private var confirm = false

    var body: some View {
        let l = listeners[0]
        let ports = OverviewRules.shownPorts(listeners.map(\.port))
        InstrumentRow(glyph: .tool(.server), title: l.title, inline: l.isDocker ? nil : l.hint,
                      inlineLinks: AnyView(HStack(spacing: 0) {
                          ForEach(ports.shown, id: \.self) { p in PortLink(port: p) { Launcher.browse(port: p) } }
                          if ports.more > 0 { Text(verbatim: "+\(ports.more)").font(T.Font.l2).foregroundStyle(T.text3) }
                      }),
                      value: l.memory > 0 ? Fmt.bytes(l.memory) : "—", isSelected: confirm, compact: true,
                      actions: AnyView(actions(l)),
                      accessibilityText: "\(l.title), \(l.hint), ports \(listeners.map { String($0.port) }.joined(separator: ", "))")
            .help("\(l.cmdline)\n\(l.cwd)\nPID \(l.pid) · \(l.address)")
    }

    @ViewBuilder private func actions(_ l: Listener) -> some View {
        if confirm {
            InstrumentPill(title: "Stop process", style: .danger) { store.stop(l); confirm = false }
            InstrumentIconButton(symbol: "xmark", help: "Cancel") { confirm = false }
        } else {
            InstrumentIconButton(symbol: "safari", help: "Open localhost:" + String(l.port)) { Launcher.browse(port: l.port) }
            InstrumentIconButton(symbol: "stop.circle", help: "Stop process \(l.pid) on port \(l.port)") { confirm = true }
        }
    }
}
