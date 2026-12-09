import Foundation

public enum CleanMethod: String, Codable, Sendable { case trash, permanent }

/// Which part of MacClean removed an item. Logs written before this existed have none.
public enum ItemSource: String, Codable, Sendable, Hashable {
    /// A cache on the fixed allowlist, cleaned by `Cleaner`.
    case allowlist
    /// An app and the data it keeps.
    case app
    case largeFile
    case duplicate
    /// Data left behind by an app that is no longer installed.
    case leftover
    case loginItem

    /// Files the person ticks one by one, which may come from inside a personal folder.
    public var mayBeInPersonalFolder: Bool { self == .largeFile || self == .duplicate }
}

/// One cleanup, as written to the deletion log.
public struct CleanRun: Codable, Identifiable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public let original: String
        /// Where it went in the Trash (trash method only).
        public let trashed: String?
    }

    public struct Item: Codable, Sendable, Equatable, Identifiable {
        public var id: String { itemID }
        public let itemID: String
        public let label: String
        public let path: String
        public var bytesRemoved: Int64
        public var entries: [Entry]
        /// Why the item was skipped, if it was.
        public var skipped: String?
        /// Paths that could not be moved or deleted (in use, or blocked by macOS).
        public var failures: [String]
        /// nil in logs written before sources were recorded; those were all allowlist items.
        public var source: ItemSource? = nil
    }

    public let id: UUID
    public let date: Date
    public let method: CleanMethod
    public var items: [Item]
    public let freeBefore: Int64
    public var freeAfter: Int64
    public var restoredAt: Date?

    public var bytesRemoved: Int64 { items.reduce(0) { $0 + $1.bytesRemoved } }
}

/// The deletion log: `~/Library/Application Support/MacClean/history.json`.
public final class HistoryStore: @unchecked Sendable {
    public let fileURL: URL
    private let lock = NSLock()

    public init(directory: URL) {
        self.fileURL = directory.appendingPathComponent("history.json")
    }

    public static func defaultDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(AppInfo.name, isDirectory: true)
    }

    public func load() -> [CleanRun] {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? Self.decoder.decode([CleanRun].self, from: data)) ?? []
    }

    /// Adds or replaces a run (matched by id). Newest first.
    public func save(_ run: CleanRun) throws {
        var runs = load()
        lock.lock(); defer { lock.unlock() }
        runs.removeAll { $0.id == run.id }
        runs.insert(run, at: 0)
        runs.sort { $0.date > $1.date }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encoder.encode(runs).write(to: fileURL, options: .atomic)
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
