// Read-only report in the same layout as `mac-clean` (scan), for comparing the two.
// Changes nothing.
import Foundation
import MacCleanCore

let homeURL = FileManager.default.homeDirectoryForCurrentUser
let guardrail = PathGuard.standard(home: homeURL)
let scanner = Scanner(pathGuard: guardrail)
func f(_ b: Int64) -> String { let t = Format.scriptStyle(b); return String(repeating: " ", count: max(0, 7 - t.count)) + t }

let sem = DispatchSemaphore(value: 0)

// `macclean-report --login`: launch agents and daemons. Read-only.
if CommandLine.arguments.contains("--login") {
    Task {
        let home = guardrail.home
        let apps = await AppInventory.scan(roots: AppInventory.defaultRoots(home: home))
        let jobs = LoginItems.scan(folders: LoginItems.folders(home: home), apps: apps, loaded: LoginItems.loadedLabels())
        for j in jobs {
            var tags: [String] = [j.scope.rawValue]
            if j.programMissing { tags.append("program is gone") }
            if j.loaded == true { tags.append(j.lastExitStatus == nil ? "running" : "exit \(j.lastExitStatus!)") }
            if j.runAtLoad { tags.append("at login") }
            if j.keepAlive { tags.append("always") }
            if j.scheduled { tags.append("scheduled") }
            print("  \(j.displayName)  [\(tags.joined(separator: ", "))]  \(Format.tilde(j.plistPath))")
        }
        sem.signal()
    }
    sem.wait()
    exit(0)
}

// `macclean-report --apple`: Apple's own data and how to reduce it. Read-only.
if CommandLine.arguments.contains("--apple") {
    Task {
        let guides = AppleData.guides(home: guardrail.home)
        let purgeable = DiskSpace.forVolume(of: guardrail.home)?.purgeable ?? 0
        let m = await AppleData.measureAll(guides, purgeable: purgeable)
        for g in guides {
            guard let x = m[g.kind] else { continue }
            let size = x.found ? f(x.bytes) + (x.complete ? " " : "+") : "      -"
            print("  \(size)  \(g.title)\(x.detail.map { " (\($0))" } ?? "")\(x.found ? "" : " [not on this Mac\(g.needsFullDiskAccess ? " or needs Full Disk Access" : "")]")")
        }
        sem.signal()
    }
    sem.wait()
    exit(0)
}

// `macclean-report --files`: large files and duplicates in home. Read-only.
if CommandLine.arguments.contains("--files") {
    Task {
        let start = Date()
        let scan = await FileScan.scan(pathGuard: guardrail)
        print("Files of 1 MB or more: \(scan.files.count) in \(String(format: "%.1f", Date().timeIntervalSince(start))) s\(scan.complete ? "" : " (some folders unreadable)")")
        let large = LargeFiles.find(in: scan.files, minBytes: 100 * 1024 * 1024, pathGuard: guardrail)
        print("\nLarge files (100 MB+): \(large.count)")
        for l in large.prefix(15) {
            print("  \(f(l.file.allocated))  \(l.file.kind.rawValue)\(l.isUnused(days: 90) ? " [unused]" : "")\(l.inPersonalFolder ? " [personal]" : "")  \(Format.tilde(l.file.path))")
        }
        let t = Date()
        let dups = await DuplicateFinder.find(in: scan.files)
        let total = dups.reduce(Int64(0)) { $0 + $1.reclaimable }
        print("\nDuplicate groups: \(dups.count), \(Format.bytes(total)) in extra copies (\(String(format: "%.1f", Date().timeIntervalSince(t))) s)")
        for g in dups.prefix(10) {
            print("  \(f(g.reclaimable))  \(g.copies.count) copies of \(g.suggestedKeeper.file.name)")
            for c in g.copies { print("          \(c.id == g.suggestedKeeper.id ? "keep" : "    ")  \(f(c.privateBytes)) private  \(Format.tilde(c.file.path))") }
        }
        sem.signal()
    }
    sem.wait()
    exit(0)
}

// `macclean-report --apps`: installed apps, what MacClean would refuse, and leftovers.
if CommandLine.arguments.contains("--apps") {
    Task {
        let home = guardrail.home
        let appsGuard = PathGuard.standard(home: homeURL, extraRoots: PathGuard.applicationRoots)
        let apps = await AppInventory.scan(roots: AppInventory.defaultRoots(home: home))
        let running = RunningApps()
        print("Apps (\(apps.count)):")
        for a in apps {
            let data = AppFootprint.find(for: a, home: home, installed: apps)
            let dataBytes = data.reduce(0) { $0 + $1.bytes }
            var line = "  \(f(a.bytes)) +\(f(dataBytes)) data  \(a.name)"
            if a.isAppStore { line += " [App Store]" }
            if let d = a.lastUsed { line += " (last used \(d.formatted(date: .abbreviated, time: .omitted)))" }
            print(line)
            if let r = AppRemoval.refusal(for: a, pathGuard: appsGuard, running: running) { print("        refused: \(r)") }
            for d in data.prefix(4) { print("        \(f(d.bytes))  \(d.kind) [\(d.match.rawValue)]  \(Format.tilde(d.path))") }
        }
        let leftovers = AppLeftovers.find(home: home, installedIDs: Set(apps.compactMap(\.bundleID)))
        print("\nPossible leftovers (\(leftovers.count)):")
        for g in leftovers.prefix(25) { print("  \(f(g.bytes))  \(g.bundleID)  (\(g.items.map(\.kind).joined(separator: ", ")))") }
        sem.signal()
    }
    sem.wait()
    exit(0)
}

// `macclean-report --storage`: the storage map's categories and biggest folders.
if CommandLine.arguments.contains("--storage") {
    Task {
        let home = guardrail.home
        var o = StorageTreeOptions()
        o.pinned = StorageCategories.pinnedPaths(home: home)
        let start = Date()
        guard let map = await StorageScanner(roots: StorageScanner.defaultRoots(home: home), options: o).scan() else {
            print("cancelled"); exit(1)
        }
        let secs = Date().timeIntervalSince(start)
        if let d = map.disk {
            print("Disk: \(Format.bytes(d.used)) used, \(Format.bytes(d.available)) free, \(Format.bytes(d.purgeable)) more macOS can free")
        }
        let items = map.roots.reduce(0) { $0 + $1.itemCount }
        print("Scanned \(items) items in \(String(format: "%.1f", secs)) s\(map.complete ? "" : " (some folders unreadable)")\n")
        for c in StorageCategories.compute(map, home: home) {
            print("  \(f(c.bytes))  \(c.title)\(c.complete ? "" : " (or more)")")
        }
        for r in map.roots {
            print("\nBiggest in \(Format.tilde(r.path)):")
            for c in r.children.prefix(10) { print("  \(f(c.bytes))  \(c.name)") }
        }
        sem.signal()
    }
    sem.wait()
    exit(0)
}

Task {
    if let d = DiskSpace.forVolume(of: guardrail.home) {
        print("Disk: \(Format.bytes(d.available)) free of \(Format.bytes(d.total))")
    }
    print("Full Disk Access: \(FullDiskAccess.status())")
    print("\nSAFE to clear (rebuilds itself):")
    var total: Int64 = 0
    for s in await scanner.scanSafeItems() where s.size.bytes > 1024 * 1024 {
        total += s.size.bytes
        var line = "  \(f(s.size.bytes))  \(s.item.label)"
        if s.inUse { line += "   (in use: its app is running, will be skipped)" }
        if !s.size.complete { line += "   (some files unreadable)" }
        if let r = s.refusal { line += "   (\(r))" }
        print(line)
    }
    print("  -------")
    print("  \(f(total))  total")

    let r = await scanner.scanReview()
    print("\nREVIEW yourself (reported only, never deleted):")
    for i in r.folders { print("  \(f(i.bytes))  \(Format.tilde(i.path))") }
    print("\n  Biggest app data folders (~/Library/Application Support):")
    for i in r.appData { print("  \(f(i.bytes))  \(Format.tilde(i.path))") }
    print("\n  Files over 1 GB outside ~/Library:")
    for i in r.largeFiles { print("  \(f(i.bytes))  \(Format.tilde(i.path))") }
    print("\n  node_modules not changed in 90+ days:")
    for i in r.oldNodeModules { print("  \(f(i.bytes))  \(Format.tilde(i.path))") }
    if r.localSnapshots > 0 { print("\n  Time Machine local snapshots: \(r.localSnapshots)") }
    if !r.trashReadable { print("\n  (Trash size hidden: needs Full Disk Access.)") }
    sem.signal()
}
sem.wait()
