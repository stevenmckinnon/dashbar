import Foundation

/// The `dashbar` command: reads the running app's snapshot and prints it, checks it (`check`) or waits on it (`wait`).
/// Kept here, apart from `main.swift`, so tests can run it with fixture snapshots, a fake clock and a fake sleep.
public enum DashbarCLI {
    /// Documented in `--help` and the README; scripts rely on them.
    public enum Exit: Int32 {
        case ok = 0
        /// `check`: not enough room on a chosen limit. `wait`: gave up when `--timeout` passed.
        case notYet = 1
        /// No status file: Dashbar has never run, or it is older than 0.7.1.
        case missing = 2
        /// Dashbar isn't running, so the last status is out of date.
        case notRunning = 3
        /// The status file can't be read, or a newer Dashbar wrote it.
        case unreadable = 4
        /// `check` or `wait` can't tell: no such limit, a tool switched off, a reading that's old or failed, or paused.
        case cantTell = 5
        case usage = 64
    }

    public struct Output: Equatable {
        public var code: Int32
        public var stdout: String
        public var stderr: String
    }

    public struct Context {
        public var reader: StatusReader
        public var format: StatusFormat
        public var environment: [String: String]
        /// The app's version, from the bundle the tool is in; nil when it runs outside one.
        public var version: String?
        /// `wait`'s clock and sleep, so tests can run a long wait at once.
        public var clock: () -> Date
        public var sleep: (TimeInterval) -> Void

        public init(reader: StatusReader = StatusReader(), format: StatusFormat = StatusFormat(),
                    environment: [String: String] = ProcessInfo.processInfo.environment, version: String? = nil,
                    clock: @escaping () -> Date = { Date() },
                    sleep: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) {
            self.reader = reader
            self.format = format
            self.environment = environment
            self.version = version
            self.clock = clock
            self.sleep = sleep
        }
    }

    public static let help = """
    Usage: dashbar [status] [--json] [--local]
           dashbar line [--ascii] [--local]
           dashbar check [<limit>] [--needs <percent>] [--account <name>] [--local]
           dashbar wait reset <limit> [--timeout <time>] [--account <name>] [--local]
           dashbar wait limit <limit> --below <percent> [--timeout <time>] [--account <name>] [--local]
           dashbar wait idle [--folder <path>] [--timeout <time>] [--local]
           dashbar mcp [--local]

    Shows what Dashbar knows about your agents, plan limits and dev servers. Dashbar has to be running; this
    command reads the status it saves and never reads agent logs itself.

    Commands:
      status          A few lines: agents that need you, agents working, plan limits (tightest first),
                      today's tokens and dev servers. The default.
      line            One short line for a tmux status bar or a shell prompt, like
                      "⚠ 1 needs you · 2 working · Claude 5h 55%".
      check           Whether there's room for heavy work. Exits 0 if no chosen limit is on course to run out,
                      used up or nearly full (90% by default), and 1 if one is, with a line for each. Exits 5
                      if Dashbar can't tell.
      wait reset      Waits until that limit's window has reset.
      wait limit      Waits until every chosen limit is below --below percent.
      wait idle       Waits until no agent is working, or none in --folder. Every agent counts, including
                      the one that runs this, so an agent shouldn't wait for its own folder.
      A wait prints nothing until it's done, then one line. It reads the status every 3 seconds.
      mcp             Runs an MCP server on standard input and output, for an agent to start. Its tools are
                      status, check and wait, the same as the commands. It sends nothing over a network.

    Limits:
      A limit is a provider (claude, codex or antigravity), or a provider and a window, like claude/5h,
      claude/weekly or codex/5-hour. A provider alone means all of its limits, and check with no limit
      means every limit. Only the main account is read unless --account names another.

    Options:
      --json              With status: print the status as JSON, with each limit's pace worked out now.
      --ascii             With line: use only ASCII characters.
      --needs <percent>   With check: how much must be left on each limit. 10 by default, so 90% used is
                          too much.
      --below <percent>   With wait limit: the share used to wait for, like 50.
      --timeout <time>    With wait: give up after this long, in seconds or like 30s, 30m or 2h. Without it,
                          a wait goes on until it's done.
      --account <name>    With check, wait reset and wait limit: read that account's limits instead of the
                          main account's.
      --folder <path>     With wait idle: only agents working in that folder.
      --local             Read the local build (Dashbar Local) instead of the release. DASHBAR_LOCAL=1 does
                          the same. Without it, the release is read if it is running, otherwise the local build.
      -h, --help          Show this help.
      -V, --version       Show the version.

    Exit status:
      0   Printed the current status, there's room (check) or the wait is over.
      1   check: not enough room. wait: gave up when --timeout passed.
      2   Dashbar hasn't saved a status yet. Open Dashbar 0.7.1 or later.
      3   Dashbar isn't running, so there's nothing current to show.
      4   The status file can't be read.
      5   check or wait can't tell: no such limit, a tool switched off in Dashbar, plan limits that are
          old or couldn't be read, or updates paused.
      64  The command or an option isn't recognised.
    """

    public static func run(_ arguments: [String], context: Context = Context()) -> Output {
        var command: String?, waitKind: String?, selector: String?
        var json = false, ascii = false, local = context.environment["DASHBAR_LOCAL"] == "1"
        var needs: Double?, below: Double?, timeout: TimeInterval?, account: String?, folder: String?
        var i = 0
        while i < arguments.count {
            var arg = arguments[i]
            var inline: String?
            if arg.hasPrefix("--"), let eq = arg.firstIndex(of: "=") {
                inline = String(arg[arg.index(after: eq)...])
                arg = String(arg[..<eq])
            }
            /// The option's value: after `=`, or the next argument.
            func value() -> String? {
                if let inline { return inline }
                i += 1
                return i < arguments.count ? arguments[i] : nil
            }
            switch arg {
            case "-h", "--help", "help": return Output(code: Exit.ok.rawValue, stdout: help + "\n", stderr: "")
            case "-V", "--version", "version":
                return Output(code: Exit.ok.rawValue, stdout: "dashbar \(context.version ?? "(not inside Dashbar.app)")\n", stderr: "")
            case "--json": json = true
            case "--ascii": ascii = true
            case "--local": local = true
            case "--needs":
                guard let v = value().flatMap(parsePercent), (0...100).contains(v) else {
                    return usage("--needs takes a percentage from 0 to 100, like --needs 20.")
                }
                needs = v
            case "--below":
                guard let v = value().flatMap(parsePercent), v > 0, v <= 100 else {
                    return usage("--below takes a percentage above 0 and up to 100, like --below 50.")
                }
                below = v
            case "--timeout":
                guard let v = value().flatMap(parseDuration) else {
                    return usage("--timeout takes a time in seconds or like 30s, 30m or 2h.")
                }
                timeout = v
            case "--account":
                guard let v = value(), !v.isEmpty, !v.hasPrefix("-") else { return usage("--account takes an account's name.") }
                account = v
            case "--folder":
                guard let v = value(), !v.isEmpty, !v.hasPrefix("-") else { return usage("--folder takes a folder's path.") }
                folder = standardPath(v)
            default:
                if arg.hasPrefix("-") { return usage("\(arguments[i]) isn't an option.") }
                if command == nil {
                    guard ["status", "line", "check", "wait"].contains(arg) else { return usage("\(arg) isn't a command.") }
                    command = arg
                } else if command == "wait", waitKind == nil {
                    guard ["reset", "limit", "idle"].contains(arg) else {
                        return usage("dashbar wait takes reset, limit or idle, not \(arg).")
                    }
                    waitKind = arg
                } else if (command == "check" || waitKind == "reset" || waitKind == "limit"), selector == nil {
                    selector = arg
                } else if waitKind == "idle" {
                    return usage("wait idle takes no limit; use --folder for one folder.")
                } else if ["status", "line", "check", "wait"].contains(arg) {
                    return usage("Give one command.")
                } else {
                    return usage(selector != nil ? "Give one limit, not \(selector!) and \(arg)." : "\(arg) isn't a command.")
                }
            }
            i += 1
        }
        let mode = command ?? "status"
        if json && mode != "status" { return usage("--json goes with status.") }
        if ascii && mode != "line" { return usage("--ascii goes with line.") }
        if needs != nil && mode != "check" { return usage("--needs goes with check.") }
        if below != nil && waitKind != "limit" { return usage("--below goes with wait limit.") }
        if folder != nil && waitKind != "idle" { return usage("--folder goes with wait idle.") }
        if timeout != nil && mode != "wait" { return usage("--timeout goes with wait.") }
        if account != nil && !(mode == "check" || waitKind == "reset" || waitKind == "limit") {
            return usage("--account goes with check, wait reset and wait limit.")
        }
        if mode == "wait" && waitKind == nil { return usage("Say what to wait for: reset, limit or idle.") }
        if (waitKind == "reset" || waitKind == "limit") && selector == nil {
            return usage("wait \(waitKind!) needs a limit, like claude/5h.")
        }
        if waitKind == "reset", let selector, LimitSelector(selector).window == nil {
            return usage("wait reset needs one limit with its window, like claude/5h or codex/weekly.")
        }
        if waitKind == "limit" && below == nil { return usage("wait limit needs --below, like --below 50.") }

        let read = statusRead(context: context, local: local)

        switch mode {
        case "check":
            switch read() {
            case .failure(let f): return failure(f, format: context.format)
            case .success(let snapshot):
                return check(snapshot, selector: selector.map(LimitSelector.init), account: account, needs: needs ?? 10,
                             format: context.format)
            }
        case "wait":
            let condition: WaitCondition
            switch waitKind {
            case "reset": condition = .reset(LimitSelector(selector!), account: account)
            case "limit": condition = .below(LimitSelector(selector!), account: account, percent: below!)
            default: condition = .idle(folder: folder)
            }
            let waiter = Waiter(read: read, now: context.clock, sleep: context.sleep)
            return waiter.wait(for: condition, timeout: timeout, format: context.format)
        default:
            return print(read(), mode: mode, json: json, ascii: ascii, format: context.format)
        }
    }

    /// Reads the status of the copy `local` and the environment choose: `DASHBAR_STATUS_FILE` as is, else the local
    /// build alone, else the release if it's running and otherwise the local build.
    static func statusRead(context: Context, local: Bool) -> () -> Result<StatusSnapshot, StatusReader.Failure> {
        var reader = context.reader
        var order: [StatusSnapshot.Copy] = local ? [.local] : [.release, .local]
        if let file = context.environment["DASHBAR_STATUS_FILE"], !file.isEmpty {
            reader.overrideFile = file
            order = []
        }
        return { [reader, order] in reader.read(order: order) }
    }

    /// `dashbar status --json`: the snapshot with each limit's pace worked out at `now`, without the final newline.
    static func statusJSON(_ snapshot: StatusSnapshot, now: Date) -> String {
        let data = (try? StatusSnapshot.encoder().encode(snapshot.withPaces(now: now))) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    private static func print(_ result: Result<StatusSnapshot, StatusReader.Failure>, mode: String, json: Bool, ascii: Bool,
                              format: StatusFormat) -> Output {
        switch result {
        case .success(let snapshot):
            if json {
                return Output(code: Exit.ok.rawValue, stdout: statusJSON(snapshot, now: format.now) + "\n", stderr: "")
            }
            let text = mode == "line" ? format.line(snapshot, ascii: ascii) : format.status(snapshot)
            return Output(code: Exit.ok.rawValue, stdout: text + "\n", stderr: "")
        case .failure(let f):
            return failure(f, format: format)
        }
    }

    /// The words and exit code for a status that can't be used.
    static func failure(_ failure: StatusReader.Failure, format: StatusFormat) -> Output {
        switch failure {
        case .missing(let name):
            return Output(code: Exit.missing.rawValue, stdout: "",
                          stderr: "dashbar: \(name) hasn't saved a status yet. Open \(name) 0.7.1 or later and try again.\n")
        case .notRunning(let name, let at):
            let ago = StatusFormat.duration(format.now.timeIntervalSince(at))
            return Output(code: Exit.notRunning.rawValue, stdout: "",
                          stderr: "dashbar: \(name) isn't running, so there's nothing current to show (last update \(ago) ago). Open \(name) and try again.\n")
        case .unreadable(let path, let reason):
            return Output(code: Exit.unreadable.rawValue, stdout: "",
                          stderr: "dashbar: Can't read \(path): \(reason).\n")
        }
    }

    static func usage(_ problem: String) -> Output {
        Output(code: Exit.usage.rawValue, stdout: "", stderr: "dashbar: \(problem) Run dashbar --help to see what it takes.\n")
    }

    /// The version of the app bundle the running executable is inside (`Dashbar.app/Contents/Helpers/dashbar`), following
    /// a symlink on the PATH back to it. Nil outside a bundle.
    public static func bundleVersion(executable: URL) -> String? {
        let contents = executable.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
        guard let plist = NSDictionary(contentsOf: contents.appendingPathComponent("Info.plist")),
              let version = plist["CFBundleShortVersionString"] as? String else { return nil }
        let name = plist["CFBundleName"] as? String
        return name.map { "\(version) (\($0))" } ?? version
    }
}
