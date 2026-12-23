// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GitWorkspace",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "GitWorkspace", resources: [.process("Resources")]),
    ]
)
