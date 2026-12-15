import Foundation
import Testing
@testable import Dashbar

// MARK: - Live session files changing shape

@Suite struct SessionFormatTests {
    let me = Int(ProcessInfo.processInfo.processIdentifier)

    func write(_ object: [String: Any], _ name: String, in fx: Fixture) throws {
        try JSONSerialization.data(withJSONObject: object).write(to: fx.root.appendingPathComponent(name))
    }

    @Test func todaysShapeReadsWithoutAWarning() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try write(["pid": me, "sessionId": "a", "cwd": "/Users/x/dev/a", "status": "busy"], "1.json", in: fx)
        let reading = ClaudeSessions.readChecked(dir: fx.root)
        #expect(reading.sessions.map(\.id) == ["a"])
        #expect(reading.warning == nil)
    }

    @Test func aRenamedProcessIDRaisesTheWarningInsteadOfNoAgents() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try write(["processId": me, "sessionId": "a", "cwd": "/Users/x/dev/a", "status": "busy"], "1.json", in: fx)
        let reading = ClaudeSessions.readChecked(dir: fx.root)
        #expect(reading.sessions.isEmpty)
        #expect(reading.warning == ClaudeSessions.formatWarning)
    }

    @Test func aRenamedStatusRaisesTheWarning() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try write(["pid": me, "sessionId": "a", "cwd": "/Users/x/dev/a", "state": "busy"], "1.json", in: fx)
        #expect(ClaudeSessions.readChecked(dir: fx.root).warning == ClaudeSessions.formatWarning)
    }

    @Test func endedSessionsAndHalfWrittenFilesAreNotAFormatChange() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try write(["pid": 999_999, "sessionId": "gone", "cwd": "/Users/x/dev/a", "status": "idle"], "1.json", in: fx)
        try Data("{\"pid\": 12".utf8).write(to: fx.root.appendingPathComponent("2.json"))
        let reading = ClaudeSessions.readChecked(dir: fx.root)
        #expect(reading.sessions.isEmpty)
        #expect(reading.warning == nil)
    }

    @Test func noSessionFolderIsNoWarning() {
        let reading = ClaudeSessions.readChecked(dir: URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)"))
        #expect(reading == ClaudeSessions.Reading())
    }

    // MARK: Ghosts: a dead session's file whose pid now belongs to another process

    let started = Date().addingTimeInterval(-3 * 86400)
    var startedMS: Double { started.timeIntervalSince1970 * 1000 }

    func ghostFile(_ fx: Fixture, pid: Int = 4242, status: String = "busy") throws {
        try write(["pid": pid, "sessionId": "ghost", "cwd": "/Users/x/dev/a", "status": status, "startedAt": startedMS], "g.json", in: fx)
        // Left behind days ago: its date is from when the dead session last wrote it.
        try FileManager.default.setAttributes([.modificationDate: started.addingTimeInterval(600)],
                                              ofItemAtPath: fx.root.appendingPathComponent("g.json").path)
    }

    @Test func aPidReusedByALaterProcessIsNotTheSession() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try ghostFile(fx)
        // The user's own process, started after a restart, long after the file was last written.
        let reused = SessionPID.Facts(exists: true, ownedByUser: true, started: Date().addingTimeInterval(-3600))
        let reading = ClaudeSessions.readChecked(dir: fx.root, facts: { _ in reused })
        #expect(reading.sessions.isEmpty)
        #expect(reading.warning == nil)   // a ghost is not a format change
    }

    @Test func aPidTakenByAnotherUsersProcessIsNotTheSession() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try ghostFile(fx, status: "waiting")
        // A root daemon after a restart: kill(pid, 0) says EPERM and libproc gives no start time.
        let reading = ClaudeSessions.readChecked(dir: fx.root, facts: { _ in SessionPID.Facts(exists: true, ownedByUser: false) })
        #expect(reading.sessions.isEmpty)
        #expect(reading.warning == nil)
    }

    @Test func theProcessThatStartedTheSessionStillShows() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try ghostFile(fx)
        // Running for three days, started a moment before it wrote `startedAt`.
        let original = SessionPID.Facts(exists: true, ownedByUser: true, started: started.addingTimeInterval(-0.4))
        #expect(ClaudeSessions.readChecked(dir: fx.root, facts: { _ in original }).sessions.map(\.id) == ["ghost"])
        // Its start time unknown: shown rather than hidden.
        let unknown = SessionPID.Facts(exists: true, ownedByUser: true)
        #expect(ClaudeSessions.readChecked(dir: fx.root, facts: { _ in unknown }).sessions.map(\.id) == ["ghost"])
    }

    @Test func aRecentWriteCoversAnOldStartedAt() throws {
        // If `startedAt` were ever older than the process (a resumed conversation), the file's own date, written by
        // the running process, still shows the session.
        let fx = try Fixture(); defer { fx.remove() }
        try write(["pid": 4242, "sessionId": "resumed", "cwd": "/Users/x/dev/a", "status": "busy", "startedAt": startedMS], "r.json", in: fx)
        let facts = SessionPID.Facts(exists: true, ownedByUser: true, started: Date().addingTimeInterval(-30))
        #expect(ClaudeSessions.readChecked(dir: fx.root, facts: { _ in facts }).sessions.map(\.id) == ["resumed"])
    }

    @Test func theTestRunnerItselfIsLive() throws {
        // The real libproc path: this process is the user's, and started before a file written now.
        let fx = try Fixture(); defer { fx.remove() }
        try write(["pid": me, "sessionId": "me", "cwd": "/Users/x/dev/a", "status": "busy",
                   "startedAt": Date().timeIntervalSince1970 * 1000], "m.json", in: fx)
        #expect(ClaudeSessions.readChecked(dir: fx.root).sessions.map(\.id) == ["me"])
        let facts = Proc.facts(Int32(me))
        #expect(facts.exists && facts.ownedByUser == true && facts.started != nil)
        // launchd is root's: never the user's agent.
        #expect(!ClaudeSessions.isAlive(1))
    }

    // MARK: Broken pids

    @Test(arguments: [3_000_000_000, Int(Int32.max) + 1, Int.max, 0, -1, Int(Int32.min)])
    func anOutOfRangeOrNonPositivePidNeitherCrashesNorCounts(pid: Int) throws {
        let fx = try Fixture(); defer { fx.remove() }
        try write(["pid": pid, "sessionId": "x", "cwd": "/Users/x/dev/a", "status": "busy"], "1.json", in: fx)
        let reading = ClaudeSessions.readChecked(dir: fx.root, facts: { _ in SessionPID.Facts(exists: true, ownedByUser: true) })
        #expect(reading.sessions.isEmpty)
        // A broken pid field is not a healthy format.
        #expect(reading.warning == ClaudeSessions.formatWarning)
    }

    @Test func aBrokenPidBesideAGoodSessionIsSkippedQuietly() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try write(["pid": me, "sessionId": "a", "cwd": "/Users/x/dev/a", "status": "busy"], "1.json", in: fx)
        try write(["pid": 0, "sessionId": "b", "cwd": "/Users/x/dev/b", "status": "busy"], "2.json", in: fx)
        try write(["pid": "123", "sessionId": "c", "cwd": "/Users/x/dev/c", "status": "busy"], "3.json", in: fx)
        try write(["pid": 12.5, "sessionId": "d", "cwd": "/Users/x/dev/d", "status": "busy"], "4.json", in: fx)
        let reading = ClaudeSessions.readChecked(dir: fx.root)
        #expect(reading.sessions.map(\.id) == ["a"])
        #expect(reading.warning == nil)
    }
}

// MARK: - Whether a pid is still the session's process

@Suite struct SessionPIDTests {
    let written = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func parse() {
        #expect(SessionPID.parse(4242) == 4242)
        #expect(SessionPID.parse(Int(Int32.max)) == Int32.max)
        #expect(SessionPID.parse(3_000_000_000) == nil)
        #expect(SessionPID.parse(0) == nil)
        #expect(SessionPID.parse(-1) == nil)
        #expect(SessionPID.parse("4242") == nil)
        #expect(SessionPID.parse(nil) == nil)
    }

    @Test func rules() {
        func live(_ pid: Int32, _ facts: SessionPID.Facts, _ written: Date?) -> Bool {
            SessionPID.isLive(pid: pid, facts: facts, written: written)
        }
        func live(_ facts: SessionPID.Facts, _ written: Date?) -> Bool { live(4242, facts, written) }
        let mine = SessionPID.Facts(exists: true, ownedByUser: true, started: written.addingTimeInterval(-1))
        #expect(live(mine, written))
        #expect(!live(0, mine, written))
        #expect(!live(-1, mine, written))
        #expect(!live(SessionPID.Facts(exists: false), written))
        #expect(!live(SessionPID.Facts(exists: true, ownedByUser: false), nil))
        // Unknown owner or start: shown.
        #expect(live(SessionPID.Facts(exists: true), written))
        #expect(live(SessionPID.Facts(exists: true, ownedByUser: true, started: written.addingTimeInterval(3600)), nil))
        // Within the tolerance (clock steps, millisecond dates); past it, another process.
        #expect(live(SessionPID.Facts(exists: true, ownedByUser: true, started: written.addingTimeInterval(SessionPID.tolerance)), written))
        #expect(!live(SessionPID.Facts(exists: true, ownedByUser: true, started: written.addingTimeInterval(SessionPID.tolerance + 1)), written))
    }

    @Test func factsForNonPositivePidsNeverAskTheSystem() {
        // kill(0, 0) and kill(-1, 0) would succeed for the process group.
        #expect(Proc.facts(0) == SessionPID.Facts(exists: false))
        #expect(Proc.facts(-1) == SessionPID.Facts(exists: false))
    }
}

// MARK: - Which listening processes are dev servers

@Suite struct DevServerRuleTests {
    struct Case: CustomTestStringConvertible, Sendable {
        let command: String
        let cmdline: String
        var cwd = "/Users/x/dev/app"
        let isDev: Bool
        var testDescription: String { "\(command): \(cmdline)" }
    }

    static let cases: [Case] = [
        Case(command: "node", cmdline: "/opt/homebrew/bin/node /Users/x/dev/app/node_modules/.bin/next dev", isDev: true),
        Case(command: "bun", cmdline: "bun run dev", isDev: true),
        Case(command: "python3.12", cmdline: "/usr/local/bin/python3.12 -m http.server", isDev: true),
        Case(command: "Python", cmdline: "/Applications/Xcode.app/Contents/Developer/usr/bin/python3 -m http.server", isDev: true),
        Case(command: "Python", cmdline: "/Library/Frameworks/Python.framework/Versions/3.12/bin/python3 app.py", isDev: true),
        Case(command: "postgres", cmdline: "/opt/homebrew/opt/postgresql@16/bin/postgres -D /opt/homebrew/var/postgresql@16", isDev: true),
        Case(command: "com.docker.backend", cmdline: "/Applications/Docker.app/Contents/MacOS/com.docker.backend", isDev: true),
        Case(command: "com.docke", cmdline: "", isDev: true),
        // The process name is a dev tool and the command line still says so.
        Case(command: "node", cmdline: "node server.js", isDev: true),
        // Helpers bundled inside Mac apps aren't dev servers.
        Case(command: "node", cmdline: "/Applications/Raycast.app/Contents/Resources/node/bin/node index.js", isDev: false),
        Case(command: "node", cmdline: "/Users/x/Library/Application Support/Code/node server.js", isDev: false),
        Case(command: "node", cmdline: "node helper.js", cwd: "/Users/x/Library/Application Support/Sync", isDev: false),
        // Renamed itself: the process name says node, the command line doesn't.
        Case(command: "node", cmdline: "Raycast Backend", isDev: false),
        Case(command: "rapportd", cmdline: "/usr/libexec/rapportd", isDev: false),
        Case(command: "ControlCenter", cmdline: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter", isDev: false),
    ]

    @Test(arguments: cases) func classifies(_ c: Case) {
        #expect(Listeners.isDevServer(command: c.command, cmdline: c.cmdline, cwd: c.cwd) == c.isDev)
    }
}

// MARK: - Context reader doesn't relist the projects folder for a missing transcript

@Suite struct ContextMissTests {
    @Test func aMissingTranscriptIsLookedForAgainOnlyAfterAWhile() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let s = LiveSession(id: "late", pid: 1, name: "late", cwd: "/dev/late", status: "busy", since: Date(),
                            entrypoint: "cli", root: "/dev/late")
        let reader = ContextReader(projects: fx.root, missRetry: 60)
        let start = Date()
        #expect(reader.read([s], now: start).isEmpty)
        try fx.write("-p/late.jsonl", lines: [Fixture.claude(id: "1", input: 10, output: 10)])
        #expect(reader.read([s], now: start.addingTimeInterval(5)).isEmpty)          // still remembered as missing
        #expect(reader.read([s], now: start.addingTimeInterval(61))["late"]?.used == 20)
    }
}
