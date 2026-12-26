// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "bonfire",
  platforms: [.macOS(.v15)],
  products: [.executable(name: "bonfire", targets: ["bonfire"])],
  targets: [
    .target(name: "BonfireCore"),
    .executableTarget(name: "bonfire", dependencies: ["BonfireCore"]),
    // The real command with fake sensors and no heat, for the terminal tests.
    .executableTarget(
      name: "FakeBonfire", dependencies: ["BonfireCore"], path: "tests/FakeBonfire"),
    .testTarget(
      name: "BonfireCoreTests", dependencies: ["BonfireCore", "FakeBonfire"],
      path: "tests/BonfireCoreTests"),
  ]
)
