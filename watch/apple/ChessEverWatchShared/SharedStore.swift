import ChessEverCore
import ChessEverLive
import Foundation

/// What the app leaves for the watch face, in the group both belong to.
enum SharedStore {
    static let group = "group.com.chessever.app.watch"
    private static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    static var account: Account? {
        get { defaults.data(forKey: "account").flatMap { try? JSONDecoder().decode(Account.self, from: $0) } }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "account") }
    }

    /// The game a face showed last, to follow it up with its result.
    static var lastGameId: String? {
        get { defaults.string(forKey: "game") }
        set { defaults.set(newValue, forKey: "game") }
    }

    /// What a face showed last: better than nothing when the network is away.
    static var lastState: FaceState? {
        get { defaults.data(forKey: "state").flatMap { try? JSONDecoder().decode(FaceState.self, from: $0) } }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "state") }
    }

    /// Test server and followed players of a debug start; the widget gets no
    /// launch arguments of its own.
    static var test: (feed: String, follow: String)? {
        get {
            #if DEBUG
            guard let feed = defaults.string(forKey: "feed"), !feed.isEmpty else { return nil }
            return (feed, defaults.string(forKey: "follow") ?? "")
            #else
            return nil
            #endif
        }
        set {
            defaults.set(newValue?.feed, forKey: "feed")
            defaults.set(newValue?.follow, forKey: "follow")
        }
    }

    static var followed: [Int] { test.map { $0.follow.split(separator: ",").compactMap { Int($0) } } ?? account?.followed ?? [] }

    /// The key comes with the phone's snapshot or, before the first sync, from
    /// the build. A test points at watch/tools/stub_server.py on this computer.
    static func feed() -> Feed {
        if let test, let url = URL(string: test.feed), url.host() == "127.0.0.1" { return Feed(base: url, key: "stub") }
        let built = Bundle.main.object(forInfoDictionaryKey: "SupabaseKey") as? String ?? ""
        return Feed(key: account?.publicApiKey ?? built)
    }
}
