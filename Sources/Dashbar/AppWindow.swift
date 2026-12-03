import SwiftUI
import AppKit

/// What the Dashbar window shows: one of the panel's pages, or a workspace.
enum AppPage: Hashable {
    case tab(PanelTab)
    /// Plan limits and usage over time.
    case history
    case workspace(String)

    /// Saved between launches as "tab:agents" or "workspace:/path/to/project".
    var key: String {
        switch self {
        case .tab(let t): return "tab:" + t.rawValue
        case .history: return "history"
        case .workspace(let root): return "workspace:" + root
        }
    }

    init?(key: String) {
        if key == "history" { self = .history; return }
        if key.hasPrefix("tab:"), let t = PanelTab(rawValue: String(key.dropFirst(4))) { self = .tab(t); return }
        if key.hasPrefix("workspace:") { self = .workspace(String(key.dropFirst(10))); return }
        return nil
    }
}

/// The window's selection, kept outside the view so the panel, the shortcut and notifications can choose the page.
@MainActor
final class AppWindowModel: ObservableObject {
    static let pageKey = "appPage"
    @Published var page: AppPage {
        didSet { UserDefaults.standard.set(page.key, forKey: Self.pageKey) }
    }
    /// Bumped by the Go menu's "Filter Workspaces" (⌘K); the view focuses its filter field.
    @Published var filterRequests = 0
    static let sidebarKey = "windowSidebarShown"
    /// The sidebar shown or collapsed (the toolbar's sidebar button, View → Hide Sidebar, ⌃⌘S), kept between launches.
    @Published var sidebarShown: Bool {
        didSet { UserDefaults.standard.set(sidebarShown, forKey: Self.sidebarKey) }
    }

    init(page: AppPage? = nil) {
        self.page = page ?? UserDefaults.standard.string(forKey: Self.pageKey).flatMap(AppPage.init(key:)) ?? .tab(.overview)
        sidebarShown = UserDefaults.standard.object(forKey: Self.sidebarKey) == nil || UserDefaults.standard.bool(forKey: Self.sidebarKey)
    }
}

/// Dashbar as an ordinary app window: a sidebar of pages and workspaces, with the chosen one beside it. Opened from the
/// panel's button, ⌃⌥D or a notification; the menu bar panel stays the quick glance. A plain NSWindow rather than a
/// SwiftUI `Window` scene, which would open by itself at launch on macOS 14.
@MainActor
final class AppWindow: NSObject, NSWindowDelegate {
    static let shared = AppWindow()
    /// "Keep on top". The key dates from when this window was the narrow popout.
    static let floatKey = "popoutFloat"
    /// Where the Overview table has dropped Energy, then CPU, and every page still fits without clipping.
    static let minimumSize = NSSize(width: UI.Instrument.Window.minimum.width, height: UI.Instrument.Window.minimum.height)

    /// The window's chrome: a transparent title bar 52 tall (an empty unified toolbar), so the traffic lights sit
    /// centred in the sidebar's top row and the page's toolbar draws itself under the title bar. Shared with the
    /// `--app` snapshot, so renders show the same chrome.
    static func configureChrome(_ window: NSWindow) {
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        let toolbar = NSToolbar(identifier: "DashbarWindow")
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified
    }

    let model = AppWindowModel()
    private var window: NSWindow?

    var isVisible: Bool { window?.isVisible == true }

    func show(store: Store, page: AppPage? = nil) {
        if let page { model.page = page }
        if window == nil { window = makeWindow(store: store) }
        guard let window else { return }
        // Dashbar has no Dock icon by default; a visible window needs one to be focusable and to show the app menu.
        NSApp.setActivationPolicy(.regular)
        BuildInfo.applyLocalIcon()
        applyLevel()
        // Come to the desktop being looked at, not the one the window was left on (see `SettingsOpener.bringForward`).
        window.collectionBehavior.insert([.moveToActiveSpace, .fullScreenAuxiliary])
        window.makeKeyAndOrderFront(nil)
        // AppKit would put the cursor in the sidebar's filter field; it waits for ⌘K or a click instead.
        DispatchQueue.main.async { window.makeFirstResponder(nil) }
        NSApp.activate()
    }

    /// The shortcut's action: bring the window up, or close it if it's already in front.
    func toggle(store: Store) {
        if let window, window.isVisible, window.isKeyWindow, NSApp.isActive {
            window.performClose(nil)
        } else {
            show(store: store)
        }
    }

    /// The Go menu's page items. They only act on the window while it's in front: with the panel open instead, its own
    /// shortcuts take the key first anyway.
    func go(to page: AppPage) {
        guard let window, window.isKeyWindow else { return }
        model.page = page
    }

    func focusFilter() {
        guard let window, window.isKeyWindow else { return }
        model.filterRequests += 1
    }

    /// View → Hide Sidebar / Show Sidebar (⌃⌘S), as the toolbar's sidebar button does.
    func toggleSidebar() {
        guard let window, window.isKeyWindow else { return }
        model.sidebarShown.toggle()
    }

    /// Applies the "keep on top" setting to the open window.
    func applyLevel() {
        window?.level = UserDefaults.standard.bool(forKey: Self.floatKey) ? .floating : .normal
    }

    private func makeWindow(store: Store) -> NSWindow {
        let host = NSHostingController(rootView: AppView(model: model).environmentObject(store))
        // The window sets the size; the view only sets the minimum (AppView's minWidth and minHeight). With no options
        // SwiftUI resets the window's minimum to zero, so it could be dragged down to the traffic lights.
        host.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: host)
        Self.configureChrome(window)
        window.title = BuildInfo.appName
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(UI.Instrument.Window.size)
        if !window.setFrameAutosaveName("DashbarWindow") { window.center() }
        // A frame saved while there was no minimum can be smaller than it.
        let saved = window.contentRect(forFrameRect: window.frame).size
        if saved.width < Self.minimumSize.width || saved.height < Self.minimumSize.height {
            window.setContentSize(NSSize(width: max(saved.width, Self.minimumSize.width),
                                         height: max(saved.height, Self.minimumSize.height)))
            window.center()
        }
        return window
    }

    func windowWillClose(_ notification: Notification) {
        // Drop the view so the store sees it disappear, then go back to menu-bar-only.
        let closing = window
        window = nil
        if !SettingsOpener.isVisible { NSApp.setActivationPolicy(.accessory) }
        DispatchQueue.main.async { closing?.contentViewController = nil }
    }
}
