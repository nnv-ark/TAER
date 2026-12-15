// swift-tools-version: 6.2

import PackageDescription

let strictSettings: [SwiftSetting] = [
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .treatAllWarnings(as: .error),
]

let package = Package(
    name: "TaerKit",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "TaerKit", targets: ["TaerKit"])
    ],
    targets: [
        .target(
            name: "TaerKit",
            swiftSettings: strictSettings
        ),
        .testTarget(
            name: "TaerKitTests",
            dependencies: ["TaerKit"],
            swiftSettings: strictSettings
        ),
    ]
)
