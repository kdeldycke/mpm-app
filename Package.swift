// swift-tools-version: 6.0
import Foundation
import PackageDescription

// The Command Line Tools toolchain ships Testing.framework outside the layout
// SwiftPM probes, leaving `import Testing` broken on machines without full
// Xcode. Wire it up manually when that layout is detected; this is a no-op
// under Xcode toolchains (CI included).
let cltFrameworks = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
let cltTestingPlugins = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
// Testing.framework resolves @rpath/lib_TestingInterop.dylib from here.
let cltTestingLibs = "/Library/Developer/CommandLineTools/Library/Developer/usr/lib"
var testingSwiftSettings: [SwiftSetting] = []
var testingLinkerSettings: [LinkerSetting] = []
if FileManager.default.fileExists(atPath: cltFrameworks + "/Testing.framework") {
    testingSwiftSettings.append(.unsafeFlags(["-F", cltFrameworks, "-plugin-path", cltTestingPlugins]))
    testingLinkerSettings.append(
        .unsafeFlags([
            "-F", cltFrameworks,
            "-Xlinker", "-rpath", "-Xlinker", cltFrameworks,
            "-Xlinker", "-rpath", "-Xlinker", cltTestingLibs,
        ]))
}

// Language mode v5 for now: the Swift 6 strict-concurrency migration waits
// for the runner layer to settle (BrewUI runs strict mode with warnings as
// errors).
let package = Package(
    name: "mpm-app",
    platforms: [
        // The state of the app uses `@Observable`, new in macOS 14.
        .macOS(.v14)
    ],
    dependencies: [
        // Sparkle updates the app in place. SwiftPM has no release-age cooldown,
        // and neither repomatic nor a bot of this repository bumps this file: the
        // maintainer moves the exact pin by hand, to a release older than the
        // `exclude-newer` cooldown of `pyproject.toml`.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")
    ],
    targets: [
        .executableTarget(
            name: "mpm-app",
            dependencies: [
                "MPMKit",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .target(
            name: "MPMKit",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ]
        ),
        .testTarget(
            name: "MPMKitTests",
            dependencies: ["MPMKit"],
            resources: [
                .copy("Fixtures")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ] + testingSwiftSettings,
            linkerSettings: testingLinkerSettings
        ),
    ]
)
