import Foundation
import Darwin

/// Process inspection through libproc and sysctl, in place of spawning `lsof` and `ps`.
/// Like those tools without sudo, it sees full detail only for the current user's processes.
enum Proc {
    static func allPIDs() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 else { return [] }
        return pids.prefix(Int(count)).filter { $0 > 0 }
    }

    /// Full path of the executable.
    static func path(_ pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let n = proc_pidpath(pid, &buf, UInt32(buf.count))
        return n > 0 ? String(cString: buf) : nil
    }

    /// Short process name, as `lsof` and Activity Monitor show it.
    static func name(_ pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: 256)
        let n = proc_name(pid, &buf, UInt32(buf.count))
        return n > 0 ? String(cString: buf) : ""
    }

    /// Current working directory.
    static func cwd(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { raw in
            String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
        }
        return path.isEmpty ? nil : path
    }

    /// Resident memory in bytes (what `ps -o rss` reports).
    static func residentBytes(_ pid: pid_t) -> UInt64 {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return 0 }
        return info.pti_resident_size
    }

    /// Parent process and start time.
    static func bsdInfo(_ pid: pid_t) -> (parent: pid_t, started: Date)? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return nil }
        let started = Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1_000_000)
        return (pid_t(info.pbi_ppid), started)
    }

    /// The user that owns the process. The short BSD info answers for other users' processes too.
    static func uid(_ pid: pid_t) -> uid_t? {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { return nil }
        return info.pbsi_uid
    }

    /// What the system says about a pid, for `SessionPID.isLive`. Nothing is spawned and nothing is signalled:
    /// `kill(pid, 0)` only asks whether the process exists and whether this user may signal it.
    static func facts(_ pid: pid_t) -> SessionPID.Facts {
        // kill(0, 0) and kill(-1, 0) address process groups and succeed: never ask about them.
        guard pid > 0 else { return SessionPID.Facts(exists: false) }
        if kill(pid, 0) == 0 {
            // Signallable means ours (or we run as root); the owner check is for that last case.
            let mine = uid(pid).map { $0 == getuid() } ?? true
            return SessionPID.Facts(exists: true, ownedByUser: mine, started: bsdInfo(pid)?.started)
        }
        // EPERM: it exists but belongs to another user (often a root daemon that took a dead session's pid).
        if errno == EPERM { return SessionPID.Facts(exists: true, ownedByUser: false) }
        return SessionPID.Facts(exists: false)
    }

    /// Total CPU time the process has used since it started, in seconds.
    static func cpuSeconds(_ pid: pid_t) -> Double? {
        var info = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
        // Task times are Mach ticks on Apple silicon (nanoseconds on Intel, where the timebase is 1/1).
        let ticks = info.pti_total_user &+ info.pti_total_system
        return Double(ticks) * Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
    }

    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    /// Every process's parent, for walking the process tree.
    static func parents(of pids: [pid_t]) -> [pid_t: pid_t] {
        var map: [pid_t: pid_t] = [:]
        map.reserveCapacity(pids.count)
        for pid in pids { if let info = bsdInfo(pid) { map[pid] = info.parent } }
        return map
    }

    /// The command line, including any title the process set for itself (as `ps -o command` shows).
    static func commandLine(_ pid: pid_t) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return nil }
        // Layout: argc (Int32), exec path, NUL padding, then argc NUL-terminated arguments.
        let argc = buf.withUnsafeBytes { $0.load(as: Int32.self) }
        var i = MemoryLayout<Int32>.size
        while i < size, buf[i] != 0 { i += 1 }   // skip exec path
        while i < size, buf[i] == 0 { i += 1 }   // skip padding
        var args: [String] = []
        var start = i
        while i < size, args.count < argc {
            if buf[i] == 0 {
                args.append(String(decoding: buf[start..<i], as: UTF8.self))
                start = i + 1
            }
            i += 1
        }
        return args.isEmpty ? nil : args.joined(separator: " ")
    }

    /// Paths of the files this process has open (vnodes only; sockets and pipes have none).
    static func openFiles(_ pid: pid_t) -> [String] {
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / stride + 16)
        let got = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
        guard got > 0 else { return [] }
        return fds.prefix(Int(got) / stride).compactMap { fd in
            guard fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) else { return nil }
            var info = vnode_fdinfowithpath()
            let size = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, size) == size else { return nil }
            let path = withUnsafeBytes(of: &info.pvip.vip_path) { raw in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }
            return path.isEmpty ? nil : path
        }
    }

    struct ListeningSocket: Equatable {
        let port: Int
        /// "*" for any address, otherwise the bound address ("127.0.0.1", "[::1]").
        let address: String
    }

    /// TCP sockets this process is listening on.
    static func listeningSockets(_ pid: pid_t) -> [ListeningSocket] {
        let bytes = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytes > 0 else { return [] }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(bytes) / stride + 16)
        let got = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
        guard got > 0 else { return [] }

        var result: [ListeningSocket] = []
        for fd in fds.prefix(Int(got) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var info = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, size) == size,
                  info.psi.soi_kind == SOCKINFO_TCP else { continue }
            let tcp = info.psi.soi_proto.pri_tcp
            guard tcp.tcpsi_state == TSI_S_LISTEN else { continue }
            let ini = tcp.tcpsi_ini
            let port = Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: ini.insi_lport)))
            let socket = ListeningSocket(port: port, address: address(ini))
            if !result.contains(socket) { result.append(socket) }
        }
        return result
    }

    private static func address(_ ini: in_sockinfo) -> String {
        if ini.insi_vflag & UInt8(INI_IPV4) != 0 {
            var addr = ini.insi_laddr.ina_46.i46a_addr4
            if addr.s_addr == 0 { return "*" }
            var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            inet_ntop(AF_INET, &addr, &buf, socklen_t(buf.count))
            return String(cString: buf)
        }
        var addr6 = ini.insi_laddr.ina_6
        var buf = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        inet_ntop(AF_INET6, &addr6, &buf, socklen_t(buf.count))
        let text = String(cString: buf)
        return text == "::" ? "*" : "[\(text)]"
    }
}

// MARK: - One pass over the process table

/// Every process once, for one live refresh: each collector (Codex, Copilot, Google's agents, OpenCode, the servers and
/// what sessions started) reads this instead of listing the process table again. One `PROC_PIDTBSDINFO` call per pid
/// gives the name, parent and start time, exactly as `Proc.name` and `Proc.bsdInfo` would: for another user's process
/// that call is refused, so it has no name, parent or start time here either, as before.
struct ProcessSnapshot {
    struct Entry: Equatable {
        let pid: pid_t
        /// As `Proc.name` gives it; empty for another user's process.
        let name: String
        /// Nil for another user's process (the full BSD info is refused).
        let parent: pid_t?
        let started: Date?
    }

    let entries: [Entry]
    private let byPID: [pid_t: Int]
    private let cache: ProcessInfoCache?

    init(entries: [Entry], cache: ProcessInfoCache? = nil) {
        self.entries = entries
        self.cache = cache
        var map: [pid_t: Int] = [:]
        map.reserveCapacity(entries.count)
        for (i, e) in entries.enumerated() { map[e.pid] = i }
        byPID = map
        cache?.prune(keeping: entries)
    }

    /// Lists every process now. `cache` keeps paths and command lines between refreshes.
    static func take(cache: ProcessInfoCache? = nil) -> ProcessSnapshot {
        let pids = Proc.allPIDs()
        var entries: [Entry] = []
        entries.reserveCapacity(pids.count)
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        for pid in pids {
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else {
                entries.append(Entry(pid: pid, name: "", parent: nil, started: nil))
                continue
            }
            // `proc_name`'s rule: the long name when set, else the short command name.
            let long = withUnsafeBytes(of: &info.pbi_name) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            let name = long.isEmpty
                ? withUnsafeBytes(of: &info.pbi_comm) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) } : long
            let started = Date(timeIntervalSince1970: TimeInterval(info.pbi_start_tvsec) + TimeInterval(info.pbi_start_tvusec) / 1_000_000)
            entries.append(Entry(pid: pid, name: name, parent: pid_t(info.pbi_ppid), started: started))
        }
        return ProcessSnapshot(entries: entries, cache: cache)
    }

    var pids: [pid_t] { entries.map(\.pid) }

    func entry(_ pid: pid_t) -> Entry? { byPID[pid].map { entries[$0] } }

    /// Every process's parent, as `Proc.parents(of:)` gives it (this user's processes only).
    var parents: [pid_t: pid_t] {
        var map: [pid_t: pid_t] = [:]
        map.reserveCapacity(entries.count)
        for e in entries { if let p = e.parent { map[e.pid] = p } }
        return map
    }

    /// The executable's path (`Proc.path`), kept between refreshes for a process whose start time is known.
    func path(_ pid: pid_t) -> String? {
        guard let cache, let key = ProcessInfoCache.key(pid: pid, started: entry(pid)?.started) else { return Proc.path(pid) }
        return cache.path(key) { Proc.path(pid) }
    }

    /// The command line (`Proc.commandLine`), kept between refreshes like `path`.
    func commandLine(_ pid: pid_t) -> String? {
        guard let cache, let key = ProcessInfoCache.key(pid: pid, started: entry(pid)?.started) else { return Proc.commandLine(pid) }
        return cache.commandLine(key) { Proc.commandLine(pid) }
    }
}

/// What doesn't change while a process lives (its executable's path, its command line), so a refresh asks the system
/// only about processes it hasn't seen. Keyed by pid and start time: a pid the system has given to a new process has
/// another start time, so it is never mistaken for the old one. Live queue only.
final class ProcessInfoCache {
    struct Key: Hashable {
        let pid: pid_t
        let started: Date
    }

    private var paths: [Key: String?] = [:]
    private var commandLines: [Key: String?] = [:]

    /// The key a process is cached under, or nil when its start time is unknown (another user's process): without it a
    /// reused pid couldn't be told apart, so it is never cached.
    static func key(pid: pid_t, started: Date?) -> Key? {
        guard pid > 0, let started else { return nil }
        return Key(pid: pid, started: started)
    }

    func path(_ key: Key, read: () -> String?) -> String? {
        if let hit = paths[key] { return hit }
        let value = read()
        paths[key] = .some(value)
        return value
    }

    func commandLine(_ key: Key, read: () -> String?) -> String? {
        if let hit = commandLines[key] { return hit }
        let value = read()
        commandLines[key] = .some(value)
        return value
    }

    /// Forgets processes that have gone, or whose pid now belongs to a process started at another time.
    func prune(keeping entries: [ProcessSnapshot.Entry]) {
        let live = Set(entries.compactMap { Self.key(pid: $0.pid, started: $0.started) })
        if paths.keys.contains(where: { !live.contains($0) }) { paths = paths.filter { live.contains($0.key) } }
        if commandLines.keys.contains(where: { !live.contains($0) }) { commandLines = commandLines.filter { live.contains($0.key) } }
    }

    var count: Int { paths.count + commandLines.count }
}

/// Whether the pid a session file or lock names is still the process that wrote it. After an unclean shutdown the file
/// stays behind and its pid is soon reused, often by a root daemon, so "a process with that pid exists" isn't enough.
/// The rules are pure, so tests drive them with plain values; `Proc.facts` gathers the real ones. When a fact is missing
/// the session is shown: hiding a running agent is worse than showing a dead one for a while.
enum SessionPID {
    /// What libproc and `kill(pid, 0)` say about a pid.
    struct Facts: Equatable {
        var exists: Bool
        /// nil when unknown.
        var ownedByUser: Bool?
        /// When the process started; nil when unknown.
        var started: Date?

        init(exists: Bool, ownedByUser: Bool? = nil, started: Date? = nil) {
            self.exists = exists
            self.ownedByUser = ownedByUser
            self.started = started
        }
    }

    /// How much later than the file's own date the process may seem to have started: start times are kept from boot
    /// time, which moves when the clock is stepped, and session dates are only to the millisecond. A reused pid after
    /// a restart starts far later than this.
    static let tolerance: TimeInterval = 60

    /// A pid as a session file records it: a whole number that fits `pid_t` and names a single process (above 0).
    /// Anything else (a string, a fraction, 3000000000, 0, -1) is no pid, never a crash.
    static func parse(_ value: Any?) -> Int32? {
        guard let n = value as? Int, let pid = Int32(exactly: n), pid > 0 else { return nil }
        return pid
    }

    /// The process exists, is this user's, and didn't start after the file (or lock) that names it was written.
    /// `written` is the latest date known for the file: a real session's process always started before it.
    static func isLive(pid: Int32, facts: Facts, written: Date?) -> Bool {
        guard pid > 0, facts.exists, facts.ownedByUser != false else { return false }
        return startedInTime(facts.started, written: written)
    }

    /// False only when both dates are known and the process started well after the file was written, so it can't be
    /// the process that wrote it.
    static func startedInTime(_ started: Date?, written: Date?) -> Bool {
        guard let started, let written else { return true }
        return started <= written.addingTimeInterval(tolerance)
    }
}
