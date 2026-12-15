import Foundation
import Testing
@testable import Dashbar

/// What a newcomer reads first: the first run's rows, the hint under a waiting permission prompt, what Stop says, and
/// the figures VoiceOver reads.
@Suite struct FirstRunWordingTests {
    func session(waitingFor: String?, agent: SessionAgent = .claude) -> LiveSession {
        LiveSession(id: "s1", pid: 1, name: "Task", cwd: "/p/shop", status: "waiting", since: Date(timeIntervalSince1970: 0),
                    entrypoint: "cli", root: "/p/shop", waitingFor: waitingFor, agent: agent)
    }

    // MARK: First run

    @Test func welcomeNamesEveryToolDashbarReads() {
        for tool in ["Claude Code", "Codex", "GitHub Copilot", "OpenCode", "Gemini CLI", "Antigravity"] {
            #expect(OnboardingView.welcome.contains(tool), "\(tool)")
        }
    }

    @Test func islandRowSaysWhereToSwitchItAndIsTrueOnATouchMac() {
        let on = OnboardingView.islandDetail(on: true, touch: false)
        #expect(on.contains("Turn it off in " + OnboardingView.place("Notifications")))
        // On a touch Mac it starts off, so the row never claims a banner will appear.
        let touch = OnboardingView.islandDetail(on: false, touch: true)
        #expect(touch.hasPrefix("Off on this Mac") && touch.contains("Turn it on in " + OnboardingView.place("Notifications")))
        #expect(OnboardingView.islandDetail(on: false, touch: false).hasPrefix("Off."))
        // Someone on a touch Mac who turned it on is told it's on.
        #expect(OnboardingView.islandDetail(on: true, touch: true) == on)
    }

    @Test func cleanupRowNeverSaysNoFoldersYet() {
        let none = OnboardingView.cleanupDetail([])
        #expect(!none.contains("no folders"))
        #expect(none.contains("Choose your projects' folders"))
        #expect(OnboardingView.cleanupDetail(["~/Code"]).contains("in ~/\u{2060}Code."))
        #expect(OnboardingView.folders(["~/a", "~/b", "~/c", "~/d"]) == "~/\u{2060}a, ~/\u{2060}b and 2 more")
    }

    // MARK: The waiting card

    @Test func answeringHintOnlyForClaudesPermissionPromptsWithoutTheHook() {
        #expect(OverviewPromptBlock.offersAnswering(session(waitingFor: "permission prompt"), hookAdded: false))
        #expect(!OverviewPromptBlock.offersAnswering(session(waitingFor: "permission prompt"), hookAdded: true))
        // A question can't be answered in Dashbar, hook or not.
        #expect(!OverviewPromptBlock.offersAnswering(session(waitingFor: "input needed"), hookAdded: false))
        #expect(!OverviewPromptBlock.offersAnswering(session(waitingFor: nil), hookAdded: false))
        // Nor can another tool's prompt.
        #expect(!OverviewPromptBlock.offersAnswering(session(waitingFor: "permission prompt", agent: .codex), hookAdded: false))
        // It speaks of the next prompt: the one already asked stays in the session.
        #expect(OverviewPromptBlock.answeringHint.contains("next time"))
        #expect(OverviewPromptBlock.answeringHint.contains("Settings"))
        #expect(SettingsTab.permissionPrompts == .integrations)
    }

    // MARK: Stopping a server

    @Test func stopSaysWhatHappened() {
        #expect(ServerStop.Note(name: "node next dev", port: 3000, state: .stopping).words == "Stopping node next dev on :3000…")
        #expect(ServerStop.Note(name: "node next dev", port: 3000, state: .stopped).words == "Stopped node next dev on :3000.")
        #expect(ServerStop.Note(name: "node next dev", port: 3000, state: .stillRunning).words
                == "Still running: node next dev on :3000. Stop it in its own terminal, or try again.")
        #expect(ServerStop.after(port: 3000, listening: [5173, 3000]) == .stillRunning)
        #expect(ServerStop.after(port: 3000, listening: [5173]) == .stopped)
    }

    // MARK: VoiceOver

    @Test func figuresAreSpokenAsSpansNotClockTimes() {
        #expect(ReadoutFigure(value: "0:24", dim: ".8", caption: "left to answer").spoken == "24 seconds left to answer")
        #expect(ReadoutFigure(value: "4:10", dim: ".0", caption: "left").spoken == "4 minutes 10 seconds left")
        #expect(ReadoutFigure(value: "37m", caption: "until the 5-hour limit is used up").spoken
                == "37 minutes until the 5-hour limit is used up")
        #expect(ReadoutFigure(value: "4m 10s", caption: "in shop").spoken == "4 minutes 10 seconds in shop")
        #expect(ReadoutFigure(value: "7", unit: "GB", caption: "rebuildable").spoken == "7 GB rebuildable")
        #expect(InstrumentSpeech.countdown("1:02:07") == "62 minutes 7 seconds")
        #expect(InstrumentSpeech.countdown("soon") == "soon")
    }
}
