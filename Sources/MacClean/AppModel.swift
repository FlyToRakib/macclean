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
                              protectedPaths: PathGuard.defaultProtected(home: FileManager.default.homeDirectoryForCurrentUser.path) + extra)
        history = historyStore.load()
        refreshDisk()
        refreshAccess()

        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshInUse() }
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
        pathGuard = PathGuard(home: URL(fileURLWithPath: home), protectedPaths: defaultProtected + userProtected)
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
