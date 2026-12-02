import Foundation
import Testing
@testable import MacCleanCore

@Suite struct CleanerTests {
    func item(_ id: String) -> SafeItem { Allowlist.items.first { $0.id == id }! }

    func cleaner(_ fx: Fixture, running: [String] = []) -> Cleaner {
        Cleaner(pathGuard: fx.pathGuard(), running: StaticRunningApps(running),
                remover: FixtureRemover(trash: fx.trash), excludedCacheNames: ["com.flytorakib.macclean"],
                trashFolder: fx.trash)
    }

    @Test func directoryModeRemovesTheFolderPermanently() throws {
        let fx = try Fixture()
        try fx.file(".npm/_cacache/content/a", bytes: 50_000)
        try fx.file(".npm/_logs/keep.log")
        let run = cleaner(fx).clean([item("npm-cache")], method: .permanent)
        #expect(!fx.exists(fx.path(".npm/_cacache")))
        #expect(fx.exists(fx.path(".npm/_logs/keep.log")))
        #expect(run.items[0].skipped == nil)
        #expect(run.items[0].bytesRemoved >= 50_000)
    }

    @Test func contentsModeKeepsTheFolderAndLeavesSymlinksAlone() throws {
        let fx = try Fixture()
        try fx.file("Library/Caches/com.a/x")
        try fx.file("Library/Caches/com.b")
        try fx.file("Library/Caches/com.flytorakib.macclean/own")
        let precious = try fx.file("Documents/precious.txt")
        try fx.symlink("Library/Caches/link-to-docs", to: fx.path("Documents"))
        try cleaner(fx).clean([item("library-caches")], method: .permanent)
        #expect(fx.exists(fx.path("Library/Caches")))
        #expect(!fx.exists(fx.path("Library/Caches/com.a")))
        #expect(!fx.exists(fx.path("Library/Caches/com.b")))
        #expect(fx.exists(fx.path("Library/Caches/com.flytorakib.macclean/own")))   // our own cache stays
        #expect(fx.exists(fx.path("Library/Caches/link-to-docs")))                 // symlink untouched
        #expect(fx.exists(precious))                                               // and its target
    }

    @Test func olderThanModeRemovesOnlyOldFiles() throws {
        let fx = try Fixture()
        let old = try fx.file("Library/Logs/app/old.log", ageDays: 45)
        let fresh = try fx.file("Library/Logs/app/new.log", ageDays: 2)
        let edge = try fx.file("Library/Logs/edge.log", ageDays: 29)
        try cleaner(fx).clean([item("old-logs")], method: .permanent)
        #expect(!fx.exists(old))
        #expect(fx.exists(fresh))
        #expect(fx.exists(edge))
        #expect(fx.exists(fx.path("Library/Logs/app")))
    }

    @Test func skipsItemsWhoseAppIsRunning() throws {
        let fx = try Fixture()
        let f = try fx.file("Library/Developer/Xcode/DerivedData/Build/x")
        let run = cleaner(fx, running: ["/Applications/Xcode.app/Contents/MacOS/Xcode"])
            .clean([item("xcode-derived-data")], method: .permanent)
        #expect(fx.exists(f))
        #expect(run.items[0].skipped == "Xcode is running")
    }

    @Test func refusesASymlinkedItemRootAndKeepsItsTarget() throws {
        let fx = try Fixture()
        let precious = try fx.file("Documents/work/file.txt")
        try fx.mkdir(".yarn/berry")
        try fx.symlink(".yarn/berry/cache", to: fx.path("Documents/work"))
        let run = cleaner(fx).clean([item("yarn-cache")], method: .permanent)
        #expect(fx.exists(precious))
        #expect(fx.exists(fx.path(".yarn/berry/cache")))
        #expect(run.items[0].skipped?.contains("symlink") == true)
    }

    @Test func refusesItemsThatAreNotOnTheAllowlist() throws {
        let fx = try Fixture()
        let f = try fx.file("Projects/app/file")
        let fake = SafeItem(id: "x", label: "x", relativePath: "Projects", mode: .directory, owner: nil, note: "n", symbol: "x")
        let run = cleaner(fx).clean([fake], method: .permanent)
        #expect(fx.exists(f))
        #expect(run.items[0].skipped == "not on the allowlist")
    }

    @Test func userProtectedFolderInsideAnItemBlocksTheItem() throws {
        let fx = try Fixture()
        let keep = try fx.file("Library/Caches/keep-me/data")
        let c = Cleaner(pathGuard: fx.pathGuard(extra: [fx.path("Library/Caches/keep-me")]),
                        running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash), trashFolder: fx.trash)
        let run = c.clean([item("library-caches")], method: .permanent)
        #expect(fx.exists(keep))
        #expect(run.items[0].skipped?.contains("contains protected") == true)
    }

    @Test func trashThenRestorePutsItemsBack() throws {
        let fx = try Fixture()
        let a = try fx.file(".gradle/caches/modules/a.jar")
        let props = try fx.file(".gradle/gradle.properties")
        let c = cleaner(fx)
        let run = c.clean([item("gradle-caches")], method: .trash)
        #expect(!fx.exists(a))
        #expect(fx.exists(props))
        #expect(run.items[0].entries.first?.trashed?.hasPrefix(fx.trash) == true)

        let r = c.restore(run)
        #expect(r.restored == 1)
        #expect(fx.exists(a))
    }

    @Test func restoreNeverOverwritesAFolderTheAppRebuilt() throws {
        let fx = try Fixture()
        try fx.file(".m2/repository/old.jar")
        let c = cleaner(fx)
        let run = c.clean([item("maven-repository")], method: .trash)
        let rebuilt = try fx.file(".m2/repository/new.jar")
        let r = c.restore(run)
        #expect(r.alreadyExists == 1 && r.restored == 0)
        #expect(fx.exists(rebuilt))
        #expect(!fx.exists(fx.path(".m2/repository/old.jar")))
    }

    @Test func restoreOnlyMovesThingsFromTheTrash() throws {
        let fx = try Fixture()
        let elsewhere = try fx.file("Projects/thing")
        let fake = CleanRun(id: UUID(), date: Date(), method: .trash, items: [
            .init(itemID: "x", label: "x", path: "", bytesRemoved: 0,
                  entries: [.init(original: fx.path("Library/Caches/thing"), trashed: elsewhere)],
                  skipped: nil, failures: [])
        ], freeBefore: 0, freeAfter: 0)
        let r = cleaner(fx).restore(fake)
        #expect(r.restored == 0 && r.missing == 1)
        #expect(fx.exists(elsewhere))
    }
}

@Suite struct FileWalkTests {
    @Test func countsHardLinksOnceAndDoesNotFollowSymlinks() throws {
        let fx = try Fixture()
        let a = try fx.file("d/a", bytes: 100_000)
        try FileManager.default.linkItem(atPath: a, toPath: fx.path("d/b"))
        try fx.file("big/elsewhere", bytes: 1_000_000)
        try fx.symlink("d/link", to: fx.path("big"))
        let size = FileWalk.allocatedSize(fx.path("d"))
        #expect(size.complete)
        #expect(size.bytes >= 100_000 && size.bytes < 200_000)
    }

    @Test func scannerReportsSizesBiggestFirst() async throws {
        let fx = try Fixture()
        try fx.file(".npm/_cacache/a", bytes: 3_000_000)
        try fx.file(".m2/repository/a", bytes: 1_000_000)
        let s = Scanner(pathGuard: fx.pathGuard(), running: StaticRunningApps(["cargo build"]))
        let scans = await s.scanSafeItems()
        #expect(scans[0].item.id == "npm-cache")
        #expect(scans[1].item.id == "maven-repository")
        #expect(scans.first { $0.item.id == "cargo-registry-cache" }?.inUse == true)
        #expect(scans.first { $0.item.id == "yarn-cache" }?.exists == false)
    }
}

@Suite struct HistoryTests {
    @Test func roundTrip() throws {
        let fx = try Fixture()
        let store = HistoryStore(directory: URL(fileURLWithPath: fx.root + "/support"))
        #expect(store.load().isEmpty)
        var run = CleanRun(id: UUID(), date: Date(timeIntervalSince1970: 1_700_000_000), method: .trash,
                           items: [.init(itemID: "npm-cache", label: "npm cache", path: "/x", bytesRemoved: 42,
                                         entries: [.init(original: "/x", trashed: "/t/x")], skipped: nil, failures: [])],
                           freeBefore: 1, freeAfter: 2)
        try store.save(run)
        #expect(store.load() == [run])
        run.restoredAt = Date(timeIntervalSince1970: 1_700_000_100)
        try store.save(run)
        #expect(store.load() == [run])
    }
}
