// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "GlossaCore",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "GlossaCore",
            targets: ["GlossaCore"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
    ],
    targets: [
        .target(
            name: "GlossaCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            resources: [
                .process("Prompts"),
            ]
        ),
        .testTarget(
            name: "GlossaCoreTests",
            dependencies: ["GlossaCore"]
        ),
    ]
)
