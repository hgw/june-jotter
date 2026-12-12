// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JuneJotter",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "JuneJotter",
            path: "Sources/JuneJotter",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Vision"),
            ]
        ),
        .testTarget(
            name: "JuneJotterTests",
            dependencies: ["JuneJotter"],
            path: "Tests/JuneJotterTests"
        ),
    ]
)
