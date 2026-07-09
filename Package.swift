// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Screenshots",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Screenshots",
            path: "Sources/Screenshots"
        )
    ]
)
