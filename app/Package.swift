// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GuguDogMushroom",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "GuguDogMushroom",
            path: "Sources/GuguDogMushroom"
        )
    ]
)
