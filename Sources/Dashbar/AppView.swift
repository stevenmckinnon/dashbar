import SwiftUI
import AppKit

private typealias T = UI.Instrument
private typealias W = UI.Instrument.Window
private typealias WW = ReadoutRules.WindowWords

/// The Dashbar window (the "Instrument" design): a sidebar of pages and running workspaces, and the chosen page beside
/// it under its own toolbar. No cards: hairlines and alignment group things, as in the panel. The page's toolbar and the
/// sidebar's top row sit under the transparent title bar (`AppWindow.configureChrome`).
struct AppView: View {
    @EnvironmentObject var store: Store
    @ObservedObject var model: AppWindowModel
    /// Snapshots render without a window to report visibility.
    var snapshot = false
    /// Filters the sidebar's workspaces and the open page, like the panel's filter.
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            AppSidebar(selection: $model.page, query: $query, searchFocused: $searchFocused)
                .frame(width: W.sidebarWidth)
            Hairline(axis: .vertical)
            AppDetail(page: model.page, query: query.trimmingCharacters(in: .whitespaces), filterFocused: searchFocused) {
                model.page = $0
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .background(T.panel)
        .environment(\.openWorkspace) { root in model.page = .workspace(root) }
        // Inside the title bar's safe area, which the view then draws under: the minimum less the toolbar's 52.
        .frame(minWidth: AppWindow.minimumSize.width, minHeight: AppWindow.minimumSize.height - W.toolbarHeight)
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

// MARK: - Counts in words (panel header and window toolbar)

/// "1 needs you" amber, "2 working" green, "5 idle" or "Paused" tertiary: `ReadoutRules.headerCounts` drawn, so the
/// panel's header, the window's toolbar and the readouts never disagree.
struct InstrumentHeaderCounts: View {
    let counts: [HeaderCount]

    var body: some View {
        HStack(spacing: T.barGap) {
            ForEach(Array(counts.enumerated()), id: \.offset) { _, c in
                switch c.tone {
                case .needsYou:
                    Text(c.text).font(T.Font.l2Medium).foregroundStyle(T.amber)
                        .help("An agent has stopped to ask for permission or an answer")
                case .working:
                    Text(c.text).font(T.Font.l2Medium).foregroundStyle(T.green)
                case .neutral, .problem:
                    Text(c.text).font(T.Font.l2).foregroundStyle(T.text3)
                }
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
    }
}

// MARK: - What the sidebar and the table say about a workspace

@MainActor enum WindowFacts {
    /// Each workspace's state group, by root.
    static func groups(_ store: Store) -> [String: OverviewRules.Group] {
        var out: [String: OverviewRules.Group] = [:]
        for g in store.workspaceGroups { for w in g.workspaces { out[w.root] = g.group } }
        return out
    }

    /// The session a row leads with: one with a prompt first, then the most urgent (`OverviewRules.shownSessions`).
    static func lead(_ w: Workspace, prompts: [OverviewPrompt]) -> LiveSession? {
        OverviewRules.shownSessions(w, prompted: Set(prompts.compactMap { $0.session?.id }), limit: 1).first
    }

    static func tool(_ w: Workspace, lead: LiveSession?, prompts: [OverviewPrompt]) -> InstrumentTool {
        if let lead { return OverviewInputs.tool(lead.agent) }
        if let p = prompts.first { return OverviewInputs.tool(p.agent) }
        return .server
    }

    /// When its state began: the oldest prompt's ask, the longest-running agent's start, the latest finish (as the
    /// panel's row counts it).
    static func since(_ w: Workspace, _ g: OverviewRules.Group, prompts: [OverviewPrompt], store: Store) -> Date? {
        switch g {
        case .needsYou:
            return prompts.map(\.asked).min() ?? w.sessions.filter(\.isWaiting).map(\.since).min()
        case .working:
            return w.sessions.filter(OverviewInputs.working(store)).map(\.since).min()
        case .justFinished, .idle:
            return w.sessions.isEmpty ? nil : OverviewRules.latest(w)
        }
    }

    /// Today's figures across tools, as the Usage tab's readout counts them.
    static func usageToday(_ store: Store, showCost: Bool, now: Date) -> ReadoutRules.UsageInput {
        let services = store.usageServices(settings: AppSettings.shared,
                                           antigravityInstalled: AntigravitySettings.shared.status.isInstalled)
        let tools = services.map { s -> UsageRules.ToolToday in
            let day = s.summary.period(.today)
            guard s.summary.found else { return UsageRules.ToolToday(name: UsagePanelModel.tool(s.service).name) }
            return UsageRules.ToolToday(name: UsagePanelModel.tool(s.service).name, tokens: day.totals.total,
                                        cost: s.planBilled ? 0 : day.cost, sessions: s.summary.sessionsToday,
                                        subagentTokens: day.subagentTokens, hours: s.summary.last24)
        }
        return UsageRules.readoutInput(tools: tools, limits: [], showCost: showCost, now: now)
    }
}

// MARK: - Dragging the window by its top row

/// The sidebar's top row and the toolbar's empty space move the window, and a double-click there does what the
/// title bar's would (System Settings → Desktop & Dock).
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
                case "Minimize": window.miniaturize(nil)
                case "None": break
                default: window.zoom(nil)
                }
            } else {
                window.performDrag(with: event)
            }
        }
    }
}

// MARK: - Sidebar

private struct AppSidebar: View {
    @EnvironmentObject var store: Store
    @AppStorage(CostLine.showKey) private var showCost = true
    @Binding var selection: AppPage
    @Binding var query: String
    var searchFocused: FocusState<Bool>.Binding

    var body: some View {
        let workspaces = store.workspaces.filter { $0.matches(query) }
        VStack(alignment: .leading, spacing: 0) {
            // The traffic lights' row.
            WindowDragArea().frame(height: W.toolbarHeight)
            SidebarFilter(query: $query, focused: searchFocused)
                .padding(.horizontal, W.sidebarInset)
                .padding(.bottom, T.Step.s8)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(PanelTab.allCases.enumerated()), id: \.element) { i, t in
                        SidebarRow(selected: selection == .tab(t), help: "\(t.title) (⌘\(i + 1))") { selection = .tab(t) } content: {
                            pageLabel(t.title, symbol: t.symbol)
                            count(t)
                        }
                    }
                    SidebarRow(selected: selection == .history, help: "History (⌘\(PanelTab.allCases.count + 1))") {
                        selection = .history
                    } content: {
                        pageLabel("History", symbol: "chart.bar.xaxis")
                    }
                    HStack(spacing: T.Step.s6) {
                        Text(WW.workspaces).font(T.Font.l2Bold).foregroundStyle(T.text3)
                        Spacer(minLength: 0)
                        if !workspaces.isEmpty {
                            Text(verbatim: "\(workspaces.count)").font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3)
                        }
                    }
                    .padding(.horizontal, W.sidebarRowPadding)
                    .frame(height: W.sidebarRow)
                    .padding(.top, W.sectionTop)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let groups = WindowFacts.groups(store)
                        let prompts = OverviewInputs.prompts(store)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(workspaces) { w in
                                let ps = prompts.filter { $0.root == w.root }
                                SidebarWorkspaceRow(workspace: w, group: groups[w.root] ?? .idle, prompts: ps,
                                                    selected: selection == .workspace(w.root), now: ctx.date) {
                                    selection = .workspace(w.root)
                                }
                            }
                        }
                    }
                    if workspaces.isEmpty {
                        Text(store.workspaces.isEmpty ? WW.noneRunning : WW.noneMatch)
                            .font(T.Font.l2).foregroundStyle(T.text3)
                            .padding(.horizontal, W.sidebarRowPadding)
                            .frame(height: W.sidebarRow)
                    }
                }
                .padding(.horizontal, W.sidebarInset)
                .padding(.bottom, T.Step.s8)
            }
            .scrollIndicators(.automatic)
            SidebarFooter()
        }
        .background(W.sidebar)
    }

    private func pageLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: T.Step.s8) {
            Image(systemName: symbol).font(.system(size: T.Size.glyph)).foregroundStyle(T.text3)
                .frame(width: W.sidebarIcon).accessibilityHidden(true)
            Text(title).font(T.Font.l3).foregroundStyle(T.text).lineLimit(1)
            Spacer(minLength: T.Step.s4)
        }
    }

    /// Beside each page, what is on it now: who needs you (or how many agents), today's tokens, servers, CPU,
    /// rebuildable caches.
    @ViewBuilder private func count(_ t: PanelTab) -> some View {
        switch t {
        case .overview:
            let counts = ReadoutRules.headerCounts(OverviewInputs.input(store, now: Date()), showsIdle: false)
            if let needs = counts.first(where: { $0.tone == .needsYou }) {
                Text(needs.text).font(T.Font.l2).foregroundStyle(T.amber).lineLimit(1).fixedSize()
            } else if !store.sessions.isEmpty {
                countText("\(store.sessions.count)")
            }
        case .agents:
            let tokens = WindowFacts.usageToday(store, showCost: showCost, now: Date()).tokensToday
            if tokens > 0 { countText(Fmt.tokens(tokens)) }
        case .servers:
            let n = Set(store.devListeners.map(\.pid)).count
            if n > 0 { countText("\(n)") }
        case .system:
            countText("CPU \(Int((store.system.cpu * 100).rounded()))%")
        case .cleanup:
            if store.cleanupScanned && store.cleanupTotal > 0 { countText(Fmt.diskBytes(store.cleanupTotal)) }
        }
    }

    private func countText(_ s: String) -> some View {
        Text(s).font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3).lineLimit(1).fixedSize()
    }
}

/// A sidebar row: 28 tall, inset 10, the press fill when selected and the hover fill under the pointer.
private struct SidebarRow<Content: View>: View {
    let selected: Bool
    var help: String = ""
    let action: () -> Void
    @ViewBuilder var content: Content
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: T.Step.s6) { content }
                .padding(.horizontal, W.sidebarRowPadding)
                .frame(height: W.sidebarRow)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: W.sidebarRadius, style: .continuous)
                    .fill(selected ? T.fillPress : hover ? T.fillHover : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A running workspace: its lead agent's glyph, its name, how long it has waited or run (or its ports), and a dot in
/// its state's colour (amber needs you, green working, none idle).
private struct SidebarWorkspaceRow: View {
    @EnvironmentObject var store: Store
    let workspace: Workspace
    let group: OverviewRules.Group
    let prompts: [OverviewPrompt]
    let selected: Bool
    let now: Date
    let action: () -> Void

    var body: some View {
        let lead = WindowFacts.lead(workspace, prompts: prompts)
        let since = WindowFacts.since(workspace, group, prompts: prompts, store: store)
        let value = ReadoutRules.sidebarValue(group, prompts: prompts.count, since: since, ports: workspace.ports, now: now)
        SidebarRow(selected: selected, help: "\(workspace.name) — \(Fmt.tilde(workspace.root))", action: action) {
            ToolGlyph(tool: WindowFacts.tool(workspace, lead: lead, prompts: prompts))
                .frame(width: W.sidebarIcon)
            Text(workspace.name).font(T.Font.l3).foregroundStyle(T.text).lineLimit(1).truncationMode(.middle)
                .padding(.leading, T.Step.s2)
            Spacer(minLength: T.Step.s4)
            if !value.isEmpty {
                Text(value).font(group == .needsYou || group == .working ? T.Font.l2 : T.Font.l1Mono).monospacedDigit()
                    .foregroundStyle(group == .needsYou ? T.amber : T.text3)
                    .lineLimit(1).fixedSize()
            }
            if group == .needsYou || group == .working {
                Circle().fill(group == .needsYou ? T.amber : T.green)
                    .frame(width: W.stateDot, height: W.stateDot)
                    .padding(.leading, T.Step.s2)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel(workspace.name)
        .accessibilityValue([group == .needsYou ? "Needs you" : group == .working ? "Working" : nil, value.isEmpty ? nil : value]
            .compactMap { $0 }.joined(separator: ", "))
    }
}

/// The filter at the head of the sidebar: it narrows the workspaces and the open page, as the panel's does. ⌘K.
private struct SidebarFilter: View {
    @Binding var query: String
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: T.Step.s6) {
            Image(systemName: "magnifyingglass").font(.system(size: T.Size.glyph)).foregroundStyle(T.text3)
                .accessibilityHidden(true)
            TextField(WW.filter, text: $query)
                .textFieldStyle(.plain)
                .font(T.Font.l3)
                .foregroundStyle(T.text)
                .focused(focused)
                .onExitCommand { query = "" }
                .accessibilityLabel("Filter workspaces")
            if query.isEmpty {
                Text("⌘K").font(T.Font.l1).foregroundStyle(T.text3).accessibilityHidden(true)
            } else {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: T.Size.glyph)).foregroundStyle(T.text3)
                }
                .buttonStyle(PressStyle())
                .touchTarget()
                .help("Clear filter")
                .accessibilityLabel("Clear filter")
            }
        }
        .padding(.horizontal, W.sidebarRowPadding)
        .frame(height: W.filterHeight)
        .background(RoundedRectangle(cornerRadius: W.sidebarRadius, style: .continuous).fill(T.inset))
    }
}

/// "Dashbar", the Local marker on a local build, the version, and the gear's menu (as the panel's footer has it).
private struct SidebarFooter: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var updater = Updater.shared
    @AppStorage(Notifier.defaultsKey) private var notify = true

    var body: some View {
        HStack(spacing: T.Step.s8) {
            BrandMarkView(size: W.sidebarIcon)
            Text("Dashbar").font(T.Font.l3Bold).foregroundStyle(T.text).lineLimit(1).fixedSize()
            if BuildInfo.isLocal {
                Text("Local").font(T.Font.l1).foregroundStyle(T.text2)
                    .padding(.horizontal, T.Pill.localHorizontal)
                    .padding(.vertical, T.Pill.localVertical)
                    .overlay(Capsule().strokeBorder(T.hairStrong, lineWidth: T.hairline))
                    .fixedSize()
                    .help("A local build, not the installed release")
            }
            Spacer(minLength: T.Step.s4)
            Text(BuildInfo.version).font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3)
                .lineLimit(1).truncationMode(.middle)
                .help("Version \(BuildInfo.version)")
            gear
        }
        .padding(.leading, W.sidebarInset + W.sidebarRowPadding)
        .padding(.trailing, W.sidebarInset)
        .frame(height: W.footerHeight)
        .overlay(alignment: .top) { Hairline() }
    }

    private var gear: some View {
        Menu {
            SettingsButton { Text("Settings…") }
            Divider()
            Toggle("Notify when an agent finishes", isOn: $notify)
                .onChange(of: notify) { _, on in if on { NotificationPermission.shared.request() } }
            Divider()
            if updater.isAvailable {
                Button("Check for Updates…") { updater.checkForUpdates() }.disabled(!updater.canCheck)
                Divider()
            }
            Button("Rescan for clean-up") { store.scanCleanup() }
            Button("Refresh now") { store.refreshNow() }
            Divider()
            Button("Welcome…") { OnboardingWindow.shared.show(store: store) }
            Button("Quit Dashbar") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "gearshape").font(.system(size: T.IconButton.barGlyph))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: T.IconButton.size, height: T.IconButton.size)
        .touchTarget()
        .foregroundStyle(T.text3)
        .help("Settings")
        .accessibilityLabel("Settings")
    }
}

// MARK: - Toolbar

/// 52 tall under the title bar, a hairline under it: the page's title (a workspace's path and branch under its name),
/// the counts in words, then pause, refresh and keep on top.
private struct WindowToolbar: View {
    @EnvironmentObject var store: Store
    @Environment(\.touchFriendly) private var touch
    @AppStorage(AppWindow.floatKey) private var floating = false
    let page: AppPage

    var body: some View {
        HStack(spacing: T.barGap) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(W.titleFont).foregroundStyle(T.text).lineLimit(1).truncationMode(.middle)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).font(T.Font.l1Mono).foregroundStyle(T.text3).lineLimit(1).truncationMode(.middle)
                }
            }
            .help(subtitle ?? "")
            Spacer(minLength: T.Step.s8)
            InstrumentHeaderCounts(counts: ReadoutRules.headerCounts(OverviewInputs.input(store, now: Date())))
            HStack(spacing: touch ? 0 : T.Step.s2) {
                InstrumentIconButton(symbol: store.paused ? "play.fill" : "pause.fill",
                                     help: store.paused ? "Resume live updates" : "Pause live updates",
                                     glyph: T.IconButton.barGlyph, pressed: store.paused, color: T.text3) {
                    store.paused.toggle()
                    if !store.paused { store.refreshNow() }
                }
                InstrumentIconButton(symbol: "arrow.clockwise", help: "Refresh now", glyph: T.IconButton.barGlyph, color: T.text3) {
                    store.refreshNow()
                }
                InstrumentIconButton(symbol: floating ? "pin.fill" : "pin",
                                     help: floating ? "Stop keeping on top" : "Keep on top of other windows",
                                     glyph: T.IconButton.barGlyph, pressed: floating, color: T.text3) {
                    floating.toggle()
                    AppWindow.shared.applyLevel()
                }
            }
            // The last glyph lines up with the page's edge, its hover fill reaching into the margin.
            .padding(.trailing, -T.Step.s6)
        }
        .padding(.horizontal, W.margin)
        .frame(height: W.toolbarHeight)
        .background(WindowDragArea())
        .overlay(alignment: .bottom) { Hairline() }
    }

    private var workspace: Workspace? {
        if case .workspace(let root) = page { return store.workspaces.first { $0.root == root } }
        return nil
    }

    private var title: String {
        switch page {
        case .tab(let t): return t.title
        case .history: return "History"
        case .workspace(let root): return workspace?.name ?? URL(fileURLWithPath: root).lastPathComponent
        }
    }

    /// "~/Development/storefront-web · checkout-flow" on a workspace's page.
    private var subtitle: String? {
        guard case .workspace(let root) = page else { return nil }
        return ([Fmt.tilde(root)] + [store.workspaceUsage[root]?.branch].compactMap { $0 }).joined(separator: " · ")
    }
}

// MARK: - Detail

/// The Dashbar window's own measures for the pages still built from the older parts (History, a workspace's page),
/// on the panel's tokens (`UI`).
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
    let filterFocused: Bool
    let select: (AppPage) -> Void

    var body: some View {
        VStack(spacing: 0) {
            WindowToolbar(page: page)
            if let notice = store.notice {
                NoticeBanner(text: notice) { store.notice = nil }
                    .padding(.horizontal, W.margin).padding(.top, T.Step.s12)
            }
            content
                .id(page)   // each page opens scrolled to the top
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .tab(.overview):
            ScrollView { WindowOverviewPage(query: query, filterFocused: filterFocused, select: select).pageWidth() }
        case .tab(.agents):
            ScrollView { WindowUsagePage().pageWidth() }
        case .tab(.servers):
            ScrollView {
                InstrumentPage { ServersReadout() } content: { ServersTab(query: query) }.pageWidth()
            }
        case .tab(.system):
            ScrollView {
                InstrumentPage { SystemReadout() } content: { SystemTab(query: query) }.pageWidth()
            }
        case .tab(.cleanup):
            ScrollView {
                InstrumentPage { CleanupReadout(query: query) } content: { CleanupTab(query: query) }.pageWidth()
            }
        case .history:
            legacy { HistoryPage() }
        case .workspace(let root):
            legacy {
                if let w = store.workspaces.first(where: { $0.root == root }) {
                    WorkspaceDetailPage(workspace: w)
                } else {
                    GoneWorkspace(name: URL(fileURLWithPath: root).lastPathComponent) { select(.tab(.overview)) }
                }
            }
        }
    }

    /// History and a workspace's page, as they plug in: their own sections in a column at the page's margin.
    private func legacy<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: UI.sectionGap) { content() }
                .padding(.horizontal, W.margin)
                .padding(.vertical, W.margin)
                .frame(maxWidth: W.pageMax + 2 * W.margin, alignment: .topLeading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private extension View {
    /// A page's content: the full width up to `W.pageMax`, left-aligned on a very wide window.
    func pageWidth() -> some View {
        frame(maxWidth: W.pageMax + 2 * W.margin, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, W.margin)
    }

    /// A panel readout (which draws its own 16 gutter and a hairline the full width under it) at the page's 24 margin,
    /// its hairline cut to the content's edges.
    func windowReadout() -> some View {
        mask(Rectangle().padding(.horizontal, T.gutter))
            .padding(.horizontal, W.margin - T.gutter)
    }
}

/// One of the panel's tabs on a page: its readout across the top, then its table in one column.
private struct InstrumentPage<Top: View, Content: View>: View {
    @ViewBuilder var top: Top
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            top.windowReadout()
            content
                .frame(maxWidth: W.column, alignment: .topLeading)
                .padding(.horizontal, W.margin)
        }
    }
}

// MARK: - Overview

/// The window's Overview: the readout (`ReadoutRules.windowOverview`) with its countdown ruler while a prompt waits,
/// then the workspaces as one wide table grouped by state exactly as the panel groups, counts and folds them
/// (`OverviewRules.table`), each prompt under its row with its buttons beside the command (`PromptFocus` decides which
/// one the keys answer), dev servers outside every workspace, then the plan limits and today's figures.
private struct WindowOverviewPage: View {
    @EnvironmentObject var store: Store
    @StateObject private var keys = OverviewKeys()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var focusScope
    let query: String
    let filterFocused: Bool
    let select: (AppPage) -> Void
    @State private var width: CGFloat = W.size.width - W.sidebarWidth - 2 * W.margin

    private var filtering: Bool { !query.isEmpty }

    var body: some View {
        let prompts = OverviewInputs.prompts(store)
        let table = OverviewRules.table(store.workspaceGroups, prompts: prompts.map(\.tablePrompt), query: query,
                                        idleOpened: keys.idleOpened, working: OverviewInputs.working(store))
        let signature = prompts.map { "\($0.id):\($0.clamped)" }
        let cols = WindowColumns(width: width)
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                WindowOverviewReadout().padding(.horizontal, W.margin - T.gutter)
                if let warning = store.formatWarning { WarningLine(text: warning).padding(.horizontal, W.margin - T.gutter) }
                VStack(alignment: .leading, spacing: 0) {
                    columnHeader(cols, table: table)
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        VStack(alignment: .leading, spacing: 0) {
                            if table.groups.isEmpty { empty }
                            ForEach(Array(table.groups.enumerated()), id: \.element.id) { i, g in
                                group(g, rule: i > 0, prompts: prompts, cols: cols, now: ctx.date)
                            }
                        }
                    }
                    LooseServers(query: query, rule: !table.groups.isEmpty)
                    alsoRunning
                    if !filtering { WindowLowerBand(width: width, select: select) }
                }
                .padding(.horizontal, W.margin)
                .onGeometryChange(for: CGFloat.self) { $0.size.width - 2 * W.margin } action: { width = $0 }
            }
            .background { shortcuts(table: table, prompts: prompts, proxy: proxy) }
        }
        .focusScope(focusScope)
        .environment(\.promptFocusScope, focusScope)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2),
                   value: table.groups.flatMap { g in g.rows.map { "\(g.group.rawValue):\($0.id)" } })
        .onChange(of: signature, initial: true) { _, _ in keys.focus.update(prompts: prompts.map(\.focusPrompt), now: Date()) }
    }

    /// "#  Workspace · 6 · 7 sessions  Agent  For  Context  Subagents  Server  CPU  Memory  Energy", 22 tall between
    /// hairlines.
    private func columnHeader(_ cols: WindowColumns, table: OverviewRules.Table) -> some View {
        HStack(spacing: 0) {
            Text("#").frame(width: T.Row.number, alignment: .leading)
            Text(ReadoutRules.windowTableHeading(workspaces: table.matched, sessions: store.sessions.count))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            cols.trailing(agent: Text(WW.agent), forTime: Text(WW.forTime), context: Text(WW.context),
                          subagents: Text(WW.subagents), server: Text(WW.server), cpu: Text(WW.cpu),
                          memory: Text(WW.memory), energy: Text(WW.energy), header: true)
        }
        .font(T.Font.l1).foregroundStyle(T.text3)
        .frame(height: W.columnHeader)
        .overlay(alignment: .top) { Hairline() }
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func group(_ g: OverviewRules.TableGroup, rule: Bool, prompts: [OverviewPrompt], cols: WindowColumns,
                                    now: Date) -> some View {
        let tone: GroupTone = g.group == .needsYou ? .needsYou : g.group == .working ? .working : .plain
        VStack(alignment: .leading, spacing: 0) {
            GroupHeading(title: g.group.title, count: g.count, tone: tone, rule: rule)
            ForEach(g.rows.prefix(g.rows.count - g.hidden)) { row in
                WindowOverviewRow(keys: keys, row: row, group: g.group, now: now, cols: cols,
                                  prompts: row.prompts.compactMap { p in prompts.first { $0.id == p.id } },
                                  severalPrompts: prompts.count > 1) {
                    keys.focus.focus(row: row.id)
                    select(.workspace(row.id))
                }
                .id(row.id)
            }
            if g.foldShown {
                InstrumentRow(title: OverviewRules.idleFoldTitle(hidden: g.hidden, opened: keys.idleOpened), chevron: true,
                              isOpen: keys.idleOpened, isSelected: keys.focus.cursor == .row(OverviewRules.foldStop), compact: true,
                              accessibilityText: keys.idleOpened ? "Show fewer idle workspaces" : "\(g.hidden) more idle workspaces") {
                    toggleFold()
                }
                .padding(.leading, T.Row.glyph)
                .id(OverviewRules.foldStop)
            }
        }
        .padding(.bottom, T.Group.bottom)
    }

    private func toggleFold() {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { keys.idleOpened.toggle() }
    }

    @ViewBuilder private var empty: some View {
        if filtering {
            Text("No workspaces match “\(query)”").font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1)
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

    /// ↑ ↓ move through rows, prompts and the fold row; Return opens the row's page or allows the ringed prompt once,
    /// Delete denies it, ⌘O opens its session. None of them while the filter has the keyboard.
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
        if case .openRow(let id) = action, id != OverviewRules.foldStop {
            // In the window a row opens its workspace's page.
            select(.workspace(id))
            return
        }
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

/// The window's Overview readout, ticking as the panel's does: every tenth of a second while a prompt's countdown
/// runs (every second under Reduce Motion, without the tenths), every second otherwise. Cell notes ("of 3") are drawn
/// as the value's quiet unit.
private struct WindowOverviewReadout: View {
    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let counting = !store.paused && !store.permissionRequests.isEmpty
        TimelineView(.periodic(from: .now, by: counting && !reduceMotion ? 0.1 : 1)) { ctx in
            InstrumentReadout(readout: readout(ctx.date))
        }
    }

    private func readout(_ now: Date) -> Readout {
        var r = ReadoutRules.windowOverview(OverviewInputs.input(store, now: now), now: now)
        if reduceMotion { r.figure.tenths = nil }
        r.cells = r.cells.map { c in
            var c = c
            if c.unit == nil, let note = c.note { c.unit = note; c.note = nil }
            return c
        }
        return r
    }
}

/// Which optional columns the table has room for (`ReadoutRules.windowColumns`), and the trailing columns laid out.
private struct WindowColumns {
    var cpu = true
    var energy = true

    init(width: CGFloat) {
        let g = W.columnGap
        let fixed = T.Row.number + T.Row.glyph + (W.agentColumn + g) + (W.forColumn + g) + (W.contextColumn + g)
            + (W.subagentsColumn + g) + (W.serverColumn + g) + (W.memoryColumn + g)
        let fit = ReadoutRules.windowColumns(content: width, fixed: fixed, cpu: W.cpuColumn + g, energy: W.energyColumn + g,
                                             minWorkspace: W.workspaceMin)
        cpu = fit.cpu
        energy = fit.energy
    }

    /// The columns after the Workspace column, each its fixed width with the gap before it. The Agent column reads
    /// left-aligned; the figures are right-aligned.
    @ViewBuilder func trailing<A: View, F: View, C: View, S: View, V: View, P: View, M: View, E: View>(
        agent: A, forTime: F, context: C, subagents: S, server: V, cpu: P, memory: M, energy: E, header: Bool = false
    ) -> some View {
        agent.frame(width: W.agentColumn, alignment: .topLeading).padding(.leading, W.columnGap)
        forTime.frame(width: W.forColumn, alignment: .topTrailing).padding(.leading, W.columnGap)
        context.frame(width: W.contextColumn, alignment: .topTrailing).padding(.leading, W.columnGap)
        subagents.frame(width: W.subagentsColumn, alignment: .topTrailing).padding(.leading, W.columnGap)
        server.frame(width: W.serverColumn, alignment: .topTrailing).padding(.leading, W.columnGap)
        metrics(cpu: cpu, memory: memory, energy: energy)
    }

    @ViewBuilder func metrics<P: View, M: View, E: View>(cpu cpuView: P, memory: M, energy energyView: E) -> some View {
        HStack(alignment: .top, spacing: 0) {
            if cpu { cpuView.frame(width: W.cpuColumn, alignment: .topTrailing).padding(.leading, W.columnGap) }
            memory.frame(width: W.memoryColumn, alignment: .topTrailing).padding(.leading, W.columnGap)
            if energy { energyView.frame(width: W.energyColumn, alignment: .topTrailing).padding(.leading, W.columnGap) }
        }
    }
}

/// One workspace in the window's table: number, glyph, name over the lead session's title, then Agent, For, Context,
/// Subagents, Server, CPU, Memory and Energy. A click opens its page; its quick actions cover the CPU, Memory and
/// Energy figures on hover or keyboard selection (always shown on a touch Mac, under the caption). Its prompts sit
/// under it with their buttons beside the command.
private struct WindowOverviewRow: View {
    @EnvironmentObject var store: Store
    @ObservedObject var keys: OverviewKeys
    @Environment(\.touchFriendly) private var touch
    let row: OverviewRules.TableRow
    let group: OverviewRules.Group
    let now: Date
    let cols: WindowColumns
    let prompts: [OverviewPrompt]
    let severalPrompts: Bool
    let open: () -> Void
    @State private var hover = false

    private var w: Workspace { row.workspace }
    private var compact: Bool { group == .idle || group == .justFinished && prompts.isEmpty && false }
    private var isSelected: Bool { keys.focus.cursor == .row(w.root) }
    private var showsActions: Bool { touch || hover || isSelected }

    var body: some View {
        let lead = WindowFacts.lead(w, prompts: prompts)
        VStack(alignment: .leading, spacing: 0) {
            main(lead)
            ForEach(prompts) { p in
                OverviewPromptBlock(prompt: p, keys: keys, several: severalPrompts, now: now, wide: true)
                    .id(p.id)
                    .padding(.leading, W.promptIndent)
            }
        }
    }

    private func main(_ lead: LiveSession?) -> some View {
        let usage = store.workspaceUsage[w.root]
        return HStack(alignment: .top, spacing: 0) {
            Text(String(format: "%02d", row.number))
                .font(T.Font.l1Mono).foregroundStyle(T.text3)
                .frame(width: T.Row.number, height: T.Size.l3Line, alignment: .leading)
                .accessibilityHidden(true)
            ToolGlyph(tool: WindowFacts.tool(w, lead: lead, prompts: prompts))
                .frame(width: T.Row.glyph, height: T.Size.l3Line, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                titleLine(lead).frame(height: T.Size.l3Line)
                if !compact { captionLine(lead).frame(height: T.Size.l2Line) }
                if touch {
                    HStack(spacing: T.IconButton.spacing) { OverviewQuickActions(workspace: w) }
                        .frame(minHeight: TouchSize.target)
                        .padding(.leading, -T.Step.s4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            cols.trailing(agent: agentColumn(lead), forTime: forColumn, context: contextColumn(lead),
                          subagents: subagentsColumn, server: serverColumn,
                          cpu: figure(usage.map { UsageText.percent($0.cpu) }, unit: "%"),
                          memory: memoryFigure(usage),
                          energy: figure(usage?.watts.map(UsageText.watts), unit: "W"))
                .opacity(1)
                .overlay(alignment: .topTrailing) { actions }
        }
        .padding(.vertical, compact ? T.Row.compactVertical : T.Row.vertical)
        .background {
            RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
                .fill(hover || isSelected ? T.fillHover : Color.clear)
                .overlay {
                    if isSelected {
                        RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous)
                            .strokeBorder(T.link.opacity(T.Opacity.selectionRing), lineWidth: T.FocusRing.rowWidth)
                    }
                }
                .padding(.horizontal, -T.Row.hoverInset)
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(perform: open)
        .help("\(w.name) — \(Fmt.tilde(w.root))")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(spoken(lead, usage: usage))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: "Show \(w.name)", open)
    }

    /// The quick actions, over the CPU, Memory and Energy figures (on the page's fill, so the figures don't show
    /// through). On a touch Mac they sit under the caption instead.
    @ViewBuilder private var actions: some View {
        if !touch {
            HStack(spacing: T.IconButton.spacing) { OverviewQuickActions(workspace: w) }
                .fixedSize()
                .background(RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous).fill(T.fillHover)
                    .background(RoundedRectangle(cornerRadius: T.Radius.rowHover, style: .continuous).fill(T.panel)))
                .offset(x: T.Row.actionsOverhang, y: -(T.IconButton.size - T.Size.l3Line) / 2)
                .opacity(showsActions ? 1 : 0)
                .allowsHitTesting(showsActions)
                .accessibilityHidden(!showsActions)
        }
    }

    @ViewBuilder private func titleLine(_ lead: LiveSession?) -> some View {
        HStack(spacing: T.Row.titleGap) {
            Text(w.name)
                .font(compact ? T.Font.l3 : T.Font.l3Medium)
                .foregroundStyle(compact ? T.text2 : T.text)
                .lineLimit(1).truncationMode(.middle)
                .layoutPriority(1)
            if compact {
                let ports = OverviewRules.shownPorts(w.ports)
                if w.ports.count > 1 {
                    HStack(spacing: 0) {
                        ForEach(ports.shown, id: \.self) { p in PortLink(port: p) { Launcher.browse(port: p) } }
                        if ports.more > 0 {
                            Text(verbatim: "+\(ports.more)").font(T.Font.l2).foregroundStyle(T.text3).padding(.leading, T.Step.s2)
                                .help("Ports " + w.ports.map { ":" + String($0) }.joined(separator: ", "))
                        }
                    }
                    .fixedSize()
                } else if let inline = inline(lead) {
                    Text(inline).font(T.Font.l2).foregroundStyle(T.text3).lineLimit(1).truncationMode(.tail)
                }
            }
            Image(systemName: "chevron.right")
                .font(.system(size: T.Size.chevron, weight: .semibold))
                .foregroundStyle(T.text3)
                .accessibilityHidden(true)
        }
    }

    /// The one-line form's words after the name: the lead session's title, or a server's command.
    private func inline(_ s: LiveSession?) -> String? {
        if let s { return s.title }
        if let p = prompts.first { return "\(p.agent.name) session" }
        return w.servers.first?.hint
    }

    private func captionLine(_ s: LiveSession?) -> some View {
        let c: RowCaption = {
            guard let s else {
                if let p = prompts.first { return RowCaption(text: "\(p.agent.name) session") }
                return RowCaption(text: w.servers.first?.hint ?? Fmt.tilde(w.root), mono: !w.servers.isEmpty)
            }
            // The model, context and agents have columns of their own here.
            let c = OverviewRules.caption(title: s.title,
                                          subagentsRunning: w.sessions.reduce(0) { $0 + store.subagents(for: $1).running.count },
                                          account: s.account, model: nil, context: nil, agents: 1, host: nil)
            return RowCaption(text: c.text, plus: c.plus, tail: c.tail)
        }()
        return HStack(spacing: T.Row.captionGap) {
            Text(c.text).font(c.mono ? T.Font.l1Mono : T.Font.l2).foregroundStyle(T.text2).lineLimit(1).truncationMode(.tail)
            if let plus = c.plus { Text(plus).font(T.Font.l2).foregroundStyle(T.green).fixedSize() }
            if let tail = c.tail { Text(tail).font(T.Font.l2).foregroundStyle(T.text3).fixedSize() }
        }
    }

    // MARK: Columns

    private func agentColumn(_ s: LiveSession?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let s {
                Text(OverviewRules.agentLabel(s.agent, model: store.contexts[s.id]?.model))
                    .font(T.Font.l2).foregroundStyle(T.text).lineLimit(1).frame(height: T.Size.l3Line)
                if !compact, let note = agentNote(s) {
                    Text(note).font(T.Font.l2).foregroundStyle(T.text3).lineLimit(1).frame(height: T.Size.l2Line)
                }
            } else if let p = prompts.first {
                Text(OverviewRules.agentLabel(p.agent, model: nil))
                    .font(T.Font.l2).foregroundStyle(T.text).lineLimit(1).frame(height: T.Size.l3Line)
            } else {
                Text(WW.noAgent).font(T.Font.l2).foregroundStyle(T.text3).lineLimit(1).frame(height: T.Size.l3Line)
            }
        }
    }

    private func agentNote(_ lead: LiveSession) -> String? {
        let working = OverviewInputs.working(store)
        let others = w.sessions.filter { $0.id != lead.id }.map { s in
            (tool: s.agent.name, state: ReadoutRules.agentStateWord(OverviewRules.agentState(s, now: now, working: working)))
        }
        let host = HostApp.info(for: lead)?.name ?? lead.surface
        return ReadoutRules.windowAgentNote(host: host == lead.agent.name ? nil : host, others: others)
    }

    private var forColumn: some View {
        let since = WindowFacts.since(w, group, prompts: prompts, store: store)
        return Text(OverviewRules.rowValue(group, since: since, now: now))
            .font(T.Font.f1)
            .foregroundStyle(group == .needsYou ? T.amber : group == .working ? T.text : T.text2)
            .lineLimit(1)
            .frame(height: T.Size.l3Line)
    }

    @ViewBuilder private func contextColumn(_ s: LiveSession?) -> some View {
        if let s, let c = OverviewInputs.contextPercent(store.contexts[s.id]) {
            VStack(alignment: .trailing, spacing: T.Step.s4) {
                figureText("\(c)", unit: "%").frame(height: T.Size.l3Line)
                if !compact {
                    Canvas { ctx, size in
                        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(T.hairStrong))
                        let f = CGFloat(min(max(Double(c) / 100, 0), 1))
                        ctx.fill(Path(CGRect(x: 0, y: 0, width: f * size.width, height: size.height)),
                                 with: .color(ContextRing.level(Double(c) / 100) == .fine ? T.text2
                                              : ContextRing.level(Double(c) / 100) == .filling ? T.amber : T.red))
                    }
                    .frame(width: W.contextLine, height: W.contextLineHeight)
                    .accessibilityHidden(true)
                }
            }
            .help(store.contexts[s.id]?.explanation ?? "")
        } else {
            dash
        }
    }

    @ViewBuilder private var subagentsColumn: some View {
        let all = w.sessions.flatMap { store.subagents(for: $0) }
        if let sub = ReadoutRules.windowSubagents(running: all.running.count, done: all.count - all.running.count) {
            VStack(alignment: .trailing, spacing: 0) {
                (Text(sub.value).font(T.Font.f1).foregroundStyle(sub.unit == "running" ? T.green : T.text)
                 + Text(" " + sub.unit).font(T.Font.l2).foregroundStyle(T.text3))
                    .lineLimit(1).frame(height: T.Size.l3Line)
                if !compact, let note = sub.note {
                    Text(note).font(T.Font.l2).foregroundStyle(T.text3).lineLimit(1).frame(height: T.Size.l2Line)
                }
            }
        } else {
            dash
        }
    }

    @ViewBuilder private var serverColumn: some View {
        let s = ReadoutRules.windowServer(ports: w.ports)
        if let port = s.port {
            PortLink(port: port) { Launcher.browse(port: port) }
                .padding(.trailing, -T.Step.s4)
                .frame(height: T.Size.l3Line)
        } else if let text = s.text {
            let (v, u) = Words.splitUnit(text.replacingOccurrences(of: " ", with: ""))
            figureText(v, unit: u.map { " " + $0 } ?? nil)
                .help("Ports " + w.ports.map { ":" + String($0) }.joined(separator: ", "))
        } else {
            dash
        }
    }

    private func memoryFigure(_ usage: WorkspaceUsage?) -> some View {
        guard let usage else { return AnyView(dash) }
        let (v, u) = Fmt.bytesSplit(usage.memory, style: .memory)
        return AnyView(figureText(v, unit: u))
    }

    private func figure(_ value: String?, unit: String) -> some View {
        guard let value else { return AnyView(dash) }
        return AnyView(figureText(value, unit: unit))
    }

    /// A measured value with its unit small and tertiary after it: "12 %", "1.11 GB".
    private func figureText(_ value: String, unit: String?) -> some View {
        (Text(value).font(T.Font.f1).foregroundStyle(T.text)
         + Text(unit.map { "\u{2009}" + $0.trimmingCharacters(in: .whitespaces) } ?? "").font(T.Font.l2).foregroundStyle(T.text3))
            .lineLimit(1)
            .frame(height: T.Size.l3Line)
    }

    private var dash: some View {
        Text("—").font(T.Font.f1).foregroundStyle(T.text3).frame(height: T.Size.l3Line).accessibilityLabel("none")
    }

    private func spoken(_ s: LiveSession?, usage: WorkspaceUsage?) -> String {
        var parts = [w.name, group.title]
        if let s { parts.append(s.spokenTitle) }
        if let s { parts.append(OverviewRules.agentLabel(s.agent, model: store.contexts[s.id]?.model)) }
        parts.append(OverviewRules.rowValue(group, since: WindowFacts.since(w, group, prompts: prompts, store: store), now: now))
        if !w.ports.isEmpty { parts.append("ports " + w.ports.prefix(3).map(String.init).joined(separator: ", ")) }
        if let usage { parts.append("CPU \(UsageText.percent(usage.cpu)) percent, memory \(Fmt.bytes(usage.memory))") }
        return parts.joined(separator: ", ")
    }
}

/// Under the table, behind a hairline: "Plan limits" as compact runways in two columns (every window of each account,
/// 5-hour beside Weekly), and beside them "Today": tokens, estimated cost, subagents' share, servers and what can be
/// rebuilt, each line a way to its page.
private struct WindowLowerBand: View {
    @EnvironmentObject var store: Store
    @AppStorage(CostLine.showKey) private var showCost = true
    /// The table's width: two columns of runways while each keeps `W.runwayMin`, one below that.
    let width: CGFloat
    let select: (AppPage) -> Void

    private var twoColumns: Bool { (width - W.todayWidth - 2 * W.lowerGap) / 2 >= W.runwayMin }

    var body: some View {
        let rows = WindowLimits.rows(store)
        HStack(alignment: .top, spacing: W.lowerGap) {
            if !rows.isEmpty {
                limits(rows).frame(maxWidth: .infinity, alignment: .topLeading)
            }
            today.frame(width: rows.isEmpty ? nil : W.todayWidth)
                .frame(maxWidth: rows.isEmpty ? W.column / 2 : nil, alignment: .leading)
            if rows.isEmpty { Spacer(minLength: 0) }
        }
        .padding(.bottom, T.Step.s8)
        .overlay(alignment: .top) { Hairline() }
    }

    private func heading(_ title: String, link: String, help: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: T.Group.gap) {
            Text(title).font(T.Font.l2Bold).foregroundStyle(T.text2).accessibilityAddTraits(.isHeader)
            Spacer(minLength: T.Step.s8)
            WindowLink(title: link, help: help, action: action)
        }
        .frame(height: T.Group.height)
    }

    private func limits(_ rows: [OverviewLimitRow]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(WW.planLimits, link: WW.usageLink, help: "Show every limit and your usage (⌘2)") { select(.tab(.agents)) }
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                VStack(alignment: .leading, spacing: T.Runway.spacing) {
                    if let fetched = store.claudePlan?.fetchedAt, let stale = store.claudePlan?.stale, rows.contains(where: \.stale) {
                        Text(RunwayModel.staleLine(asOf: fetched, reason: OverviewRules.staleReason(rateLimited: stale == .rateLimited)))
                            .font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1)
                            .help(stale.explanation)
                    }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: W.lowerGap, alignment: .topLeading),
                                             count: twoColumns ? 2 : 1),
                              alignment: .leading, spacing: T.Runway.spacing) {
                        ForEach(rows) { row in OverviewLimitView(row: row, now: ctx.date, compact: true) }
                    }
                }
            }
            .padding(.top, T.Step.s2)
        }
    }

    private var today: some View {
        let u = WindowFacts.usageToday(store, showCost: showCost, now: Date())
        let lines = ReadoutRules.windowToday(.init(
            tokens: u.tokensToday, sessions: u.sessionsToday, cost: u.costToday, subagentShare: u.subagentShare,
            servers: Set(store.devListeners.map(\.pid)).count, serverMemory: store.serverMemory,
            rebuildable: store.cleanupScanned ? store.cleanupTotal : nil, largest: TileRow.biggest(store.cleanup)))
        return VStack(alignment: .leading, spacing: 0) {
            heading(WW.today, link: WW.historyLink, help: "Usage over 7, 30 or 90 days (⌘6)") { select(.history) }
            ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                TodayLineView(cell: l.cell, rule: i > 0) { select(page(l.line)) }
            }
        }
    }

    private func page(_ l: ReadoutRules.TodayLine) -> AppPage {
        switch l {
        case .tokens, .cost, .subagents: return .tab(.agents)
        case .servers: return .tab(.servers)
        case .rebuildable: return .tab(.cleanup)
        }
    }
}

/// "Usage ›", "History ›": a quiet link on a heading.
private struct WindowLink: View {
    let title: String
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(title).font(T.Font.l2).foregroundStyle(hover ? T.text : T.text2).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .help(help)
        .accessibilityLabel(title.replacingOccurrences(of: " ›", with: ""))
    }
}

/// One of Today's lines, 24 tall: the label, the figure with its unit and note. A click opens its page.
private struct TodayLineView: View {
    let cell: Readout.Cell
    let rule: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: T.Step.s6) {
                Text(cell.label).font(T.Font.l2).foregroundStyle(hover ? T.text : T.text2).lineLimit(1)
                Spacer(minLength: T.Step.s4)
                (Text(cell.value).font(T.Font.f1).foregroundStyle(T.text)
                 + Text(cell.unit.map { "\u{2009}" + $0 } ?? "").font(T.Font.l2).foregroundStyle(T.text3)
                 + Text(cell.note.map { "  " + $0 } ?? "").font(T.Font.l2).foregroundStyle(T.text3))
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            .frame(height: W.todayLine)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .overlay(alignment: .top) { if rule { Hairline() } }
        .accessibilityLabel("\(cell.label.replacingOccurrences(of: " ›", with: "")), \(cell.value)\(cell.unit.map { " " + $0 } ?? "")\(cell.note.map { ", " + $0 } ?? "")")
    }
}

/// The window's plan limits: every window of each account the panel lists (5-hour and Weekly side by side), where the
/// panel shows each account's tightest. Notes (a wait, a problem) and Antigravity's one tightest are as the panel has
/// them.
@MainActor enum WindowLimits {
    static func rows(_ store: Store) -> [OverviewLimitRow] {
        OverviewLimitRow.rows(store).flatMap { r -> [OverviewLimitRow] in
            guard let tightest = r.limit, let series = r.series, r.tool != .google else { return [r] }
            let windowed = limits(r, store).filter(PlanStrip.isWindowed)
            guard windowed.count > 1 else { return [r] }
            return windowed.map { l in
                OverviewLimitRow(id: r.id + "|" + l.label, tool: r.tool, name: r.name, toolName: r.toolName, limit: l,
                                 series: PlanHistory.kind(of: l).map { PlanHistory.Series(series.provider, $0, account: series.account) },
                                 note: nil, stale: r.stale)
            } + (windowed.contains { $0.label == tightest.label } ? [] : [r])
        }
    }

    private static func limits(_ r: OverviewLimitRow, _ store: Store) -> [RateLimit] {
        if r.id == "claude" { return store.claudePlan?.limits ?? [] }
        if r.id == "codex" { return store.codexLimits }
        if r.id.hasPrefix("claude:") { return store.claudeAccountLimits.first { "claude:" + $0.path == r.id }?.limits ?? [] }
        if r.id.hasPrefix("codex:") { return store.codexAccountLimits.first { "codex:" + $0.path == r.id }?.limits ?? [] }
        return []
    }
}

// MARK: - Usage

/// The window's Usage: the panel's readout across the top, then two columns: each tool's plan limits and today (the
/// panel's blocks), and where the tokens went in the chosen range (Today, 7 or 14 days): by workspace, model and
/// account.
private struct WindowUsagePage: View {
    @EnvironmentObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            UsageReadout().padding(.horizontal, W.margin - T.gutter)
            if let warning = store.formatWarning { WarningLine(text: warning).padding(.horizontal, W.margin - T.gutter) }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: W.lowerGap) {
                    blocks.frame(minWidth: T.contentWidth, maxWidth: .infinity, alignment: .topLeading)
                    WindowUsageBreakdown().frame(minWidth: W.todayWidth + W.lowerGap, maxWidth: .infinity, alignment: .topLeading)
                }
                VStack(alignment: .leading, spacing: W.lowerGap) {
                    blocks
                    WindowUsageBreakdown()
                }
            }
            .padding(.horizontal, W.margin)
        }
    }

    /// The panel's blocks draw their own 16 gutter and a hairline the block's width: here at the column's edges.
    private var blocks: some View {
        UsagePanel()
            .padding(.horizontal, -T.gutter)
            .clipped()
    }
}

/// "Where it went": the range control (Today, 7d, 14d, as the Usage card's picker was), then per tool its tokens and
/// estimated cost in the range, the split, a line per day (7 and 14 days), and its workspaces, models and accounts.
private struct WindowUsageBreakdown: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var antigravity = AntigravitySettings.shared
    @AppStorage(UsagePeriod.storageKey) private var periodRaw = UsagePeriod.today.rawValue
    @AppStorage(CostLine.showKey) private var showCost = true

    var body: some View {
        let period = UsagePeriod(rawValue: periodRaw) ?? .today
        let services = store.usageServices(settings: settings, antigravityInstalled: antigravity.status.isInstalled)
            .filter { $0.summary.found || $0.summary.warning != nil || $0.loading }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: T.Step.s8) {
                Text(WW.whereItWent).font(T.Font.l2Bold).foregroundStyle(T.text2).accessibilityAddTraits(.isHeader)
                Spacer(minLength: T.Step.s8)
                RangeControl(selection: $periodRaw)
            }
            .frame(height: T.Usage.headingHeight)
            .overlay(alignment: .top) { Hairline() }
            if services.isEmpty {
                Text(period.noUsage).font(T.Font.l2).foregroundStyle(T.text3).frame(height: T.Row.oneLine)
            }
            ForEach(services) { s in ToolBreakdown(service: s, period: period, showCost: showCost) }
        }
    }
}

/// Today, 7d, 14d: 22 tall in a strong hairline, the chosen one on the press fill.
private struct RangeControl: View {
    @Binding var selection: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(UsagePeriod.allCases) { p in
                let on = selection == p.rawValue
                Button { selection = p.rawValue } label: {
                    Text(p.short).font(on ? T.Font.l2Medium : T.Font.l2).foregroundStyle(on ? T.text : T.text2)
                        .frame(width: W.rangeSegment, height: W.rangeHeight)
                        .background(on ? T.fillPress : Color.clear)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: T.IconButton.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: T.IconButton.radius, style: .continuous).strokeBorder(T.hairStrong, lineWidth: T.hairline))
        .help("The span the lists below show: today, the last 7 days or the last 14")
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Period")
    }
}

private struct ToolBreakdown: View {
    let service: ServiceUsage
    let period: UsagePeriod
    let showCost: Bool

    var body: some View {
        let usage = service.summary.period(period)
        let tool = UsagePanelModel.tool(service.service)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: T.Step.s6) {
                ToolGlyph(tool: tool)
                Text(service.name).font(T.Font.l3Bold).foregroundStyle(T.text).lineLimit(1)
                Spacer(minLength: T.Step.s8)
                if service.summary.found && service.summary.warning == nil && !service.loading {
                    let (v, u) = Words.splitUnit(Fmt.tokens(usage.totals.total))
                    (Text(v).font(T.Font.f1).foregroundStyle(T.text)
                     + Text(u.map { "\u{2009}" + $0 } ?? "").font(T.Font.l2).foregroundStyle(T.text3)
                     + Text(showCost && !service.planBilled && usage.cost > 0 ? "  ≈ " + Fmt.usd(usage.cost) : "")
                        .font(T.Font.l2).foregroundStyle(T.text2))
                        .lineLimit(1).fixedSize()
                        .help(service.planBilled ? service.costNote ?? "" : CostLine.help(note: service.costNote, missing: usage.unpriced))
                }
            }
            .frame(height: T.Usage.headingHeight)
            .overlay(alignment: .top) { Hairline() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            details(usage, tool: tool)
        }
        .padding(.bottom, T.Step.s4)
    }

    @ViewBuilder private func details(_ usage: PeriodUsage, tool: InstrumentTool) -> some View {
        if service.loading {
            Text("Scanning transcripts…").font(T.Font.l2).foregroundStyle(T.text2).frame(height: T.Row.oneLine)
        } else if let warning = service.summary.warning {
            HStack(alignment: .firstTextBaseline, spacing: T.Step.s6) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: T.Size.l1)).foregroundStyle(T.red)
                    .accessibilityHidden(true)
                Text("Usage unknown: Dashbar can't read these logs.").font(T.Font.l2).foregroundStyle(T.red)
            }
            .frame(minHeight: T.Row.oneLine)
            .help(warning)
        } else if usage.totals.total == 0 {
            Text(period.noUsage).font(T.Font.l2).foregroundStyle(T.text3).frame(height: T.Row.oneLine)
            if let n = service.unknownNote { note(n) }
        } else {
            VStack(alignment: .leading, spacing: T.Step.s2) {
                Text(ServiceUsageCard.split(usage.totals)).help("Input, output, and cache reads and writes, which together make the total")
                if let premium = service.premiumRequests, premium.indices.contains(period.rawValue),
                   let line = CopilotUsageText.premiumLine(premium[period.rawValue], period: period) {
                    Text(line).help(service.costNote ?? "")
                }
                if let caption = service.caption { Text(caption).fixedSize(horizontal: false, vertical: true) }
                if let n = service.unknownNote { Text(n).fixedSize(horizontal: false, vertical: true) }
                if showCost && !service.planBilled && !usage.unpriced.isEmpty {
                    Text("No price for \(usage.unpriced.joined(separator: ", ")), so it's left out of the cost")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3).lineLimit(1)
            .padding(.bottom, T.Step.s6)
            if period != .today {
                DayLines(points: Array(service.summary.last14.suffix(period.days)), color: tool.color,
                         label: "\(service.name) tokens by day, last \(period.days) days")
                    .frame(height: W.dayStrip)
                    .padding(.bottom, T.Step.s6)
            }
            ranked(WW.byWorkspace, usage.projects, tool: tool)
            ranked(WW.byModel, RankList.shortModels(usage.models), tool: tool)
            if service.accounts.count > 1 {
                ranked(WW.byAccount, ServiceUsageCard.byAccount(service.accounts, period), tool: tool)
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(T.Font.l2).foregroundStyle(T.text3).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func ranked(_ title: String, _ items: [Ranked], tool: InstrumentTool) -> some View {
        if !items.isEmpty {
            let peak = Double(max(items.first?.value ?? 1, 1))
            Text(title).font(T.Font.l1).foregroundStyle(T.text3).frame(height: W.columnHeader, alignment: .bottom)
                .accessibilityAddTraits(.isHeader)
            ForEach(items) { item in
                HStack(spacing: W.columnGap) {
                    Text(item.name).font(T.Font.l2).foregroundStyle(T.text2).lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .help(item.name)
                    ShareLine(fraction: Double(item.value) / peak, color: tool.color)
                        .frame(width: W.shareLine, height: T.Size.l2Line)
                    Text(Fmt.tokens(item.value)).font(T.Font.f1).foregroundStyle(T.text)
                        .frame(minWidth: T.Row.trailingMin, alignment: .trailing)
                    if showCost && !service.planBilled {
                        Text(item.cost.map { "≈ " + Fmt.usd($0) } ?? "—").font(T.Font.l2).monospacedDigit().foregroundStyle(T.text3)
                            .frame(minWidth: T.Row.trailingMin, alignment: .trailing)
                    }
                }
                .frame(height: T.Row.oneLine)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.name), \(Fmt.tokens(item.value)) tokens"
                                    + (showCost && !service.planBilled ? item.cost.map { ", about \(Fmt.usd($0))" } ?? "" : ""))
            }
        }
    }
}

/// A share as a line on a hairline track.
private struct ShareLine: View {
    let fraction: Double
    let color: Color

    var body: some View {
        Canvas { ctx, size in
            let y = size.height / 2
            var track = Path()
            track.move(to: CGPoint(x: 1, y: y)); track.addLine(to: CGPoint(x: size.width - 1, y: y))
            ctx.stroke(track, with: .color(T.hairStrong), style: StrokeStyle(lineWidth: T.Runway.line, lineCap: .round))
            let f = CGFloat(min(max(fraction, 0), 1))
            guard f > 0 else { return }
            var on = Path()
            on.move(to: CGPoint(x: 1, y: y)); on.addLine(to: CGPoint(x: 1 + f * (size.width - 2), y: y))
            ctx.stroke(on, with: .color(color), style: StrokeStyle(lineWidth: T.Runway.line, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// One line per day, its height the day's tokens against the busiest: today in the tool's colour, earlier days
/// secondary. Lines only, as the panel's by-hour strip.
private struct DayLines: View {
    let points: [DayPoint]
    let color: Color
    let label: String

    var body: some View {
        Canvas { ctx, size in
            guard !points.isEmpty else { return }
            let peak = Double(max(points.map(\.tokens).max() ?? 0, 1))
            let pitch = size.width / CGFloat(points.count)
            var base = Path()
            base.move(to: CGPoint(x: 0, y: size.height - 0.5)); base.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
            ctx.stroke(base, with: .color(T.hair), lineWidth: T.hairline)
            for (i, p) in points.enumerated() where p.tokens > 0 {
                let x = pitch * (CGFloat(i) + 0.5)
                let h = max(T.Runway.line, CGFloat(Double(p.tokens) / peak) * (size.height - 1))
                var line = Path()
                line.move(to: CGPoint(x: x, y: size.height - 1)); line.addLine(to: CGPoint(x: x, y: size.height - 1 - h))
                ctx.stroke(line, with: .color(p.isToday ? color : T.text3),
                           style: StrokeStyle(lineWidth: min(T.Step.s6, pitch * 0.5), lineCap: .butt))
            }
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(points.map { "\($0.isToday ? "today" : DayBars.dayName($0.date)) \(Fmt.tokens($0.tokens))" }.joined(separator: ", "))
    }
}

// MARK: - A workspace that has gone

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

private struct PageTitle: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: WindowUI.pageTitle, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            .accessibilityAddTraits(.isHeader)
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
