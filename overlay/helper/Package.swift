// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "SprintShiftOverlay",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "OverlayRules"),
        .executableTarget(name: "SprintShiftOverlay", dependencies: ["OverlayRules"]),
        .testTarget(name: "OverlayRulesTests", dependencies: ["OverlayRules"])
    ]
)
