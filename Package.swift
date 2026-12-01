// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ShotLink",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "ShotLink",
            path: "Sources/ShotLink"
        )
    ],
    swiftLanguageModes: [.v5]
)
