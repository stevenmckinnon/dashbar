import Foundation
import Testing
@testable import Dashbar

/// Answering permission prompts from the keyboard: which prompt is ringed and what each key does.
@Suite struct PromptFocusTests {
    let t0 = Date(timeIntervalSince1970: 1_796_308_320)
    typealias P = PromptFocus.Prompt

    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }
    /// The mock's three prompts: a permission in billing-api (oldest), a question in billing-api, a permission in storefront-web.
    var three: [P] {
        [P(id: "p1", asked: at(-130), answerable: true), P(id: "p2", asked: at(-65), answerable: false),
         P(id: "p3", asked: at(-40), answerable: true)]
    }
    /// Page order: each workspace row, then its prompts.
    let stops: [PromptFocus.Stop] = [.row("billing"), .prompt("p1"), .prompt("p2"), .row("storefront"), .prompt("p3"), .row("mobile")]

    /// A model that has shown its prompts long enough for keys to act.
    private func settled(_ ps: [P]) -> PromptFocus { PromptFocus(prompts: ps, now: t0) }
    private let later: TimeInterval = 5

    @Test func startsOnTheOldestAnswerablePrompt() {
        let f = settled(three)
        #expect(f.ringed == "p1" && f.cursor == .prompt("p1") && f.drawsRing)
        // A question oldest: the ring starts on the oldest prompt that can be answered here.
        let q = settled([P(id: "q", asked: at(-90), answerable: false), P(id: "p", asked: at(-30), answerable: true)])
        #expect(q.ringed == "p")
        // Only questions: the oldest one, so ⌘O still has a target.
        #expect(settled([P(id: "q2", asked: at(-10), answerable: false), P(id: "q1", asked: at(-20), answerable: false)]).ringed == "q1")
    }

    @Test func arrowsMoveThroughRowsAndPromptsInPageOrder() {
        var f = settled(three)
        #expect(f.press(.down, stops: stops, textFieldFocused: false, now: at(later)) == .moved)
        #expect(f.cursor == .prompt("p2") && f.ringed == "p2")
        _ = f.press(.down, stops: stops, textFieldFocused: false, now: at(later))
        #expect(f.cursor == .row("storefront") && f.ringed == "p2")   // a row leaves the ring where it was
        #expect(f.press(.returnKey, stops: stops, textFieldFocused: false, now: at(later)) == .openRow("storefront"))
        _ = f.press(.down, stops: stops, textFieldFocused: false, now: at(later))
        #expect(f.ringed == "p3")
        for _ in 0..<5 { _ = f.press(.up, stops: stops, textFieldFocused: false, now: at(later)) }
        #expect(f.cursor == .row("billing") && f.ringed == "p1")    // stops at the top, the ring on the last prompt passed
        for _ in 0..<9 { _ = f.press(.down, stops: stops, textFieldFocused: false, now: at(later)) }
        #expect(f.cursor == .row("mobile"))
    }

    @Test func aNewPromptNeverTakesTheRing() {
        var f = settled(three)
        _ = f.press(.down, stops: stops, textFieldFocused: false, now: at(later))   // ring on p2
        f.update(prompts: three + [P(id: "p4", asked: at(later), answerable: true)], now: at(later))
        #expect(f.ringed == "p2" && f.cursor == .prompt("p2"))
        // Not even one that turns up older than the ringed one.
        f.update(prompts: three + [P(id: "p0", asked: at(-500), answerable: true)], now: at(later))
        #expect(f.ringed == "p2" && f.prompts.first?.id == "p0")
        // Nor the keyboard: with focus on a row, a first prompt arriving leaves it there.
        var empty = PromptFocus(prompts: [], now: t0)
        empty.focus(row: "billing")
        empty.update(prompts: [three[0]], now: at(1))
        #expect(empty.cursor == .row("billing"))
    }

    @Test func returnAndDeleteActOnlyOnTheRingedPrompt() {
        var f = settled(three)
        #expect(f.press(.returnKey, stops: stops, textFieldFocused: false, now: at(later)) == .allow("p1"))
        var g = settled(three)
        #expect(g.press(.delete, stops: stops, textFieldFocused: false, now: at(later)) == .deny("p1"))
        // On a row, Delete does nothing.
        var h = settled(three)
        h.focus(row: "mobile")
        #expect(h.press(.delete, stops: stops, textFieldFocused: false, now: at(later)) == .none)
    }

    @Test func returnDoesNothingOnAQuestion() {
        var f = settled(three)
        _ = f.press(.down, stops: stops, textFieldFocused: false, now: at(later))
        #expect(f.ringed == "p2")
        #expect(f.press(.returnKey, stops: stops, textFieldFocused: false, now: at(later)) == .none)
        #expect(f.press(.delete, stops: stops, textFieldFocused: false, now: at(later)) == .none)
        #expect(f.prompts.count == 3)
        #expect(f.activateAllow("p2", now: at(later)) == .none)
    }

    @Test func nothingHappensWithNothingRingedOrInATextField() {
        var none = PromptFocus(prompts: [], now: t0)
        #expect(none.press(.returnKey, stops: [], textFieldFocused: false, now: at(later)) == .none)
        #expect(none.press(.delete, stops: [], textFieldFocused: false, now: at(later)) == .none)
        var f = settled(three)
        for key in [PromptFocus.Key.returnKey, .delete, .down, .up] {
            #expect(f.press(key, stops: stops, textFieldFocused: true, now: at(later)) == .none)
        }
        #expect(f.ringed == "p1" && f.prompts.count == 3)
    }

    @Test func afterAnAnswerTheRingGoesToTheOldestLeft() {
        var f = settled(three)
        _ = f.press(.down, stops: stops, textFieldFocused: false, now: at(later))
        _ = f.press(.down, stops: stops, textFieldFocused: false, now: at(later))
        _ = f.press(.down, stops: stops, textFieldFocused: false, now: at(later))   // p3
        #expect(f.press(.returnKey, stops: stops, textFieldFocused: false, now: at(later)) == .allow("p3"))
        #expect(f.ringed == "p1" && f.cursor == .prompt("p1"))
        // The store still lists p3 for a moment: it stays answered.
        f.update(prompts: three, now: at(later + 0.1))
        #expect(f.prompts.map(\.id) == ["p1", "p2"])
        // A prompt answered elsewhere (timed out, answered in the terminal) moves the ring the same way.
        var g = settled(three)
        g.update(prompts: Array(three.dropFirst()), now: at(later))
        #expect(g.ringed == "p3" && g.cursor == .prompt("p3"))
    }

    @Test func aCutShortCommandExpandsBeforeItCanBeAllowed() {
        var f = settled([P(id: "long", asked: at(-20), answerable: true, clamped: true), P(id: "p", asked: at(-10), answerable: true)])
        #expect(f.press(.returnKey, stops: [], textFieldFocused: false, now: at(later)) == .expand("long"))
        #expect(f.isExpanded("long") && f.prompts.count == 2)
        #expect(f.press(.returnKey, stops: [], textFieldFocused: false, now: at(later)) == .allow("long"))
        // By the button, on a prompt that isn't ringed: the first click expands and rings it, the next allows.
        var g = settled([P(id: "p", asked: at(-30), answerable: true), P(id: "long", asked: at(-10), answerable: true, clamped: true)])
        #expect(g.activateAllow("long", now: at(later)) == .expand("long") && g.ringed == "long")
        #expect(g.activateAllow("long", now: at(later)) == .allow("long"))
        // Deny needs no expanding.
        var h = settled([P(id: "long", asked: at(-20), answerable: true, clamped: true)])
        #expect(h.press(.delete, stops: [], textFieldFocused: false, now: at(later)) == .deny("long"))
    }

    @Test func onePromptCountsAsRinged() {
        var f = PromptFocus(prompts: [], now: t0)
        f.update(prompts: [P(id: "only", asked: at(0), answerable: true)], now: at(0))
        #expect(!f.drawsRing && f.isRinged("only") && f.showsKeyHints("only") && f.target?.id == "only")
        #expect(f.press(.returnKey, stops: [], textFieldFocused: false, now: at(later)) == .allow("only"))
        // With several, only the ringed one shows the key hints.
        let g = settled(three)
        #expect(g.showsKeyHints("p1") && !g.showsKeyHints("p3"))
    }

    /// No key answers a prompt that has only just appeared, and a second press right after an answer does nothing.
    @Test func neverAnswersByAccident() {
        var f = PromptFocus(prompts: [], now: t0)
        f.update(prompts: [P(id: "new", asked: at(0), answerable: true)], now: at(0))
        #expect(f.press(.returnKey, stops: [], textFieldFocused: false, now: at(0.2)) == .none)
        #expect(f.press(.returnKey, stops: [], textFieldFocused: false, now: at(0.6)) == .allow("new"))

        var g = settled(three)
        #expect(g.press(.returnKey, stops: stops, textFieldFocused: false, now: at(later)) == .allow("p1"))
        #expect(g.press(.returnKey, stops: stops, textFieldFocused: false, now: at(later + 0.1)) == .none)
        #expect(g.press(.delete, stops: stops, textFieldFocused: false, now: at(later + 0.1)) == .none)
        // The ring moved to p1's successor that can be answered; once keys rest, Return answers it, once.
        #expect(g.ringed == "p3")
        #expect(g.press(.returnKey, stops: stops, textFieldFocused: false, now: at(later + 1)) == .allow("p3"))
        #expect(g.press(.returnKey, stops: stops, textFieldFocused: false, now: at(later + 2)) == .none)   // only a question left
    }

    @Test func aClickMovesTheRingAndAButtonAnswersItsOwnPrompt() {
        var f = settled(three)
        f.click(prompt: "p3")
        #expect(f.ringed == "p3" && f.cursor == .prompt("p3"))
        f.click(prompt: "gone")
        #expect(f.ringed == "p3")
        var g = settled(three)
        #expect(g.activateDeny("p3", now: at(later)) == .deny("p3"))
        #expect(g.ringed == "p1")
    }

    @Test func aLongCommandIsClampedAndShowsAllOnRequest() {
        #expect(!PromptFocus.clamps("npm test"))
        #expect(!PromptFocus.clamps(String(repeating: "a", count: 100)))
        #expect(PromptFocus.clamps(String(repeating: "a", count: 101)))
        #expect(PromptFocus.clamps("one\ntwo\nthree") && !PromptFocus.clamps("one\ntwo"))
        #expect(PromptFocus.showAllTitle(String(repeating: "a", count: 180)) == "Show all 180")
        #expect(PromptFocus.showAllTitle((1...23).map(String.init).joined(separator: "\n")) == "Show all 23 lines")
    }

    @Test func showAllExpandsAndRingsThatPrompt() {
        var f = PromptFocus(prompts: [P(id: "a", asked: at(-60), answerable: true, clamped: true),
                                      P(id: "b", asked: at(-30), answerable: true, clamped: true)], now: t0)
        f.expand("b")
        #expect(f.isExpanded("b") && !f.isExpanded("a") && f.ringed == "b" && f.cursor == .prompt("b"))
        // Already shown whole: Allow once answers it at once.
        #expect(f.activateAllow("b", now: at(later)) == .allow("b"))
        f.expand("gone")
        #expect(!f.isExpanded("gone"))
    }
}
