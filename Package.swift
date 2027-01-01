// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MoleDesktop",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "MoleDesktopCore",
            targets: ["MoleDesktopCore"]
        ),
        .executable(
            name: "MoleDesktop",
            targets: ["MoleDesktop"]
        )
    ],
    targets: [
        .target(
            name: "CMoleAudioDSP",
            path: "Sources/CMoleAudioDSP",
            publicHeadersPath: "include"
        ),
        .target(
            name: "MoleDesktopCore",
            dependencies: ["CMoleAudioDSP"],
            path: "Sources/MoleDesktopCore",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreWLAN"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("IOBluetooth"),
                .linkedFramework("CoreBluetooth")
            ]
        ),
        .executableTarget(
            name: "MoleDesktop",
            dependencies: ["MoleDesktopCore"],
            path: "Sources/MoleDesktop"
        ),
        .testTarget(
            name: "MoleDesktopTests",
            dependencies: ["MoleDesktopCore"],
            path: "Tests/MoleDesktopTests"
        )
    ]
)
