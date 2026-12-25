import Foundation

/// An engine's view from White's side.
public enum Evaluation: Hashable, Sendable {
    case centipawns(Int)
    /// Mate in this many moves; negative for Black.
    case mate(Int)

    /// White's share of the bar. The same curve as the phone's bar
    /// (`_normalizedEvalToRatio` in evaluation_bar_widget.dart).
    public var whiteShare: Double {
        let pawns: Double = switch self {
        case .centipawns(let cp): Double(cp) / 100
        case .mate(let moves): moves > 0 ? 10 : -10
        }
        let share = 1 / (1 + exp(-min(max(pawns, -20), 20) / 3))
        return min(max(share, 0.02), 0.98)
    }

    /// `+1.3`, `−0.4`, `#3`, `#−2`.
    public var label: String {
        switch self {
        case .mate(let moves): return moves > 0 ? "#\(moves)" : "#−\(-moves)"
        case .centipawns(let cp):
            return (cp < 0 ? "−" : "+") + String(format: "%.1f", abs(Double(cp) / 100))
        }
    }
}

/// The part of a `games` row the watch needs. Missing values stay missing.
public struct GameRow: Decodable, Sendable {
    public struct Player: Decodable, Sendable {
        public let name: String?
        public let title: String?
        public let rating: Double?
        public let fideId: Double?
        public let fed: String?
        /// Hundredths of a second.
        public let clock: Double?
    }
    public let id: String
    public let fen: String?
    public let status: String?
    public let players: [Player]?
    public let lastMove: String?
    public let lastMoveTime: String?
    public let lastClockWhite: Double?
    public let lastClockBlack: Double?

    enum CodingKeys: String, CodingKey {
        case id, fen, status, players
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

    /// Relay clocks are the seconds left at `last_move_time`; only the side
    /// to move spends time after it. Without that time nothing is guessed.
    public func remainingSeconds(_ side: Side, now: Date) -> Int? {
        let players = players ?? []
        let index = side == .white ? 0 : 1
        let own = players.count > index ? players[index].clock ?? 0 : 0
        guard let reported = (side == .white ? lastClockWhite : lastClockBlack).map({ Int($0) })
            ?? (own > 0 ? Int(own) / 100 : nil) else { return nil }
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

/// Turns the Crown into moves: one step per detent, and an immediate answer
/// when the direction changes or the game's end is reached.
public struct ReplayDial: Sendable {
    public static let detent = 0.25
    private var travel = 0.0
    public init() {}

    public mutating func turn(_ delta: Double, index: Int, last: Int) -> Int {
        guard delta.isFinite else { return index }
        if (travel > 0 && delta < 0) || (travel < 0 && delta > 0) { travel = 0 }
        travel += delta
        let steps = Int((travel / Self.detent).rounded(.towardZero))
        guard steps != 0 else { return index }
        travel -= Double(steps) * Self.detent
        let next = min(max(index + steps, 0), last)
        if next == 0 || next == last { travel = 0 }
        return next
    }
}
