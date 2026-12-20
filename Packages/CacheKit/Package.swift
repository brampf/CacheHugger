// swift-tools-version: 6.2
import PackageDescription

// CacheKit reads and safely modifies a Hugging Face cache. It depends on nothing but Foundation.
let package = Package(
    name: "CacheKit",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "CacheKit", targets: ["CacheKit"]),
        .library(name: "TreemapLayout", targets: ["TreemapLayout"]),
    ],
    targets: [
        .target(name: "CacheKit"),
        .target(name: "TreemapLayout"),
        .testTarget(name: "CacheKitTests", dependencies: ["CacheKit"]),
        .testTarget(name: "TreemapLayoutTests", dependencies: ["TreemapLayout"]),
    ],
    swiftLanguageModes: [.v6]
)
