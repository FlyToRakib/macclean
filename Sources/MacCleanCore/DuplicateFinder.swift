import CryptoKit
import Foundation

/// One copy in a group of identical files.
public struct DuplicateCopy: Identifiable, Sendable, Hashable {
    public var id: String { file.path }
    public let file: ScannedFile
    /// Space only this copy uses: what moving it to the Trash (and emptying it) would free. On
    /// APFS an unchanged clone shares its blocks with the original, so this can be close to 0.
    public let privateBytes: Int64
}

/// Files with exactly the same contents (same size and SHA-256).
public struct DuplicateGroup: Identifiable, Sendable, Hashable {
    /// The SHA-256 of the contents.
    public let id: String
    public let size: Int64
    /// The copy suggested to keep comes first (see `DuplicateFinder.keeperFirst`).
    public let copies: [DuplicateCopy]

    public init(id: String, size: Int64, copies: [DuplicateCopy]) {
        self.id = id
        self.size = size
        self.copies = copies
    }

    public var suggestedKeeper: DuplicateCopy { copies[0] }
    /// Every copy but the suggested keeper.
    public var suggestedRemovals: [DuplicateCopy] { Array(copies.dropFirst()) }

    /// Space freed by moving these copies to the Trash, at least. Shared APFS blocks are freed
    /// only when every copy that shares them goes, so the real figure can be higher.
    public func savings(removing paths: Set<String>) -> Int64 {
        copies.filter { paths.contains($0.file.path) }.reduce(0) { $0 + $1.privateBytes }
    }

    /// Space freed by keeping only the suggested copy.
    public var reclaimable: Int64 { savings(removing: Set(suggestedRemovals.map(\.file.path))) }
}

public enum DuplicateFinder {
    public enum Refusal: Error, Equatable, CustomStringConvertible, Sendable {
        case noCopyLeft
        case keeperChanged
        case notInGroup(String)

        public var description: String {
            switch self {
            case .noCopyLeft: return "refused: at least one copy must stay"
            case .keeperChanged: return "refused: the copy being kept changed or is gone since the scan. Scan again."
            case .notInGroup(let p): return "refused: \(p) is not a copy in this group"
            }
        }
    }

    /// Bytes hashed from each end of a file before the full hash.
    static let edgeBytes = 64 * 1024

    /// Groups of identical files among `files`, biggest savings first. Read-only.
    ///
    /// Same size → same first and last 64 KB → same full SHA-256. Files with more than one hard
    /// link and bundles are left out (removing a hard link frees nothing). A file that changes
    /// while it is being read is dropped.
    public static func find(in files: [ScannedFile], minBytes: Int64 = 1024 * 1024,
                            progress: (@Sendable (Int64) -> Void)? = nil) async -> [DuplicateGroup] {
        let candidates = files.filter { !$0.isBundle && $0.hardLinks == 1 && $0.size >= minBytes }
        let bySize = Dictionary(grouping: candidates) { SizeKey(device: $0.fingerprint.device, size: $0.size) }
            .values.filter { $0.count > 1 }

        // Stage 1: both ends.
        let edgeGroups = await regroup(bySize.flatMap { $0 }) { edgeHash($0.path, size: $0.size) }
        // Stage 2: the whole file, streamed.
        let hashed = HashedBytes()
        let full = await regroup(edgeGroups.flatMap(\.files)) { f -> String? in
            let h = fullHash(f.path)
            progress?(hashed.add(f.size))
            return h
        }

        var out: [DuplicateGroup] = []
        for (key, group) in full {
            // Dropped if it changed while being read.
            let same = group.filter { Fingerprint.of($0.path) == $0.fingerprint }
            guard same.count > 1 else { continue }
            let hash = String(key.split(separator: ":").last ?? "")
            let copies = same.map { f in
                DuplicateCopy(file: f, privateBytes: apfsInfo(f.path)?.privateSize ?? f.allocated)
            }
            out.append(DuplicateGroup(id: hash, size: same[0].size, copies: keeperFirst(copies)))
        }
        return out.sorted { ($0.reclaimable, $0.size) > ($1.reclaimable, $1.size) }
    }

    /// Keep the copy outside Downloads, then the oldest, then the one with the shortest path.
    public static func keeperFirst(_ copies: [DuplicateCopy]) -> [DuplicateCopy] {
        copies.sorted { a, b in
            let da = a.file.path.lowercased().contains("/downloads/"), db = b.file.path.lowercased().contains("/downloads/")
            if da != db { return !da }
            if a.file.modified != b.file.modified { return a.file.modified < b.file.modified }
            if a.file.path.count != b.file.path.count { return a.file.path.count < b.file.path.count }
            return a.file.path < b.file.path
        }
    }

    /// The copies to move, once it is certain that at least one copy stays and is still the
    /// same file that was scanned.
    public static func targets(for group: DuplicateGroup, removing paths: Set<String>) throws -> [TrashTarget] {
        let inGroup = Set(group.copies.map(\.file.path))
        if let stray = paths.first(where: { !inGroup.contains($0) }) { throw Refusal.notInGroup(stray) }
        let keepers = group.copies.filter { !paths.contains($0.file.path) }
        guard !keepers.isEmpty else { throw Refusal.noCopyLeft }
        guard keepers.contains(where: { Fingerprint.of($0.file.path) == $0.file.fingerprint }) else {
            throw Refusal.keeperChanged
        }
        return group.copies.filter { paths.contains($0.file.path) }.map {
            TrashTarget(path: $0.file.path, label: $0.file.name, source: .duplicate, fingerprint: $0.file.fingerprint)
        }
    }

    // MARK: - Hashing

    struct SizeKey: Hashable { let device: Int64; let size: Int64 }

    /// Splits `files` by `key`, computed several at a time; nil keys and groups of one are dropped.
    static func regroup(_ files: [ScannedFile], key: @escaping @Sendable (ScannedFile) -> String?) async
        -> [(key: String, files: [ScannedFile])] {
        // Keep size in the key so two sizes never merge.
        let keyed: [(String, ScannedFile)] = await withTaskGroup(of: (String, ScannedFile)?.self) { group in
            var it = files.makeIterator()
            var out: [(String, ScannedFile)] = []
            for _ in 0..<4 { if let f = it.next() { group.addTask { key(f).map { ("\(f.size):\($0)", f) } } } }
            while let r = await group.next() {
                if let r { out.append(r) }
                if Task.isCancelled { group.cancelAll(); break }
                if let f = it.next() { group.addTask { key(f).map { ("\(f.size):\($0)", f) } } }
            }
            return out
        }
        return Dictionary(grouping: keyed, by: \.0).map { ($0.key, $0.value.map(\.1)) }.filter { $0.1.count > 1 }
    }

    /// SHA-256 of the first and last 64 KB.
    static func edgeHash(_ path: String, size: Int64) -> String? {
        withFile(path) { fd in
            var h = SHA256()
            var buf = [UInt8](repeating: 0, count: edgeBytes)
            for offset in size > Int64(edgeBytes) * 2 ? [0, size - Int64(edgeBytes)] : [0] {
                let n = pread(fd, &buf, edgeBytes, off_t(offset))
                guard n >= 0 else { return nil }
                h.update(data: buf[0..<n])
            }
            return hex(h.finalize())
        }
    }

    /// SHA-256 of the whole file, read 1 MB at a time.
    static func fullHash(_ path: String) -> String? {
        withFile(path) { fd in
            var h = SHA256()
            var buf = [UInt8](repeating: 0, count: 1 << 20)
            while true {
                if Task.isCancelled { return nil }
                let n = read(fd, &buf, buf.count)
                if n < 0 { return nil }
                if n == 0 { break }
                h.update(data: buf[0..<n])
            }
            return hex(h.finalize())
        }
    }

    /// Opens a regular file read-only without following a symlink.
    private static func withFile<T>(_ path: String, _ body: (Int32) -> T?) -> T? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var st = stat()
        guard fstat(fd, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { return nil }
        return body(fd)
    }

    private static func hex(_ d: SHA256.Digest) -> String { d.map { String(format: "%02x", $0) }.joined() }

    // MARK: - APFS

    /// APFS space accounting for one file: the bytes only it uses, and its clone ID. nil off
    /// APFS or when the system doesn't report it.
    public static func apfsInfo(_ path: String) -> (privateSize: Int64, cloneID: UInt64)? {
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.forkattr = attrgroup_t(ATTR_CMNEXT_PRIVATESIZE) | attrgroup_t(ATTR_CMNEXT_CLONEID)
        var buf = [UInt8](repeating: 0, count: 64)
        let opts = UInt32(FSOPT_ATTR_CMN_EXTENDED) | UInt32(FSOPT_NOFOLLOW)
        guard getattrlist(path, &list, &buf, buf.count, opts) == 0 else { return nil }
        return buf.withUnsafeBytes { raw -> (Int64, UInt64)? in
            guard raw.load(as: UInt32.self) >= 20 else { return nil }
            return (raw.loadUnaligned(fromByteOffset: 4, as: Int64.self),
                    raw.loadUnaligned(fromByteOffset: 12, as: UInt64.self))
        }
    }
}

final class HashedBytes: @unchecked Sendable {
    private let lock = NSLock()
    private var total: Int64 = 0
    func add(_ n: Int64) -> Int64 { lock.lock(); defer { lock.unlock() }; total += n; return total }
}
