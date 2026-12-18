// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "KyuobAudio", platforms: [.macOS(.v15)],
  products: [
    .executable(name: "kyuob-audio", targets: ["AudioCLI"]),
    .library(name: "KyuobAudio", targets: ["KyuobAudio"]),
  ],
  dependencies: [.package(path: "../lyricsplice")],
  targets: [
    .target(
      name: "KyuobAudio", dependencies: [.product(name: "LyricSplice", package: "lyricsplice")]),
    .executableTarget(
      name: "AudioCLI",
      dependencies: ["KyuobAudio", .product(name: "LyricSplice", package: "lyricsplice")]),
    .testTarget(name: "AudioTests", dependencies: ["KyuobAudio"]),
  ])
