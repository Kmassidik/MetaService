// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "metaservice-root",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "metaservice-root", targets: ["Root"])],
    dependencies: [
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.5.0"),
        // 2.8.0 (2026-09-28). 2.8.1 is newer but not yet two weeks old.
        .package(url: "https://github.com/hummingbird-project/hummingbird-websocket.git", exact: "2.7.0"),
        // Crypto on Linux: CryptoKit has no Linux build, swift-crypto provides the same APIs.
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0"),
        .package(path: "../../shared/metaservice-shared"),
    ],
    targets: [
        // Pure rules, no I/O: validation, tokens, states, throttling, cookies. Testable on their own.
        .target(name: "RootCore", dependencies: [.product(name: "MSCore", package: "metaservice-shared"), .product(name: "Crypto", package: "swift-crypto"), .product(name: "_CryptoExtras", package: "swift-crypto")], swiftSettings: [.swiftLanguageMode(.v5)]),
        // SQLite with bound parameters only, migrations, and one small store per table.
        .target(name: "CSQLite"),
        .target(name: "RootStore", dependencies: ["RootCore", "CSQLite"], swiftSettings: [.swiftLanguageMode(.v5)],
                linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(
            name: "Root",
            dependencies: ["RootCore", "RootStore", .product(name: "Hummingbird", package: "hummingbird"),
                          .product(name: "HummingbirdWebSocket", package: "hummingbird-websocket"),
                          .product(name: "HummingbirdWSClient", package: "hummingbird-websocket")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "RootCoreTests", dependencies: ["RootCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "RootStoreTests", dependencies: ["RootStore", "RootCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        // The Root executable's own pieces (the office sampler and its routes' service), tested through `@testable import Root`.
        .testTarget(name: "RootTests", dependencies: ["Root", "RootCore", "RootStore", .product(name: "MSCore", package: "metaservice-shared")], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
