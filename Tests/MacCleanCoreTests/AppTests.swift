import Foundation
import Testing
@testable import MacCleanCore

func fakeApp(_ path: String, name: String, id: String?, team: String? = nil, apple: Bool = false, appStore: Bool = false) -> InstalledApp {
    InstalledApp(path: path, name: name, bundleID: id, version: nil, bytes: 0, isAppStore: appStore,
                 teamID: team, isAppleSigned: apple, lastUsed: nil)
}

@Suite struct AppInventoryTests {
    @Test func findsAppsInVendorFoldersButNotInsideApps() throws {
        let fx = try Fixture()
        try fx.app("Zoom", bundleID: "us.zoom.xos")
        try fx.app("Editor", bundleID: "com.vendor.editor", in: "Vendor Suite")
        try fx.app("Deep", in: "a/b/c")   // too deep
        let host = try fx.app("Host")
        try FileManager.default.createDirectory(atPath: host + "/Contents/Helpers/Inner.app", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: fx.applications + "/Linked.app", withDestinationPath: host)
        let found = AppInventory.findApps(in: [fx.applications]).map { ($0 as NSString).lastPathComponent }
        #expect(Set(found) == ["Zoom.app", "Editor.app", "Host.app"])
    }

    @Test func describesAnApp() throws {
        let fx = try Fixture()
        let p = try fx.app("Zoom", bytes: 50_000, bundleID: "us.zoom.xos", receipt: true)
        let a = try #require(AppInventory.describe(p))
        #expect(a.name == "Zoom" && a.bundleID == "us.zoom.xos" && a.version == "1.2")
        #expect(a.isAppStore && !a.isAppleSigned && a.teamID == nil)
        #expect(a.bytes >= 50_000)
    }

    @Test func recognisesApplesOwnApps() throws {
        let calc = "/System/Applications/Calculator.app"
        guard FileManager.default.fileExists(atPath: calc) else { return }
        #expect(AppInventory.signature(calc).apple)
    }

    @Test func scanSortsBiggestFirst() async throws {
        let fx = try Fixture()
        try fx.app("Small", bytes: 10_000)
        try fx.app("Big", bytes: 900_000)
        let apps = await AppInventory.scan(roots: [fx.applications])
        #expect(apps.map(\.name) == ["Big", "Small"])
    }
}

@Suite struct AppFootprintTests {
    @Test func findsDataByBundleIDNameAndTeam() throws {
        let fx = try Fixture()
        let app = fakeApp(fx.applications + "/Zoom.app", name: "Zoom Workplace", id: "us.zoom.xos", team: "BJ4HAAB9B3")
        try fx.file("Library/Containers/us.zoom.xos/Data/x", bytes: 300_000)
        try fx.file("Library/Preferences/us.zoom.xos.plist", bytes: 100)
        try fx.file("Library/Saved Application State/us.zoom.xos.savedState/w", bytes: 100)
        try fx.file("Library/LaunchAgents/us.zoom.xos.updater.plist", bytes: 100)
        try fx.file("Library/Application Support/Zoom Workplace/db", bytes: 200_000)
        try fx.file("Library/Group Containers/BJ4HAAB9B3.us.zoom/x", bytes: 100)
        try fx.file("Library/Caches/us.zoom.xos.other/x", bytes: 100)   // not an exact match
        let items = AppFootprint.find(for: app, home: fx.home, installed: [app])
        let byPath = Dictionary(uniqueKeysWithValues: items.map { ($0.path, $0) })
        #expect(byPath[fx.path("Library/Containers/us.zoom.xos")]?.preselected == true)
        #expect(byPath[fx.path("Library/Preferences/us.zoom.xos.plist")]?.match == .bundleID)
        #expect(byPath[fx.path("Library/LaunchAgents/us.zoom.xos.updater.plist")] != nil)
        #expect(byPath[fx.path("Library/Application Support/Zoom Workplace")]?.preselected == false)
        #expect(byPath[fx.path("Library/Group Containers/BJ4HAAB9B3.us.zoom")]?.match == .team)
        #expect(byPath[fx.path("Library/Caches/us.zoom.xos.other")] == nil)
        #expect(items.first?.path == fx.path("Library/Containers/us.zoom.xos"))   // biggest first
    }

    @Test func neverClaimsSharedFolders() throws {
        let fx = try Fixture()
        let chrome = fakeApp("/A/Chrome.app", name: "Google", id: "com.google.Chrome", team: "EQHXZ8M8AV")
        let drive = fakeApp("/A/Drive.app", name: "Drive", id: "com.google.drivefs", team: "EQHXZ8M8AV")
        let c4d1 = fakeApp("/A/C4D 2025/Cinema 4D.app", name: "Cinema 4D", id: "net.maxon.c4d.2025")
        let c4d2 = fakeApp("/A/C4D 2026/Cinema 4D.app", name: "Cinema 4D", id: "net.maxon.c4d.2026")
        try fx.file("Library/Application Support/Google/x")
        try fx.file("Library/Application Support/Cinema 4D/x")
        try fx.file("Library/Group Containers/EQHXZ8M8AV.com.google/x")
        let all = [chrome, drive, c4d1, c4d2]
        #expect(AppFootprint.find(for: chrome, home: fx.home, installed: all).isEmpty)
        #expect(AppFootprint.find(for: c4d1, home: fx.home, installed: all).isEmpty)
    }

    @Test func skipsSymlinksAndUnsafeNames() throws {
        let fx = try Fixture()
        try fx.mkdir("Library/Caches")
        try fx.file("Documents/precious")
        try fx.symlink("Library/Caches/com.evil.app", to: fx.path("Documents"))
        let evil = fakeApp("/A/Evil.app", name: "../../Documents", id: "com.evil.app")
        let items = AppFootprint.find(for: evil, home: fx.home, installed: [evil])
        #expect(items.isEmpty)
        #expect(AppFootprint.find(for: fakeApp("/A/X.app", name: "X", id: "../../Documents"), home: fx.home, installed: []).isEmpty)
    }
}

@Suite struct AppRemovalTests {
    let running = StaticRunningApps([])

    func refusal(_ fx: Fixture, _ app: InstalledApp, running: RunningAppChecking = StaticRunningApps([]),
                 launch: [String] = []) throws -> AppRemoval.Refusal? {
        AppRemoval.refusal(for: app, pathGuard: try fx.appsGuard(), running: running, launchFolders: launch)
    }

    @Test func anOrdinaryAppCanBeRemoved() throws {
        let fx = try Fixture()
        let p = try fx.app("Zoom", bundleID: "us.zoom.xos")
        #expect(try refusal(fx, fakeApp(p, name: "Zoom", id: "us.zoom.xos")) == nil)
    }

    @Test func appsInTheHomeApplicationsFolderAreNotSystemApps() throws {
        let fx = try Fixture()
        let dir = try fx.mkdir("Applications/Chrome Apps.localized/Site.app")
        #expect(try refusal(fx, fakeApp(dir, name: "Site", id: "com.google.Chrome.app.abc")) == nil)
    }

    @Test func refusesApplesAppsAndMacCleanItself() throws {
        let fx = try Fixture()
        let p = try fx.app("Pages")
        #expect(try refusal(fx, fakeApp(p, name: "Pages", id: "com.apple.iWork.Pages", apple: true)) == .partOfMacOS)
        let me = try fx.app("MacClean")
        #expect(try refusal(fx, fakeApp(me, name: "MacClean", id: AppInfo.bundleIdentifier)) == .isMacClean)
    }

    @Test func refusesWhileRunning() throws {
        let fx = try Fixture()
        let p = try fx.app("Zoom")
        let r = try refusal(fx, fakeApp(p, name: "Zoom", id: "us.zoom.xos"), running: StaticRunningApps([p + "/Contents/MacOS/Zoom"]))
        #expect(r == .running)
        // Another app whose path only starts the same way doesn't count.
        let r2 = try refusal(fx, fakeApp(p, name: "Zoom", id: "us.zoom.xos"), running: StaticRunningApps([fx.applications + "/Zoom.app2/x"]))
        #expect(r2 == nil)
    }

    @Test func pointsToTheVendorsUninstaller() throws {
        let fx = try Fixture()
        let p = try fx.app("After Effects", in: "Adobe After Effects 2026")
        try Data([1]).write(to: URL(fileURLWithPath: fx.applications + "/Adobe After Effects 2026/Uninstall Adobe After Effects 2026"))
        #expect(try refusal(fx, fakeApp(p, name: "After Effects", id: "com.adobe.ae")) == .hasOwnUninstaller("Uninstall Adobe After Effects 2026"))
    }

    @Test func refusesAppsWithSystemHelpers() throws {
        let fx = try Fixture()
        let a = try fx.app("Helper", bundleID: "com.x.helper")
        try fx.mkdir("../Applications/Helper.app/Contents/Library/LaunchServices")
        try Data([1]).write(to: URL(fileURLWithPath: a + "/Contents/Library/LaunchServices/com.x.helper.tool"))
        if case .hasSystemHelpers = try refusal(fx, fakeApp(a, name: "Helper", id: "com.x.helper")) {} else {
            Issue.record("helper inside the bundle")
        }

        let daemons = fx.root + "/LaunchDaemons"
        try FileManager.default.createDirectory(atPath: daemons, withIntermediateDirectories: true)
        let d = try fx.app("Docker", bundleID: "com.docker.docker")
        (["Label": "com.docker.socket", "Program": "/Library/PrivilegedHelperTools/com.docker.socket",
          "AssociatedBundleIdentifiers": ["com.docker.docker"]] as NSDictionary).write(toFile: daemons + "/com.docker.socket.plist", atomically: true)
        #expect(try refusal(fx, fakeApp(d, name: "Docker", id: "com.docker.docker"), launch: [daemons])
                == .hasSystemHelpers(daemons + "/com.docker.socket.plist"))

        let z = try fx.app("Zoom", bundleID: "us.zoom.xos")
        (["Label": "something.else", "ProgramArguments": [z + "/Contents/MacOS/daemon"]] as NSDictionary)
            .write(toFile: daemons + "/other.plist", atomically: true)
        #expect(try refusal(fx, fakeApp(z, name: "Zoom", id: "us.zoom.xos"), launch: [daemons]) == .hasSystemHelpers(daemons + "/other.plist"))
    }

    @Test func refusesAppsItCannotMove() throws {
        let fx = try Fixture()
        let p = try fx.app("Locked")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: p)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p) }
        #expect(try refusal(fx, fakeApp(p, name: "Locked", id: "com.x.locked", appStore: true)) == .needsAdmin(appStore: true))
    }

    @Test func refusesAppsOutsideTheApplicationsFolders() throws {
        let fx = try Fixture()
        let p = fx.root + "/Elsewhere/X.app"
        try FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true)
        #expect(try refusal(fx, fakeApp(p, name: "X", id: "com.x")) == .outsideApplications)
    }

    @Test func uninstallMovesAppAndDataToTheTrashAndPutBackRestoresThem() throws {
        let fx = try Fixture()
        let g = try fx.appsGuard()
        let p = try fx.app("Zoom", bundleID: "us.zoom.xos")
        let app = fakeApp(p, name: "Zoom", id: "us.zoom.xos")
        try fx.file("Library/Containers/us.zoom.xos/Data/x", bytes: 200_000)
        try fx.file("Library/Application Support/Zoom/maybe")
        let data = AppFootprint.find(for: app, home: fx.home, installed: [app])
        let picked = [p] + data.filter(\.preselected).map(\.path)
        let targets = picked.map { TrashTarget.scanned($0, label: "Zoom", source: .app, owner: app.owner)! }
        let run = TrashAction(pathGuard: g, running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash)).run(targets)
        #expect(run.items.allSatisfy { $0.skipped == nil && $0.failures.isEmpty })
        #expect(!fx.exists(p) && !fx.exists(fx.path("Library/Containers/us.zoom.xos")))
        #expect(fx.exists(fx.path("Library/Application Support/Zoom/maybe")))   // name match not ticked
        let r = Cleaner(pathGuard: g, running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash), trashFolder: fx.trash).restore(run)
        #expect(r.restored == 2 && fx.exists(p + "/Contents/MacOS/Zoom"))
    }
}

@Suite struct AppLeftoverTests {
    @Test func findsDataOfAppsThatAreGone() throws {
        let fx = try Fixture()
        try fx.file("Library/Containers/com.gone.App/Data/x", bytes: 300_000)
        try fx.file("Library/Application Scripts/MXGXAP432T.com.gone.App/s")
        try fx.file("Library/Preferences/com.gone.App.plist")
        try fx.file("Library/Preferences/com.other.Gone.plist")
        // Not leftovers:
        try fx.file("Library/Containers/us.zoom.xos/x")                 // installed
        try fx.file("Library/Containers/us.zoom.xos.helper/x")          // installed app's helper
        try fx.file("Library/Preferences/us.zoom.updater.plist")        // same vendor as an installed app
        try fx.file("Library/Containers/com.apple.mail/x")
        try fx.file("Library/Preferences/systemgroup.com.apple.x.plist")
        try fx.file("Library/Containers/com.known.Elsewhere/x")         // macOS knows the app
        try fx.file("Library/Containers/NotABundleID/x")
        try fx.file("Library/Caches/com.gone.App/x")                    // caches are the cleaner's job
        let groups = AppLeftovers.find(home: fx.home, installedIDs: ["us.zoom.xos"], knownToSystem: { $0 == "com.known.Elsewhere" })
        #expect(groups.map(\.bundleID) == ["com.gone.App", "com.other.Gone"])
        #expect(groups[0].items.count == 3)
        #expect(groups[0].items.allSatisfy { $0.path.contains("com.gone.App") })
        #expect(!groups[0].items.contains { $0.path.contains("/Caches/") })
    }

    @Test func bundleIDShapes() {
        #expect(AppLeftovers.looksLikeBundleID("com.example.App"))
        #expect(!AppLeftovers.looksLikeBundleID("example.App"))
        #expect(!AppLeftovers.looksLikeBundleID("com..App"))
        #expect(!AppLeftovers.looksLikeBundleID("com.ex ample.App"))
        #expect(AppLeftovers.withoutTeamPrefix("UBF8T346G9.com.microsoft.teams") == "com.microsoft.teams")
        #expect(AppLeftovers.withoutTeamPrefix("com.microsoft.teams") == "com.microsoft.teams")
    }
}
