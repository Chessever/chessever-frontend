import ChessEverCore
import Foundation

/// What a watch face or Smart Stack card has to say right now, and when it is
/// worth asking again. The system grants about 75 refreshes a day, so a face
/// asks often only while a followed game is on.
public struct FaceState: Codable, Sendable {
    public enum Content: Codable, Sendable {
        /// A game being played, or one of today that has just ended.
        case game(GameRow, Evaluation?)
        case round(Feed.NextRound)
        /// Nothing followed, nothing planned, or never connected.
        case nothing
    }

    public let content: Content
    public let refresh: Date

    static let duringGame: TimeInterval = 15 * 60

    /// Chess clocks on a face are the last ones heard. In fast games they
    /// would be wrong at any moment, so those show none.
    public static func clock(_ game: GameRow, _ side: Side) -> String? {
        guard game.isPlaying, let own = game.reportedSeconds(side),
              let other = game.reportedSeconds(side.opposite), max(own, other) >= 600 else { return nil }
        return own >= 3600 ? "\(own / 3600)h \(own % 3600 / 60)" : calmClockText(own)
    }

    /// The last move is long ago: what the card shows may have moved on.
    public static func isStale(_ game: GameRow, now: Date) -> Bool {
        guard game.isPlaying, let moved = game.lastMoveTime.flatMap(timestamp) else { return false }
        return now.timeIntervalSince(moved) > 20 * 60
    }

    public static func load(_ feed: Feed, followed: [Int], events: [String], last: GameRow?, now: Date = .now) async throws -> FaceState {
        if !followed.isEmpty || last != nil {
            if let game = try await feed.liveGames(followed: followed, now: now).first, !followed.isEmpty {
                let evaluation = try? await feed.evaluation(of: game.fen ?? "")
                return FaceState(content: .game(game, evaluation), refresh: now + duringGame)
            }
            // The game shown before may have ended: its result stays up for the evening.
            if let last, let ended = try await feed.games([last.id]).first, ended.isFinished,
               let moved = ended.lastMoveTime.flatMap(timestamp), now.timeIntervalSince(moved) < 4 * 3600 {
                return FaceState(content: .game(ended, nil), refresh: min(moved + 4 * 3600, now + 3600))
            }
        }
        guard let round = try await feed.nextRound(followedEvents: events, now: now), let start = round.start else {
            return FaceState(content: .nothing, refresh: now + 2 * 3600)
        }
        // First moves take a while to arrive.
        return FaceState(content: .round(round), refresh: min(start + 5 * 60, now + 4 * 3600))
    }
}
