// swift-tools-version: 6.2

import PackageDescription

/// SlowglotKit holds everything that is not a view: models, the API client,
/// keychain storage and the SwiftData schema. The app target links it, and the
/// same code compiles for iOS and macOS, so a fix in one place lands on both.
///
/// GoogleSignIn is the only third party dependency and it is optional: when it
/// is missing (or was not configured at build time) the sign-in button reports
/// that Google sign-in is unavailable instead of crashing.
let package = Package(
    name: "SlowglotKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "SlowglotKit", targets: ["SlowglotKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/google/GoogleSignIn-iOS.git", from: "10.1.0"),
    ],
    targets: [
        .target(
            name: "SlowglotKit",
            dependencies: [
                .product(name: "GoogleSignIn", package: "GoogleSignIn-iOS", condition: .when(platforms: [.iOS, .macOS])),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
        .testTarget(
            name: "SlowglotKitTests",
            dependencies: ["SlowglotKit"],
            swiftSettings: [
                .swiftLanguageMode(.v6),
            ]
        ),
    ]
)
