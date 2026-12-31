import Foundation
import CoreServices
import Testing
@testable import Dashbar

// What Dashbar costs while nothing of it is on screen: file events routed to one scanner, the menu bar's sleeping
// animation timer, context fill read incrementally, one shared process snapshot, the slow tick.

// MARK: - A file event goes only to the scanner of its folder

@Suite struct UsageRoutingTests {
    let routes = UsageRoutes(roots: [
        .init(path: "/Users/x/.claude/projects", real: "/Volumes/Data/claude/projects", owner: .claude("/Users/x/.claude/projects")),
        .init(path: "/Users/x/.claude/sessions", owner: .liveOnly),
        .init(path: "/Users/x/.claude-work/projects", owner: .claude("/Users/x/.claude-work/projects")),
        .init(path: "/Users/x/.codex/sessions", owner: .codex("/Users/x/.codex/sessions")),
        .init(path: "/Users/x/Library/Caches/Dashbar/codex-sessions", owner: .liveOnly),
        .init(path: "/Users/x/.gemini/tmp", owner: .google),
        .init(path: "/Users/x/.copilot/session-state", owner: .copilot),
        .init(path: "/Users/x/Library/Caches/Dashbar/opencode-sessions", owner: .opencode),
    ])

    func change(_ paths: String..., full: Bool = false) -> FileWatcher.Change { .init(paths: paths, needsFullScan: full) }

    @Test func oneTranscriptGoesToItsOwnAccountOnly() {
        let r = routes.route(change("/Users/x/.claude/projects/-dev-app/s1.jsonl"))
        #expect(r == UsageRequest(claude: ["/Users/x/.claude/projects": ["/Users/x/.claude/projects/-dev-app/s1.jsonl"]]))
        #expect(!r.full && r.codex.isEmpty && !r.google && !r.copilot && !r.opencode)
    }

    @Test func aSecondAccountIsItsOwnScanner() {
        let r = routes.route(change("/Users/x/.claude/projects/-a/1.jsonl", "/Users/x/.claude-work/projects/-b/2.jsonl",
                                    "/Users/x/.claude/projects/-a/1.jsonl"))
        #expect(r.claude == ["/Users/x/.claude/projects": ["/Users/x/.claude/projects/-a/1.jsonl"],
                             "/Users/x/.claude-work/projects": ["/Users/x/.claude-work/projects/-b/2.jsonl"]])
    }

    @Test func subagentTranscriptsCountAsTheirAccountsFiles() {
        let path = "/Users/x/.claude/projects/-a/s1/subagents/agent-1.jsonl"
        #expect(routes.route(change(path)).claude == ["/Users/x/.claude/projects": [path]])
    }

    @Test func aPathReportedThroughALinkIsSpelledAsTheScannerKnowsIt() {
        // FSEvents reports real paths; the scanner's offsets use the folder as configured.
        let r = routes.route(change("/Volumes/Data/claude/projects/-dev-app/s1.jsonl"))
        #expect(r.claude == ["/Users/x/.claude/projects": ["/Users/x/.claude/projects/-dev-app/s1.jsonl"]])
    }

    @Test func sessionFilesAndHookStatesNeedNoUsageScan() {
        #expect(routes.route(change("/Users/x/.claude/sessions/123.json")).isEmpty)
        #expect(routes.route(change("/Users/x/Library/Caches/Dashbar/codex-sessions/a.json")).isEmpty)
        #expect(routes.route(change("/Users/x/.claude/sessions")).isEmpty)
    }

    @Test func onlyTranscriptsAWalkWouldReadAreRouted() {
        #expect(routes.route(change("/Users/x/.claude/projects/-a/notes.json")).isEmpty)
        #expect(routes.route(change("/Users/x/.claude/projects/-a")).isEmpty)                     // a folder made
        #expect(routes.route(change("/Users/x/.claude/projects/.hidden/1.jsonl")).isEmpty)        // walks skip hidden
        #expect(routes.route(change("/Users/x/.claude/projects/-a/.1.jsonl.tmp")).isEmpty)
        #expect(routes.route(change("/Users/x/elsewhere/1.jsonl")).isEmpty)
        #expect(routes.route(change("/Users/x/.claude/projectsX/1.jsonl")).isEmpty)               // not a prefix by name
    }

    @Test func codexRolloutsGoToCodex() {
        let path = "/Users/x/.codex/sessions/2026/12/15/rollout-1.jsonl"
        #expect(routes.route(change(path)) == UsageRequest(codex: ["/Users/x/.codex/sessions": [path]]))
    }

    @Test func otherToolsAskForTheirOwnScan() {
        #expect(routes.route(change("/Users/x/.gemini/tmp/abc/chats/1.jsonl")) == UsageRequest(google: true))
        #expect(routes.route(change("/Users/x/.copilot/session-state/s/events.jsonl")) == UsageRequest(copilot: true))
        #expect(routes.route(change("/Users/x/Library/Caches/Dashbar/opencode-sessions/s.json")) == UsageRequest(opencode: true))
    }

    @Test func lostEventsOrAReplacedFolderAskForEverything() {
        #expect(routes.route(change("/Users/x/.claude/projects/-a/1.jsonl", full: true)) == .everything)
        #expect(routes.route(change("/Users/x/.claude/projects")) == .everything)
        #expect(routes.route(change("/Users/x/.codex/sessions")) == .everything)
    }

    @Test func theDeepestWatchedFolderOwnsAPath() {
        let nested = UsageRoutes(roots: [.init(path: "/a", owner: .google), .init(path: "/a/b", owner: .claude("/a/b"))])
        #expect(nested.route(change("/a/b/c/1.jsonl")).claude == ["/a/b": ["/a/b/c/1.jsonl"]])
        #expect(nested.route(change("/a/c/1.jsonl")) == UsageRequest(google: true))
    }

    @Test func eventFlagsThatLoseTrackNeedAFullScan() {
        typealias C = FileWatcher.Change
        func f(_ v: Int) -> FSEventStreamEventFlags { FSEventStreamEventFlags(v) }
        #expect(!C.needsFullScan(flags: f(kFSEventStreamEventFlagItemModified | kFSEventStreamEventFlagItemIsFile)))
        #expect(!C.needsFullScan(flags: f(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemIsDir)))
        #expect(!C.needsFullScan(flags: f(kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemIsFile)))
        #expect(C.needsFullScan(flags: f(kFSEventStreamEventFlagMustScanSubDirs)))
        #expect(C.needsFullScan(flags: f(kFSEventStreamEventFlagKernelDropped)))
        #expect(C.needsFullScan(flags: f(kFSEventStreamEventFlagUserDropped)))
        #expect(C.needsFullScan(flags: f(kFSEventStreamEventFlagRootChanged)))
        #expect(C.needsFullScan(flags: f(kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemIsDir)))
        #expect(C.needsFullScan(flags: f(kFSEventStreamEventFlagItemRemoved | kFSEventStreamEventFlagItemIsDir)))
    }

    @Test func requestsMergeWhileOneWaits() {
        let a = UsageRequest(claude: ["/p": ["/p/1.jsonl"]], google: true)
        let b = UsageRequest(claude: ["/p": ["/p/2.jsonl"], "/q": ["/q/3.jsonl"]], codex: ["/c": ["/c/r.jsonl"]])
        #expect(a.merged(with: b) == UsageRequest(claude: ["/p": ["/p/1.jsonl", "/p/2.jsonl"], "/q": ["/q/3.jsonl"]],
                                                  codex: ["/c": ["/c/r.jsonl"]], google: true))
        #expect(a.merged(with: .everything).full)
        #expect(UsageRequest().isEmpty && !a.isEmpty)
    }

    @Test func hiddenToolsAreNotWatched() {
        let claude = AgentAccounts.resolve(.claude, saved: [])
        let codex = AgentAccounts.resolve(.codex, saved: [])
        let v = ToolVisibility(hidden: [.codex, .google, .opencode, .copilot])
        let folders = Store.watchedFolders(claude: claude, codex: codex, visibility: v)
        #expect(folders.allSatisfy { if case .claude = $0.owner { return true }; return $0.owner == .liveOnly })
        #expect(folders.count == 2 * claude.count)
        let all = Store.watchedFolders(claude: claude, codex: codex, visibility: ToolVisibility())
        #expect(all.contains { $0.owner == .google } && all.contains { $0.owner == .copilot } && all.contains { $0.owner == .opencode })
        #expect(all.contains { if case .codex = $0.owner { return true }; return false })
    }
}

// MARK: - A routed scan reads only the files it is given, exactly as a walk would

@Suite struct TargetedScanTests {
    @Test func oneChangedFileIsReadWithoutWalkingAndMatchesAFullScan() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let a = try fx.write("-a/a.jsonl", lines: [Fixture.claude(id: "a1", request: "r1", input: 100, output: 10)])
        try fx.write("-b/b.jsonl", lines: [Fixture.claude(id: "b1", request: "r2", input: 1_000, output: 100)])
        let scanner = ClaudeUsageScanner(root: fx.root)
        #expect(scanner.scan(only: [a.path]).today.total == 1_210)   // the first scan always walks everything

        try fx.append(a, lines: [Fixture.claude(id: "a2", request: "r3", input: 5, output: 5)])
        // A file nobody named: a targeted scan doesn't find it (no walk); the next full pass does.
        try fx.write("-c/c.jsonl", lines: [Fixture.claude(id: "c1", request: "r4", input: 7, output: 0)])
        let routed = UsageRoutes.make([(fx.root.path, .claude(fx.root.path))])
            .route(.init(paths: [UsageRoutes.realPath(a.path)]))   // as FSEvents reports it: the real path
        let only = try #require(routed.claude[fx.root.path])
        #expect(only == [a.path])
        #expect(scanner.scan(only: only).today.total == 1_220)        // only the new line, counted once
        #expect(scanner.scan(only: []).today.total == 1_220)          // nothing named: nothing read
        #expect(scanner.scan().today.total == 1_227)                  // the safety pass finds the unnamed file

        let fresh = ClaudeUsageScanner(root: fx.root).scan()
        #expect(fresh.today == scanner.scan(only: []).today)
        #expect(fresh.period(.today) == scanner.scan(only: []).period(.today))
    }

    @Test func aRoutedFileThatWasDeletedOrIsNotATranscriptIsForgotten() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let a = try fx.write("-a/a.jsonl", lines: [Fixture.claude(id: "a1", input: 100)])
        var tail = JSONLTail(root: fx.root, needles: ["\"output_tokens\""])
        tail.scan { _ in }
        // The walk spells paths with links resolved (`/private/var` for the temporary folder's `/var`).
        let key = UsageRoutes.realPath(a.path)
        #expect(tail.offsets[key] != nil)
        try FileManager.default.removeItem(at: a)
        var lines = 0
        tail.scan(only: [a.path, fx.root.path + "/-a/notes.json", "/elsewhere/x.jsonl"]) { _ in lines += 1 }
        #expect(lines == 0)
        #expect(tail.offsets[key] == nil)
        #expect(tail.offsets.isEmpty)
    }

    @Test func aRewrittenFileIsReadAgainFromTheTop() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let a = try fx.write("-a/a.jsonl", lines: [Fixture.claude(id: "a1", input: 100), Fixture.claude(id: "a2", input: 100)])
        var tail = JSONLTail(root: fx.root, needles: ["\"output_tokens\""])
        tail.scan { _ in }
        try fx.write("-a/a.jsonl", lines: [Fixture.claude(id: "a3", input: 1)])   // shorter: rewritten
        var read: [Data] = []
        tail.scan(only: [a.path]) { read.append($0.bytes) }
        #expect(read.count == 1)
    }

    @Test func codexReadsOnlyTheNamedRollout() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let r = try fx.write("2026/12/15/rollout-1.jsonl", lines: [Fixture.codexTokens(input: 100, cached: 0, output: 10)])
        let scanner = CodexUsageScanner(root: fx.root)
        #expect(scanner.scan(only: []).today.total == 110)            // first: a full walk
        try fx.append(r, lines: [Fixture.codexTokens(input: 150, cached: 0, output: 20)])
        try fx.write("2026/12/15/rollout-2.jsonl", lines: [Fixture.codexTokens(input: 1, cached: 0, output: 0)])
        #expect(scanner.scan(only: [r.path]).today.total == 170)
        #expect(scanner.scan().today.total == 171)
    }
}

// MARK: - The menu bar timer sleeps through the hold

@Suite struct MenuBarScheduleTests {
    typealias S = MenuBarStatus

    @Test func framesWakeOnlyWhenTheFillChanges() {
        let cycle = S.sweepFrames + S.holdFrames
        // Through the visible part of the sweep, one tick at a time; from the frame that fills the bar, straight to the
        // next sweep.
        let full = (0..<cycle).first { S.sweep(tick: $0) == 1 }!
        #expect(full == 5)
        for t in 0..<full { #expect(S.ticksToNextChange(after: t) == 1, "tick \(t)") }
        #expect(S.ticksToNextChange(after: full) == cycle - full)
        // Walking the schedule from tick 0 for a few cycles: 6 wakeups per cycle, never one in the hold.
        var tick = 0, wakes: [Int] = []
        while tick < 3 * cycle {
            tick += S.ticksToNextChange(after: tick)
            wakes.append(tick)
        }
        #expect(wakes.count == 3 * (full + 1))
        #expect(wakes.allSatisfy { $0 % cycle < S.sweepFrames })
        // The same fills, in the same order and at the same ticks, as a timer firing every frame would show.
        var everyFrame: [(Int, CGFloat)] = []
        var last = S.sweep(tick: 0)
        for t in 1...(3 * cycle) where S.sweep(tick: t) != last { last = S.sweep(tick: t); everyFrame.append((t, last)) }
        #expect(everyFrame.map(\.0) == wakes)
    }

    @Test func aTimerStartedInTheHoldWaitsForTheNextSweep() {
        let cycle = S.sweepFrames + S.holdFrames
        #expect(S.ticksToNextChange(after: S.sweepFrames + 10) == cycle - (S.sweepFrames + 10))
    }

    @MainActor @Test func theAnimatorSchedulesOneShotsAcrossTheHold() {
        let animator = MenuBarAnimator(store: Store(demo: true))
        animator.update(animating: true, clock: false)
        #expect(animator.scheduledTicks == 1)        // tick 0 is the sweep's first frame
        animator.update(animating: false, clock: false)
    }
}

// MARK: - Clocks stop while their window is off screen

@Suite struct SurfaceScheduleTests {
    let start = Date(timeIntervalSince1970: 1_000)

    @Test func ticksWhileOnScreen() {
        let dates = SurfaceSchedule(interval: 1, running: true).entries(from: start, mode: .normal).prefix(3)
        #expect(Array(dates) == [start, start.addingTimeInterval(1), start.addingTimeInterval(2)])
    }

    @Test func oneDateAndNoWakeupsWhileOffScreen() {
        #expect(Array(SurfaceSchedule(interval: 0.1, running: false).entries(from: start, mode: .normal)) == [start])
    }

    /// Every periodic clock in the app goes through `SurfaceClock`: a bare one keeps a closed panel drawing.
    @Test func noBareTimelineViews() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/Dashbar")
        let bare = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "SurfaceClock.swift" }
            .filter { try String(contentsOf: $0, encoding: .utf8).contains("TimelineView(") }
        #expect(bare.map(\.lastPathComponent) == [])
    }
}

// MARK: - Context fill reads only new bytes

@Suite struct ContextTailTests {
    func live(_ id: String) -> LiveSession {
        LiveSession(id: id, pid: 1, name: id, cwd: "/dev/app", status: "busy", since: Date(), entrypoint: "cli", root: "/dev/app")
    }

    @Test func growthReadsOnlyTheNewBytes() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let url = try fx.write("-p/s.jsonl", lines: [Fixture.claude(id: "1", input: 10, output: 10)])
        let reader = ContextReader(projects: fx.root)
        #expect(reader.read([live("s")])["s"]?.used == 20)
        let first = reader.bytesRead
        #expect(first > 0)
        #expect(reader.read([live("s")])["s"]?.used == 20)
        #expect(reader.bytesRead == 0)                                   // unchanged: nothing read
        try fx.append(url, lines: [Fixture.claude(id: "2", input: 100, output: 1)])
        let before = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int ?? 0
        #expect(reader.read([live("s")])["s"]?.used == 101)
        #expect(reader.bytesRead > 0 && reader.bytesRead < UInt64(before))  // only the appended line
        // New lines without usage keep the last turn found.
        try fx.append(url, lines: [["type": "user", "message": ["role": "user", "content": "x"]]])
        #expect(reader.read([live("s")])["s"]?.used == 101)
    }

    @Test func aHalfWrittenLineIsReadOnceItEnds() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let url = try fx.write("-p/s.jsonl", lines: [Fixture.claude(id: "1", input: 10, output: 10)])
        let reader = ContextReader(projects: fx.root)
        _ = reader.read([live("s")])
        let line = String(decoding: try JSONSerialization.data(withJSONObject: Fixture.claude(id: "2", input: 50, output: 0)), as: UTF8.self)
        let h = try FileHandle(forWritingTo: url)
        try h.seekToEnd()
        h.write(Data(line.prefix(30).utf8))
        #expect(reader.read([live("s")])["s"]?.used == 20)
        h.write(Data((line.dropFirst(30) + "\n").utf8))
        try h.close()
        #expect(reader.read([live("s")])["s"]?.used == 50)
    }

    @Test func aTruncatedTranscriptIsReadAgain() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let url = try fx.write("-p/s.jsonl", lines: [Fixture.claude(id: "1", input: 1_000, output: 10),
                                                     Fixture.claude(id: "2", input: 2_000, output: 10)])
        let reader = ContextReader(projects: fx.root)
        #expect(reader.read([live("s")])["s"]?.used == 2_010)
        // Same file, cut short in place (truncate, then a smaller turn): read from the top again.
        let h = try FileHandle(forWritingTo: url)
        try h.truncate(atOffset: 0)
        try h.close()
        try fx.append(url, lines: [Fixture.claude(id: "3", input: 5, output: 5)])
        #expect(reader.read([live("s")])["s"]?.used == 10)
        // Emptied: no turn to show.
        let e = try FileHandle(forWritingTo: url)
        try e.truncate(atOffset: 0)
        try e.close()
        #expect(reader.read([live("s")])["s"] == nil)
    }

    @Test func aReplacedTranscriptIsReadAgain() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("-p/s.jsonl", lines: [Fixture.claude(id: "1", input: 10, output: 10)])
        let reader = ContextReader(projects: fx.root)
        #expect(reader.read([live("s")])["s"]?.used == 20)
        // Written atomically (a new file renamed over the old), longer than before and with no usage line at the
        // old offset: a new inode, so it is read from its tail, not from the old offset.
        try fx.write("-p/s.jsonl", lines: [Fixture.claude(id: "9", input: 300, output: 3), ["type": "user", "padding": String(repeating: "x", count: 400)]])
        #expect(reader.read([live("s")])["s"]?.used == 303)
    }

    @Test func aFileRewrittenInPlaceIsReadFromItsTail() throws {
        // The byte before the kept offset is no longer a newline: rewritten under the same inode.
        let last = ContextTail.FileID(device: 1, inode: 2, size: 100, modified: Date(timeIntervalSince1970: 1))
        #expect(ContextTail.plan(last: nil, offset: 0, now: last, tailSize: 512) == .tail)
        #expect(ContextTail.plan(last: last, offset: 100, now: last, tailSize: 512) == .unchanged)
        var grown = last; grown.size = 150; grown.modified = Date(timeIntervalSince1970: 2)
        #expect(ContextTail.plan(last: last, offset: 100, now: grown, tailSize: 512) == .append(from: 100))
        var other = grown; other.inode = 3
        #expect(ContextTail.plan(last: last, offset: 100, now: other, tailSize: 512) == .tail)
        var shorter = last; shorter.size = 50; shorter.modified = Date(timeIntervalSince1970: 2)
        #expect(ContextTail.plan(last: last, offset: 100, now: shorter, tailSize: 512) == .tail)
        var huge = last; huge.size = 10_000; huge.modified = Date(timeIntervalSince1970: 2)
        #expect(ContextTail.plan(last: last, offset: 100, now: huge, tailSize: 512) == .tail)
    }

    @Test func endedSessionsArePruned() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("-p/a.jsonl", lines: [Fixture.claude(id: "1", input: 1)])
        try fx.write("-p/b.jsonl", lines: [Fixture.claude(id: "2", input: 2)])
        let reader = ContextReader(projects: fx.root)
        _ = reader.read([live("a"), live("b")])
        #expect(reader.cachedSessions == ["a", "b"])
        _ = reader.read([live("b")])
        #expect(reader.cachedSessions == ["b"])
        _ = reader.read([])
        #expect(reader.cachedSessions.isEmpty)
    }
}

// MARK: - One process snapshot, and a reused pid is a new process

@Suite struct ProcessSnapshotTests {
    @Test func aCachedFactIsKeptOnlyForTheSameProcess() {
        let started = Date(timeIntervalSince1970: 1_000)
        let cache = ProcessInfoCache()
        var reads = 0
        let key = ProcessInfoCache.key(pid: 42, started: started)!
        #expect(cache.path(key) { reads += 1; return "/usr/local/bin/codex" } == "/usr/local/bin/codex")
        #expect(cache.path(key) { reads += 1; return "changed" } == "/usr/local/bin/codex")
        #expect(reads == 1)
        // Pid 42 reused by a process started later: another key, so it is asked about afresh.
        let reused = ProcessInfoCache.key(pid: 42, started: started.addingTimeInterval(5))!
        #expect(reused != key)
        #expect(cache.path(reused) { reads += 1; return "/usr/sbin/cron" } == "/usr/sbin/cron")
        #expect(reads == 2)
        // No start time (another user's process): never cached.
        #expect(ProcessInfoCache.key(pid: 42, started: nil) == nil)
        #expect(ProcessInfoCache.key(pid: 0, started: started) == nil)
    }

    @Test func theCacheForgetsProcessesThatEndedOrWhosePidWasReused() {
        let t = Date(timeIntervalSince1970: 1_000)
        let cache = ProcessInfoCache()
        _ = cache.path(ProcessInfoCache.key(pid: 1, started: t)!) { "/a" }
        _ = cache.path(ProcessInfoCache.key(pid: 2, started: t)!) { "/b" }
        _ = cache.commandLine(ProcessInfoCache.key(pid: 2, started: t)!) { "b --x" }
        #expect(cache.count == 3)
        // A refresh where pid 1 has gone and pid 2 belongs to a newer process.
        _ = ProcessSnapshot(entries: [.init(pid: 2, name: "b", parent: 1, started: t.addingTimeInterval(9))], cache: cache)
        #expect(cache.count == 0)
    }

    @Test func aSnapshotAnswersAsProcDoes() {
        let snap = ProcessSnapshot.take(cache: ProcessInfoCache())
        let me = getpid()
        let entry = snap.entry(me)
        #expect(entry?.name == Proc.name(me))
        #expect(entry?.parent == Proc.bsdInfo(me)?.parent)
        #expect(entry?.started == Proc.bsdInfo(me)?.started)
        #expect(snap.path(me) == Proc.path(me))
        #expect(snap.parents[me] == getppid())
        // Another user's process (launchd) has no name or start time, as `Proc.name` and `Proc.bsdInfo` say.
        if let launchd = snap.entry(1), getuid() != 0 {
            #expect(launchd.name == Proc.name(1))
            #expect(launchd.started == nil)
        }
    }

    @Test func collectorsReadTheSnapshotTheyAreGiven() {
        // A snapshot with no matching processes: every collector finds nothing, without listing processes itself.
        let empty = ProcessSnapshot(entries: [.init(pid: 99_999, name: "zsh", parent: 1, started: Date())])
        #expect(CodexCollector.processes(empty).isEmpty)
        #expect(OpenCodeProcesses().scan(empty).isEmpty)
        #expect(CopilotProcesses().scan(empty).processes.isEmpty)
        let g = GoogleProcesses().scan(empty)
        #expect(g.gemini.isEmpty && g.agy.isEmpty && !g.appRunning)
        // A "copilot-runtime" in the snapshot dates the oldest host from the snapshot's start time.
        let t = Date(timeIntervalSince1970: 5_000)
        let host = ProcessSnapshot(entries: [.init(pid: 99_998, name: "copilot-runtime", parent: 1, started: t)])
        #expect(CopilotProcesses().scan(host).oldestHost == t)
    }
}

// MARK: - The store ticks slowly while nothing shows

@Suite struct TickScheduleTests {
    @Test func slowWhileNothingNeedsTheShortTick() {
        #expect(TickSchedule.interval(base: 3, visible: false, menuBarStats: false, permissionsPending: false) == 60)
        #expect(TickSchedule.interval(base: 3, visible: true, menuBarStats: false, permissionsPending: false) == 3)
        #expect(TickSchedule.interval(base: 3, visible: false, menuBarStats: true, permissionsPending: false) == 3)
        #expect(TickSchedule.interval(base: 3, visible: false, menuBarStats: false, permissionsPending: true) == 3)
        #expect(TickSchedule.interval(base: 120, visible: false, menuBarStats: false, permissionsPending: false) == 120)
        #expect(TickSchedule.tolerance(for: 60) == 6)
        #expect(TickSchedule.tolerance(for: 3) == 0.3)
    }

    @Test func everyTickOfTheSlowTimerIsAMinute() {
        let start = Date(timeIntervalSince1970: 0)
        var s = TickSchedule(start: start)
        var fives = 0
        for i in 1...10 {
            // Up to its tolerance late, and a repeating timer catches up: never a skipped minute.
            let due = s.due(now: start.addingTimeInterval(Double(i) * 60 + (i % 2 == 0 ? 5.5 : 0)), interval: 60)
            #expect(due.minute, "tick \(i)")
            if due.fiveMinutes { fives += 1 }
        }
        #expect(fives == 2)
    }

    @Test func theShortTickKeepsItsCadence() {
        let start = Date(timeIntervalSince1970: 0)
        var s = TickSchedule(start: start)
        var minutes: [Int] = [], servers = 0
        for i in 1...40 {
            let due = s.due(now: start.addingTimeInterval(Double(i) * 3 + 0.2), interval: 3)
            if due.minute { minutes.append(i) }
            if due.servers { servers += 1 }
        }
        #expect(minutes == [20, 40])           // once a minute, as 20 ticks of 3 s always were
        #expect(servers == 20)                 // every other tick: about every 6 s
    }

    @Test func switchingIntervalsNeverResetsTheMinute() {
        let start = Date(timeIntervalSince1970: 0)
        var s = TickSchedule(start: start)
        #expect(!s.due(now: start.addingTimeInterval(40), interval: 3).minute)   // the panel opened 40 s in
        #expect(!s.due(now: start.addingTimeInterval(55), interval: 3).minute)
        #expect(s.due(now: start.addingTimeInterval(59), interval: 3).minute)
    }
}
