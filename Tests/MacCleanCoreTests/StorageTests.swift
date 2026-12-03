import CoreGraphics
import Foundation
import Testing
@testable import MacCleanCore

@Suite struct StorageTreeTests {
    func opts(top: Int = 40, min: Int64 = 100_000, depth: Int = 14, pinned: Set<String> = []) -> StorageTreeOptions {
        var o = StorageTreeOptions()
        o.topChildren = top
        o.minBytes = min
        o.maxDepth = depth
        o.pinned = pinned
        return o
    }

    @Test func sizesAddUpAndChildrenAreBiggestFirst() throws {
        let fx = try Fixture()
        try fx.file("a/big.bin", bytes: 2_000_000)
        try fx.file("a/sub/mid.bin", bytes: 1_000_000)
        try fx.file("b/small.bin", bytes: 300_000)
        let root = try #require(StorageTree.build(fx.home, options: opts()))
        #expect(root.children.map(\.name) == ["a", "b"])
        let a = try #require(root.node(at: fx.path("a")))
        #expect(a.children.map(\.name) == ["big.bin", "sub"])
        #expect(a.bytes >= 3_000_000 && a.bytes < 3_200_000)
        #expect(root.children.reduce(0) { $0 + $1.bytes } + root.otherBytes <= root.bytes)
        #expect(root.bytes >= a.bytes + 300_000)
        #expect(root.itemCount == 6)   // a, a/big.bin, a/sub, a/sub/mid.bin, b, b/small.bin
        #expect(root.complete)
    }

    @Test func smallEntriesAndOverflowAreFoldedIntoOther() throws {
        let fx = try Fixture()
        for i in 0..<5 { try fx.file("d/f\(i).bin", bytes: 200_000 + i * 10_000) }
        try fx.file("d/tiny", bytes: 1_000)
        let root = try #require(StorageTree.build(fx.home, options: opts(top: 3)))
        let d = try #require(root.node(at: fx.path("d")))
        #expect(d.children.map(\.name) == ["f4.bin", "f3.bin", "f2.bin"])
        #expect(d.otherCount == 3)   // f1, f0 and tiny
        let listed = d.children.reduce(0) { $0 + $1.bytes }
        #expect(listed + d.otherBytes <= d.bytes)
        #expect(d.otherBytes >= 400_000)
    }

    @Test func pinnedPathsAreKeptHoweverSmall() throws {
        let fx = try Fixture()
        try fx.file("Library/Mail/x", bytes: 1_000)
        try fx.file("Library/Big/x", bytes: 500_000)
        let root = try #require(StorageTree.build(fx.home, options: opts(top: 1, pinned: [fx.path("Library/Mail").lowercased()])))
        let lib = try #require(root.node(at: fx.path("Library")))
        #expect(Set(lib.children.map(\.name)) == ["Big", "Mail"])
    }

    @Test func packagesAreOneItemAndHardLinksCountOnce() throws {
        let fx = try Fixture()
        try fx.file("Pictures/Photos Library.photoslibrary/originals/a.heic", bytes: 600_000)
        let a = try fx.file("links/a", bytes: 400_000)
        try FileManager.default.linkItem(atPath: a, toPath: fx.path("links/b"))
        let root = try #require(StorageTree.build(fx.home, options: opts()))
        let lib = try #require(root.node(at: fx.path("Pictures/Photos Library.photoslibrary")))
        #expect(lib.isPackage && !lib.canOpen && lib.bytes >= 600_000)
        let links = try #require(root.node(at: fx.path("links")))
        #expect(links.bytes < 800_000)
    }

    @Test func symlinksAreNotFollowed() throws {
        let fx = try Fixture()
        try fx.file("elsewhere/huge.bin", bytes: 3_000_000)
        try fx.mkdir("d")
        try fx.symlink("d/link", to: fx.path("elsewhere"))
        let d = try #require(StorageTree.build(fx.path("d"), options: opts()))
        #expect(d.bytes < 100_000)
    }

    @Test func deepFoldersAreMeasuredButNotListed() throws {
        let fx = try Fixture()
        try fx.file("1/2/3/4/deep.bin", bytes: 500_000)
        let root = try #require(StorageTree.build(fx.home, options: opts(depth: 2)))
        let two = try #require(root.node(at: fx.path("1/2")))
        #expect(two.children.isEmpty && two.bytes >= 500_000)
        #expect(root.node(at: fx.path("1/2/3")) == nil)
    }

    @Test func missingRootGivesNil() {
        #expect(StorageTree.build("/nonexistent-\(UUID().uuidString)") == nil)
    }

    @Test func scannerSplitsWorkAndMatchesASingleWalk() async throws {
        let fx = try Fixture()
        for d in ["a", "b", "c", "d", "e"] { try fx.file("\(d)/x.bin", bytes: 250_000) }
        try fx.file("top.bin", bytes: 150_000)
        try fx.app("Zoom", bytes: 300_000)
        var o = opts()
        o.minBytes = 100_000
        let map = try #require(await StorageScanner(roots: [fx.home, fx.applications], options: o, concurrency: 2).scan())
        let single = try #require(StorageTree.build(fx.home, options: o))
        #expect(map.roots.count == 2)
        #expect(map.roots[0].bytes == single.bytes)
        #expect(map.roots[0].itemCount == single.itemCount)
        #expect(Set(map.roots[0].children.map(\.name)) == Set(single.children.map(\.name)))
        #expect(map.node(at: fx.applications + "/Zoom.app")?.isPackage == true)
    }

    @Test func scannerSkipsMissingRoots() async throws {
        let fx = try Fixture()
        try fx.file("a/x.bin", bytes: 200_000)
        let map = try #require(await StorageScanner(roots: [fx.home, fx.root + "/nope"]).scan())
        #expect(map.roots.map(\.path) == [fx.home])
    }

    @Test func cancelledScanReturnsNil() async throws {
        let fx = try Fixture()
        for i in 0..<20 { try fx.file("d\(i)/x.bin", bytes: 1_000) }
        let task = Task { await StorageScanner(roots: [fx.home]).scan() }
        task.cancel()
        #expect(await task.value == nil)
    }
}

@Suite struct StorageCategoryTests {
    @Test func rulesNeverOverlap() {
        let home = "/Users/x"
        let paths = StorageCategories.rules.flatMap { r in r.paths.map { StorageCategories.resolve($0, home: home, applications: "/Applications") } }
        for a in paths {
            for b in paths where a != b { #expect(!PathGuard.isInside(a, b), "\(a) is inside \(b)") }
        }
    }

    @Test func categoriesSplitTheScanAndTheRest() async throws {
        let fx = try Fixture()
        try fx.file("Documents/report.pdf", bytes: 2_000_000)
        try fx.file("Downloads/setup.dmg", bytes: 3_000_000)
        try fx.file("Library/Caches/com.a/blob", bytes: 1_000_000)
        try fx.file("Library/Mail/V10/msg", bytes: 1_000)   // tiny, but pinned
        try fx.file("misc/thing.bin", bytes: 500_000)
        try fx.app("Zoom", bytes: 400_000)
        var o = StorageTreeOptions()
        o.minBytes = 100_000
        o.pinned = StorageCategories.pinnedPaths(home: fx.home, applications: fx.applications)
        let scanned = try #require(await StorageScanner(roots: [fx.home, fx.applications], options: o).scan())
        let disk = DiskSpace(total: 100_000_000_000, available: 90_000_000_000)
        let map = StorageMap(date: Date(), roots: scanned.roots, disk: disk)
        let cats = StorageCategories.compute(map, home: fx.home, applications: fx.applications)
        let byID = Dictionary(uniqueKeysWithValues: cats.map { ($0.id, $0) })

        #expect(Array(cats.prefix(3)).map(\.id) == ["downloads", "documents", "caches"])
        #expect(byID["mail"] != nil)
        #expect((byID["apps"]?.bytes ?? 0) >= 400_000)
        #expect(byID["music"] == nil)   // empty categories are left out
        #expect((byID["other-home"]?.bytes ?? 0) >= 500_000)
        #expect(byID["system"]?.bytes == map.notScannedBytes)
        #expect(cats.last?.id == "system")

        // Everything adds up to the used space.
        let sum = cats.reduce(0) { $0 + $1.bytes }
        #expect(sum == disk.used)
    }
}

@Suite struct TreemapTests {
    @Test func areasAreProportionalAndFillTheRect() {
        let rect = CGRect(x: 0, y: 0, width: 600, height: 400)
        let values: [Double] = [6, 6, 4, 3, 2, 2, 1]
        let rects = Treemap.layout(values, in: rect)
        let total = values.reduce(0, +)
        var area: CGFloat = 0
        for (v, r) in zip(values, rects) {
            #expect(abs(Double(r.width * r.height) - v / total * 240_000) < 1)
            #expect(rect.insetBy(dx: -0.01, dy: -0.01).contains(r))
            area += r.width * r.height
        }
        #expect(abs(area - 240_000) < 1)
        for i in rects.indices {
            for j in rects.indices where i < j {
                let o = rects[i].intersection(rects[j])
                #expect(o.isNull || o.width * o.height < 0.01)
            }
        }
    }

    @Test func zeroValuesAndEmptyInput() {
        #expect(Treemap.layout([], in: CGRect(x: 0, y: 0, width: 10, height: 10)).isEmpty)
        let r = Treemap.layout([0, 5, -1], in: CGRect(x: 0, y: 0, width: 10, height: 10))
        #expect(r[0] == .zero && r[2] == .zero)
        #expect(r[1] == CGRect(x: 0, y: 0, width: 10, height: 10))
        #expect(Treemap.layout([1, 2], in: .zero) == [.zero, .zero])
    }

    @Test func shapesStayReasonablySquare() {
        let rects = Treemap.layout(Array(repeating: 1, count: 16), in: CGRect(x: 0, y: 0, width: 400, height: 400))
        for r in rects { #expect(max(r.width / r.height, r.height / r.width) < 2.5) }
    }
}

@Suite struct StorageCacheTests {
    @Test func roundTrip() throws {
        let fx = try Fixture()
        let cache = StorageCache(directory: URL(fileURLWithPath: fx.root + "/cache"))
        #expect(cache.load() == nil)
        let map = StorageMap(date: Date(timeIntervalSince1970: 1_700_000_000),
                             roots: [StorageNode(name: "home", path: "/h", isDirectory: true, bytes: 10,
                                                 children: [StorageNode(name: "a", path: "/h/a", isDirectory: false, bytes: 7)],
                                                 otherBytes: 3, otherCount: 1)],
                             disk: DiskSpace(total: 100, available: 40, importantAvailable: 55))
        try cache.save(map)
        #expect(cache.load() == map)
        #expect(map.notScannedBytes == 50)
        #expect(map.disk?.purgeable == 15)
    }

    @Test func liveVolumeReportsPurgeableAwareSpace() throws {
        let d = try #require(DiskSpace.forVolume(of: NSHomeDirectory()))
        #expect(d.total > 0 && d.available > 0)
        #expect((d.importantAvailable ?? d.available) >= 0)
    }
}
