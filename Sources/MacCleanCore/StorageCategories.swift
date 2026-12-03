import Foundation

/// A slice of used space, for the coloured bar above the storage map.
public struct StorageCategory: Identifiable, Sendable, Hashable {
    public let id: String
    public let title: String
    public let symbol: String
    public let bytes: Int64
    /// Folders this category is made of (empty for the "rest" slices).
    public let paths: [String]
    /// True when part of it couldn't be read, so it may be bigger.
    public let complete: Bool
}

public enum StorageCategories {
    struct Rule {
        let id: String
        let title: String
        let symbol: String
        /// Relative to home, or `{apps}` for the Applications folder.
        let paths: [String]
    }

    /// No rule path sits inside another rule's path, so nothing is counted twice.
    static let rules: [Rule] = [
        Rule(id: "apps", title: "Applications", symbol: "app.badge", paths: ["{apps}", "Applications"]),
        Rule(id: "documents", title: "Documents & Desktop", symbol: "doc.on.doc", paths: ["Documents", "Desktop"]),
        Rule(id: "downloads", title: "Downloads", symbol: "arrow.down.circle", paths: ["Downloads"]),
        Rule(id: "photos", title: "Photos & Videos", symbol: "photo.on.rectangle", paths: ["Pictures", "Movies"]),
        Rule(id: "music", title: "Music & TV", symbol: "music.note", paths: ["Music"]),
        Rule(id: "cloud", title: "iCloud Drive & cloud folders", symbol: "icloud",
             paths: ["Library/Mobile Documents", "Library/CloudStorage"]),
        Rule(id: "mail", title: "Mail & Messages", symbol: "envelope",
             paths: ["Library/Mail", "Library/Messages", "Library/Containers/com.apple.mail"]),
        Rule(id: "developer", title: "Developer", symbol: "hammer",
             paths: ["Library/Developer", ".npm", ".gradle", ".m2", ".cargo", ".rustup", ".yarn", "Library/pnpm",
                     ".cocoapods", "Library/Containers/com.docker.docker", ".docker", ".android", "Library/Android"]),
        Rule(id: "caches", title: "Caches", symbol: "square.stack.3d.up", paths: ["Library/Caches"]),
        Rule(id: "trash", title: "Trash", symbol: "trash", paths: [".Trash"]),
    ]

    /// Every folder a rule looks at, as absolute paths. Pass them to the scanner as `pinned`
    /// so they are kept in the map however small they are.
    public static func pinnedPaths(home: String, applications: String = PathGuard.applicationRoots[0]) -> Set<String> {
        Set(rules.flatMap { $0.paths.map { resolve($0, home: home, applications: applications).lowercased() } })
    }

    static func resolve(_ rel: String, home: String, applications: String) -> String {
        rel == "{apps}" ? applications : home + "/" + rel
    }

    /// The categories, biggest first, then "Other files in your home folder" and "macOS and
    /// system data" (used space outside what was scanned, including folders that couldn't be
    /// read). Empty categories are left out.
    public static func compute(_ map: StorageMap, home: String,
                               applications: String = PathGuard.applicationRoots[0]) -> [StorageCategory] {
        var out: [StorageCategory] = []
        var inHome: Int64 = 0
        for r in rules {
            let paths = r.paths.map { resolve($0, home: home, applications: applications) }
            let nodes = paths.compactMap { map.node(at: $0) }
            let bytes = nodes.reduce(0) { $0 + $1.bytes }
            inHome += nodes.filter { PathGuard.isInside($0.path, home) }.reduce(0) { $0 + $1.bytes }
            if bytes > 0 {
                out.append(StorageCategory(id: r.id, title: r.title, symbol: r.symbol, bytes: bytes,
                                           paths: nodes.map(\.path), complete: nodes.allSatisfy(\.complete)))
            }
        }
        out.sort { $0.bytes > $1.bytes }
        if let h = map.node(at: home) {
            let rest = h.bytes - inHome
            if rest > 0 {
                out.append(StorageCategory(id: "other-home", title: "Other files in your home folder", symbol: "folder",
                                           bytes: rest, paths: [], complete: h.complete))
            }
        }
        if map.notScannedBytes > 0 {
            // Folders that couldn't be read aren't in the scan, so their space lands here too.
            let title = map.complete ? "macOS and system data" : "macOS, system data and unreadable folders"
            out.append(StorageCategory(id: "system", title: title, symbol: "gearshape",
                                       bytes: map.notScannedBytes, paths: [], complete: true))
        }
        return out
    }
}
