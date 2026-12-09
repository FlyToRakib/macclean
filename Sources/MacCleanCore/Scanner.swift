import Foundation

public struct ItemScan: Identifiable, Sendable, Hashable {
    public var id: String { item.id }
    public let item: SafeItem
    public let path: String
    public let exists: Bool
    public var size: FileWalk.Size
    public var inUse: Bool
    /// Set when the path guard refuses the item; it can't be selected.
    public let refusal: String?

    public var isCleanable: Bool { exists && refusal == nil && !inUse && size.bytes > 0 }
}

public struct ReviewItem: Identifiable, Sendable, Hashable {
    public enum Kind: String, Sendable { case folder, appData, largeFile, nodeModules }
    public var id: String { path }
    public let kind: Kind
    public let title: String
    public let path: String
    public let bytes: Int64
    public let note: String
}

public struct ReviewReport: Sendable {
    public var folders: [ReviewItem] = []
    public var appData: [ReviewItem] = []
    public var largeFiles: [ReviewItem] = []
    public var oldNodeModules: [ReviewItem] = []
    public var localSnapshots: Int = 0
    public var trashReadable: Bool = true
    public init() {}
}

public struct DiskSpace: Sendable, Equatable, Codable {
    public let total: Int64
    /// Free right now, like `df` (blocks available to you).
    public let available: Int64
    /// What Finder and System Settings call "available": free space plus what macOS can free by
    /// itself when an app needs room (caches it manages, iCloud copies, local snapshots). nil if
    /// the volume doesn't report it.
    public var importantAvailable: Int64? = nil

    public init(total: Int64, available: Int64, importantAvailable: Int64? = nil) {
        self.total = total
        self.available = available
        self.importantAvailable = importantAvailable
    }

    public var used: Int64 { max(0, total - available) }

    /// Space macOS can free on its own ("purgeable"). 0 when unknown.
    public var purgeable: Int64 { max(0, (importantAvailable ?? available) - available) }

    /// Same numbers as `df` for the volume holding `path`, plus the purgeable-aware figure.
    public static func forVolume(of path: String) -> DiskSpace? {
        var s = statfs()
        guard statfs(path, &s) == 0 else { return nil }
        let bs = Int64(s.f_bsize)
        let important = (try? URL(fileURLWithPath: path)
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
        return DiskSpace(total: Int64(s.f_blocks) * bs, available: Int64(s.f_bavail) * bs,
                         importantAvailable: important.map { Int64($0) })
    }
}

public struct Scanner: Sendable {
    public let pathGuard: PathGuard
    public let running: RunningAppChecking
    public let items: [SafeItem]

    public init(pathGuard: PathGuard, running: RunningAppChecking = RunningApps(), items: [SafeItem] = Allowlist.items) {
        self.pathGuard = pathGuard
        self.running = running
        self.items = items
    }

    public var home: String { pathGuard.home }

    /// Sizes every allowlist item, biggest first. Read-only.
    public func scanSafeItems() async -> [ItemScan] {
        let snapshot = running.snapshot()
        let results = await withTaskGroup(of: ItemScan.self) { group in
            for item in items {
                group.addTask {
                    let path = item.path(home: home)
                    var refusal: String?
                    let exists = FileManager.default.fileExists(atPath: path)
                    if exists {
                        do { try pathGuard.checkFolder(path) } catch { refusal = "\(error)" }
                    }
                    let size = exists ? FileWalk.cleanableSize(path, mode: item.mode) : .zero
                    let inUse = item.owner.map { RunningApps.matches($0, in: snapshot) } ?? false
                    return ItemScan(item: item, path: path, exists: exists, size: size, inUse: inUse, refusal: refusal)
                }
            }
            var out: [ItemScan] = []
            for await r in group { out.append(r) }
            return out
        }
        return results.sorted { $0.size.bytes > $1.size.bytes }
    }

    /// Re-checks only which items are in use (cheap; used while the window is open).
    public func refreshInUse(_ scans: [ItemScan]) -> [ItemScan] {
        let snapshot = running.snapshot()
        return scans.map { s in
            var s = s
            s.inUse = s.item.owner.map { RunningApps.matches($0, in: snapshot) } ?? false
            return s
        }
    }

    // MARK: - Review (report only; nothing here is ever deleted)

    public static let reviewFolders: [(String, String, String)] = [
        ("Downloads", "Downloads", "Files you downloaded. Sort by size in Finder and remove what you no longer need."),
        (".Trash", "Trash", "Empty the Trash in Finder to free this space."),
        ("Library/Application Support/MobileSync/Backup", "iPhone and iPad backups", "Old device backups. Manage them in Finder under your device."),
        ("Library/Developer/Xcode/Archives", "Xcode archives", "Builds you archived for release. Keep the ones you may need to symbolicate."),
        ("Library/Developer/Xcode/iOS DeviceSupport", "Xcode device support", "Debug symbols for devices; Xcode downloads them again when you connect a device."),
        ("Library/Containers/com.docker.docker", "Docker data", "Images and volumes. Clean them inside Docker (for example `docker system prune`) only if you don't need them."),
    ]

    public func scanReview() async -> ReviewReport {
        var r = ReviewReport()
        let fm = FileManager.default

        for (rel, title, note) in Self.reviewFolders {
            let p = home + "/" + rel
            guard fm.fileExists(atPath: p) else { continue }
            let size = FileWalk.allocatedSize(p).bytes
            if size > 100 * 1024 * 1024 {
                r.folders.append(ReviewItem(kind: .folder, title: title, path: p, bytes: size, note: note))
            }
        }

        let appSupport = home + "/Library/Application Support"
        if let names = try? fm.contentsOfDirectory(atPath: appSupport) {
            let sized = names.map { n -> ReviewItem in
                let p = appSupport + "/" + n
                return ReviewItem(kind: .appData, title: n, path: p, bytes: FileWalk.allocatedSize(p).bytes,
                                  note: "Data the app keeps. Remove it from inside the app, or uninstall the app.")
            }
            r.appData = Array(sized.sorted { $0.bytes > $1.bytes }.prefix(5))
        }

        // One walk of the home folder for large files and stale node_modules.
        let library = home + "/Library", trash = home + "/.Trash"
        let oneGB: Int64 = 1 << 30
        let cutoff = Date().timeIntervalSince1970 - 90 * 86_400
        var large: [ReviewItem] = []
        var nodeModules: [String] = []
        FileWalk.walk(home) { e in
            if e.path == library || e.path == trash { return .skipChildren }
            if e.isRegularFile && Int64(e.stat.st_size) > oneGB {
                large.append(ReviewItem(kind: .largeFile, title: e.name, path: e.path,
                                        bytes: Int64(e.stat.st_blocks) * 512,
                                        note: "A large file. Move it to an external drive or delete it if you don't need it."))
            }
            if e.isDirectory && e.name == "node_modules" && e.level <= 6
                && !e.path.contains("/node_modules/")
                && !(e.path.dropFirst(home.count + 1).hasPrefix("."))
                && Double(e.stat.st_mtimespec.tv_sec) < cutoff {
                nodeModules.append(e.path)
            }
            return .continue
        }
        r.largeFiles = Array(large.sorted { $0.bytes > $1.bytes }.prefix(10))
        r.oldNodeModules = Array(nodeModules.prefix(50).map { p in
            ReviewItem(kind: .nodeModules, title: (p as NSString).deletingLastPathComponent.replacingOccurrences(of: home, with: "~"),
                       path: p, bytes: FileWalk.allocatedSize(p).bytes,
                       note: "Not changed in 90+ days. Delete it in that project if you're done with it; `npm install` brings it back.")
        }.sorted { $0.bytes > $1.bytes }.prefix(10))

        r.localSnapshots = Self.localSnapshotCount()
        r.trashReadable = (try? fm.contentsOfDirectory(atPath: trash)) != nil
        return r
    }

    /// Number of Time Machine local snapshots (read-only `tmutil listlocalsnapshots /`).
    public static func localSnapshotCount() -> Int {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tmutil")
        p.arguments = ["listlocalsnapshots", "/"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return 0 }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).components(separatedBy: "\n").filter { $0.contains("com.apple") }.count
    }
}
