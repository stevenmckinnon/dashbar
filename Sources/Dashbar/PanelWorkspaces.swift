import SwiftUI
import AppKit

// MARK: - A session, the one way it is drawn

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

extension LiveSession {
    /// "Claude: Fix flaky invoice export test": which agent a row belongs to, for VoiceOver, unless the row already
    /// says it (a Google agent's note, or a title that is the agent's name).
    var spokenTitle: String {
        agentNote != nil || !hasOwnTitle ? title : "\(agent.name): \(title)"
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

// MARK: - Instrument: a workspace as a table row

private typealias T = UI.Instrument

/// One workspace as Overview's row: the lead agent's glyph, the name, its ports and the time. Working or waiting, a second
/// line has the lead session's title and its subagents; idle or just finished it is one line. The model and the context
/// window show when it is pointed at (a window from 70% full always does). A click (or Return when the keyboard is on it)
/// opens it in place into its sessions, subagents, servers and quick actions, which are on its right-click menu too. Its
/// waiting prompts sit under it.
struct OverviewWorkspaceRow: View {
    @EnvironmentObject var store: Store
    @ObservedObject var keys: OverviewKeys
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.touchFriendly) private var touch
    @Environment(\.openWorkspace) private var openWorkspace
    let row: OverviewRules.TableRow
    let group: OverviewRules.Group
    let now: Date
    let prompts: [OverviewPrompt]
    /// More than one prompt waits on Overview: each prompt names its agent and wait, and the ringed one has the ring.
    let severalPrompts: Bool

    private var w: Workspace { row.workspace }
    /// A render opens one with `DASHBAR_PANEL_OPEN=storefront-web`.
    private var isOpen: Bool { keys.opened.contains(w.root) || DemoData.panelOpen == w.name }
    private var lead: LiveSession? {
        OverviewRules.shownSessions(w, prompted: Set(prompts.compactMap { $0.session?.id }), limit: 1).first
    }

    var body: some View {
        let lead = lead
        let active = group == .needsYou || group == .working
        PanelRow(glyph: glyph(lead), title: w.name, links: w.ports.isEmpty ? nil : AnyView(PortLinks(ports: w.ports)),
                 caption: active ? caption(lead) : nil,
                 // Open, its sessions' lines say it.
                 detail: isOpen ? nil : AnyView(RowDetail(text: detail(lead))
                    .help(lead.flatMap { store.contexts[$0.id]?.explanation } ?? "")),
                 note: note(lead), value: since == nil ? nil : OverviewRules.rowValue(group, since: since, now: now),
                 valueColor: active ? T.text : T.text2, isOpen: isOpen, isSelected: keys.focus.cursor == .row(w.root), below: below,
                 spoken: spoken(lead)) {
            keys.focus.focus(row: w.root)
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { keys.toggle(w.root) }
        }
        .help("\(w.name) — \(Fmt.tilde(w.root))")
        .contextMenu {
            if let openWorkspace { WorkspaceMenu(workspace: w, place: " in Window") { openWorkspace(w.root) } }
        }
    }

    private var below: AnyView? {
        guard isOpen || !prompts.isEmpty else { return nil }
        return AnyView(VStack(alignment: .leading, spacing: 0) {
            if isOpen {
                WorkspaceOpenDetail(workspace: w, now: now)
                OverviewQuickActions(workspace: w)
                    .frame(minHeight: touch ? TouchSize.target : T.IconButton.size)
                    .padding(.leading, -T.Step.s6)   // the first glyph lines up with the name
                    .padding(.bottom, T.Step.s6)
            }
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

    private func caption(_ s: LiveSession?) -> PanelRow.Caption {
        // A prompt whose session Dashbar doesn't read still says whose it is.
        guard let s else { return .init(text: prompts.first.map { "\($0.agent.name) session" } ?? "") }
        let c = ReadoutRules.windowCaption(title: s.title,
                                           subagentsRunning: w.sessions.reduce(0) { $0 + store.subagents(for: $1).running.count },
                                           account: s.account)
        return .init(text: c.text, tail: c.tail)
    }

    /// "Opus · context 12%", the other agents there, the account of an idle one; a server's command when no agent is there.
    private func detail(_ s: LiveSession?) -> String {
        guard let s else { return prompts.isEmpty ? w.servers.first?.hint ?? "" : "" }
        let working = OverviewInputs.working(store)
        let others = w.sessions.filter { $0.id != s.id }.map { o in
            (tool: o.agent.name, state: ReadoutRules.agentStateWord(OverviewRules.agentState(o, now: now, working: working)))
        }
        let words = ReadoutRules.windowRowDetail(what: OverviewRules.agentModel(s.agent, model: store.contexts[s.id]?.model),
                                                 context: OverviewInputs.contextPercent(store.contexts[s.id]),
                                                 others: ReadoutRules.windowOthers(others), cpu: nil, memory: nil)
        let account = group == .needsYou || group == .working ? nil : s.account
        let all = [account, words.isEmpty ? s.agent.name : words].compactMap { $0 }.joined(separator: " · ")
        // A session with no title of its own is already called "Codex" on the line beside it.
        return account == nil && !s.hasOwnTitle && all == s.agent.name && (group == .needsYou || group == .working) ? "" : all
    }

    private func note(_ s: LiveSession?) -> AnyView? {
        ReadoutRules.windowContextNote(s.flatMap { store.contexts[$0.id]?.fraction }).map { n in
            AnyView(Text(n.text).font(T.Font.l2).monospacedDigit().foregroundStyle(n.tone == .problem ? T.red : T.amber).fixedSize())
        }
    }

    private func spoken(_ s: LiveSession?) -> String {
        var parts = [w.name, group.title]
        if let s { parts.append(s.spokenTitle) }
        parts.append(detail(s))
        if !w.ports.isEmpty { parts.append("ports " + w.ports.prefix(3).map(String.init).joined(separator: ", ")) }
        if since != nil { parts.append(OverviewRules.rowValue(group, since: since, now: now)) }
        return InstrumentSpeech.expand(parts.filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// A workspace's quick actions, in one order: the app its agent runs in, the editor, the terminal, Finder, Copy path
/// (without a dev server), then the Dashbar window.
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
            // With a dev server, its port beside the name is the way to it.
            if workspace.ports.isEmpty {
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

/// An open row's detail lines (22 tall, in line with its name): each session (a click goes back to it), its subagents, and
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

/// Dev servers outside every workspace (Docker, servers started from / or ~): one line each at the list's end, with Stop
/// when it is pointed at. Settings → "Servers outside projects" turns them off.
struct LooseServers: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    let query: String
    /// The window's Overview has no glyph column.
    var glyphs = true

    var body: some View {
        let groups = self.groups
        if settings.showServers || !query.isEmpty, !groups.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                PanelHeading(title: "Outside projects")
                ForEach(groups, id: \.first!.id) { LooseServerRow(listeners: $0, glyph: glyphs ? .tool(.server) : .none) }
            }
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
    let glyph: RowGlyph
    @State private var confirm = false

    var body: some View {
        let l = listeners[0]
        let command = l.isDocker ? "" : l.hint
        PanelRow(glyph: glyph, title: l.title, links: AnyView(PortLinks(ports: listeners.map(\.port))),
                 detail: AnyView(HStack(spacing: T.Step.s4) {
                     RowDetail(text: command)
                     StopLink(listener: l) { confirm = true }
                 }),
                 value: l.memory > 0 ? Fmt.bytes(l.memory) : nil,
                 below: confirm ? AnyView(StopQuestion(listener: l, stop: { store.stop(l); confirm = false }, cancel: { confirm = false })) : nil,
                 spoken: "\(l.title), \(l.hint), ports \(listeners.map { String($0.port) }.joined(separator: ", "))")
            .help("\(l.cmdline)\n\(l.cwd)\nPID \(l.pid) · \(l.address)")
            .contextMenu { ServerMenu(listener: l) { confirm = true } }
            .accessibilityAction(named: "Stop process") { confirm = true }
    }
}
