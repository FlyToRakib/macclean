import Foundation

/// Moves or deletes one file-system entry. Abstracted so tests never touch the real Trash.
public protocol Remover: Sendable {
    /// Moves to the Trash and returns where it went.
    func trash(_ path: String) throws -> String?
    func delete(_ path: String) throws
    func move(_ from: String, to: String) throws
}

public struct FileManagerRemover: Remover {
    public init() {}
    public func trash(_ path: String) throws -> String? {
        var out: NSURL?
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &out)
        return out?.path
    }
    public func delete(_ path: String) throws {
        try FileManager.default.removeItem(atPath: path)
    }
    public func move(_ from: String, to: String) throws {
        try FileManager.default.moveItem(atPath: from, toPath: to)
    }
}

public struct Cleaner: Sendable {
    public let pathGuard: PathGuard
    public let running: RunningAppChecking
    public let remover: Remover
    public let excludedCacheNames: Set<String>
    /// Where trashed items must be for "Restore" to move them back.
    public let trashFolder: String

    public init(pathGuard: PathGuard, running: RunningAppChecking = RunningApps(),
                remover: Remover = FileManagerRemover(),
                excludedCacheNames: Set<String> = Allowlist.excludedCacheNames(),
                trashFolder: String? = nil) {
        self.pathGuard = pathGuard
        self.running = running
        self.remover = remover
        self.excludedCacheNames = excludedCacheNames
        self.trashFolder = trashFolder ?? pathGuard.home + "/.Trash"
    }

    /// Cleans the given allowlist items. Every item is re-checked here (in use? path guard?)
    /// right before it is touched, whatever the scan said.
    public func clean(_ items: [SafeItem], method: CleanMethod, progress: (@Sendable (String) -> Void)? = nil) -> CleanRun {
        let freeBefore = DiskSpace.forVolume(of: pathGuard.home)?.available ?? 0
        var run = CleanRun(id: UUID(), date: Date(), method: method, items: [], freeBefore: freeBefore, freeAfter: freeBefore)
        let allowed = Set(Allowlist.items.map(\.self))
        for item in items {
            progress?(item.label)
            let path = item.path(home: pathGuard.home)
            var result = CleanRun.Item(itemID: item.id, label: item.label, path: path, bytesRemoved: 0,
                                       entries: [], skipped: nil, failures: [], source: .allowlist)
            defer { run.items.append(result) }

            // Only items that are literally on the built-in list.
            guard allowed.contains(item) || allowUnlisted else { result.skipped = "not on the allowlist"; continue }
            if running.isRunning(item.owner) {
                result.skipped = "\(item.owner?.displayName ?? "its app") is running"
                continue
            }
            do { try pathGuard.checkFolder(path) } catch {
                result.skipped = "\(error)"
                continue
            }
            let before = FileWalk.cleanableSize(path, mode: item.mode).bytes
            for target in targets(of: item, root: path) {
                do {
                    if target == path {
                        try pathGuard.checkFolder(target)   // directory mode: the item root itself
                    } else {
                        try pathGuard.checkEntry(target, within: path)
                    }
                } catch PathGuard.Refusal.symlink {
                    continue  // symlinks are left alone
                } catch {
                    result.failures.append("\(target): \(error)")
                    continue
                }
                do {
                    switch method {
                    case .trash:
                        let t = try remover.trash(target)
                        result.entries.append(.init(original: target, trashed: t))
                    case .permanent:
                        try remover.delete(target)
                        result.entries.append(.init(original: target, trashed: nil))
                    }
                } catch {
                    result.failures.append("\(target): \(error.localizedDescription)")
                }
            }
            let after = FileManager.default.fileExists(atPath: path) ? FileWalk.cleanableSize(path, mode: item.mode).bytes : 0
            result.bytesRemoved = max(0, before - after)
        }
        run.freeAfter = DiskSpace.forVolume(of: pathGuard.home)?.available ?? freeBefore
        return run
    }

    /// Set only by tests that use their own items inside a temp folder.
    var allowUnlisted = false

    /// What gets moved or deleted for an item.
    func targets(of item: SafeItem, root: String) -> [String] {
        switch item.mode {
        case .directory:
            return [root]
        case .contents:
            let names = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
            return names
                .filter { !(item.id == "library-caches" && excludedCacheNames.contains($0.lowercased())) }
                .sorted()
                .map { root + "/" + $0 }
        case .olderThan(let days):
            return FileWalk.oldFiles(root, days: days).files.map(\.0)
        }
    }

    // MARK: - Restore

    public struct RestoreResult: Sendable, Equatable {
        public var restored = 0
        /// Already rebuilt by its app, so the trashed copy was left in the Trash.
        public var alreadyExists = 0
        /// No longer in the Trash (emptied or moved).
        public var missing = 0
        public var failures: [String] = []
    }

    /// Moves a trash run's entries back to where they were. Nothing is overwritten: if the app
    /// already rebuilt a folder, the trashed copy stays in the Trash. Works for runs from
    /// `TrashAction` too; entries outside home go back only if this guard has their root
    /// (for example `/Applications`).
    public func restore(_ run: CleanRun) -> RestoreResult {
        var r = RestoreResult()
        guard run.method == .trash else { return r }
        let trash = PathGuard.resolve(trashFolder) ?? trashFolder
        for item in run.items {
            for e in item.entries {
                guard let t = e.trashed else { continue }
                let resolved = PathGuard.resolve(t)
                guard let src = resolved, PathGuard.isInside(src, trash) else { r.missing += 1; continue }
                guard let dst = PathGuard.normalize(e.original), pathGuard.isWithinAllowedRoots(dst),
                      !e.original.contains("..") else {
                    r.failures.append("\(e.original): refused")
                    continue
                }
                var st = stat()
                if lstat(dst, &st) == 0 { r.alreadyExists += 1; continue }
                let parent = (dst as NSString).deletingLastPathComponent
                do {
                    try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
                    try remover.move(src, to: dst)
                    r.restored += 1
                } catch {
                    r.failures.append("\(e.original): \(error.localizedDescription)")
                }
            }
        }
        return r
    }
}
