import Foundation

/// How an allowlist item is cleaned.
public enum CleanMode: Codable, Equatable, Hashable, Sendable {
    /// Remove what's inside the folder; keep the folder.
    case contents
    /// Remove the folder itself.
    case directory
    /// Remove regular files inside the folder that were last modified more than `days` days ago.
    case olderThan(days: Int)
}

/// Which running programs make an item "in use". Patterns are regular expressions matched
/// against the command line of every process you own (like `pgrep -f`) and against the bundle
/// path of every running app (`NSRunningApplication`).
public struct OwnerApps: Sendable, Hashable {
    public let displayName: String
    public let patterns: [String]
    public init(_ displayName: String, _ patterns: [String]) {
        self.displayName = displayName
        self.patterns = patterns
    }
}

/// One entry of the fixed allowlist: a cache that its app or tool rebuilds on its own.
public struct SafeItem: Identifiable, Sendable, Hashable {
    public let id: String
    public let label: String
    /// Path relative to the home folder. Never user-entered.
    public let relativePath: String
    public let mode: CleanMode
    public let owner: OwnerApps?
    /// Plain-language note: what happens after cleaning it.
    public let note: String
    /// SF Symbol name for the row.
    public let symbol: String

    public func path(home: String) -> String { home + "/" + relativePath }
}

public enum Allowlist {
    /// Adobe editing apps. Creative Cloud's background services are always running and live
    /// elsewhere, so they don't count as "in use".
    public static let adobeEditingApps = OwnerApps("an Adobe app", [
        "/Applications/Adobe (Premiere|Photoshop|After Effects|Illustrator|Media Encoder|Audition|InDesign|Lightroom|Character Animator)",
    ])
    public static let gradle = OwnerApps("Gradle", ["GradleDaemon|gradlew"])
    public static let cargo = OwnerApps("Cargo", ["cargo"])
    public static let xcode = OwnerApps("Xcode", ["/Applications/Xcode"])
    public static let simulator = OwnerApps("Simulator", ["Simulator\\.app"])

    /// The complete list. Nothing outside it is ever cleaned.
    public static let items: [SafeItem] = [
        SafeItem(id: "library-caches", label: "App caches", relativePath: "Library/Caches",
                 mode: .contents, owner: adobeEditingApps,
                 note: "Every app rebuilds its cache. Quit big apps first; their next launch is a bit slower.",
                 symbol: "square.stack.3d.up"),
        SafeItem(id: "adobe-media-cache-files", label: "Adobe media cache",
                 relativePath: "Library/Application Support/Adobe/Common/Media Cache Files",
                 mode: .contents, owner: adobeEditingApps,
                 note: "Premiere and After Effects re-render previews when you reopen a project.",
                 symbol: "film.stack"),
        SafeItem(id: "adobe-media-cache-index", label: "Adobe media cache index",
                 relativePath: "Library/Application Support/Adobe/Common/Media Cache",
                 mode: .contents, owner: adobeEditingApps,
                 note: "The index for the Adobe media cache; rebuilt with it.",
                 symbol: "list.bullet.rectangle"),
        SafeItem(id: "claude-vm-bundles", label: "Claude VM images",
                 relativePath: "Library/Application Support/Claude/vm_bundles",
                 mode: .directory, owner: nil,
                 note: "Downloaded again if a feature needs it. Your logins and chats are not touched.",
                 symbol: "shippingbox"),
        SafeItem(id: "claude-3p-vm-bundles", label: "Claude (second profile) VM images",
                 relativePath: "Library/Application Support/Claude-3p/vm_bundles",
                 mode: .directory, owner: nil,
                 note: "Same as above, for the second Claude profile.",
                 symbol: "shippingbox"),
        SafeItem(id: "npm-cache", label: "npm cache", relativePath: ".npm/_cacache",
                 mode: .directory, owner: nil,
                 note: "npm downloads packages again on the next install.",
                 symbol: "cube.box"),
        SafeItem(id: "pnpm-store", label: "pnpm store", relativePath: "Library/pnpm/store",
                 mode: .directory, owner: nil,
                 note: "Existing node_modules keep working; the next pnpm install downloads packages again.",
                 symbol: "cube.box"),
        SafeItem(id: "yarn-cache", label: "Yarn cache", relativePath: ".yarn/berry/cache",
                 mode: .directory, owner: nil,
                 note: "Yarn downloads packages again.",
                 symbol: "cube.box"),
        SafeItem(id: "gradle-caches", label: "Gradle caches", relativePath: ".gradle/caches",
                 mode: .directory, owner: gradle,
                 note: "Only the caches. gradle.properties and your signing settings stay.",
                 symbol: "hammer"),
        SafeItem(id: "gradle-wrapper-dists", label: "Gradle wrapper downloads",
                 relativePath: ".gradle/wrapper/dists", mode: .directory, owner: gradle,
                 note: "The Gradle wrapper downloads its version again.",
                 symbol: "hammer"),
        SafeItem(id: "maven-repository", label: "Maven repository", relativePath: ".m2/repository",
                 mode: .directory, owner: nil,
                 note: "Maven downloads dependencies again; settings.xml stays.",
                 symbol: "archivebox"),
        SafeItem(id: "cargo-registry-cache", label: "Cargo download cache",
                 relativePath: ".cargo/registry/cache", mode: .directory, owner: cargo,
                 note: "Cargo downloads crates again; installed tools stay.",
                 symbol: "shippingbox.circle"),
        SafeItem(id: "cargo-registry-src", label: "Cargo unpacked sources",
                 relativePath: ".cargo/registry/src", mode: .directory, owner: cargo,
                 note: "Unpacked again from the download cache when needed.",
                 symbol: "shippingbox.circle"),
        SafeItem(id: "xcode-derived-data", label: "Xcode DerivedData",
                 relativePath: "Library/Developer/Xcode/DerivedData", mode: .directory, owner: xcode,
                 note: "Build products only; the next Xcode build is a full build.",
                 symbol: "hammer.circle"),
        SafeItem(id: "simulator-caches", label: "iOS Simulator caches",
                 relativePath: "Library/Developer/CoreSimulator/Caches", mode: .directory, owner: simulator,
                 note: "Rebuilt by the Simulator. Your simulators and their apps stay.",
                 symbol: "iphone"),
        SafeItem(id: "old-logs", label: "Old logs (30+ days)", relativePath: "Library/Logs",
                 mode: .olderThan(days: 30), owner: nil,
                 note: "Only log files untouched for 30 days. Recent logs stay.",
                 symbol: "doc.text"),
    ]

    /// Names inside `~/Library/Caches` that are never cleaned (this app's own cache).
    public static func excludedCacheNames() -> Set<String> {
        var s: Set<String> = []
        if let id = Bundle.main.bundleIdentifier { s.insert(id.lowercased()) }
        s.insert(AppInfo.bundleIdentifier.lowercased())
        return s
    }
}

public enum AppInfo {
    public static let bundleIdentifier = "com.flytorakib.macclean"
    public static let name = "MacClean"
}
