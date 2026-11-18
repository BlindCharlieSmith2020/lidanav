// swift-tools-version:5.9
// LidanavCore holds the pure, platform-independent logic (depth sampling,
// distance-to-haptic mapping, drop-off detection). It has no ARKit or UIKit
// dependencies so its tests run on Linux, macOS and in CI.
import PackageDescription

let package = Package(
    name: "LidanavCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [
        .library(name: "LidanavCore", targets: ["LidanavCore"])
    ],
    targets: [
        .target(name: "LidanavCore", path: "Sources/LidanavCore"),
        .testTarget(name: "LidanavCoreTests", dependencies: ["LidanavCore"], path: "Tests/LidanavCoreTests")
    ]
)
