// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "metal-frame-pacing-bench",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "FramePacingBench", targets: ["FramePacingBench"])
    ],
    targets: [
        .executableTarget(
            name: "FramePacingBench",
            resources: [
                .process("Shaders.metal")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Metal"),
                .linkedFramework("QuartzCore")
            ]
        )
    ]
)
