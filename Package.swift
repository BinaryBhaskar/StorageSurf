// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "StorageSurf",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "StorageSurf",
            path: "Sources/StorageSurf"
        ),
        .testTarget(
            name: "StorageSurfTests",
            dependencies: ["StorageSurf"],
            path: "Tests/StorageSurfTests"
        )
    ]
)
