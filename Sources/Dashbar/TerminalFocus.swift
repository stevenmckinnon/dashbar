import Foundation
import Darwin

/// Clicking a session that runs in Terminal, iTerm2 or Ghostty brings forward its own tab (and pane), not just whichever
/// window was last used. Each of these apps answers AppleScript and names each tab's terminal device, so Dashbar asks
/// the app to select the tab whose tty is the session's.
///
/// Rules: only on a click that goes back to a session, after `HostApp.open` has brought the app forward (so a refusal
/// or an older app only leaves it as it came forward). It runs `/usr/bin/osascript` with one of the fixed scripts below
/// and the tty as its only argument (never in the script's text), with a bare environment, reading nothing back, and
/// stops it after 60 seconds (time to answer macOS's one-time "Dashbar wants to control …" prompt). The scripts read
/// only each tab's `tty` and only select, focus or raise: never a title, contents or working directory, and never
/// input text, keys or new tabs.
enum TerminalFocus {
    enum App: String, CaseIterable {
        case terminal = "com.apple.Terminal"
        case iterm = "com.googlecode.iterm2"
        case ghostty = "com.mitchellh.ghostty"
    }

    /// "/dev/ttys016": the only form passed to a script.
    static func isTTY(_ path: String) -> Bool {
        guard path.hasPrefix("/dev/ttys") else { return false }
        let digits = path.dropFirst("/dev/ttys".count)
        return (1...4).contains(digits.count) && digits.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// The controlling terminal of `pid`, such as "/dev/ttys016", or nil for a process without one (Codex's background
    /// daemon, an app's own agent) or another user's.
    static func tty(of pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        let dev = dev_t(bitPattern: info.e_tdev)
        guard dev != -1, let name = devname(dev, S_IFCHR) else { return nil }
        let path = "/dev/" + String(cString: name)
        return isTTY(path) ? path : nil
    }

    /// The script that selects the tab with the tty given as its first argument.
    static func script(for app: App) -> String {
        switch app {
        case .terminal:
            return """
            on run argv
                set ttyPath to item 1 of argv
                tell application id "com.apple.Terminal"
                    repeat with w in windows
                        repeat with t in tabs of w
                            if tty of t is ttyPath then
                                set selected tab of w to t
                                set frontmost of w to true
                                activate
                                return
                            end if
                        end repeat
                    end repeat
                end tell
            end run
            """
        case .iterm:
            return """
            on run argv
                set ttyPath to item 1 of argv
                tell application id "com.googlecode.iterm2"
                    repeat with w in windows
                        repeat with t in tabs of w
                            repeat with s in sessions of t
                                if tty of s is ttyPath then
                                    select w
                                    tell t to select
                                    tell s to select
                                    activate
                                    return
                                end if
                            end repeat
                        end repeat
                    end repeat
                end tell
            end run
            """
        case .ghostty:
            return """
            on run argv
                set ttyPath to item 1 of argv
                tell application id "com.mitchellh.ghostty"
                    set matches to every terminal whose tty is ttyPath
                    if (count of matches) > 0 then focus (item 1 of matches)
                end tell
            end run
            """
        }
    }

    struct Command: Equatable {
        let executable: String
        let arguments: [String]
    }

    /// The command for a session on `tty` whose host has bundle id `id`, or nil when the host isn't one of these apps.
    static func command(bundleID id: String, tty: String?) -> Command? {
        guard let app = App(rawValue: id), let tty, isTTY(tty) else { return nil }
        return Command(executable: "/usr/bin/osascript", arguments: ["-e", script(for: app), tty])
    }

    private static let queue = DispatchQueue(label: "fun.dashbar.terminal-focus")

    /// Looks up the session's tty and asks its app to show that tab, off the main thread.
    static func focus(bundleID id: String, pid: pid_t) {
        guard App(rawValue: id) != nil else { return }
        queue.async {
            guard let command = command(bundleID: id, tty: tty(of: pid)) else { return }
            run(command)
        }
    }

    private static func run(_ command: Command) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.executable)
        process.arguments = command.arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory()]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60) { if process.isRunning { process.terminate() } }
    }
}
