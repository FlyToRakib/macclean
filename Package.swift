// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MacClean",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "MacClean", targets: ["MacClean"]),
        .executable(name: "macclean-report", targets: ["macclean-report"]),
        .library(name: "MacCleanCore", targets: ["MacCleanCore"]),
    ],
    targets: [
        // All file-system logic and safety rules. No UI, no network.
        .target(name: "MacCleanCore"),
        // The SwiftUI app.
        .executableTarget(name: "MacClean", dependencies: ["MacCleanCore"]),
        // Read-only text report, used to compare the app's scan with the mac-clean shell script.
        .executableTarget(name: "macclean-report", dependencies: ["MacCleanCore"]),
        .testTarget(name: "MacCleanCoreTests", dependencies: ["MacCleanCore"]),
    ]
)
