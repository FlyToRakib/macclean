import Foundation
import Testing
@testable import MacCleanCore

@Suite struct PathGuardTests {
    let fx: Fixture
    let g: PathGuard

    init() throws {
        fx = try Fixture()
        for d in ["Library/Caches/com.example", "Documents/sub", ".cache/node/corepack", ".cache/other",
                  "real/sub", "Projects/app", "Library/Logs"] { try fx.mkdir(d) }
        try fx.file("plain.txt")
        try fx.symlink("link", to: fx.path("real"))
        try fx.symlink("Library/Caches/escape", to: "/")
        g = fx.pathGuard(extra: [fx.path("Projects")])
    }

    func refusal(_ p: String) -> PathGuard.Refusal? {
        do { try g.checkFolder(p); return nil } catch let r as PathGuard.Refusal { return r } catch { return nil }
    }

    @Test func allowsAnOrdinaryFolderInsideHome() throws {
        #expect(try g.checkFolder(fx.path("Library/Caches")) == fx.path("Library/Caches"))
        #expect(try g.checkFolder(fx.path("Library/Caches") + "/") == fx.path("Library/Caches"))
        #expect(try g.checkFolder(fx.path("Library//Caches")) == fx.path("Library/Caches"))
    }

    @Test func refusesRelativePaths() {
        #expect(refusal("Library/Caches") == .notAbsolute)
        #expect(refusal("~/Library/Caches") == .notAbsolute)
        #expect(refusal("") == .notAbsolute)
    }

    @Test func refusesDotDot() {
        #expect(refusal(fx.path("Library/../Documents")) == .dotComponents)
        #expect(refusal(fx.path("Library/Caches/..")) == .dotComponents)
        #expect(refusal(fx.home + "/..") == .dotComponents)
        #expect(refusal(fx.path("Library/./Caches")) == .dotComponents)
        #expect(refusal(fx.path("a..b")) == .dotComponents)
    }

    @Test func refusesTheHomeFolderItself() {
        #expect(refusal(fx.home) == .isHome)
        #expect(refusal(fx.home + "/") == .isHome)
        #expect(refusal(fx.home.uppercased()) == .isHome)
    }

    @Test func refusesAnythingOutsideHome() {
        #expect(refusal("/") == .outsideHome)
        #expect(refusal("/tmp") == .outsideHome)
        #expect(refusal("/Users") == .outsideHome)
        #expect(refusal(fx.root) == .outsideHome)
        #expect(refusal(fx.home + "2") == .outsideHome)        // sibling with the same prefix
        #expect(refusal(fx.home + "2/Library") == .outsideHome)
    }

    @Test func refusesSymlinks() {
        #expect(refusal(fx.path("link")) == .symlink(fx.path("link")))
        #expect(refusal(fx.path("link/sub")) == .symlink(fx.path("link")))   // symlink on the way
        #expect(refusal(fx.path("Library/Caches/escape")) == .symlink(fx.path("Library/Caches/escape")))
    }

    @Test func refusesProtectedFoldersAndWhatsInside() {
        #expect(refusal(fx.path("Documents")) == .insideProtected(fx.path("Documents")))
        #expect(refusal(fx.path("Documents/sub")) == .insideProtected(fx.path("Documents")))
        #expect(refusal(fx.path(".cache/node/corepack")) == .insideProtected(fx.path(".cache/node/corepack")))
    }

    @Test func refusesFoldersThatContainAProtectedFolder() throws {
        #expect(refusal(fx.path(".cache")) == .containsProtected(fx.path(".cache/node/corepack")))
        #expect(refusal(fx.path(".cache/node")) == .containsProtected(fx.path(".cache/node/corepack")))
        if case .containsProtected = refusal(fx.path("Library")) {} else { Issue.record("~/Library contains protected folders") }
        #expect(try g.checkFolder(fx.path(".cache/other")) == fx.path(".cache/other"))
    }

    @Test func protectionIsCaseInsensitive() {
        #expect(refusal(fx.path("documents/sub")) == .insideProtected(fx.path("Documents")))
        #expect(refusal(fx.path("DOCUMENTS")) == .insideProtected(fx.path("Documents")))
    }

    @Test func userChosenProtectedFolders() {
        #expect(refusal(fx.path("Projects")) == .insideProtected(fx.path("Projects")))
        #expect(refusal(fx.path("Projects/app")) == .insideProtected(fx.path("Projects")))
    }

    @Test func protectedFolderGivenThroughASymlinkIsProtectedWhereItPoints() throws {
        let g2 = fx.pathGuard(extra: [fx.path("link")])   // link -> real
        #expect(throws: PathGuard.Refusal.insideProtected(fx.path("real"))) { try g2.checkFolder(fx.path("real/sub")) }
    }

    @Test func refusesMissingPathsAndFiles() {
        #expect(refusal(fx.path("nope")) == .notFound)
        #expect(refusal(fx.path("plain.txt")) == .notAFolder)
    }

    @Test func entriesMustBeInsideTheirItem() throws {
        let root = fx.path("Library/Caches")
        #expect(try g.checkEntry(root + "/com.example", within: root) == root + "/com.example")
        #expect(throws: PathGuard.Refusal.outsideItem) { try g.checkEntry(fx.path("Library/Logs"), within: root) }
        #expect(throws: PathGuard.Refusal.outsideItem) { try g.checkEntry(root, within: root) }
        #expect(throws: PathGuard.Refusal.symlink(root + "/escape")) { try g.checkEntry(root + "/escape", within: root) }
        #expect(throws: PathGuard.Refusal.dotComponents) { try g.checkEntry(root + "/../Logs", within: root) }
        #expect(throws: PathGuard.Refusal.insideProtected(fx.path("Documents"))) {
            try g.checkEntry(fx.path("Documents/sub"), within: fx.path("Documents"))
        }
    }

    @Test func homeIsResolved() {
        // The fixture lives under /var/folders, which is a symlink to /private/var.
        #expect(g.home == PathGuard.resolve(fx.home))
        #expect(!g.home.hasPrefix("/var/"))
    }
}
