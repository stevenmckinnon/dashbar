import Foundation
import Testing
@testable import Dashbar

@Suite struct NotificationRulesTests {
    func request(_ id: String = String(repeating: "a", count: 32), tool: String = "Bash",
                 input: [String: String]) -> PermissionRequest {
        PermissionRequest(id: id, sessionId: "s1", cwd: "/p/shop", tool: tool, input: input, agentType: nil,
                          created: Date(timeIntervalSince1970: 0), expires: Date(timeIntervalSince1970: 60), pid: 1)
    }

    func session(_ id: String = "s1", since: TimeInterval = 1_800_000_000) -> LiveSession {
        LiveSession(id: id, pid: 1, name: id, cwd: "/dev/\(id)", status: "idle", since: Date(timeIntervalSince1970: since),
                    entrypoint: "cli", root: "/dev/\(id)")
    }

    func tempClaims() -> (AnnouncementClaims, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("dashbar-notify-\(UUID().uuidString)")
        return (AnnouncementClaims(folder: folder), folder)
    }

    // MARK: Allow Once only on a request shown whole

    @Test func aShortRequestOffersAllowAndShowsAllOfIt() {
        let r = request(input: ["command": "npm test"])
        #expect(NotificationRules.offersAllow(r))
        #expect(NotificationRules.category(for: r) == NotificationRules.permissionCategory)
        #expect(NotificationRules.permissionBody(r) == "Run a command: npm test")
    }

    @Test func aRequestTheCardCutsShortOffersOnlyDeny() {
        // The panel's own test decides, at its own limits: 100 characters is whole, 101 is cut short.
        let hundred = String(repeating: "x", count: 100)
        #expect(NotificationRules.offersAllow(request(input: ["command": hundred])))
        let long = request(input: ["command": "rm -rf ./build && " + String(repeating: "y", count: 90)])
        #expect(PromptFocus.clamps(long.shownDetail!))
        #expect(!NotificationRules.offersAllow(long))
        #expect(NotificationRules.category(for: long) == NotificationRules.permissionDenyOnlyCategory)

        // Two lines are whole; three are cut short, however short each is.
        #expect(NotificationRules.offersAllow(request(input: ["command": "cd app\nnpm test"])))
        #expect(!NotificationRules.offersAllow(request(input: ["command": "cd app\nnpm i\nnpm test"])))
    }

    @Test func theNotificationAgreesWithThePanelForEveryLength() {
        for n in [1, 60, 99, 100, 101, 159, 160, 161, 400] {
            let r = request(input: ["command": String(repeating: "z", count: n)])
            #expect(NotificationRules.offersAllow(r) == !PromptFocus.clamps(r.shownDetail!), "length \(n)")
        }
    }

    @Test func whenAllowIsOfferedTheBodyKeepsTheLineBreaks() {
        // Folded onto one line, "echo hi" then "rm x" would read as one command; shown whole, it reads as two.
        let r = request(input: ["command": "echo hi\nrm x"])
        #expect(NotificationRules.permissionBody(r) == "Run a command: echo hi\nrm x")
        // Cut short: the one-line summary, and no Allow.
        let long = request(input: ["command": String(repeating: "a", count: 300)])
        #expect(NotificationRules.permissionBody(long) == long.oneLine)
        #expect(NotificationRules.permissionBody(long).hasSuffix("…"))
    }

    @Test func nothingLeftInTheTerminalMeansNoAllow() {
        // The command was too long to pass to Dashbar: there is nothing to read, so nothing to allow here.
        #expect(!NotificationRules.offersAllow(request(input: [:])))
        // An edit's change is shown only in the terminal, even though its path is short.
        #expect(!NotificationRules.offersAllow(request(tool: "Edit", input: ["file_path": "/p/shop/a.swift"])))
        #expect(!NotificationRules.offersAllow(request(tool: "Write", input: ["file_path": "/p/shop/a.swift"])))
        // A read shows all there is to it.
        #expect(NotificationRules.offersAllow(request(tool: "Read", input: ["file_path": "/p/shop/a.swift"])))
    }

    // MARK: A click opens the prompt in Dashbar

    @Test func aClickGoesToTheWorkspacePageOrOverview() {
        #expect(NotificationRules.permissionPage(root: "/p/shop", workspaceRoots: ["/p/shop", "/p/docs"]) == .workspace("/p/shop"))
        #expect(NotificationRules.permissionPage(root: "/elsewhere", workspaceRoots: ["/p/shop"]) == .tab(.overview))
        #expect(NotificationRules.permissionPage(root: nil, workspaceRoots: ["/p/shop"]) == .tab(.overview))
    }

    // MARK: No finished banner while you're looking

    @Test func finishedIsSkippedOnlyWhileTheSessionsAppIsInFront() {
        #expect(NotificationRules.skipsFinished(frontmostApp: "/Applications/iTerm.app", sessionHost: "/Applications/iTerm.app"))
        #expect(NotificationRules.skipsFinished(frontmostApp: "/Applications/iTerm.app/", sessionHost: "/Applications/iTerm.app"))
        #expect(!NotificationRules.skipsFinished(frontmostApp: "/Applications/Safari.app", sessionHost: "/Applications/iTerm.app"))
        // Unknown either way (under tmux there is no app above the session): post as before.
        #expect(!NotificationRules.skipsFinished(frontmostApp: "/Applications/iTerm.app", sessionHost: nil))
        #expect(!NotificationRules.skipsFinished(frontmostApp: nil, sessionHost: "/Applications/iTerm.app"))
        #expect(!NotificationRules.skipsFinished(frontmostApp: "", sessionHost: ""))
    }

    // MARK: One notification per moment across copies

    @Test func keysNameTheMomentAndNeverMeetTheAnnouncements() {
        let s = session(since: 1_800_000_123.7)
        #expect(NotificationRules.finishedKey(session: s) == "notify-finished-s1-1800000123")
        #expect(NotificationRules.waitingKey(session: s) == "notify-waiting-s1-1800000123")
        #expect(NotificationRules.permissionKey(requestID: "abc") == "notify-permission-abc")
        #expect(NotificationRules.finishedKey(session: s) != Announcement.key(for: IslandEvent(kind: .finished(after: 30), sessionID: "s1")))
        // A later finish of the same session is a different moment.
        #expect(NotificationRules.finishedKey(session: s) != NotificationRules.finishedKey(session: session(since: 1_800_000_200)))
    }

    @Test func twoCopiesPostOneNotification() {
        let (claims, folder) = tempClaims()
        defer { try? FileManager.default.removeItem(at: folder) }
        var release = NotificationClaims(claims: claims), local = NotificationClaims(claims: AnnouncementClaims(folder: folder))
        let now = Date()
        let key = NotificationRules.finishedKey(session: session())
        let p1 = release.shouldPost(key, window: NotificationRules.sessionClaimWindow, now: now)
        #expect(p1)
        let p2 = local.shouldPost(key, window: NotificationRules.sessionClaimWindow, now: now.addingTimeInterval(50))
        #expect(!p2)

        let permission = NotificationRules.permissionKey(requestID: String(repeating: "b", count: 32))
        let p3 = local.shouldPost(permission, window: NotificationRules.permissionClaimWindow, now: now)
        #expect(p3)
        let p4 = release.shouldPost(permission, window: NotificationRules.permissionClaimWindow, now: now.addingTimeInterval(1))
        #expect(!p4)
    }

    @Test func oneCopyAloneNeverLosesANotification() {
        let (claims, folder) = tempClaims()
        defer { try? FileManager.default.removeItem(at: folder) }
        var only = NotificationClaims(claims: claims)
        let now = Date()
        // Two moments of one session whose file gave the same time (an older Claude Code without statusUpdatedAt):
        // the second shares the first's key inside its window, and is still this copy's to post.
        let key = NotificationRules.waitingKey(session: session())
        let p5 = only.shouldPost(key, window: NotificationRules.sessionClaimWindow, now: now)
        #expect(p5)
        let p6 = only.shouldPost(key, window: NotificationRules.sessionClaimWindow, now: now.addingTimeInterval(10))
        #expect(p6)
        // …while the other copy, seeing that second moment, still stays quiet.
        var other = NotificationClaims(claims: claims)
        let p7 = other.shouldPost(key, window: NotificationRules.sessionClaimWindow, now: now.addingTimeInterval(11))
        #expect(!p7)
    }

    @Test func theRuleBehindTheClaim() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(NotificationRules.posts(wonClaim: true, ownClaim: nil, window: 120, now: now))
        #expect(!NotificationRules.posts(wonClaim: false, ownClaim: nil, window: 120, now: now))           // the other copy's
        #expect(NotificationRules.posts(wonClaim: false, ownClaim: now.addingTimeInterval(-30), window: 120, now: now))
        // Past its window another copy may have taken the key over, so this copy's old claim no longer counts.
        #expect(!NotificationRules.posts(wonClaim: false, ownClaim: now.addingTimeInterval(-120), window: 120, now: now))
    }

    @Test func claimsStayFewAndHoldNoText() throws {
        let (claims, folder) = tempClaims()
        defer { try? FileManager.default.removeItem(at: folder) }
        var copy = NotificationClaims(claims: claims)
        let now = Date()
        _ = copy.shouldPost(NotificationRules.finishedKey(session: session()), window: 120, now: now)
        let file = folder.appendingPathComponent(NotificationRules.finishedKey(session: session()))
        #expect(try Data(contentsOf: file).isEmpty)
        // A claim from two days ago is cleared by the next claim, so the folder never grows without bound.
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-2 * 86400)], ofItemAtPath: file.path)
        _ = copy.shouldPost(NotificationRules.finishedKey(session: session("s2")), window: 120, now: now)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        // And this copy forgets its own claims once their window has passed.
        _ = copy.shouldPost(NotificationRules.finishedKey(session: session("s3")), window: 120, now: now.addingTimeInterval(500))
        #expect(copy.own.count == 1)
    }
}

@Suite struct LimitAlertWindowTests {
    // On a bucket's edge: 1_800_000_000 is bucket 2_000_000 exactly, so +449 s rounds down and +451 s rounds up.
    let now = Date(timeIntervalSince1970: 1_800_000_000 - 600)   // near the end, so 85% is on pace, not running out
    func fiveHour(_ used: Double, resetsAt: TimeInterval) -> RateLimit {
        RateLimit(label: "5-hour", usedPercent: used, resetsAt: Date(timeIntervalSince1970: resetsAt), window: 5 * 3600)
    }

    @Test func aResetTimeJitteringAcrossABucketEdgeAlertsOnce() {
        let first = LimitAlerts.check(provider: "Codex", limits: [fiveHour(85, resetsAt: 1_800_000_449)], sent: [], now: now)
        #expect(first.map(\.kind) == [.nearlyUsed])
        let sent = Set(first.map(\.sentKey))
        #expect(LimitAlerts.check(provider: "Codex", limits: [fiveHour(86, resetsAt: 1_800_000_451)], sent: sent, now: now).isEmpty)
        // And back again.
        #expect(LimitAlerts.check(provider: "Codex", limits: [fiveHour(86, resetsAt: 1_800_000_448)], sent: sent, now: now).isEmpty)
    }

    @Test func aMoreUrgentAlertKeepsTheSameWindow() {
        let first = LimitAlerts.check(provider: "Codex", limits: [fiveHour(85, resetsAt: 1_800_000_449)], sent: [], now: now)
        let usedUp = LimitAlerts.check(provider: "Codex", limits: [fiveHour(100, resetsAt: 1_800_000_451)],
                                       sent: Set(first.map(\.sentKey)), now: now)
        #expect(usedUp.map(\.kind) == [.usedUp])
        #expect(usedUp.first?.window == first.first?.window)   // so the claim between copies names one window too
    }

    @Test func theNextWindowIsStillNews() {
        let sent = Set(LimitAlerts.check(provider: "Codex", limits: [fiveHour(85, resetsAt: 1_800_000_449)], sent: [], now: now).map(\.sentKey))
        // The window after (five hours on) is news again, not jitter.
        #expect(LimitAlerts.check(provider: "Codex", limits: [fiveHour(85, resetsAt: 1_800_018_449)], sent: sent, now: now).map(\.kind) == [.nearlyUsed])
        // Another limit or provider with the same reset time is its own window.
        #expect(LimitAlerts.check(provider: "Claude", limits: [fiveHour(85, resetsAt: 1_800_000_451)], sent: sent, now: now).map(\.kind) == [.nearlyUsed])
    }
}
