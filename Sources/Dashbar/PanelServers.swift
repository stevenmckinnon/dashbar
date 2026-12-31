import SwiftUI
import AppKit

private typealias T = UI.Instrument
private typealias SW = ReadoutRules.ServerWords

// MARK: - The Servers tab (Instrument)

/// One listening process: its listeners (one per port, lowest first) and who started it.
struct ServerEntry: Identifiable {
    let listeners: [Listener]
    var first: Listener { listeners[0] }
    var id: Int32 { first.pid }
    var ports: [Int] { listeners.map(\.port) }
    var outsideProjects: Bool { first.root == nil || first.isDocker }
    /// The agent whose process tree it runs in: its glyph and name. A session no longer listed reads as Claude, as the
    /// tab has always said.
    var starter: (tool: InstrumentTool, name: String, session: LiveSession?)?

    static func entries(_ ls: [Listener], sessions: [LiveSession]) -> [ServerEntry] {
        var order: [Int32] = []
        var groups: [Int32: [Listener]] = [:]
        for l in ls {
            if groups[l.pid] == nil { order.append(l.pid) }
            groups[l.pid, default: []].append(l)
        }
        return order.compactMap { pid in
            guard let g = groups[pid]?.sorted(by: { $0.port < $1.port }), let l = g.first else { return nil }
            let starter = l.startedBy.map { spid -> (InstrumentTool, String, LiveSession?) in
                guard let s = sessions.first(where: { $0.pid == spid }) else { return (.claude, "Claude", nil) }
                return (tool(s.agent), s.agent.name, s)
            }
            return ServerEntry(listeners: g, starter: starter)
        }
    }

    static func tool(_ a: SessionAgent) -> InstrumentTool {
        switch a {
        case .claude: return .claude
        case .codex: return .codex
        case .geminiCLI, .antigravityCLI, .antigravity: return .google
        case .opencode: return .opencode
        case .copilot: return .copilot
        }
    }

    func matches(_ query: String) -> Bool {
        let q = query.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " :"))
        guard !q.isEmpty else { return true }
        return listeners.contains { String($0.port).hasPrefix(q) || $0.title.lowercased().contains(q) || $0.hint.lowercased().contains(q) }
    }
}

/// The Servers tab's readout: how many servers, how many barely used, the memory they hold.
struct ServersReadout: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let dev = ServerEntry.entries(store.devListeners, sessions: store.sessions)
        let input = ReadoutRules.ServersInput(
            servers: dev.map { .init(memory: $0.first.memory, ports: $0.ports.count, barelyUsed: $0.first.isIdle, started: $0.first.started) })
        RulesReadout(readout: ReadoutRules.servers(input, now: Date()))
    }
}

/// Every dev server in one list, largest first: its name, its ports, whether it is barely used, and its memory. How long it
/// has been up and Stop… show when it is pointed at; a click opens its command, folder and process. Stop asks under the row.
/// Other apps listening are folded under them. Keys: ↑↓ select, ⏎ opens the selected row.
struct ServersTab: View {
    @EnvironmentObject var store: Store
    let query: String
    @State private var open: Int32?
    @State private var cursor: Int32?
    @State private var confirmStop: Int32?
    @State private var showOthers = false
    /// What became of the last Stop, said under the readout until the next one.
    @State private var stopNote: ServerStop.Note?
    @FocusState private var focused: Bool
    /// Snapshots only: `DASHBAR_DEMO_SERVER=open` opens the first row, `=stop` asks to stop it, `=stopped` says the
    /// first was stopped and `=running` that it is still running after Stop.
    private static let demo: String? = CommandLine.arguments.contains("--demo")
        ? ProcessInfo.processInfo.environment["DASHBAR_DEMO_SERVER"] : nil

    private func isOpen(_ e: ServerEntry, number: Int) -> Bool { open == e.id || (open == nil && Self.demo == "open" && number == 1) }
    private func asksToStop(_ e: ServerEntry, number: Int) -> Bool {
        confirmStop == e.id || (confirmStop == nil && Self.demo == "stop" && number == 1)
    }

    var body: some View {
        let dev = ServerEntry.entries(store.devListeners, sessions: store.sessions).filter { $0.matches(query) }
            .sorted { ($0.first.memory, $1.first.port) > ($1.first.memory, $0.first.port) }
        let others = ServerEntry.entries(store.otherListeners, sessions: []).filter { $0.matches(query) }
        let othersOpen = showOthers || !query.isEmpty
        let rows = dev + (othersOpen ? others : [])
        VStack(alignment: .leading, spacing: 0) {
            if let note = stopNote ?? demoNote(dev.first) {
                Text(note.words).font(T.Font.l2).foregroundStyle(note.state == .stillRunning ? T.text : T.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, T.Step.s10)
            }
            if query.isEmpty && dev.isEmpty && others.isEmpty && stopNote == nil {
                // The readout already says none are running; this says what one would show, so the space isn't blank.
                Text(ServerStop.emptyLine).font(T.Font.l2).foregroundStyle(T.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !query.isEmpty && dev.isEmpty && others.isEmpty {
                Text(ReadoutRules.noMatch("servers", query: query))
                    .font(T.Font.l2).foregroundStyle(T.text2)
            }
            ForEach(Array(dev.enumerated()), id: \.element.id) { i, e in serverRow(e, number: i + 1) }
            if !others.isEmpty {
                Disclosure(title: SW.others(others.count), isOpen: othersOpen) { showOthers.toggle() }
                    .padding(.top, dev.isEmpty ? 0 : T.Step.s16)
                    .padding(.bottom, T.Step.s4)
                if othersOpen {
                    ForEach(others) { otherRow($0) }
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(keys: [.upArrow, .downArrow, .return, .escape]) { press in
            handle(press.key, ids: rows.map(\.id)) ? .handled : .ignored
        }
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    private func serverRow(_ e: ServerEntry, number: Int) -> some View {
        let l = e.first
        let now = Date()
        let caption = ReadoutRules.serverCaption(barelyUsed: l.isIdle, startedBy: e.starter?.name, started: l.started,
                                                 command: l.hint, now: now)
        let isOpen = isOpen(e, number: number)
        let asks = asksToStop(e, number: number)
        // The project it runs in, never the session's title (that would say what the agent is doing).
        let starterWords = e.starter.map { s in l.project.map { "\(s.name) in \($0)" } ?? s.name }
        let detail = ReadoutRules.serverDetail(cmdline: l.cmdline, folder: Fmt.tilde(l.cwd), pid: l.pid, address: l.address,
                                               ports: e.ports, starter: starterWords, barelyUsed: l.isIdle)
        return PanelRow(
            glyph: .tool(e.starter?.tool ?? .server), title: l.title, links: AnyView(PortLinks(ports: e.ports)),
            quiet: l.isIdle ? SW.barelyUsed : nil,
            detail: AnyView(HStack(spacing: T.Step.s4) {
                if let up = SW.up(l.started, now: now) { RowDetail(text: up) }
                StopLink(listener: l) { confirmStop = e.id }
            }),
            value: l.memory > 0 ? Fmt.bytes(l.memory) : nil, isOpen: isOpen, isSelected: cursor == e.id,
            below: (isOpen || asks) ? AnyView(VStack(alignment: .leading, spacing: 0) {
                if asks { stopQuestion(l) }
                if isOpen { DetailLines(lines: detail, monoCount: (l.cmdline.isEmpty ? 0 : 1) + (l.cwd.isEmpty ? 0 : 1)) }
            }) : nil,
            spoken: "\(l.title), " + e.ports.map { "port \($0)" }.joined(separator: ", ") + ", \(caption)"
                + (l.memory > 0 ? ", \(Fmt.bytes(l.memory))" : "")) { open = isOpen ? nil : e.id; cursor = e.id }
        .contextMenu { ServerMenu(listener: l) { confirmStop = e.id } }
        .accessibilityAction(named: SW.open) { Launcher.browse(port: l.port) }
        .accessibilityAction(named: SW.stop) { confirmStop = e.id }
    }

    /// Another app listening: its ports in grey, and Stop.
    private func otherRow(_ e: ServerEntry) -> some View {
        let l = e.first
        let shown = OverviewRules.shownPorts(e.ports)
        let ports = shown.shown.map { ":\($0)" }.joined(separator: " ") + (shown.more > 0 ? " +\(shown.more)" : "")
        return PanelRow(
            glyph: .tool(.server), title: l.title, quiet: ports, detail: AnyView(StopLink(listener: l) { confirmStop = e.id }),
            isSelected: cursor == e.id, below: confirmStop == e.id ? AnyView(stopQuestion(l)) : nil,
            spoken: "\(l.title), " + e.ports.map { "port \($0)" }.joined(separator: ", "))
        .help("\(l.cmdline)\n\(l.cwd)\nPID \(l.pid) · \(l.address)")
        .contextMenu { Button("Stop process…", role: .destructive) { confirmStop = e.id } }
        .accessibilityAction(named: SW.stop) { confirmStop = e.id }
    }

    private func stopQuestion(_ l: Listener) -> some View {
        StopQuestion(listener: l, stop: { stop(l); confirmStop = nil }, cancel: { confirmStop = nil })
    }

    /// Stops it, then says so; a moment later, if anything still listens on its port (it ignored the request, or
    /// something started it again), says that instead. A stop that failed outright is the store's notice, not this.
    private func stop(_ l: Listener) {
        let name = l.hint.isEmpty ? l.title : l.hint
        store.stop(l)
        guard !store.listeners.contains(where: { $0.pid == l.pid }) else { stopNote = nil; return }
        let note = ServerStop.Note(name: name, port: l.port, state: .stopping)
        stopNote = note
        DispatchQueue.main.asyncAfter(deadline: .now() + ServerStop.checkAfter) {
            guard stopNote == note else { return }   // another Stop since
            stopNote = ServerStop.Note(name: name, port: l.port,
                                       state: ServerStop.after(port: l.port, listening: store.listeners.map(\.port)))
        }
    }

    private func demoNote(_ first: ServerEntry?) -> ServerStop.Note? {
        guard let first, Self.demo == "stopped" || Self.demo == "running" else { return nil }
        let l = first.first
        return ServerStop.Note(name: l.hint.isEmpty ? l.title : l.hint, port: l.port,
                               state: Self.demo == "running" ? .stillRunning : .stopped)
    }

    private func handle(_ key: KeyEquivalent, ids: [Int32]) -> Bool {
        switch key {
        case .upArrow, .downArrow:
            guard !ids.isEmpty else { return false }
            let i = cursor.flatMap { ids.firstIndex(of: $0) }
            let next = key == .downArrow ? (i.map { min($0 + 1, ids.count - 1) } ?? 0) : (i.map { max($0 - 1, 0) } ?? ids.count - 1)
            cursor = ids[next]
            return true
        case .return:
            guard let c = cursor, ids.contains(c) else { return false }
            open = open == c ? nil : c
            return true
        case .escape:
            guard confirmStop != nil || open != nil else { return false }
            if confirmStop != nil { confirmStop = nil } else { open = nil }
            return true
        default:
            return false
        }
    }
}

/// The words around stopping a server, and the empty tab's line.
enum ServerStop {
    /// How long after Stop the tab looks again: the store re-reads the ports a second after it.
    static let checkAfter: TimeInterval = 3

    enum State: Equatable { case stopping, stopped, stillRunning }

    struct Note: Equatable {
        let name: String
        let port: Int
        let state: State

        /// "Stopping node next dev on :3000…", then "Stopped node next dev on :3000.", or, when something still
        /// listens there a moment later, that it is still running and what to do.
        var words: String {
            let what = Words.middleTruncated(name, limit: 32)
            switch state {
            case .stopping: return "Stopping \(what) on :\(port)…"
            case .stopped: return "Stopped \(what) on :\(port)."
            case .stillRunning: return "Still running: \(what) on :\(port). Stop it in its own terminal, or try again."
            }
        }
    }

    /// A moment after Stop: still running while anything listens on its port (the process ignored the request, or
    /// something such as a file watcher started it again).
    static func after(port: Int, listening: [Int]) -> State { listening.contains(port) ? .stillRunning : .stopped }

    /// Under the readout while nothing listens at all.
    static let emptyLine = "Each shows its ports, memory and the agent that started it."
}

/// "Stop…" on a server's row: it only asks.
struct StopLink: View {
    let listener: Listener
    let ask: () -> Void
    var body: some View {
        InstrumentPill(title: SW.stopShort, style: .text, action: ask)
            .help("Stop process \(listener.pid) on port \(listener.port)")
    }
}

/// "Stop node next dev?" under a server's row, with the red button and Cancel.
struct StopQuestion: View {
    let listener: Listener
    let stop: () -> Void
    let cancel: () -> Void
    var body: some View {
        let q = ReadoutRules.serverStopQuestion(command: listener.hint.isEmpty ? listener.title : listener.hint, pid: listener.pid)
        ConfirmLine(question: q.question, detail: q.detail, confirm: SW.stop, cancel: SW.cancel, onConfirm: stop, onCancel: cancel)
    }
}

/// A server row's right-click menu.
struct ServerMenu: View {
    let listener: Listener
    let ask: () -> Void
    var body: some View {
        Button("Open localhost:" + String(listener.port)) { Launcher.browse(port: listener.port) }
        Divider()
        Button("Stop process…", role: .destructive, action: ask)
    }
}

/// An open row's lines, in line with its name. The first `monoCount` are literal (a command, a folder), so monospace.
struct DetailLines: View {
    let lines: [String]
    var monoCount = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                Text(line).font(i < monoCount ? T.Font.l2Mono : T.Font.l2).foregroundStyle(T.text2)
                    .lineLimit(1).truncationMode(.middle)
                    .frame(height: T.Size.l2Line + T.Step.s2)
                    .textSelection(.enabled)
            }
        }
        .padding(.bottom, T.Step.s8)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Servers not tied to a repo (the old card: Overview's loose servers and the Dashbar window)

/// One listening process as a `ListRow`: its ports leading (links to localhost), its name over what it is doing, the
/// memory it holds, then open and stop (stop asks first). `compact` is a non-dev app: grey ports, no caption, stop only.
/// `inWorkspace` is a row under its project, so the command is the title.
struct ServerRow: View {
    @EnvironmentObject var store: Store
    let listener: Listener
    var compact = false
    var inWorkspace = false
    var extraPorts: [Int] = []
    @State private var confirmStop = false
    @FocusState private var focusedAction: Int?
    @Environment(\.inWindow) private var inWindow
    @Environment(\.touchFriendly) private var touch

    /// The window has room for both, and a touch display has no hover to wait for.
    private var alwaysShowsActions: Bool { inWindow || touch }

    private var starter: LiveSession? {
        listener.startedBy.flatMap { pid in store.sessions.first { $0.pid == pid } }
    }

    /// "Barely used · started by Claude · up 3d · node next dev": status first, so truncation only eats the command.
    private var details: Text {
        var words: [String] = []
        if listener.isIdle { words.append("barely used") }
        if listener.startedBy != nil { words.append("started by Claude") }
        if let started = listener.started { words.append("up " + Fmt.ago(started)) }
        if let first = words.first { words[0] = first.prefix(1).uppercased() + first.dropFirst() }
        var parts = words.map { Text($0) }
        if listener.isIdle { parts[0] = Text("\(Image(systemName: "moon.zzz")) ") + parts[0] }
        if !inWorkspace { parts.append(Text(listener.hint).font(.system(size: UI.Size.caption, design: .monospaced))) }
        guard var line = parts.first else { return Text("") }
        for part in parts.dropFirst() { line = line + Text(" · ") + part }
        return line
    }

    /// The port chips a row shows: the first two, and how many more there are.
    static func portChips(_ ports: [Int], max: Int = 2) -> (shown: [Int], more: Int) {
        ports.count <= max ? (ports, 0) : (Array(ports.prefix(max)), ports.count - max)
    }

    private var showsMemory: Bool { listener.memory > 0 && !compact }

    private var memory: some View {
        Text(Fmt.bytes(listener.memory)).help("Memory this server is using")
    }

    private var showsCaption: Bool { !compact && (!inWorkspace || listener.isIdle || listener.startedBy != nil) }

    var body: some View {
        ListRow(title: inWorkspace ? listener.hint : listener.title, titleDesign: inWorkspace ? .monospaced : .default) {
            ports
        } caption: {
            if showsCaption { details }
        } trailing: {
            // Beside the actions where they always show; otherwise the actions take its place on hover (below).
            if alwaysShowsActions && showsMemory && !confirmStop { memory }
        } actions: { revealed in
            let shown = revealed || confirmStop || focusedAction != nil
            ZStack(alignment: .trailing) {
                if !alwaysShowsActions && showsMemory {
                    memory
                        .font(.system(size: UI.Size.caption).monospacedDigit())
                        .foregroundStyle(UI.textSecondary)
                        .opacity(shown ? 0 : 1)
                }
                actions(revealed: shown)
            }
        }
        .onHover { if !$0 && focusedAction == nil { confirmStop = false } }
        .help("\(listener.cmdline)\n\(listener.cwd)\nPID \(listener.pid) · \(listener.address)"
              + (starter.map { "\nStarted by Claude Code: \($0.name)" } ?? "")
              + (listener.isIdle ? "\nUp over an hour and barely using any CPU, so it's probably safe to stop." : ""))
        .contextMenu {
            Button("Open localhost:" + String(listener.port)) { Launcher.browse(port: listener.port) }
            Divider()
            Button("Stop process…", role: .destructive) { confirmStop = true }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Open in browser") { Launcher.browse(port: listener.port) }
        .accessibilityAction(named: "Stop process") { confirmStop = true }
    }

    /// The first two ports and "+N", as workspace rows do, so a server on many ports never pushes its name out. A dev
    /// server's ports are links (blue) to localhost; another app's are grey labels.
    private var ports: some View {
        let all = [listener.port] + extraPorts
        let chips = Self.portChips(all)
        return HStack(spacing: UI.Space.xs) {
            ForEach(chips.shown, id: \.self) { port in
                if compact {
                    PortPill(label: ":" + String(port), link: false)
                } else {
                    Button { Launcher.browse(port: port) } label: { PortPill(label: ":" + String(port), link: true) }
                        .buttonStyle(PressStyle())
                        .linkPointer()
                        .help("Open localhost:" + String(port))
                        .accessibilityLabel("Port \(port)")
                        .accessibilityHint("Opens localhost:\(port) in your browser")
                        .accessibilityAddTraits(.isLink)
                }
            }
            if chips.more > 0 {
                PortPill(label: "+\(chips.more)", link: false)
                    .help("Ports " + all.map { ":" + String($0) }.joined(separator: ", "))
                    .accessibilityLabel("and \(chips.more) more ports: " + all.dropFirst(chips.shown.count).map(String.init).joined(separator: ", "))
            }
        }
        .fixedSize()
        .accessibilityElement(children: compact ? .combine : .contain)
    }

    @ViewBuilder private func actions(revealed: Bool) -> some View {
        HStack(spacing: UI.Space.xxs) {
            if !compact {
                IconButton(symbol: "arrow.up.right.square", help: "Open localhost:" + String(listener.port)) {
                    Launcher.browse(port: listener.port)
                }
                .focused($focusedAction, equals: 0)
            }
            if confirmStop {
                ConfirmButton(title: "Stop process") { store.stop(listener); confirmStop = false }
                    .focused($focusedAction, equals: 2)
                IconButton(symbol: "xmark", help: "Cancel") { confirmStop = false }
            } else {
                IconButton(symbol: "stop.circle", help: "Stop process \(listener.pid) on port " + String(listener.port)) { confirmStop = true }
                    .focused($focusedAction, equals: 1)
            }
        }
        .opacity(revealed ? 1 : 0)
        .allowsHitTesting(revealed)
    }
}

/// A port as a small capsule: blue when it opens localhost (blue is kept for links), grey otherwise.
private struct PortPill: View {
    let label: String
    let link: Bool
    var body: some View {
        Text(verbatim: label)
            .font(.system(size: UI.Size.caption, weight: .semibold, design: .rounded).monospacedDigit())
            .padding(.horizontal, UI.Space.xs + UI.Space.xxs).padding(.vertical, UI.Space.xxs)
            .background(Capsule().fill((link ? UI.textInfo : Color.secondary).opacity(link ? 0.12 : 0.14)))
            .foregroundStyle(link ? UI.textInfo : UI.textSecondary)
    }
}
