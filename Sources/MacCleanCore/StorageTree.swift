import Foundation

/// One file or folder in the storage map. Read-only: nothing here changes the disk.
public struct StorageNode: Codable, Sendable, Hashable, Identifiable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let isDirectory: Bool
    /// A bundle Finder shows as one file (an app, a Photos library...). Measured, never opened up.
    public let isPackage: Bool
    /// Allocated size on disk, like `du`. Hard links inside one scan are counted once.
    public var bytes: Int64
    /// Files and folders inside (0 for a file).
    public var itemCount: Int
    /// False when some folder inside couldn't be read (usually missing Full Disk Access), so
    /// the real size may be higher.
    public var complete: Bool
    /// The biggest children, biggest first. Small ones are folded into `otherBytes`.
    public var children: [StorageNode]
    public var otherBytes: Int64
    public var otherCount: Int

    public init(name: String, path: String, isDirectory: Bool, isPackage: Bool = false, bytes: Int64,
                itemCount: Int = 0, complete: Bool = true, children: [StorageNode] = [],
                otherBytes: Int64 = 0, otherCount: Int = 0) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.bytes = bytes
        self.itemCount = itemCount
        self.complete = complete
        self.children = children
        self.otherBytes = otherBytes
        self.otherCount = otherCount
    }

    /// True when the map can go one level deeper here.
    public var canOpen: Bool { !children.isEmpty }

    /// The node at `path` inside this one (or this one), comparing case-insensitively like APFS.
    /// nil when it isn't in the map (missing, or folded into "other" because it was small).
    public func node(at target: String) -> StorageNode? {
        if target.lowercased() == path.lowercased() { return self }
        guard PathGuard.isInside(target, path) else { return nil }
        for c in children {
            if let n = c.node(at: target) { return n }
        }
        return nil
    }
}

public struct StorageTreeOptions: Sendable {
    /// How many children each folder keeps; the rest are folded into "other".
    public var topChildren = 40
    /// Smaller entries are folded into "other" right away.
    public var minBytes: Int64 = 1_000_000
    /// Folders deeper than this are measured but their children aren't kept.
    public var maxDepth = 14
    /// Paths always kept as children, however small, so categories can find them.
    public var pinned: Set<String> = []
    /// Folder extensions treated as one item, like Finder does.
    public var packageExtensions: Set<String> = [
        "app", "photoslibrary", "musiclibrary", "tvlibrary", "photolibrary", "aplibrary", "migratedphotolibrary",
        "bundle", "framework", "plugin", "kext", "appex", "xcarchive", "logicx", "band", "fcpbundle",
        "imovielibrary", "theater", "pages", "numbers", "key", "rtfd", "playground", "xcodeproj", "xcworkspace",
        "sparsebundle", "dmgpart", "lproj", "nib", "storyboardc", "pkg", "mpkg", "abbu",
    ]

    public init() {}

    func isPackage(_ name: String) -> Bool {
        let ext = (name as NSString).pathExtension.lowercased()
        return !ext.isEmpty && packageExtensions.contains(ext)
    }

    func isPinned(_ path: String) -> Bool { pinned.contains(path.lowercased()) }
}

/// Builds a `StorageNode` tree with one `fts` walk (no symlinks followed, no other volumes).
public enum StorageTree {
    /// Returns nil when the task is cancelled or `root` doesn't exist.
    /// - Parameter progress: called every few thousand entries with the number seen so far
    ///   and the current path.
    public static func build(_ root: String, options: StorageTreeOptions = StorageTreeOptions(),
                             progress: ((Int, String) -> Void)? = nil) -> StorageNode? {
        var st = stat()
        guard lstat(root, &st) == 0 else { return nil }
        let rootName = (root as NSString).lastPathComponent
        if (st.st_mode & S_IFMT) != S_IFDIR {
            return StorageNode(name: rootName, path: root, isDirectory: false, bytes: Int64(st.st_blocks) * 512)
        }

        var stack: [DirBuilder] = []
        var seenLinks = Set<InodeKey>()
        var count = 0
        var result: StorageNode?

        func popAndAttach() {
            let done = stack.removeLast().finish(options)
            if let parent = stack.last { parent.add(done, options) } else { result = done }
        }

        FileWalk.walk(root) { e in
            count += 1
            if count % 4096 == 0 { progress?(count, e.path) }
            while let top = stack.last, top.level >= e.level { popAndAttach() }

            if e.isDirectory {
                let parent = stack.last
                let package = options.isPackage(e.level == 0 ? rootName : e.name)
                let keep = (parent?.keepsChildren ?? true) && !package && e.level < options.maxDepth
                let b = DirBuilder(name: e.level == 0 ? rootName : e.name, path: e.path, level: e.level,
                                   isPackage: package, keepsChildren: keep)
                b.ownBytes = Int64(e.stat.st_blocks) * 512
                if e.unreadable { b.complete = false }
                stack.append(b)
                return .continue
            }
            guard let parent = stack.last else { return .continue }
            if e.stat.st_nlink > 1 && !e.isSymlink {
                guard seenLinks.insert(InodeKey(dev: e.stat.st_dev, ino: e.stat.st_ino)).inserted else { return .continue }
            }
            parent.addFile(name: e.name, path: e.path, bytes: Int64(e.stat.st_blocks) * 512, options)
            return .continue
        }
        if Task.isCancelled { return nil }
        while !stack.isEmpty { popAndAttach() }
        progress?(count, root)
        return result
    }

    private struct InodeKey: Hashable { let dev: dev_t; let ino: ino_t }
}

/// A folder being measured during the walk.
final class DirBuilder {
    let name: String
    let path: String
    let level: Int
    let isPackage: Bool
    let keepsChildren: Bool
    var ownBytes: Int64 = 0
    var bytes: Int64 = 0
    var count = 0
    var complete = true
    var children: [StorageNode] = []
    var otherBytes: Int64 = 0
    var otherCount = 0

    init(name: String, path: String, level: Int, isPackage: Bool, keepsChildren: Bool) {
        self.name = name
        self.path = path
        self.level = level
        self.isPackage = isPackage
        self.keepsChildren = keepsChildren
    }

    func addFile(name: String, path: String, bytes b: Int64, _ o: StorageTreeOptions) {
        bytes += b
        count += 1
        if keepsChildren && (b >= o.minBytes || o.isPinned(path)) {
            append(StorageNode(name: name, path: path, isDirectory: false, bytes: b), o)
        } else {
            otherBytes += b
            otherCount += 1
        }
    }

    func add(_ child: StorageNode, _ o: StorageTreeOptions) {
        bytes += child.bytes
        count += 1 + child.itemCount
        if !child.complete { complete = false }
        if keepsChildren && (child.bytes >= o.minBytes || o.isPinned(child.path)) {
            append(child, o)
        } else {
            otherBytes += child.bytes
            otherCount += 1
        }
    }

    private func append(_ n: StorageNode, _ o: StorageTreeOptions) {
        children.append(n)
        if children.count > o.topChildren * 2 { prune(o) }
    }

    /// Keeps the biggest `topChildren` (plus pinned ones) and folds the rest into "other".
    func prune(_ o: StorageTreeOptions) {
        children.sort { $0.bytes > $1.bytes }
        var kept: [StorageNode] = []
        for (i, c) in children.enumerated() {
            if i < o.topChildren || o.isPinned(c.path) {
                kept.append(c)
            } else {
                otherBytes += c.bytes
                otherCount += 1
            }
        }
        children = kept
    }

    func finish(_ o: StorageTreeOptions) -> StorageNode {
        prune(o)
        return StorageNode(name: name, path: path, isDirectory: true, isPackage: isPackage,
                           bytes: ownBytes + bytes, itemCount: count, complete: complete,
                           children: children, otherBytes: otherBytes, otherCount: otherCount)
    }
}

// MARK: - Whole-disk scan

/// What the storage map holds: the scanned roots (home and the Applications folder) and the
/// volume numbers at scan time.
public struct StorageMap: Codable, Sendable, Equatable {
    public let date: Date
    public let roots: [StorageNode]
    public let disk: DiskSpace?

    public init(date: Date, roots: [StorageNode], disk: DiskSpace?) {
        self.date = date
        self.roots = roots
        self.disk = disk
    }

    public var scannedBytes: Int64 { roots.reduce(0) { $0 + $1.bytes } }
    public var complete: Bool { roots.allSatisfy(\.complete) }

    /// Used space MacClean didn't scan: macOS itself, system data, other users, swap, snapshots.
    public var notScannedBytes: Int64 { max(0, (disk?.used ?? 0) - scannedBytes) }

    public func node(at path: String) -> StorageNode? {
        for r in roots { if let n = r.node(at: path) { return n } }
        return nil
    }
}

public struct StorageProgress: Sendable, Equatable {
    public var items: Int
    public var currentPath: String
    public init(items: Int, currentPath: String) {
        self.items = items
        self.currentPath = currentPath
    }
}

/// Scans several roots, each top-level folder on its own task so a fast SSD is kept busy.
/// Read-only. Hard links are counted once within each top-level folder (rarely shared across).
public struct StorageScanner: Sendable {
    public let roots: [String]
    public let options: StorageTreeOptions
    /// How many folders are walked at the same time.
    public let concurrency: Int

    public init(roots: [String], options: StorageTreeOptions = StorageTreeOptions(), concurrency: Int = 4) {
        self.roots = roots
        self.options = options
        self.concurrency = max(1, concurrency)
    }

    /// The default roots: the home folder, then `/Applications`.
    public static func defaultRoots(home: String) -> [String] { [home] + PathGuard.applicationRoots }

    /// nil when cancelled.
    public func scan(progress: (@Sendable (StorageProgress) -> Void)? = nil) async -> StorageMap? {
        let counter = Counter()
        var nodes: [StorageNode] = []
        for root in roots {
            guard let n = await scanRoot(root, counter: counter, progress: progress) else {
                if Task.isCancelled { return nil }
                continue   // doesn't exist
            }
            nodes.append(n)
        }
        if Task.isCancelled { return nil }
        return StorageMap(date: Date(), roots: nodes, disk: roots.first.flatMap { DiskSpace.forVolume(of: $0) })
    }

    private func scanRoot(_ root: String, counter: Counter, progress: (@Sendable (StorageProgress) -> Void)?) async -> StorageNode? {
        var st = stat()
        guard lstat(root, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else {
            return StorageTree.build(root, options: options)
        }
        let listed = try? FileManager.default.contentsOfDirectory(atPath: root)
        let names = listed ?? []
        let options = self.options
        var dirs: [String] = []
        let top = DirBuilder(name: (root as NSString).lastPathComponent, path: root, level: 0,
                             isPackage: false, keepsChildren: true)
        top.ownBytes = Int64(st.st_blocks) * 512
        top.complete = listed != nil
        for name in names.sorted() {
            let p = root + "/" + name
            var cst = stat()
            guard lstat(p, &cst) == 0 else { continue }
            if (cst.st_mode & S_IFMT) == S_IFDIR && cst.st_dev == st.st_dev {
                dirs.append(p)
            } else if (cst.st_mode & S_IFMT) != S_IFDIR {
                top.addFile(name: name, path: p, bytes: Int64(cst.st_blocks) * 512, options)
            }
        }

        let children: [StorageNode]? = await withTaskGroup(of: StorageNode?.self) { group in
            var it = dirs.makeIterator()
            var out: [StorageNode] = []
            func addNext() -> Bool {
                guard let d = it.next() else { return false }
                group.addTask {
                    guard !Task.isCancelled else { return nil }
                    return StorageTree.build(d, options: options) { n, path in
                        progress?(StorageProgress(items: counter.set(d, n), currentPath: path))
                    }
                }
                return true
            }
            for _ in 0..<concurrency { if !addNext() { break } }
            while let r = await group.next() {
                if let r { out.append(r) }
                _ = addNext()
            }
            return Task.isCancelled ? nil : out
        }
        guard let children else { return nil }
        for c in children { top.add(c, options) }
        return top.finish(options)
    }
}

/// Thread-safe running total for progress across tasks: the latest count from each folder walk.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]

    /// Records the latest count for one walk and returns the total over all walks.
    func set(_ walk: String, _ n: Int) -> Int {
        lock.lock(); defer { lock.unlock() }
        counts[walk] = n
        return counts.values.reduce(0, +)
    }
}
