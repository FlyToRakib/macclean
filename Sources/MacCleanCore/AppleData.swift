import Foundation

/// Data that belongs to Apple's own apps and features. MacClean only measures it and points to
/// the Apple screen that reduces it safely; it never deletes any of it.
public struct AppleDataGuide: Identifiable, Sendable, Hashable {
    public enum Kind: String, CaseIterable, Sendable, Hashable {
        case photos, messages, mail, media, iCloudDrive, deviceBackups, simulators, soundLibrary, idleAssets, localSnapshots
    }

    /// Where the button takes you. The app opens these; nothing here runs on its own.
    public enum Action: Sendable, Hashable {
        /// Opens an app by bundle ID, if it is installed.
        case openApp(String, title: String)
        /// Opens a System Settings pane (`x-apple.systempreferences:...`).
        case openSettings(String, title: String)
        /// Shows a folder in Finder.
        case reveal(String, title: String)

        public var title: String {
            switch self {
            case .openApp(_, let t), .openSettings(_, let t), .reveal(_, let t): return t
            }
        }
    }

    public var id: Kind { kind }
    public let kind: Kind
    public let title: String
    public let symbol: String
    /// What the data is, in one or two sentences.
    public let about: String
    /// How to reduce it the Apple way, step by step.
    public let steps: [String]
    public let actions: [Action]
    /// Folders measured for the size. Missing ones are skipped.
    public let paths: [String]
    /// Needs Full Disk Access to measure.
    public let needsFullDiskAccess: Bool
}

/// A guide's size on this Mac.
public struct AppleDataMeasurement: Sendable, Hashable {
    public let kind: AppleDataGuide.Kind
    /// Allocated size of everything found, like `du`.
    public var bytes: Int64
    /// False when some of it couldn't be read (usually missing Full Disk Access).
    public var complete: Bool
    /// False when none of its folders exist on this Mac.
    public var found: Bool
    /// A count or note to show under the size ("2 backups", "3 snapshots").
    public var detail: String?

    public init(kind: AppleDataGuide.Kind, bytes: Int64, complete: Bool, found: Bool, detail: String? = nil) {
        self.kind = kind
        self.bytes = bytes
        self.complete = complete
        self.found = found
        self.detail = detail
    }
}

public enum AppleData {
    static let storageSettings = "x-apple.systempreferences:com.apple.settings.Storage"

    /// Every guide, with paths for this home folder. `systemRoot` is `/` except in tests.
    public static func guides(home: String, systemRoot: String = "") -> [AppleDataGuide] {
        let lib = home + "/Library"
        let sys = systemRoot + "/Library"
        return [
            AppleDataGuide(
                kind: .photos, title: "Photos", symbol: "photo.on.rectangle",
                about: "Your Photos library. If iCloud Photos is on, macOS can keep smaller versions here and the originals in iCloud.",
                steps: ["Open Photos → Settings → iCloud.", "Choose “Optimize Mac Storage”.",
                        "To remove photos, delete them in Photos, then empty Recently Deleted."],
                actions: [.openApp("com.apple.Photos", title: "Open Photos")],
                paths: photoLibraries(home: home), needsFullDiskAccess: false),
            AppleDataGuide(
                kind: .messages, title: "Messages", symbol: "message",
                about: "Messages and their attachments: photos, videos and files sent and received.",
                steps: ["Open Messages → Settings → General.", "Set “Keep messages” to 1 year or 30 days.",
                        "Or open System Settings → General → Storage → Messages to remove big attachments one by one."],
                actions: [.openApp("com.apple.MobileSMS", title: "Open Messages"),
                          .openSettings(storageSettings, title: "Open Storage Settings")],
                paths: [lib + "/Messages"], needsFullDiskAccess: true),
            AppleDataGuide(
                kind: .mail, title: "Mail", symbol: "envelope",
                about: "Your mail and its attachments, plus attachments you opened from Mail (Mail Downloads), which Mail can download again.",
                steps: ["In Mail, select messages, then choose Message → Remove Attachments.",
                        "Delete mail you don't need, then empty the Trash mailbox.",
                        "For accounts that keep mail on the server, Mail downloads it again when needed."],
                actions: [.openApp("com.apple.mail", title: "Open Mail")],
                paths: [lib + "/Mail", lib + "/Containers/com.apple.mail/Data/Library/Mail Downloads"],
                needsFullDiskAccess: true),
            AppleDataGuide(
                kind: .media, title: "Music, TV and Podcasts", symbol: "music.note.tv",
                about: "Songs, films, shows and episodes downloaded for offline use.",
                steps: ["In Music or TV, right-click downloaded items and choose “Remove Download”.",
                        "In Podcasts → Settings, turn on “Delete played episodes”.",
                        "System Settings → General → Storage → Music or TV lists the biggest downloads."],
                actions: [.openApp("com.apple.Music", title: "Open Music"), .openApp("com.apple.TV", title: "Open TV"),
                          .openApp("com.apple.podcasts", title: "Open Podcasts")],
                paths: [home + "/Music", home + "/Movies/TV",
                        lib + "/Group Containers/243LU875E5.groups.com.apple.podcasts"],
                needsFullDiskAccess: false),
            AppleDataGuide(
                kind: .iCloudDrive, title: "iCloud Drive", symbol: "icloud",
                about: "Files from iCloud Drive that are downloaded to this Mac. Files kept only in iCloud take no space here.",
                steps: ["Open System Settings → [your name] → iCloud → Drive.", "Turn on “Optimize Mac Storage”.",
                        "Or right-click a file or folder in iCloud Drive and choose “Remove Download”."],
                actions: [.openSettings(storageSettings, title: "Open Storage Settings")],
                paths: [lib + "/Mobile Documents"], needsFullDiskAccess: false),
            AppleDataGuide(
                kind: .deviceBackups, title: "iPhone and iPad backups", symbol: "iphone",
                about: "Backups of your devices made by Finder. Old ones stay until you remove them.",
                steps: ["Connect the device, or open Finder and select it in the sidebar.",
                        "Click “Manage Backups…”, select old backups, then “Delete Backup”."],
                actions: [.openApp("com.apple.finder", title: "Open Finder")],
                paths: [lib + "/Application Support/MobileSync/Backup"], needsFullDiskAccess: true),
            AppleDataGuide(
                kind: .simulators, title: "Xcode simulators", symbol: "hammer",
                about: "iPhone and iPad simulators made by Xcode, with their apps and data.",
                steps: ["Open Xcode → Window → Devices and Simulators to delete simulators you don't use.",
                        "In Xcode → Settings → Components, remove simulator runtimes you don't need.",
                        "In Terminal, `xcrun simctl delete unavailable` removes simulators whose runtime is gone."],
                actions: [.openApp("com.apple.dt.Xcode", title: "Open Xcode")],
                paths: [lib + "/Developer/CoreSimulator/Devices"], needsFullDiskAccess: false),
            AppleDataGuide(
                kind: .soundLibrary, title: "GarageBand and Logic sounds", symbol: "pianokeys",
                about: "Instruments and loops downloaded by GarageBand or Logic Pro, shared by all users of this Mac.",
                steps: ["In GarageBand, choose GarageBand → Sound Library → Remove Sound Library.",
                        "In Logic Pro, choose Logic Pro → Sound Library, then remove or relocate the sounds.",
                        "Either asks for an administrator password, which is why MacClean can't do it for you."],
                actions: [.openApp("com.apple.garageband10", title: "Open GarageBand"),
                          .openApp("com.apple.logic10", title: "Open Logic Pro")],
                paths: [sys + "/Application Support/GarageBand", sys + "/Application Support/Logic", sys + "/Audio/Apple Loops"],
                needsFullDiskAccess: false),
            AppleDataGuide(
                kind: .idleAssets, title: "Wallpaper and screen saver videos", symbol: "sparkles.tv",
                about: "Aerial videos downloaded for the wallpaper and screen saver.",
                steps: ["Open System Settings → Wallpaper.", "Pick a still wallpaper, and turn off videos you don't use.",
                        "macOS removes downloaded aerials it no longer needs."],
                actions: [.openSettings("x-apple.systempreferences:com.apple.Wallpaper-Settings.extension", title: "Open Wallpaper Settings")],
                paths: [sys + "/Application Support/com.apple.idleassetsd/Customer"], needsFullDiskAccess: false),
            AppleDataGuide(
                kind: .localSnapshots, title: "Time Machine local snapshots", symbol: "clock.arrow.circlepath",
                about: "Hourly snapshots Time Machine keeps on this disk. macOS deletes them on its own when space runs low, so they count as space macOS can free.",
                steps: ["Nothing to do: macOS removes them when an app needs the space.",
                        "They are kept for at most 24 hours."],
                actions: [], paths: [], needsFullDiskAccess: false),
        ]
    }

    /// `~/Pictures/*.photoslibrary`, plus any other library in Pictures.
    static func photoLibraries(home: String) -> [String] {
        let pics = home + "/Pictures"
        return ((try? FileManager.default.contentsOfDirectory(atPath: pics)) ?? [])
            .filter { $0.lowercased().hasSuffix(".photoslibrary") }
            .sorted()
            .map { pics + "/" + $0 }
    }

    /// Measures one guide. Read-only.
    public static func measure(_ guide: AppleDataGuide, snapshotCount: () -> Int = Scanner.localSnapshotCount,
                               purgeable: Int64 = 0) -> AppleDataMeasurement {
        if guide.kind == .localSnapshots {
            let n = snapshotCount()
            return AppleDataMeasurement(kind: guide.kind, bytes: n > 0 ? purgeable : 0, complete: true, found: n > 0,
                                        detail: n == 0 ? nil : "\(n) snapshot\(n == 1 ? "" : "s") · counted as space macOS can free")
        }
        var m = AppleDataMeasurement(kind: guide.kind, bytes: 0, complete: true, found: false)
        for p in guide.paths {
            var st = stat()
            guard lstat(p, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { continue }   // never follows a symlink
            m.found = true
            let s = FileWalk.allocatedSize(p)
            m.bytes += s.bytes
            m.complete = m.complete && s.complete
        }
        switch guide.kind {
        case .deviceBackups:
            if let n = subfolderCount(guide.paths.first), n > 0 { m.detail = "\(n) backup\(n == 1 ? "" : "s")" }
        case .simulators:
            if let n = subfolderCount(guide.paths.first), n > 0 { m.detail = "\(n) simulator\(n == 1 ? "" : "s")" }
        case .photos:
            if guide.paths.count > 1 { m.detail = "\(guide.paths.count) libraries" }
        default: break
        }
        return m
    }

    /// Measures every guide, several at a time.
    public static func measureAll(_ guides: [AppleDataGuide], purgeable: Int64) async -> [AppleDataGuide.Kind: AppleDataMeasurement] {
        await withTaskGroup(of: AppleDataMeasurement.self) { group in
            for g in guides { group.addTask { measure(g, purgeable: purgeable) } }
            var out: [AppleDataGuide.Kind: AppleDataMeasurement] = [:]
            for await m in group { out[m.kind] = m }
            return out
        }
    }

    static func subfolderCount(_ path: String?) -> Int? {
        guard let path, let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return nil }
        return names.filter { n in
            var st = stat()
            return !n.hasPrefix(".") && lstat(path + "/" + n, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
        }.count
    }
}
