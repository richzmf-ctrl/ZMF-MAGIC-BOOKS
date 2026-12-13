// swift-tools-version:5.9
import PackageDescription

// llama.cpp is consumed as the official prebuilt XCFramework (MIT licence) from the
// ggml-org/llama.cpp GitHub release, pinned by tag and SHA-256 checksum.
// The archive ships ios-arm64 and macos slices (no iOS-simulator slice), so the app
// is built for physical devices; engine logic is tested on macOS.
let package = Package(
    name: "MagicBooksLlama",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MagicBooksLlama", targets: ["MagicBooksLlama"])
    ],
    dependencies: [
        .package(path: "../MagicBooksCore")
    ],
    targets: [
        .binaryTarget(
            name: "llama",
            url: "https://github.com/ggml-org/llama.cpp/releases/download/b13000/llama-b13000-xcframework.zip",
            checksum: "091510fc85e5b3bd77efb68d07cc35c92b2af12f6364d95f4c119cbe7d39ec90"
        ),
        .target(name: "MagicBooksLlama", dependencies: ["MagicBooksCore", "llama"]),
        .testTarget(name: "MagicBooksLlamaTests", dependencies: ["MagicBooksLlama"])
    ]
)
