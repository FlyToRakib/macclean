import Foundation
import Testing
@testable import MacCleanCore

@Suite struct TargetGuardTests {
    @Test func allowsAPickedFileOrFolderInsideHome() throws {
        let fx = try Fixture()
        let f = try fx.file("Projects/movie.mov")
        let g = fx.pathGuard()
        #expect(try g.checkTarget(f) == f)
        #expect(try g.checkTarget(fx.path("Projects")) == fx.path("Projects"))
    }

    @Test func refusesWhatTheCleanerRefuses() throws {
        let fx = try Fixture()
        let doc = try fx.file("Documents/a.pdf")
        try fx.mkdir("real")
        try fx.file("real/x")
        try fx.symlink("link", to: fx.path("real"))
        try fx.mkdir("Library/Caches")
        let g = fx.pathGuard()
        #expect(throws: PathGuard.Refusal.isHome) { try g.checkTarget(fx.home) }
        #expect(throws: PathGuard.Refusal.notAbsolute) { try g.checkTarget("Projects/x") }
        #expect(throws: PathGuard.Refusal.dotComponents) { try g.checkTarget(fx.path("real/../Documents")) }
        #expect(throws: PathGuard.Refusal.outsideHome) { try g.checkTarget("/Applications/Safari.app") }
        #expect(throws: PathGuard.Refusal.insideProtected(fx.path("Documents"))) { try g.checkTarget(doc) }
        #expect(throws: PathGuard.Refusal.symlink(fx.path("link"))) { try g.checkTarget(fx.path("link/x")) }
        do {
            try g.checkTarget(fx.path("Library"))
            Issue.record("~/Library contains protected folders and must be refused")
        } catch PathGuard.Refusal.containsProtected {
        } catch {
            Issue.record("unexpected refusal: \(error)")
        }
    }

    @Test func systemFoldersNeverBecomeRoots() throws {
        let fx = try Fixture()
        let g = PathGuard(home: URL(fileURLWithPath: fx.home), protectedPaths: [],
                          extraRoots: ["/", "/System", "/Library", "/usr/local", "/private/var", "/Users", fx.home, "/Applications"])
        #expect(g.extraRoots == ["/Applications"])
        #expect(PathGuard.isSystemPath("/System/Applications/Safari.app"))
        #expect(PathGuard.isSystemPath("/library/caches"))
        #expect(!PathGuard.isSystemPath("/Applications/Zoom.app"))
    }

    @Test func extraRootsAreForPickedItemsOnly() throws {
        let fx = try Fixture()
        let g = try fx.appsGuard()
        let app = try fx.app("Zoom")
        #expect(try g.checkTarget(app) == app)
        #expect(throws: PathGuard.Refusal.isAllowedRoot(fx.applications)) { try g.checkTarget(fx.applications) }
        #expect(throws: PathGuard.Refusal.outsideAllowedRoots) { try g.checkTarget(fx.root + "/Trash") }
        // The allowlist cleaner stays home-only even with extra roots.
        #expect(throws: PathGuard.Refusal.outsideHome) { try g.checkFolder(app) }
    }

    @Test func symlinkInsideAnExtraRootIsRefused() throws {
        let fx = try Fixture()
        let g = try fx.appsGuard()
        try FileManager.default.createSymbolicLink(atPath: fx.applications + "/Fake.app", withDestinationPath: fx.path(""))
        #expect(throws: PathGuard.Refusal.symlink(fx.applications + "/Fake.app")) { try g.checkTarget(fx.applications + "/Fake.app") }
    }
}

@Suite struct TrashActionTests {
    func action(_ fx: Fixture, guard g: PathGuard? = nil, running: [String] = []) -> TrashAction {
        TrashAction(pathGuard: g ?? fx.pathGuard(), running: StaticRunningApps(running), remover: FixtureRemover(trash: fx.trash))
    }

    func target(_ p: String, _ source: ItemSource = .largeFile, owner: OwnerApps? = nil) -> TrashTarget {
        TrashTarget.scanned(p, label: (p as NSString).lastPathComponent, source: source, owner: owner)!
    }

    @Test func movesPickedItemsToTheTrashAndLogsThem() throws {
        let fx = try Fixture()
        let f = try fx.file("Projects/big.mov", bytes: 300_000)
        let d = try fx.mkdir("Projects/old")
        try fx.file("Projects/old/a", bytes: 50_000)
        let run = action(fx).run([target(f), target(d, .leftover)])
        #expect(run.method == .trash)
        #expect(!fx.exists(f) && !fx.exists(d))
        #expect(run.items.map(\.source) == [.largeFile, .leftover])
        #expect(run.items.allSatisfy { $0.skipped == nil && $0.entries.first?.trashed?.hasPrefix(fx.trash) == true })
        #expect(run.items[0].bytesRemoved >= 300_000)
    }

    @Test func refusesAFileChangedOrReplacedSinceTheScan() throws {
        let fx = try Fixture()
        let changed = try fx.file("Projects/a.bin", bytes: 10_000)
        let replaced = try fx.file("Projects/b.bin", bytes: 10_000)
        let t1 = target(changed), t2 = target(replaced)
        try Data(repeating: 9, count: 20_000).write(to: URL(fileURLWithPath: changed))
        try FileManager.default.removeItem(atPath: replaced)
        try fx.file("Projects/b.bin", bytes: 10_000)
        let run = action(fx).run([t1, t2])
        #expect(run.items.allSatisfy { $0.skipped == "\(PathGuard.Refusal.changedSinceScan)" })
        #expect(fx.exists(changed) && fx.exists(replaced))
    }

    @Test func refusesAFolderSwappedForASymlink() throws {
        let fx = try Fixture()
        let d = try fx.mkdir("Projects/cache")
        let t = target(d)
        try FileManager.default.removeItem(atPath: d)
        try fx.symlink("Projects/cache", to: fx.path("Documents"))
        let precious = try fx.file("Documents/precious.txt")
        let run = action(fx).run([t])
        #expect(run.items[0].skipped?.contains("symlink") == true)
        #expect(fx.exists(precious) && fx.exists(fx.path("Projects/cache")))
    }

    @Test func refusesProtectedFoldersEvenWhenPicked() throws {
        let fx = try Fixture()
        let doc = try fx.file("Downloads/setup.dmg")
        let mine = try fx.file("Work/keep.mov")
        let run = action(fx, guard: fx.pathGuard(extra: [fx.path("Work")])).run([target(doc), target(mine)])
        #expect(run.items.allSatisfy { $0.skipped?.contains("protected") == true })
        #expect(fx.exists(doc) && fx.exists(mine))
    }

    @Test func skipsWhileTheOwnerRuns() throws {
        let fx = try Fixture()
        let app = try fx.app("Zoom")
        let owner = OwnerApps("Zoom", ["/Applications/Zoom\\.app|" + NSRegularExpression.escapedPattern(for: app)])
        let run = action(fx, guard: try fx.appsGuard(), running: [app]).run([target(app, .app, owner: owner)])
        #expect(run.items[0].skipped == "Zoom is running")
        #expect(fx.exists(app))
    }

    @Test func neverTakesAllowlistItems() throws {
        let fx = try Fixture()
        let d = try fx.mkdir(".npm/_cacache")
        let run = action(fx).run([target(d, .allowlist)])
        #expect(run.items[0].skipped != nil)
        #expect(fx.exists(d))
    }

    @Test func skipsDuplicatesAndItemsInsideAnotherPickedItem() throws {
        let fx = try Fixture()
        let d = try fx.mkdir("Projects/old")
        let inner = try fx.file("Projects/old/inner.bin")
        let run = action(fx).run([target(inner), target(d), target(d)])
        #expect(!fx.exists(d))
        #expect(run.items.map(\.itemID) == [inner, d, d])   // reported in the order picked
        #expect(run.items[0].skipped?.hasPrefix("inside") == true)
        #expect(run.items[1].skipped == nil)
        #expect(run.items[2].skipped == "listed twice")
    }

    @Test func appsGoToTheTrashAndComeBack() throws {
        let fx = try Fixture()
        let g = try fx.appsGuard()
        let app = try fx.app("Zoom")
        let support = try fx.file("Library/Application Support/us.zoom.xos/data")
        let supportDir = (support as NSString).deletingLastPathComponent
        let run = action(fx, guard: g).run([target(app, .app), target(supportDir, .app)])
        #expect(!fx.exists(app) && !fx.exists(supportDir))

        let cleaner = Cleaner(pathGuard: g, running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash), trashFolder: fx.trash)
        let r = cleaner.restore(run)
        #expect(r.restored == 2)
        #expect(fx.exists(app + "/Contents/MacOS/Zoom") && fx.exists(support))
    }

    @Test func restoreRefusesAppsWhenTheGuardLacksTheirRoot() throws {
        let fx = try Fixture()
        let app = try fx.app("Zoom")
        let run = action(fx, guard: try fx.appsGuard()).run([target(app, .app)])
        let homeOnly = Cleaner(pathGuard: fx.pathGuard(), running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash), trashFolder: fx.trash)
        let r = homeOnly.restore(run)
        #expect(r.restored == 0 && r.failures.count == 1)
        #expect(!fx.exists(app))
    }
}

@Suite struct HistorySourceTests {
    @Test func oldLogsWithoutSourceStillLoad() throws {
        let fx = try Fixture()
        let dir = fx.root + "/support"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let old = """
        [{"date":"2026-11-01T10:00:00Z","freeAfter":2,"freeBefore":1,"id":"9C1E9B40-3C3B-4E43-8B0B-2C1A0F4C9A11",
          "items":[{"bytesRemoved":42,"entries":[{"original":"/x","trashed":"/t/x"}],"failures":[],
                    "itemID":"npm-cache","label":"npm cache","path":"/x"}],"method":"trash"}]
        """
        try old.write(toFile: dir + "/history.json", atomically: true, encoding: .utf8)
        let runs = HistoryStore(directory: URL(fileURLWithPath: dir)).load()
        #expect(runs.count == 1)
        #expect(runs[0].items[0].source == nil)
        #expect(runs[0].items[0].bytesRemoved == 42)
    }

    @Test func sourceIsSaved() throws {
        let fx = try Fixture()
        let store = HistoryStore(directory: URL(fileURLWithPath: fx.root + "/support"))
        let run = CleanRun(id: UUID(), date: Date(timeIntervalSince1970: 1_700_000_000), method: .trash,
                           items: [.init(itemID: "/a", label: "a", path: "/a", bytesRemoved: 1, entries: [],
                                         skipped: nil, failures: [], source: .duplicate)],
                           freeBefore: 0, freeAfter: 0)
        try store.save(run)
        #expect(store.load().first?.items.first?.source == .duplicate)
    }

    @Test func cleanerMarksItsItemsAsAllowlist() throws {
        let fx = try Fixture()
        try fx.file(".npm/_cacache/a")
        let c = Cleaner(pathGuard: fx.pathGuard(), running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash), trashFolder: fx.trash)
        let run = c.clean([Allowlist.items.first { $0.id == "npm-cache" }!], method: .trash)
        #expect(run.items[0].source == .allowlist)
    }
}
