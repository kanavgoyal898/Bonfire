// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "bonfire",
  platforms: [.macOS(.v15)],
  targets: [
    .target(name: "BonfireCore"),
    .testTarget(
      name: "BonfireCoreTests", dependencies: ["BonfireCore"], path: "tests/BonfireCoreTests"),
  ]
)
