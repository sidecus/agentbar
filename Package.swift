// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AgentBar",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "AgentBar"),
        .testTarget(name: "AgentBarTests", dependencies: ["AgentBar"])
    ]
)
