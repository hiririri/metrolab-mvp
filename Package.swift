// swift-tools-version: 6.0

import PackageDescription

// SwiftBuild via xtool needs the SDK version passed separately from the deployment target.
let iosLinkerSettings: [LinkerSetting]
if let sdkVersion = Context.environment["METROSCOPE_IOS_SDK_VERSION"] {
    iosLinkerSettings = [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "ios",
                                      "-Xlinker", "17.0", "-Xlinker", sdkVersion], .when(platforms: [.iOS]))]
} else {
    iosLinkerSettings = []
}

let package = Package(
    name: "MetroLab",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "MetroLab", targets: ["MetroLab"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sobri909/LocoKit.git", revision: "1c3c5f9cb696ce993d26ae180b2eba53f00bae9b"),
    ],
    targets: [
        .target(
            name: "MetroLab",
            dependencies: [.product(name: "LocoKit", package: "LocoKit")],
            path: "App",
            resources: [.process("Resources")],
            linkerSettings: iosLinkerSettings
        ),
        .testTarget(name: "MetroLabTests", dependencies: ["MetroLab"], path: "Tests", exclude: ["test_metro_geometry.py"]),
    ],
    swiftLanguageModes: [.v5]
)
