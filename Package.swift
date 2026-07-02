// swift-tools-version: 6.0
import PackageDescription

// UtterMutter — on-device push-to-talk dictation for macOS.
//
// Built as a Swift Package executable so it compiles with the command-line
// Swift toolchain (`swift build`) — no full Xcode / .xcodeproj required.
// `build_app.sh` wraps the built binary into a signed UtterMutter.app bundle.
let package = Package(
    name: "UtterMutter",
    platforms: [
        .macOS(.v14)  // FluidAudio requires macOS 14 (Sonoma) or later.
    ],
    dependencies: [
        // Parakeet TDT ASR on the Apple Neural Engine. Pinned to the 0.15.x
        // line — the public API (loadModels / transcribe(_:decoderState:))
        // this app targets was verified against v0.15.4.
        .package(url: "https://github.com/FluidInference/FluidAudio.git", .upToNextMinor(from: "0.15.4"))
    ],
    targets: [
        .executableTarget(
            name: "UtterMutter",
            dependencies: [
                .product(name: "FluidAudio", package: "FluidAudio")
            ],
            path: "Sources",
            // Swift 5 language mode: this app leans on @MainActor UI code and
            // global NSEvent monitor callbacks whose capture patterns predate
            // Swift 6's strict concurrency checking.
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        // Headless verifier: `swift run UtterMutterVerify <audio-file>` runs a file
        // through the exact Parakeet path the app uses, for testing the ASR
        // pipeline without a mic / GUI.
        .executableTarget(
            name: "UtterMutterVerify",
            dependencies: [
                .product(name: "FluidAudio", package: "FluidAudio")
            ],
            path: "Verify",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        )
    ]
)
