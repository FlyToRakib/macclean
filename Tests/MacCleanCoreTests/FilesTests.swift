import Foundation
import Testing
@testable import MacCleanCore

extension Fixture {
    /// A file with its own contents: `seed` fills it, `mark` changes one byte in the middle.
    @discardableResult
    func content(_ rel: String, bytes: Int = 300_000, seed: UInt8 = 1, mark: UInt8? = nil, ageDays: Double = 0) throws -> String {
        let p = path(rel)
        try FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        var d = Data((0..<bytes).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ Int(seed)) })
        if let mark { d[bytes / 2] = mark }
        try d.write(to: URL(fileURLWithPath: p))
        if ageDays > 0 {
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-ageDays * 86_400)], ofItemAtPath: p)
        }
        return p
    }

    /// The guard the app uses: personal folders separate from locked ones.
    func standardGuard(userProtected: [String] = []) -> PathGuard {
        PathGuard.standard(home: URL(fileURLWithPath: home), userProtected: userProtected)
    }
}

@Suite struct PersonalFolderTests {
    @Test func defaultsSplitIntoPersonalAndLocked() {
        let personal = Set(PathGuard.defaultPersonalRelative), locked = Set(PathGuard.defaultLockedRelative)
        #expect(personal.isDisjoint(with: locked))
        #expect(personal.union(locked) == Set(PathGuard.defaultProtectedRelative))
        #expect(personal.contains("Documents") && personal.contains("Downloads"))
        #expect(locked.contains("Library/Mobile Documents") && locked.contains(".ssh") && locked.contains("Library/Keychains"))
    }

    @Test func aTickedFileMayComeFromInsideAPersonalFolder() throws {
        let fx = try Fixture()
        let f = try fx.file("Documents/old/movie.mov")
        let g = fx.standardGuard()
        #expect(throws: PathGuard.Refusal.insideProtected(fx.path("Documents"))) { try g.checkTarget(f) }
        #expect(try g.checkTarget(f, allowPersonal: true) == f)
        #expect(g.isInsidePersonal(f))
    }

    @Test func thePersonalFolderItselfAndFoldersHoldingOneStayRefused() throws {
        let fx = try Fixture()
        try fx.file("Work/Docs/a.pdf")
        try fx.file("Documents/a.pdf")
        let g = PathGuard(home: URL(fileURLWithPath: fx.home), protectedPaths: [], personalPaths: [fx.path("Work/Docs")])
        #expect(throws: PathGuard.Refusal.insideProtected(fx.path("Work/Docs"))) { try g.checkTarget(fx.path("Work/Docs"), allowPersonal: true) }
        #expect(throws: PathGuard.Refusal.containsProtected(fx.path("Work/Docs"))) { try g.checkTarget(fx.path("Work"), allowPersonal: true) }
        let std = fx.standardGuard()
        #expect(throws: PathGuard.Refusal.insideProtected(fx.path("Documents"))) { try std.checkTarget(fx.path("Documents"), allowPersonal: true) }
    }

    @Test func lockedAndUserProtectedFoldersWinOverPersonal() throws {
        let fx = try Fixture()
        let icloud = try fx.file("Library/Mobile Documents/com~apple~CloudDocs/a.mov")
        let taxes = try fx.file("Documents/Taxes/2025.pdf")
        let g = fx.standardGuard(userProtected: [fx.path("Documents/Taxes")])
        #expect(throws: PathGuard.Refusal.insideProtected(fx.path("Library/Mobile Documents"))) { try g.checkTarget(icloud, allowPersonal: true) }
        #expect(throws: PathGuard.Refusal.insideProtected(fx.path("Documents/Taxes"))) { try g.checkTarget(taxes, allowPersonal: true) }

        // A folder given as both locked and personal stays locked.
        let both = PathGuard(home: URL(fileURLWithPath: fx.home), protectedPaths: [fx.path("Documents")],
                             personalPaths: [fx.path("Documents")])
        #expect(both.personal.isEmpty)
        #expect(throws: PathGuard.Refusal.insideProtected(fx.path("Documents"))) { try both.checkTarget(taxes, allowPersonal: true) }
    }

    @Test func theCleanerNeverEntersAPersonalFolder() throws {
        let fx = try Fixture()
        let d = try fx.mkdir("Documents/cache")
        try fx.file("Documents/cache/x")
        let g = fx.standardGuard()
        #expect(throws: PathGuard.Refusal.insideProtected(fx.path("Documents"))) { try g.checkFolder(d) }
        #expect(throws: PathGuard.Refusal.insideProtected(fx.path("Documents"))) { try g.checkEntry(d + "/x", within: d) }
    }

    @Test func onlyLargeFilesAndDuplicatesMayLeaveAPersonalFolder() throws {
        let fx = try Fixture()
        let a = try fx.file("Downloads/a.dmg"), b = try fx.file("Downloads/b.dmg")
        let c = try fx.file("Downloads/c.dmg"), d = try fx.file("Downloads/d.plist")
        let action = TrashAction(pathGuard: fx.standardGuard(), running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash))
        func t(_ p: String, _ s: ItemSource) -> TrashTarget { .scanned(p, label: "x", source: s)! }
        let run = action.run([t(a, .largeFile), t(b, .duplicate), t(c, .leftover), t(d, .app)])
        #expect(!fx.exists(a) && !fx.exists(b))
        #expect(fx.exists(c) && fx.exists(d))
        #expect(run.items[2].skipped == "\(PathGuard.Refusal.insideProtected(fx.path("Downloads")))")
        #expect(run.items[3].skipped != nil)
    }
}

@Suite struct FileScanTests {
    func options() -> FileScanOptions {
        var o = FileScanOptions()
        o.minBytes = 100_000
        return o
    }

    @Test func collectsBigFilesAndSkipsWhatItShould() async throws {
        let fx = try Fixture()
        let big = try fx.file("Movies/trip.mov", bytes: 200_000)
        let top = try fx.file("loose.zip", bytes: 150_000)
        try fx.file("Movies/small.mov", bytes: 5_000)
        try fx.file("Library/Caches/big.bin", bytes: 200_000)
        try fx.file(".Trash/old.mov", bytes: 200_000)
        try fx.file(".hidden/big.bin", bytes: 200_000)
        try fx.file("Projects/.secret.bin", bytes: 200_000)
        try fx.file("Projects/web/node_modules/pkg/big.js", bytes: 200_000)
        try fx.file("Projects/Tool.app/Contents/MacOS/Tool", bytes: 200_000)
        try fx.file("Library/Mobile Documents/a.mov", bytes: 200_000)
        try fx.file("Private/keep.mov", bytes: 200_000)
        try fx.symlink("Projects/link.mov", to: big)
        let vm = try fx.mkdir("VMs/Linux.utm")
        try fx.file("VMs/Linux.utm/Data/disk.img", bytes: 300_000)

        let r = await FileScan.scan(pathGuard: fx.standardGuard(userProtected: [fx.path("Private")]), options: options())
        let paths = Set(r.files.map(\.path))
        #expect(paths == [big, top, vm])
        let bundle = try #require(r.files.first { $0.path == vm })
        #expect(bundle.isBundle && bundle.allocated >= 300_000)
        #expect(r.files.first { $0.path == big }?.fingerprint == Fingerprint.of(big))
    }
}

@Suite struct LargeFilesTests {
    @Test func kindsComeFromTheExtension() {
        #expect(FileKind(path: "/a/b.MOV") == .video)
        #expect(FileKind(path: "/a/b.dmg") == .diskImage)
        #expect(FileKind(path: "/a/b.pkg") == .installer)
        #expect(FileKind(path: "/a/b.utm") == .virtualMachine)
        #expect(FileKind(path: "/a/b.tar.gz") == .archive)
        #expect(FileKind(path: "/a/README") == .other)
    }

    @Test func filtersBySizeAndKnowsWhenAFileWasLastUsed() async throws {
        let fx = try Fixture()
        let old = try fx.file("Downloads/old.dmg", bytes: 400_000, ageDays: 400)
        let opened = try fx.file("Projects/opened.mov", bytes: 300_000, ageDays: 400)
        try fx.file("Projects/small.mov", bytes: 120_000)
        let g = fx.standardGuard()
        var o = FileScanOptions()
        o.minBytes = 100_000
        let scan = await FileScan.scan(pathGuard: g, options: o)
        let recent = Date().addingTimeInterval(-86_400)
        let files = LargeFiles.find(in: scan.files, minBytes: 250_000, pathGuard: g,
                                    lastOpened: { $0 == opened ? recent : nil })
        #expect(files.map(\.file.path) == [old, opened])
        #expect(files[0].inPersonalFolder && !files[1].inPersonalFolder)
        #expect(files[0].isUnused(days: 90))
        #expect(!files[1].isUnused(days: 90))   // modified long ago, but opened yesterday
        #expect(files[0].target.source == .largeFile)
    }
}

@Suite struct DuplicateTests {
    func scan(_ fx: Fixture, _ g: PathGuard? = nil) async -> [ScannedFile] {
        var o = FileScanOptions()
        o.minBytes = 100_000
        return await FileScan.scan(pathGuard: g ?? fx.standardGuard(), options: o).files
    }

    @Test func groupsIdenticalFilesOnly() async throws {
        let fx = try Fixture()
        let a = try fx.content("Projects/a.bin", seed: 1)
        let b = try fx.content("Downloads/a copy.bin", seed: 1)
        let c = try fx.content("Music/a.bin", seed: 1)
        try fx.content("Projects/other.bin", seed: 2)                 // same size, other contents
        try fx.content("Projects/middle.bin", seed: 1, mark: 9)       // same ends, differs in the middle
        try fx.content("Projects/shorter.bin", bytes: 299_999, seed: 1)
        let groups = await DuplicateFinder.find(in: scan(fx), minBytes: 100_000)
        #expect(groups.count == 1)
        let g = try #require(groups.first)
        #expect(Set(g.copies.map(\.file.path)) == [a, b, c])
        #expect(g.id.count == 64)
        #expect(g.suggestedKeeper.file.path != b)    // never keeps the one in Downloads
    }

    @Test func leavesHardLinksOut() async throws {
        let fx = try Fixture()
        let a = try fx.content("Projects/a.bin")
        try FileManager.default.linkItem(atPath: a, toPath: fx.path("Projects/a-link.bin"))
        #expect(await DuplicateFinder.find(in: scan(fx), minBytes: 100_000).isEmpty)
    }

    @Test func keepsTheOldestCopyOutsideDownloads() async throws {
        let fx = try Fixture()
        let newer = try fx.content("Projects/new.bin", ageDays: 1)
        let older = try fx.content("Projects/sub/old.bin", ageDays: 30)
        let oldest = try fx.content("Downloads/oldest.bin", ageDays: 90)
        let g = try #require(await DuplicateFinder.find(in: scan(fx), minBytes: 100_000).first)
        #expect(g.copies.map(\.file.path) == [older, newer, oldest])
    }

    @Test func atLeastOneCopyAlwaysStays() async throws {
        let fx = try Fixture()
        let a = try fx.content("Projects/a.bin", ageDays: 10)
        let b = try fx.content("Projects/b.bin")
        let g = try #require(await DuplicateFinder.find(in: scan(fx), minBytes: 100_000).first)
        #expect(throws: DuplicateFinder.Refusal.noCopyLeft) { try DuplicateFinder.targets(for: g, removing: [a, b]) }
        #expect(throws: DuplicateFinder.Refusal.notInGroup(fx.path("x"))) { try DuplicateFinder.targets(for: g, removing: [fx.path("x")]) }
        let t = try DuplicateFinder.targets(for: g, removing: [b])
        #expect(t.map(\.path) == [b] && t[0].source == .duplicate)

        // The copy being kept changed since the scan: refuse, so nothing is lost.
        try Data(repeating: 1, count: 10).write(to: URL(fileURLWithPath: a))
        #expect(throws: DuplicateFinder.Refusal.keeperChanged) { try DuplicateFinder.targets(for: g, removing: [b]) }
    }

    @Test func removesTheExtraCopyThroughTheTrash() async throws {
        let fx = try Fixture()
        let keep = try fx.content("Documents/a.bin", ageDays: 5)
        let extra = try fx.content("Downloads/a.bin")
        let g = try #require(await DuplicateFinder.find(in: scan(fx), minBytes: 100_000).first)
        let targets = try DuplicateFinder.targets(for: g, removing: Set(g.suggestedRemovals.map(\.file.path)))
        let action = TrashAction(pathGuard: fx.standardGuard(), running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash))
        let run = action.run(targets)
        #expect(run.items.allSatisfy { $0.skipped == nil })
        #expect(fx.exists(keep) && !fx.exists(extra))
    }

    @Test func anAPFSCloneSavesAlmostNothing() async throws {
        let fx = try Fixture()
        let a = try fx.content("Projects/a.bin", bytes: 2_000_000, ageDays: 3)
        let clone = fx.path("Projects/clone.bin")
        guard clonefile(a, clone, 0) == 0 else { return }   // not APFS: nothing to check
        let copy = try fx.content("Projects/copy.bin", bytes: 2_000_000)
        guard let info = DuplicateFinder.apfsInfo(clone) else { return }
        #expect(info.privateSize < 100_000)
        #expect(DuplicateFinder.apfsInfo(a)?.cloneID == info.cloneID)

        let g = try #require(await DuplicateFinder.find(in: scan(fx), minBytes: 100_000).first)
        #expect(g.copies.count == 3)
        #expect(g.savings(removing: [clone]) < 100_000)
        #expect(g.savings(removing: [copy]) >= 2_000_000)
    }
}
