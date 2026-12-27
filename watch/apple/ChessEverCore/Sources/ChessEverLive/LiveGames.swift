import ChessEverCore
import Foundation
import Observation

/// The live games on the wrist. `run` lives as long as the screen is up: the
/// view starts it when the wrist rises and cancels it when it drops, so
/// nothing is fetched in between and the last known games stay visible.
@MainActor @Observable
public final class LiveGames {
    public private(set) var games = [GameRow]()
    /// False while the games shown may be out of date.
    public private(set) var isCurrent = false
    public private(set) var hasLoaded = false
    /// The last attempt failed; the games shown are the last known ones.
    public private(set) var isOffline = false
    /// Called for live changes the reader should feel; never for what was
    /// caught up on after the wrist rose.
    @ObservationIgnored public var onSignal: ((Signal) -> Void)?

    private let feed: Feed
    private let source: any ChangeSource
    private let pause: @Sendable (Int) async throws -> Void

    public init(feed: Feed, source: (any ChangeSource)? = nil,
                pause: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) {
        self.feed = feed
        self.source = source ?? HeldRequests(feed: feed)
        self.pause = pause
    }

    /// `also`: one more game to show, live or over.
    public func run(followed: [Int], also: String? = nil) async {
        await run(followed: followed) { feed in
            var found = try await feed.liveGames(followed: followed)
            if let also, !found.contains(where: { $0.id == also }) { found += try await feed.games([also]) }
            return found
        }
    }

    /// The same for any set of games, such as one round's boards.
    public func run(followed: [Int], find: @Sendable (Feed) async throws -> [GameRow]) async {
        defer { isCurrent = false }
        var failures = 0
        while !Task.isCancelled {
            var hasRead = false
            do {
                let found = try await find(feed)
                // A game that ended while the wrist was down shows its result
                // instead of vanishing.
                let gone = games.filter { old in !old.isFinished && !found.contains { $0.id == old.id } }
                let ended = try await feed.games(gone.map(\.id)).filter(\.isFinished)
                games = found + ended
                hasLoaded = true
                isCurrent = true
                isOffline = false
                hasRead = true
                // Nothing to listen to: the next look at the wrist asks again.
                let playing = found.filter { !$0.isFinished }
                guard !playing.isEmpty else { return }
                for try await change in source.changes(gameIds: playing.map(\.id)) {
                    switch change {
                    case .game(let row):
                        let old = games.first { $0.id == row.id }
                        if merge(row), let signal = signal(from: old, to: row, followed: Set(followed)) { onSignal?(signal) }
                    case .joined, .reload:
                        for row in try await feed.games(games.map(\.id)) { merge(row) }
                    }
                    isCurrent = true
                    // Only a working stream clears the waiting time. A good
                    // read before a failing one would turn into polling.
                    failures = 0
                }
            } catch {
                if Task.isCancelled { return }
                failures += 1
                // Without the live stream the games still come with every retry.
                isOffline = !hasRead
            }
            isCurrent = false
            guard !Task.isCancelled else { return }
            do { try await pause(min(30, 1 << min(failures, 5))) } catch { return }
        }
    }

    /// Reads and pushes cross each other: an older position never replaces a
    /// newer one, and a finished game stays finished.
    @discardableResult private func merge(_ row: GameRow) -> Bool {
        guard let i = games.firstIndex(where: { $0.id == row.id }) else { return false }
        let old = games[i]
        if old.isFinished && !row.isFinished { return false }
        if !row.isFinished, let before = old.lastMoveTime.flatMap(timestamp),
           let after = row.lastMoveTime.flatMap(timestamp), after < before { return false }
        games[i] = row
        return true
    }
}
