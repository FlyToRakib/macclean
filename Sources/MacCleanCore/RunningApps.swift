import AppKit
import Foundation

/// Answers "is the app that owns this cache running?".
public protocol RunningAppChecking: Sendable {
    /// Command lines and app bundle paths of running programs.
    func snapshot() -> [String]
}

public extension RunningAppChecking {
    func isRunning(_ owner: OwnerApps?) -> Bool {
        guard let owner else { return false }
        return RunningApps.matches(owner, in: snapshot())
    }
}

public struct RunningApps: RunningAppChecking {
    public init() {}

    public static func matches(_ owner: OwnerApps, in snapshot: [String]) -> Bool {
        let regexes = owner.patterns.compactMap { try? NSRegularExpression(pattern: $0) }
        for s in snapshot {
            let range = NSRange(s.startIndex..., in: s)
            if regexes.contains(where: { $0.firstMatch(in: s, range: range) != nil }) { return true }
        }
        return false
    }

    /// Bundle and executable paths from NSWorkspace, plus the full command line of every process
    /// you own (what `pgrep -f` matches). This process is left out.
    public func snapshot() -> [String] {
        var out: [String] = []
        for app in NSWorkspace.shared.runningApplications where app.processIdentifier != getpid() {
            if let u = app.bundleURL { out.append(u.path) }
            if let u = app.executableURL { out.append(u.path) }
        }
        out.append(contentsOf: Self.commandLines())
        return out
    }

    static func commandLines() -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(getuid())]
        var size = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        let count = size / MemoryLayout<kinfo_proc>.stride + 16
        var procs = [kinfo_proc](repeating: kinfo_proc(), count: count)
        size = count * MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, UInt32(mib.count), &procs, &size, nil, 0) == 0 else { return [] }
        let n = size / MemoryLayout<kinfo_proc>.stride
        let me = getpid()
        var lines: [String] = []
        for i in 0..<n {
            let pid = procs[i].kp_proc.p_pid
            if pid == me || pid == 0 { continue }
            if let line = arguments(of: pid) { lines.append(line) }
        }
        return lines
    }

    /// argv joined with spaces, from KERN_PROCARGS2.
    static func arguments(of pid: pid_t) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return nil }
        let argc = buf.withUnsafeBytes { $0.load(as: Int32.self) }
        var i = MemoryLayout<Int32>.size
        while i < size && buf[i] != 0 { i += 1 }   // executable path
        while i < size && buf[i] == 0 { i += 1 }   // padding
        var args: [String] = []
        while args.count < argc && i < size {
            let start = i
            while i < size && buf[i] != 0 { i += 1 }
            args.append(String(decoding: buf[start..<i], as: UTF8.self))
            i += 1
        }
        return args.isEmpty ? nil : args.joined(separator: " ")
    }
}

/// A fixed list, for tests.
public struct StaticRunningApps: RunningAppChecking {
    public let lines: [String]
    public init(_ lines: [String]) { self.lines = lines }
    public func snapshot() -> [String] { lines }
}
