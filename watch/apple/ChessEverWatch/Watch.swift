import ChessEverCore
import ChessEverLive
import Foundation
import Observation
import WatchConnectivity
import WatchKit

/// The phone's snapshot, kept for the next start and for days without it.
@MainActor @Observable
final class Phone: NSObject {
    private(set) var account: Account?
    private static let store = "account"

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: Self.store) {
            account = try? JSONDecoder().decode(Account.self, from: data)
        }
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
        UserDefaults.standard.set(try? JSONEncoder().encode(new), forKey: Self.store)
    }
}

extension Phone: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let latest = Account.decode(session.receivedApplicationContext)
        Task { @MainActor in take(latest); askForNews() }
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
        Task { @MainActor in askForNews() }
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
    private(set) var nextRound: Feed.NextRound?
    private(set) var quiet: Feed.QuietPosition?

    var feed: Feed { .make(phone.account) }
    var games: [GameRow] { live?.games ?? [] }
    var look: BoardLook { BoardLook(theme: phone.account?.boardThemeIndex, pieces: phone.account?.pieceStyleIndex) }
    var followed: [Int] {
        #if DEBUG
        if let test = UserDefaults.standard.string(forKey: "follow") { return test.split(separator: ",").compactMap { Int($0) } }
        #endif
        return phone.account?.followed ?? []
    }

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
        await live?.run(followed: followed)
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

    /// For a day without games. The position stays the same all day.
    func loadQuietDay() async {
        nextRound = (try? await feed.nextRound(followedEvents: phone.account?.eventIds ?? [])) ?? nextRound
        let day = Date.now.formatted(.iso8601.year().month().day()), store = "quiet"
        if let kept = UserDefaults.standard.dictionary(forKey: store), kept["day"] as? String == day,
           let data = kept["position"] as? Data, let position = try? JSONDecoder().decode(Feed.QuietPosition.self, from: data) {
            quiet = position
            return
        }
        guard let found = try? await feed.quietPosition() else { return }
        quiet = found
        if let data = try? JSONEncoder().encode(found) {
            UserDefaults.standard.set(["day": day, "position": data], forKey: store)
        }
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

extension Feed {
    /// The key comes with the phone's snapshot or, before the first sync,
    /// from the build. `-feed` and `-key` point a test at watch/tools/stub_server.py.
    @MainActor static func make(_ account: Account?) -> Feed {
        let defaults = UserDefaults.standard
        if let test = defaults.string(forKey: "feed").flatMap(URL.init), test.host() == "127.0.0.1" {
            return Feed(base: test, key: "stub")
        }
        let built = Bundle.main.object(forInfoDictionaryKey: "SupabaseKey") as? String ?? ""
        return Feed(key: account?.publicApiKey ?? built)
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
