// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Motenya",
    defaultLocalization: "en",
    // macOS only so the non-UI code and its tests run with `swift test`; the UI is iOS-only.
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "Motenya", targets: ["Motenya"]),
    ],
    targets: [
        .target(
            name: "Motenya",
            resources: [
                .process("Resources"),
                // Apple's privacy manifest for third-party SDKs; apps merge it into their report.
                .copy("PrivacyInfo.xcprivacy"),
            ]
        ),
        .testTarget(
            name: "MotenyaTests",
            dependencies: ["Motenya"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
