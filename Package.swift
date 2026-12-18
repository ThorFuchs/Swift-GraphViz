// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import Foundation
import PackageDescription

// The Rust bridge is a prebuilt XCFramework, prelinked to export only its C API.
// Apps resolve the release asset below. Contributors build it locally with
// `Scripts/build-xcframework.sh`; a local build in Artifacts/ takes precedence.
// `Scripts/set-bridge-release.py` updates the release and checksum.
let bridgeRelease = "bridge-v0.1.0"
let bridgeChecksum = "a825289276e444c549a8c95b9a8c70fb081ebb63db2579a17a4e6cdd3aa5346e"

let localBridge = "Artifacts/CGraphVizBridge.xcframework"
let bridge: Target = FileManager.default.fileExists(atPath: Context.packageDirectory + "/" + localBridge)
    ? .binaryTarget(name: "CGraphVizBridge", path: localBridge)
    : .binaryTarget(
        name: "CGraphVizBridge",
        url: "https://github.com/ThorFuchs/Swift-GraphViz/releases/download/\(bridgeRelease)/CGraphVizBridge.xcframework.zip",
        checksum: bridgeChecksum
    )

let package = Package(
    name: "Swift-GraphViz",
    // visionOS needs Rust's standard library built from source (a tier 3 target).
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "GraphViz", targets: ["GraphViz"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ThorFuchs/Swift-DiagramKit.git", from: "0.1.0"),
        .package(url: "https://github.com/ThorFuchs/Swift-VectorKit.git", from: "0.1.0"),
    ],
    targets: [
        bridge,
        .target(name: "GraphViz", dependencies: [
            "CGraphVizBridge",
            .product(name: "VectorKit", package: "Swift-VectorKit"),
            .product(name: "DiagramKitVector", package: "Swift-DiagramKit"),
        ]),
        .testTarget(name: "GraphVizTests", dependencies: ["GraphViz"]),
    ],
    swiftLanguageModes: [.v6]
)
