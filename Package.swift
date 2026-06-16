// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MFSyncKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MFSyncKit", targets: ["MFSyncKit"]),
        .executable(name: "mfsync", targets: ["mfsync"]),
    ],
    targets: [
        .target(name: "MFSyncKit"),
        .executableTarget(name: "mfsync", dependencies: ["MFSyncKit"]),
        .testTarget(
            name: "MFSyncKitTests",
            dependencies: ["MFSyncKit"]
        ),
    ]
)
