// swift-tools-version: 6.2
import PackageDescription

// The Apple Watch app without its screens, so `swift test` runs it on the Mac.
// ChessEverCore: chess rules and texts. ChessEverLive: the phone's snapshot,
// reads and live moves. ChessEverPictures: WebP, which watchOS cannot read and
// which the tournaments' photos are.
let package = Package(
    name: "ChessEverCore",
    platforms: [.watchOS(.v26), .macOS(.v14)],
    products: [
        .library(name: "ChessEverCore", targets: ["ChessEverCore", "ChessEverLive"]),
        .library(name: "ChessEverPictures", targets: ["ChessEverPictures"]),
    ],
    dependencies: [.package(url: "https://github.com/SDWebImage/libwebp-Xcode.git", exact: "1.5.0")],
    targets: [
        .target(name: "ChessEverCore"),
        .target(name: "ChessEverLive", dependencies: ["ChessEverCore"]),
        .target(name: "ChessEverPictures", dependencies: [.product(name: "libwebp", package: "libwebp-Xcode")]),
        .testTarget(name: "ChessEverCoreTests", dependencies: ["ChessEverCore", "ChessEverLive", "ChessEverPictures"]),
    ]
)
