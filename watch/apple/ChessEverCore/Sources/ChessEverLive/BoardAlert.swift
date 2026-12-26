import Foundation

/// What a push about one game tells the watch. `onesignal-dispatch` fills it;
/// anything missing stays missing.
public struct BoardAlert: Equatable, Sendable {
    public let gameId: String
    public let isOver: Bool
    public let fen: String?
    public let lastMove: String?
    /// Event and round, for the line under the headline.
    public let event: String?

    /// OneSignal puts our fields under `custom.a`, or at the top if the app is set up so.
    public init?(_ userInfo: [AnyHashable: Any]) {
        let fields = (userInfo["custom"] as? [String: Any])?["a"] as? [String: Any] ?? userInfo as? [String: Any]
        guard let fields, let id = fields["game_id"] as? String, gameLink(id, fen: nil) != nil else { return nil }
        gameId = id
        isOver = fields["type"] as? String == "game_finished"
        fen = fields["fen"] as? String
        lastMove = fields["last_move"] as? String
        event = fields["event"] as? String
    }
}
