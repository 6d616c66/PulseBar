// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "PulseBar",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "PulseBarCore", targets: ["PulseBarCore"]),
        .executable(name: "PulseBar", targets: ["PulseBar"])
    ],
    targets: [
        .target(
            name: "PulseBarCore",
            path: "Sources/PulseBar",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "PulseBar",
            dependencies: ["PulseBarCore"],
            path: "Sources/PulseBarApp"
        ),
        .testTarget(
            name: "PulseBarTests",
            dependencies: ["PulseBarCore"],
            path: "Tests/PulseBarTests"
        )
    ]
)
