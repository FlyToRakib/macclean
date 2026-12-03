import Foundation

/// Keeps the last storage map so the screen isn't empty at launch. It lives in this app's own
/// cache folder, which the cleaner never touches. Deleting it only means the next map starts
/// from scratch.
public final class StorageCache: @unchecked Sendable {
    public let fileURL: URL
    private let lock = NSLock()

    public init(directory: URL) {
        fileURL = directory.appendingPathComponent("storage-map.json")
    }

    public static func defaultDirectory() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(AppInfo.bundleIdentifier, isDirectory: true)
    }

    public func load() -> StorageMap? {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? Self.decoder.decode(StorageMap.self, from: data)
    }

    public func save(_ map: StorageMap) throws {
        lock.lock(); defer { lock.unlock() }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encoder.encode(map).write(to: fileURL, options: .atomic)
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
