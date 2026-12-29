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
    private let nap: @Sendable (Double) async throws -> Void
    private let now: @MainActor () -> Date
    private var lastLook = Date.distantPast
    /// A look shortly after a silence. Kept while more changes come, which start the
    /// waiting anew.
    private var soonAt: Date?
    /// The moves whose clock was at zero when the server was asked.
    private var atZero = [String: String]()

    public init(feed: Feed, source: (any ChangeSource)? = nil,
                pause: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
                nap: @escaping @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
                now: @escaping @MainActor () -> Date = { .now }) {
        self.feed = feed
        self.source = source ?? HeldRequests(feed: feed)
        self.pause = pause
        self.nap = nap
        self.now = now
    }

    public func run(followed: [Int]) async { await run(followed: followed) { try await $0.liveGames(followed: followed) } }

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
                let ids = playing.map(\.id)
                (lastLook, soonAt) = (now(), nil)
                var arrived = now(), search = Task { await findLost(ids) }
                defer { search.cancel() }
                for try await change in source.changes(gameIds: ids) {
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
                    if soonAt == nil, now().timeIntervalSince(arrived) >= Self.quiet[0] { soonAt = now() + .random(in: 2...5) }
                    arrived = now()
                    search.cancel()
                    search = Task { await findLost(ids) }
                }
            } catch {
                if Task.isCancelled { return }
                failures += 1
                // Without the live stream the games still come with every retry.
                isOffline = !hasRead
            }
            isCurrent = false
            guard !Task.isCancelled else { return }
            // While reading works, a missing stream costs seconds and not half minutes.
            do { try await pause(min(hasRead ? 10 : 30, 1 << min(failures, 5))) } catch { return }
        }
    }

    private static let quiet = [25.0, 50, 100]

    /// Under load the feed loses changes for minutes and reports no error: the clock runs
    /// to zero and jumps back, a last move or result stays missing. So the games are read
    /// when a clock reaches zero, when nothing came for a while, and once after a silence
    /// ends. The phone and the website follow the same rule (live_catch_up.dart).
    private func findLost(_ ids: [String]) async {
        var looks = 0
        while !Task.isCancelled {
            let time = now()
            // An abandoned game is not asked for ever.
            let playing = games.filter { $0.isPlaying && time.timeIntervalSince($0.lastMoveTime.flatMap(timestamp) ?? .distantPast) < 3 * 3600 }
            guard !playing.isEmpty else { return }
            func left(_ game: GameRow, _ now: Date) -> Int? { game.sideToMove.flatMap { game.remainingSeconds($0, now: now) } }
            // Every reader loses the feed in the same second, so the first wait spreads widely.
            var wait = Self.quiet[min(looks, 2)] * .random(in: 1...(looks == 0 ? 2 : 1.2))
            if let soonAt { wait = min(wait, soonAt.timeIntervalSince(time)) }
            for game in playing where atZero[game.id] != game.lastMoveTime {
                // A clock often touches zero just before the move arrives.
                if let left = left(game, time) { wait = min(wait, Double(left) + .random(in: 10...20)) }
            }
            // Every five minutes in any case, and never twice within ten seconds.
            let ago = time.timeIntervalSince(lastLook)
            wait = max(min(wait, 300 - ago), 10 - ago, 1)
            do { try await nap(wait) } catch { return }
            (lastLook, soonAt) = (now(), nil)
            for game in playing where left(game, lastLook) == 0 { atZero[game.id] = game.lastMoveTime }
            func moves() -> [String] { games.map { "\($0.lastMoveTime ?? "") \($0.status ?? "")" } }
            let before = moves()
            guard let rows = try? await feed.games(ids), !Task.isCancelled else { looks += 1; continue }
            for row in rows { merge(row) }
            looks = moves() == before ? looks + 1 : 0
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
