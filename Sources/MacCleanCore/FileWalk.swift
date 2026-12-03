import Foundation

/// Read-only file tree walking with `fts`, like `du` and `find`: never follows symlinks and
/// never crosses onto another volume.
public enum FileWalk {
    public struct Entry {
        public let path: String
        public let name: String
        public let level: Int
        public let isDirectory: Bool
        public let isRegularFile: Bool
        public let isSymlink: Bool
        /// A folder macOS wouldn't let us list (usually missing Full Disk Access).
        public let unreadable: Bool
        public let stat: stat
    }

    public enum Action { case `continue`, skipChildren, stop }

    /// Walks `root`. Returns false when some entries could not be read (usually missing
    /// Full Disk Access), so callers can say a size may be higher than shown.
    @discardableResult
    public static func walk(_ root: String, _ body: (Entry) -> Action) -> Bool {
        var complete = true
        let cPath = strdup(root)
        defer { free(cPath) }
        var argv: [UnsafeMutablePointer<CChar>?] = [cPath, nil]
        guard let fts = fts_open(&argv, FTS_PHYSICAL | FTS_XDEV | FTS_NOCHDIR, nil) else { return false }
        defer { fts_close(fts) }
        while let ent = fts_read(fts) {
            if Task.isCancelled { return false }
            let info = Int32(ent.pointee.fts_info)
            switch info {
            case FTS_DP:
                continue  // post-order visit of a folder; already counted
            case FTS_DNR, FTS_ERR, FTS_NS:
                complete = false
                if info == FTS_NS { continue }
            default:
                break
            }
            guard let sp = ent.pointee.fts_statp else { continue }
            let path = String(cString: ent.pointee.fts_path)
            let e = Entry(
                path: path,
                name: (path as NSString).lastPathComponent,
                level: Int(ent.pointee.fts_level),
                isDirectory: info == FTS_D || info == FTS_DNR || info == FTS_DC,
                isRegularFile: info == FTS_F,
                isSymlink: info == FTS_SL || info == FTS_SLNONE,
                unreadable: info == FTS_DNR || info == FTS_ERR,
                stat: sp.pointee)
            switch body(e) {
            case .continue: break
            case .skipChildren: fts_set(fts, ent, FTS_SKIP)
            case .stop: return complete
            }
        }
        return complete
    }

    public struct Size: Sendable, Hashable {
        public var bytes: Int64
        /// True when everything could be read.
        public var complete: Bool
        public static let zero = Size(bytes: 0, complete: true)
    }

    /// Allocated size on disk, like `du -sk` (hard links counted once).
    public static func allocatedSize(_ path: String) -> Size {
        var st = stat()
        guard lstat(path, &st) == 0 else { return .zero }
        var seen = Set<InodeKey>()
        var total: Int64 = 0
        let complete = walk(path) { e in
            if !e.isDirectory && e.stat.st_nlink > 1 {
                guard seen.insert(InodeKey(dev: e.stat.st_dev, ino: e.stat.st_ino)).inserted else { return .continue }
            }
            total += Int64(e.stat.st_blocks) * 512
            return .continue
        }
        return Size(bytes: total, complete: complete)
    }

    /// Regular files under `path` last modified more than `days` days ago (like `find -mtime +days`).
    public static func oldFiles(_ path: String, days: Int, now: Date = Date()) -> (files: [(String, Int64)], complete: Bool) {
        let cutoff = now.timeIntervalSince1970 - Double(days) * 86_400
        var files: [(String, Int64)] = []
        let complete = walk(path) { e in
            if e.isRegularFile && Double(e.stat.st_mtimespec.tv_sec) < cutoff {
                files.append((e.path, Int64(e.stat.st_blocks) * 512))
            }
            return .continue
        }
        return (files, complete)
    }

    /// Size that cleaning this item would remove.
    public static func cleanableSize(_ path: String, mode: CleanMode) -> Size {
        switch mode {
        case .contents, .directory:
            return allocatedSize(path)
        case .olderThan(let days):
            let r = oldFiles(path, days: days)
            return Size(bytes: r.files.reduce(0) { $0 + $1.1 }, complete: r.complete)
        }
    }

    private struct InodeKey: Hashable { let dev: dev_t; let ino: ino_t }
}
