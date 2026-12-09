import Foundation

/// A launch agent or daemon: something macOS starts at login, at startup, or on a schedule.
public struct LaunchJob: Identifiable, Sendable, Hashable {
    public enum Scope: String, Sendable, Hashable, CaseIterable {
        /// `~/Library/LaunchAgents`: yours. MacClean can turn these off.
        case user
        /// `/Library/LaunchAgents`: runs for every user. Needs an administrator to change.
        case allUsers
        /// `/Library/LaunchDaemons`: runs as root at startup. Needs an administrator to change.
        case system
    }

    public var id: String { plistPath }
    public let plistPath: String
    public let label: String
    public let scope: Scope
    /// The program it starts (`Program`, or the first of `ProgramArguments`).
    public let program: String?
    public let runAtLoad: Bool
    public let keepAlive: Bool
    /// Starts on a timer (`StartInterval` or `StartCalendarInterval`).
    public let scheduled: Bool
    /// `Disabled` is set in the plist.
    public let disabledInPlist: Bool
    /// The installed app it belongs to, when MacClean can tell.
    public let appName: String?
    /// The program it starts no longer exists: left behind by an app that was removed or moved.
    public let programMissing: Bool
    /// Loaded in your login session right now (`launchctl list`). nil for all-users and system jobs.
    public var loaded: Bool?
    /// Last exit status from `launchctl list`, when loaded and not running.
    public var lastExitStatus: Int?
    /// Taken at scan time, so a plist that changes before it is turned off is refused.
    public let fingerprint: Fingerprint

    /// Starts on its own, without you opening anything.
    public var startsByItself: Bool { runAtLoad || keepAlive || scheduled }
    public var displayName: String { appName ?? label }
}

/// Runs a command and returns its exit status and output. Tests pass a fake.
public protocol CommandRunning: Sendable {
    func run(_ executable: String, _ arguments: [String]) -> (status: Int32, output: String)
}

public struct ProcessRunner: CommandRunning {
    public init() {}
    public func run(_ executable: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return (-1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}

/// Lists launch agents and daemons (read-only), and turns off your own agents.
///
/// macOS has no public API to list or switch off other apps' login items, so MacClean reads the
/// plists, which are readable by everyone, and only ever changes `~/Library/LaunchAgents`.
/// Everything else is shown with a button to System Settings → Login Items & Extensions.
public enum LoginItems {
    public static let loginItemsSettings = "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"
    static let launchctl = "/bin/launchctl"

    public static func folders(home: String) -> [(String, LaunchJob.Scope)] {
        [(home + "/Library/LaunchAgents", .user), ("/Library/LaunchAgents", .allUsers), ("/Library/LaunchDaemons", .system)]
    }

    /// Every job in `folders`, yours first, then by name. Apple's own jobs live in /System and
    /// are never listed.
    public static func scan(folders: [(String, LaunchJob.Scope)], apps: [InstalledApp],
                            loaded: [String: Int?] = [:]) -> [LaunchJob] {
        var out: [LaunchJob] = []
        for (folder, scope) in folders {
            for n in ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).sorted()
            where n.hasSuffix(".plist") && !n.hasPrefix(".") {
                guard var job = read(folder + "/" + n, scope: scope, apps: apps) else { continue }
                if scope == .user {
                    job.loaded = loaded.keys.contains(job.label)
                    job.lastExitStatus = loaded[job.label] ?? nil
                }
                out.append(job)
            }
        }
        let order = Dictionary(uniqueKeysWithValues: LaunchJob.Scope.allCases.enumerated().map { ($1, $0) })
        return out.sorted {
            ($0.scope != $1.scope) ? order[$0.scope]! < order[$1.scope]!
                : $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }

    /// Reads one plist. nil if it isn't a regular file (symlinks are skipped) or has no label.
    public static func read(_ path: String, scope: LaunchJob.Scope, apps: [InstalledApp]) -> LaunchJob? {
        var st = stat()
        guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, let fp = Fingerprint.of(path),
              let d = NSDictionary(contentsOfFile: path) as? [String: Any] else { return nil }
        let label = (d["Label"] as? String) ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let program = (d["Program"] as? String) ?? (d["ProgramArguments"] as? [String])?.first
        let keepAlive: Bool = {
            if let b = d["KeepAlive"] as? Bool { return b }
            return d["KeepAlive"] is [String: Any]
        }()
        let assoc = (d["AssociatedBundleIdentifiers"] as? [String]) ?? (d["AssociatedBundleIdentifiers"] as? String).map { [$0] } ?? []
        var missing = false
        if let program, program.hasPrefix("/") {
            var pst = stat()
            missing = stat(program, &pst) != 0
        }
        return LaunchJob(
            plistPath: path, label: label, scope: scope, program: program,
            runAtLoad: (d["RunAtLoad"] as? Bool) ?? false, keepAlive: keepAlive,
            scheduled: d["StartInterval"] != nil || d["StartCalendarInterval"] != nil,
            disabledInPlist: (d["Disabled"] as? Bool) ?? false,
            appName: owner(label: label, program: program, associated: assoc, apps: apps),
            programMissing: missing, loaded: nil, lastExitStatus: nil, fingerprint: fp)
    }

    /// The installed app a job belongs to: its program is inside the app, the plist names the
    /// app's bundle ID, or the label starts with it.
    static func owner(label: String, program: String?, associated: [String], apps: [InstalledApp]) -> String? {
        if let program, let a = apps.first(where: { PathGuard.isInside(program, $0.path) }) { return a.name }
        let ids = Set(associated.map { $0.lowercased() })
        let l = label.lowercased()
        for a in apps {
            guard let id = a.bundleID?.lowercased() else { continue }
            if ids.contains(id) || l == id || l.hasPrefix(id + ".") { return a.name }
        }
        return nil
    }

    /// Labels loaded in your login session, with the last exit status (nil while running).
    public static func loadedLabels(runner: CommandRunning = ProcessRunner()) -> [String: Int?] {
        let r = runner.run(launchctl, ["list"])
        guard r.status == 0 else { return [:] }
        var out: [String: Int?] = [:]
        for line in r.output.split(separator: "\n").dropFirst() {
            let cols = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard cols.count == 3 else { continue }
            let running = cols[0] != "-"
            out[String(cols[2])] = running ? nil : Int(cols[1])
        }
        return out
    }

    // MARK: - Turning off

    public enum Refusal: Error, Equatable, CustomStringConvertible, Sendable {
        case notYours
        case notInLaunchAgents
        case changedSinceScan
        case stillLoaded(String)

        public var description: String {
            switch self {
            case .notYours: return "refused: it runs for all users, so it needs an administrator. Use System Settings → Login Items & Extensions."
            case .notInLaunchAgents: return "refused: not a plist directly in ~/Library/LaunchAgents"
            case .changedSinceScan: return "refused: changed since it was scanned"
            case .stillLoaded(let why): return "refused: macOS didn't stop it (\(why))"
            }
        }
    }

    /// The `launchctl` arguments that stop a job in your login session.
    public static func bootoutArguments(_ job: LaunchJob, uid: uid_t = getuid()) -> [String] {
        ["bootout", "gui/\(uid)", job.plistPath]
    }

    /// Checks that `job` is one MacClean may turn off: yours, a regular `.plist` file sitting
    /// directly in `~/Library/LaunchAgents`, unchanged since the scan.
    public static func check(_ job: LaunchJob, home: String) throws {
        guard job.scope == .user else { throw Refusal.notYours }
        let folder = home + "/Library/LaunchAgents"
        let parent = (job.plistPath as NSString).deletingLastPathComponent
        guard parent == folder, job.plistPath.hasSuffix(".plist"), !job.plistPath.contains("/../") else {
            throw Refusal.notInLaunchAgents
        }
        var st = stat()
        guard lstat(job.plistPath, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { throw Refusal.notInLaunchAgents }
        guard Fingerprint.of(job.plistPath) == job.fingerprint else { throw Refusal.changedSinceScan }
    }

    /// Stops each job in your session, then moves its plist to the Trash (logged, with Put
    /// Back). A job that is loaded and won't stop is left alone. Put Back restores the plist;
    /// the job starts again at your next login.
    public static func turnOff(_ jobs: [LaunchJob], action: TrashAction, runner: CommandRunning = ProcessRunner(),
                               uid: uid_t = getuid()) -> CleanRun {
        let home = action.pathGuard.home
        var targets: [TrashTarget] = []
        var refused: [CleanRun.Item] = []
        for job in jobs {
            do {
                try check(job, home: home)
                if job.loaded == true {
                    let r = runner.run(launchctl, bootoutArguments(job, uid: uid))
                    // 3 / 113: not loaded any more, which is what we want.
                    if r.status != 0 && r.status != 3 && r.status != 113 {
                        throw Refusal.stillLoaded(r.output.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                }
                targets.append(TrashTarget(path: job.plistPath, label: "Login item: \(job.displayName)",
                                           source: .loginItem, fingerprint: job.fingerprint))
            } catch {
                refused.append(CleanRun.Item(itemID: job.id, label: "Login item: \(job.displayName)", path: job.plistPath,
                                             bytesRemoved: 0, entries: [], skipped: "\(error)", failures: [], source: .loginItem))
            }
        }
        var run = action.run(targets)
        run.items += refused
        return run
    }
}
