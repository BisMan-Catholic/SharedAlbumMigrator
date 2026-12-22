// swift-tools-version: 6.0
import PackageDescription

// Platform-neutral logic for Shared Album Migrator: fingerprints, matching,
// duplicate detection, planning and reports. No PhotoKit here, so it builds
// and tests on any platform with `swift test`.
let package = Package(
    name: "MigratorCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MigratorCore", targets: ["MigratorCore"]),
    ],
    targets: [
        .target(name: "MigratorCore"),
        .testTarget(name: "MigratorCoreTests", dependencies: ["MigratorCore"]),
    ]
)
