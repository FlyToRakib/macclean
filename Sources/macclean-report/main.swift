// Read-only report in the same layout as `mac-clean` (scan), for comparing the two.
// Changes nothing.
import Foundation
import MacCleanCore

let homeURL = FileManager.default.homeDirectoryForCurrentUser
let guardrail = PathGuard(home: homeURL, protectedPaths: PathGuard.defaultProtected(home: homeURL.path))
let scanner = Scanner(pathGuard: guardrail)
func f(_ b: Int64) -> String { let t = Format.scriptStyle(b); return String(repeating: " ", count: max(0, 7 - t.count)) + t }

let sem = DispatchSemaphore(value: 0)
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
