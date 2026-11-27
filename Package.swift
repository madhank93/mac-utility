// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MacUtility",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MacUtility",
            path: "Sources/MacUtility",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "MacUtilityTests",
            dependencies: ["MacUtility"],
            path: "Tests/MacUtilityTests",
            swiftSettings: [
                .swiftLanguageMode(.v5),
                // Command Line Tools ship the Swift Testing macro plugin but SwiftPM doesn't load it.
                .unsafeFlags(["-plugin-path", "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"]),
            ]
        ),
    ]
)
