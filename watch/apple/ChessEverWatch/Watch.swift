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

    /// True once the phone has opened the game.
    func open(_ gameId: String) async -> Bool {
        guard WCSession.default.isReachable, let message = Account.openGame(gameId) else { return false }
        return await withCheckedContinuation { done in
            WCSession.default.sendMessage(message) { done.resume(returning: Account.wasAccepted($0)) }
                errorHandler: { _ in done.resume(returning: false) }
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
