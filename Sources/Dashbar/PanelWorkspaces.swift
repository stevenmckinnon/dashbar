import SwiftUI
import AppKit

// MARK: - Workspaces as compact rows

/// A card of compact workspace rows: Overview's "Idle" group, the filtered list, and every workspace when Settings
/// turns the active cards off. Each row opens in place into its sessions, servers and actions.
struct WorkspaceList: View {
    let title: String
    let workspaces: [Workspace]
    var query = ""
    var clearQuery: () -> Void = {}
    /// "Other AI tools running", at the foot of the card.
    var chips: [String] = []

    var body: some View {
        Card(title: title, count: workspaces.count) {
            if workspaces.isEmpty && !query.isEmpty {
                HStack {
                    EmptyRow(text: "No workspaces match “\(query)”")
                    Button("Clear filter", action: clearQuery)
                        .buttonStyle(PressStyle()).font(.system(size: UI.Size.caption, weight: .medium)).foregroundStyle(UI.textInfo)
                        .linkPointer()
                }
            } else if workspaces.isEmpty {
                EmptyRow(text: "No agents or dev servers running. Start Claude Code or a dev server and it shows up here.")
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(workspaces.enumerated()), id: \.element.id) { i, w in
                        if i > 0 { RowDivider() }
                        WorkspaceRow(workspace: w, autoExpand: !query.isEmpty)
                    }
                }
            }
            if !chips.isEmpty { AgentChips(items: chips) }
        }
    }
}

/// One workspace as a compact row: its tile, name and state, its ports (or how many agents), and a disclosure chevron.
/// Opened, its sessions, dev servers and actions show under it. Its permission prompts are listed at the top of the
/// page instead, so each prompt is on screen once whether the row is open or not.
struct WorkspaceRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let workspace: Workspace
    var autoExpand = false
    @State private var expanded: Bool?

    private var isExpanded: Bool { expanded ?? autoExpand }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                ListRow(title: workspace.name, titleTruncation: .middle, chevron: .disclosure(expanded: isExpanded)) {
                    Monogram(name: workspace.name, root: workspace.root, active: workspace.isBusy, waiting: workspace.isWaiting,
                             size: UI.Row.leading)
                } caption: {
                    WorkspaceStatus(workspace: workspace)
                } trailing: {
                    trailing
                }
            }
            .buttonStyle(PressStyle())
            .help("\(workspace.name) — \(Fmt.tilde(workspace.root))")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Hides its sessions and actions" : "Shows its sessions and actions")
            if isExpanded {
                detail.transition(reduceMotion
                    ? .opacity
                    : .asymmetric(insertion: .opacity.combined(with: .offset(y: -UI.Space.xs)), removal: .opacity))
            }
        }
    }

    private func toggle() {
        let opening = !isExpanded
        // Collapsing gets out of the way faster than expanding.
        let anim: Animation? = reduceMotion ? .easeOut(duration: 0.15) : (opening ? .snappy(duration: 0.25) : .easeOut(duration: 0.15))
        withAnimation(anim) { expanded = opening }
    }

    @ViewBuilder private var trailing: some View {
        if !workspace.servers.isEmpty {
            VStack(alignment: .trailing, spacing: UI.Row.lineSpacing) {
                Text(verbatim: portsLabel).fontWeight(.medium).foregroundStyle(.primary)
                if workspace.memory > 0 {
                    // Only its dev servers' memory: the window's workspace figures add up everything else too.
                    Text(Self.serverMemory(workspace))
                        .help("Memory its dev servers are using. The Dashbar window shows the whole workspace's.")
                }
            }
        } else if !workspace.sessions.isEmpty {
            // No server to show: say what it has, so the row doesn't end in a gap.
            Text(workspace.sessions.count == 1 ? "1 agent" : "\(workspace.sessions.count) agents")
        }
    }

    /// "server 412 MB", "servers 1.2 GB".
    static func serverMemory(_ w: Workspace) -> String {
        (Set(w.servers.map(\.pid)).count > 1 ? "servers " : "server ") + Fmt.bytes(w.memory)
    }

    private var portsLabel: String {
        let p = workspace.ports
        let shown = p.prefix(2).map { ":" + String($0) }.joined(separator: " ")
        return p.count > 2 ? shown + " +\(p.count - 2)" : shown
    }

    /// Its sessions on the same lines as an active workspace's card, its servers, then the actions as icons.
    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(workspace.sessions) { SessionBlock(session: $0, showsPrompt: false) }
            ForEach(workspace.servers) { ServerRow(listener: $0, inWorkspace: true) }
            QuickActions(workspace: workspace).padding(.top, UI.Space.xs)
        }
        .padding(.leading, UI.Row.textInset)
        .padding(.bottom, UI.Space.s)
    }
}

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

/// A workspace's actions, in one order everywhere: the window (where it isn't already open), the app its agent runs in,
/// the editor, the terminal, Finder, then its dev server in the browser or, with none, Copy path.
struct QuickActions: View {
    let workspace: Workspace
    /// The detail page itself leaves out the button that opens it.
    var showDetails = true
    /// An active workspace's card: one slim row, each action's icon with a short name beside it. Where the names don't
    /// all fit, the lowest in priority (Finder, then the server or Copy path) fall back to their icon, named by tooltip.
    var labelled = false
    /// The card leaves the host button out when its one session line already names that app and opens it on a click.
    var hostTile = true
    @Environment(\.openWorkspace) private var openWorkspace

    private struct Action: Identifiable {
        enum Kind { case window, host, editor, terminal, finder, browser, copy }
        let id: String
        let kind: Kind
        let symbol: String
        /// The tooltip and VoiceOver's name: "Open in VS Code".
        let help: String
        /// The name beside the icon in the slim row; `short` where room is tight (":3000" for "localhost:3000").
        var title: String
        var short: String? = nil
        let run: () -> Void
    }

    private var actions: [Action] {
        var out: [Action] = []
        if showDetails, let openWorkspace {
            out.append(Action(id: "window", kind: .window, symbol: "chart.bar.xaxis", help: "Show in the Dashbar window",
                              title: "Dashbar") { openWorkspace(workspace.root) })
        }
        // The app the agent runs in first (Orca, T3 Code, the Claude app…): that's where its conversation is.
        for host in hostTile ? HostApp.shortcuts(for: workspace, limit: 1) : [] {
            out.append(Action(id: "host:" + host.name, kind: .host, symbol: "bubble.left", help: "Open in \(host.name)",
                              title: host.name) { HostApp.open(host, in: workspace) })
        }
        if let editor = Launcher.editor {
            // The editor's name alone ("VS Code"); the tooltip and VoiceOver still say "Open in VS Code".
            out.append(Action(id: "editor", kind: .editor, symbol: "curlybraces", help: "Open in \(editor.name)",
                              title: editor.name) { Launcher.open(workspace.root, in: editor) })
        }
        if let term = Launcher.terminal {
            out.append(Action(id: "terminal", kind: .terminal, symbol: "terminal", help: "Open in \(term.name)",
                              title: term.name) { Launcher.open(workspace.root, in: term) })
        }
        out.append(Action(id: "finder", kind: .finder, symbol: "folder", help: "Reveal in Finder", title: "Finder") {
            Launcher.reveal(workspace.root)
        })
        if let port = workspace.ports.first {
            out.append(Action(id: "browser", kind: .browser, symbol: "safari", help: "Open localhost:" + String(port),
                              title: "localhost:" + String(port), short: ":" + String(port)) { Launcher.browse(port: port) })
        } else {
            out.append(Action(id: "copy", kind: .copy, symbol: "doc.on.doc", help: "Copy path", title: "Copy path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(workspace.root, forType: .string)
            })
        }
        return out
    }

    var body: some View {
        let actions = self.actions
        if labelled {
            // The first that fits the card: every name in full, then the server's port alone, then Finder as its icon,
            // then the server or Copy path too, then icons only.
            ViewThatFits(in: .horizontal) {
                row(actions, short: false, iconOnly: [])
                row(actions, short: true, iconOnly: [])
                row(actions, short: true, iconOnly: [.finder])
                row(actions, short: true, iconOnly: [.finder, .browser, .copy])
                row(actions, short: true, iconOnly: [.window, .host, .editor, .terminal, .finder, .browser, .copy])
            }
        } else {
            row(actions, short: true, iconOnly: [.window, .host, .editor, .terminal, .finder, .browser, .copy])
        }
    }

    private func row(_ actions: [Action], short: Bool, iconOnly: Set<Action.Kind>) -> some View {
        HStack(spacing: UI.Space.xs + UI.Space.xxs) {
            ForEach(actions) { a in
                ActionTile(symbol: a.symbol, help: a.help,
                           title: iconOnly.contains(a.kind) ? nil : (short ? a.short ?? a.title : a.title), action: a.run)
            }
        }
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
