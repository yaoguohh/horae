// swift-tools-version: 6.0
import PackageDescription

// 可执行 target；.app 包由 Makefile 组装(Info.plist / icons / ad-hoc 签名)，
// 不依赖 Xcode 工程，与现有 CLI 构建路线一致。
let package = Package(
    name: "Horae",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Sparkle: 应用内自动更新。ad-hoc 签名路径靠自带的 EdDSA 更新签名工作，独立于 Apple 公证。
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
        // MenuBarExtraAccess（MIT）：MenuBarExtra 没有一方接口打开弹窗，点通知时靠它打开。钉死版本：
        // 它在 macOS 27 上经运行时检查调用 AppKit 的非公开接口，换版本要重新验证点通知能不能打开弹窗。
        .package(url: "https://github.com/orchetect/MenuBarExtraAccess", exact: "1.3.1"),
    ],
    targets: [
        .executableTarget(
            name: "Horae",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle"),
                .product(name: "MenuBarExtraAccess", package: "MenuBarExtraAccess"),
            ],
            path: "Sources/Horae"
        ),
        // 纯逻辑单测（Board、Format、Cadence、Engine 的结果判定等），用固定 now，不起真实引擎。
        .testTarget(
            name: "HoraeTests",
            dependencies: ["Horae"],
            path: "Tests/HoraeTests"
        ),
    ]
)
