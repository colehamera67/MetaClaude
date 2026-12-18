// swift-tools-version: 6.0
// Only used to test the non-UI logic (works on Linux too). The app compiles Core/Sources directly.
import PackageDescription

let package = Package(
  name: "Core",
  targets: [
    .target(name: "Core"),
    .testTarget(name: "CoreTests", dependencies: ["Core"]),
  ],
  swiftLanguageModes: [.v5]
)
