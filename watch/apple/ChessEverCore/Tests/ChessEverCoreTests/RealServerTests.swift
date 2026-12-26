import ChessEverCore
import Foundation
import Testing

@testable import ChessEverLive

/// Reads the real server the way a wrist does, before a watch app is released
/// (scripts/ci/watch_build.sh). Skipped wherever the public key is not at hand.
private let key = ProcessInfo.processInfo.environment["SUPABASE_ANON_KEY"] ?? ""

@Test(.enabled(if: !key.isEmpty), .timeLimit(.minutes(1)))
func theRealServerAnswersTheWatch() async throws {
    let base = ProcessInfo.processInfo.environment["WATCH_FEED"].flatMap(URL.init(string:))
    let feed = base.map { Feed(base: $0, key: key) } ?? Feed(key: key)
    let live = try await feed.liveGames(followed: [])
    #expect(try await feed.nextRound(followedEvents: []) != nil)
    var isListening = false
    for try await change in HeldRequests(feed: feed).changes(gameIds: [live.first?.id ?? "none"]) {
        if case .joined = change { isListening = true; break }
    }
    #expect(isListening, "The live stream did not start.")
}
