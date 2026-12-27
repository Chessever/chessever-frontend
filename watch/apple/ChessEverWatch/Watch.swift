import ChessEverCore
import ChessEverLive
import ChessEverPictures
import Foundation
import Observation
import WatchConnectivity
import SwiftUI
import WatchKit
import WidgetKit

/// The phone's snapshot, kept for the next start and for days without it.
@MainActor @Observable
final class Phone: NSObject {
    private(set) var account: Account?
    private(set) var isReachable = false
    override init() {
        super.init()
        account = SharedStore.account
        #if DEBUG
        let arguments = UserDefaults.standard
        SharedStore.test = arguments.string(forKey: "feed").map { ($0, arguments.string(forKey: "follow") ?? "") }
        #endif
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func askForNews() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return }
        session.sendMessage(Account.syncRequest(revision: account?.revision ?? 0), replyHandler: nil)
    }

    /// True once the phone has opened the game. WatchConnectivity answers on
    /// its own queue, so nothing here may belong to the main actor.
    nonisolated func open(_ gameId: String, fen: String?) async -> Bool {
        guard WCSession.default.isReachable, let message = Account.openGame(gameId, fen: fen) else { return false }
        return await withCheckedContinuation { done in
            WCSession.default.sendMessage(message) { @Sendable reply in done.resume(returning: Account.wasAccepted(reply)) }
                errorHandler: { @Sendable _ in done.resume(returning: false) }
        }
    }

    private func take(_ new: Account?) {
        guard let new, new.isNewer(than: account) else { return }
        account = new
        SharedStore.account = new
        WidgetCenter.shared.reloadAllTimelines()
    }
}

extension Phone: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let latest = Account.decode(session.receivedApplicationContext)
        let reachable = session.isReachable
        Task { @MainActor in take(latest); isReachable = reachable; askForNews() }
    }
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        let new = Account.decode(context)
        Task { @MainActor in take(new) }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let new = Account.decode(message)
        Task { @MainActor in take(new) }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in isReachable = reachable; askForNews() }
    }
}

/// Everything the screens share.
@MainActor @Observable
final class WatchModel {
    let phone = Phone()
    private(set) var live: LiveGames?
    private var evaluations = [Substring: Evaluation]()
    private var feedKey = ""
    /// The moves of games on screen, read once and then followed live.
    private(set) var histories = [String: Replay]()
    private var reading = Set<String>()

    /// The game of a tapped alert or watch face.
    struct Asked: Equatable { let id: String, at = Date.now }
    private(set) var asked: Asked?
    func ask(for id: String) { asked = Asked(id: id) }

    /// The phone feed's current tournaments, those followed on the phone first.
    private(set) var tournaments = [Feed.Tournament]()
    private(set) var tournamentsFailed = false
    private(set) var tournamentsLoaded = false
    private(set) var artwork = [String: CGImage]()
    private var opened = [RoundBoards]()

    func follows(_ tournament: Feed.Tournament) -> Bool { phone.account?.eventIds?.contains(tournament.id) ?? false }

    /// Read when the list comes up, then every five minutes while someone looks at it.
    func followTournaments() async {
        var wait = 5
        while !Task.isCancelled {
            do {
                let found = try await feed.tournaments()
                tournaments = found.filter(follows) + found.filter { !follows($0) }
                (tournamentsFailed, tournamentsLoaded, wait) = (false, true, 300)
            } catch { (tournamentsFailed, wait) = (true, min(60, wait * 2)) }
            try? await Task.sleep(for: .seconds(wait))
        }
    }

    /// A tournament opened again shows at once what was there.
    func boards(of tournament: Feed.Tournament) -> RoundBoards {
        if let known = opened.first(where: { $0.tournament == tournament }) { return known }
        let new = RoundBoards(tournament: tournament, feed: feed)
        opened = opened.suffix(2) + [new]
        return new
    }

    func boards(ofGame id: String) -> RoundBoards { RoundBoards(tournament: nil, only: id, feed: feed) }

    func loadArtwork(_ tournament: String) async {
        guard artwork[tournament] == nil, let url = try? await feed.artwork(of: tournament),
              let (data, _) = try? await URLSession.shared.data(from: url), let picture = photo(data, pixels: 420) else { return }
        artwork[tournament] = picture
    }

    var feed: Feed { SharedStore.feed() }
    var games: [GameRow] { live?.games ?? [] }
    var look: BoardLook { BoardLook(theme: phone.account?.boardThemeIndex, pieces: phone.account?.pieceStyleIndex) }
    var followed: [Int] { SharedStore.test?.follow.isEmpty ?? true ? phone.account?.followed ?? [] : SharedStore.followed }

    /// Runs while the screen is up and a view keeps the task alive.
    func listen() async {
        let key = "\(phone.account?.publicApiKey ?? "") \(followed)"
        if live == nil || key != feedKey {
            feedKey = key
            let games = LiveGames(feed: feed)
            games.onSignal = { $0.play() }
            live = games
        }
        phone.askForNews()
        // Nobody followed: the open tournament listens for itself.
        if !followed.isEmpty { await live?.run(followed: followed) }
        // The wrist is going down: leave the face with what was just seen.
        // Reloads asked for by the app in front do not count against its share.
        if let game = games.first, !followed.isEmpty { SharedStore.lastGameId = game.id }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// The last move as the game's own list names it, once that is known.
    func lastMove(of game: GameRow) -> String? {
        guard let history = histories[game.id], !history.isBehind(game.fen) else { return nil }
        return history.positions.last?.uci == nil ? nil : history.positions.last?.label
    }

    func catchUp(_ game: GameRow) async {
        if histories[game.id]?.follow(game) == true { return }
        guard reading.insert(game.id).inserted else { return }
        defer { reading.remove(game.id) }
        guard let moves = try? await feed.replay(game.id), !moves.isEmpty else { return }
        var history = Replay()
        history.update(moves)
        _ = history.follow(games.first { $0.id == game.id } ?? game)
        histories[game.id] = history
    }

    /// The tables someone looked at.
    private(set) var events = [String: Feed.Event]()

    func loadEvent(_ tourId: String) async {
        if let event = try? await feed.event(tourId) { events[tourId] = event }
    }

    private func position(_ fen: String) -> Substring {
        fen.split(separator: " ", maxSplits: 4).prefix(4).last.map { fen[..<$0.endIndex] } ?? fen[...]
    }

    func evaluation(of fen: String) -> Evaluation? { evaluations[position(fen)] }

    /// Asks once per position, for boards that are on screen.
    func evaluate(_ fen: String) async {
        let key = position(fen)
        guard evaluations[key] == nil, let found = try? await feed.evaluation(of: fen) else { return }
        if evaluations.count > 400 { evaluations.removeAll() }
        evaluations[key] = found
    }
}

extension Signal {
    @MainActor func play() {
        let tap: WKHapticType = switch self {
        case .theirMove: .click
        case .won: .success
        case .lost: .failure
        case .drawn: .stop
        }
        WKInterfaceDevice.current().play(tap)
    }
}
