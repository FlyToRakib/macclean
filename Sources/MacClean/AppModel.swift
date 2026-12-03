import AppKit
import MacCleanCore
import Observation
import SwiftUI

@MainActor
@Observable
final class AppModel {
    enum Phase: Equatable { case idle, scanning, cleaning(String), done }

    // Disk & scan
    var disk: DiskSpace?
    var phase: Phase = .idle
    var scans: [ItemScan] = []
    var review: ReviewReport?
    var reviewLoading = false
    var selection: Set<String> = []
    var lastScan: Date?

    // Storage map
    var storageMap: StorageMap? { didSet { storageCategories = storageMap.map { StorageCategories.compute($0, home: home) } ?? [] } }
    private(set) var storageCategories: [StorageCategory] = []
    var storageProgress: StorageProgress?
    var storageScanning = false
    private var storageTask: Task<Void, Never>?
    let storageCache = StorageCache(directory: StorageCache.defaultDirectory())

    // Applications
    var apps: [InstalledApp] = []
    var appsLoading = false
    var appsScanned = false
    private(set) var appRefusals: [String: AppRemoval.Refusal] = [:]
    var leftovers: [LeftoverGroup] = []

    // Access, history, results
    var fullDiskAccess: FullDiskAccess.Status = .unknown
    var history: [CleanRun] = []
    var lastRun: CleanRun?
    var restoreMessage: String?

    // Settings (UserDefaults)
    var permanentDelete: Bool {
        didSet { UserDefaults.standard.set(permanentDelete, forKey: "permanentDelete") }
    }
    var userProtected: [String] {
        didSet { UserDefaults.standard.set(userProtected, forKey: "userProtectedFolders"); rebuildGuard() }
    }

    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let historyStore = HistoryStore(directory: HistoryStore.defaultDirectory())
    private(set) var pathGuard: PathGuard
    private var inUseTimer: Timer?

    init() {
        permanentDelete = UserDefaults.standard.bool(forKey: "permanentDelete")
        let extra = UserDefaults.standard.stringArray(forKey: "userProtectedFolders") ?? []
        userProtected = extra
        pathGuard = PathGuard(home: FileManager.default.homeDirectoryForCurrentUser,
                              protectedPaths: PathGuard.defaultProtected(home: FileManager.default.homeDirectoryForCurrentUser.path) + extra,
                              extraRoots: PathGuard.applicationRoots)
        history = historyStore.load()
        let cache = storageCache
        Task {
            let cached = await Task.detached(priority: .utility) { cache.load() }.value
            if storageMap == nil { storageMap = cached }
        }
        refreshDisk()
        refreshAccess()

        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshInUse()
                    self?.refreshAppRefusals()
                }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refreshAccess()
                self?.refreshDisk()
            }
        }
        // Command-line tools (Gradle, Cargo) don't post workspace notifications; poll gently.
        inUseTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshInUse() }
        }
    }

    var defaultProtected: [String] { PathGuard.defaultProtected(home: home) }

    private func rebuildGuard() {
        // /Applications is reachable only by user-picked removals (apps) and Put Back; the
        // allowlist cleaner stays inside home whatever the roots are.
        pathGuard = PathGuard(home: URL(fileURLWithPath: home), protectedPaths: defaultProtected + userProtected,
                              extraRoots: PathGuard.applicationRoots)
    }

    // MARK: - Derived

    var visibleScans: [ItemScan] { scans.filter { $0.size.bytes > 1024 * 1024 } }
    var emptyCount: Int { scans.count - visibleScans.count }
    var selectedScans: [ItemScan] { visibleScans.filter { selection.contains($0.id) && $0.isCleanable } }
    var selectedBytes: Int64 { selectedScans.reduce(0) { $0 + $1.size.bytes } }
    var cleanableBytes: Int64 { visibleScans.filter(\.isCleanable).reduce(0) { $0 + $1.size.bytes } }
    var isBusy: Bool {
        if case .cleaning = phase { return true }
        return phase == .scanning
    }

    // MARK: - Actions

    func refreshDisk() { disk = DiskSpace.forVolume(of: home) }
    func refreshAccess() { fullDiskAccess = FullDiskAccess.status(home: home) }

    func refreshInUse() {
        guard !scans.isEmpty, !isBusy else { return }
        let scanner = Scanner(pathGuard: pathGuard)
        let updated = scanner.refreshInUse(scans)
        if updated.map(\.inUse) != scans.map(\.inUse) {
            scans = updated
            selection = selection.filter { id in updated.first { $0.id == id }?.isCleanable ?? false }
        }
    }

    func scan() {
        guard !isBusy else { return }
        phase = .scanning
        refreshDisk()
        refreshAccess()
        let scanner = Scanner(pathGuard: pathGuard)
        Task {
            let result = await Task.detached(priority: .userInitiated) { await scanner.scanSafeItems() }.value
            scans = result
            // Pre-select everything that can be cleaned.
            selection = Set(result.filter { $0.isCleanable && $0.size.bytes > 1024 * 1024 }.map(\.id))
            lastScan = Date()
            phase = .done
            reviewLoading = true
            review = await Task.detached(priority: .utility) { await scanner.scanReview() }.value
            reviewLoading = false
        }
    }

    // MARK: - Storage map (read-only)

    /// Measures the home folder and /Applications. Changes nothing on disk.
    func scanStorage() {
        guard !storageScanning else { return }
        storageScanning = true
        storageProgress = StorageProgress(items: 0, currentPath: home)
        refreshDisk()
        var options = StorageTreeOptions()
        options.pinned = StorageCategories.pinnedPaths(home: home)
        let scanner = StorageScanner(roots: StorageScanner.defaultRoots(home: home), options: options)
        let cache = storageCache
        let work = Task.detached(priority: .userInitiated) {
            await scanner.scan { p in
                Task { @MainActor [weak self] in
                    guard let self, self.storageScanning else { return }
                    if p.items >= (self.storageProgress?.items ?? 0) { self.storageProgress = p }
                }
            }
        }
        storageTask = Task {
            // A detached task doesn't inherit cancellation, so pass Cancel through by hand.
            let map = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            if let map {
                storageMap = map
                try? await Task.detached(priority: .utility) { try cache.save(map) }.value
            }
            storageScanning = false
            storageProgress = nil
            storageTask = nil
        }
    }

    func cancelStorageScan() {
        storageTask?.cancel()
    }

    func openStorageSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Applications

    /// Lists installed apps and possible leftovers. Read-only.
    func scanApps() {
        guard !appsLoading else { return }
        appsLoading = true
        let home = self.home
        Task {
            let found = await Task.detached(priority: .userInitiated) {
                await AppInventory.scan(roots: AppInventory.defaultRoots(home: home))
            }.value
            apps = found
            refreshAppRefusals()
            let ids = Set(found.compactMap(\.bundleID))
            leftovers = await Task.detached(priority: .utility) {
                AppLeftovers.find(home: home, installedIDs: ids)
            }.value
            appsLoading = false
            appsScanned = true
        }
    }

    /// Re-checks why each app can't be removed (it may have been opened or quit).
    func refreshAppRefusals() {
        guard !apps.isEmpty else { return }
        let running = StaticRunningApps(RunningApps().snapshot())
        var out: [String: AppRemoval.Refusal] = [:]
        for a in apps {
            if let r = AppRemoval.refusal(for: a, pathGuard: pathGuard, running: running) { out[a.path] = r }
        }
        appRefusals = out
    }

    /// The app's data in ~/Library, measured off the main thread.
    func footprint(for app: InstalledApp) async -> [AppDataItem] {
        let home = self.home, all = apps
        return await Task.detached(priority: .userInitiated) {
            AppFootprint.find(for: app, home: home, installed: all)
        }.value
    }

    /// Moves user-picked items to the Trash, logs the run and rescans. Returns the run.
    func moveToTrash(_ targets: [TrashTarget]) async -> CleanRun {
        let action = TrashAction(pathGuard: pathGuard)
        let run = await Task.detached(priority: .userInitiated) { action.run(targets) }.value
        try? historyStore.save(run)
        history = historyStore.load()
        refreshDisk()
        appsScanned = false
        scanApps()
        return run
    }

    func toggle(_ id: String) {
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
    }

    func clean(_ items: [SafeItem]) {
        guard !isBusy, !items.isEmpty else { return }
        let method: CleanMethod = permanentDelete ? .permanent : .trash
        let cleaner = Cleaner(pathGuard: pathGuard)
        phase = .cleaning(items.first?.label ?? "")
        Task {
            let run = await Task.detached(priority: .userInitiated) {
                cleaner.clean(items, method: method) { label in
                    Task { @MainActor in self.phase = .cleaning(label) }
                }
            }.value
            try? historyStore.save(run)
            history = historyStore.load()
            lastRun = run
            phase = .idle
            scan()
        }
    }

    func restore(_ run: CleanRun) {
        let cleaner = Cleaner(pathGuard: pathGuard)
        let result = cleaner.restore(run)
        var updated = run
        updated.restoredAt = Date()
        try? historyStore.save(updated)
        history = historyStore.load()
        var parts = ["Put back \(result.restored) item\(result.restored == 1 ? "" : "s")."]
        if result.alreadyExists > 0 { parts.append("\(result.alreadyExists) had already been rebuilt by their apps and stayed in the Trash.") }
        if result.missing > 0 { parts.append("\(result.missing) were no longer in the Trash.") }
        if !result.failures.isEmpty { parts.append("\(result.failures.count) could not be moved back.") }
        restoreMessage = parts.joined(separator: " ")
        scan()
    }

    func canRestore(_ run: CleanRun) -> Bool {
        run.method == .trash && run.restoredAt == nil && run.items.contains { item in
            item.entries.contains { $0.trashed.map { FileManager.default.fileExists(atPath: $0) } ?? false }
        }
    }

    // MARK: - Finder & Settings

    func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(FullDiskAccess.settingsURL)
    }

    func openTrash() {
        NSWorkspace.shared.open(URL(fileURLWithPath: home + "/.Trash"))
    }

    func addProtectedFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Protect"
        panel.message = "MacClean will never touch these folders or anything inside them."
        panel.directoryURL = URL(fileURLWithPath: home)
        guard panel.runModal() == .OK else { return }
        let new = panel.urls.map(\.path).filter { !userProtected.contains($0) }
        userProtected.append(contentsOf: new)
    }
}
