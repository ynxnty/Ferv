// swift-tools-version: 6.0
import PackageDescription

// Target dependencies are checked against ADR 0005 by scripts/check-architecture.py.
let features = ["RepositoryFeature", "WorkItemFeature", "SessionFeature", "BoardFeature", "SettingsFeature"]
let clients = ["GitHubClient", "GitClient", "AgentClient", "Persistence"]

let package = Package(
    name: "FervKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "FervKit", targets: ["Domain", "DesignSystem"] + features + clients),
    ],
    targets: [
        .target(name: "Domain", resources: [.process("Resources")]),
        .target(name: "DesignSystem"),
        .testTarget(name: "DomainTests", dependencies: ["Domain"]),
        .testTarget(name: "PersistenceTests", dependencies: ["Domain", "Persistence"]),
        .testTarget(name: "SettingsFeatureTests", dependencies: ["Domain", "SettingsFeature"]),
        .testTarget(name: "AgentClientTests", dependencies: ["Domain", "AgentClient"]),
        .testTarget(name: "GitHubClientTests", dependencies: ["Domain", "GitHubClient"]),
        .testTarget(name: "GitClientTests", dependencies: ["Domain", "GitClient"]),
        .testTarget(name: "RepositoryFeatureTests", dependencies: ["Domain", "RepositoryFeature"]),
        .testTarget(name: "WorkItemFeatureTests", dependencies: ["Domain", "WorkItemFeature"]),
        .testTarget(name: "SessionFeatureTests", dependencies: ["Domain", "SessionFeature"]),
    ]
    + features.map { .target(name: $0, dependencies: ["Domain", "DesignSystem"]) }
    + clients.map { .target(name: $0, dependencies: ["Domain"]) }
)
