// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tabule",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Tabule", targets: ["Tabule"])],
    targets: [
        .target(name: "TabuleCore"),
        .binaryTarget(
            name: "Sparkle",
            url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.1/Sparkle-for-Swift-Package-Manager.zip",
            checksum: "a2117a9371eae8058cee212525e16c0613b553ab068e66e70642e3b0a3ef9628"
        ),
        .executableTarget(name: "Tabule", dependencies: ["TabuleCore", "Sparkle"]),
        .testTarget(name: "TabuleCoreTests", dependencies: ["TabuleCore"]),
        .testTarget(name: "TabuleTests", dependencies: ["Tabule", "TabuleCore"])
    ]
)
