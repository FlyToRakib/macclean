import Foundation

/// A folder or file an app keeps in `~/Library`.
public struct AppDataItem: Identifiable, Sendable, Hashable {
    public enum Match: String, Sendable, Hashable {
        /// Named exactly after the app's bundle ID: it belongs to this app.
        case bundleID
        /// Named after the app's name: probably this app's, but could be shared. Never pre-selected.
        case name
        /// A group container for the developer's Team ID, used by no other installed app.
        case team
    }

    public var id: String { path }
    public let path: String
    /// What it is ("Container", "Preferences"...).
    public let kind: String
    public let match: Match
    public let bytes: Int64
    public let isDirectory: Bool

    /// Only exact bundle-ID matches are ticked by default.
    public var preselected: Bool { match == .bundleID }
}

public enum AppFootprint {
    /// Places in `~/Library` named after a bundle ID. `{id}` is replaced by the bundle ID.
    static let bundleIDPlaces: [(String, String)] = [
        ("Library/Containers/{id}", "Container (app data)"),
        ("Library/Application Support/{id}", "Application Support"),
        ("Library/Caches/{id}", "Caches"),
        ("Library/Preferences/{id}.plist", "Preferences"),
        ("Library/Saved Application State/{id}.savedState", "Saved window state"),
        ("Library/HTTPStorages/{id}", "Web storage"),
        ("Library/HTTPStorages/{id}.binarycookies", "Cookies"),
        ("Library/Cookies/{id}.binarycookies", "Cookies"),
        ("Library/WebKit/{id}", "Web data"),
        ("Library/Logs/{id}", "Logs"),
        ("Library/Application Scripts/{id}", "Scripts"),
    ]

    /// Places named after the app's name. Probably this app's; never pre-selected.
    static let namePlaces: [(String, String)] = [
        ("Library/Application Support/{name}", "Application Support (by name)"),
        ("Library/Caches/{name}", "Caches (by name)"),
        ("Library/Logs/{name}", "Logs (by name)"),
    ]

    /// Vendor-wide folder names that many apps share; never matched by name.
    static let sharedNames: Set<String> = [
        "google", "adobe", "microsoft", "apple", "mozilla", "jetbrains", "code", "electron", "python",
        "java", "oracle", "steam", "maxon", "autodesk", "zoom", "app", "data", "cache", "logs", "default",
    ]

    /// This app's data in `~/Library`, biggest first. Read-only.
    /// - Parameter installed: every installed app, so shared folders aren't claimed for one.
    public static func find(for app: InstalledApp, home: String, installed: [InstalledApp]) -> [AppDataItem] {
        var out: [AppDataItem] = []
        var seen = Set<String>()
        func add(_ rel: String, _ kind: String, _ match: AppDataItem.Match) {
            let p = home + "/" + rel
            guard seen.insert(p.lowercased()).inserted else { return }
            var st = stat()
            guard lstat(p, &st) == 0 else { return }
            let type = st.st_mode & S_IFMT
            guard type == S_IFDIR || type == S_IFREG else { return }   // no symlinks
            out.append(AppDataItem(path: p, kind: kind, match: match,
                                   bytes: FileWalk.allocatedSize(p).bytes, isDirectory: type == S_IFDIR))
        }

        if let id = app.bundleID, isPlainName(id) {
            for (t, kind) in bundleIDPlaces { add(t.replacingOccurrences(of: "{id}", with: id), kind, .bundleID) }
            // User launch agents named after the app (for example com.example.app.helper.plist).
            let agents = home + "/Library/LaunchAgents"
            for n in (try? FileManager.default.contentsOfDirectory(atPath: agents)) ?? []
            where n.lowercased().hasPrefix(id.lowercased()) && n.hasSuffix(".plist") {
                add("Library/LaunchAgents/" + n, "Launch agent (starts at login)", .bundleID)
            }
        }

        let sameName = installed.filter { $0.name.lowercased() == app.name.lowercased() }.count
        if sameName <= 1, isPlainName(app.name), app.name.count >= 4, !sharedNames.contains(app.name.lowercased()) {
            for (t, kind) in namePlaces { add(t.replacingOccurrences(of: "{name}", with: app.name), kind, .name) }
        }

        if let team = app.teamID, isPlainName(team),
           installed.filter({ $0.teamID == team }).count <= 1 {
            let gc = home + "/Library/Group Containers"
            for n in (try? FileManager.default.contentsOfDirectory(atPath: gc)) ?? []
            where n.hasPrefix(team + ".") {
                add("Library/Group Containers/" + n, "Shared group container", .team)
            }
        }
        return out.sorted { $0.bytes > $1.bytes }
    }

    /// No slashes, no `..`: safe to put into a path template.
    static func isPlainName(_ s: String) -> Bool {
        !s.isEmpty && !s.contains("/") && !s.contains("..") && s != "." && !s.contains("\0")
    }
}

/// Why an app can't be moved to the Trash by MacClean, or nil when it can.
public enum AppRemoval {
    public enum Refusal: Equatable, Sendable, CustomStringConvertible {
        case partOfMacOS
        case isMacClean
        case running
        case needsAdmin(appStore: Bool)
        case appManagement
        case hasSystemHelpers(String)
        case hasOwnUninstaller(String)
        case outsideApplications

        public var description: String {
            switch self {
            case .partOfMacOS: return "Part of macOS or made by Apple. MacClean never removes these."
            case .isMacClean: return "This is MacClean."
            case .running: return "It's open. Quit it first."
            case .needsAdmin(let appStore):
                return appStore
                    ? "It came from the App Store and is installed for all users, so removing it needs an administrator password. Drag it to the Trash in Finder, or use Launchpad."
                    : "It's installed for all users, so removing it needs an administrator password. Drag it to the Trash in Finder."
            case .appManagement:
                return "macOS protects this app from being changed by other apps. Drag it to the Trash in Finder, or allow MacClean in System Settings → Privacy & Security → App Management."
            case .hasSystemHelpers(let what): return "It installed system helpers (\(what)) that need an administrator to remove. Use the app's own uninstaller or its settings."
            case .hasOwnUninstaller(let name): return "It comes with its own uninstaller (\(name)). Use that so nothing is left behind."
            case .outsideApplications: return "Not in an Applications folder."
            }
        }
    }

    /// Folders checked for system-wide launch daemons and agents.
    public static let systemLaunchFolders = ["/Library/LaunchDaemons", "/Library/LaunchAgents"]

    public static func refusal(for app: InstalledApp, pathGuard: PathGuard, running: RunningAppChecking,
                               launchFolders: [String] = systemLaunchFolders) -> Refusal? {
        // Anywhere else outside the allowed roots (home, /Applications) is refused just below.
        if app.isAppleSigned || PathGuard.isInside(app.path, "/System") { return .partOfMacOS }
        if app.bundleID?.lowercased() == AppInfo.bundleIdentifier.lowercased()
            || app.path == Bundle.main.bundlePath { return .isMacClean }
        guard (try? pathGuard.checkTarget(app.path)) != nil else { return .outsideApplications }
        if running.isRunning(app.owner) { return .running }
        if let u = ownUninstaller(app) { return .hasOwnUninstaller(u) }
        if let h = systemHelpers(app, launchFolders: launchFolders) { return .hasSystemHelpers(h) }
        if !canMove(app.path) {
            return permissionsAllowMove(app.path) ? .appManagement : .needsAdmin(appStore: app.isAppStore)
        }
        return nil
    }

    /// Moving a folder needs write access to it (to update its `..`) and to its parent. This
    /// asks the system, so it also reflects macOS's App Management protection.
    static func canMove(_ path: String) -> Bool {
        access(path, W_OK) == 0 && access((path as NSString).deletingLastPathComponent, W_OK) == 0
    }

    /// The plain owner/group/other permission bits alone would allow the move. When they do but
    /// `canMove` says no, macOS's App Management protection is what blocks it, not ownership.
    static func permissionsAllowMove(_ path: String) -> Bool {
        func writable(_ p: String) -> Bool {
            var st = stat()
            guard lstat(p, &st) == 0 else { return false }
            if getuid() == 0 { return true }
            if st.st_uid == getuid() { return st.st_mode & S_IWUSR != 0 }
            var groups = [gid_t](repeating: 0, count: 64)
            let n = getgroups(Int32(groups.count), &groups)
            if n > 0, groups.prefix(Int(n)).contains(st.st_gid) || st.st_gid == getgid() { return st.st_mode & S_IWGRP != 0 }
            return st.st_mode & S_IWOTH != 0
        }
        return writable(path) && writable((path as NSString).deletingLastPathComponent)
    }

    /// A vendor folder like `/Applications/Adobe After Effects 2026/` holding "Uninstall ...".
    static func ownUninstaller(_ app: InstalledApp) -> String? {
        let parent = (app.path as NSString).deletingLastPathComponent
        guard !PathGuard.applicationRoots.contains(parent), !parent.hasSuffix("/Applications") else { return nil }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: parent)) ?? []
        return names.sorted().first { n in
            let l = n.lowercased()
            return (l.hasPrefix("uninstall") || l.contains(" uninstaller")) && n != (app.path as NSString).lastPathComponent
        }
    }

    /// Privileged helpers inside the bundle, or system-wide launch jobs tied to the app.
    static func systemHelpers(_ app: InstalledApp, launchFolders: [String]) -> String? {
        let fm = FileManager.default
        for sub in ["Contents/Library/LaunchServices", "Contents/Library/SystemExtensions"] {
            if let n = try? fm.contentsOfDirectory(atPath: app.path + "/" + sub), n.contains(where: { !$0.hasPrefix(".") }) {
                return sub.hasSuffix("SystemExtensions") ? "a system extension" : "a privileged helper"
            }
        }
        let id = app.bundleID?.lowercased()
        for folder in launchFolders {
            for n in (try? fm.contentsOfDirectory(atPath: folder)) ?? [] where n.hasSuffix(".plist") {
                guard let d = NSDictionary(contentsOfFile: folder + "/" + n) as? [String: Any] else { continue }
                let label = (d["Label"] as? String)?.lowercased() ?? ""
                let assoc = (d["AssociatedBundleIdentifiers"] as? [String]) ?? (d["AssociatedBundleIdentifiers"] as? String).map { [$0] } ?? []
                let program = (d["Program"] as? String) ?? (d["ProgramArguments"] as? [String])?.first ?? ""
                if let id, assoc.contains(where: { $0.lowercased() == id }) || label == id || label.hasPrefix(id + ".") {
                    return "\(folder)/\(n)"
                }
                if PathGuard.isInside(program, app.path) { return "\(folder)/\(n)" }
            }
        }
        return nil
    }
}
