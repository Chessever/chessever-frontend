// swift-tools-version: 6.2
import PackageDescription

// Chess rules and display logic of the Apple Watch app. No UI and no network,
// so `swift test` runs it on the Mac in seconds.
let package = Package(
    name: "ChessEverCore",
    platforms: [.watchOS(.v26), .macOS(.v14)],
    products: [.library(name: "ChessEverCore", targets: ["ChessEverCore"])],
    targets: [
        .target(name: "ChessEverCore"),
        .testTarget(name: "ChessEverCoreTests", dependencies: ["ChessEverCore"]),
    ]
)
