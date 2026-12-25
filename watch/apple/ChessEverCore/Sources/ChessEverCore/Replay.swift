/// One position of a game as the watch replays it.
public struct ReplayPosition: Hashable, Codable, Sendable {
    public let fen: String
    /// The move that led here in the feed's notation; empty at the start.
    public let san: String
    public let uci: String?
    /// `22… Qxb2`, or `Start position`.
    public let label: String
    /// Seconds the player had left after this move, when the feed says so.
    public let clock: Double?
    public let eval: Evaluation?
}

/// The main line of a PGN. Empty when the game has no moves, contains an
/// illegal one, or is a variant other than Chess960: the watch then keeps the
/// relay's position instead of showing a wrong one.
public func replayPositions(pgn: String?) -> [ReplayPosition] {
    guard let pgn, pgn.utf16.count <= 262_144 else { return [] }
    let game = PgnMainline(pgn)
    guard standardVariants.contains(game.headers["Variant"]?.lowercased() ?? "chess"),
          var position = game.headers["FEN"].map({ Position(fen: $0) }) ?? .initial,
          !game.moves.isEmpty, game.moves.count <= 512 else { return [] }
    var out = [ReplayPosition(
        fen: position.fen, san: "", uci: nil, label: "Start position", clock: nil, eval: nil)]
    for (san, comments) in game.moves {
        guard let move = position.parse(san: san) else { return [] }
        let label = "\(position.fullmoves)\(position.turn == .white ? "." : "…") \(san)"
        position.play(move)
        out.append(ReplayPosition(
            fen: position.fen, san: san, uci: move.uci, label: label,
            clock: comments.lazy.compactMap(PgnMainline.clock).first,
            eval: comments.lazy.compactMap(PgnMainline.eval).first))
    }
    return out
}

/// Where a slip has just handed the side to move a winning advantage that its
/// next move kept. Read from the evaluations inside the PGN.
public func turningPoint(in moves: [ReplayPosition]) -> Int? {
    moves.indices.dropFirst(16).dropLast(1).first { i in
        guard let before = moves[i - 1].eval?.pawns, let now = moves[i].eval?.pawns,
              let after = moves[i + 1].eval?.pawns else { return false }
        let side: Double = moves[i].fen.contains(" w ") ? 1 : -1
        return before * side < 1 && now * side >= 2.5 && after * side >= now * side - 0.5
    }
}

/// Going through a game with the Crown while it is still being played. At the
/// last move the board follows the game; an earlier move stays put.
public struct Replay: Sendable {
    public private(set) var positions = [ReplayPosition]()
    public private(set) var index = 0
    public init() {}

    public var last: Int { max(0, positions.count - 1) }
    public var followsGame: Bool { index == last }
    public var shown: ReplayPosition? { positions.indices.contains(index) ? positions[index] : nil }

    public mutating func update(_ new: [ReplayPosition]) {
        guard !new.isEmpty else { return }
        let follow = followsGame
        positions = new
        index = follow ? last : min(index, last)
    }

    /// Adds the relay's newest move. False when it does not continue the
    /// loaded moves, which then have to be read again.
    public mutating func follow(_ game: GameRow) -> Bool {
        guard isBehind(game.fen) else { return true }
        guard let end = positions.last, let uci = game.lastMove, let move = Move(uci: uci),
              var position = Position(fen: end.fen), position.isLegal(move) else { return false }
        let number = "\(position.fullmoves)\(position.turn == .white ? "." : "…") "
        var san = position.san(move)
        position.play(move)
        if position.isCheck { san += "+" }
        let next = ReplayPosition(fen: position.fen, san: san, uci: uci, label: number + san, clock: nil, eval: nil)
        guard next.fen.split(separator: " ").prefix(2) == game.fen?.split(separator: " ").prefix(2) else { return false }
        update(positions + [next])
        return true
    }

    public mutating func go(to position: Int) { index = min(max(position, 0), last) }

    /// The relay's position when it is already past the loaded moves.
    public func isBehind(_ fen: String?) -> Bool {
        guard let fen, let end = positions.last else { return fen != nil }
        return end.fen.split(separator: " ").prefix(2) != fen.split(separator: " ").prefix(2)
    }

    /// A move that changed the game: worth a stronger tap under the finger.
    public var isTurningPoint: Bool {
        guard index > 0, let a = positions[index - 1].eval?.pawns, let b = shown?.eval?.pawns else { return false }
        return abs(a - b) >= 1.5 && min(abs(a), abs(b)) < 5
    }
}

private let standardVariants: Set<String> = [
    "chess", "chess960", "chess 960", "standard", "from position", "classical", "normal",
    "fischerandom", "fischerrandom", "fischer random",
]

/// Headers and main line with their comments; variations are skipped.
struct PgnMainline {
    private(set) var headers = [String: String]()
    private(set) var moves = [(san: String, comments: [String])]()

    init(_ pgn: String) {
        let text = Array(pgn.utf8)
        var i = text.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
        var depth = 0
        var lineStart = true
        while i < text.count {
            let c = text[i]
            if c == 10 { lineStart = true; i += 1; continue }
            if lineStart, c == 37 { i = Self.end(of: 10, in: text, from: i); continue }
            if c == 32 || c == 9 || c == 13 { i += 1; continue }
            lineStart = false
            if c == 91, moves.isEmpty, depth == 0, let (key, value, next) = Self.header(text, i) {
                headers[key] = value
                i = next
            } else if c == 123 {
                let close = Self.end(of: 125, in: text, from: i)
                if depth == 0, !moves.isEmpty {
                    moves[moves.count - 1].comments.append(
                        String(decoding: text[(i + 1)..<close], as: UTF8.self))
                }
                i = min(close + 1, text.count)
            } else if c == 59 {
                i = Self.end(of: 10, in: text, from: i)
            } else if c == 40 {
                depth += 1; i += 1
            } else if c == 41 {
                depth = max(0, depth - 1); i += 1
            } else if let length = Self.move(text, i) {
                if depth == 0 {
                    var san = String(decoding: text[i..<(i + length)], as: UTF8.self)
                    if san.hasPrefix("0") { san = String(san.map { $0 == "0" ? "O" : $0 }) }
                    moves.append((san, []))
                }
                i += length
            } else { i += 1 }
        }
    }

    private static func end(of byte: UInt8, in text: [UInt8], from start: Int) -> Int {
        text[start...].firstIndex(of: byte) ?? text.count
    }

    private static func header(_ t: [UInt8], _ start: Int) -> (String, String, Int)? {
        var i = start + 1
        let keyStart = i
        while i < t.count, t[i] > 32, t[i] != 34, t[i] != 93 { i += 1 }
        let key = String(decoding: t[keyStart..<i], as: UTF8.self)
        while i < t.count, t[i] == 32 || t[i] == 9 { i += 1 }
        guard !key.isEmpty, i < t.count, t[i] == 34 else { return nil }
        i += 1
        var value = [UInt8]()
        while i < t.count, t[i] != 34 {
            guard t[i] != 10 else { return nil }
            if t[i] == 92, i + 1 < t.count, t[i + 1] == 34 || t[i + 1] == 92 { i += 1 }
            value.append(t[i])
            i += 1
        }
        guard i + 1 < t.count, t[i + 1] == 93 else { return nil }
        return (key, String(decoding: value, as: UTF8.self), i + 2)
    }

    /// The length of the move written at `i`, or nil. A null move counts: it
    /// is not legal, so it ends the replay as it does on the phone.
    private static func move(_ t: [UInt8], _ i: Int) -> Int? {
        func at(_ k: Int) -> UInt8 { k < t.count ? t[k] : 0 }
        func has(_ s: String, _ k: Int) -> Bool { t[k...].starts(with: s.utf8) }
        for castle in ["O-O-O", "0-0-0", "O-O", "0-0"] where has(castle, i) {
            let n = castle.utf8.count
            return at(i + n) == 43 || at(i + n) == 35 ? n + 1 : n
        }
        for null in ["--", "Z0", "0000", "@@@@"] where has(null, i) { return null.utf8.count }
        func file(_ c: UInt8) -> Bool { (97...104).contains(c) }
        func rank(_ c: UInt8) -> Bool { (49...56).contains(c) }
        let piece = "NBKRQ".utf8.contains(at(i)) ? 1 : 0
        // Longest origin first, as a backtracking pattern would read it.
        for (f, r, x) in [(1, 1, 1), (1, 1, 0), (1, 0, 1), (1, 0, 0), (0, 1, 1), (0, 1, 0), (0, 0, 1), (0, 0, 0)] {
            var k = i + piece
            if f == 1 { guard file(at(k)) else { continue }; k += 1 }
            if r == 1 { guard rank(at(k)) else { continue }; k += 1 }
            if x == 1 { guard at(k) == 120 || at(k) == 45 else { continue }; k += 1 }
            guard file(at(k)), rank(at(k + 1)) else { continue }
            k += 2
            let roles = "nbrqkNBRQK".utf8
            if at(k) == 61, roles.contains(at(k + 1)) { k += 2 } else if roles.contains(at(k)) { k += 1 }
            if at(k) == 43 || at(k) == 35 { k += 1 }
            return k - i
        }
        return nil
    }

    /// What follows `[%name ` up to `]`.
    private static func command(_ name: String, in comment: String) -> Substring? {
        guard let start = comment.range(of: "[%\(name) ")?.upperBound,
              let end = comment[start...].firstIndex(of: "]") else { return nil }
        return comment[start..<end]
    }

    static func clock(_ comment: String) -> Double? {
        guard let parts = command("clk", in: comment)?.split(separator: ":"), parts.count == 3,
              let h = Int(parts[0]), let m = Int(parts[1]), let s = Double(parts[2]), s >= 0
        else { return nil }
        return Double(h * 3600 + m * 60) + s
    }

    static func eval(_ comment: String) -> Evaluation? {
        guard let value = command("eval", in: comment)?.split(separator: ",").first else { return nil }
        if value.first == "#" { return Int(value.dropFirst()).map(Evaluation.mate) }
        return Double(value).map { .centipawns(Int(($0 * 100).rounded())) }
    }
}
