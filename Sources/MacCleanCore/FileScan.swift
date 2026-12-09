import CoreServices
import Foundation

/// A file (or a document bundle such as a virtual machine) found by `FileScan`.
public struct ScannedFile: Identifiable, Sendable, Hashable {
    public var id: String { path }
    public let path: String
    public let name: String
    /// Size of the contents (`st_size`). For a bundle, the allocated size of everything in it.
    public let size: Int64
    /// Space it takes on disk (`st_blocks`), like `du`. On APFS clones share space, so removing
    /// one may free less (see `DuplicateFinder.apfsInfo`).
    public let allocated: Int64
    public let isBundle: Bool
    public let hardLinks: Int
    public let modified: Date
    /// Taken at scan time; checked again right before anything moves.
    public let fingerprint: Fingerprint

    public init(path: String, name: String, size: Int64, allocated: Int64, isBundle: Bool, hardLinks: Int,
                modified: Date, fingerprint: Fingerprint) {
        self.path = path
        self.name = name
        self.size = size
        self.allocated = allocated
        self.isBundle = isBundle
        self.hardLinks = hardLinks
        self.modified = modified
        self.fingerprint = fingerprint
    }

    public var kind: FileKind { FileKind(path: path) }
}

public struct FileScanOptions: Sendable {
    /// Files smaller than this are not collected.
    public var minBytes: Int64 = 1024 * 1024
    /// Top-level folders of home that are never walked: app data (the cleaner and the
    /// Applications screen handle it) and the Trash.
    public var skipTopLevel: Set<String> = ["library", ".trash", "applications"]
    /// Folder names skipped anywhere: project dependencies that break when one file goes.
    public var skipFolderNames: Set<String> = ["node_modules", "pods", "site-packages", "deriveddata"]
    /// Hidden files and folders (dot names) are skipped.
    public var skipHidden = true
    /// Bundles listed as one item instead of being opened up: virtual machines, disk images
    /// stored as folders, Xcode archives.
    public var documentBundles: Set<String> = ["utm", "pvm", "vmwarevm", "sparsebundle", "xcarchive"]
    /// Other bundles (apps, photo libraries...) are neither opened nor listed.
    public var packageExtensions: Set<String> = StorageTreeOptions().packageExtensions

    public init() {}
}

public struct FileScanResult: Sendable {
    public let files: [ScannedFile]
    /// False when some folders could not be read (usually missing Full Disk Access).
    public let complete: Bool
    public let date: Date

    public init(files: [ScannedFile], complete: Bool, date: Date) {
        self.files = files
        self.complete = complete
        self.date = date
    }
}

/// One read-only walk of the home folder that collects the files Large Files and Duplicates
/// work from. Never follows symlinks, never leaves the volume, never opens packages, and never
/// goes into locked folders (iCloud Drive, cloud storage, Keychains, `.ssh`, folders the
/// person protected).
public enum FileScan {
    public static func scan(pathGuard: PathGuard, options: FileScanOptions = FileScanOptions(),
                            progress: (@Sendable (Int) -> Void)? = nil) async -> FileScanResult {
        let home = pathGuard.home
        let fm = FileManager.default
        let top = ((try? fm.contentsOfDirectory(atPath: home)) ?? []).sorted()
        let counter = Counter()
        var files: [ScannedFile] = []
        var complete = true

        // Files directly in home, then each top-level folder in parallel.
        var folders: [String] = []
        for n in top {
            let p = home + "/" + n
            var st = stat()
            guard lstat(p, &st) == 0 else { complete = false; continue }
            let type = st.st_mode & S_IFMT
            if type == S_IFREG {
                if options.skipHidden && n.hasPrefix(".") { continue }
                if let f = file(p, n, st, options) { files.append(f) }
            } else if type == S_IFDIR {
                guard !options.skipTopLevel.contains(n.lowercased()), !(options.skipHidden && n.hasPrefix(".")) else { continue }
                folders.append(p)
            }
        }

        await withTaskGroup(of: ([ScannedFile], Bool).self) { group in
            var it = folders.makeIterator()
            for _ in 0..<4 { if let p = it.next() { group.addTask { walk(p, pathGuard, options, counter, progress) } } }
            while let (found, ok) = await group.next() {
                files += found
                complete = complete && ok
                if let p = it.next() { group.addTask { walk(p, pathGuard, options, counter, progress) } }
            }
        }
        return FileScanResult(files: files.sorted { $0.allocated > $1.allocated }, complete: complete && !Task.isCancelled,
                              date: Date())
    }

    static func walk(_ root: String, _ pathGuard: PathGuard, _ options: FileScanOptions, _ counter: Counter,
                     _ progress: (@Sendable (Int) -> Void)?) -> ([ScannedFile], Bool) {
        var out: [ScannedFile] = []
        var seen = 0
        let locked = pathGuard.protected.map { $0.lowercased() }
        let ok = FileWalk.walk(root) { e in
            if e.isSymlink { return .continue }
            let hidden = options.skipHidden && e.name.hasPrefix(".")
            if e.isDirectory {
                let l = e.path.lowercased()
                // Checked for the walk's own root too: a locked folder can sit right in home.
                if locked.contains(where: { l == $0 || l.hasPrefix($0 + "/") }) { return .skipChildren }
                if e.level == 0 { return .continue }
                if hidden || options.skipFolderNames.contains(e.name.lowercased()) { return .skipChildren }
                let ext = (e.name as NSString).pathExtension.lowercased()
                if options.documentBundles.contains(ext) {
                    let size = FileWalk.allocatedSize(e.path).bytes
                    if size >= options.minBytes, let fp = Fingerprint.of(e.path) {
                        out.append(ScannedFile(path: e.path, name: e.name, size: size, allocated: size, isBundle: true,
                                               hardLinks: 1, modified: date(e.stat.st_mtimespec), fingerprint: fp))
                    }
                    return .skipChildren
                }
                if !ext.isEmpty && options.packageExtensions.contains(ext) { return .skipChildren }
                return .continue
            }
            guard e.isRegularFile, !hidden else { return .continue }
            seen += 1
            if seen % 2000 == 0 { progress?(counter.set(root, seen)) }
            if let f = file(e.path, e.name, e.stat, options) { out.append(f) }
            return .continue
        }
        return (out, ok)
    }

    static func file(_ path: String, _ name: String, _ st: stat, _ options: FileScanOptions) -> ScannedFile? {
        let size = Int64(st.st_size)
        guard size >= options.minBytes else { return nil }
        let fp = Fingerprint(device: Int64(st.st_dev), inode: UInt64(st.st_ino), isDirectory: false,
                             fileSize: size, modified: Int64(st.st_mtimespec.tv_sec))
        return ScannedFile(path: path, name: name, size: size, allocated: Int64(st.st_blocks) * 512, isBundle: false,
                           hardLinks: Int(st.st_nlink), modified: date(st.st_mtimespec), fingerprint: fp)
    }

    static func date(_ t: timespec) -> Date { Date(timeIntervalSince1970: TimeInterval(t.tv_sec)) }
}

/// Spotlight metadata, read-only.
public enum Spotlight {
    /// When the file was last opened, as Spotlight recorded it. nil when Spotlight doesn't know.
    public static func lastUsed(_ path: String) -> Date? {
        guard let item = MDItemCreate(nil, path as CFString) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
