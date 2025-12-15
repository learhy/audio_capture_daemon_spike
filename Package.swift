// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "AudioCapture",
    platforms: [
        .macOS(.v13)  // ScreenCaptureKit requires macOS 13+
    ],
    products: [
        .executable(
            name: "audiocapture",
            targets: ["AudioCapture"]
        )
    ],
    targets: [
        .executableTarget(
            name: "AudioCapture",
            path: "Sources"
        ),
        .testTarget(
            name: "AudioCaptureTests",
            dependencies: ["AudioCapture"],
            path: "Tests/AudioCaptureTests"
        )
    ]
)
