import Foundation
import Testing
@testable import Dashbar

// MARK: - dashbar://jump: which URLs jump

@Suite struct URLSchemeTests {
    func action(_ string: String, scheme: String = "dashbar") -> DashbarURL.Action? {
        DashbarURL.action(for: URL(string: string)!, scheme: scheme)
    }

    @Test func jumpForms() {
        #expect(action("dashbar://jump") == .jump)
        #expect(action("dashbar://jump/") == .jump)
        #expect(action("dashbar:jump") == .jump)
        #expect(action("DASHBAR://Jump") == .jump)
        #expect(action("dashbar://jump?from=t3code") == .jump)
    }

    @Test func otherCommandsAreIgnored() {
        #expect(action("dashbar://") == nil)
        #expect(action("dashbar://open") == nil)
        #expect(action("dashbar://jump/now") == nil)
        #expect(action("dashbar://jumpy") == nil)
    }

    @Test func eachCopyAnswersOnlyItsOwnScheme() {
        #expect(action("dashbar-local://jump") == nil)
        #expect(action("dashbar-local://jump", scheme: "dashbar-local") == .jump)
        #expect(action("dashbar://jump", scheme: "dashbar-local") == nil)
        #expect(action("https://jump") == nil)
    }

    @MainActor @Test func aURLBeforeTheFirstReadingWaitsForIt() {
        let handler = URLSchemeHandler.makeForTests()
        var jumps = 0
        handler.jump = { jumps += 1 }
        handler.open([URL(string: "dashbar://jump")!])
        #expect(jumps == 0)
        handler.storeIsReady()
        #expect(jumps == 1)
        handler.storeIsReady()   // later readings don't jump again
        #expect(jumps == 1)
        handler.open([URL(string: "dashbar://jump")!])
        #expect(jumps == 2)
        handler.open([URL(string: "dashbar://elsewhere")!])
        #expect(jumps == 2)
    }
}
