// swift-tools-version: 6.4

import PackageDescription

let package = Package(
    name: "Leap",
    platforms: [.macOS(.v27)],
    products: [.library(name: "LeapCore", targets: ["LeapCore"])],
    targets: [
        // Pure, testable logic with no dependency on live accessibility state. The app
        // itself (Sources/Leap) is built by Xcode from project.yml.
        .target(name: "LeapCore"),
        .testTarget(name: "LeapCoreTests", dependencies: ["LeapCore"]),
    ]
)
