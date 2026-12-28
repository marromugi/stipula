// swift-tools-version: 6.2
import PackageDescription

let concurrency: [SwiftSetting] = [.enableUpcomingFeature("NonisolatedNonsendingByDefault")]
let mainActor: [SwiftSetting] = concurrency + [.defaultIsolation(MainActor.self)]
let runtime: Target.Dependency = .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime")

let package = Package(
  name: "Stipula",
  defaultLocalization: "en",
  platforms: [.iOS(.v26), .macOS(.v26)],
  dependencies: [
    .package(url: "https://github.com/apple/swift-openapi-runtime", exact: "1.13.4"),
    .package(url: "https://github.com/apple/swift-openapi-urlsession", exact: "1.4.0"),
    .package(url: "https://github.com/apple/swift-http-types", exact: "1.9.0"),
    .package(url: "https://github.com/swiftlang/swift-markdown", exact: "0.9.0"),
  ],
  targets: [
    // Written by scripts/generate-client.
    .target(name: "ServerAPI", dependencies: [runtime], swiftSettings: concurrency),
    // What the app knows and does, without a screen, so that it is tested anywhere Swift runs.
    .target(
      name: "Stipula",
      dependencies: [
        "ServerAPI", runtime,
        .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
        .product(name: "HTTPTypes", package: "swift-http-types"),
        .product(name: "Markdown", package: "swift-markdown"),
      ],
      swiftSettings: mainActor),
    .testTarget(
      name: "StipulaTests",
      dependencies: ["Stipula", runtime, .product(name: "HTTPTypes", package: "swift-http-types")],
      swiftSettings: mainActor),
  ]
)

// Where the tests run without a Mac, there is no SwiftUI to build the screens with.
#if os(macOS)
  package.products.append(.library(name: "Screens", targets: ["Screens"]))
  package.targets.append(
    .target(
      name: "Screens", dependencies: ["Stipula"],
      resources: [
        .process("Localizable.xcstrings"), .process("Mist.metal"),
        // highlight.min.js of the npm package @highlightjs/cdn-assets, as it is, with its license.
        .process("HighlightJS"),
      ],
      swiftSettings: mainActor))
#endif
