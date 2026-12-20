// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StatusTrio",
    defaultLocalization: "en",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "StatusTrioAirPodsHelper", targets: ["StatusTrioAirPodsHelper"]),
        .library(name: "AirPodsAudioContext", type: .dynamic, targets: ["AirPodsAudioContext"]),
        .executable(name: "StatusTrio", targets: ["StatusTrio"]),
        .library(name: "StatusTrioCore", type: .dynamic, targets: ["StatusTrioCore"]),
    ],
    targets: [
        .executableTarget(name: "StatusTrioAirPodsHelper", linkerSettings: [.linkedFramework("Foundation"), .linkedFramework("CoreAudio"), .linkedFramework("Security")]),
        .target(name: "AirPodsAudioContext", exclude: ["LICENSE"], publicHeadersPath: "include", linkerSettings: [.linkedFramework("CoreFoundation"), .linkedFramework("Security")]),
        .target(name: "PanelPowerRPC", publicHeadersPath: "include"),
        .target(
            name: "StatusTrioCore",
            dependencies: [
                "DDCPrivateAPI", "PanelPowerRPC", "PowerUIPrivateAPI"
            ],
            path: "Sources/StatusTrioCore",
            resources: [.process("Resources")],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("CoreLocation"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreDisplay"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("Network"),
                .linkedFramework("Security"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SystemConfiguration"),
                // IOReport (private system stub) for estimated CPU cluster frequency.
                .linkedLibrary("IOReport")
            ]
        ),
        .target(
            name: "DDCPrivateAPI",
            path: "Sources/DDCPrivateAPI",
            publicHeadersPath: "include"
        ),
        .target(
            name: "PowerUIPrivateAPI",
            path: "Sources/PowerUIPrivateAPI",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "StatusTrio",
            dependencies: ["StatusTrioCore"],
            path: "Sources/StatusTrio"
        ),
        .testTarget(
            name: "StatusTrioCoreTests",
            dependencies: ["StatusTrioCore"],
            path: "Tests/StatusTrioCoreTests"
        ),
    ]
)
