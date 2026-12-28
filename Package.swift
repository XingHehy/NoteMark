// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NoteMark",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "NoteMark", targets: ["NoteMark"])],
    targets: [
        .executableTarget(
            name: "NoteMark",
            path: "Sources/NoteMark"
        ),
        .testTarget(
            name: "NoteMarkTests",
            dependencies: ["NoteMark"]
        )
    ]
)
