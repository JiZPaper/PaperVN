// swift-tools-version:6.0
import PackageDescription

// KiriKiriCore.xcframework 由 Tools/构建KiriKiri.sh 从 krkr2（MIT）编译。
let package = Package(
    name: "KiriKiri",
    platforms: [.iOS(.v18), .macOS("26.0")],
    products: [
        .library(name: "KiriKiri", targets: ["KiriKiri"]),
        // pl_mpeg 是纯 C，单独一个产品（KiriKiriCore 的 macOS 切片只有 Ogg 和 FFmpeg 解码）
        .library(name: "PaperVNMPEG", targets: ["PaperVNMPEG"]),
    ],
    targets: [
        .binaryTarget(name: "KiriKiriCore", path: "KiriKiriCore.xcframework"),
        // MPEG-1 影片：pl_mpeg（MIT）。调试版也要优化，否则放不到实时
        .target(
            name: "PaperVNMPEG",
            exclude: ["PL_MPEG_COMMIT"],
            cSettings: [.unsafeFlags(["-O3"])]
        ),
        .target(
            name: "KiriKiri",
            dependencies: ["KiriKiriCore"],
            linkerSettings: [
                // iOS：krkr2 引擎本体
                .linkedFramework("OpenGLES", .when(platforms: [.iOS])),
                .linkedFramework("OpenAL", .when(platforms: [.iOS])),
                .linkedFramework("CoreMotion", .when(platforms: [.iOS])),
                .linkedFramework("CoreText", .when(platforms: [.iOS])),
                .linkedFramework("CoreGraphics", .when(platforms: [.iOS])),
                .linkedFramework("QuartzCore", .when(platforms: [.iOS])),
                .linkedFramework("GameController", .when(platforms: [.iOS])),
                .linkedFramework("SystemConfiguration", .when(platforms: [.iOS])),
                .linkedFramework("UIKit", .when(platforms: [.iOS])),
                .linkedLibrary("sqlite3", .when(platforms: [.iOS])),
                .linkedLibrary("c++"),
                // 两个平台：FFmpeg（AudioToolbox、VideoToolbox 解码）
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("VideoToolbox"),
                .linkedFramework("Security"),
                .linkedLibrary("z"),
                .linkedLibrary("iconv", .when(platforms: [.macOS])),
            ]
        ),
    ]
)
