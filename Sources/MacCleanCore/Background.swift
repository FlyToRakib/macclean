import Foundation

/// Decides when to warn about low disk space. It only looks at the free-space number; it never
/// scans. It alerts once when space drops below the threshold, then stays quiet until space
/// has recovered past the threshold plus a margin, so it doesn't nag while you hover around it.
public struct LowSpaceMonitor: Sendable, Equatable {
    public var threshold: Int64
    public var rearmMargin: Int64
    public private(set) var armed: Bool

    public init(threshold: Int64, rearmMargin: Int64 = 2_000_000_000, armed: Bool = true) {
        self.threshold = threshold
        self.rearmMargin = rearmMargin
        self.armed = armed
    }

    /// Thresholds the settings offer, in the decimal units Finder shows.
    public static let thresholds: [Int64] = [5, 10, 20, 50].map { $0 * 1_000_000_000 }

    /// Feed it the current free space. True means "send the alert now".
    public mutating func check(available: Int64) -> Bool {
        if available < threshold {
            guard armed else { return false }
            armed = false
            return true
        }
        if available >= threshold + rearmMargin { armed = true }
        return false
    }

    /// Free space as Finder counts it: including what macOS can free by itself.
    public static func available(_ disk: DiskSpace) -> Int64 { disk.importantAvailable ?? disk.available }
}

/// The optional automatic clean. Off by default; when on, it runs only while MacClean is open,
/// only on a short list of caches that rebuild cheaply, only to the Trash, and skips anything
/// in use, exactly like a clean you start yourself.
public enum AutoClean {
    public enum Interval: String, CaseIterable, Sendable, Codable {
        case weekly, monthly

        public var seconds: TimeInterval { self == .weekly ? 7 * 86_400 : 30 * 86_400 }
        public var title: String { self == .weekly ? "Every week" : "Every month" }
    }

    /// Allowlist items an automatic clean may touch. Left out on purpose: app caches (apps may
    /// be using them in ways the in-use check can't see), and big downloads that take long to
    /// get back (Claude VM images, Gradle, Maven, Cargo sources, the pnpm store, Adobe caches).
    public static let itemIDs: Set<String> = [
        "old-logs", "npm-cache", "yarn-cache", "cargo-registry-cache", "xcode-derived-data", "simulator-caches",
    ]

    /// Items smaller than this aren't worth a History entry.
    public static let minBytes: Int64 = 1_000_000

    public static func isDue(lastRun: Date?, interval: Interval, now: Date = Date()) -> Bool {
        guard let lastRun else { return true }
        return now.timeIntervalSince(lastRun) >= interval.seconds
    }

    /// What an automatic clean would clean from a fresh scan: auto-clean items that can be
    /// cleaned now (exist, pass the guard, not in use) and are at least `minBytes`.
    public static func items(from scans: [ItemScan]) -> [SafeItem] {
        scans.filter { itemIDs.contains($0.item.id) && $0.isCleanable && $0.size.bytes >= minBytes }.map(\.item)
    }
}
