// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Paper Intelligence",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
        .visionOS(.v2),
    ],
    products: [
        .library(name: "PaperIntelligence", targets: ["PaperIntelligence"]),
    ],
    targets: [
        .target(
            name: "PaperIntelligence",
            // 名称匹配和构建索引都是大量循环，不优化时慢几十倍：Debug 也按 -O 编译（只影响这个包，App 其余部分照常可调试）
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]
        ),
        .testTarget(
            name: "PaperIntelligenceTests",
            dependencies: ["PaperIntelligence"]
        ),
    ]
)
