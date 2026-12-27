// swift-tools-version: 6.2
import PackageDescription

// Only holds the version of the generator, so that the app does not build it.
let package = Package(
  name: "client-generator",
  platforms: [.macOS(.v15)],
  dependencies: [.package(url: "https://github.com/apple/swift-openapi-generator", exact: "1.14.4")]
)
