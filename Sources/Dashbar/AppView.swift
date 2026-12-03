import SwiftUI
import AppKit

/// The Dashbar window: the panel's pages and every running workspace in a sidebar, the chosen one beside it.
struct AppView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var model: AppWindowModel
    /// Snapshots render without a window to report visibility.
    var snapshot = false
    /// Filters the sidebar's workspaces and the open page, like the panel's filter.
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationSplitView {
            AppSidebar(selection: $model.page, query: $query, searchFocused: $searchFocused)
                .navigationSplitViewColumnWidth(min: 200, ideal: 228, max: 300)
        } detail: {
            AppDetail(page: model.page, query: query.trimmingCharacters(in: .whitespaces)) { model.page = $0 }
        }
        .environment(\.openWorkspace) { root in model.page = .workspace(root) }
        .frame(minWidth: AppWindow.minimumSize.width, minHeight: AppWindow.minimumSize.height)
        .background { if !snapshot { WindowVisibilityReader { store.setPanelVisible($0, surface: "window") } } }
        .onAppear { store.setPanelVisible(true, surface: "window") }
        .onDisappear { store.setPanelVisible(false, surface: "window") }
        .environment(\.inWindow, true)
        .environment(\.touchFriendly, TouchDisplay.present)
        // ⌘1…⌘6 and ⌘K are items in the app's Go menu (WindowCommands); ⌘K arrives here as a request.
        .onChange(of: model.filterRequests) { _, _ in searchFocused = true }
    }
}

/// The window's keyboard shortcuts as real menu items, so the menu bar lists them while the window is open.
/// Dashbar has no menu bar otherwise (it's an accessory app until the window opens). The panel keeps its own
/// shortcuts: as the key window it gets each key first.
struct WindowCommands: Commands {
    var body: some Commands {
        CommandMenu("Go") {
            ForEach(Array(PanelTab.allCases.enumerated()), id: \.offset) { i, t in
                Button(t.title) { AppWindow.shared.go(to: .tab(t)) }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command)
            }
            Button("History") { AppWindow.shared.go(to: .history) }
                .keyboardShortcut(KeyEquivalent(Character("\(PanelTab.allCases.count + 1)")), modifiers: .command)
            Divider()
            Button("Filter Workspaces") { AppWindow.shared.focusFilter() }
                .keyboardShortcut("k")
        }
    }
}

// MARK: - Sidebar

private struct AppSidebar: View {
    @EnvironmentObject var store: Store
    @Binding var selection: AppPage
    @Binding var query: String
    var searchFocused: FocusState<Bool>.Binding

    private var workspaces: [Workspace] { store.workspaces.filter { $0.matches(query) } }

    var body: some View {
        List(selection: Binding<AppPage?>(get: { selection }, set: { if let page = $0 { selection = page } })) {
            Section {
                ForEach(PanelTab.allCases) { t in
                    Label(t.title, systemImage: t.symbol)
                        .badge(badge(t))
                        .tag(AppPage.tab(t))
                }
                Label("History", systemImage: "chart.bar.xaxis").tag(AppPage.history)
            }
            Section("Workspaces") {
                ForEach(workspaces) { w in
                    WorkspaceSidebarRow(workspace: w).tag(AppPage.workspace(w.root))
                }
                if workspaces.isEmpty {
                    Text(store.workspaces.isEmpty ? "None running" : "None match")
                        .font(.system(size: UI.Size.body)).foregroundStyle(UI.textSecondary)
                        .selectionDisabled()
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) { SidebarSearch(query: $query, focused: searchFocused) }
        .safeAreaInset(edge: .bottom, spacing: 0) { SidebarFooter() }
    }

    private func badge(_ t: PanelTab) -> Text? {
        switch t {
        case .overview:
            // Beside Overview, where the waiting prompts and the sessions are, now that the second page is Usage.
            // An agent waiting for you outranks the count, in amber like everywhere else.
            if store.waitingCount > 0 {
                return Text("\(store.waitingCount) \(store.waitingCount == 1 ? "needs" : "need") you").foregroundStyle(UI.textAttention)
            }
            return store.sessions.isEmpty ? nil : Text("\(store.sessions.count)")
        case .agents: return nil
        case .servers:
            let n = Set(store.devListeners.map(\.pid)).count
            return n == 0 ? nil : Text("\(n)")
        case .system: return Text("CPU \(Int((store.system.cpu * 100).rounded()))%")
        case .cleanup: return store.cleanupScanned && store.cleanupTotal > 0 ? Text(Fmt.diskBytes(store.cleanupTotal)) : nil
        }
    }
}

private struct WorkspaceSidebarRow: View {
    let workspace: Workspace
    var body: some View {
        HStack(spacing: UI.Space.s) {
            Monogram(name: workspace.name, root: workspace.root, active: false, size: WindowUI.sidebarIcon)
            Text(workspace.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: UI.Space.xs)
            if workspace.isWaiting {
                // A shape, not only a colour, as on the menu bar item: the hand for "needs you", the dot for working.
                Image(systemName: "hand.raised.fill").font(.system(size: UI.Size.micro, weight: .semibold)).foregroundStyle(UI.attention)
                    .frame(width: UI.Space.m, height: UI.Space.m)
                    .accessibilityHidden(true)
            } else if workspace.isBusy {
                StatusDot(active: true, size: 6)
                    .frame(width: UI.Space.m, height: UI.Space.m)
            } else if let port = workspace.ports.first {
                Text(verbatim: ":" + String(port)).font(.system(size: UI.Size.caption).monospacedDigit()).foregroundStyle(UI.textSecondary)
            }
        }
        .help(Fmt.tilde(workspace.root))
        .accessibilityElement(children: .combine)
        .accessibilityValue(workspace.isWaiting ? "Needs you" : workspace.isBusy ? "Working" : "")
    }
}

/// The panel's filter field, at the head of the sidebar.
private struct SidebarSearch: View {
    @Binding var query: String
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: UI.Space.xs + UI.Space.xxs) {
            Image(systemName: "magnifyingglass").font(.system(size: UI.Size.body)).foregroundStyle(UI.textSecondary)
            TextField("Filter", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: UI.Size.emphasis))
                .focused(focused)
                .onExitCommand { query = "" }
            if query.isEmpty {
                Text("⌘K").font(.system(size: UI.Size.micro, weight: .medium, design: .rounded)).foregroundStyle(UI.textSecondary)
                    .padding(.horizontal, UI.Field.keyCapHorizontal).padding(.vertical, UI.Field.keyCapVertical)
                    .overlay(RoundedRectangle(cornerRadius: UI.keyCapRadius).strokeBorder(UI.strokeKeyCap))
            } else {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(UI.textSecondary) }
                    .buttonStyle(PressStyle())
                    .help("Clear filter")
                    .accessibilityLabel("Clear filter")
            }
        }
        .padding(.horizontal, UI.Space.m).padding(.vertical, UI.Space.s)
        .modifier(SearchFieldSurface())
        .padding(.horizontal, UI.Field.horizontal)
        .padding(.top, UI.Space.s).padding(.bottom, UI.Field.horizontal)
    }
}

private struct SidebarFooter: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var updater = Updater.shared

    var body: some View {
        HStack(spacing: UI.Header.spacing) {
            BrandMarkView(size: UI.Space.l)
            Text("Dashbar").font(.system(size: UI.Size.body, weight: .semibold))
            if BuildInfo.isLocal {
                Text("Local").font(.system(size: UI.Size.caption, weight: .medium)).foregroundStyle(UI.textSecondary)
                    .padding(.horizontal, UI.Pill.horizontal).padding(.vertical, UI.Space.xxs)
                    .background(Capsule().fill(UI.fillSelected))
            }
            Spacer()
            Menu {
                SettingsButton { Text("Settings…") }
                if updater.isAvailable {
                    Button("Check for Updates…") { updater.checkForUpdates() }.disabled(!updater.canCheck)
                }
                Divider()
                Button("Rescan for clean-up") { store.scanCleanup() }
                Button("Refresh now") { store.refreshNow() }
                Divider()
                Button("Welcome…") { OnboardingWindow.shared.show(store: store) }
                Button("Quit Dashbar") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "gearshape").font(.system(size: UI.Size.emphasis))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(UI.textSecondary)
            .help("Settings")
            .accessibilityLabel("Settings")
        }
        .padding(.horizontal, UI.Space.l).padding(.vertical, UI.Space.m)
    }
}

// MARK: - Detail

/// The Dashbar window's own measures, built on the panel's tokens (`UI`). The window has room the panel doesn't: wider
/// margins, a page title, and on History a heading over several labelled sections.
enum WindowUI {
    /// The detail pane's side and bottom margins.
    static let margin: CGFloat = UI.Space.xl + UI.Space.xs
    /// A page's title in the header, and a workspace's name there.
    static let pageTitle: CGFloat = 20
    /// A heading over several labelled sections (History's "Plan limits"): between the page title and a section label
    /// (`UI.Size.body`), so the two levels never compete.
    static let groupTitle: CGFloat = 16
    /// From a group heading to its first section's label: closer than `groupGap`, so the heading reads with what follows.
    static let headingGap: CGFloat = UI.Space.s
    /// Between one group of sections and the next heading: wider than `UI.sectionGap`, so groups read as groups.
    static let groupGap: CGFloat = UI.Space.xl + UI.Space.m
    /// Between side-by-side columns inside one card (History's 5-hour and Weekly).
    static let columnGap: CGFloat = UI.Space.xl + UI.Space.xs
    /// The narrowest a card may get in a grid of cards before the grid drops a column.
    static let gridMinimum: CGFloat = 290
    /// A workspace's tile in the sidebar, and on its page's header.
    static let sidebarIcon: CGFloat = 18
    static let identityIcon: CGFloat = 40

    /// A grid of sibling cards: `UI.gap` between them, as between any surfaces of one section.
    static var grid: [GridItem] { [GridItem(.adaptive(minimum: gridMinimum), spacing: UI.gap, alignment: .top)] }
}

private struct AppDetail: View {
    @EnvironmentObject var store: Store
    let page: AppPage
    let query: String
    let select: (AppPage) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UI.sectionGap) {
                if let notice = store.notice {
                    NoticeBanner(text: notice) { store.notice = nil }
                }
                content
            }
            .padding(.horizontal, WindowUI.margin)
            .padding(.bottom, WindowUI.margin)
            .frame(maxWidth: maxWidth, alignment: .topLeading)
            .frame(maxWidth: .infinity)
            .id(page)   // each page opens scrolled to the top
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var maxWidth: CGFloat {
        switch page {
        case .tab(.overview), .tab(.agents), .history, .workspace: return 1080
        case .tab: return 760
        }
    }

    private var header: some View {
        HStack(spacing: UI.Space.m) {
            switch page {
            case .tab(let t):
                PageTitle(text: t.title)
            case .history:
                PageTitle(text: "History")
            case .workspace(let root):
                if let w = store.workspaces.first(where: { $0.root == root }) {
                    WorkspaceIdentity(workspace: w, usage: store.workspaceUsage[root])
                } else {
                    PageTitle(text: URL(fileURLWithPath: root).lastPathComponent)
                }
            }
            Spacer(minLength: UI.Space.m)
            LiveControls(buttons: false)
            HeaderButtons()
        }
        .padding(.horizontal, WindowUI.margin).padding(.top, UI.Space.s).padding(.bottom, UI.Space.l)
        .frame(maxWidth: maxWidth)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .tab(.overview): OverviewPage(query: query, select: select)
        case .tab(.agents): AgentsPage(query: query)
        case .tab(.servers): ServersCard(query: query, includeProjects: true)
        case .tab(.system): SystemPage(query: query)
        case .tab(.cleanup): CleanupCard(query: query)
        case .history: HistoryPage()
        case .workspace(let root):
            if let w = store.workspaces.first(where: { $0.root == root }) {
                WorkspacePage(workspace: w)
            } else {
                GoneWorkspace(name: URL(fileURLWithPath: root).lastPathComponent) { select(.tab(.overview)) }
            }
        }
    }
}

private struct PageTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: WindowUI.pageTitle, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Pause, refresh and pin as one group: a glass capsule on macOS 26 and later, like a toolbar's buttons there.
private struct HeaderButtons: View {
    var body: some View {
        HStack(spacing: UI.Space.xs) {
            LiveButtons()
            PinButton()
        }
        .padding(.horizontal, UI.Space.xs).padding(.vertical, UI.TabTrack.inset)
        .modifier(GlassCapsule())
    }
}

private struct GlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content
        }
    }
}

private struct PinButton: View {
    @AppStorage(AppWindow.floatKey) private var floating = false
    var body: some View {
        IconButton(symbol: floating ? "pin.fill" : "pin", help: floating ? "Stop keeping on top" : "Keep on top of other windows") {
            floating.toggle()
            AppWindow.shared.applyLevel()
        }
    }
}

// MARK: - Pages

/// The summary tiles, then the workspaces grouped by state as the panel groups them (Needs you, Working, Just finished,
/// Idle: `Store.workspaceGroups`), each group a grid of cards under its label. With a filter, one flat "Workspaces" grid.
private struct OverviewPage: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let query: String
    let select: (AppPage) -> Void

    var body: some View {
        if let warning = store.formatWarning { NoticeBanner(text: warning, dismiss: nil) }
        TileRow { select(.tab($0)) }
        if query.isEmpty { grouped } else { filtered }
        let others = AgentChips.items(store.otherAgents, sessions: store.sessions)
        if !others.isEmpty, query.isEmpty {
            // Under the groups, on the labels' edge, as in the panel.
            AgentChips(items: others).padding(.horizontal, UI.cardPadding)
        }
        if !store.looseServers.isEmpty { ServersCard(query: query) }
        if settings.showWidgets, query.isEmpty, !store.claude.last24.isEmpty, store.claude.warning == nil { WidgetRow() }
    }

    /// Every permission prompt sits in the Needs you group, above its workspaces' cards; one whose workspace isn't
    /// listed still gets a Needs you section of its own, so no prompt is ever off screen.
    @ViewBuilder private var grouped: some View {
        let groups = store.workspaceGroups
        let prompts = store.permissionRequests
        let hasNeedsYou = groups.contains { $0.group == .needsYou }
        if groups.isEmpty && prompts.isEmpty {
            section(title: "Workspaces", count: nil) {
                EmptyRow(text: "No agents or dev servers running. Start Claude Code or a dev server and it shows up here.")
                    .padding(UI.cardPadding).surface()
            }
        }
        if !prompts.isEmpty, !hasNeedsYou {
            section(title: OverviewRules.Group.needsYou.title, count: prompts.count) { promptGrid(prompts) }
        }
        VStack(alignment: .leading, spacing: UI.sectionGap) {
            ForEach(groups) { g in
                section(title: g.group.title, count: g.workspaces.count) {
                    if g.group == .needsYou, !prompts.isEmpty { promptGrid(prompts) }
                    cardGrid(g.workspaces, showsState: false)
                }
                .transition(.opacity)
            }
        }
        // A workspace moving between groups fades across, keyed on which workspace is in which group (as the panel).
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2),
                   value: groups.flatMap { g in g.workspaces.map { "\(g.group.rawValue):\($0.root)" } })
    }

    @ViewBuilder private var filtered: some View {
        let workspaces = store.workspaces.filter { $0.matches(query) }
        section(title: "Workspaces", count: workspaces.count) {
            if workspaces.isEmpty {
                EmptyRow(text: store.workspaces.isEmpty
                         ? "No agents or dev servers running. Start Claude Code or a dev server and it shows up here."
                         : "No workspaces match “\(query)”")
                    .padding(UI.cardPadding).surface()
            } else {
                // No group label here, so each card's tile carries its state's dot.
                cardGrid(workspaces, showsState: true)
            }
        }
    }

    /// A label over its surfaces: `UI.labelGap` to the first, `UI.gap` between siblings.
    private func section<Content: View>(title: String, count: Int?, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: UI.labelGap) {
            SectionHeader(title: title, count: count)
            VStack(alignment: .leading, spacing: UI.gap) { content() }
        }
    }

    private func promptGrid(_ prompts: [PermissionRequest]) -> some View {
        LazyVGrid(columns: WindowUI.grid, spacing: UI.gap) {
            ForEach(prompts) { PermissionPrompt(request: $0, showsProject: true) }
        }
    }

    private func cardGrid(_ workspaces: [Workspace], showsState: Bool) -> some View {
        LazyVGrid(columns: WindowUI.grid, spacing: UI.gap) {
            ForEach(workspaces) { w in
                WorkspaceCard(workspace: w, usage: store.workspaceUsage[w.root], showsState: showsState) { select(.workspace(w.root)) }
            }
        }
    }
}

/// A workspace on the overview: who is working in it and what it costs. Opens its page. Its first line is a `ListRow`
/// (tile, name over its agents' state, chevron); its figures sit under the name.
private struct WorkspaceCard: View {
    let workspace: Workspace
    let usage: WorkspaceUsage?
    /// The tile's state dot, where no group label already says the state (the filtered list).
    var showsState = false
    let open: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: open) {
            // The row's own `UI.Row.vertical` already sits under its caption.
            VStack(alignment: .leading, spacing: UI.Space.xxs) {
                ListRow(title: workspace.name, titleTruncation: .middle, chevron: .forward, hovers: false) {
                    Monogram(name: workspace.name, root: workspace.root, active: showsState && workspace.isBusy,
                             waiting: showsState && workspace.isWaiting, size: UI.Row.leading)
                } caption: {
                    WorkspaceStatus(workspace: workspace)
                } trailing: {
                    EmptyView()
                }
                HStack(alignment: .bottom, spacing: UI.Space.l) {
                    figure("CPU", usage.map { UsageText.percent($0.cpu) + "%" })
                    figure("Memory", usage.map { Fmt.bytes($0.memory) })
                    figure("Energy", usage?.watts.map { UsageText.watts($0) + " W" })
                    Spacer(minLength: 0)
                    ForEach(workspace.ports.prefix(2), id: \.self) { port in
                        Text(verbatim: ":" + String(port))
                            .font(.system(size: UI.Size.caption, weight: .semibold, design: .rounded).monospacedDigit())
                            // Low enough not to grow the figures' line, so cards with and without a port match.
                            .padding(.horizontal, UI.Space.xs + UI.Space.xxs).padding(.vertical, UI.Space.xxs)
                            .background(Capsule().fill(UI.textInfo.opacity(0.12)))
                            .foregroundStyle(UI.textInfo)
                    }
                }
                .padding(.leading, UI.Row.textInset)
            }
            .padding(UI.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(selected: hover)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help("Show \(workspace.name)")
    }

    private func figure(_ label: String, _ value: String?) -> some View {
        VStack(alignment: .leading, spacing: UI.Space.xxs) {
            Text(label).font(.system(size: UI.Size.micro)).foregroundStyle(UI.textSecondary)
            Text(value ?? "–").font(.system(size: UI.Size.body, weight: .semibold).monospacedDigit()).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct AgentsPage: View {
    @EnvironmentObject var store: Store
    let query: String

    var body: some View {
        if let warning = store.formatWarning { NoticeBanner(text: warning, dismiss: nil) }
        // The panel's Usage tab with the window's room: two columns of tool cards, each with its workspaces and models.
        // The workspaces themselves are in the sidebar and on Overview.
        UsageTab(wide: true)
    }
}

private struct GoneWorkspace: View {
    let name: String
    let back: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: UI.cardStack) {
            Text("\(name) isn't running now").font(.system(size: UI.Size.emphasis, weight: .semibold))
            Text("Its agents have ended and its dev servers have stopped. It comes back here when either starts again.")
                .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
            Button("Back to Overview", action: back)
                .buttonStyle(PressStyle())
                .font(.system(size: UI.Size.caption, weight: .medium)).foregroundStyle(UI.textInfo)
                .linkPointer()
        }
        .padding(UI.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }
}

// MARK: - Workspace page

/// The page header for a workspace: its icon, name, state and where it lives. The pill says the state, so the tile
/// carries no dot.
private struct WorkspaceIdentity: View {
    let workspace: Workspace
    let usage: WorkspaceUsage?

    var body: some View {
        HStack(spacing: UI.Space.m) {
            Monogram(name: workspace.name, root: workspace.root, active: false, size: WindowUI.identityIcon)
            VStack(alignment: .leading, spacing: UI.Space.xxs) {
                HStack(spacing: UI.Space.s) {
                    PageTitle(text: workspace.name)
                    if !workspace.sessions.isEmpty { StatusPill(workspace: workspace).fixedSize() }
                }
                Text(subtitle).font(.system(size: UI.Size.caption).monospacedDigit()).foregroundStyle(UI.textSecondary)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
    }

    /// "~/Development/storefront-web · checkout-flow"
    private var subtitle: String {
        ([Fmt.tilde(workspace.root)] + [usage?.branch].compactMap { $0 }).joined(separator: " · ")
    }
}

/// One workspace on its own: what it costs right now and everything running in it.
private struct WorkspacePage: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    let workspace: Workspace

    var body: some View {
        let usage = store.workspaceUsage[workspace.root]
        let history = store.workspaceHistory[workspace.root] ?? WorkspaceHistory()
        WorkspaceActions(workspace: workspace)
        VStack(alignment: .leading, spacing: UI.labelGap) {
            HStack(alignment: .top, spacing: UI.gap) { metrics(usage, history) }
            // What the figures count, said once, right under them.
            Text("Counts its agents, its dev servers, everything they started (MCP servers too) and anything else running inside this folder.")
                .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, UI.cardPadding)
        }
        if !workspace.servers.isEmpty || !workspace.sessions.isEmpty {
            HStack(alignment: .top, spacing: UI.gap) {
                if !workspace.servers.isEmpty {
                    Card(title: "Dev servers", count: Set(workspace.servers.map(\.pid)).count) {
                        VStack(spacing: 0) {
                            ForEach(byProcess(workspace.servers), id: \.first!.id) { group in
                                ServerRow(listener: group[0], inWorkspace: true, extraPorts: group.dropFirst().map(\.port))
                            }
                        }
                        .frame(maxHeight: .infinity, alignment: .top)   // the card takes the taller one's height
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                if !workspace.sessions.isEmpty {
                    Card(title: "Agents", count: workspace.sessions.count) {
                        VStack(spacing: 0) {
                            ForEach(workspace.sessions) { SessionBlock(session: $0) }
                        }
                        .frame(maxHeight: .infinity, alignment: .top)
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .fixedSize(horizontal: false, vertical: true)   // both cards take the taller one's height
        }
        if let usage, !usage.processes.isEmpty {
            ProcessList(groups: usage.processes, shown: 10)
        }
        WorkspaceCleanup(root: workspace.root, name: workspace.name)
    }

    @ViewBuilder private func metrics(_ usage: WorkspaceUsage?, _ history: WorkspaceHistory) -> some View {
        let measuring = history.cpu.count < 2
        let window = Fmt.minutes(max(1, Int((Double(history.cpu.count) * settings.refreshSeconds / 60).rounded())))
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            UsageTile(title: "Uptime", value: usage?.started.map { Fmt.ago($0, now: ctx.date) } ?? "–", unit: "",
                      values: [], style: .none,
                      caption: usage?.started.map { "Since " + Self.clock($0, now: ctx.date) } ?? "Not known",
                      help: "How long its oldest dev server or agent has been running.")
        }
        UsageTile(title: "CPU", value: measuring ? "–" : UsageText.percent(usage?.cpu ?? 0), unit: measuring ? "" : "%",
                  values: history.cpu,
                  caption: measuring ? "Measuring…" : "Peak \(UsageText.percent(history.cpu.max() ?? 0))% · \(window)",
                  help: "Share of your Mac's total CPU. Peak is the highest in the last \(window).")
        let (mem, memUnit) = Fmt.bytesSplit(usage?.memory ?? 0, style: .memory)
        let count = usage?.processes.reduce(0) { $0 + $1.count } ?? 0
        UsageTile(title: "Memory", value: usage == nil ? "–" : mem, unit: usage == nil ? "" : memUnit,
                  values: history.memory, style: .line,
                  caption: count == 1 ? "1 process" : "\(count) processes",
                  help: "Memory its processes are holding, added up.")
        let watts = usage?.watts
        UsageTile(title: "Energy", value: watts.map(UsageText.watts) ?? "–", unit: watts == nil ? "" : "W",
                  values: history.watts,
                  caption: watts.map { w in
                      let avg = history.watts.reduce(0, +) / Double(max(history.watts.count, 1))
                      return WorkspaceUsage.energyWord(w) + " · avg " + UsageText.watts(avg) + " W"
                  } ?? (measuring ? "Measuring…" : "Not reported"),
                  help: "Power its processes are drawing, as macOS estimates it. Average is over the last \(window).")
    }

    /// "10:14", or "Thu 10:14" when it started on another day.
    static func clock(_ date: Date, now: Date) -> String {
        Calendar.current.isDate(date, inSameDayAs: now)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    private func byProcess(_ ls: [Listener]) -> [[Listener]] {
        var order: [Int32] = []
        var groups: [Int32: [Listener]] = [:]
        for l in ls {
            if groups[l.pid] == nil { order.append(l.pid) }
            groups[l.pid, default: []].append(l)
        }
        return order.compactMap { groups[$0]?.sorted { $0.port < $1.port } }
    }
}

/// This workspace's rebuildable folders, from the clean-up scan: each with its own Trash button, or all at once after
/// a confirm. Only ever moves them to the Trash. Hidden when the scan found nothing here. Laid out as the Clean-up tab.
private struct WorkspaceCleanup: View {
    @EnvironmentObject var store: Store
    let root: String
    let name: String
    @State private var confirmAll = false

    var body: some View {
        let items = Cleanup.items(in: root, from: store.cleanup)
        if store.cleanupScanned, !items.isEmpty {
            let total = items.reduce(0) { $0 + $1.size }
            Card(title: "Clean-up", count: nil, trailing: Fmt.diskBytes(total)) {
                VStack(spacing: 0) { ForEach(items) { CleanupRow(item: $0) } }
                HStack(alignment: .firstTextBaseline, spacing: UI.Space.s) {
                    Text(CleanupNote.text)
                        .font(.system(size: UI.Size.caption)).foregroundStyle(UI.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if confirmAll {
                        ConfirmButton(title: "Move \(items.count == 1 ? "it" : "all \(items.count)") to Trash (\(Fmt.diskBytes(total)))") {
                            for item in items { store.trash(item) }
                            confirmAll = false
                        }
                        IconButton(symbol: "xmark", help: "Cancel") { confirmAll = false }
                    } else if items.count > 1 {
                        Button("Clean up \(name)…") { confirmAll = true }
                            .buttonStyle(PressStyle())
                            .font(.system(size: UI.Size.caption, weight: .medium)).foregroundStyle(UI.textInfo)
                            .fixedSize()
                            .help("Move all \(items.count) folders here to the Trash, after you confirm")
                    }
                }
            }
        }
    }
}

/// Open the project in the agent's app, the editor, a terminal, Finder or the browser: the panel's slim action tiles
/// (`ActionTile`), each with its whole name, since the window has room for them.
private struct WorkspaceActions: View {
    let workspace: Workspace
    var body: some View {
        HStack(spacing: UI.Space.xs + UI.Space.xxs) {
            ForEach(HostApp.shortcuts(for: workspace, limit: 2), id: \.name) { host in
                tile("bubble.left", host.name, help: "Open in \(host.name)") { HostApp.open(host, in: workspace) }
            }
            if let editor = Launcher.editor {
                tile("curlybraces", "Open in \(editor.name)", help: "Open in \(editor.name)") {
                    Launcher.open(workspace.root, in: editor)
                }
            }
            if let term = Launcher.terminal {
                tile("terminal", term.name, help: "Open in \(term.name)") { Launcher.open(workspace.root, in: term) }
            }
            tile("folder", "Finder", help: "Reveal in Finder") { Launcher.reveal(workspace.root) }
            ForEach(workspace.ports.prefix(2), id: \.self) { port in
                tile("safari", "localhost:" + String(port), help: "Open localhost:" + String(port)) { Launcher.browse(port: port) }
            }
            tile("doc.on.doc", "Copy path", help: "Copy path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(workspace.root, forType: .string)
            }
            Spacer(minLength: 0)
        }
    }

    /// Its own width, not a share of the row: the window's row has room to spare.
    private func tile(_ symbol: String, _ title: String, help: String, action: @escaping () -> Void) -> some View {
        ActionTile(symbol: symbol, help: help, title: title, action: action).fixedSize()
    }
}

/// How the usage figures are written.
enum UsageText {
    /// Whole percent, or one decimal under 1% so light use doesn't read as nothing.
    static func percent(_ share: Double) -> String {
        let p = share * 100
        if p > 0, p < 1 { return String(format: "%.1f", p) }
        return "\(Int(p.rounded()))"
    }

    /// "3.1", "0.35", "<0.01": an idle workspace still draws a little, and "0.00" would read as no reading.
    static func watts(_ w: Double) -> String {
        w < 0.01 ? "<0.01" : String(format: w < 1 ? "%.2f" : w < 10 ? "%.1f" : "%.0f", w)
    }
}
