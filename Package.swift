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
            name: "MoleDesktopCore",
            path: "Sources/MoleDesktopCore",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("AppKit")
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
