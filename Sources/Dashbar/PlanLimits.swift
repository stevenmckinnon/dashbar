import Foundation
import Security

/// Experimental, off by default: Claude plan usage (5-hour and weekly windows) from Anthropic's endpoint.
/// The recommended way is Claude Code's status line (`StatusLineBridge`), which needs neither of these.
///
/// Claude doesn't store these limits on disk. Claude Code's own `/usage` screen fetches them from an
/// undocumented Anthropic endpoint using its sign-in, which it keeps in the macOS Keychain. With the
/// user's opt-in, Dashbar reads that sign-in the way Claude Code does (with macOS's `security` tool) and
/// makes the same read-only request. It never refreshes or stores the token: when the sign-in has expired it asks the user to
/// open Claude Code, which refreshes it, so Claude Code's session is never disturbed.
enum ClaudePlanLimits {
    static let keychainService = "Claude Code-credentials"
    static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    struct Result: Equatable {
        var limits: [RateLimit] = []
        var plan: String?
        /// What went wrong, phrased with what to do next. Nil on success.
        var problem: String?
        /// The sign-in is expired or rejected, which Claude Code itself can fix by making any request.
        var needsSignIn = false
        var fetchedAt = Date()
        /// A failure that clears up by itself (rate limited, a server error, no connection): worth waiting out,
        /// and not a reason to throw away the last good reading.
        var transient = false
        /// How long Anthropic asked us to wait (`Retry-After`), when it said.
        var retryAfter: TimeInterval?
        /// Set on limits kept from an earlier reading: why the latest fetch didn't replace them.
        var stale: Stale?
        /// Where the reading came from.
        var source: Source = .endpoint
        /// The Keychain entry whose sign-in was used (a name, not a secret), to say which account the limits are for.
        var keychainService: String? = nil
    }

    enum Source: Equatable {
        /// Saved by the status line bridge after a Claude Code reply (no network, no Keychain).
        case statusLine
        /// Asked from Anthropic's usage endpoint with Claude Code's sign-in (experimental).
        case endpoint
    }

    enum Stale: Equatable {
        case rateLimited, failed
        /// The longer explanation, for the tooltip.
        var explanation: String {
            switch self {
            case .rateLimited: return ClaudePlanLimits.rateLimitedMessage
            case .failed: return "The last check failed (no connection, or a problem at Anthropic). Dashbar will try again."
            }
        }
    }

    struct Credentials {
        let token: String
        let expiresAt: Date?
        let plan: String?
        /// Which Keychain entry it came from (a name, not a secret).
        var service: String? = nil
    }

    // The sign-in is kept in memory while it's valid, so the Keychain is only read at launch, when the sign-in
    // expires, or when Claude rejects it.
    private static let lock = NSLock()
    private static var cached: Credentials?
    private static let rememberedServiceKey = "claudeCredentialService"

    static func fetch() async -> Result {
        let first = await request(with: currentCredentials(forceReread: false))
        // Claude Code may have refreshed its sign-in since we read it: re-read once and retry.
        if first.rejected { return await request(with: currentCredentials(forceReread: true)).result }
        return first.result
    }

    /// Asks Claude Code to refresh its own sign-in by making one tiny request (`claude -p`, on the cheapest
    /// model, without saving a session, with no tools, and in safe mode so the user's hooks, MCP servers, skills
    /// and CLAUDE.md aren't loaded). Claude Code renews the sign-in as part of making it. Dashbar never
    /// touches the token itself. Returns an error message, or nil when Claude Code ran and exited cleanly.
    static func refreshSignIn() async -> String? {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .utility).async {
                // A login and interactive shell, so `claude` is found when only `.zshrc` adds its folder to the PATH.
                let outcome = runInOwnGroup("/bin/zsh", ["-ilc", "claude -p ok --model haiku --no-session-persistence --safe-mode --tools \"\""],
                                            directory: FileManager.default.temporaryDirectory.path, timeout: 60)
                switch outcome {
                case .couldNotStart:
                    cont.resume(returning: "Couldn't start Claude Code. Run `claude` in a terminal once, then retry.")
                case .timedOut:
                    cont.resume(returning: "Claude Code took too long to answer. Run `claude` in a terminal once, then retry.")
                case .exited(let status):
                    cont.resume(returning: status == 0 ? nil
                        : "Claude Code couldn't refresh the sign-in (it may need you to sign in again). Run `claude` in a terminal, then retry.")
                }
            }
        }
    }

    enum RunOutcome: Equatable { case exited(Int32), timedOut, couldNotStart }

    /// Runs a program with no input or output, in a process group of its own, and waits up to `timeout` seconds. On the
    /// timeout the whole group is stopped (SIGTERM, then SIGKILL after `grace`), so `claude`, started by the shell, and
    /// anything `.zshrc` started go with the shell instead of running on without it. Blocks: call it off the main thread.
    static func runInOwnGroup(_ path: String, _ arguments: [String], directory: String, timeout: TimeInterval,
                              grace: TimeInterval = 2) -> RunOutcome {
        var actions: posix_spawn_file_actions_t?
        var attr: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attr)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attr) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addchdir_np(&actions, directory)
        // Its own group (pgid = its pid); only the three descriptors above; default signal handling and an empty mask.
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT
                                              | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK))
        posix_spawnattr_setpgroup(&attr, 0)
        var all = sigset_t(), none = sigset_t()
        sigfillset(&all)
        sigemptyset(&none)
        posix_spawnattr_setsigdefault(&attr, &all)
        posix_spawnattr_setsigmask(&attr, &none)

        let argv: [UnsafeMutablePointer<CChar>?] = ([path] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        guard posix_spawn(&pid, path, &actions, &attr, argv, environ) == 0 else { return .couldNotStart }

        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            var status: Int32 = 0
            let r = waitpid(pid, &status, WNOHANG)
            if r == pid { return .exited((status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)) }
            if r < 0 && errno != EINTR { return .exited(-1) }
            Thread.sleep(forTimeInterval: 0.1)
        }
        // The shell isn't reaped until the end, so its group id can't be reused by another process meanwhile.
        kill(-pid, SIGTERM)
        Thread.sleep(forTimeInterval: grace)
        kill(-pid, SIGKILL)   // whatever is left of the group, the shell included
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        return .timedOut
    }

    private static func currentCredentials(forceReread: Bool) -> Read {
        lock.lock(); defer { lock.unlock() }
        if !forceReread, let c = cached, (c.expiresAt ?? .distantFuture) > Date() { return .success(c) }
        let read = readCredentials()
        if case .success(let c) = read { cached = c } else { cached = nil }
        return read
    }

    private static func request(with read: Read) async -> (result: Result, rejected: Bool) {
        var out = await untaggedRequest(with: read)
        if case .success(let c) = read { out.result.keychainService = c.service }
        return out
    }

    private static func untaggedRequest(with read: Read) async -> (result: Result, rejected: Bool) {
        let creds: Credentials
        switch read {
        case .failure(let message): return (Result(problem: message), false)
        case .success(let c): creds = c
        }
        if let expiry = creds.expiresAt, expiry < Date() {
            return (Result(plan: creds.plan, problem: expiredMessage(expiry), needsSignIn: true), false)
        }

        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.setValue("Bearer \(creds.token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Dashbar", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            switch status {
            case 200:
                let limits = parse(data)
                return (limits.isEmpty
                    ? Result(plan: creds.plan, problem: "Anthropic's reply had no plan limits Dashbar recognises. Its format may have changed, so check for a Dashbar update, or read limits from Claude Code's status line instead (Settings → Integrations).")
                    : Result(limits: limits, plan: creds.plan), false)
            case 429:
                let wait = retryAfter((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After"))
                return (Result(plan: creds.plan, problem: rateLimitedMessage, transient: true, retryAfter: wait), false)
            case 500...599:
                return (Result(plan: creds.plan, problem: "Anthropic's usage service had a problem (error \(status)). Dashbar will try again shortly.", transient: true), false)
            case 401, 403:
                return (Result(plan: creds.plan, problem: "Claude didn't accept the sign-in. Run `claude` in a terminal once to refresh it, then retry.", needsSignIn: true), true)
            default:
                return (Result(plan: creds.plan, problem: "Anthropic didn't return plan limits (error \(status)). Check for a Dashbar update, or read limits from Claude Code's status line instead (Settings → Integrations)."), false)
            }
        } catch {
            return (Result(plan: creds.plan, problem: "Couldn't reach Anthropic to load plan limits. Check your connection.", transient: true), false)
        }
    }

    // MARK: Waiting out failures

    static let rateLimitedMessage = "Claude is limiting how often plan usage can be read. This often happens when another app, or another copy of Dashbar, is asking too."

    /// `Retry-After` as seconds, from either form the header allows: a number of seconds or an HTTP date.
    static func retryAfter(_ header: String?, now: Date = Date()) -> TimeInterval? {
        guard let header = header?.trimmingCharacters(in: .whitespaces), !header.isEmpty else { return nil }
        if let seconds = Double(header) { return max(0, seconds) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: header).map { max(0, $0.timeIntervalSince(now)) }
    }

    /// How long to wait after the `failures`-th failure in a row: what Anthropic asked for if it said
    /// (but at least a minute), else 2, 4, 8… minutes, up to half an hour.
    static func backoff(failures: Int, retryAfter: TimeInterval?) -> TimeInterval {
        if let retryAfter { return min(max(retryAfter, 60), 3600) }
        return min(120 * pow(2, Double(max(failures, 1) - 1)), 1800)
    }

    /// What to show after a fetch: a transient failure keeps the last good limits, with a note, instead of
    /// replacing them with an error. Anything else (success, or a problem the user has to fix) is shown as is.
    /// Windows whose reset has passed since are dropped: their numbers no longer apply (as `ClaudeStatusLine.Reading.current`).
    static func keepingLastGood(_ previous: Result?, _ new: Result, now: Date = Date()) -> Result {
        guard new.transient, let previous, previous.problem == nil else { return new }
        var kept = previous
        kept.limits = previous.limits.filter { stillApplies($0, now: now) }
        guard !kept.limits.isEmpty else { return new }
        kept.stale = new.problem == rateLimitedMessage ? .rateLimited : .failed
        return kept
    }

    /// False once a window's reset time has passed: the reading was for a window that is over. One with no reset time
    /// (extra usage) always applies.
    static func stillApplies(_ limit: RateLimit, now: Date) -> Bool {
        (limit.resetsAt ?? .distantFuture) > now
    }

    // MARK: Sharing between copies

    /// The last reading and any backoff, shared by every copy of Dashbar on this Mac (the installed release and a
    /// local build), so only one of them asks Claude. Holds usage percentages and reset times, never the sign-in.
    struct Shared: Codable {
        var fetchedAt: Date?
        var plan: String?
        var limits: [RateLimit] = []
        /// No copy asks before this.
        var retryAt: Date?
        /// Which Keychain entry the reading used, so the account's name survives being shared.
        var service: String?

        static let defaultURL = homeDir.appendingPathComponent("Library/Caches/Dashbar/claude-plan.json")

        enum Decision: Equatable { case useShared, wait(Date), fetch }

        /// A reading another copy made recently is used as is (the regular check is every 5 minutes, so anything
        /// younger than 4 is current; Retry and Refresh still accept one under a minute old). A backoff another copy
        /// is waiting out is waited out here too. Otherwise, ask.
        func decide(now: Date = Date(), force: Bool) -> Decision {
            if let retryAt, retryAt > now { return .wait(retryAt) }
            if let fetchedAt, !limits.isEmpty, now.timeIntervalSince(fetchedAt) < (force ? 60 : 240) { return .useShared }
            return .fetch
        }

        func result(stale: Stale? = nil) -> Result {
            var r = Result(limits: limits, plan: plan, fetchedAt: fetchedAt ?? Date())
            r.stale = stale
            r.keychainService = service
            return r
        }

        static func load(from url: URL = defaultURL) -> Shared? {
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(Shared.self, from: data)
        }

        func save(to url: URL = defaultURL) {
            guard let data = try? JSONEncoder().encode(self) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: Keychain (read-only)

    enum Read { case success(Credentials), failure(String) }

    /// Claude Code saves its sign-in as "Claude Code-credentials", or with a suffix when it runs with a
    /// custom config folder. There can be several, some stale, so read each and use the best one.
    static func readCredentials() -> Read {
        let services = credentialServices()
        guard !services.isEmpty else {
            return .failure("No Claude Code sign-in found in your Keychain. Run `claude` in a terminal and sign in, then retry.")
        }
        // Try the entry that worked last time first; only fall back to reading the others if it's missing or stale.
        let remembered = UserDefaults.standard.string(forKey: rememberedServiceKey)
        let ordered = services.sorted { a, _ in a == remembered }
        var found: [Credentials] = []
        var denied = false
        for service in ordered {
            var data = readWithSecurityTool(service: service)
            if data.flatMap(parseCredentials) == nil {
                // Not readable that way (an entry Claude Code didn't write with `security`): read it directly,
                // which macOS asks about.
                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecReturnData as String: true,
                    kSecMatchLimit as String: kSecMatchLimitOne,
                ]
                var item: CFTypeRef?
                let status = SecItemCopyMatching(query as CFDictionary, &item)
                data = status == errSecSuccess ? item as? Data : nil
                if [errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed].contains(status) { denied = true }
            }
            if let data, var creds = parseCredentials(data) {
                creds.service = service
                found.append(creds)
                if service == remembered, (creds.expiresAt ?? .distantFuture) > Date() { break }   // good enough
            }
        }
        if let best = best(of: found) {
            if let service = best.service { UserDefaults.standard.set(service, forKey: rememberedServiceKey) }
            return .success(best)
        }
        return .failure(denied
            ? "Keychain access wasn't allowed. Turn the setting off and on to be asked again."
            : "Found Claude Code's sign-in but couldn't read it. Its format may have changed, so check for a Dashbar update.")
    }

    /// Reads an entry with `/usr/bin/security`, the tool Claude Code itself saves and reads its sign-in with. The entry
    /// trusts that tool, so macOS doesn't ask. Reading it as Dashbar instead asked again after every sign-in renewal:
    /// Claude Code rewrites the entry when it renews (about daily), which drops the "Always Allow" given to Dashbar.
    /// The output goes straight into memory; it is never logged or saved. Nil if the tool fails or takes too long.
    static func readWithSecurityTool(service: String) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", service, "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: timeout)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        timeout.cancel()
        guard p.terminationReason == .exit, p.terminationStatus == 0 else { return nil }
        return trimmedOutput(data)
    }

    /// `security -w` prints the secret followed by a newline.
    static func trimmedOutput(_ data: Data) -> Data? {
        var bytes = data
        while let last = bytes.last, last == 0x0A || last == 0x0D { bytes.removeLast() }
        return bytes.isEmpty ? nil : bytes
    }

    /// Names of every Claude Code sign-in entry. Listing names reads no secrets and needs no permission.
    static func credentialServices() -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll,
        ]
        var items: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &items) == errSecSuccess,
              let list = items as? [[String: Any]] else { return [] }
        let names = list.compactMap { $0[kSecAttrService as String] as? String }
            .filter { $0 == keychainService || $0.hasPrefix(keychainService + "-") }
        return Array(Set(names)).sorted { $0 == keychainService ? true : ($1 == keychainService ? false : $0 < $1) }
    }

    /// The sign-in to use: an unexpired one if any, latest expiry first; otherwise the most recent expired one,
    /// so the message can say how stale it is.
    static func best(of candidates: [Credentials], now: Date = Date()) -> Credentials? {
        let valid = candidates.filter { ($0.expiresAt ?? .distantFuture) > now }
        let pool = valid.isEmpty ? candidates : valid
        return pool.max { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
    }

    static func expiredMessage(_ expiry: Date, now: Date = Date()) -> String {
        let ago = RelativeDateTimeFormatter().localizedString(for: expiry, relativeTo: now)
        return "The Claude Code sign-in in your Keychain expired \(ago). Run `claude` in a terminal once to refresh it, then retry. (The Desktop app doesn't update this sign-in.)"
    }

    static func parseCredentials(_ data: Data) -> Credentials? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = obj["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else { return nil }
        let expires = (oauth["expiresAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        return Credentials(token: token, expiresAt: expires, plan: planName(oauth))
    }

    /// "Max 20x", "Max 5x", "Pro"
    static func planName(_ oauth: [String: Any]) -> String? {
        guard let type = (oauth["subscriptionType"] as? String)?.lowercased(), !type.isEmpty else { return nil }
        var name = type.prefix(1).uppercased() + type.dropFirst()
        if let tier = (oauth["rateLimitTier"] as? String)?.lowercased(),
           let multiplier = tier.split(separator: "_").last(where: { $0.hasSuffix("x") && Int($0.dropLast()) != nil }) {
            name += " " + multiplier
        }
        return name
    }

    // MARK: Response

    /// Reads every window in the response that has a utilization, e.g. `five_hour`, `seven_day`,
    /// `seven_day_opus`, plus per-model weekly limits from the newer `limits` list (Fable) and extra usage
    /// with its amounts (`spend`, else `extra_usage`). Utilization is a percentage; reset times are ISO 8601.
    /// Each label appears once: where two fields describe the same limit, the newer form wins.
    static func parse(_ data: Data) -> [RateLimit] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let order = ["five_hour": 0, "seven_day": 1, "seven_day_sonnet": 2, "seven_day_opus": 3]
        var found: [(Int, RateLimit)] = scopedWeekly(obj["limits"]).map { (order[$0.key] ?? 4, $0.limit) }
        found += obj.compactMap { key, value -> (Int, RateLimit)? in
            guard !creditKeys.contains(key), let window = value as? [String: Any],
                  let used = (window["utilization"] as? NSNumber)?.doubleValue else { return nil }
            let reset = resetDate(window["resets_at"])
            let rank = order[key] ?? (fableKeys.contains(key) ? 4 : 9)
            return (rank, RateLimit(label: label(for: key), usedPercent: used, resetsAt: reset, window: Self.window(for: key)))
        }
        if let extra = extraUsage(obj) { found.append((10, extra)) }
        var seen = Set<String>()
        return found
            .filter { seen.insert($0.1.label).inserted }
            .sorted { ($0.0, $0.1.label) < ($1.0, $1.1.label) }
            .map(\.1)
    }

    /// The fields that carry extra usage, read by `extraUsage` rather than as plain windows.
    static let creditKeys: Set<String> = ["extra_usage", "spend"]
    /// The top-level names Fable's weekly limit has had, before the `limits` list.
    static let fableKeys: Set<String> = ["seven_day_fable", "fable_weekly", "fable_seven_day"]

    /// Per-model weekly limits from the `limits` list: `{"kind": "weekly_scoped", "percent": 12,
    /// "resets_at": "…", "scope": {"model": {"display_name": "Fable"}}}`. Other kinds are left alone: their
    /// windows aren't known. The key is the matching top-level name, for ordering ("seven_day_opus").
    static func scopedWeekly(_ value: Any?) -> [(key: String, limit: RateLimit)] {
        guard let entries = value as? [[String: Any]] else { return [] }
        return entries.compactMap { entry -> (key: String, limit: RateLimit)? in
            guard entry["kind"] as? String == "weekly_scoped",
                  let used = (entry["percent"] as? NSNumber)?.doubleValue, used.isFinite,
                  let name = ((entry["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String,
                  !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let model = name.trimmingCharacters(in: .whitespaces)
            let limit = RateLimit(label: RateLimit.name(window: 7 * 86400) + " · " + model, usedPercent: used,
                                  resetsAt: resetDate(entry["resets_at"]), window: 7 * 86400)
            return ("seven_day_" + model.lowercased(), limit)
        }
    }

    /// A reset time as ISO 8601, or as epoch seconds or milliseconds (the `limits` list hasn't promised which).
    static func resetDate(_ value: Any?) -> Date? {
        if let s = value as? String {
            if let n = Double(s.trimmingCharacters(in: .whitespaces)) { return epoch(n) }
            return Date.fromISO(s)
        }
        return (value as? NSNumber).flatMap { epoch($0.doubleValue) }
    }

    private static func epoch(_ n: Double) -> Date? {
        guard n.isFinite, n > 0 else { return nil }
        return Date(timeIntervalSince1970: n > 10_000_000_000 ? n / 1000 : n)
    }

    /// Extra usage, the monthly spending cap past the plan's own limits, with what's spent of it.
    /// `spend` is the newer form (amounts in minor units with their `exponent` and `currency`); older responses
    /// have `extra_usage` (`used_credits` and `monthly_limit` in minor units, `decimal_places`). Turned off, or
    /// with neither an amount nor a percentage, there's no row.
    static func extraUsage(_ obj: [String: Any]) -> RateLimit? {
        let name = Self.label(for: "extra_usage")
        if let spend = obj["spend"] as? [String: Any], spend["enabled"] as? Bool != false {
            let used = money(spend["used"] as? [String: Any])
            let cap = money(spend["limit"] as? [String: Any]) ?? money((spend["cap"] as? [String: Any])?["money"] as? [String: Any])
            if let cap, cap.amount > 0 {
                let percent = (spend["percent"] as? NSNumber)?.doubleValue ?? used.map { $0.amount / cap.amount * 100 }
                if let percent, percent.isFinite {
                    let credits = RateLimit.Credits(spent: used?.amount, limit: cap.amount, currency: used?.currency ?? cap.currency)
                    return RateLimit(label: name, usedPercent: min(max(percent, 0), 100), resetsAt: nil, credits: credits)
                }
            }
        }
        guard let extra = obj["extra_usage"] as? [String: Any], extra["is_enabled"] as? Bool != false else { return nil }
        let places = (extra["decimal_places"] as? NSNumber)?.intValue ?? 2
        let currency = (extra["currency"] as? String).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
        let cap = money(minor: extra["monthly_limit"], exponent: places, currency: currency)
        let used = money(minor: extra["used_credits"], exponent: places, currency: currency)
        // Amounts first: `utilization` has been seen as a 0–1 fraction as well as a percentage.
        let percent: Double?
        if let cap, cap.amount > 0, let used { percent = used.amount / cap.amount * 100 }
        else { percent = (extra["utilization"] as? NSNumber)?.doubleValue }
        guard let percent, percent.isFinite else { return nil }
        let credits = cap.flatMap { $0.amount > 0 ? RateLimit.Credits(spent: used?.amount, limit: $0.amount, currency: currency) : nil }
        return RateLimit(label: name, usedPercent: min(max(percent, 0), 100), resetsAt: nil, credits: credits)
    }

    /// `{"amount_minor": 1080, "exponent": 2, "currency": "GBP"}` as 10.80 GBP. An exponent outside 0–6 is refused.
    static func money(_ value: [String: Any]?) -> (amount: Double, currency: String?)? {
        guard let value else { return nil }
        return money(minor: value["amount_minor"], exponent: (value["exponent"] as? NSNumber)?.intValue ?? 2,
                     currency: (value["currency"] as? String).flatMap { $0.isEmpty ? nil : $0 })
    }

    static func money(minor: Any?, exponent: Int, currency: String?) -> (amount: Double, currency: String?)? {
        guard let minor = (minor as? NSNumber)?.doubleValue, minor.isFinite, (0...6).contains(exponent) else { return nil }
        return (minor / pow(10, Double(exponent)), currency)
    }

    /// Window length by key: "five_hour" and "seven_day…", and Fable's other names. Unknown windows get no pace.
    static func window(for key: String) -> TimeInterval? {
        if key == "five_hour" { return 5 * 3600 }
        if key.hasPrefix("seven_day") || fableKeys.contains(key) { return 7 * 86400 }
        return nil
    }

    /// What the menu bar shows: the most-used 5-hour or weekly window, as what is left of it.
    struct MenuBarReading: Equatable {
        let name: String        // "5h" or "week"
        let leftPercent: Int
        /// Nearly used up, or on course to run out before it resets.
        let atRisk: Bool
    }

    /// Which plan window the menu bar shows.
    enum MenuWindow: String, CaseIterable, Identifiable {
        case fiveHour, weekly, both
        var id: String { rawValue }
        var title: String {
            switch self {
            case .fiveHour: return RateLimit.name(window: PlanHistory.Kind.fiveHour.length)
            case .weekly: return RateLimit.name(window: PlanHistory.Kind.weekly.length)
            case .both: return "Both"
            }
        }
    }

    /// What the menu bar shows of the plan: the chosen window, unless only the other one is at risk of running out,
    /// which then shows instead (with its warning) so a choice never hides a limit about to stop you.
    /// Works for any tool's limits: the 5-hour and weekly windows are told apart by their length (`PlanHistory.kind`),
    /// falling back to Claude's labels, and per-model windows ("Weekly · Opus") are left out. So is a window whose reset
    /// has passed since it was read (Codex's limits change only when Codex is used): its numbers no longer apply, as
    /// the runways and the `dashbar` command leave it out too.
    static func menuBarReadings(_ limits: [RateLimit], window: MenuWindow = .fiveHour, prefix: String? = nil,
                                now: Date = Date()) -> [MenuBarReading] {
        let limits = limits.filter { stillApplies($0, now: now) }
        func kind(_ l: RateLimit) -> PlanHistory.Kind? {
            if let k = PlanHistory.kind(of: l) { return k }
            guard l.window == nil else { return nil }
            return l.label == RateLimit.name(window: PlanHistory.Kind.fiveHour.length) ? .fiveHour
                : l.label == RateLimit.name(window: PlanHistory.Kind.weekly.length) ? .weekly : nil
        }
        func reading(_ wanted: PlanHistory.Kind) -> MenuBarReading? {
            guard let l = limits.first(where: { kind($0) == wanted }) else { return nil }
            let used = min(max(l.usedPercent, 0), 100)
            let risky: Bool
            switch l.pace(now: now) {
            case .runsOut?, .usedUp?: risky = true
            default: risky = used >= 90
            }
            let name = wanted == .fiveHour ? "5h" : "week"
            return MenuBarReading(name: prefix.map { "\($0) \(name)" } ?? name, leftPercent: Int((100 - used).rounded()), atRisk: risky)
        }
        let five = reading(.fiveHour), week = reading(.weekly)
        switch window {
        case .both: return [five, week].compactMap { $0 }
        case .fiveHour, .weekly:
            let (chosen, other) = window == .fiveHour ? (five, week) : (week, five)
            guard let chosen else { return other.map { [$0] } ?? [] }
            if let other, other.atRisk, !chosen.atRisk { return [other] }
            return [chosen]
        }
    }

    static func label(for key: String) -> String {
        switch key {
        case "five_hour", "seven_day": return RateLimit.name(window: window(for: key)!)
        case "seven_day_opus": return RateLimit.name(window: 7 * 86400) + " · Opus"
        case "seven_day_sonnet": return RateLimit.name(window: 7 * 86400) + " · Sonnet"
        case _ where fableKeys.contains(key): return RateLimit.name(window: 7 * 86400) + " · Fable"
        default:
            let words = key.replacingOccurrences(of: "_", with: " ")
            return words.prefix(1).uppercased() + words.dropFirst()   // "extra_usage" -> "Extra usage"
        }
    }
}
