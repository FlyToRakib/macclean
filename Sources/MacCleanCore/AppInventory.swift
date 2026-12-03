import AppKit
import CoreServices
import Foundation
import Security

/// One installed app. Read-only description; nothing here changes the disk.
public struct InstalledApp: Identifiable, Sendable, Hashable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let bundleID: String?
    public let version: String?
    /// Allocated size of the bundle itself (its data is measured separately).
    public let bytes: Int64
    /// Installed from the Mac App Store (it has a receipt).
    public let isAppStore: Bool
    /// The developer's Team ID from the code signature, if signed.
    public let teamID: String?
    /// Signed by Apple itself (part of macOS or an Apple app).
    public let isAppleSigned: Bool
    /// When it was last opened, from Spotlight. nil if Spotlight doesn't know.
    public let lastUsed: Date?

    /// Matches this app's bundle path in the running-apps snapshot.
    public var owner: OwnerApps {
        OwnerApps(name, ["^" + NSRegularExpression.escapedPattern(for: path) + "(/|$)"])
    }
}

public enum AppInventory {
    /// `.app` bundles under `roots`, looking `maxDepth` folders down (for vendor folders like
    /// `/Applications/Adobe After Effects 2026/`). Never looks inside an app, never follows
    /// symlinks (Safari in /Applications is a symlink into the system).
    public static func findApps(in roots: [String], maxDepth: Int = 2) -> [String] {
        var out: [String] = []
        func visit(_ dir: String, depth: Int) {
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return }
            for n in names.sorted() where !n.hasPrefix(".") {
                let p = dir + "/" + n
                var st = stat()
                guard lstat(p, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { continue }
                if n.lowercased().hasSuffix(".app") {
                    out.append(p)
                } else if depth < maxDepth {
                    visit(p, depth: depth + 1)
                }
            }
        }
        for r in roots { visit(r, depth: 1) }
        return out
    }

    /// Reads one app's Info.plist, signature, size and last-used date.
    public static func describe(_ path: String) -> InstalledApp? {
        guard path.lowercased().hasSuffix(".app") else { return nil }
        let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist") as? [String: Any] ?? [:]
        let file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let name = (info["CFBundleDisplayName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? (info["CFBundleName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? file
        let sig = signature(path)
        return InstalledApp(
            path: path,
            name: name,
            bundleID: info["CFBundleIdentifier"] as? String,
            version: (info["CFBundleShortVersionString"] as? String) ?? (info["CFBundleVersion"] as? String),
            bytes: FileWalk.allocatedSize(path).bytes,
            isAppStore: FileManager.default.fileExists(atPath: path + "/Contents/_MASReceipt/receipt"),
            teamID: sig.teamID,
            isAppleSigned: sig.apple,
            lastUsed: lastUsed(path))
    }

    /// Every app under `roots`, biggest first. Runs several at a time.
    public static func scan(roots: [String]) async -> [InstalledApp] {
        let paths = findApps(in: roots)
        return await withTaskGroup(of: InstalledApp?.self) { group in
            var it = paths.makeIterator()
            var out: [InstalledApp] = []
            for _ in 0..<6 { if let p = it.next() { group.addTask { describe(p) } } }
            while let r = await group.next() {
                if let r { out.append(r) }
                if let p = it.next() { group.addTask { describe(p) } }
            }
            return out.sorted { $0.bytes > $1.bytes }
        }
    }

    /// The default places apps live: /Applications and ~/Applications.
    public static func defaultRoots(home: String) -> [String] { PathGuard.applicationRoots + [home + "/Applications"] }

    /// Team ID, and whether Apple itself signed it. Only the signature is checked (fast), not
    /// every file in the bundle.
    static func signature(_ path: String) -> (teamID: String?, apple: Bool) {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code else {
            return (nil, false)
        }
        var info: CFDictionary?
        SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
        let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
        var req: SecRequirement?
        // "anchor apple" is Apple's own signature, not "any Developer ID".
        SecRequirementCreateWithString("anchor apple" as CFString, [], &req)
        let flags = SecCSFlags(rawValue: kSecCSDoNotValidateResources | kSecCSDoNotValidateExecutable)
        let apple = req.map { SecStaticCodeCheckValidity(code, flags, $0) == errSecSuccess } ?? false
        return (team, apple)
    }

    static func lastUsed(_ path: String) -> Date? {
        guard let item = MDItemCreate(nil, path as CFString) else { return nil }
        return MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
    }
}
