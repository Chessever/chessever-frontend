import ChessEverCore
import ChessEverLive
import Foundation
import Security

/// What the app leaves for the watch face. It lies in a keychain group both
/// belong to: an app group would need registering by hand on Apple's website,
/// a keychain group comes with every signing profile.
enum SharedStore {
    private static func item(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "watch", kSecAttrAccount: key]
    }

    private static func read(_ key: String) -> Data? {
        var found: CFTypeRef?
        SecItemCopyMatching(item(key).merging([kSecReturnData: true]) { $1 } as CFDictionary, &found)
        return found as? Data
    }

    private static func write(_ key: String, _ data: Data?) {
        guard let data else { SecItemDelete(item(key) as CFDictionary); return }
        // A face is also drawn while the watch is locked.
        let value: [CFString: Any] = [kSecValueData: data, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock]
        if SecItemUpdate(item(key) as CFDictionary, value as CFDictionary) == errSecItemNotFound {
            SecItemAdd(item(key).merging(value) { $1 } as CFDictionary, nil)
        }
    }

    private static func text(_ key: String) -> String? { read(key).map { String(decoding: $0, as: UTF8.self) } }

    static var account: Account? {
        get { read("account").flatMap { try? JSONDecoder().decode(Account.self, from: $0) } }
        set { write("account", newValue.flatMap { try? JSONEncoder().encode($0) }) }
    }

    /// The game a face showed last, to follow it up with its result.
    static var lastGameId: String? {
        get { text("game") }
        set { write("game", newValue.map { Data($0.utf8) }) }
    }

    /// What a face showed last: better than nothing when the network is away.
    static var lastState: FaceState? {
        get { read("state").flatMap { try? JSONDecoder().decode(FaceState.self, from: $0) } }
        set { write("state", newValue.flatMap { try? JSONEncoder().encode($0) }) }
    }

    /// Test server and followed players of a debug start; the widget gets no
    /// launch arguments of its own.
    static var test: (feed: String, follow: String)? {
        get {
            #if DEBUG
            guard let feed = text("feed"), !feed.isEmpty else { return nil }
            return (feed, text("follow") ?? "")
            #else
            return nil
            #endif
        }
        set {
            write("feed", newValue.map { Data($0.feed.utf8) })
            write("follow", newValue.map { Data($0.follow.utf8) })
        }
    }

    /// A test names its players itself or leaves them to the phone's snapshot.
    static var followed: [Int] {
        test.flatMap { $0.follow.isEmpty ? nil : $0.follow.split(separator: ",").compactMap { Int($0) } } ?? account?.followed ?? []
    }

    /// The key comes with the phone's snapshot or, before the first sync, from
    /// the build. A test points at watch/tools/stub_server.py on this computer.
    static func feed() -> Feed {
        if let test, let url = URL(string: test.feed), url.host() == "127.0.0.1" { return Feed(base: url, key: "stub") }
        let built = Bundle.main.object(forInfoDictionaryKey: "SupabaseKey") as? String ?? ""
        return Feed(key: account?.publicApiKey ?? built)
    }
}
