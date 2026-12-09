import Foundation
import Testing
@testable import MacCleanCore

/// Records commands instead of running them.
final class FakeRunner: CommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var calls: [[String]] = []
    let status: Int32
    let output: String
    init(status: Int32 = 0, output: String = "") { self.status = status; self.output = output }
    func run(_ executable: String, _ arguments: [String]) -> (status: Int32, output: String) {
        lock.lock(); defer { lock.unlock() }
        calls.append([executable] + arguments)
        return (status, output)
    }
}

extension Fixture {
    @discardableResult
    func plist(_ rel: String, _ dict: [String: Any]) throws -> String {
        let p = path(rel)
        try FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: URL(fileURLWithPath: p))
        return p
    }
}

@Suite struct LoginItemsTests {
    func folders(_ fx: Fixture) -> [(String, LaunchJob.Scope)] {
        [(fx.path("Library/LaunchAgents"), .user), (fx.root + "/LaunchAgents", .allUsers), (fx.root + "/LaunchDaemons", .system)]
    }

    func app(_ fx: Fixture, _ name: String, _ id: String) throws -> InstalledApp {
        let p = try fx.app(name, bundleID: id)
        return try #require(AppInventory.describe(p))
    }

    @Test func readsPlistsAndMapsThemToApps() throws {
        let fx = try Fixture()
        let desk = try app(fx, "Desk", "com.example.desk")
        let bin = desk.path + "/Contents/MacOS/Desk"
        try fx.plist("Library/LaunchAgents/Desk.plist", ["Label": "Desk", "ProgramArguments": [bin, "--autostart"], "RunAtLoad": true])
        try fx.plist("Library/LaunchAgents/com.example.desk.helper.plist",
                     ["Label": "com.example.desk.helper", "Program": "/nowhere/helper", "StartInterval": 3600])
        try fx.plist("Library/LaunchAgents/Gone.plist", ["Label": "Gone", "ProgramArguments": [fx.applications + "/Gone.app/Contents/MacOS/Gone"],
                                                        "KeepAlive": ["SuccessfulExit": false]])
        try FileManager.default.createDirectory(atPath: fx.root + "/LaunchDaemons", withIntermediateDirectories: true)
        let daemon = fx.root + "/LaunchDaemons/com.vendor.daemon.plist"
        try PropertyListSerialization.data(fromPropertyList: ["Label": "com.vendor.daemon", "Program": "/bin/sh"], format: .xml, options: 0)
            .write(to: URL(fileURLWithPath: daemon))
        try fx.symlink("Library/LaunchAgents/link.plist", to: daemon)

        let jobs = LoginItems.scan(folders: folders(fx), apps: [desk], loaded: ["Desk": nil, "Gone": 78])
        #expect(jobs.map(\.label) == ["Desk", "com.example.desk.helper", "Gone", "com.vendor.daemon"])   // yours first, no symlink

        let d = jobs[0]
        #expect(d.appName == "Desk" && d.runAtLoad && d.startsByItself && !d.programMissing)
        #expect(d.loaded == true && d.lastExitStatus == nil)

        let helper = jobs[1]
        #expect(helper.appName == "Desk")              // label starts with the bundle ID
        #expect(helper.scheduled && helper.programMissing && helper.loaded == false)

        let gone = jobs[2]
        #expect(gone.appName == nil && gone.programMissing && gone.keepAlive && gone.lastExitStatus == 78)

        #expect(jobs[3].scope == .system && jobs[3].loaded == nil)
    }

    @Test func parsesLaunchctlList() {
        let out = "PID\tStatus\tLabel\n617\t0\tRevoye Desk\n-\t78\tFramioCam\n-\t0\tcom.example.idle\n"
        let loaded = LoginItems.loadedLabels(runner: FakeRunner(output: out))
        #expect(loaded.count == 3)
        #expect(loaded["Revoye Desk"]! == nil)
        #expect(loaded["FramioCam"]! == 78)
        #expect(loaded["com.example.idle"]! == 0)
        #expect(LoginItems.loadedLabels(runner: FakeRunner(status: 1)).isEmpty)
    }

    @Test func turnsOffYourOwnAgentAndLogsIt() throws {
        let fx = try Fixture()
        let p = try fx.plist("Library/LaunchAgents/Old.plist", ["Label": "Old", "Program": "/nowhere/old", "RunAtLoad": true])
        var job = try #require(LoginItems.read(p, scope: .user, apps: []))
        job.loaded = true
        let runner = FakeRunner()
        let action = TrashAction(pathGuard: fx.standardGuard(), running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash))
        let run = LoginItems.turnOff([job], action: action, runner: runner, uid: 501)
        #expect(runner.calls == [["/bin/launchctl", "bootout", "gui/501", p]])
        #expect(!fx.exists(p))
        #expect(run.items.count == 1 && run.items[0].source == .loginItem && run.items[0].skipped == nil)
    }

    @Test func aJobThatIsNotLoadedIsNotBootedOut() throws {
        let fx = try Fixture()
        let p = try fx.plist("Library/LaunchAgents/Idle.plist", ["Label": "Idle", "Program": "/bin/true"])
        var job = try #require(LoginItems.read(p, scope: .user, apps: []))
        job.loaded = false
        let runner = FakeRunner()
        let action = TrashAction(pathGuard: fx.standardGuard(), running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash))
        _ = LoginItems.turnOff([job], action: action, runner: runner)
        #expect(runner.calls.isEmpty && !fx.exists(p))
    }

    @Test func refusesAnythingOutsideYourLaunchAgents() throws {
        let fx = try Fixture()
        let daemonDir = fx.root + "/LaunchDaemons"
        try FileManager.default.createDirectory(atPath: daemonDir, withIntermediateDirectories: true)
        let dp = daemonDir + "/d.plist"
        try PropertyListSerialization.data(fromPropertyList: ["Label": "d", "Program": "/bin/sh"], format: .xml, options: 0)
            .write(to: URL(fileURLWithPath: dp))
        let daemon = try #require(LoginItems.read(dp, scope: .system, apps: []))
        #expect(throws: LoginItems.Refusal.notYours) { try LoginItems.check(daemon, home: fx.home) }

        // Labelled as yours but sitting somewhere else, or one folder down.
        let elsewhere = try fx.plist("Library/Preferences/x.plist", ["Label": "x", "Program": "/bin/sh"])
        let fake = try #require(LoginItems.read(elsewhere, scope: .user, apps: []))
        #expect(throws: LoginItems.Refusal.notInLaunchAgents) { try LoginItems.check(fake, home: fx.home) }
        let nested = try fx.plist("Library/LaunchAgents/sub/y.plist", ["Label": "y", "Program": "/bin/sh"])
        let deep = try #require(LoginItems.read(nested, scope: .user, apps: []))
        #expect(throws: LoginItems.Refusal.notInLaunchAgents) { try LoginItems.check(deep, home: fx.home) }

        // Changed since the scan.
        let p = try fx.plist("Library/LaunchAgents/z.plist", ["Label": "z", "Program": "/bin/sh"])
        let z = try #require(LoginItems.read(p, scope: .user, apps: []))
        try fx.plist("Library/LaunchAgents/z.plist", ["Label": "z", "Program": "/bin/sh", "RunAtLoad": true, "Extra": "changed"])
        #expect(throws: LoginItems.Refusal.changedSinceScan) { try LoginItems.check(z, home: fx.home) }

        // None of these are stopped or moved.
        let runner = FakeRunner()
        let action = TrashAction(pathGuard: fx.standardGuard(), running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash))
        let run = LoginItems.turnOff([daemon, fake, deep, z], action: action, runner: runner)
        #expect(runner.calls.isEmpty)
        #expect(run.items.allSatisfy { $0.skipped != nil })
        #expect(fx.exists(dp) && fx.exists(elsewhere) && fx.exists(nested) && fx.exists(p))
    }

    @Test func aJobMacOSWontStopIsLeftInPlace() throws {
        let fx = try Fixture()
        let p = try fx.plist("Library/LaunchAgents/Stuck.plist", ["Label": "Stuck", "Program": "/bin/sh"])
        var job = try #require(LoginItems.read(p, scope: .user, apps: []))
        job.loaded = true
        let action = TrashAction(pathGuard: fx.standardGuard(), running: StaticRunningApps([]), remover: FixtureRemover(trash: fx.trash))
        let run = LoginItems.turnOff([job], action: action, runner: FakeRunner(status: 5, output: "Input/output error"))
        #expect(fx.exists(p))
        #expect(run.items.first?.skipped == "\(LoginItems.Refusal.stillLoaded("Input/output error"))")
    }
}
