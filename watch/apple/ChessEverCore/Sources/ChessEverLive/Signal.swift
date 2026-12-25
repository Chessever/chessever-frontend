import ChessEverCore
import Foundation

/// What a change means to someone who follows one of the players. The watch
/// taps differently for each and stays silent for everything else.
public enum Signal: Sendable {
    case theirMove, won, lost, drawn
}

public func signal(from old: GameRow?, to new: GameRow, followed: Set<Int>) -> Signal? {
    guard let old, let own = side(of: followed, in: new) else { return nil }
    if new.isFinished {
        guard !old.isFinished else { return nil }
        switch new.status?.trimmingCharacters(in: .whitespaces) {
        case "1-0": return own == .white ? .won : .lost
        case "0-1": return own == .black ? .won : .lost
        default: return .drawn
        }
    }
    // The followed player has just moved: now the other side is to move.
    return old.fen != new.fen && new.sideToMove == own.opposite ? .theirMove : nil
}

/// The followed side; nil when both or neither are followed.
public func side(of followed: Set<Int>, in game: GameRow) -> Side? {
    let mine = (game.players ?? []).prefix(2).map { $0.fideId.map { followed.contains(Int($0)) } ?? false }
    guard mine.count == 2, mine[0] != mine[1] else { return nil }
    return mine[0] ? .white : .black
}
