// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WriterCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "WriterCore", targets: ["WriterCore"]),
        .executable(name: "Writer", targets: ["Writer"]),
    ],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "5.1.0"),
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.5.0"),
    ],
    targets: [
        .target(name: "WriterCore", dependencies: ["Yams"]),
        // Markdown → styled text for the preview window (macOS only; AppKit).
        .target(name: "WriterRender", dependencies: [
            "WriterCore",
            .product(name: "Markdown", package: "swift-markdown"),
        ]),
        .executableTarget(name: "Writer", dependencies: ["WriterCore", "WriterRender"]),
        .testTarget(name: "WriterCoreTests", dependencies: ["WriterCore"]),
        .testTarget(name: "WriterRenderTests", dependencies: ["WriterRender", "WriterCore"]),
    ]
)
