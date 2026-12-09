import Foundation

/// What a file looked like when it was scanned, so a file that was replaced or changed between
/// the scan and the cleanup is refused instead of trashed.
public struct Fingerprint: Sendable, Hashable, Codable {
    public let device: Int64
    public let inode: UInt64
    public let isDirectory: Bool
    /// Size and modification time of a file. Folders change whenever an app writes inside them,
    /// so only their identity (device + inode) is compared.
    public let fileSize: Int64?
    public let modified: Int64?

    /// nil when the path doesn't exist. Symlinks are described, never followed.
    public static func of(_ path: String) -> Fingerprint? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        let isDir = (st.st_mode & S_IFMT) == S_IFDIR
        return Fingerprint(device: Int64(st.st_dev), inode: UInt64(st.st_ino), isDirectory: isDir,
                           fileSize: isDir ? nil : Int64(st.st_size),
                           modified: isDir ? nil : Int64(st.st_mtimespec.tv_sec))
    }
}

/// One thing the person picked to move to the Trash: an app, a large file, a duplicate...
public struct TrashTarget: Identifiable, Sendable, Hashable {
    public var id: String { path }
    public let path: String
    public let label: String
    public let source: ItemSource
    /// Taken at scan time. The target is refused if the file on disk no longer matches.
    public let fingerprint: Fingerprint
    /// Skipped while this app or tool is running.
    public let owner: OwnerApps?

    public init(path: String, label: String, source: ItemSource, fingerprint: Fingerprint, owner: OwnerApps? = nil) {
        self.path = path
        self.label = label
        self.source = source
        self.fingerprint = fingerprint
        self.owner = owner
    }

    /// Fingerprints `path` now. nil when it doesn't exist.
    public static func scanned(_ path: String, label: String, source: ItemSource, owner: OwnerApps? = nil) -> TrashTarget? {
        Fingerprint.of(path).map { TrashTarget(path: path, label: label, source: source, fingerprint: $0, owner: owner) }
    }
}

/// The second deletion path, for things the person picks one by one. Unlike `Cleaner` it isn't
/// limited to the allowlist, so it is stricter in other ways:
/// - **Trash only.** There is no permanent option.
/// - Every target is re-checked right before it moves: path guard (`checkTarget`), unchanged
///   since the scan, owner not running, and not inside another target of the same run.
/// - Only large files and duplicates may come from inside a personal folder (Documents...).
/// - Never `allowlist` items: those go through `Cleaner`.
public struct TrashAction: Sendable {
    public let pathGuard: PathGuard
    public let running: RunningAppChecking
    public let remover: Remover

    public init(pathGuard: PathGuard, running: RunningAppChecking = RunningApps(), remover: Remover = FileManagerRemover()) {
        self.pathGuard = pathGuard
        self.running = running
        self.remover = remover
    }

    public func run(_ targets: [TrashTarget], progress: (@Sendable (String) -> Void)? = nil) -> CleanRun {
        let freeBefore = DiskSpace.forVolume(of: pathGuard.home)?.available ?? 0
        var run = CleanRun(id: UUID(), date: Date(), method: .trash, items: [], freeBefore: freeBefore, freeAfter: freeBefore)
        var seen = Set<String>()
        // Parents first, so a file inside a folder that is also picked is skipped, not counted twice.
        let ordered = targets.sorted { $0.path.count < $1.path.count }
        var taken: [String] = []
        for t in ordered {
            progress?(t.label)
            var result = CleanRun.Item(itemID: t.id, label: t.label, path: t.path, bytesRemoved: 0,
                                       entries: [], skipped: nil, failures: [], source: t.source)
            defer { run.items.append(result) }

            guard t.source != .allowlist else { result.skipped = "allowlist items are cleaned by the cleaner"; continue }
            guard seen.insert(t.path.lowercased()).inserted else { result.skipped = "listed twice"; continue }
            if let parent = taken.first(where: { PathGuard.isInside(t.path, $0) }) {
                result.skipped = "inside \(Format.tilde(parent, home: pathGuard.home)), which is also being moved"
                continue
            }
            if running.isRunning(t.owner) {   // fresh check for each target
                result.skipped = "\(t.owner?.displayName ?? "its app") is running"
                continue
            }
            let path: String
            do { path = try pathGuard.checkTarget(t.path, allowPersonal: t.source.mayBeInPersonalFolder) } catch {
                result.skipped = "\(error)"
                continue
            }
            guard Fingerprint.of(path) == t.fingerprint else {
                result.skipped = "\(PathGuard.Refusal.changedSinceScan)"
                continue
            }
            let size = FileWalk.allocatedSize(path).bytes
            do {
                let trashed = try remover.trash(path)
                result.entries.append(.init(original: path, trashed: trashed))
                result.bytesRemoved = size
                taken.append(path)
            } catch {
                result.failures.append("\(path): \(error.localizedDescription)")
            }
        }
        // Report in the order the person picked them.
        let order = Dictionary(targets.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        run.items.sort { (order[$0.itemID] ?? 0) < (order[$1.itemID] ?? 0) }
        run.freeAfter = DiskSpace.forVolume(of: pathGuard.home)?.available ?? freeBefore
        return run
    }
}
