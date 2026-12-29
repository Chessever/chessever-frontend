import Foundation

/// An engine's view from White's side.
public enum Evaluation: Hashable, Codable, Sendable {
    case centipawns(Int)
    /// Mate in this many moves; negative for Black.
    case mate(Int)
    /// Checkmate is on the board: no engine is asked, the bar is full for the winner.
    case won(Side)

    /// White's share of the bar. The same curve as the phone's bar
    /// (`_normalizedEvalToRatio` in evaluation_bar_widget.dart).
    public var whiteShare: Double {
        if case .won(let side) = self { return side == .white ? 1 : 0 }
        let share = 1 / (1 + exp(-min(max(pawns, -20), 20) / 3))
        return min(max(share, 0.02), 0.98)
    }

    /// In pawns; a mate counts as ten, as on the phone.
    public var pawns: Double {
        switch self {
        case .centipawns(let cp): Double(cp) / 100
        case .mate(let moves): moves > 0 ? 10 : -10
        case .won(let side): side == .white ? 10 : -10
        }
    }

    /// `+1.3`, `−0.4`, `#3`, `#−2`, and `#` for a mate on the board.
    public var label: String {
        switch self {
        case .mate(let moves): return moves > 0 ? "#\(moves)" : "#−\(-moves)"
        case .won: return "#"
        case .centipawns(let cp):
            // An even position has no better side, so no sign.
            return (abs(cp) < 5 ? "" : cp < 0 ? "−" : "+") + String(format: "%.1f", abs(Double(cp) / 100))
        }
    }
}

/// The part of a `games` row the watch needs. Missing values stay missing.
public struct GameRow: Codable, Identifiable, Sendable {
    public struct Player: Codable, Sendable {
        public let name: String?
        public let title: String?
        public let rating: Double?
        public let fideId: Double?
        public let fed: String?
        public let team: String?
        /// Hundredths of a second.
        public let clock: Double?
    }
    public let id: String
    public let roundId: String?
    public let tourId: String?
    public let roundSlug: String?
    public let boardNr: Int?
    public let fen: String?
    public private(set) var status: String?
    public let players: [Player]?
    public let lastMove: String?
    public let lastMoveTime: String?
    public private(set) var lastClockWhite: Double?
    public private(set) var lastClockBlack: Double?

    init(id: String, fen: String?, lastMove: String?) {
        self.id = id; self.fen = fen; self.lastMove = lastMove
        (roundId, tourId, roundSlug, boardNr, status, players, lastMoveTime, lastClockWhite, lastClockBlack) = (nil, nil, nil, nil, "*", nil, nil, nil, nil)
    }

    /// A classical clock on a test game; screens only, never a real feed.
    public func withTestClocks(_ white: Double, _ black: Double, status: String = "*") -> GameRow {
        var copy = self
        copy.lastClockWhite = white; copy.lastClockBlack = black; copy.status = status
        return copy
    }

    enum CodingKeys: String, CodingKey {
        case id, fen, status, players
        case roundId = "round_id", tourId = "tour_id", roundSlug = "round_slug", boardNr = "board_nr"
        case lastMove = "last_move", lastMoveTime = "last_move_time"
        case lastClockWhite = "last_clock_white", lastClockBlack = "last_clock_black"
    }

    public var isFinished: Bool {
        ["1-0", "0-1", "1/2-1/2"].contains(status?.trimmingCharacters(in: .whitespaces))
    }

    /// Unfinished with moves on the board, not just a published pairing.
    public var isPlaying: Bool {
        ["*", "live", "ongoing"].contains(status?.trimmingCharacters(in: .whitespaces).lowercased())
            && (!(lastMove ?? "").trimmingCharacters(in: .whitespaces).isEmpty || lastMoveTime != nil)
    }

    public var sideToMove: Side? {
        guard let parts = fen?.split(separator: " "), parts.count > 1 else { return nil }
        return parts[1] == "w" ? .white : .black
    }

    public func reportedSeconds(_ side: Side) -> Int? {
        let players = players ?? []
        let index = side == .white ? 0 : 1
        let own = players.count > index ? players[index].clock ?? 0 : 0
        return (side == .white ? lastClockWhite : lastClockBlack).map { Int($0) } ?? (own > 0 ? Int(own) / 100 : nil)
    }

    /// The running clock would be at zero and the feed has said nothing since:
    /// the relay is late, not the player. Show the last reported time.
    public func clockHasRunOut(_ side: Side, now: Date) -> Bool {
        isPlaying && sideToMove == side && lastMoveTime != nil && remainingSeconds(side, now: now) == 0
    }

    /// Relay clocks are the seconds left at `last_move_time`; only the side
    /// to move spends time after it. Without that time nothing is guessed.
    public func remainingSeconds(_ side: Side, now: Date) -> Int? {
        guard let reported = reportedSeconds(side) else { return nil }
        guard isPlaying, sideToMove == side, let anchor = lastMoveTime.flatMap(timestamp)
        else { return max(0, reported) }
        return max(0, reported - max(0, Int(now.timeIntervalSince(anchor))))
    }
}

/// Database timestamps: ISO 8601 with a `T` or a space, any fraction, and a
/// zone of `Z`, `+00` or `+00:00`.
public func timestamp(_ text: String) -> Date? {
    var body = text.replacingOccurrences(of: " ", with: "T")
    var fraction = 0.0
    if let dot = body.firstIndex(of: ".") {
        let end = body[body.index(after: dot)...].firstIndex { !$0.isNumber } ?? body.endIndex
        fraction = Double("0" + body[dot..<end]) ?? 0
        body.removeSubrange(dot..<end)
    }
    if body.wholeMatch(of: /.*T.*[+-]\d\d/) != nil { body += ":00" }
    return try? Date(body, strategy: .iso8601).addingTimeInterval(fraction)
}

/// A chess clock with the wrist up: `0:32`, `104:05`.
public func clockText(_ seconds: Int) -> String {
    let safe = max(0, seconds)
    return "\(safe / 60):" + (safe % 60 < 10 ? "0" : "") + "\(safe % 60)"
}

/// With the wrist down the system redraws about once a minute, so seconds
/// would be wrong there.
public func calmClockText(_ seconds: Int) -> String {
    seconds < 60 ? "<1 min" : "\(seconds / 60) min"
}

/// Only the pieces of a FEN: a relay may publish a position our rules would
/// refuse.
public func pieces(in fen: String) -> [Square: Piece] {
    var out = [Square: Piece](), rank = 7, file = 0
    for c in fen.utf8 {
        if c == 32 { break }
        if c == 47 { rank -= 1; file = 0; continue }
        if (49...56).contains(c) { file += Int(c) - 48; continue }
        if let piece = Piece(letter: c), file < 8, rank >= 0 { out[Square(rank * 8 + file)] = piece }
        file += 1
    }
    return out
}

/// The surname, as a watch has room for: `Erdogmus, Yagiz Kaan` is
/// `Erdogmus`. A name without a comma stays whole.
public func surname(_ name: String) -> String {
    let first = name.split(separator: ",").first.map(String.init) ?? name
    return first.trimmingCharacters(in: .whitespaces)
}

extension GameRow {
    /// `1`, `0` or `½` once the game is over.
    public func score(_ side: Side) -> String? {
        switch status?.trimmingCharacters(in: .whitespaces) {
        case "1-0": side == .white ? "1" : "0"
        case "0-1": side == .black ? "1" : "0"
        case "1/2-1/2": "½"
        default: nil
        }
    }

    public func player(_ side: Side) -> Player? {
        guard let players, players.count == 2 else { return nil }
        return players[side == .white ? 0 : 1]
    }
}

/// How long until a round: days, then hours and minutes, then a ticking clock.
public func countdown(_ seconds: Int) -> String {
    let s = max(0, seconds)
    if s >= 172_800 { return "\(s / 86_400) days" }
    if s >= 3600 { return "\(s / 3600)h \(s % 3600 / 60)m" }
    return clockText(s)
}
