import Foundation
import Testing
@testable import Dashbar

// MARK: - The Claude Code usage scan: newest first, old lines skipped, each reply counted once

private func iso(_ date: Date) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.string(from: date)
}

/// One assistant record dated `at`.
private func reply(_ id: String, request: String = "req", at: Date = Date(), output: Int, input: Int = 0, cacheRead: Int = 0,
                   cwd: String = "/Users/x/dev/app", sidechain: Bool = false, model: String = "claude-opus-5-5") -> [String: Any] {
    var r = Fixture.claude(id: id, request: request, model: model, cwd: cwd, input: input, output: output, cacheRead: cacheRead,
                           sidechain: sidechain)
    r["timestamp"] = iso(at)
    return r
}

private func setModified(_ url: URL, _ date: Date) throws {
    try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
}

@Suite struct ReplyCopyTests {
    @Test func theSameReplyInTwoFilesCountsOnce() throws {
        // A resumed or forked session starts a new transcript holding copies of earlier replies.
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("-p/a.jsonl", lines: [reply("m1", request: "r1", output: 10), reply("m2", request: "r2", output: 5)])
        try fx.write("-p/b.jsonl", lines: [reply("m1", request: "r1", output: 10), reply("m3", request: "r3", output: 7)])
        let s = ClaudeUsageScanner(root: fx.root).scan()
        #expect(s.today.output == 22)
        #expect(s.today.messages == 3)
    }

    @Test func aCopyWrittenAfterTheReplyClosedCountsNothingEvenAfterARelaunch() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let logs = try fx.dir("logs")
        let cache = fx.root.appendingPathComponent("cache.json")
        let twoHoursAgo = Date().addingTimeInterval(-2 * 3600)
        // Written two hours ago and untouched since, so the reply has closed (one read from a file still being written
        // stays open for an hour after it was read).
        let a = try fx.write("logs/-p/a.jsonl", lines: [reply("m1", request: "r1", at: twoHoursAgo, output: 10)])
        try setModified(a, twoHoursAgo)
        let first = ClaudeUsageScanner(root: logs, cache: cache)
        let before = first.scan()
        first.save()

        // Later, and after a relaunch, the session is resumed into a new file that copies the reply.
        try fx.write("logs/-p/b.jsonl", lines: [reply("m1", request: "r1", at: twoHoursAgo, output: 10), reply("m2", output: 3)])
        let relaunched = ClaudeUsageScanner(root: logs, cache: cache)
        let after = relaunched.scan()
        #expect(relaunched.copiesSkipped == 1)
        #expect(after.period(.week).totals.output == before.period(.week).totals.output + 3)
        #expect(after.period(.week).totals.messages == 2)
    }

    @Test func aFileRewrittenAfterAnHourIsNotCountedAgain() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let twoHoursAgo = Date().addingTimeInterval(-2 * 3600)
        let old = [reply("a", request: "ra", at: twoHoursAgo, output: 10), reply("b", request: "rb", at: twoHoursAgo, output: 20)]
        try fx.write("-p/s.jsonl", lines: old)
        let scanner = ClaudeUsageScanner(root: fx.root)
        #expect(scanner.scan().period(.week).totals.output == 30)
        // A sync tool or a restore truncates it, then it grows back with the same replies and one new one.
        try fx.write("-p/s.jsonl", lines: [old[0]])
        _ = scanner.scan()
        try fx.write("-p/s.jsonl", lines: old + [reply("c", request: "rc", output: 4)])
        let s = scanner.scan()
        #expect(s.period(.week).totals.output == 34)
        #expect(s.period(.week).totals.messages == 3)
    }

    @Test func aReplyStillStreamingInAnotherFileAddsOnlyItsGrowth() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("-p/a.jsonl", lines: [reply("m", request: "r", output: 10)])
        try fx.write("-p/b.jsonl", lines: [reply("m", request: "r", output: 40)])
        let s = ClaudeUsageScanner(root: fx.root).scan()
        #expect(s.today.output == 40)
        #expect(s.today.messages == 1)
    }

    @Test func aLaterLineOfAReplyStillCountsItsGrowthAfterARelaunch() throws {
        // A reply closes an hour after Dashbar read it, not an hour after the time written in its line.
        let fx = try Fixture(); defer { fx.remove() }
        let logs = try fx.dir("logs")
        let cache = fx.root.appendingPathComponent("cache.json")
        let twoHoursAgo = Date().addingTimeInterval(-2 * 3600)
        let file = try fx.write("logs/-p/a.jsonl", lines: [reply("R", request: "r", at: twoHoursAgo, output: 10)])
        let first = ClaudeUsageScanner(root: logs, cache: cache)
        #expect(first.scan().period(.week).totals.output == 10)
        first.save()
        try fx.append(file, lines: [reply("R", request: "r", at: twoHoursAgo, output: 40)])
        let relaunched = ClaudeUsageScanner(root: logs, cache: cache).scan().period(.week).totals
        #expect(relaunched.output == 40)
        #expect(relaunched.messages == 1)
        // And without a relaunch.
        let s = first.scan().period(.week).totals
        #expect(s.output == 40)
        #expect(s.messages == 1)
    }

    @Test func theLedgerSurvivesSavingAndForgetsRepliesOlderThanTheWindow() throws {
        var ledger = ReplyLedger()
        let now = Date()
        _ = ledger.count(TokenTotals(output: 5, messages: 1), key: "new|r", at: now)
        _ = ledger.count(TokenTotals(output: 5, messages: 1), key: "hour|r", at: now.addingTimeInterval(-2 * 3600))
        _ = ledger.count(TokenTotals(output: 5, messages: 1), key: "old|r", at: now.addingTimeInterval(-40 * 86_400))
        let data = try JSONEncoder().encode(ledger)
        var back = try JSONDecoder().decode(ReplyLedger.self, from: data)
        #expect(back == ledger)
        back.prune(now: now)
        #expect(back.open.count == 1)          // only the reply under an hour old stays open to growth
        #expect(back.counted.count == 2)       // the 40-day-old one is past the window
        #expect(back.count(TokenTotals(output: 5, messages: 1), key: "hour|r", at: now).copy)
        #expect(ReplyLedger.hash("m|r") == ReplyLedger.hash("m|r"))
        #expect(ReplyLedger.hash("m|r") != ReplyLedger.hash("m|s"))
    }
}

@Suite struct OldLineTests {
    @Test func linesOlderThanTheWindowAreSkippedBeforeParsing() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let now = Date()
        // A long-running transcript, still written today, that began 40 days ago.
        var lines = (0..<5).map { reply("old\($0)", request: "o\($0)", at: now.addingTimeInterval(-40 * 86_400), output: 100) }
        lines.append(reply("week", request: "w", at: now.addingTimeInterval(-5 * 86_400), output: 7))
        lines.append(reply("today", request: "t", at: now, output: 3))
        // An old timestamp inside a tool's input doesn't hide the line's own, recent one.
        var nested = reply("nested", request: "n", at: now, output: 2)
        nested["message"] = (nested["message"] as! [String: Any]).merging(
            ["content": [["type": "tool_use", "input": ["timestamp": iso(now.addingTimeInterval(-90 * 86_400))]]]]) { $1 }
        lines.append(nested)
        try fx.write("-p/s.jsonl", lines: lines)
        let scanner = ClaudeUsageScanner(root: fx.root)
        let s = scanner.scan()
        #expect(scanner.oldLinesSkipped == 5)
        #expect(s.today.output == 5)
        #expect(s.period(.week).totals.output == 12)
        #expect(s.history.days.reduce(0) { $0 + $1.tokens } == 12)
    }

    @Test func aLineWhoseTimestampIsntADateIsStillRead() {
        let cutoff = JSONLTail.dayPrefix(Date())
        #expect(JSONLTail.isDated(Data(#"{"timestamp":"2001-01-01T00:00:00Z","x":1}"#.utf8), before: cutoff))
        #expect(!JSONLTail.isDated(Data(#"{"timestamp":"yesterday","x":1}"#.utf8), before: cutoff))
        #expect(!JSONLTail.isDated(Data(#"{"time":"2001-01-01T00:00:00Z"}"#.utf8), before: cutoff))
        #expect(!JSONLTail.isDated(Data(#"{"a":{"timestamp":"2001-01-01"},"timestamp":"2999-01-01T00:00:00Z"}"#.utf8), before: cutoff))
        #expect(!JSONLTail.isDated(Data(#"{"timestamp":"2001-01"#.utf8), before: cutoff))
    }

    @Test func aRenamedRecordInSpacedJSONStillRaisesTheWarning() throws {
        // The tighter needles must not turn a format change into a quiet zero: no "output_tokens", JSON written with spaces.
        let fx = try Fixture(); defer { fx.remove() }
        let url = fx.root.appendingPathComponent("-p/s1.jsonl")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = (0..<25).map { #"{"type": "assistant", "timestamp": "\#(Fixture.now)", "message": {"id": "n\#($0)", "tokenUsage": {"out": 1}}}"# }
            .joined(separator: "\n") + "\n"
        try text.write(to: url, atomically: true, encoding: .utf8)
        let s = ClaudeUsageScanner(root: fx.root).scan()
        #expect(s.warning?.contains("Claude Code") == true)
        #expect(s.today.total == 0)
    }
}

// MARK: - A format change shows the warning, never a silent zero; healthy logs never do

@Suite struct UsageFormatTests {
    private func scan(_ lines: [[String: Any]]) throws -> UsageSummary {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("-p/s.jsonl", lines: lines)
        return ClaudeUsageScanner(root: fx.root).scan()
    }

    @Test func renamedUsageFieldsRaiseTheWarning() throws {
        let lines: [[String: Any]] = (0..<25).map { i in
            ["type": "assistant", "timestamp": Fixture.now, "requestId": "r\(i)",
             "message": ["id": "m\(i)", "model": "claude-opus-5-5", "usage": ["inputTokens": 3, "outputTokens": 10]]]
        }
        let s = try scan(lines)
        #expect(s.warning?.contains("Claude Code") == true)
        #expect(s.today.total == 0)
    }

    @Test func aRenamedOrReshapedTimestampRaisesTheWarning() throws {
        for reshape in [{ (r: inout [String: Any]) in r["time"] = r.removeValue(forKey: "timestamp") },
                        { (r: inout [String: Any]) in r["timestamp"] = 1_765_800_000 },
                        { (r: inout [String: Any]) in r["timestamp"] = "15/12/2026 10:00" }] {
            let lines: [[String: Any]] = (0..<25).map { i in
                var r = Fixture.claude(id: "m\(i)", request: "r\(i)", output: 10)
                reshape(&r)
                return r
            }
            #expect(try scan(lines).warning?.contains("Claude Code") == true)
        }
    }

    @Test func recordsThatLegitimatelyCarryNoUsageDontRaiseIt() throws {
        var lines: [[String: Any]] = []
        for i in 0..<25 {
            // Synthetic replies (an interruption, an API error), with zeroed usage or none at all.
            lines.append(["type": "assistant", "timestamp": Fixture.now, "isApiErrorMessage": true,
                          "message": ["id": "syn\(i)", "model": "<synthetic>", "role": "assistant",
                                      "usage": ["input_tokens": 0, "output_tokens": 0,
                                                "cache_creation_input_tokens": 0, "cache_read_input_tokens": 0]]])
            lines.append(["type": "assistant", "timestamp": Fixture.now,
                          "message": ["id": "syn-empty\(i)", "model": "<synthetic>", "role": "assistant", "usage": [String: Any]()]])
            // A user line carrying a subagent's result, its usage inside.
            lines.append(["type": "user", "timestamp": Fixture.now, "message": ["role": "user", "content": "result"],
                          "toolUseResult": ["usage": ["input_tokens": 4, "output_tokens": 9]]])
            // A progress line with a subagent's assistant message nested in it.
            lines.append(["type": "progress", "timestamp": Fixture.now,
                          "data": ["message": ["type": "assistant", "timestamp": Fixture.now,
                                               "message": ["id": "p\(i)", "usage": ["input_tokens": 1, "output_tokens": 2]]]]])
            lines.append(["type": "summary", "summary": "the assistant", "leafUuid": "u\(i)"])
            lines.append(["type": "system", "timestamp": Fixture.now, "content": "\"output_tokens\" mentioned"])
        }
        let s = try scan(lines)
        #expect(s.warning == nil)
        #expect(s.today.total == 0)
        // Real replies among them, with and without an id or request id, and one that wrote nothing.
        var mixed = lines
        mixed.append(Fixture.claude(id: "real", output: 7))
        var noId = Fixture.claude(id: "x", output: 3)
        noId["message"] = (noId["message"] as! [String: Any]).filter { $0.key != "id" }
        noId["requestId"] = nil
        mixed.append(noId)
        mixed.append(Fixture.claude(id: "zero", output: 0))
        let m = try scan(mixed)
        #expect(m.warning == nil)
        #expect(m.today.output == 10)
    }
}

// MARK: - Saved progress: written only when the ledger changed, never ahead of it

@Suite struct UsageSaveTests {
    @Test func nothingNewInTheLedgerWritesNothingAndARelaunchCountsNothingTwice() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let logs = try fx.dir("logs")
        let cache = fx.root.appendingPathComponent("cache.json")
        let twoHoursAgo = Date().addingTimeInterval(-2 * 3600)
        let a = try fx.write("logs/-p/a.jsonl", lines: [reply("m1", request: "r1", at: twoHoursAgo, output: 10)])
        try setModified(a, twoHoursAgo)
        let scanner = ClaudeUsageScanner(root: logs, cache: cache)
        let before = scanner.scan().period(.week).totals
        scanner.save()
        let saved = try Data(contentsOf: cache)

        // New lines that add nothing: a copy of the closed reply, a synthetic record, a reply that wrote nothing new.
        let b = try fx.write("logs/-p/b.jsonl", lines: [reply("m1", request: "r1", at: twoHoursAgo, output: 10),
                                                       reply("syn", at: twoHoursAgo, output: 5, model: "<synthetic>")])
        try setModified(b, twoHoursAgo)
        #expect(scanner.scan().period(.week).totals == before)
        scanner.save()
        #expect(try Data(contentsOf: cache) == saved)   // not encoded and written again

        // The saved offsets are behind the lines just read: a relaunch reads them again and they still add nothing.
        let relaunched = ClaudeUsageScanner(root: logs, cache: cache)
        #expect(relaunched.scan().period(.week).totals == before)

        // A new reply is a change, and is saved.
        try fx.append(b, lines: [reply("m2", request: "r2", output: 3)])
        _ = scanner.scan()
        scanner.save()
        #expect(try Data(contentsOf: cache) != saved)
        #expect(ClaudeUsageScanner(root: logs, cache: cache).scan().period(.week).totals.output == 13)
    }

    @Test func savingWaitsOutItsIntervalButAQuitSavesAtOnce() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let logs = try fx.dir("logs")
        let cache = fx.root.appendingPathComponent("cache.json")
        let file = try fx.write("logs/-p/a.jsonl", lines: [reply("m1", request: "r1", output: 10)])
        let scanner = ClaudeUsageScanner(root: logs, cache: cache)
        _ = scanner.scan()
        scanner.save(atMostEvery: 300)                  // the first save is never held back
        let first = try Data(contentsOf: cache)
        try fx.append(file, lines: [reply("m2", request: "r2", output: 3)])
        _ = scanner.scan()
        scanner.save(atMostEvery: 300)
        #expect(try Data(contentsOf: cache) == first)    // too soon: kept for later, as one consistent snapshot
        #expect(ClaudeUsageScanner(root: logs, cache: cache).scan().today.output == 13)   // nothing lost, nothing twice
        scanner.save()
        #expect(try Data(contentsOf: cache) != first)
    }
}

@Suite struct ProgressiveScanTests {
    /// Three transcripts: today's, one from three days ago and one from ten days ago, each modified when it was written.
    private func threeFiles(_ fx: Fixture, under dir: String = "") throws -> (today: Int, week: Int) {
        let now = Date()
        let t = try fx.write(dir + "-p/today.jsonl", lines: [reply("t1", request: "a", output: 3), reply("t2", request: "b", output: 4)])
        let d3 = now.addingTimeInterval(-3 * 86_400), d10 = now.addingTimeInterval(-10 * 86_400)
        let f3 = try fx.write(dir + "-p/three.jsonl", lines: [reply("m3", request: "c", at: d3, output: 20)])
        let f10 = try fx.write(dir + "-q/ten.jsonl", lines: [reply("m10", request: "d", at: d10, output: 100)])
        try setModified(t, now); try setModified(f3, d3); try setModified(f10, d10)
        return (7, 27)
    }

    @Test func newestFilesComeFirstAndEachPartialSaysWhatIsFinal() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let expected = try threeFiles(fx)
        let scanner = ClaudeUsageScanner(root: fx.root)
        scanner.progressEvery = 0
        var partials: [UsageSummary] = []
        let final = scanner.scan(progress: { partials.append($0) })
        // One after each file but the last.
        #expect(partials.count == 2)
        #expect(partials.allSatisfy { $0.scanning })
        // Today's file was read first: its figure is already the final one, and said to be final from before today.
        #expect(partials[0].today == final.today)
        #expect(partials[0].today.output == expected.today)
        #expect(partials[0].finalSince.map { $0 < Calendar.current.startOfDay(for: Date()) } == true)
        #expect(partials[1].period(.week).totals.output == expected.week)
        #expect(partials[1].finalSince! < partials[0].finalSince!)
        #expect(!final.scanning && final.finalSince == nil)
        #expect(final.period(.fortnight).totals.output == 127)
        #expect(scanner.finalSince == .distantPast)
    }

    @Test func quittingPartWayResumesFromTheSavedProgress() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let logs = try fx.dir("logs")
        _ = try threeFiles(fx, under: "logs/")
        let cache = fx.root.appendingPathComponent("cache.json")
        let scanner = ClaudeUsageScanner(root: logs, cache: cache)
        scanner.progressEvery = 0
        scanner.saveEvery = 0
        var resumed: [UsageSummary] = []
        var pendingAtRelaunch: [Date] = []
        let final = scanner.scan(progress: { _ in
            // What a relaunch would find if the app quit here: the progress saved after the file before.
            guard FileManager.default.fileExists(atPath: cache.path) else { return }
            let relaunched = ClaudeUsageScanner(root: logs, cache: cache)
            pendingAtRelaunch.append(relaunched.finalSince)
            resumed.append(relaunched.scan())
        })
        #expect(!resumed.isEmpty)
        #expect(pendingAtRelaunch.allSatisfy { $0 > .distantPast && $0 < .distantFuture })
        for r in resumed {
            #expect(r.period(.fortnight).totals == final.period(.fortnight).totals)   // nothing lost, nothing twice
        }
    }

    /// The reviewer's case: reply R in the newest file at output 10, and in an older file at 10 then 40. `live`: the files
    /// were just written (R's own timestamp two hours old); else nobody has touched them for hours.
    private func copiedReply(_ fx: Fixture, live: Bool) throws -> URL {
        let logs = try fx.dir("logs")
        let now = Date()
        let at = now.addingTimeInterval(live ? -2 * 3600 : -6 * 3600)
        let a = try fx.write("logs/-p/a.jsonl", lines: [reply("R", request: "r", at: at, output: 10),
                                                       reply("X", request: "x", at: at, output: 1)])
        let b = try fx.write("logs/-p/b.jsonl", lines: [reply("R", request: "r", at: at, output: 10),
                                                       reply("R", request: "r", at: at, output: 40)])
        let c = try fx.write("logs/-q/c.jsonl", lines: [reply("Z", request: "z", at: at, output: 100)])
        let base = live ? now : now.addingTimeInterval(-3 * 3600)
        try setModified(a, base); try setModified(b, base.addingTimeInterval(-60)); try setModified(c, base.addingTimeInterval(-120))
        return logs
    }

    @Test(arguments: [true, false])
    func aResumedScanMatchesAnUninterruptedOneWhenAReplyIsInTwoFiles(live: Bool) throws {
        let fx = try Fixture(); defer { fx.remove() }
        let logs = try copiedReply(fx, live: live)
        let uninterrupted = ClaudeUsageScanner(root: logs).scan().period(.week).totals
        let cache = fx.root.appendingPathComponent("cache.json")
        let scanner = ClaudeUsageScanner(root: logs, cache: cache)
        scanner.progressEvery = 0
        scanner.saveEvery = 0
        var resumed: [TokenTotals] = []
        let final = scanner.scan(progress: { _ in
            guard FileManager.default.fileExists(atPath: cache.path) else { return }
            resumed.append(ClaudeUsageScanner(root: logs, cache: cache).scan().period(.week).totals)
        })
        #expect(!resumed.isEmpty)
        #expect(final.period(.week).totals == uninterrupted)
        for r in resumed { #expect(r == uninterrupted) }
        // Files still being written: the reply's largest usage counts once. Files quiet for hours: the reply as the newest
        // file holds it, its other copies ignored (only replies still open to growth keep their usage).
        #expect(uninterrupted.output == (live ? 141 : 111))
        #expect(uninterrupted.messages == 3)
    }

    @Test func anIncrementalScanWithNothingNewDoesNotReportProgress() throws {
        let fx = try Fixture(); defer { fx.remove() }
        _ = try threeFiles(fx)
        let scanner = ClaudeUsageScanner(root: fx.root)
        _ = scanner.scan()
        scanner.progressEvery = 0
        var calls = 0
        let s = scanner.scan(progress: { _ in calls += 1 })
        #expect(calls == 0)
        #expect(!s.scanning)
    }

    @Test func accountsCombineAsScanningUntilEachIsDone() {
        var a = UsageBook(), b = UsageBook()
        a.add(TokenTotals(output: 5, messages: 1), at: Date(), model: "m", project: "p")
        b.add(TokenTotals(output: 7, messages: 1), at: Date(), model: "m", project: "p")
        var partial = a.summary(found: true)
        partial.scanning = true
        partial.finalSince = Date().addingTimeInterval(-86_400)
        let done = b.summary(found: true)
        let both = Worker.combined([(a, partial), (b, done)])
        #expect(both.scanning)
        #expect(both.finalSince == partial.finalSince)
        #expect(both.today.output == 12)
        let finished = Worker.combined([(a, a.summary(found: true)), (b, done)])
        #expect(!finished.scanning && finished.finalSince == nil)
    }
}

// MARK: - The same totals as the scanner before these changes

/// The scanner as it was before: every needle-matching line parsed with JSONSerialization, de-duplicated per file.
/// Kept here only to prove the new scanner's totals match it wherever no reply appears in two files.
private func referenceBook(_ root: URL) -> UsageBook {
    var book = UsageBook()
    let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!
    for case let url as URL in en where url.pathExtension == "jsonl" {
        var seen: [String: TokenTotals] = [:]
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        for line in text.split(separator: "\n") where line.contains("\"output_tokens\"") || line.contains("\"assistant\"") {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let msg = obj["message"] as? [String: Any], let u = msg["usage"] as? [String: Any],
                  obj["type"] as? String == "assistant", let ts = obj["timestamp"] as? String, let date = Date.fromISO(ts) else { continue }
            let model = msg["model"] as? String ?? "unknown"
            if model == "<synthetic>" { continue }
            let t = TokenTotals(input: u["input_tokens"] as? Int ?? 0, output: u["output_tokens"] as? Int ?? 0,
                                cacheRead: u["cache_read_input_tokens"] as? Int ?? 0,
                                cacheWrite: u["cache_creation_input_tokens"] as? Int ?? 0, messages: 1)
            let key = "\(msg["id"] as? String ?? UUID().uuidString)|\(obj["requestId"] as? String ?? "")"
            let old = seen[key] ?? TokenTotals()
            let delta = t.growth(since: old)
            seen[key] = t.fieldMax(old)
            let project = (obj["cwd"] as? String).map(Fmt.project(fromCwd:)) ?? "unknown"
            let cost = Pricing.cost(delta, model: model, promptTokens: t.input + t.cacheRead + t.cacheWrite)
            let subagent = obj["isSidechain"] as? Bool == true || url.path.contains("/subagents/")
            book.add(delta, at: date, model: Fmt.model(model), project: project, session: obj["sessionId"] as? String, cost: cost,
                     subagent: subagent)
        }
    }
    book.prune()
    return book
}

@Suite struct SameTotalsTests {
    /// A month and a half of invented transcripts: streamed replies, subagents, synthetic and user lines, junk lines and
    /// lines past the window, across several files. Seeded, so every run builds the same logs.
    private func writeLogs(_ fx: Fixture, copies: Bool) throws -> Int {
        var rng = SeededRandom(seed: 42)
        let now = Date()
        var copied = 0
        var copyable: [[String: Any]] = []
        for f in 0..<12 {
            var lines: [[String: Any]] = []
            for m in 0..<40 {
                let at = now.addingTimeInterval(-Double(rng.next(upTo: 45 * 24)) * 3600 - Double(rng.next(upTo: 3600)))
                let id = "f\(f)m\(m)", output = rng.next(upTo: 900) + 1, input = rng.next(upTo: 50)
                let cwd = ["/Users/x/dev/app", "/Users/x/dev/site", "/Users/x/dev/tool"][rng.next(upTo: 3)]
                let model = ["claude-opus-5-5", "claude-sonnet-5", "claude-haiku-4-5"][rng.next(upTo: 3)]
                // Streamed: the same reply once per content block, usage growing.
                let blocks = rng.next(upTo: 3) + 1
                for b in 0..<blocks {
                    lines.append(reply(id, request: "r\(id)", at: at, output: output * (b + 1) / blocks, input: input,
                                       cacheRead: rng.next(upTo: 5000), cwd: cwd, model: model))
                }
                let lastBlock = lines[lines.count - 1]
                if m % 7 == 0 { lines.append(reply("syn\(id)", at: at, output: 999, model: "<synthetic>")) }
                if m % 5 == 0 {
                    lines.append(["type": "user", "timestamp": iso(at), "message": ["role": "user", "content": "ask the assistant"]])
                }
                if m % 3 == 0, at > now.addingTimeInterval(-25 * 86_400) { copyable.append(lastBlock) }
            }
            try fx.write(f % 4 == 0 ? "-p/s\(f)/subagents/agent-\(f).jsonl" : "-p/s\(f).jsonl", lines: lines)
            if f % 3 == 0 {
                let url = fx.root.appendingPathComponent(f % 4 == 0 ? "-p/s\(f)/subagents/agent-\(f).jsonl" : "-p/s\(f).jsonl")
                let h = try FileHandle(forWritingTo: url)
                try h.seekToEnd()
                h.write(Data("not json, but \"assistant\" and \"output_tokens\"\n".utf8))
                try h.close()
            }
        }
        if copies {
            // A resumed session's file: copies of earlier replies, each its last (largest) content block.
            copied = copyable.reduce(0) { $0 + (((($1["message"] as! [String: Any])["usage"] as! [String: Any])["output_tokens"] as! Int)) }
            try fx.write("-p/resumed.jsonl", lines: copyable)
        }
        return copied
    }

    private func outputByDay(_ book: UsageBook) -> [String: TokenTotals] { book.days.mapValues(\.totals) }

    @Test func totalsMatchTheOldScannerWhereNoReplyIsCopied() throws {
        let fx = try Fixture(); defer { fx.remove() }
        _ = try writeLogs(fx, copies: false)
        let scanner = ClaudeUsageScanner(root: fx.root)
        let summary = scanner.scan()
        let new = scanner.currentBook, old = referenceBook(fx.root)
        #expect(!old.days.isEmpty)
        #expect(outputByDay(new) == outputByDay(old))
        #expect(new.days.mapValues(\.byModel) == old.days.mapValues(\.byModel))
        #expect(new.days.mapValues(\.byProject) == old.days.mapValues(\.byProject))
        #expect(new.days.mapValues(\.subagentTokens) == old.days.mapValues(\.subagentTokens))
        for (day, d) in old.days {
            #expect(abs(d.costByModel.values.reduce(0, +) - (new.days[day]?.costByModel.values.reduce(0, +) ?? 0)) < 1e-6)
        }
        #expect(scanner.oldLinesSkipped > 0)
        #expect(summary.warning == nil)
    }

    @Test func copiesInAResumedFileAreTheOnlyDifference() throws {
        let fx = try Fixture(); defer { fx.remove() }
        let copied = try writeLogs(fx, copies: true)
        #expect(copied > 0)
        let new = ClaudeUsageScanner(root: fx.root)
        _ = new.scan()
        let newTotal = new.currentBook.days.values.reduce(0) { $0 + $1.totals.output }
        let oldTotal = referenceBook(fx.root).days.values.reduce(0) { $0 + $1.totals.output }
        #expect(oldTotal - newTotal == copied)
    }
}

/// A small deterministic generator (SplitMix64), so the invented logs are the same on every run.
private struct SeededRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next(upTo n: Int) -> Int {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Int((z ^ (z >> 31)) % UInt64(n))
    }
}

// MARK: - A limit past its reset

@Suite struct ResetLimitPaceTests {
    @Test func aLimitPastItsResetIsNotUsedUp() {
        let now = Date()
        let reset = RateLimit(label: "5-hour", usedPercent: 100, resetsAt: now.addingTimeInterval(-60), window: 5 * 3600)
        #expect(reset.pace(now: now) == nil)
        #expect(reset.paceMark(now: now) == nil)
        let atReset = RateLimit(label: "5-hour", usedPercent: 100, resetsAt: now, window: 5 * 3600)
        #expect(atReset.pace(now: now) == nil)
        let running = RateLimit(label: "5-hour", usedPercent: 100, resetsAt: now.addingTimeInterval(600), window: 5 * 3600)
        #expect(running.pace(now: now) == .usedUp)
        // A cap with no reset time (extra usage) is still used up.
        #expect(RateLimit(label: "Extra usage", usedPercent: 100, resetsAt: nil).pace(now: now) == .usedUp)
        // Under the cap, past the reset: no projection either.
        let past = RateLimit(label: "Weekly", usedPercent: 80, resetsAt: now.addingTimeInterval(-1), window: 7 * 86_400)
        #expect(past.pace(now: now) == nil)
    }
}

// MARK: - Reading transcript timestamps without a date formatter

@Suite struct TimestampTests {
    @Test func theFastReadingMatchesTheFormatter() {
        var rng = SeededRandom(seed: 7)
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        f.timeZone = TimeZone(identifier: "UTC")
        for _ in 0..<2_000 {
            let date = Date(timeIntervalSince1970: Double(rng.next(upTo: 4_000_000_000)) + Double(rng.next(upTo: 1000)) / 1000)
            let text = f.string(from: date)
            let fast = ClaudeUsageScanner.date(text), slow = Date.fromISO(text)
            #expect(fast != nil && slow != nil && abs(fast!.timeIntervalSince(slow!)) < 1e-6, "\(text)")
        }
        for text in ["2024-02-29T23:59:59Z", "2026-12-31T00:00:00.000Z", "2000-03-01T12:00:00.5Z", "2026-11-14T10:22:33+01:00",
                     "2026-11-14T10:22:33.123456Z"] {
            let fast = ClaudeUsageScanner.date(text), slow = Date.fromISO(text)
            #expect((fast == nil) == (slow == nil), "\(text)")
            if let fast, let slow { #expect(abs(fast.timeIntervalSince(slow)) < 1e-6, "\(text)") }
        }
        // Shapes it can't be: left to the formatter, which refuses them too.
        for text in ["2026-02-30T00:00:00Z", "2026-13-01T00:00:00Z", "2026-11-14 10:22:33Z", "yesterday", ""] {
            #expect(ClaudeUsageScanner.date(text) == Date.fromISO(text), "\(text)")
        }
    }
}

@Suite struct NeedleTests {
    private func occurs(_ needle: JSONLTail.Needle, _ text: String) -> Bool {
        let bytes = Array(text.utf8)
        return bytes.withUnsafeBufferPointer { needle.occurs(in: $0.baseAddress!, count: $0.count) }
    }

    @Test func needlesFindWhatRangeOfWouldAndNothingElse() {
        let plain = JSONLTail.Needle("\"output_tokens\"")
        #expect(occurs(plain, #"{"usage":{"output_tokens":5}}"#))
        #expect(occurs(plain, #""output_tokens""#))
        #expect(!occurs(plain, #"{"output_token":5}"#))
        #expect(!occurs(plain, ""))
        let typed = JSONLTail.Needle("assistant\"", after: ["\"type\":\"", "\"type\": \""])
        #expect(occurs(typed, #"{"type":"assistant","x":1}"#))
        #expect(occurs(typed, #"{"type": "assistant"}"#))
        #expect(occurs(typed, #"{"role":"assistant","text":"x","type":"assistant"}"#))   // a later occurrence counts
        #expect(!occurs(typed, #"{"role":"assistant"}"#))
        #expect(!occurs(typed, #"{"text":"ask the assistant"}"#))
        #expect(!occurs(typed, #"assistant""#))
        // Against Foundation's search, on many made-up lines.
        var rng = SeededRandom(seed: 3)
        let alphabet = Array("\"_:otpuesn ky{}a".utf8)
        for _ in 0..<3_000 {
            let line = Data((0..<rng.next(upTo: 60)).map { _ in alphabet[rng.next(upTo: alphabet.count)] })
            let text = String(decoding: line, as: UTF8.self)
            let n = JSONLTail.Needle("\"out")
            #expect(occurs(n, text) == (line.range(of: Data("\"out".utf8)) != nil), "\(text)")
        }
    }
}
