// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Halo",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Halo", path: "Sources/Halo"),
        // Tiny Foundation-only command Claude Code hooks run; forwards the event to Halo.
        .executableTarget(name: "HaloHook", path: "Sources/HaloHook"),
    ]
)
