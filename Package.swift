// swift-tools-version: 6.1
// VoxaTV's AetherEngine 7.87.0 source distribution, base product only.
// See UPSTREAM.md and LICENSE for upstream, local changes and redistribution.
import PackageDescription

let package = Package(
    name: "AetherEngine",
    platforms: [.iOS("17.4"), .tvOS("17.4"), .macOS("14.4")],
    products: [.library(name: "AetherEngine", targets: ["AetherEngine"])],
    dependencies: [
        .package(url: "https://github.com/superuser404notfound/FFmpegBuild", exact: "4.4.0"),
        .package(url: "https://github.com/superuser404notfound/LibDovi", exact: "2.3.0")
    ],
    targets: [
        .target(
            name: "AetherEngine",
            dependencies: [
                .product(name: "AetherFFmpegBuild", package: "FFmpegBuild"),
                .product(name: "Dovi", package: "LibDovi")
            ],
            resources: [.copy("Resources/silent-atmos.mp4"), .copy("Resources/PrivacyInfo.xcprivacy")],
            linkerSettings: [
                .linkedFramework("AVFoundation"), .linkedFramework("AVKit"),
                .linkedFramework("CoreMedia"), .linkedFramework("CoreVideo"),
                .linkedFramework("VideoToolbox"), .linkedFramework("AudioToolbox")
            ]
        )
    ]
)
