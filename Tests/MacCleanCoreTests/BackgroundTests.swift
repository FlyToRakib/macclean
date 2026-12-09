import Foundation
import Testing
@testable import MacCleanCore

@Suite struct LowSpaceMonitorTests {
    let gb: Int64 = 1_000_000_000

    @Test func alertsOnceThenWaitsForSpaceToRecover() {
        var m = LowSpaceMonitor(threshold: 10 * gb, rearmMargin: 2 * gb)
        // 30: fine. 9: crossed, alert. 8: still low, quiet. 11: above but inside the margin, quiet.
        // 9: dipped again without recovering, no nagging. 12: recovered past the margin, re-armed.
        // 9: a new drop alerts again.
        let alerts = [30, 9, 8, 11, 9, 12, 9].map { m.check(available: Int64($0) * gb) }
        #expect(alerts == [false, true, false, false, false, false, true])
    }

    @Test func countsSpaceMacOSCanFree() {
        let d = DiskSpace(total: 500 * gb, available: 8 * gb, importantAvailable: 15 * gb)
        #expect(LowSpaceMonitor.available(d) == 15 * gb)
        #expect(LowSpaceMonitor.available(DiskSpace(total: 500 * gb, available: 8 * gb)) == 8 * gb)
    }
}

@Suite struct AutoCleanTests {
    @Test func dueAfterTheInterval() {
        let now = Date()
        #expect(AutoClean.isDue(lastRun: nil, interval: .weekly, now: now))
        #expect(!AutoClean.isDue(lastRun: now.addingTimeInterval(-6 * 86_400), interval: .weekly, now: now))
        #expect(AutoClean.isDue(lastRun: now.addingTimeInterval(-7 * 86_400), interval: .weekly, now: now))
        #expect(!AutoClean.isDue(lastRun: now.addingTimeInterval(-20 * 86_400), interval: .monthly, now: now))
    }

    @Test func onlyCheapCachesAndAllOnTheAllowlist() {
        let ids = Set(Allowlist.items.map(\.id))
        #expect(AutoClean.itemIDs.isSubset(of: ids))
        for risky in ["library-caches", "claude-vm-bundles", "maven-repository", "gradle-caches", "pnpm-store", "adobe-media-cache-files"] {
            #expect(!AutoClean.itemIDs.contains(risky))
        }
    }

    @Test func picksCleanableItemsOnly() throws {
        let fx = try Fixture()
        try fx.file(".npm/_cacache/a", bytes: 2_000_000)
        try fx.file("Library/Caches/com.example/a", bytes: 2_000_000)
        try fx.file("Library/Developer/Xcode/DerivedData/x/a", bytes: 2_000)   // too small
        func scan(_ id: String, inUse: Bool = false) -> ItemScan {
            let item = Allowlist.items.first { $0.id == id }!
            let p = fx.home + "/" + item.relativePath
            return ItemScan(item: item, path: p, exists: fx.exists(p), size: FileWalk.allocatedSize(p), inUse: inUse, refusal: nil)
        }
        let picked = AutoClean.items(from: [scan("npm-cache"), scan("library-caches"), scan("xcode-derived-data"), scan("yarn-cache")])
        #expect(picked.map(\.id) == ["npm-cache"])
        #expect(AutoClean.items(from: [scan("npm-cache", inUse: true)]).isEmpty)
    }
}
