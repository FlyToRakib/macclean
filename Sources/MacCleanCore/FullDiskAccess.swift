import Foundation

/// Full Disk Access can't be queried directly. We try to list folders that macOS only shows to
/// apps that have it. A folder that doesn't exist tells us nothing and is skipped.
public enum FullDiskAccess {
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    public enum Status: Sendable, Equatable { case granted, missing, unknown }

    public static func status(home: String = NSHomeDirectory()) -> Status {
        let probes = ["Library/Safari", "Library/Mail", "Library/Containers/com.apple.stocks", ".Trash"]
        var sawProbe = false
        for rel in probes {
            let p = home + "/" + rel
            var st = stat()
            guard lstat(p, &st) == 0 else { continue }
            sawProbe = true
            guard let dir = opendir(p) else {
                if errno == EPERM || errno == EACCES { return .missing }
                continue
            }
            closedir(dir)
            return .granted
        }
        return sawProbe ? .granted : .unknown
    }
}
