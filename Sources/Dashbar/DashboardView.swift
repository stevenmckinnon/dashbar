import SwiftUI
import Charts
import AppKit
import ServiceManagement

let debugConfirm = ProcessInfo.processInfo.environment["DASHBAR_DEBUG_CONFIRM"] != nil

enum PanelTab: String, CaseIterable, Identifiable {
    case overview, agents, servers, system, cleanup
    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        // Plan limits and usage. Still `.agents` underneath, so saved tabs, DASHBAR_TAB=agents and ⌘2 keep working.
        case .agents: return "Usage"
        case .servers: return "Servers"
        case .system: return "System"
        case .cleanup: return "Clean-up"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .agents: return "sparkles"
        case .servers: return "server.rack"
        case .system: return "cpu"
        case .cleanup: return "shippingbox"
        }
    }

    var filterPrompt: String {
        switch self {
        case .overview, .agents: return "Filter workspaces…"
        case .servers: return "Filter by name or port…"
        case .system: return "Filter apps…"
        case .cleanup: return "Filter folders…"
        }
    }

    /// Usage has nothing the filter narrows (its workspace list lives on Overview), so the field isn't offered there.
    var hasFilter: Bool { self != .agents }
}

struct DashboardView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var settings = AppSettings.shared
    var scrolls = true
    @State private var query = ""
    @AppStorage("panelTab") private var tab: PanelTab = debugConfirm ? .cleanup : .overview
    /// Snapshots pass the tab to render directly.
    var forcedTab: PanelTab? = nil
    @FocusState private var searchFocused: Bool
    /// The footer shows the filter field in place of its key hints (after ⌘K or the magnifier) until it is closed.
    @State private var filtering = false
    @Namespace private var focusScope
    /// Overview's ring, keyboard and open rows; here so the footer's hints follow the ring.
    @StateObject private var overviewKeys = OverviewKeys()

    private var current: PanelTab { forcedTab ?? tab }

    /// The panel fits the current tab, up to two caps: never taller than `UI.Instrument.panelCap` (760), and its scroll
    /// area never taller than the screen allows (`PanelSizing.maxScroll`). Header, tab row, the tab's fixed top and the
    /// footer hold; the body between them scrolls. The heights come out of one layout pass (`PanelColumn`), with no
    /// measuring into state, and the window is set to them in that pass (`PanelWindowFitter`), since MenuBarExtra grows
    /// its window to fit but never shrinks it. They change only when the content changes size, never on a collector
    /// tick that leaves it as it was.
    private var screenCap: CGFloat { PanelSizing.maxScroll(screenHeight: NSScreen.main?.visibleFrame.height ?? 900) }

    var body: some View {
        Group {
            if scrolls {
                PanelColumn(scrollCap: screenCap, panelCap: UI.Instrument.panelCap) {
                    chromeTop
                    fixedTop(for: current)
                    ScrollView {
                        cards
                            .frame(maxWidth: .infinity, alignment: .top)
                            .id(current)   // each tab opens scrolled to the top
                    }
                    .scrollIndicators(.never)
                    footer
                }
            } else {
                VStack(spacing: 0) {
                    chromeTop
                    fixedTop(for: current)
                    cards
                    footer
                }
            }
        }
        .frame(width: UI.panelWidth)
        // On a touch Mac: row actions always shown, 30-point hit areas. Off, nothing changes.
        .environment(\.touchFriendly, TouchDisplay.present)
        // With Keyboard navigation on, a waiting prompt on Overview is where focus starts (see `PermissionPrompt`).
        .focusScope(focusScope)
        .environment(\.promptFocusScope, current == .overview ? focusScope : nil)
        .background { shortcuts }
        // A workspace's page lives in the Dashbar window, which takes over from the panel.
        .environment(\.openWorkspace) { root in
            let panel = NSApp.keyWindow
            AppWindow.shared.show(store: store, page: .workspace(root))
            panel?.orderOut(nil)
        }
        // One flat, opaque surface: the Instrument's text colours are chosen for it.
        .background(UI.Instrument.panel)
        .background { if scrolls { WindowVisibilityReader { store.setPanelVisible($0, surface: "panel") } } } // not in offline snapshots
        .background { if scrolls { PanelWindowFitter() } }
        .onAppear { store.setPanelVisible(true, surface: "panel") }
        .onDisappear { store.setPanelVisible(false, surface: "panel") }
    }

    /// Header and tab row, one view so `PanelColumn` sees them as one fixed child.
    private var chromeTop: some View {
        VStack(spacing: 0) {
            Header()
            TabBar(selection: Binding(get: { current }, set: { tab = $0 }))
        }
    }

    /// A tab's fixed top, held above the scrolling body (its readout, once the tabs have one). Nothing yet: each tab's
    /// worker returns its readout here.
    @ViewBuilder private func fixedTop(for tab: PanelTab) -> some View {
        switch tab {
        case .overview: OverviewReadoutArea()
        case .agents: UsageReadout()
        case .servers: ServersReadout()
        case .system: SystemReadout()
        case .cleanup: CleanupReadout(query: query)
        default: EmptyView()
        }
    }

    private var footer: some View {
        PanelFooter(
            hints: current == .overview ? overviewKeys.hints : KeyHint.defaults(for: current),
            query: $query,
            filtering: $filtering,
            prompt: current.filterPrompt,
            focused: $searchFocused,
            filterCount: current == .overview && !query.isEmpty ? OverviewTab.filterCount(store, query: query) : nil,
            cleanupTotal: OverviewRules.showsCleanupLine(scanned: store.cleanupScanned, total: store.cleanupTotal)
                ? store.cleanupTotal : nil,
            openCleanup: { tab = .cleanup },
            openFilter: openFilter
        )
    }

    /// ⌘K and the footer's magnifier. On Usage, which has no filter, they go to Overview's workspaces filter.
    private func openFilter() {
        if !current.hasFilter { tab = .overview }
        filtering = true
        // The field comes into the hierarchy with this change; focus it once it's there.
        DispatchQueue.main.async { searchFocused = true }
    }

    /// Invisible carriers for the shortcuts: kept out of the Tab order and away from VoiceOver, which would otherwise
    /// land on empty buttons. The tabs and the filter say their shortcut themselves.
    private var shortcuts: some View {
        Group {
            Button("", action: openFilter).keyboardShortcut("k").opacity(0)
            // ⌘1…⌘5 switch tabs, and so do 1…5 alone, except while the filter has the keyboard (they'd be typed there).
            ForEach(Array(PanelTab.allCases.enumerated()), id: \.offset) { i, t in
                Button("") { tab = t }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: .command).opacity(0)
                Button("") { tab = t }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
                    .disabled(searchFocused).opacity(0)
            }
        }
        .focusable(false)
        .accessibilityHidden(true)
    }

    private var cards: some View {
        // Label-and-card groups: `sectionGap` between them is wider than a label's gap to its own card.
        VStack(spacing: UI.sectionGap) {
            if let notice = store.notice { NoticeBanner(text: notice) { store.notice = nil }.transition(.opacity) }
            // Overview says it under its readout.
            if let warning = store.formatWarning, current == .agents {
                NoticeBanner(text: warning, dismiss: nil)
            }
            switch forcedTab ?? tab {
            case .overview:
                // In order: does anything need me, what is working, will I run out. One table grouped by state, each
                // prompt under its workspace, then the plan limits as runways. The footer's "7 GB rebuildable" stands in
                // for the old clean-up line.
                OverviewTab(keys: overviewKeys, query: query, clearQuery: { query = "" }, filterFocused: searchFocused,
                            openUsage: { tab = .agents })
            case .agents:
                // Usage: one block per tool, the one closest to running out first, edge to edge under the readout (its
                // blocks draw their own gutters and hairlines). The workspaces live on Overview.
                UsagePanel()
                    .padding(.horizontal, -UI.gutter)
                    .padding(.top, -UI.Space.m)
                    .padding(.bottom, -UI.Space.xl)
            case .servers:
                ServersTab(query: query).instrumentTabBody()
            case .system:
                SystemTab(query: query).instrumentTabBody()
            case .cleanup:
                CleanupTab(query: query).instrumentTabBody()
            }
        }
        .padding(.horizontal, UI.gutter)
        // Room under the tab row's hairline, which the old tab track's own padding used to give.
        .padding(.top, UI.Space.m)
        .padding(.bottom, UI.Space.xl)
    }
}

/// The panel's scroll area height. Pure, so the clamp and rounding are tested.
enum PanelSizing {
    /// Short tabs (an empty Servers list) still get a panel that reads as one, not a strip.
    static let minScroll: CGFloat = 120
    /// The cap: the old fixed height, which leaves room for the menu bar, the header and the bottom bar.
    static func maxScroll(screenHeight: CGFloat) -> CGFloat { max(420, min(680, screenHeight - 160)) }

    /// Whole points, rounded up so the last line is never cut by a fraction.
    static func quantise(_ height: CGFloat) -> CGFloat {
        guard height.isFinite, height > 0 else { return 0 }
        return (height - 0.01).rounded(.up)
    }

    /// The scroll area's cap: the screen's limit, and what's left of the panel's own cap after its fixed parts.
    static func scrollCap(screen: CGFloat, panel: CGFloat, fixed: CGFloat) -> CGFloat {
        max(minScroll, min(screen, panel - fixed))
    }

    /// The content's height in whole points, at least `minScroll`, at most `cap`.
    static func scrollHeight(content: CGFloat, cap: CGFloat) -> CGFloat {
        min(cap, max(minScroll, quantise(content)))
    }
}

/// The panel's column: fixed children (header and tabs, a tab's fixed top, the footer) at their own heights, and the
/// `ScrollView` (the child before the footer) as tall as its content, clamped so the whole panel stays within
/// `panelCap` and the scroll area within `scrollCap`, all in one layout pass: it asks the scroll view for its ideal
/// height (the content's full height) and takes the clamped value.
struct PanelColumn: Layout {
    /// The scroll area's cap from the screen (`PanelSizing.maxScroll`).
    var scrollCap: CGFloat
    /// The whole panel's cap.
    var panelCap: CGFloat

    private func heights(width: CGFloat, subviews: Subviews) -> [CGFloat] {
        let s = max(0, subviews.count - 2)
        var hs = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        guard s < hs.count else { return hs }
        let fixed = hs.enumerated().filter { $0.offset != s }.map(\.element).reduce(0, +)
        hs[s] = PanelSizing.scrollHeight(content: hs[s], cap: PanelSizing.scrollCap(screen: scrollCap, panel: panelCap, fixed: fixed))
        return hs
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? UI.panelWidth
        return CGSize(width: width, height: heights(width: width, subviews: subviews).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for (sub, h) in zip(subviews, heights(width: bounds.width, subviews: subviews)) {
            sub.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: h))
            y += h
        }
    }
}

/// Opens a workspace's detail page; set by the dashboard for the cards inside it.
struct OpenWorkspaceKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}

/// Set by the Dashbar window: it has room, so row actions stay visible instead of waiting for a hover.
struct InWindowKey: EnvironmentKey {
    static let defaultValue = false
}

/// Set by the panel on Overview: the focus scope in which the oldest waiting prompt takes the default focus.
struct PromptFocusScopeKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var promptFocusScope: Namespace.ID? {
        get { self[PromptFocusScopeKey.self] }
        set { self[PromptFocusScopeKey.self] = newValue }
    }
    var openWorkspace: ((String) -> Void)? {
        get { self[OpenWorkspaceKey.self] }
        set { self[OpenWorkspaceKey.self] = newValue }
    }
    var inWindow: Bool {
        get { self[InWindowKey.self] }
        set { self[InWindowKey.self] = newValue }
    }
}

/// Five text tabs, each followed by its number (1 to 5, the key that picks it) in tertiary, spread across the content
/// width over a hairline, with a short underline under the selected tab's word. 28 tall.
struct TabBar: View {
    @Binding var selection: PanelTab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var underline

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(PanelTab.allCases.enumerated()), id: \.element) { i, t in
                if i > 0 { Spacer(minLength: UI.Instrument.Step.s8) }
                TabButton(tab: t, number: i + 1, selected: t == selection, underline: underline) {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) { selection = t }
                }
            }
        }
        .frame(height: UI.Instrument.tabRowHeight)
        .overlay(alignment: .bottom) { Hairline() }
        .padding(.horizontal, UI.Instrument.gutter)
    }
}

private struct TabButton: View {
    let tab: PanelTab
    let number: Int
    let selected: Bool
    let underline: Namespace.ID
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: UI.Instrument.Step.s4) {
                Text(tab.title)
                    .font(UI.Instrument.Font.l2)
                    .foregroundStyle(selected || hover ? UI.Instrument.text : UI.Instrument.text2)
                    .frame(maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        if selected {
                            Capsule().fill(UI.Instrument.text)
                                .frame(width: UI.Instrument.underlineWidth, height: UI.Instrument.underlineHeight)
                                .matchedGeometryEffect(id: "underline", in: underline)
                                .offset(y: UI.Instrument.underlineHeight / 2)
                        }
                    }
                Text("\(number)").font(UI.Instrument.Font.l1).foregroundStyle(UI.Instrument.text3)
            }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help("\(tab.title) (\(number) or ⌘\(number))")
    }
}

/// Keeps the menu bar window as tall as the panel. MenuBarExtra grows its window when the panel gets taller but never
/// shrinks it: a shorter tab would sit centred in the old frame with unpainted space above and below. This view fills
/// the panel's background, so its own height is the panel's, and it sets the window to that height (top edge pinned
/// under the menu bar, no animation) in the same AppKit layout pass, and again whenever the window comes on screen.
struct PanelWindowFitter: NSViewRepresentable {
    func makeNSView(context: Context) -> FitterView { FitterView() }
    func updateNSView(_ view: FitterView, context: Context) {}

    final class FitterView: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.fit() } }
            fit()
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            fit()
        }

        private func fit() {
            guard let window, bounds.height > 0 else { return }
            let content = window.contentRect(forFrameRect: window.frame)
            let height = bounds.height.rounded()
            guard abs(content.height - height) >= 1 else { return }
            let target = NSRect(x: content.minX, y: content.maxY - height, width: content.width, height: height)
            window.setFrame(window.frameRect(forContentRect: target), display: true, animate: false)
        }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}

/// Reports whether the panel's window is actually on screen, using AppKit occlusion state.
/// More reliable than onAppear/onDisappear, which a menu bar window doesn't always send on reopen.
struct WindowVisibilityReader: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> ReaderView { ReaderView(onChange: onChange) }
    func updateNSView(_ view: ReaderView, context: Context) { view.onChange = onChange }

    final class ReaderView: NSView {
        var onChange: (Bool) -> Void
        private var observer: NSObjectProtocol?

        init(onChange: @escaping (Bool) -> Void) {
            self.onChange = onChange
            super.init(frame: .zero)
        }
        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] note in
                guard let w = note.object as? NSWindow else { return }
                self?.onChange(w.occlusionState.contains(.visible))
            }
            onChange(window.occlusionState.contains(.visible))
        }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}

// MARK: - Chrome

/// "1 needs you", "2 working", pause and refresh: shared by the panel's header and the window's.
struct LiveControls: View {
    @EnvironmentObject var store: Store
    /// The window draws pause and refresh itself, grouped with its pin.
    var buttons = true
    var body: some View {
        HStack(spacing: UI.Header.spacing) {
            if store.paused {
                Text("Paused").font(.system(size: UI.Size.caption, weight: .medium)).foregroundStyle(UI.textSecondary)
            }
            if !store.paused, store.waitingCount > 0 {
                HStack(spacing: UI.Pill.dotGap) {
                    StatusDot(active: false, waiting: true, size: 6)
                    Text("\(store.waitingCount) \(store.waitingCount == 1 ? "needs" : "need") you")
                }
                .font(.system(size: UI.Size.caption, weight: .medium))
                .foregroundStyle(UI.textAttention)
                .padding(.horizontal, UI.Pill.horizontal).padding(.vertical, UI.Pill.vertical)
                .background(Capsule().fill(UI.attention.opacity(0.14)))
                .fixedSize()
                .help("An agent has stopped to ask for permission or an answer")
            }
            if !store.paused, store.busyCount > 0 {
                HStack(spacing: UI.Pill.dotGap) {
                    StatusDot(active: true, size: 6)
                    Text("\(store.busyCount) working")
                }
                .font(.system(size: UI.Size.caption, weight: .medium))
                .foregroundStyle(UI.textSecondary)
                .padding(.horizontal, UI.Pill.horizontal).padding(.vertical, UI.Pill.vertical)
                .background(Capsule().fill(UI.working.opacity(0.12)))
                .fixedSize()   // with two status pills, the title gives way rather than a pill wrapping
            }
            if buttons { LiveButtons() }
        }
    }
}

/// Pause or resume live updates, and refresh now.
struct LiveButtons: View {
    @EnvironmentObject var store: Store
    @Environment(\.touchFriendly) private var touch
    var body: some View {
        // On a touch Mac each button's 30-point hit area already holds the gap, so they sit edge to edge.
        HStack(spacing: touch ? 0 : UI.Header.spacing) {
            IconButton(symbol: store.paused ? "play.fill" : "pause.fill",
                       help: store.paused ? "Resume live updates" : "Pause live updates") {
                store.paused.toggle()
                if !store.paused { store.refreshNow() }
            }
            IconButton(symbol: "arrow.clockwise", help: "Refresh now") { store.refreshNow() }
        }
    }
}

/// The panel's header, 40 tall: "Dashbar", the Local marker on a local build, the counts in words in their colours
/// ("1 need you" amber, "2 working" green; "5 idle" or "Paused" in tertiary when there's nothing else), then pause,
/// refresh and open window.
struct Header: View {
    @EnvironmentObject var store: Store
    @Environment(\.touchFriendly) private var touch

    var body: some View {
        HStack(spacing: UI.Instrument.barGap) {
            Text("Dashbar").font(UI.Instrument.Font.l3Bold).foregroundStyle(UI.Instrument.text).lineLimit(1)
            if BuildInfo.isLocal {
                Text("Local").font(UI.Instrument.Font.l1).foregroundStyle(UI.Instrument.text2)
                    .padding(.horizontal, UI.Instrument.Pill.localHorizontal)
                    .padding(.vertical, UI.Instrument.Pill.localVertical)
                    .overlay(Capsule().strokeBorder(UI.Instrument.hairStrong, lineWidth: UI.Instrument.hairline))
                    .fixedSize()
                    .help("A local build, not the installed release")
            }
            Spacer(minLength: 0)
            HeaderCounts(paused: store.paused, waiting: store.waitingCount, working: store.busyCount,
                         idle: max(0, store.sessions.count - store.waitingCount - store.busyCount))
            // On a touch Mac each button's 30-point hit area already holds the gap, so they sit edge to edge.
            HStack(spacing: touch ? 0 : UI.Instrument.Step.s2) {
                InstrumentIconButton(symbol: store.paused ? "play.fill" : "pause.fill",
                                     help: store.paused ? "Resume live updates" : "Pause live updates",
                                     glyph: UI.Instrument.IconButton.barGlyph, pressed: store.paused,
                                     color: UI.Instrument.text3) {
                    store.paused.toggle()
                    if !store.paused { store.refreshNow() }
                }
                InstrumentIconButton(symbol: "arrow.clockwise", help: "Refresh now",
                                     glyph: UI.Instrument.IconButton.barGlyph, color: UI.Instrument.text3) {
                    store.refreshNow()
                }
                InstrumentIconButton(symbol: "arrow.up.forward.app",
                                     help: GlobalShortcut.isEnabled ? "Open the Dashbar window (\(GlobalShortcut.display))" : "Open the Dashbar window",
                                     glyph: UI.Instrument.IconButton.barGlyph, color: UI.Instrument.text3) {
                    let panel = NSApp.keyWindow   // the menu bar panel this button was clicked in
                    AppWindow.shared.show(store: store)
                    panel?.orderOut(nil)          // the window takes over from it
                }
            }
            // The last button's glyph lines up with the content edge, its hover fill reaching into the gutter.
            .padding(.trailing, -UI.Instrument.Step.s6)
        }
        .frame(height: UI.Instrument.headerHeight)
        .padding(.horizontal, UI.Instrument.gutter)
    }
}

/// The header's counts in words. Pure values, so the gallery can show every state.
struct HeaderCounts: View {
    let paused: Bool
    let waiting: Int
    let working: Int
    let idle: Int

    var body: some View {
        HStack(spacing: UI.Instrument.barGap) {
            if paused {
                Text("Paused").font(UI.Instrument.Font.l2).foregroundStyle(UI.Instrument.text3)
            } else {
                if waiting > 0 {
                    Text("\(waiting) \(waiting == 1 ? "needs" : "need") you").font(UI.Instrument.Font.l2Medium)
                        .foregroundStyle(UI.Instrument.amber)
                        .help("An agent has stopped to ask for permission or an answer")
                }
                if working > 0 {
                    Text("\(working) working").font(UI.Instrument.Font.l2Medium).foregroundStyle(UI.Instrument.green)
                }
                if waiting == 0, working == 0, idle > 0 {
                    Text("\(idle) idle").font(UI.Instrument.Font.l2).foregroundStyle(UI.Instrument.text3)
                }
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
    }
}

extension KeyHint {
    /// The footer's hints when a tab gives none: only keys that work on every tab today. Each tab's worker passes its
    /// own (the mock's: "↑↓ select", "⏎ open", "⏎ allow once", "⌫ deny", "space tick", …) once the keys exist.
    static func defaults(for tab: PanelTab) -> [KeyHint] {
        switch tab {
        case .agents:
            // ↑↓ move between the Today rows, ⏎ opens one (`UsagePanel`); ⌘K goes to Overview's filter.
            return [KeyHint(key: "↑↓", word: "select"), KeyHint(key: "⏎", word: "open"),
                    KeyHint(key: "1–5", word: "tabs"), KeyHint(key: "⌘K", word: "filter")]
        case .servers:
            return [KeyHint(key: "↑↓", word: "select"), KeyHint(key: "⏎", word: "open"),
                    KeyHint(key: "1–5", word: "tabs"), KeyHint(key: "⌘K", word: "filter")]
        case .system:
            return [KeyHint(key: "1–5", word: "tabs"), KeyHint(key: "⌘K", word: "filter")]
        case .cleanup:
            return [KeyHint(key: "↑↓", word: "select"), KeyHint(key: "space", word: "tick"),
                    KeyHint(key: "⌫", word: "trash"), KeyHint(key: "⌘K", word: "filter")]
        default:
            return [KeyHint(key: "1–5", word: "tabs"), KeyHint(key: "⌘K", word: "filter")]
        }
    }
}

/// The panel's footer, 36 tall under a hairline: key hints that suit the tab, "7 GB rebuildable ›" while the clean-up
/// line shows, the filter's magnifier (⌘K) and the gear. While filtering, the field takes the hints' place, with an
/// optional count ("2 of 10"), "esc clears" and a close button.
struct PanelFooter: View {
    @EnvironmentObject var store: Store
    var hints: [KeyHint]
    @Binding var query: String
    @Binding var filtering: Bool
    var prompt: String
    var focused: FocusState<Bool>.Binding
    /// What the filter matched, "2 of 10", from the tab.
    var filterCount: String? = nil
    /// Bytes that can be rebuilt, or nil to leave the link out.
    var cleanupTotal: UInt64? = nil
    var openCleanup: () -> Void = {}
    var openFilter: () -> Void = {}
    @AppStorage(Notifier.defaultsKey) private var notify = true
    @ObservedObject private var updater = Updater.shared
    @Environment(\.touchFriendly) private var touch

    private var showsField: Bool { filtering || !query.isEmpty }

    var body: some View {
        HStack(spacing: touch ? 0 : UI.Instrument.Step.s4) {
            if showsField {
                field
            } else {
                KeyHintBar(hints: hints)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let cleanupTotal { CleanupLink(total: cleanupTotal, action: openCleanup) }
                InstrumentIconButton(symbol: "magnifyingglass", help: "Filter (⌘K)",
                                     glyph: UI.Instrument.IconButton.barGlyph, color: UI.Instrument.text3, action: openFilter)
            }
            gear
        }
        .padding(.trailing, -UI.Instrument.Step.s6)
        .frame(height: UI.Instrument.footerHeight)
        .overlay(alignment: .top) { Hairline() }
        .padding(.horizontal, UI.Instrument.gutter)
        .padding(.top, UI.Instrument.footerGap)
    }

    private func close() {
        query = ""
        filtering = false
        focused.wrappedValue = false
    }

    private var field: some View {
        HStack(spacing: UI.Instrument.Step.s6) {
            Image(systemName: "magnifyingglass").font(.system(size: UI.Instrument.Size.glyph))
                .foregroundStyle(UI.Instrument.text3).accessibilityHidden(true)
            TextField(prompt, text: $query)
                .textFieldStyle(.plain)
                .font(UI.Instrument.Font.l2)
                .foregroundStyle(UI.Instrument.text)
                .focused(focused)
                .onExitCommand(perform: close)
                .accessibilityLabel("Filter")
            if let filterCount {
                Text(filterCount).font(UI.Instrument.Font.l1).foregroundStyle(UI.Instrument.text3).monospacedDigit().fixedSize()
            }
            if !query.isEmpty { KeyHint(key: "esc", word: "clears") }
            InstrumentIconButton(symbol: "xmark", help: "Close filter", glyph: UI.Instrument.IconButton.glyph,
                                 color: UI.Instrument.text3, action: close)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var gear: some View {
        Menu {
            SettingsButton { Text("Settings…") }
                .keyboardShortcut(",")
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
            Button("Quit Dashbar") { NSApp.terminate(nil) }.keyboardShortcut("q")
        } label: {
            Image(systemName: "gearshape").font(.system(size: UI.Instrument.IconButton.barGlyph))
        }
        .help("Settings")
        .accessibilityLabel("Settings")
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: UI.Instrument.IconButton.size, height: UI.Instrument.IconButton.size)
        .touchTarget()
        .foregroundStyle(UI.Instrument.text3)
    }
}

/// "7 GB rebuildable ›": the size in primary, the rest secondary. Opens the Clean-up tab.
struct CleanupLink: View {
    let total: UInt64
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            (Text(Fmt.diskBytes(total)).fontWeight(.medium).foregroundStyle(UI.Instrument.text)
             + Text(" rebuildable ›").foregroundStyle(hover ? UI.Instrument.text : UI.Instrument.text2))
                .font(UI.Instrument.Font.l2)
                .monospacedDigit()
                .lineLimit(1)
                .padding(.horizontal, UI.Instrument.Step.s6)
                .frame(height: UI.Instrument.IconButton.size)
                .background(RoundedRectangle(cornerRadius: UI.Instrument.IconButton.radius, style: .continuous)
                    .fill(hover ? UI.Instrument.fillHover : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .onHover { hover = $0 }
        .fixedSize()
        .help("Show the folders on the Clean-up tab (⌘5)")
        .accessibilityLabel("\(Fmt.diskBytes(total)) of rebuildable caches")
    }
}
