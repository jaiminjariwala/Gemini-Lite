// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GeminiLite",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "GeminiLite", targets: ["GeminiLite"])],
    targets: [
        .target(name: "GeminiLiteCore"),
        .target(name: "LoginKeychain"),
        .executableTarget(name: "GeminiLite", dependencies: ["GeminiLiteCore", "LoginKeychain"], resources: [.process("Resources/Inter.ttf"), .process("Resources/Inter-LICENSE.txt"), .copy("Resources/Excalidraw"), .copy("Resources/ProviderIcons"), .copy("Resources/Weather")]),
        .testTarget(name: "GeminiLiteCoreTests", dependencies: ["GeminiLiteCore"]),
        .testTarget(name: "GeminiLiteTests", dependencies: ["GeminiLite", "GeminiLiteCore"])
    ]
)
