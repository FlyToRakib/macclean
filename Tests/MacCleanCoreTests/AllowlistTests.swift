import Foundation
import Testing
@testable import MacCleanCore

@Suite struct AllowlistTests {
    @Test func idsAreUnique() {
        let ids = Allowlist.items.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func pathsAreFixedRelativePaths() {
        for item in Allowlist.items {
            #expect(!item.relativePath.isEmpty)
            #expect(!item.relativePath.hasPrefix("/"), "\(item.id)")
            #expect(!item.relativePath.hasPrefix("~"), "\(item.id)")
            #expect(!item.relativePath.contains(".."), "\(item.id)")
            #expect(!item.relativePath.hasSuffix("/"), "\(item.id)")
            #expect(!item.relativePath.contains("//"), "\(item.id)")
            #expect(!item.note.isEmpty)
        }
    }

    @Test func neverTargetsBroadFolders() {
        let forbidden: Set<String> = ["", "Library", "Library/Application Support", "Library/Containers",
                                      "Library/Developer", ".gradle", ".cargo", ".m2", ".npm", ".cache",
                                      "Library/Application Support/Claude", "Library/Application Support/Claude-3p",
                                      "Library/Application Support/Adobe", "Downloads", ".Trash"]
        for item in Allowlist.items {
            #expect(!forbidden.contains(item.relativePath), "\(item.id) targets \(item.relativePath)")
        }
    }

    @Test func gradleOnlyCachesAndWrapperDownloads() {
        let gradle = Allowlist.items.filter { $0.relativePath.hasPrefix(".gradle") }.map(\.relativePath).sorted()
        #expect(gradle == [".gradle/caches", ".gradle/wrapper/dists"])
    }

    @Test func claudeOnlyVMBundles() {
        let claude = Allowlist.items.filter { $0.relativePath.contains("/Claude") }
        #expect(claude.count == 2)
        for c in claude { #expect(c.relativePath.hasSuffix("/vm_bundles")) }
    }

    @Test func everyItemPassesThePathGuardAndAvoidsProtectedFolders() throws {
        let fx = try Fixture()
        for d in PathGuard.defaultProtectedRelative { try fx.mkdir(d) }
        for item in Allowlist.items { try fx.mkdir(item.relativePath) }
        let g = fx.pathGuard()
        for item in Allowlist.items {
            #expect(throws: Never.self, "\(item.id)") { try g.checkFolder(item.path(home: g.home)) }
        }
    }

    @Test func adobeInUseMeansEditingAppsOnly() {
        let owner = Allowlist.adobeEditingApps
        #expect(RunningApps.matches(owner, in: ["/Applications/Adobe Premiere Pro 2025/Adobe Premiere Pro 2025.app/Contents/MacOS/Adobe Premiere Pro 2025"]))
        #expect(RunningApps.matches(owner, in: ["/Applications/Adobe Photoshop 2025/Adobe Photoshop 2025.app"]))
        #expect(RunningApps.matches(owner, in: ["/Applications/Adobe After Effects 2025/Adobe After Effects 2025.app"]))
        // Creative Cloud's background services are always running and don't count.
        #expect(!RunningApps.matches(owner, in: [
            "/Applications/Utilities/Adobe Creative Cloud/ACC/Creative Cloud.app/Contents/MacOS/Creative Cloud",
            "/Library/Application Support/Adobe/Adobe Desktop Common/ADS/Adobe Desktop Service.app/Contents/MacOS/Adobe Desktop Service",
            "/Library/Application Support/Adobe/Adobe Desktop Common/IPCBox/AdobeIPCBroker.app/Contents/MacOS/AdobeIPCBroker",
            "/Applications/Adobe Creative Cloud/Adobe Creative Cloud",
        ]))
    }

    @Test func toolOwners() {
        #expect(RunningApps.matches(Allowlist.gradle, in: ["/usr/bin/java -Xmx2g org.gradle.launcher.daemon.bootstrap.GradleDaemon 8.5"]))
        #expect(RunningApps.matches(Allowlist.xcode, in: ["/Applications/Xcode.app/Contents/MacOS/Xcode"]))
        #expect(RunningApps.matches(Allowlist.simulator, in: ["/Applications/Xcode.app/Contents/Developer/Applications/Simulator.app"]))
        #expect(!RunningApps.matches(Allowlist.gradle, in: ["/bin/zsh -l"]))
    }

    @Test func liveProcessListIsReadable() {
        // We can always see at least our own shell or launchd children.
        #expect(!RunningApps.commandLines().isEmpty)
    }
}
