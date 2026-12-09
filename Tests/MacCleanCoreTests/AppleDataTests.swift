import Foundation
import Testing
@testable import MacCleanCore

@Suite struct AppleDataTests {
    func guide(_ kind: AppleDataGuide.Kind, _ fx: Fixture) -> AppleDataGuide {
        AppleData.guides(home: fx.home, systemRoot: fx.root + "/system").first { $0.kind == kind }!
    }

    @Test func everyKindHasOneGuideWithSteps() throws {
        let fx = try Fixture()
        let all = AppleData.guides(home: fx.home)
        #expect(all.map(\.kind) == AppleDataGuide.Kind.allCases)
        #expect(all.allSatisfy { !$0.steps.isEmpty && !$0.about.isEmpty })
        // Only Apple screens: settings panes or apps with Apple bundle IDs.
        for a in all.flatMap(\.actions) {
            switch a {
            case .openApp(let id, _): #expect(id.hasPrefix("com.apple."))
            case .openSettings(let url, _): #expect(url.hasPrefix("x-apple.systempreferences:"))
            case .reveal: break
            }
        }
    }

    @Test func measuresWhatIsThereAndSkipsWhatIsNot() throws {
        let fx = try Fixture()
        try fx.file("Library/Messages/Attachments/a.heic", bytes: 300_000)
        try fx.file("Library/Messages/chat.db", bytes: 100_000)
        let m = AppleData.measure(guide(.messages, fx))
        #expect(m.found && m.complete && m.bytes >= 400_000)

        let none = AppleData.measure(guide(.mail, fx))
        #expect(!none.found && none.bytes == 0)
    }

    @Test func findsEveryPhotosLibraryInPictures() throws {
        let fx = try Fixture()
        try fx.file("Pictures/Photos Library.photoslibrary/database/a", bytes: 200_000)
        try fx.file("Pictures/Old.photoslibrary/originals/b", bytes: 100_000)
        try fx.file("Pictures/holiday.jpg", bytes: 500_000)
        let g = guide(.photos, fx)
        #expect(g.paths.count == 2)
        let m = AppleData.measure(g)
        #expect(m.bytes >= 300_000 && m.bytes < 800_000)
        #expect(m.detail == "2 libraries")
    }

    @Test func countsBackupsAndSimulators() throws {
        let fx = try Fixture()
        try fx.file("Library/Application Support/MobileSync/Backup/00008101-AAA/Manifest.db")
        try fx.file("Library/Application Support/MobileSync/Backup/00008101-BBB/Manifest.db")
        try fx.file("Library/Developer/CoreSimulator/Devices/1111/data/x")
        #expect(AppleData.measure(guide(.deviceBackups, fx)).detail == "2 backups")
        #expect(AppleData.measure(guide(.simulators, fx)).detail == "1 simulator")
    }

    @Test func measuresSharedSoundsUnderTheSystemLibrary() throws {
        let fx = try Fixture()
        let sys = fx.root + "/system/Library/Application Support/GarageBand/Instrument Library"
        try FileManager.default.createDirectory(atPath: sys, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 250_000).write(to: URL(fileURLWithPath: sys + "/piano.caf"))
        let m = AppleData.measure(guide(.soundLibrary, fx))
        #expect(m.found && m.bytes >= 250_000)
    }

    @Test func neverFollowsASymlinkedFolder() throws {
        let fx = try Fixture()
        try fx.file("elsewhere/big.bin", bytes: 400_000)
        try fx.mkdir("Library")
        try fx.symlink("Library/Messages", to: fx.path("elsewhere"))
        let m = AppleData.measure(guide(.messages, fx))
        #expect(!m.found && m.bytes == 0)
    }

    @Test func snapshotsCountAsSpaceMacOSCanFree() throws {
        let fx = try Fixture()
        let g = guide(.localSnapshots, fx)
        let some = AppleData.measure(g, snapshotCount: { 3 }, purgeable: 5_000_000_000)
        #expect(some.found && some.bytes == 5_000_000_000 && some.detail?.hasPrefix("3 snapshots") == true)
        let none = AppleData.measure(g, snapshotCount: { 0 }, purgeable: 5_000_000_000)
        #expect(!none.found && none.bytes == 0)
    }
}
