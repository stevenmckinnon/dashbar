import Foundation

/// The decisions behind Dashbar's own notifications (an agent finished, needs you, or asks permission), kept pure so
/// tests can prove them without the notification centre. `Notifier` (Features.swift) only asks these and posts.
enum NotificationRules {
    // MARK: Permission prompts

    /// A permission notification with Allow Once and Deny.
    static let permissionCategory = "dashbar.permission"
    /// One with Deny only: the request is shown cut short, so allowing it waits until it has been read in Dashbar.
    static let permissionDenyOnlyCategory = "dashbar.permission.denyonly"

    /// Whether a permission notification may offer Allow Once: only when it shows the whole request. That uses the
    /// panel's own test for a request shown cut short (`PromptFocus.clamps`: over 100 characters or two lines), so the
    /// two can't drift, and also needs nothing of the request to have stayed in the terminal (`omittedNote`: input too
    /// long to pass to Dashbar, or an edit's change), which the panel says in a note a notification has no room for.
    static func offersAllow(_ r: PermissionRequest) -> Bool {
        guard r.omittedNote == nil, let detail = r.shownDetail else { return false }
        return !PromptFocus.clamps(detail)
    }

    static func category(for r: PermissionRequest) -> String {
        offersAllow(r) ? permissionCategory : permissionDenyOnlyCategory
    }

    /// "Run a command: npm test". With Allow Once on offer it is the whole request with its line breaks, so what is
    /// allowed is exactly what was read; otherwise the one-line summary, which may be cut short.
    static func permissionBody(_ r: PermissionRequest) -> String {
        guard offersAllow(r), let detail = r.shownDetail else { return r.oneLine }
        return "\(r.action): \(detail)"
    }

    /// Where a click on a permission notification goes: the Dashbar window's page for that workspace, whose session
    /// table shows the prompt in full with Allow once and Deny; the window's Overview when the folder isn't a workspace.
    static func permissionPage(root: String?, workspaceRoots: [String]) -> AppPage {
        if let root, workspaceRoots.contains(root) { return .workspace(root) }
        return .tab(.overview)
    }

    // MARK: Finished, while you're already looking

    /// No "finished" banner while the app the session runs in is the frontmost app: the person is already looking at it
    /// (the island and the menu bar's "Done" still show). Unknown on either side means post as before.
    static func skipsFinished(frontmostApp: String?, sessionHost: String?) -> Bool {
        guard let frontmostApp, let sessionHost, !frontmostApp.isEmpty, !sessionHost.isEmpty else { return false }
        func normal(_ path: String) -> String { URL(fileURLWithPath: path).standardizedFileURL.path.lowercased() }
        return normal(frontmostApp) == normal(sessionHost)
    }

    // MARK: One notification per moment across copies

    /// The same moment as every running copy of Dashbar sees it (the release and a local build read the same session
    /// files). A session's `since` is the time its own file gives for the state it is in, so two copies agree on it and
    /// two different moments of one session almost always differ. Prefixed so they never meet the VoiceOver
    /// announcements' claims (`Announcement.key`) in the same folder.
    static func finishedKey(session: LiveSession) -> String {
        "notify-finished-\(session.id)-\(Int(session.since.timeIntervalSince1970))"
    }

    static func waitingKey(session: LiveSession) -> String {
        "notify-waiting-\(session.id)-\(Int(session.since.timeIntervalSince1970))"
    }

    /// A request's id is 128 random bits, so this key is one request's and nothing else's.
    static func permissionKey(requestID: String) -> String { "notify-permission-" + requestID }

    /// Long enough to cover the other copy reading the same change late (with its panel closed, some tools are read
    /// once a minute); a prompt lives as long as the hook waits.
    static let sessionClaimWindow: TimeInterval = 120
    static let permissionClaimWindow = TimeInterval(PermissionBridge.hookTimeout)

    /// Whether this copy posts, given whether it just won the claim on disk and when it last claimed this key itself.
    /// A key it holds itself, still inside the window (so no other copy can have taken it over), means a second moment
    /// that happens to share the key in this same copy: post it, so one copy running alone never loses a notification.
    static func posts(wonClaim: Bool, ownClaim: Date?, window: TimeInterval, now: Date) -> Bool {
        if wonClaim { return true }
        guard let ownClaim else { return false }
        // A second's margin: the file is made just before `ownClaim` is noted.
        return now.timeIntervalSince(ownClaim) < window - 1
    }
}

/// Claims a notification between the copies of Dashbar that are running, through the same shared folder of empty
/// files as the limit alerts and VoiceOver announcements (`AnnouncementClaims`): the first copy to claim a moment posts
/// it, the other stays quiet. A copy older than this one claims nothing, so with it both still post. Only a copy that
/// is about to post claims, so one with the notification turned off never silences one that has it on. The folder is
/// pruned of claims older than a day on every claim, so it never grows without bound.
struct NotificationClaims {
    let claims: AnnouncementClaims
    /// The keys this copy has claimed, with when and for how long: each kept only for its window.
    private(set) var own: [String: (at: Date, window: TimeInterval)] = [:]

    init(claims: AnnouncementClaims = .default) { self.claims = claims }

    mutating func shouldPost(_ key: String, window: TimeInterval, now: Date = Date()) -> Bool {
        own = own.filter { now.timeIntervalSince($0.value.at) < $0.value.window }
        let won = claims.claim(key, window: window, now: now)
        let posts = NotificationRules.posts(wonClaim: won, ownClaim: own[key]?.at, window: window, now: now)
        if won { own[key] = (now, window) }
        return posts
    }
}
