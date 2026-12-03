import AppKit
import Foundation

/// Data in `~/Library` that belongs to an app that is no longer installed.
public struct LeftoverGroup: Identifiable, Sendable, Hashable {
    public var id: String { bundleID }
    public let bundleID: String
    public let items: [AppDataItem]
    public var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
}

/// Finds data named after bundle IDs that no installed app has. These are guesses, so the
/// screen shows them for review with nothing pre-selected.
///
/// To stay on the safe side it only looks in places apps (not command-line tools) use, and it
/// skips a bundle ID when:
/// - it starts with `com.apple.` or `group.`, or is MacClean's own;
/// - macOS knows an app with that ID anywhere on this Mac (Launch Services);
/// - an installed app's ID is a prefix of it (helpers and extensions: `com.example.app.helper`);
/// - an installed app comes from the same vendor (`com.google.*` while Chrome is installed),
///   because vendors share background tools such as updaters.
public enum AppLeftovers {
    /// (folder, suffix to strip, kind). Caches are left to the cleaner on purpose.
    static let places: [(String, String, String)] = [
        ("Library/Containers", "", "Container (app data)"),
        ("Library/Saved Application State", ".savedState", "Saved window state"),
        ("Library/Application Scripts", "", "Scripts"),
        ("Library/HTTPStorages", "", "Web storage"),
        ("Library/HTTPStorages", ".binarycookies", "Cookies"),
        ("Library/WebKit", "", "Web data"),
        ("Library/Preferences", ".plist", "Preferences"),
    ]

    /// Reverse-DNS with at least three parts, like `com.example.App`.
    static func looksLikeBundleID(_ s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 3, AppFootprint.isPlainName(s) else { return false }
        return parts.allSatisfy { p in !p.isEmpty && p.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } }
    }

    /// `UBF8T346G9.com.microsoft.teams` → `com.microsoft.teams`: some folders put the
    /// developer's Team ID (10 capitals and digits) in front of the bundle ID.
    static func withoutTeamPrefix(_ id: String) -> String {
        let parts = id.split(separator: ".", maxSplits: 1)
        guard parts.count == 2, parts[0].count == 10,
              parts[0].allSatisfy({ ($0.isUppercase && $0.isLetter) || $0.isNumber }) else { return id }
        return String(parts[1])
    }

    static func vendor(_ id: String) -> String {
        id.lowercased().split(separator: ".").prefix(2).joined(separator: ".")
    }

    /// - Parameters:
    ///   - installedIDs: bundle IDs of installed apps.
    ///   - knownToSystem: whether macOS knows an app with this ID anywhere. Defaults to
    ///     Launch Services; tests pass their own.
    public static func find(home: String, installedIDs: Set<String>,
                            knownToSystem: (String) -> Bool = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil })
        -> [LeftoverGroup] {
        let installed = Set(installedIDs.map { $0.lowercased() })
        let vendors = Set(installed.map(vendor))
        var byID: [String: [AppDataItem]] = [:]
        var verdict: [String: Bool] = [:]

        func isLeftover(_ raw: String) -> Bool {
            let id = withoutTeamPrefix(raw)
            let l = id.lowercased()
            if let v = verdict[l] { return v }
            let v = looksLikeBundleID(id) && !(l.hasPrefix("com.apple.") || l.hasPrefix("group.") || l.hasPrefix("groups.")
                      || l.hasPrefix("systemgroup.") || l == AppInfo.bundleIdentifier.lowercased()
                      || installed.contains(l)
                      || installed.contains(where: { l.hasPrefix($0 + ".") })
                      || vendors.contains(vendor(l))
                      || knownToSystem(id))
            verdict[l] = v
            return v
        }

        for (folder, suffix, kind) in places {
            let dir = home + "/" + folder
            for n in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] {
                guard suffix.isEmpty ? !n.contains(".plist") && !n.hasSuffix(".savedState") && !n.hasSuffix(".binarycookies")
                                     : n.hasSuffix(suffix) else { continue }
                let id = suffix.isEmpty ? n : String(n.dropLast(suffix.count))
                guard looksLikeBundleID(id), isLeftover(id) else { continue }
                let p = dir + "/" + n
                var st = stat()
                guard lstat(p, &st) == 0 else { continue }
                let type = st.st_mode & S_IFMT
                guard type == S_IFDIR || type == S_IFREG else { continue }
                byID[withoutTeamPrefix(id).lowercased(), default: []].append(
                    AppDataItem(path: p, kind: kind, match: .bundleID,
                                bytes: FileWalk.allocatedSize(p).bytes, isDirectory: type == S_IFDIR))
            }
        }
        return byID.map { id, items in
            LeftoverGroup(bundleID: items.map { withoutTeamPrefix(idFromPath($0.path)) }.first { $0.lowercased() == id } ?? id,
                          items: items.sorted { $0.bytes > $1.bytes })
        }
        .sorted { $0.bytes > $1.bytes }
    }

    /// The bundle ID as spelled on disk (for display).
    static func idFromPath(_ p: String) -> String {
        var n = (p as NSString).lastPathComponent
        for (_, suffix, _) in places where !suffix.isEmpty && n.hasSuffix(suffix) { n = String(n.dropLast(suffix.count)) }
        return n
    }
}
