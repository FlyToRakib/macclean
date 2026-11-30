import Foundation

public enum Format {
    /// Finder-style size ("7.8 GB").
    public static func bytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }

    /// The mac-clean shell script's style (binary units, "7.3G"), used by `macclean-report`.
    public static func scriptStyle(_ b: Int64) -> String {
        let k = Double(b) / 1024
        if k >= 1_048_576 { return String(format: "%.1fG", k / 1_048_576) }
        if k >= 1024 { return String(format: "%.0fM", k / 1024) }
        return String(format: "%dK", Int(k))
    }

    public static func tilde(_ path: String, home: String = NSHomeDirectory()) -> String {
        path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}
