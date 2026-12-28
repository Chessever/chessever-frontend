/// A square, 0 = a1, 7 = h1, 63 = h8.
public struct Square: Hashable, Sendable {
    public let index: Int
    public init(_ index: Int) { self.index = index }
    init?(file: Int, rank: Int) {
        guard (0..<8).contains(file), (0..<8).contains(rank) else { return nil }
        index = rank * 8 + file
    }
    public init?(_ name: String) {
        let c = Array(name.utf8)
        guard c.count == 2 else { return nil }
        self.init(file: Int(c[0]) - 97, rank: Int(c[1]) - 49)
    }
    public var file: Int { index & 7 }
    public var rank: Int { index >> 3 }
    public var name: String {
        String(decoding: [UInt8(97 + file), UInt8(49 + rank)], as: UTF8.self)
    }
}

public enum Side: Codable, Sendable {
    case white, black
    public var opposite: Side { self == .white ? .black : .white }
}

public enum Role: UInt8, Sendable {
    case pawn = 112, knight = 110, bishop = 98, rook = 114, queen = 113, king = 107
}

public struct Piece: Hashable, Sendable {
    public let side: Side
    public let role: Role
    /// The FEN letter: upper case for White.
    var letter: UInt8 { side == .white ? role.rawValue - 32 : role.rawValue }
    init(_ side: Side, _ role: Role) { self.side = side; self.role = role }
    /// `wK`, as the phone's piece pictures are named.
    public var fileName: String { (side == .white ? "w" : "b") + String(UnicodeScalar(role.rawValue - 32)) }
    public init?(letter: UInt8) {
        guard let role = Role(rawValue: letter | 32) else { return nil }
        self.init(letter < 97 ? .white : .black, role)
    }
}

/// Castling is written king to rook (`e1h1`), as dartchess does, which also
/// covers Chess960.
public struct Move: Hashable, Sendable {
    public let from: Square
    public let to: Square
    public let promotion: Role?
    init(from: Square, to: Square, promotion: Role?) {
        self.from = from; self.to = to; self.promotion = promotion
    }
    public init?(uci: String) {
        let c = Array(uci.utf8)
        guard c.count == 4 || c.count == 5, let from = Square(String(uci.prefix(2))),
              let to = Square(String(uci.dropFirst(2).prefix(2))) else { return nil }
        self.init(from: from, to: to, promotion: c.count == 5 ? Role(rawValue: c[4] | 32) : nil)
    }
    public var uci: String {
        from.name + to.name + (promotion.map { String(UnicodeScalar($0.rawValue)) } ?? "")
    }
}

/// Standard chess and Chess960. Must agree with dartchess on the phone:
/// watch/fixtures/rules.json holds both to the same games.
public struct Position: Sendable {
    var squares = [Piece?](repeating: nil, count: 64)
    public private(set) var turn = Side.white
    /// Where the rooks stand that may still castle.
    var castlingRooks = Set<Square>()
    var epSquare: Square?
    var halfmoves = 0
    public private(set) var fullmoves = 1

    public static let initial = Position(
        fen: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")!

    public func piece(at square: Square) -> Piece? { squares[square.index] }

    // MARK: FEN

    public init?(fen: String) {
        let parts = fen.split(whereSeparator: { $0 == "_" || $0.isWhitespace }).map(String.init)
        guard let board = parts.first, parts.count <= 6 else { return nil }
        let ranks = board.split(separator: "/", omittingEmptySubsequences: false)
        guard ranks.count == 8 else { return nil }
        for (row, text) in ranks.enumerated() {
            var file = 0
            for c in text.utf8 {
                if (49...56).contains(c) { file += Int(c) - 48; continue }
                guard file < 8, let piece = Piece(letter: c) else { return nil }
                squares[(7 - row) * 8 + file] = piece
                file += 1
            }
            guard file == 8 else { return nil }
        }
        if parts.count > 1 {
            guard parts[1] == "w" || parts[1] == "b" else { return nil }
            turn = parts[1] == "w" ? .white : .black
        }
        if parts.count > 2, parts[2] != "-" {
            for c in parts[2].utf8 {
                let side: Side = c < 97 ? .white : .black
                let first = side == .white ? 0 : 56, lower = c | 32
                if (97...104).contains(lower) {
                    castlingRooks.insert(Square(first + Int(lower) - 97))
                } else if lower == Role.king.rawValue || lower == Role.queen.rawValue {
                    let short = lower == Role.king.rawValue
                    let men = (first..<first + 8).filter {
                        squares[$0] == Piece(side, .rook) || squares[$0] == Piece(side, .king)
                    }
                    if let man = short ? men.last : men.first, squares[man]?.role == .rook {
                        castlingRooks.insert(Square(man))
                    }
                } else { return nil }
            }
        }
        if parts.count > 3, parts[3] != "-" {
            guard let square = Square(parts[3]) else { return nil }
            epSquare = square
        }
        func counter(_ i: Int, _ fallback: Int) -> Int? {
            guard parts.count > i else { return fallback }
            guard parts[i].utf8.count <= 4, parts[i].utf8.allSatisfy({ (48...57).contains($0) })
            else { return nil }
            return Int(parts[i])
        }
        guard let half = counter(4, 0), let full = counter(5, 1) else { return nil }
        halfmoves = half
        fullmoves = max(1, full)
        // The same positions dartchess refuses to set up.
        guard squares.filter({ $0?.role == .king }).count == 2,
              let theirs = king(turn.opposite), king(turn) != nil,
              !isAttacked(theirs, by: turn),
              !(Array(0..<8) + Array(56..<64)).contains(where: { squares[$0]?.role == .pawn })
        else { return nil }
        // Rights only count with the rook in place and the king on its back rank.
        castlingRooks = castlingRooks.filter { rook in
            let side: Side = rook.rank == 0 ? .white : .black
            return squares[rook.index] == Piece(side, .rook) && king(side)?.rank == rook.rank
        }
        // An en passant square must sit behind a pawn that just moved two.
        if let ep = epSquare {
            let step = turn == .white ? -8 : 8
            if ep.rank != (turn == .white ? 5 : 2) || squares[ep.index] != nil
                || squares[ep.index - step] != nil
                || squares[ep.index + step] != Piece(turn.opposite, .pawn) { epSquare = nil }
        }
    }

    /// The board as the app stores it. The en passant square appears only
    /// when the capture is legal.
    public var fen: String {
        var out = [UInt8]()
        for rank in (0..<8).reversed() {
            var empty: UInt8 = 0
            for file in 0..<8 {
                if let piece = squares[rank * 8 + file] {
                    if empty > 0 { out.append(48 + empty); empty = 0 }
                    out.append(piece.letter)
                } else { empty += 1 }
            }
            if empty > 0 { out.append(48 + empty) }
            if rank > 0 { out.append(47) }
        }
        var castling = ""
        for side in [Side.white, .black] {
            let first = side == .white ? 0 : 56
            let rooks = (first..<first + 8).filter { squares[$0] == Piece(side, .rook) }
            guard let king = king(side) else { continue }
            for rook in castlingRooks.map(\.index).filter({ $0 >> 3 == first >> 3 }).sorted(by: >) {
                let letter: String
                if rook == rooks.first, rook < king.index { letter = "q" }
                else if rook == rooks.last, rook > king.index { letter = "k" }
                else { letter = String(Square(rook).name.first!) }
                castling += side == .white ? letter.uppercased() : letter
            }
        }
        return [
            String(decoding: out, as: UTF8.self), turn == .white ? "w" : "b",
            castling.isEmpty ? "-" : castling, legalEpSquare?.name ?? "-",
            String(min(halfmoves, 9999)), String(min(fullmoves, 9999)),
        ].joined(separator: " ")
    }

    private var legalEpSquare: Square? {
        guard let ep = epSquare else { return nil }
        let rank = ep.rank + (turn == .white ? -1 : 1)
        for file in [ep.file - 1, ep.file + 1] {
            if let from = Square(file: file, rank: rank), piece(at: from) == Piece(turn, .pawn),
               isLegal(Move(from: from, to: ep, promotion: nil)) { return ep }
        }
        return nil
    }

    // MARK: Attacks

    static let straight = [(1, 0), (-1, 0), (0, 1), (0, -1)]
    static let diagonal = [(1, 1), (1, -1), (-1, 1), (-1, -1)]
    static let jumps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)]

    func king(_ side: Side) -> Square? {
        squares.firstIndex(of: Piece(side, .king)).map(Square.init)
    }

    func isAttacked(_ target: Square, by side: Side) -> Bool {
        func has(_ df: Int, _ dr: Int, _ role: Role) -> Bool {
            Square(file: target.file + df, rank: target.rank + dr)
                .map { squares[$0.index] == Piece(side, role) } ?? false
        }
        let behind = side == .white ? -1 : 1
        if has(-1, behind, .pawn) || has(1, behind, .pawn) { return true }
        if Self.jumps.contains(where: { has($0.0, $0.1, .knight) }) { return true }
        for (rays, slider) in [(Self.straight, Role.rook), (Self.diagonal, .bishop)] {
            for (df, dr) in rays {
                if has(df, dr, .king) { return true }
                var file = target.file + df, rank = target.rank + dr
                while let square = Square(file: file, rank: rank) {
                    if let piece = squares[square.index] {
                        if piece.side == side, piece.role == slider || piece.role == .queen { return true }
                        break
                    }
                    file += df; rank += dr
                }
            }
        }
        return false
    }

    private func reaches(_ from: Square, _ to: Square, _ role: Role) -> Bool {
        let df = to.file - from.file, dr = to.rank - from.rank
        switch role {
        case .knight: return df * df + dr * dr == 5
        case .king: return max(abs(df), abs(dr)) == 1
        case .pawn:
            let up = turn == .white ? 1 : -1
            if abs(df) == 1, dr == up { return squares[to.index] != nil || to == epSquare }
            guard df == 0, squares[to.index] == nil else { return false }
            return dr == up || (dr == 2 * up && from.rank == (turn == .white ? 1 : 6)
                && squares[from.index + 8 * up] == nil)
        case .bishop, .rook, .queen:
            let line = df == 0 || dr == 0, slant = abs(df) == abs(dr)
            guard from != to, line && role != .bishop || slant && role != .rook else { return false }
            let step = dr.signum() * 8 + df.signum()
            var i = from.index + step
            while i != to.index { if squares[i] != nil { return false }; i += step }
            return true
        }
    }

    // MARK: Moves

    /// The castling rook when `move` is a castling move in either notation.
    private func castlingRook(_ move: Move) -> Square? {
        guard piece(at: move.from) == Piece(turn, .king) else { return nil }
        if castlingRooks.contains(move.to), piece(at: move.to) == Piece(turn, .rook) { return move.to }
        guard abs(move.to.index - move.from.index) == 2, move.from.file == 4 else { return nil }
        let short = move.to.index > move.from.index
        return castlingRooks.first { $0.rank == move.from.rank && ($0.index > move.from.index) == short }
    }

    private func canCastle(_ king: Square, _ rook: Square) -> Bool {
        let base = king.rank * 8, short = rook.index > king.index
        let kingTo = base + (short ? 6 : 2), rookTo = base + (short ? 5 : 3)
        let path = min(king.index, kingTo, rook.index, rookTo)...max(king.index, kingTo, rook.index, rookTo)
        let kingPath = min(king.index, kingTo)...max(king.index, kingTo)
        let between = min(king.index, rook.index)...max(king.index, rook.index)
        let needed = Set(kingPath).union(between).union([rookTo])
        for i in path where needed.contains(i) && i != king.index && i != rook.index {
            if squares[i] != nil { return false }
        }
        var without = self
        without.squares[king.index] = nil
        for i in kingPath where i != kingTo {
            if without.isAttacked(Square(i), by: turn.opposite) { return false }
        }
        without.squares[rook.index] = nil
        without.squares[rookTo] = Piece(turn, .rook)
        return !without.isAttacked(Square(kingTo), by: turn.opposite)
    }

    public func isLegal(_ move: Move) -> Bool {
        guard let piece = piece(at: move.from), piece.side == turn else { return false }
        if let promotion = move.promotion {
            guard piece.role == .pawn, move.to.rank == 0 || move.to.rank == 7,
                  promotion != .pawn, promotion != .king else { return false }
        }
        if let rook = castlingRook(move) {
            // A king one step from its rook can also just step the other way.
            if canCastle(move.from, rook) { return true }
        }
        guard squares[move.to.index]?.side != turn, reaches(move.from, move.to, piece.role)
        else { return false }
        var after = self
        after.apply(move)
        return !after.isAttacked(after.king(turn)!, by: turn.opposite)
    }

    /// Plays a move the caller has checked with `isLegal`.
    public mutating func play(_ move: Move) {
        apply(move)
        turn = turn.opposite
    }

    private mutating func apply(_ move: Move) {
        guard let piece = piece(at: move.from) else { return }
        let ep = epSquare
        epSquare = nil
        if turn == .black { fullmoves += 1 }
        halfmoves += 1
        if let rook = castlingRook(move), canCastle(move.from, rook) {
            let base = move.from.rank * 8, short = rook.index > move.from.index
            squares[move.from.index] = nil
            squares[rook.index] = nil
            squares[base + (short ? 6 : 2)] = piece
            squares[base + (short ? 5 : 3)] = Piece(turn, .rook)
            castlingRooks = castlingRooks.filter { $0.rank != move.from.rank }
            return
        }
        if squares[move.to.index] != nil || piece.role == .pawn { halfmoves = 0 }
        squares[move.from.index] = nil
        squares[move.to.index] = Piece(turn, move.promotion ?? piece.role)
        castlingRooks.remove(move.to)
        switch piece.role {
        case .pawn:
            if move.to == ep { squares[move.to.index + (turn == .white ? -8 : 8)] = nil }
            if abs(move.to.index - move.from.index) == 16 {
                epSquare = Square((move.to.index + move.from.index) / 2)
            }
        case .rook: castlingRooks.remove(move.from)
        case .king: castlingRooks = castlingRooks.filter { $0.rank != (turn == .white ? 0 : 7) }
        default: break
        }
    }

    /// A legal move in standard notation, without `+` or `#`.
    public func san(_ move: Move) -> String {
        guard let piece = piece(at: move.from) else { return "" }
        if let rook = castlingRook(move), canCastle(move.from, rook) {
            return rook.index > move.from.index ? "O-O" : "O-O-O"
        }
        let takes = squares[move.to.index] != nil || (piece.role == .pawn && move.from.file != move.to.file)
        if piece.role == .pawn {
            let promotion = move.promotion.map { "=" + String(UnicodeScalar($0.rawValue - 32)) } ?? ""
            return (takes ? move.from.name.prefix(1) + "x" : "") + move.to.name + promotion
        }
        let rivals = squares.indices.map(Square.init).filter {
            $0 != move.from && self.piece(at: $0) == piece
                && isLegal(Move(from: $0, to: move.to, promotion: nil))
        }
        var origin = ""
        if !rivals.isEmpty {
            let sameFile = rivals.contains { $0.file == move.from.file }
            let sameRank = rivals.contains { $0.rank == move.from.rank }
            origin = !sameFile ? String(move.from.name.prefix(1))
                : !sameRank ? String(move.from.name.suffix(1)) : move.from.name
        }
        return String(UnicodeScalar(piece.role.rawValue - 32)) + origin + (takes ? "x" : "") + move.to.name
    }

    var isCheck: Bool { king(turn).map { isAttacked($0, by: turn.opposite) } ?? false }

    /// Who has given mate; nil when the side to move still has a move.
    public var winner: Side? {
        guard isCheck else { return nil }
        let all = squares.indices.map(Square.init)
        let escapes = all.contains { from in piece(at: from)?.side == turn && all.contains { isLegal(Move(from: from, to: $0, promotion: nil)) } }
        return escapes ? nil : turn.opposite
    }

    /// Reads a move in standard notation. Nil when it is illegal, ambiguous
    /// or not a move.
    public func parse(san text: String) -> Move? {
        var san = Array(text.utf8.prefix { !"!?#+".utf8.contains($0) })
        if san == Array("O-O".utf8) || san == Array("O-O-O".utf8) {
            guard let king = king(turn) else { return nil }
            let short = san.count == 3
            guard let rook = castlingRooks.first(where: {
                $0.rank == king.rank && ($0.index > king.index) == short
            }), canCastle(king, rook) else { return nil }
            return Move(from: king, to: rook, promotion: nil)
        }
        func square(_ c: ArraySlice<UInt8>) -> Square? { Square(String(decoding: c, as: UTF8.self)) }
        let captures = san.contains(120)
        var pawnRank: Int?
        if let c = san.first, (49...56).contains(c) { pawnRank = Int(c) - 49; san.removeFirst() }
        guard let first = san.first else { return nil }
        if (97...104).contains(first) {
            if captures {
                guard san.count > 2, san[1] == 120 else { return nil }
                san.removeFirst(2)
            }
            var promotion: Role?
            if san.contains(61) {
                guard san.count > 2, san[san.count - 2] == 61 else { return nil }
                promotion = Role(rawValue: san.last! | 32)
                san.removeLast(2)
            }
            guard san.count == 2, let to = square(san[...]) else { return nil }
            // The nearest pawn behind the destination on its file.
            let step = turn == .white ? -1 : 1
            var rank = to.rank + step
            while (0..<8).contains(rank) {
                let from = Square(rank * 8 + Int(first) - 97)
                if squares[from.index] == Piece(turn, .pawn), pawnRank == nil || pawnRank == rank {
                    let move = Move(from: from, to: to, promotion: promotion)
                    return isLegal(move) ? move : nil
                }
                rank += step
            }
            return nil
        }
        guard san.count >= 3, let to = square(san.suffix(2)) else { return nil }
        san.removeLast(2)
        if captures {
            guard san.last == 120 else { return nil }
            san.removeLast()
        }
        guard let letter = san.first, let role = Role(rawValue: letter | 32), role != .pawn
        else { return nil }
        let origin = san.dropFirst()
        guard origin.count <= 2 else { return nil }
        var found: Move?
        for i in 0..<64 where squares[i] == Piece(turn, role) {
            let from = Square(i)
            if origin.count == 2 {
                guard let exact = square(origin) else { return nil }
                if exact != from { continue }
            } else if let c = origin.first {
                if (49...56).contains(c) { if from.rank != Int(c) - 49 { continue } }
                else if (97...104).contains(c) { if from.file != Int(c) - 97 { continue } }
                else { return nil }
            }
            let move = Move(from: from, to: to, promotion: nil)
            guard isLegal(move) else { continue }
            if found != nil { return nil }
            found = move
        }
        return found
    }
}
