import Foundation
// swift-tools-version: 6.2
import PackageDescription

let plugin =
  "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib"
let cltFlags: [SwiftSetting] =
  FileManager.default.fileExists(atPath: plugin)
    && ProcessInfo.processInfo.environment["DEVELOPER_DIR"] == nil
  ? [.unsafeFlags(["-Xfrontend", "-load-plugin-library", "-Xfrontend", plugin])] : []

let package = Package(
  name: "Maculity", platforms: [.macOS(.v26)],
  targets: [
    .executableTarget(name: "Maculity"),
    .testTarget(name: "MaculityTests", dependencies: ["Maculity"], swiftSettings: cltFlags),
  ], swiftLanguageModes: [.v5])
