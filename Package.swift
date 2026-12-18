// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "LoopbackMic",
    platforms: [.macOS("26.0")],
    targets: [
        .executableTarget(
            name: "LoopbackMic",
            path: "Sources/LoopbackMic",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [
                .linkedFramework("CoreAudio"),
                .linkedFramework("AppKit"),
                .linkedFramework("Accelerate"),
            ]
        ),
        .testTarget(
            name: "LoopbackMicTests",
            dependencies: ["LoopbackMic"],
            path: "Tests/LoopbackMicTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
