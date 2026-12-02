import SwiftUI
import AppKit

// MARK: - Servers not tied to a repo

struct ServersCard: View {
    @EnvironmentObject var store: Store
    let query: String
    /// The Servers tab lists every dev server; Overview only those outside a project (projects show theirs).
    var includeProjects = false
    @State private var showOthers = false

    var body: some View {
        let loose = (includeProjects ? store.devListeners : store.looseServers).filter { matches($0) }
        let others = store.otherListeners.filter { matches($0) }
        if !loose.isEmpty || !others.isEmpty || includeProjects {
            Card(title: includeProjects ? "Dev servers" : "Servers", count: Set(loose.map(\.pid)).count) {
                if loose.isEmpty {
                    EmptyRow(text: query.isEmpty ? "No dev servers running" : "No servers match “\(query)”")
                } else {
                    VStack(spacing: 0) {
                        ForEach(groupedByProcess(loose), id: \.first!.id) { group in
                            ServerRow(listener: group[0], extraPorts: group.dropFirst().map(\.port))
                        }
                    }
                }
                if !others.isEmpty {
                    DisclosureGroup(isExpanded: Binding(get: { showOthers || !query.isEmpty }, set: { showOthers = $0 })) {
                        VStack(spacing: 0) { ForEach(others) { ServerRow(listener: $0, compact: true) } }
                            .padding(.top, UI.Space.xs)
                    } label: {
                        Text("Other apps listening (\(others.count))").font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                    }
                }
            }
        }
    }

    private func groupedByProcess(_ ls: [Listener]) -> [[Listener]] {
        var order: [Int32] = []
        var groups: [Int32: [Listener]] = [:]
        for l in ls {
            if groups[l.pid] == nil { order.append(l.pid) }
            groups[l.pid, default: []].append(l)
        }
        return order.compactMap { groups[$0]?.sorted { $0.port < $1.port } }
    }

    private func matches(_ l: Listener) -> Bool {
        let q = query.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " :"))
        return q.isEmpty || String(l.port).hasPrefix(q) || l.title.lowercased().contains(q) || l.hint.lowercased().contains(q)
    }
}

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
