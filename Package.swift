// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AIPlate",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AIPlate", path: "Sources/AIPlate")
    ]
)
