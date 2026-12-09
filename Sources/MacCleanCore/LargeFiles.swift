import Foundation

/// What kind of file it is, by extension. Only for grouping and filtering on screen.
public enum FileKind: String, CaseIterable, Sendable, Hashable {
    case video, audio, image, diskImage, installer, archive, virtualMachine, document, other

    public init(path: String) {
        let ext = (path as NSString).pathExtension.lowercased()
        self = FileKind.byExtension[ext] ?? .other
    }

    public var title: String {
        switch self {
        case .video: return "Videos"
        case .audio: return "Audio"
        case .image: return "Images"
        case .diskImage: return "Disk images"
        case .installer: return "Installers"
        case .archive: return "Archives"
        case .virtualMachine: return "Virtual machines"
        case .document: return "Documents"
        case .other: return "Other"
        }
    }

    public var symbol: String {
        switch self {
        case .video: return "film"
        case .audio: return "waveform"
        case .image: return "photo"
        case .diskImage: return "opticaldiscdrive"
        case .installer: return "shippingbox"
        case .archive: return "doc.zipper"
        case .virtualMachine: return "desktopcomputer"
        case .document: return "doc.text"
        case .other: return "doc"
        }
    }

    static let byExtension: [String: FileKind] = {
        var m: [String: FileKind] = [:]
        let table: [(FileKind, [String])] = [
            (.video, ["mov", "mp4", "m4v", "mkv", "avi", "wmv", "flv", "webm", "mpg", "mpeg", "mts", "m2ts", "3gp", "braw", "r3d", "mxf"]),
            (.audio, ["mp3", "m4a", "aac", "wav", "aif", "aiff", "flac", "alac", "ogg", "caf", "m4b", "m4p"]),
            (.image, ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "bmp", "raw", "dng", "cr2", "cr3",
                      "nef", "arw", "orf", "raf", "psd", "psb", "webp", "exr"]),
            (.diskImage, ["dmg", "iso", "img", "sparseimage", "sparsebundle", "toast", "cdr"]),
            (.installer, ["pkg", "mpkg", "ipsw", "xip", "exe", "msi", "apk", "ipa"]),
            (.archive, ["zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "zst", "lz4", "xcarchive"]),
            (.virtualMachine, ["utm", "pvm", "vmwarevm", "vmdk", "vdi", "qcow2", "vhd", "vhdx", "ova", "ovf"]),
            (.document, ["pdf", "key", "pages", "numbers", "doc", "docx", "ppt", "pptx", "xls", "xlsx", "epub", "csv", "json", "sqlite", "db"]),
        ]
        for (k, exts) in table { for e in exts { m[e] = k } }
        return m
    }()
}

/// A big file in home, with when it was last used.
public struct LargeFile: Identifiable, Sendable, Hashable {
    public var id: String { file.path }
    public let file: ScannedFile
    /// When Spotlight saw it last opened, if it knows.
    public let lastOpened: Date?
    /// Inside Documents, Desktop, Downloads... Shown so the person knows it's their own file.
    public let inPersonalFolder: Bool

    /// The later of last opened and last modified: the last time anyone did anything with it.
    public var lastActivity: Date { max(lastOpened ?? .distantPast, file.modified) }

    public func isUnused(days: Int, now: Date = Date()) -> Bool {
        lastActivity < now.addingTimeInterval(-Double(days) * 86_400)
    }

    public var target: TrashTarget {
        TrashTarget(path: file.path, label: file.name, source: .largeFile, fingerprint: file.fingerprint)
    }
}

public enum LargeFiles {
    /// Sizes the screen offers as the threshold, in the same decimal units Finder shows.
    public static let thresholds: [Int64] = [50, 100, 250, 500, 1000].map { $0 * 1_000_000 }

    /// Files from a scan at or above `minBytes`, biggest first. Read-only.
    /// - Parameter lastOpened: defaults to Spotlight; tests pass their own.
    public static func find(in scan: [ScannedFile], minBytes: Int64, pathGuard: PathGuard,
                            lastOpened: (String) -> Date? = Spotlight.lastUsed) -> [LargeFile] {
        scan.filter { $0.allocated >= minBytes || $0.size >= minBytes }
            .sorted { $0.allocated > $1.allocated }
            .map { LargeFile(file: $0, lastOpened: lastOpened($0.path), inPersonalFolder: pathGuard.isInsidePersonal($0.path)) }
    }
}
