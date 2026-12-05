// swift-tools-version: 6.2
import PackageDescription

// Applied to every first-party target. Swift 6 language mode makes strict concurrency
// checking non-negotiable rather than a warning tier, and warnings-as-errors mirrors the
// Windows repo's `-warnaserror` build so drift can't accumulate quietly.
let strict: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("ExistentialAny"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "LightWeaver",
    platforms: [
        // D1: macOS 26 floor, Apple Silicon only.
        .macOS("26.0"),
    ],
    products: [
        .library(name: "LightWeaverCore", targets: ["LightWeaverCore"]),
        .library(name: "LightWeaverPlayer", targets: ["LightWeaverPlayer"]),
        .library(name: "LightWeaverUI", targets: ["LightWeaverUI"]),
        .executable(name: "lightweaver-playback-probe", targets: ["LightWeaverPlaybackProbe"]),
        .executable(name: "lightweaver-server-probe", targets: ["LightWeaverServerProbe"]),
        .executable(name: "lightweaver-test-credentials", targets: ["LightWeaverTestCredentials"]),
    ],
    dependencies: [
        // D10: transport and DTO models come from the SDK; the behavior layer is
        // hand-ported on top of it.
        .package(url: "https://github.com/jellyfin/jellyfin-sdk-swift", exact: "3.3.0"),
    ],
    targets: [
        // Built by `make mpv`, not fetched. A dynamic libmpv is what makes LightWeaver's
        // own licensing free of LGPLv3 §4(d)(1) obligations — see Vendor/mpv/README.md.
        .binaryTarget(
            name: "Libmpv",
            path: "Vendor/mpv/artifacts/Libmpv.xcframework"
        ),

        // The only target permitted to import Libmpv. Keeping the C API behind this
        // boundary is what makes the linkage strategy a build-graph concern instead of a
        // codebase-wide one.
        .target(
            name: "MpvCore",
            dependencies: ["Libmpv"],
            swiftSettings: strict
        ),

        .target(
            name: "LightWeaverCore",
            dependencies: [
                .product(name: "JellyfinAPI", package: "jellyfin-sdk-swift"),
            ],
            swiftSettings: strict
        ),

        .target(
            name: "LightWeaverPlayer",
            dependencies: ["LightWeaverCore", "MpvCore"],
            swiftSettings: strict
        ),

        .target(
            name: "LightWeaverUI",
            dependencies: ["LightWeaverCore", "LightWeaverPlayer"],
            resources: [
                .copy("Resources/FontLicenses"),
                .copy("Resources/Fonts"),
            ],
            swiftSettings: strict
        ),

        .executableTarget(
            name: "LightWeaverTestCredentials",
            dependencies: ["LightWeaverCore"],
            path: "Verification/TestCredentials",
            swiftSettings: strict
        ),

        .executableTarget(
            name: "LightWeaverServerProbe",
            dependencies: ["LightWeaverCore"],
            path: "Verification/ServerProbe",
            swiftSettings: strict
        ),

        .executableTarget(
            name: "LightWeaverPlaybackProbe",
            dependencies: ["LightWeaverUI", "LightWeaverPlayer", "LightWeaverCore"],
            path: "Verification/PlaybackProbe",
            swiftSettings: strict
        ),

        // Tier 1 of the dual-tier harness: in-memory, no windows, no input focus.
        // Always safe to run unattended. See AGENTS.md §1.
        .testTarget(
            name: "LightWeaverCoreTests",
            dependencies: ["LightWeaverCore"],
            swiftSettings: strict
        ),
        .testTarget(
            name: "MpvCoreTests",
            dependencies: ["MpvCore"],
            swiftSettings: strict
        ),
        .testTarget(
            name: "LightWeaverPlayerTests",
            dependencies: ["LightWeaverPlayer"],
            swiftSettings: strict
        ),
        // Named "Component", not "UI", so it can never be confused with the on-screen
        // XCUITest suite that AGENTS.md §1 gates behind explicit confirmation.
        // LightWeaverUIAutomationTests is declared in the Xcode project only.
        .testTarget(
            name: "LightWeaverUIComponentTests",
            dependencies: ["LightWeaverUI"],
            swiftSettings: strict
        ),
    ]
)
