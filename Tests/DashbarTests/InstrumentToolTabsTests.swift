import Foundation
import Testing
@testable import Dashbar

/// The Servers, System and Clean-up tabs in the Instrument design: the words under their readouts, and Clean-up's move
/// to the Trash. File tests use throwaway temp folders only; nothing goes near the real Trash.
@Suite struct InstrumentToolTabsTests {
    /// Thu 3 Dec 2026 14:32:00 UTC.
    let now = Date(timeIntervalSince1970: 1_796_308_320)

    // MARK: Clean-up: the batch move

    /// A temp "home" with projects holding rebuildable folders.
    private func makeHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("dashbar-cleanup-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func folder(_ home: URL, _ project: String, _ kind: String) throws -> CleanupItem {
        let url = home.appendingPathComponent("Development/\(project)/\(kind)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url.appendingPathComponent("file"))
        return CleanupItem(path: url.path, kind: kind, project: project, size: 1_000_000_000)
    }

    @Test func batchMoveHandsEachFolderToTheTrashAndDeletesNothing() throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let items = [try folder(home, "storefront-web", "node_modules"), try folder(home, "notes-ios", ".build"),
                     try folder(home, "storefront-web", ".next")]
        var trashed: [String] = []
        let o = CleanupMove.run(items, isSafe: { CleanupMove.isSafe($0, home: home) }, trash: { trashed.append($0.path) })
        #expect(trashed == items.map(\.path))
        #expect(o.moved == items.map(\.id) && o.failed.isEmpty && o.refused == nil)
        #expect(o.notice(for: items) == nil)
        // Only the Trash call was made: every folder is still on disk, untouched by any removal.
        for item in items { #expect(FileManager.default.fileExists(atPath: item.path + "/file")) }
    }

    @Test func batchMoveStopsAtAFolderThatFailsItsCheck() throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let first = try folder(home, "billing-api", "node_modules")
        // A link where a node_modules folder was: never followed, never moved.
        let real = try folder(home, "elsewhere", "stuff")
        let linkURL = home.appendingPathComponent("Development/docs-site/node_modules")
        try FileManager.default.createDirectory(at: linkURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linkURL, withDestinationURL: URL(fileURLWithPath: real.path))
        let link = CleanupItem(path: linkURL.path, kind: "node_modules", project: "docs-site", size: 540_000_000)
        let last = try folder(home, "notes-ios", ".build")
        let items = [first, link, last]

        var trashed: [String] = []
        let o = CleanupMove.run(items, isSafe: { CleanupMove.isSafe($0, home: home) }, trash: { trashed.append($0.path) })
        #expect(trashed == [first.path])
        #expect(o.moved == [first.id] && o.refused == link.id && o.notTried == [last.id] && o.failed.isEmpty)
        #expect(o.notice(for: items) == "Stopped at node_modules in docs-site: it no longer looks like a rebuildable folder, so it was left alone. One folder after it wasn't moved. Rescan, then try again.")
        #expect(FileManager.default.fileExists(atPath: real.path + "/file"))
    }

    @Test func aFolderTheTrashRefusesIsReportedAndTheRestStillMove() throws {
        struct Refused: Error {}
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let items = [try folder(home, "a", "node_modules"), try folder(home, "b", "node_modules"), try folder(home, "c", ".next")]
        let o = CleanupMove.run(items, isSafe: { CleanupMove.isSafe($0, home: home) },
                                trash: { if $0.path == items[1].path { throw Refused() } })
        #expect(o.moved == [items[0].id, items[2].id] && o.failed == [items[1].id])
        #expect(o.notice(for: items) == "Couldn't move 1 of 3 folders to the Trash: node_modules in b. Check you can edit them in Finder, then try again.")
        // One folder alone keeps the words a single move has always used.
        let one = CleanupMove.run([items[1]], isSafe: { _ in true }, trash: { _ in throw Refused() })
        #expect(one.notice(for: [items[1]]) == "Couldn't move node_modules in b to the Trash. Check you can edit that folder in Finder, then try again.")
    }

    @Test func safetyCheck() throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let ok = try folder(home, "web", "node_modules")
        #expect(CleanupMove.isSafe(ok, home: home))
        // Named differently from its kind, or a kind Clean-up never looks for.
        #expect(!CleanupMove.isSafe(CleanupItem(path: ok.path, kind: ".next", project: "web", size: 1), home: home))
        let src = try folder(home, "web", "src")
        #expect(!CleanupMove.isSafe(src, home: home))
        // Gone since the scan.
        #expect(!CleanupMove.isSafe(CleanupItem(path: home.appendingPathComponent("Development/gone/node_modules").path,
                                                kind: "node_modules", project: "gone", size: 1), home: home))
        // A file, not a folder.
        let fileURL = home.appendingPathComponent("Development/web2/node_modules")
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: fileURL)
        #expect(!CleanupMove.isSafe(CleanupItem(path: fileURL.path, kind: "node_modules", project: "web2", size: 1), home: home))
        // Already in the Trash.
        let trashed = home.appendingPathComponent(".Trash/web/node_modules")
        try FileManager.default.createDirectory(at: trashed, withIntermediateDirectories: true)
        #expect(!CleanupMove.isSafe(CleanupItem(path: trashed.path, kind: "node_modules", project: "web", size: 1), home: home))
        // DerivedData only in its own place.
        let derived = home.appendingPathComponent("Library/Developer/Xcode/DerivedData")
        try FileManager.default.createDirectory(at: derived, withIntermediateDirectories: true)
        #expect(CleanupMove.isSafe(CleanupItem(path: derived.path, kind: "DerivedData", project: "Xcode", size: 1), home: home))
        let stray = try folder(home, "app", "DerivedData")
        #expect(!CleanupMove.isSafe(stray, home: home))
    }

    @Test func cleanupWords() {
        typealias W = ReadoutRules.CleanupWords
        #expect(W.confirm(count: 3, size: 3_010_000_000) == "Move three folders, 3.0 GB, to the Trash?")
        #expect(W.confirm(count: 1, size: 920_000_000, single: ("node_modules", "billing-api"))
                == "Move node_modules in billing-api, 920 MB, to the Trash?")
        #expect(W.moveButton(ticked: 0) == "Move to Trash" && W.moveButton(ticked: 2) == "Move 2 to Trash")
        #expect(W.selectAll(allTicked: false) == "Select all" && W.selectAll(allTicked: true) == "Select none")
        #expect(W.groupOrder.map(W.groupTitle) == ["Xcode", "Packages", "Build output"])
        #expect(W.note == "Moves to the Trash, never deleted for good. Reinstall packages or rebuild to get them back.")
        let noFolders = ReadoutRules.cleanup(.init(items: [], noFolders: true), now: now)
        #expect([noFolders.sentence.line1, noFolders.sentence.line2] == ["No folders to scan.", "Add your projects' folders in Settings."])
        #expect(ReadoutRules.noMatch("folders", query: "web") == "No folders match “web”.")
        // Never a silent zero: while the first scan runs every cell is a dash; "None" once scanned with nothing moved.
        let scanning = ReadoutRules.cleanup(.init(scanned: false), now: now)
        #expect(scanning.figure.value == "—" && scanning.figure.unit == nil)
        #expect(scanning.cells.map(\.value) == ["—", "—", "—", "—"])
        #expect(ReadoutRules.cleanup(.init(items: []), now: now).cells[2].value == "None")
        #expect(ReadoutRules.cleanup(.init(scanned: false, movedToTrash: 920_000_000), now: now).cells[2].value == "920 MB")
        #expect(W.looksFor == "Looks for node_modules, build output and DerivedData.")
        #expect(W.moreBelow(7) == "7 more below")
    }

    // MARK: Clean-up: folders of projects in use

    @Test func insideIsByPathComponents() {
        #expect(Cleanup.isInside("/a/shop/node_modules", root: "/a/shop"))
        #expect(Cleanup.isInside("/a/shop/node_modules", root: "/a/shop/"))
        #expect(Cleanup.isInside("/a/shop", root: "/a/shop"))
        #expect(!Cleanup.isInside("/a/shop/node_modules", root: "/a/sho"))
        #expect(!Cleanup.isInside("/a/shopping/node_modules", root: "/a/shop"))
        #expect(!Cleanup.isInside("/a", root: "/a/shop"))
        #expect(!Cleanup.isInside("/a/shop/node_modules", root: ""))
    }

    private func session(_ root: String, _ status: String) -> LiveSession {
        LiveSession(id: root + status, pid: 1, name: "", cwd: root, status: status, since: now, entrypoint: "cli", root: root)
    }
    private func devServer(_ root: String) -> Listener {
        var l = Listener(pid: 2, port: 3000, command: "node", address: "127.0.0.1")
        l.isDev = true
        l.root = root
        return l
    }

    @Test func rootsInUseAreWorkingWaitingOrServing() {
        let ws = Workspace.build(sessions: [session("/d/busy", "busy"), session("/d/asks", "waiting"), session("/d/idle", "idle")],
                                 servers: [devServer("/d/serves")])
        #expect(Set(Cleanup.rootsInUse(ws)) == ["/d/busy", "/d/asks", "/d/serves"])
    }

    @Test func foldersInsideARootInUseAreInUse() {
        let items = [CleanupItem(path: "/u/dev/shop/node_modules", kind: "node_modules", project: "shop", size: 3),
                     CleanupItem(path: "/u/dev/shop/web/.next", kind: ".next", project: "shop/web", size: 2),
                     CleanupItem(path: "/u/dev/shopping/node_modules", kind: "node_modules", project: "shopping", size: 5),
                     CleanupItem(path: "/u/dev/sho/node_modules", kind: "node_modules", project: "sho", size: 1),
                     CleanupItem(path: "/u/Library/Developer/Xcode/DerivedData", kind: "DerivedData", project: "Xcode", size: 9)]
        #expect(Cleanup.inUse(items, roots: ["/u/dev/shop"], home: "/u") == ["/u/dev/shop/node_modules", "/u/dev/shop/web/.next"])
        #expect(Cleanup.inUse(items, roots: [], home: "/u").isEmpty)
        // An agent started in the home folder, or above it, marks nothing rather than everything.
        #expect(Cleanup.inUse(items, roots: ["/u", "/", "/u/"], home: "/u").isEmpty)
    }

    @Test func inUseFoldersSortLastAndSelectAllLeavesThemOut() {
        let items = [CleanupItem(path: "/p/a/node_modules", kind: "node_modules", project: "a", size: 5),
                     CleanupItem(path: "/p/b/node_modules", kind: "node_modules", project: "b", size: 9),
                     CleanupItem(path: "/p/c/node_modules", kind: "node_modules", project: "c", size: 7),
                     CleanupItem(path: "/p/b/.next", kind: ".next", project: "b", size: 8),
                     CleanupItem(path: "/p/d/.build", kind: ".build", project: "d", size: 1)]
        let inUse: Set<String> = ["/p/b/node_modules", "/p/b/.next"]
        // Within each group, the safe folders largest first, then those in use.
        #expect(CleanupTable.shown(items, query: "", inUse: inUse).map(\.path)
                == ["/p/c/node_modules", "/p/a/node_modules", "/p/b/node_modules", "/p/d/.build", "/p/b/.next"])
        let ids = items.map(\.id)
        // Select all ticks only the folders not in use…
        let all = CleanupTable.toggleAll(ids: ids, inUse: inUse, ticked: [])
        #expect(all == ["/p/a/node_modules", "/p/c/node_modules", "/p/d/.build"])
        #expect(CleanupTable.allTicked(ids: ids, inUse: inUse, ticked: all))
        // …keeps one ticked by hand, and Select none then clears everything shown.
        let byHand = CleanupTable.toggleAll(ids: ids, inUse: inUse, ticked: ["/p/b/.next"])
        #expect(byHand == ["/p/a/node_modules", "/p/c/node_modules", "/p/d/.build", "/p/b/.next"])
        #expect(CleanupTable.toggleAll(ids: ids, inUse: inUse, ticked: byHand).isEmpty)
        // Every folder in use: nothing for Select all to tick, until one is ticked by hand (then it reads Select none).
        #expect(!CleanupTable.canSelectAll(ids: ["x"], inUse: ["x"], ticked: []))
        #expect(!CleanupTable.allTicked(ids: ["x"], inUse: ["x"], ticked: []))
        #expect(CleanupTable.allTicked(ids: ["x"], inUse: ["x"], ticked: ["x"]))
        #expect(CleanupTable.toggleAll(ids: ["x"], inUse: ["x"], ticked: ["x"]).isEmpty)
    }

    @Test func theConfirmationCountsTheFoldersInUse() {
        typealias W = ReadoutRules.CleanupWords
        #expect(W.confirm(count: 3, size: 3_010_000_000, inUse: 0) == "Move three folders, 3.0 GB, to the Trash?")
        #expect(W.confirm(count: 3, size: 3_010_000_000, inUse: 1) == "Move three folders, 3.0 GB, to the Trash? One is in use.")
        #expect(W.confirm(count: 4, size: 3_010_000_000, inUse: 2) == "Move four folders, 3.0 GB, to the Trash? Two are in use.")
        #expect(W.confirm(count: 2, size: 2_090_000_000, inUse: 2) == "Move two folders, 2.1 GB, to the Trash? Both are in use.")
        #expect(W.confirm(count: 3, size: 3_010_000_000, inUse: 3) == "Move three folders, 3.0 GB, to the Trash? All are in use.")
        #expect(W.confirm(count: 1, size: 1_480_000_000, inUse: 1) == "Move one folder, 1.5 GB, to the Trash? It's in use.")
        #expect(W.inUse == "· In use" && W.inUseDetail == "It's in use.")
    }

    @Test func hintsShowOnlyKeysThatAct() {
        func words(_ h: [KeyHint]) -> [String] { h.map { "\($0.key) \($0.word)" } }
        // Scanning, or nothing to rebuild: no row to select, tick or move.
        #expect(words(CleanupKeys.hints(scanned: false, total: 0, shown: 0)) == ["1–5 tabs"])
        #expect(words(CleanupKeys.hints(scanned: true, total: 0, shown: 0)) == ["1–5 tabs"])
        // The filter hides every folder.
        #expect(words(CleanupKeys.hints(scanned: true, total: 4, shown: 0)) == ["⌘K filter", "1–5 tabs"])
        #expect(words(CleanupKeys.hints(scanned: true, total: 4, shown: 2)) == ["↑↓ select", "space tick", "⌫ trash", "⌘K filter"])
    }

    @Test func rowsUnderTheMoveBarAreCounted() {
        #expect(CleanupTable.hiddenBelow(rowBottoms: [100, 200, 300, 400], barTop: 250) == 2)
        #expect(CleanupTable.hiddenBelow(rowBottoms: [100, 250, 250.4], barTop: 250) == 0)
        #expect(CleanupTable.hiddenBelow(rowBottoms: [100, 900], barTop: nil) == 0)
    }

    @Test func keysTickAndAskAboutAFolderInUseAsAClickDoes() {
        // The keys act on the rows in the table's order, in-use ones included: space ticks one by hand, ⌫ asks.
        let items = [CleanupItem(path: "/p/b/node_modules", kind: "node_modules", project: "b", size: 9),
                     CleanupItem(path: "/p/a/node_modules", kind: "node_modules", project: "a", size: 5)]
        let ids = CleanupTable.shown(items, query: "", inUse: ["/p/b/node_modules"]).map(\.id)
        #expect(ids == ["/p/a/node_modules", "/p/b/node_modules"])
        #expect(CleanupKeys.action(.down, ids: ids, cursor: "/p/a/node_modules", ticked: 0, asking: false, askingOne: nil,
                                   textFieldFocused: false) == .select("/p/b/node_modules"))
        #expect(CleanupKeys.action(.space, ids: ids, cursor: "/p/b/node_modules", ticked: 0, asking: false, askingOne: nil,
                                   textFieldFocused: false) == .toggle("/p/b/node_modules"))
        #expect(CleanupKeys.action(.delete, ids: ids, cursor: "/p/b/node_modules", ticked: 0, asking: false, askingOne: nil,
                                   textFieldFocused: false) == .askOne("/p/b/node_modules"))
    }

    @Test func tableOrderGroupsByKindLargestFirst() {
        let items = [CleanupItem(path: "/p/a/node_modules", kind: "node_modules", project: "a", size: 5),
                     CleanupItem(path: "/p/b/.next", kind: ".next", project: "b", size: 9),
                     CleanupItem(path: "/x/DerivedData", kind: "DerivedData", project: "Xcode", size: 1),
                     CleanupItem(path: "/p/c/node_modules", kind: "node_modules", project: "c", size: 7)]
        #expect(CleanupTable.shown(items, query: "").map(\.project) == ["Xcode", "c", "a", "b"])
        #expect(CleanupTable.shown(items, query: "next").map(\.project) == ["b"])
    }

    @Test func moveBarWordsAndWhenItShows() {
        #expect(ReadoutRules.CleanupWords.tickedSummary(count: 3, size: 3_200_000_000) == "3 ticked · 3.2 GB")
        // Pinned under the list only while the table shows folders: not while scanning, with none, or none matching.
        #expect(CleanupTable.showsMoveBar(scanned: true, shown: 11))
        #expect(!CleanupTable.showsMoveBar(scanned: false, shown: 0))
        #expect(!CleanupTable.showsMoveBar(scanned: true, shown: 0))
    }

    @Test func cleanupKeyRouting() {
        typealias K = CleanupKeys
        let ids = ["a", "b", "c"]
        func act(_ k: K.Key, cursor: String? = nil, ticked: Int = 0, asking: Bool = false, one: String? = nil,
                 field: Bool = false) -> K.Action {
            K.action(k, ids: ids, cursor: cursor, ticked: ticked, asking: asking, askingOne: one, textFieldFocused: field)
        }
        // ↑↓ start at the bottom or the top, then step and stop at the ends.
        #expect(act(.down) == .select("a") && act(.up) == .select("c"))
        #expect(act(.down, cursor: "b") == .select("c") && act(.down, cursor: "c") == .select("c"))
        #expect(act(.up, cursor: "a") == .select("a"))
        #expect(K.action(.down, ids: [], cursor: nil, ticked: 0, asking: false, askingOne: nil, textFieldFocused: false) == .none)
        // Space ticks the selected row only.
        #expect(act(.space) == .none && act(.space, cursor: "b") == .toggle("b"))
        // A cursor on a row the filter hid acts on nothing.
        #expect(act(.space, cursor: "gone") == .none && act(.delete, cursor: "gone") == .none)
        // ⌫ only asks: the ticked folders first, else the selected row, else nothing.
        #expect(act(.delete, cursor: "b", ticked: 2) == .askTicked)
        #expect(act(.delete, cursor: "b") == .askOne("b"))
        #expect(act(.delete) == .none)
        // Esc closes a question, and otherwise lets the key through (it closes the panel).
        #expect(act(.escape) == .none)
        #expect(act(.escape, asking: true) == .cancel && act(.escape, one: "b") == .cancel)
        // Never while the filter field has the keyboard.
        for k in [K.Key.up, .down, .space, .delete, .escape] {
            #expect(act(k, cursor: "b", ticked: 2, asking: true, field: true) == .none)
        }
    }

    // MARK: Servers

    @Test func serverWords() {
        #expect(ReadoutRules.serverCaption(barelyUsed: false, startedBy: "Claude", started: now.addingTimeInterval(-52 * 60),
                                           command: "node next dev", now: now) == "Started by Claude · up 52m · node next dev")
        #expect(ReadoutRules.serverCaption(barelyUsed: true, startedBy: nil, started: now.addingTimeInterval(-20 * 3600),
                                           command: "node server.js", now: now) == "Barely used · up 20h · node server.js")
        #expect(ReadoutRules.serverDetail(cmdline: "node gateway.js", folder: "~/tools/gateway", pid: 4182, address: "127.0.0.1",
                                          ports: [8080, 8081], starter: nil, barelyUsed: false)
                == ["node gateway.js", "~/tools/gateway", "pid 4182 · 127.0.0.1 · ports :8080 :8081"])
        let q = ReadoutRules.serverStopQuestion(command: "node next dev", pid: 4182)
        #expect(q.question == "Stop node next dev?" && q.detail == "pid 4182")
        #expect(OverviewRules.shownPorts(Array(8080...8091)) == ([8080, 8081, 8082], 9))
    }

    // MARK: System

    @Test func cpuTraceCoversTwoMinutes() {
        let samples = (0..<40).map { Double($0) / 100 }
        let t = ReadoutRules.cpuTrace(samples, interval: 3)
        #expect(t.values.count == 40 && t.startLabel == "CPU, 2 min ago")
        let slow = ReadoutRules.cpuTrace(samples, interval: 10)
        #expect(slow.values == Array(samples.suffix(12)) && slow.startLabel == "CPU, 2 min ago")
        #expect(ReadoutRules.cpuTrace([0.1, 0.2, 0.3], interval: 3).startLabel == "CPU, 9s ago")
        #expect(ReadoutRules.cpuTraceSpoken("CPU, 2 min ago", now: 0.34) == "CPU over the last 2 minutes, now 34%")
    }

    @Test func systemRowsShowEveryFigure() {
        var s = SystemSnapshot()
        s.memTotal = 36 * 1_073_741_824
        s.memApp = 14 * 1_073_741_824; s.memWired = 4 * 1_073_741_824; s.memCompressed = 3 * 1_073_741_824
        s.memUsed = s.memApp + s.memWired + s.memCompressed
        s.swapUsed = 512 * 1_048_576
        s.netDown = 2_400_000; s.netUp = 180_000
        s.gpu = 0.18; s.chip = "Apple M3 Pro"
        s.diskTotal = 994_000_000_000; s.diskFree = 421_000_000_000
        s.battery = 82; s.batteryMinutes = 320
        var h = SystemHistory()
        h.gpu = [0.1, 0.25, 0.16]; h.down = [1_000_000, 3_300_000]; h.memory = [0.5, 0.6]
        let rows = ReadoutRules.systemRows(s, history: h)
        #expect(rows.map(\.title) == ["Memory", "Network", "GPU", "Disk", "Battery"])
        // Every size in gigabytes has one decimal under 100 GB, so sizes side by side are rounded alike.
        #expect(rows[0].inline == "of 36.0 GB" && rows[0].value == "21.0" && rows[0].unit == "GB" && rows[0].sub == "swap 512 MB")
        #expect(rows[0].caption == "App 14.0 GB · Wired 4.0 GB · Compressed 3.0 GB")
        #expect(rows[1].value == "2.4" && rows[1].unit == "MB/s" && rows[1].sub == "down")
        #expect(rows[1].caption == "Up 180 KB/s · Peak down 3.3 MB/s")
        #expect(rows[2].inline == "Apple M3 Pro" && rows[2].value == "18" && rows[2].caption == "Average 17% · Peak 25%")
        #expect(rows[3].inline == "of 994 GB" && rows[3].value == "421" && rows[3].sub == "free" && rows[3].caption == "573 GB used")
        #expect(rows[4].value == "82" && rows[4].caption == "5h 20m left at this rate")

        var tight = s
        tight.pressure = .critical; tight.diskFree = 50_000_000_000; tight.battery = 12; tight.batteryMinutes = nil; tight.onAC = false
        tight.gpu = nil
        let t = ReadoutRules.systemRows(tight, history: SystemHistory())
        #expect(t.map(\.title) == ["Memory", "Network", "Chip", "Disk", "Battery"])
        #expect(t[0].tone == .problem && t[0].caption.hasPrefix("Pressure critical · "))
        #expect(t[3].tone == .problem && t[4].tone == .problem && t[4].caption == "Estimating…")
        var charging = s
        charging.charging = true; charging.batteryMinutes = 70
        #expect(ReadoutRules.systemRows(charging, history: h)[4].caption == "Charging · 1h 10m to full")
    }
}
