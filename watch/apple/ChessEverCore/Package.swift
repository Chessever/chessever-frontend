// swift-tools-version: 6.2
import PackageDescription

// The Apple Watch app without its screens, so `swift test` runs it on the Mac.
// ChessEverCore: chess rules and texts. ChessEverLive: the phone's snapshot,
// reads and live moves.
let package = Package(
    name: "ChessEverCore",
    platforms: [.watchOS(.v26), .macOS(.v14)],
    products: [.library(name: "ChessEverCore", targets: ["ChessEverCore", "ChessEverLive"])],
    targets: [
        .target(name: "ChessEverCore"),
        .target(name: "ChessEverLive", dependencies: ["ChessEverCore"]),
        .testTarget(name: "ChessEverCoreTests", dependencies: ["ChessEverCore", "ChessEverLive"]),
    ]
)
