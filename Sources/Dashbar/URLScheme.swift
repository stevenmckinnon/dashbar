import AppKit

// MARK: - dashbar://jump

/// Dashbar's URL scheme: `dashbar://jump` does what the jump shortcut does (`Store.jumpToAgent`), so another app (a
/// T3 Code frontend, a script, a launcher) can send you to the agent that needs you.
///
/// The release answers `dashbar://`, a local build `dashbar-local://` (build.sh writes each into its Info.plist), so the
/// two copies never fight over one scheme. Like the shortcut, a jump only brings an app forward: it never answers a
/// prompt, types into a session or hands anything back to whoever opened the URL. Anything else is ignored.
enum DashbarURL {
    enum Action: Equatable { case jump }

    /// This copy's scheme, as build.sh registers it.
    static var scheme: String { BuildInfo.isLocal ? "dashbar-local" : "dashbar" }

    /// `dashbar://jump`, `dashbar:jump` and `dashbar://jump/` all jump; case doesn't matter and a query is ignored.
    /// Pure, so it's tested (`URLSchemeTests`).
    static func action(for url: URL, scheme: String = scheme) -> Action? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        let host = url.host?.lowercased()
        let path = url.path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        // `dashbar://jump` has a host; `dashbar:jump` has only a path.
        let name = (host?.isEmpty == false) ? host! + (path.isEmpty ? "" : "/" + path) : path
        return name == "jump" ? .jump : nil
    }
}

/// Takes the URLs macOS hands the app and runs them once the store has its first reading of sessions, so a URL that
/// launches Dashbar still finds the agent instead of an empty list.
@MainActor
final class URLSchemeHandler {
    static let shared = URLSchemeHandler()
    private init() {}
    /// A fresh handler for `URLSchemeTests`, so the shared one's state never leaks between tests.
    static func makeForTests() -> URLSchemeHandler { URLSchemeHandler() }

    /// What a jump does; set by the store.
    var jump: (() -> Void)?
    private var ready = false
    private var pending: DashbarURL.Action?

    func open(_ urls: [URL]) {
        guard let action = urls.lazy.compactMap({ DashbarURL.action(for: $0) }).last else { return }
        if ready { run(action) } else { pending = action }
    }

    /// The store calls this after its first live reading.
    func storeIsReady() {
        guard !ready else { return }
        ready = true
        if let pending { self.pending = nil; run(pending) }
    }

    private func run(_ action: DashbarURL.Action) {
        switch action {
        case .jump: jump?()
        }
    }
}

/// Installs the "open URL" Apple event handler. SwiftUI's own handler drops URLs in an app with no window scene for
/// them (a MenuBarExtra never sees `application(_:open:)`), so Dashbar takes the event itself. Installed again once
/// launching has finished, in case SwiftUI put its own back in between; installing twice only replaces it.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) { installURLHandler() }
    func applicationDidFinishLaunching(_ notification: Notification) { installURLHandler() }

    private func installURLHandler() {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleGetURL(_:withReply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass),
                                                     andEventID: AEEventID(kAEGetURL))
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: string) else { return }
        MainActor.assumeIsolated { URLSchemeHandler.shared.open([url]) }
    }
}
