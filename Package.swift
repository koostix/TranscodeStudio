// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TranscodeStudio",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "TranscodeCore",
            targets: ["TranscodeCore"]
        ),
        .executable(
            name: "transcode",
            targets: ["TranscodeCLI"]
        ),
        .executable(
            name: "transcode-at-helper",
            targets: ["TranscodeATHelper"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0")
    ],
    targets: [
        .systemLibrary(
            name: "CTagLibPkg",
            path: "TranscodeCore/Sources/CTagLibPkg",
            pkgConfig: "taglib",
            providers: [
                .brew(["taglib"])
            ]
        ),
        .target(
            name: "CTagLibBridge",
            dependencies: ["CTagLibPkg"],
            path: "TranscodeCore/Sources/CTagLibBridge",
            publicHeadersPath: "include",
            cxxSettings: [
                .headerSearchPath("include")
            ]
        ),
        .target(
            name: "TranscodeCore",
            dependencies: ["CTagLibBridge"],
            path: "TranscodeCore/Sources/TranscodeCore",
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreServices"),
                .linkedFramework("Security"),
                .linkedFramework("iTunesLibrary")
            ]
        ),
        .executableTarget(
            name: "TranscodeATHelper",
            path: "TranscodeCore/Sources/TranscodeATHelper",
            linkerSettings: [
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreFoundation")
            ]
        ),
        .executableTarget(
            name: "TranscodeCLI",
            dependencies: [
                "TranscodeCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser")
            ],
            path: "transcode-cli/Sources/TranscodeCLI"
        ),
        .testTarget(
            name: "TranscodeCoreTests",
            dependencies: ["TranscodeCore"],
            path: "Tests/TranscodeCoreTests"
        ),
        .testTarget(
            name: "TranscodeIntegrationTests",
            dependencies: ["TranscodeCore"],
            path: "Tests/TranscodeIntegrationTests"
        )
    ],
    cxxLanguageStandard: .cxx17
)
