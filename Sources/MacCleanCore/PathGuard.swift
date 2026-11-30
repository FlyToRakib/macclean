import Foundation

/// The last line of defence before anything is moved or deleted.
///
/// Every path is checked right before it is touched (not only at scan time), so a folder that
/// was swapped for a symlink between the scan and the cleanup is still refused.
///
/// Comparisons are case-insensitive because the default macOS file system (APFS) is, so
/// `~/documents/x` is treated as being inside the protected `~/Documents`.
public struct PathGuard: Sendable {
    public enum Refusal: Error, Equatable, CustomStringConvertible, Sendable {
        case notAbsolute
        case dotComponents
        case outsideHome
        case isHome
        case symlink(String)
        case notFound
        case notAFolder
        case insideProtected(String)
        case containsProtected(String)
        case outsideItem

        public var description: String {
            switch self {
            case .notAbsolute: return "refused: not an absolute path"
            case .dotComponents: return "refused: path contains .. or ."
            case .outsideHome: return "refused: not inside your home folder"
            case .isHome: return "refused: home folder itself"
            case .symlink(let p): return "refused: \(p) is a symlink"
            case .notFound: return "refused: does not exist"
            case .notAFolder: return "refused: not a folder"
            case .insideProtected(let p): return "refused: inside protected \(p)"
            case .containsProtected(let p): return "refused: contains protected \(p)"
            case .outsideItem: return "refused: not inside the item being cleaned"
            }
        }
    }

    /// Fully resolved home folder (no symlinks, no trailing slash).
    public let home: String
    /// Protected folders, resolved. Nothing that equals, contains or sits inside one is touched.
    public let protected: [String]

    /// - Parameters:
    ///   - home: the home folder. Resolved with `realpath`, so a temp folder under `/var` works in tests.
    ///   - protectedPaths: absolute paths. Each is protected both as written and as resolved.
    public init(home: URL, protectedPaths: [String]) {
        let h = PathGuard.resolve(home.path) ?? PathGuard.normalize(home.path) ?? home.path
        self.home = h
        var list: [String] = []
        for p in protectedPaths {
            if let n = PathGuard.normalize(p) { list.append(n) }
            if let r = PathGuard.resolve(p) { list.append(r) }
        }
        var seen = Set<String>()
        self.protected = list.filter { seen.insert($0.lowercased()).inserted }
    }

    /// Folders protected for everyone, relative to the home folder.
    public static let defaultProtectedRelative: [String] = [
        "Documents", "Desktop", "Pictures", "Movies", "Music", "Downloads",
        "Library/Mobile Documents",   // iCloud Drive
        "Library/CloudStorage",       // Dropbox, Google Drive, OneDrive...
        "Library/Keychains",
        ".ssh",
        ".cache/node/corepack",       // package managers that Corepack runs from here
    ]

    public static func defaultProtected(home: String) -> [String] {
        defaultProtectedRelative.map { home + "/" + $0 }
    }

    // MARK: - Checks

    /// Checks a folder that is about to be cleaned (an allowlist item's root).
    @discardableResult
    public func checkFolder(_ path: String) throws -> String {
        let p = try normalizedInsideHome(path)
        try refuseSymlinks(from: home, to: p)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: p, isDirectory: &isDir) else { throw Refusal.notFound }
        guard isDir.boolValue else { throw Refusal.notAFolder }
        try refuseProtected(p)
        // Belt and braces: the resolved path must be the path we were given.
        if let r = PathGuard.resolve(p), r.lowercased() != p.lowercased() { throw Refusal.symlink(p) }
        return p
    }

    /// Checks one entry (file or folder) inside an item root that was already checked with
    /// `checkFolder`. Symlinks are refused (they are left alone, never followed).
    @discardableResult
    public func checkEntry(_ path: String, within root: String) throws -> String {
        let p = try normalizedInsideHome(path)
        guard let r = PathGuard.normalize(root), PathGuard.isInside(p, r) else { throw Refusal.outsideItem }
        try refuseSymlinks(from: home, to: p)
        try refuseProtected(p)
        return p
    }

    // MARK: - Helpers

    private func normalizedInsideHome(_ path: String) throws -> String {
        guard path.hasPrefix("/") else { throw Refusal.notAbsolute }
        guard !path.contains("..") else { throw Refusal.dotComponents }
        guard let p = PathGuard.normalize(path) else { throw Refusal.dotComponents }
        if p.lowercased() == home.lowercased() { throw Refusal.isHome }
        guard PathGuard.isInside(p, home) else { throw Refusal.outsideHome }
        return p
    }

    /// lstat every component below the home folder, so a symlink anywhere on the way is refused.
    private func refuseSymlinks(from base: String, to path: String) throws {
        let rest = path.dropFirst(base.count).split(separator: "/")
        var current = base
        for comp in rest {
            current += "/" + comp
            var st = stat()
            guard lstat(current, &st) == 0 else { throw Refusal.notFound }
            if (st.st_mode & S_IFMT) == S_IFLNK { throw Refusal.symlink(current) }
        }
    }

    private func refuseProtected(_ p: String) throws {
        for q in protected {
            if q.lowercased() == p.lowercased() || PathGuard.isInside(p, q) { throw Refusal.insideProtected(q) }
            if PathGuard.isInside(q, p) { throw Refusal.containsProtected(q) }
        }
    }

    /// `a` is strictly inside `b` (case-insensitive).
    public static func isInside(_ a: String, _ b: String) -> Bool {
        let base = b.hasSuffix("/") ? b : b + "/"
        return a.lowercased().hasPrefix(base.lowercased()) && a.count > base.count
    }

    /// Removes duplicate and trailing slashes. Returns nil for relative paths or `.`/`..` parts.
    public static func normalize(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return nil }
        let comps = path.split(separator: "/", omittingEmptySubsequences: true)
        if comps.contains(where: { $0 == "." || $0 == ".." }) { return nil }
        return "/" + comps.joined(separator: "/")
    }

    /// `realpath`, or nil if the path doesn't exist.
    public static func resolve(_ path: String) -> String? {
        guard let r = realpath(path, nil) else { return nil }
        defer { free(r) }
        return String(cString: r)
    }
}
