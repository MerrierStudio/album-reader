// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AlbumReader",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "AlbumReader"),
        .testTarget(name: "AlbumReaderTests", dependencies: ["AlbumReader"])
    ]
)
