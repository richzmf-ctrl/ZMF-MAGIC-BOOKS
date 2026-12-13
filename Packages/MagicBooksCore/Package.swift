// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MagicBooksCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "MagicBooksCore", targets: ["MagicBooksCore"])
    ],
    targets: [
        .target(name: "MagicBooksCore"),
        .testTarget(name: "MagicBooksCoreTests", dependencies: ["MagicBooksCore"])
    ]
)
