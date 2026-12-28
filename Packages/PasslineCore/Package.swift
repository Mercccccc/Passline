// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PasslineCore",
    defaultLocalization: "en",
    platforms: [
        .iOS("26.0"),
        .macOS("26.0")
    ],
    products: [
        .library(
            name: "PasslineCore",
            targets: ["PasslineCore"]
        )
    ],
    targets: [
        .target(
            name: "PasslineCore",
            dependencies: [],
            resources: [
                .copy("PrivacyInfo.xcprivacy"),
                .process("Resources")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
