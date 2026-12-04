// swift-tools-version: 6.0
import PackageDescription

// Rules both the Root and the Agents use: ids, tokens, strict JSON reading, time, throttling.
let package = Package(
    name: "metaservice-shared",
    platforms: [.macOS(.v14)],
    products: [.library(name: "MSCore", targets: ["MSCore"])],
    dependencies: [
        // Crypto on Linux: CryptoKit has no Linux build, swift-crypto provides the same APIs.
        .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0"),
    ],
    targets: [
        .target(
            name: "MSCore",
            dependencies: [
                .product(name: "Crypto", package: "swift-crypto"),
            ],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "MSCoreTests", dependencies: ["MSCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
