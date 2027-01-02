import Foundation

struct TokenTotals: Equatable, Codable {
    var input = 0
    var output = 0
    var cacheRead = 0
    var cacheWrite = 0
    var messages = 0

    var total: Int { input + output + cacheRead + cacheWrite }

    mutating func add(_ o: TokenTotals) {
        input += o.input; output += o.output
        cacheRead += o.cacheRead; cacheWrite += o.cacheWrite
        messages += o.messages
    }

    /// Field-wise positive growth from `old` to `self` (for streamed/cumulative records).
    func growth(since old: TokenTotals) -> TokenTotals {
        TokenTotals(input: max(0, input - old.input), output: max(0, output - old.output),
                    cacheRead: max(0, cacheRead - old.cacheRead), cacheWrite: max(0, cacheWrite - old.cacheWrite),
                    messages: max(0, messages - old.messages))
    }

    func fieldMax(_ o: TokenTotals) -> TokenTotals {
        TokenTotals(input: max(input, o.input), output: max(output, o.output),
                    cacheRead: max(cacheRead, o.cacheRead), cacheWrite: max(cacheWrite, o.cacheWrite),
                    messages: max(messages, o.messages))
    }
}

struct DayUsage: Codable {
    var totals = TokenTotals()
    var byModel: [String: Int] = [:]
    var byProject: [String: Int] = [:]
    /// Estimated cost at API list prices (`Pricing`), US dollars.
    var costByModel: [String: Double] = [:]
    var costByProject: [String: Double] = [:]
    /// Tokens from models with no known price, which the cost leaves out.
    var unpricedByModel: [String: Int] = [:]
    /// The share of `totals` (and of the cost) that subagents used. Already counted above, never added again.
    var subagentTokens = 0
    var subagentCost: Double = 0
}

struct DayPoint: Identifiable, Equatable {
    let id: String
    let date: Date
    let tokens: Int
    let isToday: Bool
}

struct HourPoint: Identifiable, Equatable {
    let id: Date
    let tokens: Int
    let messages: Int
    let isNow: Bool
    var date: Date { id }
}

struct Ranked: Identifiable, Equatable {
    var id: String { name }
    let name: String
    let value: Int
    /// Estimated cost at API list prices; nil when none of its tokens has a known price.
    var cost: Double? = nil
}

/// The span the Usage tab shows: one choice, at the top of the tab, drives every tool's totals and chart.
enum UsagePeriod: Int, CaseIterable, Identifiable {
    case today, week, fortnight
    /// Where the choice is kept between launches.
    static let storageKey = "usagePeriod"
    var id: Int { rawValue }
    var short: String { ["Today", "7d", "14d"][rawValue] }
    var days: Int { [1, 7, 14][rawValue] }
    /// "today", "in 7 days": after a figure, as in "153M tokens today".
    var span: String { self == .today ? "today" : "in \(days) days" }
    /// An idle tool's one line: "No usage today", "No usage in 7 days".
    var noUsage: String { "No usage " + span }
    /// A usage card's headline, with its unit and span: "153M tokens today", "1.14B tokens in 7 days".
    func tokensLine(_ total: Int) -> String {
        Fmt.tokens(total) + " tokens " + span
    }
}

struct PeriodUsage: Equatable {
    var totals = TokenTotals()
    var models: [Ranked] = []
    var projects: [Ranked] = []
    /// Every model and project, largest first: `models` and `projects` are only each tool's top few, which can't be
    /// added across tools without leaving some of a project out.
    var allModels: [Ranked] = []
    var allProjects: [Ranked] = []
    /// Estimated cost at API list prices of the tokens whose model has a price.
    var cost: Double = 0
    /// Models (display names) whose tokens have no price, so `cost` leaves them out.
    var unpriced: [String] = []
    /// Of `totals` and `cost`, what subagents (Agent and Task tool runs) used.
    var subagentTokens = 0
    var subagentCost: Double = 0
}

struct UsageSummary: Equatable {
    var found = false
    /// Indexed by `UsagePeriod.rawValue`. Empty means only the single-day fields below are known.
    var periods: [PeriodUsage] = []
    var today = TokenTotals()
    var week = TokenTotals()
    var last14: [DayPoint] = []
    var topModels: [Ranked] = []
    var topProjects: [Ranked] = []
    var last24: [HourPoint] = []
    var tokens24 = 0
    var sessions24 = 0
    /// Sessions with usage since midnight (the same calendar day as `today`).
    var sessionsToday = 0
    /// The last 30 days, for the History page.
    var history = UsageHistory()
    /// Set when logs exist but none could be read, which usually means the format changed.
    var warning: String?
    /// Set when the figures read fine but some logs couldn't be: shown beside them, never instead of them.
    var gap: String?
    /// A scan is still reading (the first, over 30 days of logs): these are the figures so far, not the totals. Only
    /// what is dated on or after `finalSince` is final. Views should treat the summary as still loading.
    var scanning = false
    var finalSince: Date?

    static let empty = UsageSummary()

    func period(_ p: UsagePeriod) -> PeriodUsage {
        if periods.indices.contains(p.rawValue) { return periods[p.rawValue] }
        return PeriodUsage(totals: p == .today ? today : week, models: topModels, projects: topProjects)
    }
}

/// Day-bucketed token ledger shared by all agent scanners.
struct UsageBook: Codable {
    struct HourBucket: Codable {
        var tokens = 0
        var messages = 0
        var sessions = Set<String>()
    }

    /// Settable so `merge` (Accounts.swift) can add another account's ledger.
    var days: [String: DayUsage] = [:]
    var hours: [Date: HourBucket] = [:]

    private enum CodingKeys: String, CodingKey { case days, hours }

    static let dayKey: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// `cost` is the estimate for `t` at API list prices; nil means the model has no known price.
    mutating func add(_ t: TokenTotals, at date: Date, model: String, project: String, session: String? = nil,
                      cost: Double? = nil, subagent: Bool = false) {
        guard t.total > 0 || t.messages > 0 else { return }
        let key = Self.dayKey.string(from: date)
        var d = days[key] ?? DayUsage()
        d.totals.add(t)
        d.byModel[model, default: 0] += t.total
        d.byProject[project, default: 0] += t.total
        if let cost {
            d.costByModel[model, default: 0] += cost
            d.costByProject[project, default: 0] += cost
        } else if t.total > 0 {
            d.unpricedByModel[model, default: 0] += t.total
        }
        if subagent {
            d.subagentTokens += t.total
            d.subagentCost += cost ?? 0
        }
        days[key] = d

        let hour = Calendar.current.dateInterval(of: .hour, for: date)?.start ?? date
        var b = hours[hour] ?? HourBucket()
        b.tokens += t.total
        b.messages += t.messages
        if let session { b.sessions.insert(session) }
        hours[hour] = b
    }

    /// Drops buckets older than anything the panel shows, so the ledger stays a fixed size.
    mutating func prune(now: Date = Date()) {
        let cutoffDay = Self.dayKey.string(from: now.addingTimeInterval(-31 * 86_400))
        days = days.filter { $0.key >= cutoffDay }
        let cutoffHour = now.addingTimeInterval(-26 * 3_600)
        hours = hours.filter { $0.key >= cutoffHour }
    }

    func summary(found: Bool) -> UsageSummary {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var s = UsageSummary(found: found)
        for offset in (0..<14).reversed() {
            let date = cal.date(byAdding: .day, value: -offset, to: today)!
            let key = Self.dayKey.string(from: date)
            let d = days[key]
            s.last14.append(DayPoint(id: key, date: date, tokens: d?.totals.total ?? 0, isToday: offset == 0))
            if offset < 7, let d { s.week.add(d.totals) }
        }
        let t = days[Self.dayKey.string(from: today)] ?? DayUsage()
        s.today = t.totals
        s.topModels = t.byModel.sorted { $0.value > $1.value }.prefix(3).map { Ranked(name: $0.key, value: $0.value, cost: t.costByModel[$0.key]) }
        for p in UsagePeriod.allCases {
            var usage = PeriodUsage()
            var models: [String: Int] = [:], projects: [String: Int] = [:]
            var modelCost: [String: Double] = [:], projectCost: [String: Double] = [:], unpriced: Set<String> = []
            for offset in 0..<p.days {
                guard let date = cal.date(byAdding: .day, value: -offset, to: today),
                      let d = days[Self.dayKey.string(from: date)] else { continue }
                usage.totals.add(d.totals)
                usage.subagentTokens += d.subagentTokens
                usage.subagentCost += d.subagentCost
                for (k, v) in d.byModel { models[k, default: 0] += v }
                for (k, v) in d.byProject { projects[k, default: 0] += v }
                for (k, v) in d.costByModel { modelCost[k, default: 0] += v; usage.cost += v }
                for (k, v) in d.costByProject { projectCost[k, default: 0] += v }
                unpriced.formUnion(d.unpricedByModel.keys)
            }
            usage.unpriced = unpriced.sorted()
            usage.allModels = models.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { Ranked(name: $0.key, value: $0.value, cost: modelCost[$0.key]) }
            usage.allProjects = projects.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { Ranked(name: $0.key, value: $0.value, cost: projectCost[$0.key]) }
            usage.models = Array(usage.allModels.prefix(3))
            usage.projects = Array(usage.allProjects.prefix(4))
            s.periods.append(usage)
        }
        s.topProjects = t.byProject.sorted { $0.value > $1.value }.prefix(4).map { Ranked(name: $0.key, value: $0.value, cost: t.costByProject[$0.key]) }

        let nowHour = cal.dateInterval(of: .hour, for: Date())?.start ?? Date()
        var sessions = Set<String>(), sessionsToday = Set<String>()
        for offset in (0..<24).reversed() {
            let h = cal.date(byAdding: .hour, value: -offset, to: nowHour)!
            let b = hours[h]
            s.last24.append(HourPoint(id: h, tokens: b?.tokens ?? 0, messages: b?.messages ?? 0, isNow: offset == 0))
            if let b {
                sessions.formUnion(b.sessions); s.tokens24 += b.tokens
                if h >= today { sessionsToday.formUnion(b.sessions) }
            }
        }
        s.sessions24 = sessions.count
        s.sessionsToday = sessionsToday.count
        s.history = history()
        return s
    }
}

/// Reads JSONL files under a root incrementally: each pass only parses bytes appended since the last pass.
struct JSONLTail {
    /// One complete new line that contains a needle. `json` is nil when the line isn't a JSON object, which the
    /// scanners count against the log format rather than skipping silently.
    struct Line {
        let path: String
        /// The line's bytes, without its newline, for a scanner that decodes only the fields it needs.
        let bytes: Data
        /// The file was modified within `recentDays`: only these lines judge whether the format still reads,
        /// since old files keep whatever format they were written in.
        let recent: Bool
        /// The file's modification time: a file written within the last hour may still be getting a reply's later lines.
        var modified = Date.distantPast

        var json: [String: Any]? { try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] }
    }

    /// Where a scan has got to, after each file it reads.
    struct Progress {
        /// The modification time of the next file still to read, or nil once every file is read. Files are read newest
        /// first, so every line dated after it has been read already.
        let nextModified: Date?
        /// `offsets` as they stand, for saving progress part way (the scan is still changing `self`).
        let offsets: [String: UInt64]
    }

    let root: URL
    let needles: [Needle]
    var windowDays = 30
    var recentDays = 2.0
    /// Skip a line, before parsing it, when every `"timestamp":"` in it is dated well before the window
    /// (`windowDays` plus `oldLineMarginDays`). Only for logs whose lines count on their own (Claude Code's): a log with
    /// running totals or context carried from line to line (Codex's) needs its old lines read.
    var skipsOldLines = false
    /// Days beyond `windowDays` a line is still parsed, so a line in any day the ledger keeps (31 days, local time) is
    /// never skipped whatever the time zone. The ledger drops the extra days itself.
    static let oldLineMarginDays = 3
    /// Bytes consumed per file. Saved between launches so a restart only reads new lines.
    var offsets: [String: UInt64] = [:]
    /// Files that had new lines in the most recent scan.
    private(set) var changed: Set<String> = []
    /// Compressed logs (`.jsonl.zst`, which Codex can make of finished sessions) in the window at the last full walk that
    /// were never read while they were plain, so what they hold isn't counted.
    private(set) var unreadCompressed = 0
    /// Lines skipped for their date in the most recent scan (for the bench and tests).
    private(set) var skippedOld = 0

    init(root: URL, needles: [String]) {
        self.init(root: root, needles: needles.map { Needle($0) })
    }

    init(root: URL, needles: [Needle]) {
        self.root = root
        self.needles = needles
    }

    var exists: Bool { FileManager.default.fileExists(atPath: root.path) }

    private static let compressedSuffix = ".jsonl.zst"

    /// Calls `handle` for each new complete line containing any needle. A partial last line waits for its newline.
    /// Files are read newest first, so the latest figures are complete first, and `afterFile` is called after each file
    /// read, with the offsets of every file read so far already updated (a save from there resumes where it stopped).
    mutating func scan(_ handle: (Line) -> Void, afterFile: ((Progress) -> Void)? = nil) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                      options: [.skipsHiddenFiles]) else { return }
        let now = Date()
        let cutoff = now.addingTimeInterval(-Double(windowDays) * 86_400)
        var files: [(url: URL, mtime: Date, size: UInt64)] = []
        var compressed = Set<String>()   // as the plain paths they stand for
        for case let url as URL in en where url.pathExtension == "jsonl" || url.lastPathComponent.hasSuffix(Self.compressedSuffix) {
            if walkRoot == nil { walkRoot = Self.walkRoot(of: url.path, root: root.path, real: realRoot) }
            guard let rv = try? url.resourceValues(forKeys: Set(keys)),
                  let mtime = rv.contentModificationDate, mtime >= cutoff,
                  let size = rv.fileSize.map(UInt64.init) else { continue }
            if url.pathExtension != "jsonl" { compressed.insert(url.deletingPathExtension().path); continue }
            files.append((url, mtime, size))
        }
        read(files, now: now, handle, afterFile: afterFile)
        // A log compressed after it was read keeps its place: what it held is counted, and Codex makes it plain again when
        // the session resumes, which would otherwise be read from the start and counted twice.
        let live = Set(files.map(\.url.path)).union(compressed)
        unreadCompressed = compressed.count { offsets[$0] == nil }
        offsets = offsets.filter { live.contains($0.key) } // forget deleted files and ones that aged out of the window
    }

    /// As `scan`, but over only these files (paths under `root`, spelled as `root` is), without walking the folder: what
    /// a file event names. Each is read exactly as a full walk would read it, newest first; one that has gone, aged out
    /// of the window or isn't a transcript a walk would find is forgotten, as a walk forgets it.
    mutating func scan(only paths: Set<String>, _ handle: (Line) -> Void) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let now = Date()
        let cutoff = now.addingTimeInterval(-Double(windowDays) * 86_400)
        let spelled = walkRoot ?? realRoot
        var files: [(url: URL, mtime: Date, size: UInt64)] = []
        for given in paths {
            // Spelled as the walk spells it, so the offset found is this file's.
            guard let relative = [root.path, realRoot].lazy.compactMap({ Self.relative(given, to: $0) }).first,
                  UsageRoutes.holdsUsage(relative) else { continue }
            let path = spelled + "/" + relative
            // A fresh URL, so no resource values cached from an earlier read are reused.
            let url = URL(fileURLWithPath: path)
            guard let rv = try? url.resourceValues(forKeys: keys), let mtime = rv.contentModificationDate, mtime >= cutoff,
                  let size = rv.fileSize.map(UInt64.init) else {
                if !FileManager.default.fileExists(atPath: path + ".zst") { offsets[path] = nil }   // see `scan`
                continue
            }
            files.append((url, mtime, size))
        }
        read(files, now: now, handle, afterFile: nil)
    }

    /// `root` with symbolic links resolved. The folder walk reports paths this way (`/private/var/…` for `/var/…`), and
    /// so do file events.
    private(set) lazy var realRoot: String = UsageRoutes.realPath(root.path)
    /// How the walk spells paths under `root` (it resolves links in the root), learned from the first file it finds.
    private var walkRoot: String?

    static func walkRoot(of found: String, root: String, real: String) -> String? {
        if found.hasPrefix(real + "/") { return real }
        if found.hasPrefix(root + "/") { return root }
        return nil
    }

    static func relative(_ path: String, to base: String) -> String? {
        let base = base.hasSuffix("/") ? String(base.dropLast()) : base
        return path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : nil
    }

    private mutating func read(_ files: [(url: URL, mtime: Date, size: UInt64)], now: Date, _ handle: (Line) -> Void,
                               afterFile: ((Progress) -> Void)?) {
        let recentCutoff = now.addingTimeInterval(-recentDays * 86_400)
        let oldBefore = skipsOldLines
            ? Self.dayPrefix(now.addingTimeInterval(-Double(windowDays + Self.oldLineMarginDays) * 86_400)) : nil
        let files = files.sorted { $0.mtime > $1.mtime }
        changed = []
        skippedOld = 0
        for (i, file) in files.enumerated() {
            let path = file.url.path
            var offset = offsets[path] ?? 0
            if file.size < offset { offset = 0 } // file was rewritten shorter
            guard file.size > offset else { offsets[path] = offset; continue }
            let recent = file.mtime >= recentCutoff
            offset = readLines(file.url, from: offset) { bytes in
                if let oldBefore, Self.isDated(bytes, before: oldBefore) { skippedOld += 1; return }
                handle(Line(path: path, bytes: bytes, recent: recent, modified: file.mtime))
            }
            offsets[path] = offset
            changed.insert(path)
            if let afterFile {
                let next = files.dropFirst(i + 1).first { $0.size != (offsets[$0.url.path] ?? 0) }
                afterFile(Progress(nextModified: next?.mtime, offsets: offsets))
            }
        }
    }

    /// Reads complete new lines from `start`, calling `handle` for each that contains a needle; returns the offset after the
    /// last complete line. Also used on its own for single files (`CopilotUsageScanner`).
    func read(_ url: URL, from start: UInt64, _ handle: ([String: Any]?) -> Void) -> UInt64 {
        readLines(url, from: start) { handle(try? JSONSerialization.jsonObject(with: $0) as? [String: Any]) }
    }

    /// As `read`, handing over each matching line's bytes unparsed.
    func readLines(_ url: URL, from start: UInt64, _ handle: (Data) -> Void) -> UInt64 {
        guard let h = try? FileHandle(forReadingFrom: url) else { return start }
        defer { try? h.close() }
        var offset = start
        // Every saved offset sits just after a newline. If that byte isn't one any more, the file was rewritten
        // (possibly longer than before), so read it again from the top rather than from the middle of a line.
        if offset > 0 {
            guard (try? h.seek(toOffset: offset - 1)) != nil else { return start }
            if (try? h.read(upToCount: 1)) != Data([0x0A]) { offset = 0 }
        }
        guard (try? h.seek(toOffset: offset)) != nil else { return start }
        var consumed = offset
        var carry = Data()
        while true {
            let more: Bool = autoreleasepool {
                guard let chunk = try? h.read(upToCount: 4 << 20), !chunk.isEmpty else { return false }
                carry.append(chunk)
                // Found with memchr and the needles' own search over the raw bytes: Data's per-byte collection
                // methods were most of the first scan's time.
                let used: Int = carry.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int in
                    guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    let n = raw.count
                    var start = 0, used = 0
                    while start < n, let nl = memchr(base + start, 0x0A, n - start) {
                        let end = UnsafeRawPointer(nl) - UnsafeRawPointer(base)
                        let len = end - start
                        if len > 0, needles.contains(where: { $0.occurs(in: base + start, count: len) }) {
                            handle(Data(bytes: base + start, count: len))
                        }
                        start = end + 1
                        used = start
                    }
                    return used
                }
                guard used > 0 else { return true } // very long line; keep reading
                consumed += UInt64(used)
                carry = used == carry.count ? Data() : Data(carry[(carry.startIndex + used)...])
                return true
            }
            if !more { break }
        }
        return consumed
    }

    /// "2026-11-14": the UTC date a line's ISO timestamp starts with, for comparing bytes without parsing a date.
    static func dayPrefix(_ date: Date) -> [UInt8] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return Array(String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0).utf8)
    }

    private static let timestampKey = Needle("\"timestamp\":\"")

    /// True when the line has at least one `"timestamp":"` and every one of them starts with a date before `day`.
    /// A timestamp nested in a tool's input never hides a recent line: the line's own, later one is newer.
    /// A line with no timestamp, or one not shaped like a date, is never skipped, so a format change still gets parsed
    /// (and judged by the format check).
    static func isDated(_ line: Data, before day: [UInt8]) -> Bool {
        line.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return false }
            let n = raw.count, keyLen = timestampKey.bytes.count
            var from = 0, found = false
            while from < n, let at = timestampKey.find(in: base + from, count: n - from) {
                let start = from + at + keyLen
                guard start + day.count <= n else { return false }
                for k in 0..<day.count {
                    let b = base[start + k]
                    let isDash = k == 4 || k == 7
                    if isDash ? b != UInt8(ascii: "-") : !(UInt8(ascii: "0")...UInt8(ascii: "9")).contains(b) { return false }
                }
                // Not before the cutoff: the line is recent enough to read.
                if !UnsafeBufferPointer(start: base + start, count: day.count).lexicographicallyPrecedes(day) { return false }
                found = true
                from = start
            }
            return found
        }
    }

    /// A byte string searched for with Boyer-Moore-Horspool, which skips ahead by up to its length at a time.
    struct Needle {
        let bytes: [UInt8]
        private let skip: [Int]
        /// When set, an occurrence counts only straight after one of these: several needles with a common end are
        /// found in one pass ("assistant\"" after "\"type\":\"" or "\"type\": \"").
        private let after: [[UInt8]]

        init(_ text: String, after: [String] = []) {
            bytes = Array(text.utf8)
            var skip = [Int](repeating: bytes.count, count: 256)
            for i in 0..<max(0, bytes.count - 1) { skip[Int(bytes[i])] = bytes.count - 1 - i }
            self.skip = skip
            self.after = after.map { Array($0.utf8) }
        }

        func occurs(in p: UnsafePointer<UInt8>, count n: Int) -> Bool {
            guard !after.isEmpty else { return find(in: p, count: n) != nil }
            var from = 0
            while from < n, let at = find(in: p + from, count: n - from) {
                let i = from + at
                if after.contains(where: { pre in i >= pre.count && memcmp(p + i - pre.count, pre, pre.count) == 0 }) { return true }
                from = i + 1
            }
            return false
        }

        /// The offset of the first occurrence in the `n` bytes at `p`.
        func find(in p: UnsafePointer<UInt8>, count n: Int) -> Int? {
            let m = bytes.count
            guard m > 0, n >= m else { return nil }
            return bytes.withUnsafeBufferPointer { nb -> Int? in
                skip.withUnsafeBufferPointer { sk -> Int? in
                    let last = nb[m - 1]
                    var i = 0
                    while i <= n - m {
                        let c = p[i + m - 1]
                        if c == last && memcmp(p + i, nb.baseAddress!, m - 1) == 0 { return i }
                        i += sk[Int(c)]
                    }
                    return nil
                }
            }
        }
    }
}

// MARK: - Claude Code

/// Parses ~/.claude/projects/**/*.jsonl assistant messages.
final class ClaudeUsageScanner {
    static let defaultRoot = homeDir.appendingPathComponent(".claude/projects")
    /// The shape of `State`. Saved progress of another shape is read again from the logs (only Claude Code's: the other
    /// tools keep theirs). 2: replies are de-duplicated across files, so older ledgers, which may hold a reply twice,
    /// are rebuilt once. 3: Opus 5.6 and Sonnet 5.6 have a price; a saved ledger keeps what it couldn't price, so usage
    /// from before then is read again once.
    static let stateFormat = 3

    /// How often a long scan hands over what it has so far, and saves its progress (settable for tests).
    var progressEvery: TimeInterval = 1
    var saveEvery: TimeInterval = 5

    private var tail: JSONLTail
    private var book = UsageBook()
    private var replies = ReplyLedger()
    private var health = FormatHealth(source: "Claude Code")
    private let cache: ScanCache<State>?
    /// The ledger (`book` or `replies`) changed since the last save. Offsets alone never make a save: lines that changed
    /// nothing are simply read again after a relaunch, and add nothing again. So the saved file is always one snapshot,
    /// its offsets never ahead of its ledger.
    private var dirty = false
    /// When progress was last written, and whether that save was made part way through a scan.
    private var lastSaved: Date?
    private var savedPending = false
    /// The modification time of the newest file not yet read: every figure dated after it is final. `.distantPast`
    /// once a scan has read every file, `.distantFuture` before the first.
    private(set) var finalSince = Date.distantFuture
    /// Replies skipped in the most recent scan because another file had already counted them (for the bench).
    private(set) var copiesSkipped = 0
    /// Lines skipped in the most recent scan as older than the window, before parsing (for the bench and tests).
    var oldLinesSkipped: Int { tail.skippedOld }

    struct State: Codable {
        var format: Int
        var root: String
        var offsets: [String: UInt64]
        var book: UsageBook
        var replies: ReplyLedger
        /// `finalSince` when saved during a scan; nil when every file had been read.
        var pendingSince: Date?
    }

    init(root: URL = ClaudeUsageScanner.defaultRoot, cache: URL? = nil) {
        // Every usage record has "output_tokens". An assistant record is looked at even without it, so one whose usage
        // fields were renamed still counts as unreadable (the format warning) rather than as nothing; the spaced form too,
        // so a change in how the JSON is written can't hide both. Plain "assistant" matched most lines of a transcript.
        tail = JSONLTail(root: root, needles: [.init("\"output_tokens\""), .init("assistant\"", after: ["\"type\":\"", "\"type\": \""])])
        tail.skipsOldLines = true
        self.root = root
        self.cache = cache.map { ScanCache(url: $0) }
        if let saved = self.cache?.load(), saved.format == Self.stateFormat, saved.root == root.path {
            tail.offsets = saved.offsets
            book = saved.book
            replies = saved.replies
            finalSince = saved.pendingSince ?? .distantPast
            savedPending = saved.pendingSince != nil
        }
    }

    /// The ledger as of the last scan, so several accounts' usage can be added together.
    var currentBook: UsageBook { book }
    let root: URL

    /// Reads what's new. A scan that runs long (the first, over 30 days of transcripts) calls `progress` about every
    /// second with the figures so far, marked `scanning`, and saves its progress every few seconds, so quitting part way
    /// resumes from there. Files are read newest first, so today's figures are final within the first moments.
    /// Whether a full walk has finished since this scanner was made: until then a scan of only some files would miss what
    /// changed while Dashbar wasn't running, so it walks everything instead.
    private(set) var walkedAll = false

    /// `only`: the transcripts a file event named (see `UsageRoutes`). Just those are read, without walking the folder,
    /// once a full walk has run; an empty set reads nothing and only works the figures out again. Nil walks everything.
    func scan(progress: ((UsageSummary) -> Void)? = nil, only: Set<String>? = nil) -> UsageSummary {
        guard tail.exists else { finalSince = .distantPast; return .empty }
        copiesSkipped = 0
        let now = Date()
        let handle: (JSONLTail.Line) -> Void = { [self] line in
            // A reply in a file still being written stays open to growth for an hour from now, whatever time its line
            // gives; in a file quiet for over an hour, an hour from that time.
            let live = now.timeIntervalSince(line.modified) <= ReplyLedger.openFor
            switch ingest(line.bytes, file: line.path, seen: live ? now : nil) {
            case .read: health.record(true, recent: line.recent)
            case .unreadable: health.record(false, recent: line.recent)
            case .notUsage: break
            }
        }
        if let only, walkedAll {
            guard !only.isEmpty else { return finish() }
            tail.scan(only: only, handle)
            return finish()
        }
        var lastProgress = Date(), lastSave = Date()
        tail.scan(handle, afterFile: { [self] p in
            // Closed after every file, saved or not, so what is in memory is always what a save would write: a scan
            // resumed from any save goes on exactly as one never stopped would.
            replies.close(now: Date())
            guard let next = p.nextModified else { return }
            finalSince = next
            let now = Date()
            if let progress, now.timeIntervalSince(lastProgress) >= progressEvery {
                lastProgress = now
                progress(summary(scanning: true))
            }
            if cache != nil, now.timeIntervalSince(lastSave) >= saveEvery {
                lastSave = now
                save(offsets: p.offsets, atMostEvery: 0)
            }
        })
        walkedAll = true
        return finish()
    }

    private func finish() -> UsageSummary {
        finalSince = .distantPast
        let now = Date()
        // A save made part way through says a scan is pending: replace it once the scan is done.
        if savedPending { dirty = true }
        replies.prune(now: now)
        book.prune(now: now)
        return summary(scanning: false)
    }

    private func summary(scanning: Bool) -> UsageSummary {
        var s = book.summary(found: true)
        s.warning = health.warning
        s.scanning = scanning
        s.finalSince = scanning ? finalSince : nil
        return s
    }

    /// How often the worker writes the ledger while transcripts keep changing. A crash loses at most this much
    /// progress, which the next launch reads again from the logs (never counting anything twice).
    static let saveInterval: TimeInterval = 300

    /// Writes progress to disk if the ledger changed since the last save, and the last save is `atMostEvery` old (a first
    /// save, and one replacing a save made part way through a scan, are never held back).
    func save(atMostEvery interval: TimeInterval = 0) { save(offsets: tail.offsets, atMostEvery: interval) }

    private func save(offsets: [String: UInt64], atMostEvery interval: TimeInterval) {
        guard dirty, let cache else { return }
        if interval > 0, !savedPending, let lastSaved, Date().timeIntervalSince(lastSaved) < interval { return }
        let pending = finalSince == .distantPast ? nil : finalSince
        cache.save(State(format: Self.stateFormat, root: root.path, offsets: offsets, book: book, replies: replies,
                         pendingSince: pending))
        dirty = false
        lastSaved = Date()
        savedPending = pending != nil
    }

    enum Ingest { case read, unreadable, notUsage }

    /// The fields of a transcript line that usage needs, and nothing else: message text and tool payloads are never
    /// decoded. Every field is optional and read leniently, as a dictionary lookup would be, so one odd field never
    /// costs the rest; only a line that isn't a JSON object fails, and counts against the format.
    private struct Record: Decodable {
        var type: String?
        var timestamp: String?
        var requestId: String?
        var cwd: String?
        var sessionId: String?
        var isSidechain: Bool?
        var message: Message?

        struct Message: Decodable {
            var id: String?
            var model: String?
            var usage: Usage?
            init(from d: Decoder) throws {
                let c = try d.container(keyedBy: CodingKeys.self)
                id = try? c.decodeIfPresent(String.self, forKey: .id)
                model = try? c.decodeIfPresent(String.self, forKey: .model)
                usage = try? c.decodeIfPresent(Usage.self, forKey: .usage)
            }
            enum CodingKeys: String, CodingKey { case id, model, usage }
        }

        struct Usage: Decodable {
            var input = 0, output = 0, cacheRead = 0, cacheWrite = 0, oneHour = 0
            var speed: String?, geo: String?
            /// `output_tokens` is there and a number: every usage record has it, so without it the fields were renamed.
            var readable = false
            init(from d: Decoder) throws {
                let c = try d.container(keyedBy: CodingKeys.self)
                func int(_ k: CodingKeys) -> Int { ((try? c.decodeIfPresent(Int.self, forKey: k)) ?? nil) ?? 0 }
                let out = (try? c.decodeIfPresent(Int.self, forKey: .output_tokens)) ?? nil
                readable = out != nil
                input = int(.input_tokens); output = out ?? 0
                cacheRead = int(.cache_read_input_tokens); cacheWrite = int(.cache_creation_input_tokens)
                oneHour = ((try? c.decodeIfPresent(CacheCreation.self, forKey: .cache_creation)) ?? nil)?.oneHour ?? 0
                speed = (try? c.decodeIfPresent(String.self, forKey: .speed)) ?? nil
                geo = (try? c.decodeIfPresent(String.self, forKey: .inference_geo)) ?? nil
                // Each advisor call, in its place among the iterations (its index keys it within the reply).
                let iterations = ((try? c.decodeIfPresent([Iteration].self, forKey: .iterations)) ?? nil) ?? []
                advisors = iterations.compactMap(\.advisor)
            }
            enum CodingKeys: String, CodingKey {
                case input_tokens, output_tokens, cache_read_input_tokens, cache_creation_input_tokens, cache_creation, speed,
                     inference_geo, iterations
            }
            /// Advisor calls: another model's usage inside this reply, logged only in `iterations`.
            var advisors: [Advisor] = []
        }

        struct Advisor {
            var model: String
            var input = 0, output = 0, cacheRead = 0, cacheWrite = 0, oneHour = 0
        }

        /// One entry of `usage.iterations`; only `advisor_message` entries with a real model carry an advisor.
        struct Iteration: Decodable {
            var advisor: Advisor?
            init(from d: Decoder) throws {
                let c = try d.container(keyedBy: CodingKeys.self)
                func int(_ k: CodingKeys) -> Int { ((try? c.decodeIfPresent(Int.self, forKey: k)) ?? nil) ?? 0 }
                guard ((try? c.decodeIfPresent(String.self, forKey: .type)) ?? nil) == "advisor_message",
                      let model = (try? c.decodeIfPresent(String.self, forKey: .model)) ?? nil,
                      !model.isEmpty, model != "<synthetic>" else { return }
                advisor = Advisor(model: model, input: int(.input_tokens), output: int(.output_tokens),
                                  cacheRead: int(.cache_read_input_tokens), cacheWrite: int(.cache_creation_input_tokens),
                                  oneHour: ((try? c.decodeIfPresent(CacheCreation.self, forKey: .cache_creation)) ?? nil)?.oneHour ?? 0)
            }
            enum CodingKeys: String, CodingKey {
                case type, model, input_tokens, output_tokens, cache_read_input_tokens, cache_creation_input_tokens, cache_creation
            }
        }

        struct CacheCreation: Decodable {
            var oneHour = 0
            init(from d: Decoder) throws {
                let c = try d.container(keyedBy: CodingKeys.self)
                oneHour = ((try? c.decodeIfPresent(Int.self, forKey: .ephemeral_1h_input_tokens)) ?? nil) ?? 0
            }
            enum CodingKeys: String, CodingKey { case ephemeral_1h_input_tokens }
        }

        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: CodingKeys.self)
            func str(_ k: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: k)) ?? nil }
            type = str(.type); timestamp = str(.timestamp); requestId = str(.requestId)
            cwd = str(.cwd); sessionId = str(.sessionId)
            isSidechain = (try? c.decodeIfPresent(Bool.self, forKey: .isSidechain)) ?? nil
            message = (try? c.decodeIfPresent(Message.self, forKey: .message)) ?? nil
        }
        enum CodingKeys: String, CodingKey { case type, timestamp, requestId, cwd, sessionId, isSidechain, message }
    }

    private let decoder = JSONDecoder()
    /// Display names already worked out, by working folder and by model id: a scan sees the same few thousands of times.
    private var projectNames: [String: String] = [:]
    private var modelNames: [String: String] = [:]

    private func projectName(_ cwd: String) -> String {
        if let name = projectNames[cwd] { return name }
        let name = Fmt.project(fromCwd: cwd)
        projectNames[cwd] = name
        return name
    }

    private func modelName(_ id: String) -> String {
        if let name = modelNames[id] { return name }
        let name = Fmt.model(id)
        modelNames[id] = name
        return name
    }

    /// A transcript timestamp. Claude Code writes "2026-11-14T10:22:33.123Z"; that shape is read by arithmetic, as
    /// `ISO8601DateFormatter` was most of a first scan's time. Any other shape goes to `Date.fromISO`, as before.
    static func date(_ s: String) -> Date? {
        var s = s
        let fast: Date?? = s.withUTF8 { b -> Date?? in
            // "YYYY-MM-DDTHH:MM:SSZ" or with exactly three fraction digits before the Z.
            guard b.count == 20 || b.count == 24, b[4] == 0x2D, b[7] == 0x2D, b[10] == 0x54, b[13] == 0x3A, b[16] == 0x3A,
                  b[b.count - 1] == 0x5A, b.count == 20 || b[19] == 0x2E else { return .none }
            func num(_ from: Int, _ len: Int) -> Int? {
                var v = 0
                for i in from..<(from + len) {
                    let d = Int(b[i]) - 48
                    guard d >= 0 && d <= 9 else { return nil }
                    v = v * 10 + d
                }
                return v
            }
            guard let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2), let h = num(11, 2), let mi = num(14, 2),
                  let sec = num(17, 2), let ms = b.count == 24 ? num(20, 3) : 0 else { return .none }
            let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
            let monthDays = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
            guard (1...12).contains(mo), d >= 1, d <= monthDays[mo - 1], h < 24, mi < 60, sec < 60 else { return .none }
            // Days since 1970-01-01 (Howard Hinnant's days_from_civil).
            let yy = mo <= 2 ? y - 1 : y
            let era = (yy >= 0 ? yy : yy - 399) / 400
            let yoe = yy - era * 400
            let doy = (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1
            let days = era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
            let seconds = Double(days * 86_400 + h * 3_600 + mi * 60 + sec) + Double(ms) / 1_000
            return .some(Date(timeIntervalSince1970: seconds))
        }
        if case .some(let date) = fast { return date }
        return Date.fromISO(s)
    }

    /// `.read` when the line had the shape we expect (even if it's deliberately skipped), `.unreadable` for an
    /// assistant record without readable usage (or a line that isn't JSON at all), `.notUsage` for anything else that
    /// merely matched a needle.
    /// `seen`: when the line was read, if its file may still be written (see `ReplyLedger.count`).
    private func ingest(_ bytes: Data, file: String, seen: Date?) -> Ingest {
        guard let r = try? decoder.decode(Record.self, from: bytes) else { return .unreadable }
        guard let msg = r.message, let u = msg.usage else {
            return r.type == "assistant" ? .unreadable : .notUsage
        }
        guard r.type == "assistant" else { return .read }
        let model = msg.model ?? "unknown"
        // Synthetic replies (an interruption, an API error) cost nothing, and their usage may be empty.
        if model == "<synthetic>" { return .read }
        // An assistant record whose usage fields or timestamp were renamed or reshaped is a format change, never a zero.
        guard u.readable, let ts = r.timestamp, let date = Self.date(ts) else { return .unreadable }

        // The same reply is written once per content block, usage growing as it streams, and again into a new file when
        // a session is resumed or forked: it counts once, at the largest usage seen.
        let replyKey = msg.id.map { "\($0)|\(r.requestId ?? "")" }
        let project = r.cwd.map(projectName) ?? "unknown"
        // A subagent's records sit in `<sessionId>/subagents/agent-<id>.jsonl`, apart from the main transcript, so each
        // reply is counted once: in the project its own working folder belongs to.
        let subagent = r.isSidechain == true || file.contains("/subagents/")

        /// Books one model's share of the reply. False when the reply was counted before (a copy in another file).
        /// Fast mode and US-only inference apply to the whole request.
        func bookUsage(_ t: TokenTotals, oneHour: Int, model: String, key: String?) -> Bool {
            let delta: TokenTotals
            if let key {
                let counted = replies.count(t, key: key, at: date, seen: seen)
                if counted.copy { return false }
                delta = counted.delta
            } else {
                delta = t   // no id to know it by: counted as it comes, as before
            }
            guard delta != TokenTotals() else { return true }   // nothing new: the ledger is unchanged
            dirty = true
            // Price the new tokens: the 1-hour share of cache writes and the whole prompt for long-context tiers.
            let cost = Pricing.cost(delta, model: model, promptTokens: t.input + t.cacheRead + t.cacheWrite,
                                    oneHourShare: t.cacheWrite > 0 ? Double(oneHour) / Double(t.cacheWrite) : 0,
                                    fast: u.speed == "fast", usOnly: u.geo == "us")
            book.add(delta, at: date, model: modelName(model), project: project, session: r.sessionId, cost: cost,
                     subagent: subagent)
            return true
        }

        // The top-level usage is the main model's alone.
        let main = TokenTotals(input: u.input, output: u.output, cacheRead: u.cacheRead, cacheWrite: u.cacheWrite, messages: 1)
        guard bookUsage(main, oneHour: u.oneHour, model: model, key: replyKey) else { copiesSkipped += 1; return .read }
        // An advisor call runs on another model at its own prices and appears only in `iterations`, so each one is
        // booked under its own model. It is part of the same reply, so it adds no message.
        for (index, a) in u.advisors.enumerated() {
            let t = TokenTotals(input: a.input, output: a.output, cacheRead: a.cacheRead, cacheWrite: a.cacheWrite)
            _ = bookUsage(t, oneHour: a.oneHour, model: a.model, key: replyKey.map { "\($0)|advisor|\(index)" })
        }
        return .read
    }
}

/// Which Claude Code replies have been counted, across every file of one account, for as long as the ledger keeps days.
/// Claude Code writes a reply once per content block, and copies earlier replies into a new transcript when a session
/// is resumed or forked; each must count once. Kept small: an 8-byte hash per reply, plus the full usage only for replies
/// still being written.
struct ReplyLedger: Codable, Equatable {
    /// Replies still open to growth, by key hash: their largest usage so far, and when they close (see `count`).
    private(set) var open: [UInt64: Open] = [:]
    /// Every reply counted in the window, by key hash, with its UTC day (days since 1970), for pruning.
    private(set) var counted: [UInt64: Int32] = [:]

    struct Open: Codable, Equatable {
        var totals: TokenTotals
        var at: Date
    }

    /// How long a reply stays open to growth after its latest line. Content blocks follow within moments.
    static let openFor: TimeInterval = 3_600
    /// Days a counted reply is remembered: as long as `JSONLTail` reads a line (`windowDays + oldLineMarginDays`), so a
    /// copy of any reply still in the ledger is always recognised.
    static let keepDays = 30 + JSONLTail.oldLineMarginDays

    /// The usage this line adds: all of it for a new reply, any growth for one still open, nothing for one counted
    /// before (a copy in another file, or a file read again after it was rewritten).
    /// `copy` is true when the reply was closed and counted already.
    /// `date` is the line's own time; `seen`, when the line was read, given for a file that may still be written. A reply
    /// stays open for an hour after the later of the two, so a later line of it still adds its growth however old the
    /// time written in it. Replies read from files quiet for hours close an hour after their own time, which keeps the
    /// open set (saved with full usage) to the last hour's replies.
    mutating func count(_ t: TokenTotals, key: String, at date: Date, seen: Date? = nil) -> (delta: TokenTotals, copy: Bool) {
        let h = Self.hash(key)
        let closesFrom = max(date, seen ?? date)
        if var o = open[h] {
            let delta = t.growth(since: o.totals)
            o.totals = t.fieldMax(o.totals)
            o.at = max(o.at, closesFrom)
            open[h] = o
            return (delta, false)
        }
        if counted[h] != nil { return (TokenTotals(), true) }
        open[h] = Open(totals: t, at: closesFrom)
        counted[h] = Self.day(date)
        return (t, false)
    }

    /// Closes replies whose hour is up.
    mutating func close(now: Date = Date()) {
        if open.values.contains(where: { now.timeIntervalSince($0.at) > Self.openFor }) {
            open = open.filter { now.timeIntervalSince($0.value.at) <= Self.openFor }
        }
    }

    /// Closes replies whose hour is up, and forgets ones older than the window.
    mutating func prune(now: Date = Date()) {
        close(now: now)
        let first = Self.day(now) - Int32(Self.keepDays)
        if counted.values.contains(where: { $0 < first }) { counted = counted.filter { $0.value >= first } }
    }

    static func day(_ date: Date) -> Int32 { Int32(clamping: Int((date.timeIntervalSince1970 / 86_400).rounded(.down))) }

    /// FNV-1a, 64 bits: stable between launches, unlike `Hasher`. A collision (about one in 10^9 at 100,000 replies)
    /// would drop one reply.
    static func hash(_ key: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in key.utf8 { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01b3 }
        return h
    }

    // Saved compactly: per day, the hashes packed into base64; open replies as a short list.
    private enum CodingKeys: String, CodingKey { case open, counted }
    private struct OpenEntry: Codable { var hash: String; var totals: TokenTotals; var at: Date }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        for e in try c.decode([OpenEntry].self, forKey: .open) {
            if let h = UInt64(e.hash, radix: 16) { open[h] = Open(totals: e.totals, at: e.at) }
        }
        for (dayText, packed) in try c.decode([String: String].self, forKey: .counted) {
            guard let day = Int32(dayText), let data = Data(base64Encoded: packed) else { continue }
            data.withUnsafeBytes { raw in
                for i in 0..<(raw.count / 8) {
                    counted[UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: i * 8, as: UInt64.self))] = day
                }
            }
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(open.map { OpenEntry(hash: String($0.key, radix: 16), totals: $0.value.totals, at: $0.value.at) },
                     forKey: .open)
        var byDay: [Int32: [UInt64]] = [:]
        for (h, d) in counted { byDay[d, default: []].append(h.littleEndian) }
        let packed = Dictionary(uniqueKeysWithValues: byDay.map { day, hashes in
            (String(day), hashes.withUnsafeBufferPointer { Data(buffer: $0) }.base64EncodedString())
        })
        try c.encode(packed, forKey: .counted)
    }
}

/// Judges whether a tool's log format still reads, from the latest usage records in recently modified files.
/// A run of unreadable records with none readable in between means the format changed. It is judged on what was
/// written lately, not on everything since launch, so a change while Dashbar has been running for days still shows,
/// and the warning clears once records read again.
struct FormatHealth {
    let source: String
    /// How many unreadable records in a row it takes.
    static let threshold = 20
    private(set) var unreadableRun = 0

    init(source: String) { self.source = source }

    /// Records one line that looked like a usage record. Lines from files untouched for days don't count.
    mutating func record(_ readable: Bool, recent: Bool = true) {
        guard recent else { return }
        unreadableRun = readable ? 0 : unreadableRun + 1
    }

    var warning: String? {
        unreadableRun >= Self.threshold
            ? "Couldn't read \(source) usage. Its log format may have changed, so check for a Dashbar update."
            : nil
    }
}

// MARK: - Codex

struct RateLimit: Identifiable, Codable, Equatable {
    var id: String { label }
    let label: String
    let usedPercent: Double
    let resetsAt: Date?
    /// How long the window lasts, when known, for working out the pace.
    var window: TimeInterval? = nil
    /// The provider's own name for the limit ("gemini-argon-wtu-weekly"), when `label` was made from it, for the tooltip.
    var source: String? = nil
    /// The money behind a spending cap (Claude's extra usage), shown beside its name: "£10.80 of £40.00".
    var credits: Credits? = nil

    struct Credits: Codable, Equatable {
        /// Spent so far, in the currency's major unit (10.80, not 1080). Nil when only the cap was reported.
        var spent: Double?
        var limit: Double
        /// ISO 4217 code ("GBP"). Nil when unreported: amounts then show without a symbol rather than a guessed one.
        var currency: String?

        var text: String {
            func amount(_ v: Double) -> String {
                currency.map { v.formatted(.currency(code: $0)) } ?? String(format: "%.2f", v)
            }
            return spent.map { amount($0) + " of " + amount(limit) } ?? amount(limit) + " a month"
        }
    }
}

extension RateLimit {
    /// Every tool's limit rows are named by their length, the same way: "5-hour", "Daily", "Weekly", "Monthly", or else
    /// "8-hour", "3-day". One helper, so Claude, Codex, Antigravity and History never name the same window two ways.
    static func name(window seconds: TimeInterval) -> String {
        let hours = seconds / 3600
        if abs(hours - 5) <= 0.5 { return "5-hour" }
        if abs(hours - 24) <= 1 { return "Daily" }
        if abs(hours - 168) <= 6 { return "Weekly" }
        if hours >= 28 * 24 && hours <= 31 * 24 { return "Monthly" }
        if hours >= 24, Int(hours.rounded()) % 24 == 0 { return "\(Int(hours.rounded()) / 24)-day" }
        return "\(max(1, Int(hours.rounded())))-hour"
    }

    /// Limits worth a row of their own, and the rest folded into "N more at 0%". Only a long list folds (more than
    /// `foldAbove` rows, like Antigravity's five): three or fewer always all show, since those are the main limits
    /// people look for (Claude's 5-hour, Weekly and Extra usage). In a long list, two or more at 0% used are folded
    /// away, except the tightest limit (the most used, or the first when all are at 0%), which always shows.
    static let foldAbove = 3

    static func fold(_ limits: [RateLimit]) -> (shown: [RateLimit], folded: [RateLimit]) {
        guard limits.count > foldAbove else { return (limits, []) }
        func isZero(_ l: RateLimit) -> Bool { Int(max(0, l.usedPercent).rounded()) == 0 }
        let zeros = limits.filter(isZero)
        guard zeros.count >= 2 else { return (limits, []) }
        let tightest = limits.indices.max { limits[$0].usedPercent < limits[$1].usedPercent || (limits[$0].usedPercent == limits[$1].usedPercent && $0 > $1) }
        var shown: [RateLimit] = [], folded: [RateLimit] = []
        for (i, l) in limits.enumerated() {
            if isZero(l) && i != tightest { folded.append(l) } else { shown.append(l) }
        }
        return folded.count >= 2 ? (shown, folded) : (limits, [])
    }

    enum Pace: Equatable {
        /// Using well under the even rate for the time that has passed.
        case under
        /// Close to the even rate; it should last until the reset.
        case onPace
        /// At the current rate it runs out before the reset.
        case runsOut(Date)
        case usedUp
    }

    /// How much of the window (%) must have passed before a "runs out" projection is shown or notified.
    static let minimumElapsedForRunsOut = 25.0

    /// The share used if usage were spread evenly across the window, given how much of it has passed.
    func expectedPercent(now: Date = Date()) -> Double? {
        guard let window, window > 0, let resetsAt else { return nil }
        let remaining = resetsAt.timeIntervalSince(now)
        guard remaining > 0, remaining <= window * 1.02 else { return nil }
        return min(100, max(0, (1 - remaining / window) * 100))
    }

    /// Where the even-pace mark goes on this limit's bar (% of the window), or nil when the bar shouldn't draw one:
    /// only alongside a pace reading, so a mark never appears on a row whose pace caption is hidden.
    func paceMark(now: Date = Date()) -> Double? {
        guard pace(now: now) != nil else { return nil }
        return expectedPercent(now: now)
    }

    /// Projects the current rate to the reset. Nil when too little of the window has passed to tell, or when the reset
    /// has passed: the reading is from a window that has ended, so it says nothing about this one (not "used up").
    func pace(now: Date = Date()) -> Pace? {
        if let resetsAt, resetsAt <= now { return nil }
        if usedPercent >= 100 { return .usedUp }
        guard let expected = expectedPercent(now: now), expected >= 5,
              let window, let resetsAt else { return nil }
        let elapsed = window * expected / 100
        let perSecond = usedPercent / elapsed
        if perSecond > 0 {
            let runsOut = now.addingTimeInterval((100 - usedPercent) / perSecond)
            if runsOut < resetsAt {
                // Early in a window one burst projects wildly (20 minutes in, 17% used "runs out" in two hours).
                // Say nothing until a quarter has passed rather than raise a false alarm.
                return expected >= Self.minimumElapsedForRunsOut ? .runsOut(runsOut) : nil
            }
        }
        return usedPercent < expected - 10 ? .under : .onPace
    }
}

/// Parses ~/.codex/sessions/**/rollout-*.jsonl: `token_usage_record` requests where Codex writes them, else the
/// growth of the cumulative `token_count` snapshots.
final class CodexUsageScanner {
    static let defaultRoot = homeDir.appendingPathComponent(".codex/sessions")

    private var tail: JSONLTail
    private var book = UsageBook()
    private var health = FormatHealth(source: "Codex")
    private let cache: ScanCache<State>?
    private var dirty = false

    struct FileContext: Codable {
        var model = "codex"
        var project = "unknown"
        /// The session's running totals as Codex last reported them, and when (the record's time).
        var cumulative = TokenTotals()
        var cumulativeAt: Date?
        /// Only a rollout's first `session_meta` is its own: a fork copies its ancestors' after it.
        var sawMeta = false
        /// While set, usage lines are history a fork copied from its parent (already counted there): the time of
        /// the last copied line.
        var forkCopyAt: Date?
        /// The fork's file opened with a copy of an ancestor's history (its `session_meta` came within the burst). Only
        /// then is a request record in the burst a copy: Codex 0.171 writes no copy, and a fork started with a prompt
        /// (`codex exec fork <id> "…"`) logs its own first request milliseconds after the fork's `session_meta`.
        var copiedHistory = false
        /// A `token_usage_record` with a response id was read this turn, so the ledger books requests and the
        /// `token_count` snapshots only move the baseline.
        var ledger = false
        /// The thread's `service_tier`: "fast" (and its old name "priority"), "ultrafast", or nil for standard.
        var tier: String?

        /// Forks copy and restamp the parent's history in a burst (gaps of tens of milliseconds); the child's own
        /// usage follows a model turn, seconds later. The first line past the burst ends it for good.
        mutating func isForkCopy(_ date: Date) -> Bool {
            guard let last = forkCopyAt else { return false }
            if date.timeIntervalSince(last) < CodexUsageScanner.forkCopyGap { forkCopyAt = date; return true }
            forkCopyAt = nil
            return false
        }

        mutating func rebase(_ totals: TokenTotals, at date: Date) {
            cumulative = totals
            cumulativeAt = max(cumulativeAt ?? date, date)
        }
    }

    static let forkCopyGap: TimeInterval = 1

    static let compressedWarning = "Some older Codex sessions may not be counted. Codex has compressed their logs, which Dashbar can't read yet."

    /// Codex's token counts: `input_tokens` includes the cached input and any cache writes.
    static func totals(_ value: Any?) -> TokenTotals? {
        guard let u = value as? [String: Any], let input = u["input_tokens"] as? Int, let output = u["output_tokens"] as? Int
        else { return nil }
        let cached = u["cached_input_tokens"] as? Int ?? 0
        let written = u["cache_write_input_tokens"] as? Int ?? 0
        return TokenTotals(input: max(0, input - cached - written), output: output, cacheRead: cached, cacheWrite: written)
    }

    /// A fork names the session it came from; a subagent's thread names its parent.
    static func isFork(_ meta: [String: Any]) -> Bool {
        if meta["forked_from_id"] is String { return true }
        let spawn = ((meta["source"] as? [String: Any])?["subagent"] as? [String: Any])?["thread_spawn"] as? [String: Any]
        return spawn?["parent_thread_id"] is String
    }

    struct State: Codable {
        var root: String
        var offsets: [String: UInt64]
        var book: UsageBook
        var fileCtx: [String: FileContext]
        var limits: [RateLimit]
        var limitsStamp: Date
    }

    init(root: URL = CodexUsageScanner.defaultRoot, cache: URL? = nil) {
        // Codex writes compact JSON today; the spaced form is accepted too so a formatting change isn't mistaken for no usage.
        tail = JSONLTail(root: root, needles: ["\"type\":\"", "\"type\": \""])
        self.cache = cache.map { ScanCache(url: $0) }
        if let saved = self.cache?.load(), saved.root == root.path {
            tail.offsets = saved.offsets
            book = saved.book
            fileCtx = saved.fileCtx
            // Older copies saved "5h window" and "7d window": name them by length now, as fresh readings are.
            limits = saved.limits.map { l in
                l.window.map { RateLimit(label: RateLimit.name(window: $0), usedPercent: l.usedPercent, resetsAt: l.resetsAt, window: $0) } ?? l
            }
            limitsStamp = saved.limitsStamp
        }
    }

    func save() {
        guard dirty, let cache else { return }
        cache.save(State(root: tail.root.path, offsets: tail.offsets, book: book, fileCtx: fileCtx, limits: limits, limitsStamp: limitsStamp))
        dirty = false
    }

    private var fileCtx: [String: FileContext] = [:]
    private(set) var limits: [RateLimit] = []
    /// When Codex reported `limits` (the log record's time), so history records them as of then.
    private(set) var limitsStamp = Date.distantPast

    /// The ledger as of the last scan, so several accounts' usage can be added together.
    var currentBook: UsageBook { book }
    var root: URL { tail.root }

    /// Whether a full walk has finished since this scanner was made (see `ClaudeUsageScanner.walkedAll`).
    private(set) var walkedAll = false

    /// `only`: the rollouts a file event named, read without walking the folder once a full walk has run (an empty set
    /// reads nothing). Nil walks everything.
    func scan(only: Set<String>? = nil) -> UsageSummary {
        guard tail.exists else { return .empty }
        let handle: (JSONLTail.Line) -> Void = { [self] line in
            guard let obj = line.json else { health.record(false, recent: line.recent); return }
            ingest(line.path, obj, recent: line.recent)
        }
        var read = true
        if let only, walkedAll {
            if only.isEmpty { read = false } else { tail.scan(only: only, handle) }
        } else {
            tail.scan(handle)
            walkedAll = true
        }
        if read, !tail.changed.isEmpty { dirty = true }
        // Keep per-file context only for files still in the scan window.
        fileCtx = fileCtx.filter { tail.offsets[$0.key] != nil }
        book.prune()
        var s = book.summary(found: true)
        s.warning = health.warning
        s.gap = tail.unreadCompressed > 0 ? Self.compressedWarning : nil
        return s
    }

    private func ingest(_ path: String, _ obj: [String: Any], recent: Bool) {
        guard let payload = obj["payload"] as? [String: Any] else { return }
        var ctx = fileCtx[path] ?? FileContext()
        defer { fileCtx[path] = ctx }
        let stamp = (obj["timestamp"] as? String).flatMap(Date.fromISO)

        /// Books one request (or a snapshot's growth) at the thread's tier.
        func bill(_ delta: TokenTotals, promptTokens: Int?, at date: Date) {
            var delta = delta
            guard delta.total > 0 else { return }
            delta.messages = 1
            let cost = Pricing.cost(delta, model: ctx.model, promptTokens: promptTokens,
                                    fast: ctx.tier == "fast", ultrafast: ctx.tier == "ultrafast")
            book.add(delta, at: date, model: ctx.model, project: ctx.project, session: path, cost: cost)
        }

        switch obj["type"] as? String {
        case "session_meta":
            if ctx.sawMeta, let date = stamp, ctx.isForkCopy(date) { ctx.copiedHistory = true }
            guard !ctx.sawMeta else { break }
            ctx.sawMeta = true
            if let cwd = payload["cwd"] as? String { ctx.project = Fmt.project(fromCwd: cwd) }
            if Self.isFork(payload), let stamp { ctx.forkCopyAt = stamp }
        case "turn_context":
            if let m = payload["model"] as? String { ctx.model = m }
            if let cwd = payload["cwd"] as? String { ctx.project = Fmt.project(fromCwd: cwd) }
            ctx.ledger = false
        case "token_usage_record":
            // One request: `usage` is its own, `thread_token_usage` the thread's running totals after it. Its
            // `token_count` follows with the same numbers. The ledger also carries spending the snapshots leave
            // out (compaction), so while it runs it is the one that books.
            guard let date = stamp, let usage = Self.totals(payload["usage"]) else { break }
            let thread = Self.totals(payload["thread_token_usage"])
            if ctx.isForkCopy(date), ctx.copiedHistory {
                if let thread { ctx.rebase(thread, at: date) }
                break
            }
            // A record without a response id can't be told from a replay: leave it to the snapshots.
            guard let id = payload["response_id"] as? String, !id.isEmpty else { break }
            // The fork's own request: whatever follows is its own too. Its thread totals start from the parent's, so
            // only `usage` is booked, never the thread's growth.
            ctx.forkCopyAt = nil
            ctx.ledger = true
            bill(usage, promptTokens: (payload["usage"] as? [String: Any])?["input_tokens"] as? Int, at: date)
            ctx.rebase(thread ?? { var t = ctx.cumulative; t.add(usage); return t }(), at: date)
        case "event_msg" where payload["type"] as? String == "thread_settings_applied":
            let tier = (payload["thread_settings"] as? [String: Any])?["service_tier"] as? String
            ctx.tier = tier == "fast" || tier == "priority" ? "fast" : tier == "ultrafast" ? "ultrafast" : nil
        case "event_msg" where payload["type"] as? String == "token_count":
            let date = stamp ?? Date()
            // `info` is null on the first event of a session; only a present-but-unreadable shape counts against us.
            let info = payload["info"]
            if !(info == nil || info is NSNull) {
                health.record((info as? [String: Any])?["total_token_usage"] is [String: Any], recent: recent)
            }
            if let info = info as? [String: Any], let total = Self.totals(info["total_token_usage"]) {
                let last = Self.totals(info["last_token_usage"])
                // The latest request's input (cached included) decides the long-context tier.
                let lastInput = (info["last_token_usage"] as? [String: Any])?["input_tokens"] as? Int
                let lowered = total.input < ctx.cumulative.input || total.output < ctx.cumulative.output
                    || total.cacheRead < ctx.cumulative.cacheRead || total.cacheWrite < ctx.cumulative.cacheWrite
                if ctx.isForkCopy(date) || ctx.ledger {
                    // Copied history was counted in the parent; a ledger request was booked from its own record.
                    ctx.rebase(total, at: date)
                } else if !lowered {
                    bill(total.growth(since: ctx.cumulative), promptTokens: lastInput, at: date)
                    ctx.rebase(total, at: date)
                } else if date > (ctx.cumulativeAt ?? .distantPast) {
                    // Lower totals, later: a session resumed in a new Codex process restarts its counts, and
                    // compaction resets them to the new context's size. Only the request this snapshot reports
                    // is new (none, for compaction's zero-sized marker).
                    if let last { bill(last, promptTokens: lastInput, at: date) }
                    ctx.rebase(total, at: date)
                }
                // Lower totals that are no later than the baseline are an old snapshot written again: skipped.
            }
            if let rl = payload["rate_limits"] as? [String: Any], date >= limitsStamp {
                limitsStamp = date
                limits = [("primary", "5-hour"), ("secondary", "Weekly")].compactMap { key, fallback in
                    guard let w = rl[key] as? [String: Any], let used = w["used_percent"] as? Double else { return nil }
                    let label = (w["window_minutes"] as? Int).map { RateLimit.name(window: TimeInterval($0 * 60)) } ?? fallback
                    var reset: Date?
                    if let at = w["resets_at"] as? Double { reset = Date(timeIntervalSince1970: at) }
                    else if let s = w["resets_in_seconds"] as? Double { reset = date.addingTimeInterval(s) }
                    return RateLimit(label: label, usedPercent: used, resetsAt: reset,
                                     window: (w["window_minutes"] as? Int).map { TimeInterval($0 * 60) })
                }
            }
        default: break
        }
    }
}


// MARK: - Saved scan progress

/// A versioned JSON file in Application Support. A missing, unreadable or older-version
/// file is ignored, and the scan simply starts from scratch.
struct ScanCache<State: Codable> {
    /// 2: days carry estimated cost, so older progress is dropped and the last 30 days are read again once.
    /// 3: days carry the subagents' share.
    /// 4: Codex is counted per request (forks, resumed sessions, compaction, fast mode) and Claude Code's advisor
    ///    calls are counted, so the last 30 days are read again once with the corrected counts.
    /// 5: a fork's own first request is counted when it follows the fork at once (Codex 0.171 copies no history).
    static var version: Int { 5 }
    let url: URL

    private struct Envelope: Codable {
        let version: Int
        let state: State
    }

    func load() -> State? {
        guard let data = try? Data(contentsOf: url),
              let env = try? JSONDecoder().decode(Envelope.self, from: data),
              env.version == Self.version else { return nil }
        return env.state
    }

    func save(_ state: State) {
        guard let data = try? JSONEncoder().encode(Envelope(version: Self.version, state: state)) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// ~/Library/Application Support/Dashbar/<name> (Dashbar Local for a local build, so the two never share files)
    static func defaultURL(_ name: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? homeDir.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(BuildInfo.appName, isDirectory: true).appendingPathComponent(name)
    }
}
