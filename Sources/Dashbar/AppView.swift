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
    /// The sidebar's list has the keyboard: ↑↓ move through its pages and workspaces, and the page's own arrow keys
    /// stand aside.
    @FocusState private var sidebarFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Whether the window can be seen (not closed, minimised or covered): its clocks stop while it can't (`SurfaceClock`).
    @State private var onScreen = true

    var body: some View {
        HStack(spacing: 0) {
            if model.sidebarShown {
                AppSidebar(selection: $model.page, query: $query, searchFocused: $searchFocused, listFocused: $sidebarFocused)
                    .frame(width: W.sidebarWidth)
                    .transition(.move(edge: .leading))
                Hairline(axis: .vertical)
            }
            AppDetail(page: model.page, query: query.trimmingCharacters(in: .whitespaces),
                      filterFocused: searchFocused || sidebarFocused, sidebarShown: model.sidebarShown,
                      toggleSidebar: toggleSidebar) {
                model.page = $0
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .background(T.panel)
        .environment(\.openWorkspace) { root in model.page = .workspace(root) }
        // Inside the title bar's safe area, which the view then draws under: the minimum less the toolbar's 52.
        .frame(minWidth: AppWindow.minimumSize.width, minHeight: AppWindow.minimumSize.height - W.toolbarHeight)
        .environment(\.surfaceVisible, onScreen)
        .background { if !snapshot { WindowVisibilityReader { onScreen = $0; store.setPanelVisible($0, surface: "window") } } }
        .onAppear { store.setPanelVisible(true, surface: "window") }
        .onDisappear { store.setPanelVisible(false, surface: "window") }
        .environment(\.inWindow, true)
        .environment(\.touchFriendly, TouchDisplay.present)
        // ⌘1…⌘6 and ⌘K are items in the app's Go menu (WindowCommands); ⌘K arrives here as a request.
        .onChange(of: model.filterRequests) { _, _ in
            if !model.sidebarShown { model.sidebarShown = true }
            searchFocused = true
        }
    }

    private func toggleSidebar() {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { model.sidebarShown.toggle() }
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
        // The View menu's sidebar item, where macOS puts it (⌃⌘S, as Finder and Mail have it).
        CommandGroup(replacing: .sidebar) {
            Button("Show or Hide Sidebar") { AppWindow.shared.toggleSidebar() }
                .keyboardShortcut("s", modifiers: [.control, .command])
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

/// The sidebar's list has the keyboard (its selected row draws the ring).
private struct SidebarListFocusedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    fileprivate var sidebarListFocused: Bool {
        get { self[SidebarListFocusedKey.self] }
        set { self[SidebarListFocusedKey.self] = newValue }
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
    var listFocused: FocusState<Bool>.Binding
    @Namespace private var rotor

    /// Every row in order, pages then workspaces: what ↑↓ step through and the VoiceOver rotor lists.
    private func order(_ workspaces: [Workspace]) -> [AppPage] {
        PanelTab.allCases.map { AppPage.tab($0) } + [.history] + workspaces.map { .workspace($0.root) }
    }

    var body: some View {
        let workspaces = store.workspaces.filter { $0.matches(query) }
        let order = order(workspaces)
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
                        .accessibilityRotorEntry(id: AppPage.tab(t), in: rotor)
                    }
                    SidebarRow(selected: selection == .history, help: "History (⌘\(PanelTab.allCases.count + 1))") {
                        selection = .history
                    } content: {
                        pageLabel("History", symbol: "chart.bar.xaxis")
                    }
                    .accessibilityRotorEntry(id: AppPage.history, in: rotor)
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
                    SurfaceClock(by: 1) { ctx in
                        let groups = WindowFacts.groups(store)
                        let prompts = OverviewInputs.prompts(store)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(workspaces) { w in
                                let ps = prompts.filter { $0.root == w.root }
                                SidebarWorkspaceRow(workspace: w, group: groups[w.root] ?? .idle, prompts: ps,
                                                    selected: selection == .workspace(w.root), now: ctx.date) {
                                    selection = .workspace(w.root)
                                }
                                .accessibilityRotorEntry(id: AppPage.workspace(w.root), in: rotor)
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
            // As the sidebar list was: a click on a row gives the list the keyboard, then ↑↓ move through the pages
            // and workspaces (Tab reaches it with keyboard navigation on). The keys go to the list, not to each row,
            // so no button wears a ring of its own; the selected row shows the ring instead.
            .focusable()
            .focused(listFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                guard let i = order.firstIndex(of: selection) else {
                    if let first = order.first { selection = first }
                    return .handled
                }
                let next = press.key == .upArrow ? i - 1 : i + 1
                if order.indices.contains(next) { selection = order[next] }
                return .handled
            }
            .simultaneousGesture(TapGesture().onEnded { listFocused.wrappedValue = true })
            .environment(\.sidebarListFocused, listFocused.wrappedValue)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sidebar")
            .accessibilityRotor("Pages and workspaces") {
                ForEach(order, id: \.self) { page in
                    AccessibilityRotorEntry(Text(rotorName(page, workspaces)), id: page, in: rotor)
                }
            }
            SidebarFooter()
        }
        .background(W.sidebar)
    }

    private func rotorName(_ page: AppPage, _ workspaces: [Workspace]) -> String {
        switch page {
        case .tab(let t): return t.title
        case .history: return "History"
        case .workspace(let root): return workspaces.first { $0.root == root }?.name ?? URL(fileURLWithPath: root).lastPathComponent
        }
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
    /// The list has the keyboard: the selected row wears the keyboard selection's ring, as a table row does.
    @Environment(\.sidebarListFocused) private var listFocused

    var body: some View {
        Button(action: action) {
            HStack(spacing: T.Step.s6) { content }
                .padding(.horizontal, W.sidebarRowPadding)
                .frame(height: W.sidebarRow)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: W.sidebarRadius, style: .continuous)
                    .fill(selected ? T.fillPress : hover ? T.fillHover : Color.clear))
                .overlay {
                    if selected && listFocused {
                        RoundedRectangle(cornerRadius: W.sidebarRadius, style: .continuous)
                            .strokeBorder(T.link.opacity(T.Opacity.selectionRing), lineWidth: T.FocusRing.rowWidth)
                    }
                }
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
    var sidebarShown = true
    var toggleSidebar: () -> Void = {}

    var body: some View {
        HStack(spacing: T.barGap) {
            // With the sidebar collapsed the traffic lights sit over the toolbar: the button and title start past them.
            if !sidebarShown { Color.clear.frame(width: W.trafficLights - W.margin) }
            InstrumentIconButton(symbol: "sidebar.left", help: sidebarShown ? "Hide sidebar (⌃⌘S)" : "Show sidebar (⌃⌘S)",
                                 glyph: T.IconButton.barGlyph, color: T.text3, action: toggleSidebar)
                .padding(.leading, -T.Step.s6)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(W.titleFont).foregroundStyle(T.text).lineLimit(1).truncationMode(.middle)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).font(T.Font.l1Mono).foregroundStyle(T.text3).lineLimit(1).truncationMode(.middle)
                }
            }
            .help(subtitle ?? "")
            Spacer(minLength: T.Step.s8)
            // Overview's own first line says it, and beside a workspace's page the sidebar does.
            if showsCounts {
                InstrumentHeaderCounts(counts: ReadoutRules.headerCounts(OverviewInputs.input(store, now: Date())))
            }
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

    private var showsCounts: Bool {
        switch page {
        case .tab(.overview): return false
        case .workspace: return !sidebarShown
        default: return true
        }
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

private struct AppDetail: View {
    @EnvironmentObject var store: Store
    let page: AppPage
    let query: String
    let filterFocused: Bool
    var sidebarShown = true
    var toggleSidebar: () -> Void = {}
    let select: (AppPage) -> Void

    var body: some View {
        VStack(spacing: 0) {
            WindowToolbar(page: page, sidebarShown: sidebarShown, toggleSidebar: toggleSidebar)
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
            column { WindowOverviewPage(query: query, filterFocused: filterFocused, select: select) }
        case .tab(.agents):
            column { UsagePage() }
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
            column { HistoryPage() }
        case .workspace(let root):
            column {
                if let w = store.workspaces.first(where: { $0.root == root }) {
                    WorkspaceDetailPage(workspace: w)
                } else {
                    GoneWorkspace(name: URL(fileURLWithPath: root).lastPathComponent) { select(.tab(.overview)) }
                }
            }
        }
    }

    /// Overview, Usage, History and a workspace's page: their own sections in a column at the page's margin. No margin above: their
    /// readout starts as far under the toolbar as every other page's (the readout carries its own space above).
    private func column<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content() }
                .padding(.horizontal, W.margin)
                .padding(.bottom, W.margin)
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

/// One of the panel's tabs on a page: its readout across the top, then its table under it, the two sharing one right
/// edge, so a row's trailing value lines up with the figure and the cells above.
private struct InstrumentPage<Top: View, Content: View>: View {
    @ViewBuilder var top: Top
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            top.windowReadout()
            content
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.horizontal, W.margin)
                .padding(.top, T.Readout.below)
        }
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

// MARK: - Workspace page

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
