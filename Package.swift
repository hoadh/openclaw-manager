// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OpenClawManager",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "OpenClawManager",
            path: "OpenClawManager",
            exclude: ["Info.plist"]
        ),
        .testTarget(
            name: "OpenClawManagerTests",
            dependencies: ["OpenClawManager"],
            path: "OpenClawManagerTests"
        )
    ]
)
