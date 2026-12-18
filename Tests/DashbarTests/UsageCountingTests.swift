import Foundation
import Testing
@testable import Dashbar

/// How Claude Code advisor calls and Codex's per-request ledger, forks, resumed sessions, compaction and service
/// tiers are counted. Every log here is a fixture.

// MARK: - Claude Code advisor calls

@Suite struct ClaudeAdvisorTests {
    private func reply(id: String, output: Int, advisorOutput: Int) -> [String: Any] {
        var line = Fixture.claude(id: id, request: "r-\(id)", input: 10, output: output)
        var message = line["message"] as! [String: Any]
        var usage = message["usage"] as! [String: Any]
        usage["iterations"] = [
            ["type": "message", "input_tokens": 10, "output_tokens": output],
            ["type": "advisor_message", "model": "claude-fable-5-2", "input_tokens": 2_000, "output_tokens": advisorOutput,
             "cache_read_input_tokens": 500, "cache_creation_input_tokens": 0],
        ] as [Any]
        message["usage"] = usage
        line["message"] = message
        return line
    }

    @Test func advisorCallsAreBookedUnderTheirOwnModelOnce() throws {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("-Users-x-dev-app/s1.jsonl", lines: [
            reply(id: "m1", output: 40, advisorOutput: 300),
            reply(id: "m1", output: 40, advisorOutput: 300),   // the same reply, written again for another block
        ])
        let s = ClaudeUsageScanner(root: fx.root).scan()
        #expect(s.today.input == 2_010)
        #expect(s.today.output == 340)
        #expect(s.today.cacheRead == 500)
        #expect(s.today.messages == 1)          // the advisor is part of the same reply
        let fable = try #require(s.topModels.first { $0.name == Fmt.model("claude-fable-5-2") })
        #expect(fable.value == 2_800)
        #expect(fable.cost != nil)
        #expect(s.topModels.contains { $0.name == Fmt.model("claude-opus-5-5") && $0.value == 50 })
    }
}

// MARK: - Codex

@Suite struct CodexCountingTests {
    private static let start = Date().addingTimeInterval(-3_600)

    private func at(_ seconds: Double) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: Self.start.addingTimeInterval(seconds))
    }

    private func usage(_ input: Int, cached: Int = 0, output: Int) -> [String: Any] {
        ["input_tokens": input, "cached_input_tokens": cached, "cache_write_input_tokens": 0, "output_tokens": output,
         "reasoning_output_tokens": 0, "total_tokens": input + output]
    }

    private func meta(_ t: Double, forkedFrom: String? = nil) -> [String: Any] {
        var payload: [String: Any] = ["id": "child", "cwd": "/Users/x/dev/api"]
        if let forkedFrom { payload["forked_from_id"] = forkedFrom }
        return ["timestamp": at(t), "type": "session_meta", "payload": payload]
    }

    private func turn(_ t: Double, model: String = "gpt-5.4") -> [String: Any] {
        ["timestamp": at(t), "type": "turn_context", "payload": ["model": model, "turn_id": "t"]]
    }

    private func record(_ t: Double, id: String?, last: [String: Any], thread: [String: Any]) -> [String: Any] {
        var payload: [String: Any] = ["usage": last, "thread_token_usage": thread]
        if let id { payload["response_id"] = id }
        return ["timestamp": at(t), "type": "token_usage_record", "payload": payload]
    }

    private func snapshot(_ t: Double, last: [String: Any]?, total: [String: Any]) -> [String: Any] {
        var info: [String: Any] = ["total_token_usage": total]
        if let last { info["last_token_usage"] = last }
        return ["timestamp": at(t), "type": "event_msg", "payload": ["type": "token_count", "info": info]]
    }

    private func tier(_ t: Double, _ name: String) -> [String: Any] {
        ["timestamp": at(t), "type": "event_msg",
         "payload": ["type": "thread_settings_applied", "thread_settings": ["service_tier": name]]]
    }

    private func scan(_ lines: [[String: Any]]) throws -> (UsageSummary, DayUsage) {
        let fx = try Fixture(); defer { fx.remove() }
        try fx.write("2026/12/15/rollout-1.jsonl", lines: lines)
        let scanner = CodexUsageScanner(root: fx.root)
        let s = scanner.scan()
        let day = scanner.currentBook.days.values.reduce(into: DayUsage()) { all, d in
            all.totals.add(d.totals)
            for (k, v) in d.costByModel { all.costByModel[k, default: 0] += v }
            for (k, v) in d.unpricedByModel { all.unpricedByModel[k, default: 0] += v }
        }
        return (s, day)
    }

    @Test func eachRequestIsCountedOnceFromTheLedger() throws {
        // As Codex writes it today: the request's record, then a snapshot with the same numbers.
        let (_, day) = try scan([
            meta(0), turn(1),
            record(10, id: "resp-1", last: usage(1_000, cached: 400, output: 100), thread: usage(1_000, cached: 400, output: 100)),
            snapshot(10, last: usage(1_000, cached: 400, output: 100), total: usage(1_000, cached: 400, output: 100)),
            record(20, id: "resp-2", last: usage(500, output: 50), thread: usage(1_500, cached: 400, output: 150)),
            snapshot(20, last: usage(500, output: 50), total: usage(1_500, cached: 400, output: 150)),
        ])
        #expect(day.totals.input == 1_100)
        #expect(day.totals.cacheRead == 400)
        #expect(day.totals.output == 150)
        #expect(day.totals.messages == 2)
    }

    @Test func ledgerSpendingTheSnapshotsLeaveOutIsCounted() throws {
        // A compaction request has its own record, but the snapshot after it reports the smaller new context.
        let (_, day) = try scan([
            meta(0), turn(1),
            record(10, id: "resp-1", last: usage(1_000, output: 100), thread: usage(1_000, output: 100)),
            snapshot(10, last: usage(1_000, output: 100), total: usage(1_000, output: 100)),
            record(20, id: "compact", last: usage(900, output: 80), thread: usage(1_900, output: 180)),
            snapshot(21, last: usage(0, output: 0), total: usage(300, output: 0)),
        ])
        #expect(day.totals.input == 1_900)
        #expect(day.totals.output == 180)
    }

    @Test func historyAForkCopiedIsNotCountedAgain() throws {
        // The fork's file opens with its parent's history, restamped milliseconds apart.
        let (_, day) = try scan([
            meta(0, forkedFrom: "parent"),
            ["timestamp": at(0.01), "type": "session_meta", "payload": ["id": "parent", "cwd": "/Users/x/dev/other"]],
            turn(0.02),
            record(0.03, id: "parent-1", last: usage(5_000, output: 500), thread: usage(5_000, output: 500)),
            snapshot(0.04, last: usage(5_000, output: 500), total: usage(5_000, output: 500)),
            record(0.05, id: "parent-2", last: usage(5_000, output: 500), thread: usage(10_000, output: 1_000)),
            snapshot(0.06, last: usage(5_000, output: 500), total: usage(10_000, output: 1_000)),
            // The fork's own first request, seconds later.
            turn(8),
            record(12, id: "child-1", last: usage(700, output: 70), thread: usage(10_700, output: 1_070)),
            snapshot(12, last: usage(700, output: 70), total: usage(10_700, output: 1_070)),
        ])
        #expect(day.totals.input == 700)
        #expect(day.totals.output == 70)
        #expect(day.totals.messages == 1)
    }

    @Test func aForksOwnFirstRequestRightAfterTheForkIsCounted() throws {
        // As Codex 0.171 writes `codex exec fork <id> "…"` (checked 18 Dec 2026 with a throwaway CODEX_HOME and a
        // stand-in model server): no copied history, the fork's own request milliseconds after its `session_meta`, and
        // thread totals that start from the parent's (3,000 in the parent, then this request's 3,000).
        let (_, day) = try scan([
            meta(0, forkedFrom: "parent"), tier(0.001, "default"), tier(0.01, "default"), turn(0.015),
            record(0.028, id: "resp-3", last: usage(3_000, cached: 300, output: 30), thread: usage(6_000, cached: 600, output: 60)),
            snapshot(0.028, last: usage(3_000, cached: 300, output: 30), total: usage(6_000, cached: 600, output: 60)),
            tier(2.2, "default"), turn(2.21),
            record(2.225, id: "resp-4", last: usage(4_000, cached: 400, output: 40), thread: usage(10_000, cached: 1_000, output: 100)),
            snapshot(2.226, last: usage(4_000, cached: 400, output: 40), total: usage(10_000, cached: 1_000, output: 100)),
        ])
        #expect(day.totals.input == 6_300)
        #expect(day.totals.cacheRead == 700)
        #expect(day.totals.output == 70)
        #expect(day.totals.messages == 2)
    }

    @Test func forkedHistoryIsSkippedInOlderLogsWithOnlySnapshots() throws {
        let (s, day) = try scan([
            meta(0, forkedFrom: "parent"), turn(0.01),
            snapshot(0.02, last: usage(5_000, output: 500), total: usage(5_000, output: 500)),
            snapshot(0.03, last: usage(5_000, output: 500), total: usage(10_000, output: 1_000)),
            snapshot(9, last: usage(700, output: 70), total: usage(10_700, output: 1_070)),
        ])
        #expect(day.totals.input == 700)
        #expect(day.totals.output == 70)
        #expect(s.topProjects.first?.name == "api")   // the fork's own folder, not a copied ancestor's
    }

    @Test func aResumedSessionsRestartedCountsAreNotHidden() throws {
        // Older logs: snapshots only. Resumed in a new Codex process, the totals start again from that request.
        let (_, day) = try scan([
            meta(0), turn(1),
            snapshot(10, last: usage(4_000, output: 400), total: usage(4_000, output: 400)),
            snapshot(20, last: usage(4_000, output: 400), total: usage(8_000, output: 800)),
            turn(600),
            snapshot(610, last: usage(1_000, output: 100), total: usage(1_000, output: 100)),
            snapshot(620, last: usage(1_200, output: 120), total: usage(2_200, output: 220)),
        ])
        #expect(day.totals.input == 10_200)
        #expect(day.totals.output == 1_020)
        #expect(day.totals.messages == 4)
    }

    @Test func anOldSnapshotWrittenAgainIsSkipped() throws {
        let (_, day) = try scan([
            meta(0), turn(1),
            snapshot(10, last: usage(4_000, output: 400), total: usage(4_000, output: 400)),
            snapshot(20, last: usage(4_000, output: 400), total: usage(8_000, output: 800)),
            snapshot(10, last: usage(4_000, output: 400), total: usage(4_000, output: 400)),   // replayed, older
            snapshot(30, last: usage(1_000, output: 100), total: usage(9_000, output: 900)),
        ])
        #expect(day.totals.input == 9_000)
        #expect(day.totals.output == 900)
    }

    @Test func compactionsMarkerCountsNothingAndMovesTheBaseline() throws {
        let (_, day) = try scan([
            meta(0), turn(1),
            snapshot(10, last: usage(4_000, output: 400), total: usage(4_000, output: 400)),
            snapshot(20, last: usage(0, output: 0), total: usage(1_500, output: 0)),           // the new context's size
            snapshot(30, last: usage(1_600, output: 90), total: usage(3_100, output: 90)),
        ])
        #expect(day.totals.input == 5_600)
        #expect(day.totals.output == 490)
    }

    @Test func fastRequestsArePricedAtTheFastTier() throws {
        let request = usage(200_000, output: 20_000)   // under the 272K long-context line
        let standard = try scan([meta(0), turn(1), tier(2, "default"), record(10, id: "a", last: request, thread: request)]).1
        let fast = try scan([meta(0), turn(1), tier(2, "priority"), record(10, id: "a", last: request, thread: request)]).1
        let standardCost = try #require(standard.costByModel["gpt-5.4"])
        #expect(abs(standardCost - 0.8) < 1e-9)               // $0.50 input + $0.30 output
        #expect(abs((fast.costByModel["gpt-5.4"] ?? 0) - 1.6) < 1e-9)
    }

    @Test func ultrafastWithoutAPriceGetsNoEstimate() throws {
        let request = usage(1_000, output: 100)
        let day = try scan([meta(0), turn(1), tier(2, "ultrafast"), record(10, id: "a", last: request, thread: request)]).1
        #expect(day.costByModel["gpt-5.4"] == nil)
        #expect(day.unpricedByModel["gpt-5.4"] == 1_100)
    }
}
