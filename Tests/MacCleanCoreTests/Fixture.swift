import Foundation
@testable import MacCleanCore

/// A fake home folder inside the system temp folder. Tests only ever delete inside it.
final class Fixture {
    let root: String
    let home: String
    let trash: String

    init() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("macclean-tests-\(UUID().uuidString)").path
        let resolved = (try? FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)).map { PathGuard.resolve(base)! } ?? base
        precondition(resolved.contains("macclean-tests-"), "fixture must live in a temp folder")
        root = resolved
        home = root + "/home"
        trash = root + "/Trash"
        try mkdir("")
        try FileManager.default.createDirectory(atPath: trash, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(atPath: root) }

    func path(_ rel: String) -> String { rel.isEmpty ? home : home + "/" + rel }

    @discardableResult
    func mkdir(_ rel: String) throws -> String {
        let p = path(rel)
        try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        return p
    }

    @discardableResult
    func file(_ rel: String, bytes: Int = 10_000, ageDays: Double = 0) throws -> String {
        let p = path(rel)
        try FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(repeating: 7, count: bytes).write(to: URL(fileURLWithPath: p))
        if ageDays > 0 {
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-ageDays * 86_400)], ofItemAtPath: p)
        }
        return p
    }

    func symlink(_ rel: String, to dest: String) throws {
        try FileManager.default.createSymbolicLink(atPath: path(rel), withDestinationPath: dest)
    }

    func exists(_ p: String) -> Bool {
        var st = stat()
        return lstat(p, &st) == 0
    }

    func pathGuard(extra: [String] = []) -> PathGuard {
        PathGuard(home: URL(fileURLWithPath: home), protectedPaths: PathGuard.defaultProtected(home: home) + extra)
    }
}

/// Moves "trashed" items into the fixture's own Trash folder instead of the real one.
struct FixtureRemover: Remover {
    let trash: String
    func trash(_ path: String) throws -> String? {
        let dest = trash + "/" + UUID().uuidString + "-" + (path as NSString).lastPathComponent
        try FileManager.default.moveItem(atPath: path, toPath: dest)
        return dest
    }
    func delete(_ path: String) throws {
        precondition(path.contains("macclean-tests-"), "tests may only delete inside the temp fixture")
        try FileManager.default.removeItem(atPath: path)
    }
    func move(_ from: String, to: String) throws {
        try FileManager.default.moveItem(atPath: from, toPath: to)
    }
}

extension Fixture {
    /// A fake `/Applications` next to the fake home folder.
    var applications: String { root + "/Applications" }

    /// A fake app bundle. `in` is a folder under the fake /Applications (for vendor folders).
    @discardableResult
    func app(_ name: String, bytes: Int = 20_000, bundleID: String? = nil, in folder: String? = nil,
             receipt: Bool = false) throws -> String {
        let dir = folder.map { applications + "/" + $0 } ?? applications
        let p = dir + "/" + name + ".app"
        let bin = p + "/Contents/MacOS/" + name
        try FileManager.default.createDirectory(atPath: (bin as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(repeating: 1, count: bytes).write(to: URL(fileURLWithPath: bin))
        var info: [String: Any] = ["CFBundleName": name, "CFBundleShortVersionString": "1.2"]
        if let bundleID { info["CFBundleIdentifier"] = bundleID }
        (info as NSDictionary).write(toFile: p + "/Contents/Info.plist", atomically: true)
        if receipt {
            try FileManager.default.createDirectory(atPath: p + "/Contents/_MASReceipt", withIntermediateDirectories: true)
            try Data([1]).write(to: URL(fileURLWithPath: p + "/Contents/_MASReceipt/receipt"))
        }
        return p
    }

    /// A guard that may also reach the fake `/Applications`. It lives under `/private/var`, which
    /// the public initializer drops as a system folder, so this uses the test-only one.
    func appsGuard(extra: [String] = []) throws -> PathGuard {
        try FileManager.default.createDirectory(atPath: applications, withIntermediateDirectories: true)
        return PathGuard(home: URL(fileURLWithPath: home), protectedPaths: PathGuard.defaultProtected(home: home) + extra,
                         extraRoots: [applications], keepSystemRoots: true)
    }
}
