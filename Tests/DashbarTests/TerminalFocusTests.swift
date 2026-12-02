import Foundation
import Testing
@testable import Dashbar

@Suite struct TerminalFocusTests {
    @Test func onlyRealTTYPathsArePassed() {
        #expect(TerminalFocus.isTTY("/dev/ttys016"))
        #expect(TerminalFocus.isTTY("/dev/ttys0"))
        #expect(!TerminalFocus.isTTY("/dev/ttys"))
        #expect(!TerminalFocus.isTTY("/dev/ttys12345"))
        #expect(!TerminalFocus.isTTY("/dev/console"))
        #expect(!TerminalFocus.isTTY("/dev/ttys01\" & quit"))
        #expect(!TerminalFocus.isTTY("/dev/ttys٠١"))   // non-ASCII digits
    }

    @Test func onlyTheThreeTerminalsGetACommand() {
        #expect(TerminalFocus.command(bundleID: "com.apple.Terminal", tty: "/dev/ttys004") != nil)
        #expect(TerminalFocus.command(bundleID: "com.googlecode.iterm2", tty: "/dev/ttys004") != nil)
        #expect(TerminalFocus.command(bundleID: "com.mitchellh.ghostty", tty: "/dev/ttys004") != nil)
        #expect(TerminalFocus.command(bundleID: "dev.warp.Warp-Stable", tty: "/dev/ttys004") == nil)
        #expect(TerminalFocus.command(bundleID: "com.microsoft.VSCode", tty: "/dev/ttys004") == nil)
        #expect(TerminalFocus.command(bundleID: "com.apple.Terminal", tty: nil) == nil)
        #expect(TerminalFocus.command(bundleID: "com.apple.Terminal", tty: "/etc/passwd") == nil)
    }

    @Test func theTTYIsAnArgumentNeverPartOfTheScript() throws {
        for app in TerminalFocus.App.allCases {
            let command = try #require(TerminalFocus.command(bundleID: app.rawValue, tty: "/dev/ttys042"))
            #expect(command.executable == "/usr/bin/osascript")
            #expect(command.arguments == ["-e", TerminalFocus.script(for: app), "/dev/ttys042"])
            #expect(!command.arguments[1].contains("ttys042"))
        }
    }

    @Test func scriptsOnlyMatchTheTTYAndSelect() {
        // Never read what's on screen or in a title, and never type into a session.
        let forbidden = ["contents", "history", "name", "working directory", "input text", "send key", "write text",
                         "keystroke", "do script", "new tab", "new window", "close", "quit"]
        for app in TerminalFocus.App.allCases {
            let script = TerminalFocus.script(for: app)
            #expect(script.contains("tty"))
            #expect(script.contains("tell application id \"\(app.rawValue)\""))
            for word in forbidden { #expect(!script.contains(word), "\(app) script contains \(word)") }
        }
    }

    @Test func scriptsCompile() throws {
        // osascript compiles against each app's dictionary, so only the installed ones can be checked here.
        for app in TerminalFocus.App.allCases {
            guard NSWorkspaceLookup.url(for: app.rawValue) != nil else { continue }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osacompile")
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("tf-\(UUID().uuidString).scpt")
            process.arguments = ["-o", out.path, "-e", TerminalFocus.script(for: app)]
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0, "\(app) script doesn't compile")
            try? FileManager.default.removeItem(at: out)
        }
    }

    @Test func aProcessWithoutATerminalHasNoTTY() {
        #expect(TerminalFocus.tty(of: 0) == nil)
        #expect(TerminalFocus.tty(of: -1) == nil)
        // launchd has no controlling terminal.
        #expect(TerminalFocus.tty(of: 1) == nil)
    }
}

/// Whether an app is installed, without launching it.
private enum NSWorkspaceLookup {
    static func url(for bundleID: String) -> URL? {
        let paths = ["/System/Applications/Utilities/Terminal.app", "/Applications/iTerm.app", "/Applications/Ghostty.app"]
        return paths.lazy.map(URL.init(fileURLWithPath:))
            .first { Bundle(url: $0)?.bundleIdentifier == bundleID }
    }
}
