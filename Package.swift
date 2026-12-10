// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MemLens",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "MemLens", path: "Sources/MemLens"),
        // 纯逻辑的单元测试(top 输出解析、分组、格式化):swift test
        .testTarget(name: "MemLensTests", dependencies: ["MemLens"], path: "Tests/MemLensTests")
    ]
)
