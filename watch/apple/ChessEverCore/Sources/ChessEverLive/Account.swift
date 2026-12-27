import Foundation

/// What the iPhone tells the watch: who is followed and how the board looks.
/// Never a login. Phones already out send version 1 without the board fields,
/// so everything but `kind` and `revision` may be missing.
public struct Account: Codable, Equatable, Sendable {
    public static let kind = "chessever.account.v1"
    /// The one key under which the phone's plugin puts its JSON.
    static let envelope = "_fwl_v1"

    let kind: String
    public let revision: Int
    public let userId: String?
    public let name: String?
    public let playerNames: [String]?
    /// Which alerts are on, by the phone's names for them.
    public let preferences: [String: Bool]?
    public let eventIds: [String]?
    public let playerIds: [String]?
    public let publicApiKey: String?
    public let boardThemeIndex: Int?
    public let pieceStyleIndex: Int?

    /// FIDE ids of the followed players; none when signed out.
    public var followed: [Int] {
        userId == nil ? [] : (playerIds ?? []).compactMap(Int.init).filter { $0 > 0 }
    }

    /// Reads a WatchConnectivity dictionary; nil when it is something else.
    public static func decode(_ message: [String: Any]) -> Account? {
        guard let json = message[envelope] as? String,
              let account = try? JSONDecoder().decode(Account.self, from: Data(json.utf8)),
              account.kind == kind else { return nil }
        return account
    }

    /// Context and message carry the same snapshot and may arrive in any
    /// order; only a newer one replaces what is shown.
    public func isNewer(than other: Account?) -> Bool { revision > other?.revision ?? 0 }

    /// Asks the phone for its latest snapshot.
    public static func syncRequest(revision: Int) -> [String: Any] {
        wrap(#"{"kind":"chessever.sync.v1","revision":\#(revision)}"#)
    }

    /// Opens a game on the phone, which answers `{"accepted": true}`.
    /// Phones that do not know `fen` yet open the newest move.
    public static func openGame(_ id: String, fen: String? = nil) -> [String: Any]? {
        guard gameLink(id, fen: nil) != nil else { return nil }
        var message = ["kind": "chessever.open-game.v1", "gameId": id]
        message["fen"] = fen
        return (try? JSONEncoder().encode(message)).map { wrap(String(decoding: $0, as: UTF8.self)) }
    }

    public static func wasAccepted(_ reply: [String: Any]) -> Bool {
        guard let json = reply[envelope] as? String,
              let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        else { return false }
        return object["accepted"] as? Bool == true
    }

    private static func wrap(_ json: String) -> [String: Any] { [envelope: json] }
}
