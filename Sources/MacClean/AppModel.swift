import AppKit
import MacCleanCore
import Observation
import SwiftUI
import UserNotifications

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

    // Large files and duplicates (one shared walk of home)
    private(set) var fileScan: FileScanResult?
    var fileScanning = false
    var fileScanCount = 0
    private(set) var largeFiles: [LargeFile] = []
    var largeThreshold: Int64 = LargeFiles.thresholds[1] { didSet { if oldValue != largeThreshold { refreshLargeFiles() } } }
    private(set) var duplicates: [DuplicateGroup] = []
    var duplicatesLoading = false
    var duplicateHashed: Int64 = 0
    private var fileTask: Task<Void, Never>?

    // Login items
    private(set) var loginJobs: [LaunchJob] = []
    var loginLoading = false

    // Apple data guides (measured only, never deleted)
    private(set) var appleGuides: [AppleDataGuide] = []
    private(set) var appleMeasurements: [AppleDataGuide.Kind: AppleDataMeasurement] = [:]
    var appleLoading = false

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

    // Menu bar and background checks (UserDefaults)
    var showMenuBar: Bool = UserDefaults.standard.object(forKey: "showMenuBar") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showMenuBar, forKey: "showMenuBar") }
    }
    var lowSpaceAlert: Bool = UserDefaults.standard.bool(forKey: "lowSpaceAlert") {
        didSet {
            UserDefaults.standard.set(lowSpaceAlert, forKey: "lowSpaceAlert")
            if lowSpaceAlert { requestNotifications(); lowSpace = LowSpaceMonitor(threshold: lowSpaceThreshold); backgroundCheck() }
        }
    }
    var lowSpaceThreshold: Int64 = {
        let v = UserDefaults.standard.object(forKey: "lowSpaceThreshold") as? Int64 ?? 0
        return v > 0 ? v : LowSpaceMonitor.thresholds[1]
    }() {
        didSet {
            UserDefaults.standard.set(lowSpaceThreshold, forKey: "lowSpaceThreshold")
            lowSpace = LowSpaceMonitor(threshold: lowSpaceThreshold)
            backgroundCheck()
        }
    }
    var autoClean: Bool = UserDefaults.standard.bool(forKey: "autoClean") {
        didSet {
            UserDefaults.standard.set(autoClean, forKey: "autoClean")
            if autoClean { requestNotifications() }
        }
    }
    var autoCleanInterval: AutoClean.Interval = AutoClean.Interval(rawValue: UserDefaults.standard.string(forKey: "autoCleanInterval") ?? "") ?? .weekly {
        didSet { UserDefaults.standard.set(autoCleanInterval.rawValue, forKey: "autoCleanInterval") }
    }
    var lastAutoClean: Date? = UserDefaults.standard.object(forKey: "lastAutoClean") as? Date {
        didSet { UserDefaults.standard.set(lastAutoClean, forKey: "lastAutoClean") }
    }
    var showWelcome = !UserDefaults.standard.bool(forKey: "welcomed")
    private var lowSpace = LowSpaceMonitor(threshold: LowSpaceMonitor.thresholds[1])
    private var backgroundTimer: Timer?
    private var autoCleaning = false

    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let historyStore = HistoryStore(directory: HistoryStore.defaultDirectory())
    private(set) var pathGuard: PathGuard
    private var inUseTimer: Timer?

    init() {
        permanentDelete = UserDefaults.standard.bool(forKey: "permanentDelete")
        let extra = UserDefaults.standard.stringArray(forKey: "userProtectedFolders") ?? []
        userProtected = extra
        pathGuard = PathGuard.standard(home: FileManager.default.homeDirectoryForCurrentUser,
                                       userProtected: extra, extraRoots: PathGuard.applicationRoots)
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
        // Free space only, every 5 minutes: cheap, and never a scan.
        lowSpace = LowSpaceMonitor(threshold: lowSpaceThreshold)
        backgroundTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.backgroundCheck() }
        }
        backgroundCheck()
    }

    // MARK: - Background checks (only while MacClean is open)

    /// Refreshes free space, sends the low-space alert if it's due, and starts the automatic
    /// clean if it's on and due.
    func backgroundCheck() {
        refreshDisk()
        if lowSpaceAlert, let d = disk {
            let free = LowSpaceMonitor.available(d)
            if lowSpace.check(available: free) {
                notify("Your Mac is running out of space",
                       "\(Format.bytes(free)) available, below the \(Format.bytes(lowSpaceThreshold)) you set. Open MacClean to see what's using it.")
            }
        }
        if autoClean, AutoClean.isDue(lastRun: lastAutoClean, interval: autoCleanInterval) { runAutoClean() }
    }

    /// Cleans the short auto-clean list to the Trash, skipping anything in use, and logs it.
    private func runAutoClean() {
        guard !autoCleaning, !isBusy else { return }
        autoCleaning = true
        let scanner = Scanner(pathGuard: pathGuard)
        let cleaner = Cleaner(pathGuard: pathGuard)
        Task {
            let scans = await Task.detached(priority: .utility) { await scanner.scanSafeItems() }.value
            let items = AutoClean.items(from: scans)
            lastAutoClean = Date()
            if !items.isEmpty {
                let run = await Task.detached(priority: .utility) { cleaner.clean(items, method: .trash) }.value
                try? historyStore.save(run)
                history = historyStore.load()
                refreshDisk()
                let moved = run.items.filter { !$0.entries.isEmpty }.count
                if moved > 0 {
                    notify("MacClean cleaned \(Format.bytes(run.bytesRemoved)) of caches",
                           "\(moved) cache\(moved == 1 ? "" : "s") moved to the Trash. You can put them back from History.")
                }
            }
            autoCleaning = false
        }
    }

    func requestNotifications() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notify(_ title: String, _ body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    var defaultPersonal: [String] { PathGuard.defaultPersonal(home: home) }
    var defaultLocked: [String] { PathGuard.defaultLocked(home: home) }

    private func rebuildGuard() {
        // /Applications is reachable only by user-picked removals (apps) and Put Back; the
        // allowlist cleaner stays inside home whatever the roots are.
        pathGuard = PathGuard.standard(home: URL(fileURLWithPath: home), userProtected: userProtected,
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

    /// Moves user-picked items to the Trash, logs the run and refreshes what it changed.
    func moveToTrash(_ targets: [TrashTarget]) async -> CleanRun {
        let action = TrashAction(pathGuard: pathGuard)
        let run = await Task.detached(priority: .userInitiated) { action.run(targets) }.value
        try? historyStore.save(run)
        history = historyStore.load()
        refreshDisk()
        if targets.contains(where: { $0.source == .app || $0.source == .leftover }) {
            appsScanned = false
            scanApps()
        }
        let moved = Set(run.items.flatMap(\.entries).map(\.original))
        if !moved.isEmpty { forgetFiles(moved) }
        return run
    }

    // MARK: - Login items

    /// Lists launch agents and daemons. Read-only.
    func scanLoginItems() {
        guard !loginLoading else { return }
        loginLoading = true
        let home = self.home
        let known = apps
        Task {
            loginJobs = await Task.detached(priority: .userInitiated) {
                let installed = known.isEmpty ? await AppInventory.scan(roots: AppInventory.defaultRoots(home: home)) : known
                return LoginItems.scan(folders: LoginItems.folders(home: home), apps: installed,
                                       loaded: LoginItems.loadedLabels())
            }.value
            loginLoading = false
        }
    }

    /// Stops your own launch agents and moves their plists to the Trash, logged in History.
    func turnOff(_ jobs: [LaunchJob]) async -> CleanRun {
        let action = TrashAction(pathGuard: pathGuard)
        let run = await Task.detached(priority: .userInitiated) { LoginItems.turnOff(jobs, action: action) }.value
        try? historyStore.save(run)
        history = historyStore.load()
        loginLoading = false
        scanLoginItems()
        return run
    }

    func openLoginItemsSettings() {
        if let url = URL(string: LoginItems.loginItemsSettings) { NSWorkspace.shared.open(url) }
    }

    // MARK: - Apple data (read-only)

    /// Measures Apple's own data (Photos, Messages, backups...). Changes nothing.
    func measureAppleData() {
        guard !appleLoading else { return }
        appleLoading = true
        refreshDisk()
        let guides = AppleData.guides(home: home)
        appleGuides = guides
        let purgeable = disk?.purgeable ?? 0
        Task {
            appleMeasurements = await Task.detached(priority: .userInitiated) {
                await AppleData.measureAll(guides, purgeable: purgeable)
            }.value
            appleLoading = false
        }
    }

    func isInstalled(_ bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    /// Opens the Apple app or settings pane a guide points to.
    func perform(_ action: AppleDataGuide.Action) {
        switch action {
        case .openApp(let id, _):
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        case .openSettings(let s, _):
            // Fall back to Storage settings if this macOS doesn't know the pane.
            if let url = URL(string: s), NSWorkspace.shared.open(url) { return }
            openStorageSettings()
        case .reveal(let path, _):
            reveal(path)
        }
    }

    // MARK: - Large files and duplicates (read-only until the person moves something)

    /// Walks home once for files of 1 MB or more, then lists large files and looks for duplicates.
    func scanFiles() {
        guard !fileScanning else { return }
        fileScanning = true
        fileScanCount = 0
        duplicates = []
        let g = pathGuard
        let work = Task.detached(priority: .userInitiated) {
            await FileScan.scan(pathGuard: g) { n in
                Task { @MainActor [weak self] in if let self, self.fileScanning { self.fileScanCount = max(self.fileScanCount, n) } }
            }
        }
        fileTask = Task {
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            fileScanning = false
            guard !Task.isCancelled else { fileTask = nil; return }
            fileScan = result
            refreshLargeFiles()
            await findDuplicates(in: result.files)
            fileTask = nil
        }
    }

    func cancelFileScan() {
        fileTask?.cancel()
        fileScanning = false
        duplicatesLoading = false
    }

    func refreshLargeFiles() {
        guard let files = fileScan?.files else { return }
        let min = largeThreshold, g = pathGuard
        Task {
            largeFiles = await Task.detached(priority: .userInitiated) {
                LargeFiles.find(in: files, minBytes: min, pathGuard: g)
            }.value
        }
    }

    private func findDuplicates(in files: [ScannedFile]) async {
        duplicatesLoading = true
        duplicateHashed = 0
        let work = Task.detached(priority: .utility) {
            await DuplicateFinder.find(in: files) { n in
                Task { @MainActor [weak self] in self?.duplicateHashed = max(self?.duplicateHashed ?? 0, n) }
            }
        }
        let groups = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        if !Task.isCancelled { duplicates = groups }
        duplicatesLoading = false
    }

    /// Drops files that were moved to the Trash from the lists, without walking home again.
    private func forgetFiles(_ moved: Set<String>) {
        guard let scan = fileScan else { return }
        fileScan = FileScanResult(files: scan.files.filter { !moved.contains($0.path) }, complete: scan.complete, date: scan.date)
        largeFiles.removeAll { moved.contains($0.file.path) }
        duplicates = duplicates.compactMap { g in
            let left = g.copies.filter { !moved.contains($0.file.path) }
            return left.count > 1 ? DuplicateGroup(id: g.id, size: g.size, copies: DuplicateFinder.keeperFirst(left)) : nil
        }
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
