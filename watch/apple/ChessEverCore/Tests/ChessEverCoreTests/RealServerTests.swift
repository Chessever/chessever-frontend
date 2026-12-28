import ChessEverCore
import ChessEverPictures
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
    _ = try await feed.nextRound(followedEvents: [])
    let tournaments = try await feed.tournaments()
    #expect(!tournaments.isEmpty)
    var boards = 0, photos = [String](), someGame = live.first?.id
    for tournament in tournaments.prefix(4) {
        let rounds = try await feed.rounds(of: tournament)
        boards += rounds.reduce(0) { $0 + $1.games.count }
        someGame = someGame ?? rounds.first?.games.first?.id
        // A photo that cannot be shown leaves its card plain, so it is only told.
        guard let url = try await feed.artwork(of: tournament.id) else { photos.append("none"); continue }
        photos.append((try? await URLSession.shared.data(from: url)).flatMap { photo($0.0, pixels: 420) } == nil ? "unreadable from \(url.host() ?? "")" : "shown")
    }
    #expect(boards > 0, "No tournament has boards.")
    print("Tournaments \(tournaments.count), boards \(boards), photos: \(photos.joined(separator: ", "))")
    // Without the stream the watch reads again every few seconds, so this is told
    // and stops nothing.
    var stream = "did not start"
    do {
        for try await change in HeldRequests(feed: feed).changes(gameIds: [someGame ?? "none"]) {
            if case .joined = change { stream = "works"; break }
        }
    } catch { stream = "failed: \(error)" }
    print("Live stream \(stream)")
}
