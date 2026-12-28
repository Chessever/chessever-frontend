package com.chessever.watch

/** A square, 0 = a1, 7 = h1, 63 = h8. */
@JvmInline
value class Square(val index: Int) {
    val file get() = index and 7
    val rank get() = index shr 3
    val name get() = "${'a' + file}${'1' + rank}"

    companion object {
        fun at(file: Int, rank: Int) = if (file in 0..7 && rank in 0..7) Square(rank * 8 + file) else null
        fun of(name: String) = if (name.length == 2) at(name[0] - 'a', name[1] - '1') else null
    }
}

enum class Side { WHITE, BLACK; val opposite get() = if (this == WHITE) BLACK else WHITE }

enum class Role(val letter: Char) {
    PAWN('p'), KNIGHT('n'), BISHOP('b'), ROOK('r'), QUEEN('q'), KING('k');
    companion object { fun of(letter: Char) = entries.firstOrNull { it.letter == letter.lowercaseChar() } }
}

data class Piece(val side: Side, val role: Role) {
    val letter get() = if (side == Side.WHITE) role.letter.uppercaseChar() else role.letter
    /** `wK`, as the phone's piece pictures are named. */
    val fileName get() = (if (side == Side.WHITE) "w" else "b") + role.letter.uppercaseChar()
    companion object {
        fun of(letter: Char) = Role.of(letter)?.let { Piece(if (letter.isUpperCase()) Side.WHITE else Side.BLACK, it) }
    }
}

/** Castling is written king to rook (`e1h1`), as dartchess does, which also covers Chess960. */
data class Move(val from: Square, val to: Square, val promotion: Role? = null) {
    val uci get() = from.name + to.name + (promotion?.letter ?: "")
    companion object {
        fun of(uci: String): Move? {
            if (uci.length !in 4..5) return null
            return Move(Square.of(uci.take(2)) ?: return null, Square.of(uci.substring(2, 4)) ?: return null, uci.getOrNull(4)?.let(Role::of))
        }
    }
}

/**
 * Standard chess and Chess960. Must agree with dartchess on the phone:
 * watch/fixtures/rules.json holds all three apps to the same games.
 */
class Position private constructor(
    private val squares: Array<Piece?>,
    val turn: Side,
    /** Where the rooks stand that may still castle. */
    private val castlingRooks: Set<Square>,
    private val epSquare: Square?,
    private val halfmoves: Int,
    val fullmoves: Int,
) {
    fun pieceAt(square: Square) = squares[square.index]

    private fun king(side: Side) = squares.indexOfFirst { it?.role == Role.KING && it.side == side }.takeIf { it >= 0 }?.let(::Square)

    val isCheck get() = king(turn)?.let { attacked(squares, it, turn.opposite) } ?: false

    /** The en passant square appears only when the capture is legal. */
    val fen: String
        get() {
            val board = (7 downTo 0).joinToString("/") { rank ->
                buildString {
                    var empty = 0
                    for (file in 0..7) {
                        val piece = squares[rank * 8 + file]
                        if (piece == null) { empty++; continue }
                        if (empty > 0) { append(empty); empty = 0 }
                        append(piece.letter)
                    }
                    if (empty > 0) append(empty)
                }
            }
            val castling = Side.entries.joinToString("") { side ->
                val rank = if (side == Side.WHITE) 0 else 7
                val rooks = (rank * 8..rank * 8 + 7).filter { squares[it] == Piece(side, Role.ROOK) }
                val king = king(side) ?: return@joinToString ""
                castlingRooks.filter { it.rank == rank }.sortedByDescending { it.index }.joinToString("") { rook ->
                    val letter = when {
                        rook.index == rooks.firstOrNull() && rook.index < king.index -> "q"
                        rook.index == rooks.lastOrNull() && rook.index > king.index -> "k"
                        else -> rook.name.take(1)
                    }
                    if (side == Side.WHITE) letter.uppercase() else letter
                }
            }
            return listOf(
                board, if (turn == Side.WHITE) "w" else "b", castling.ifEmpty { "-" }, legalEpSquare()?.name ?: "-",
                minOf(halfmoves, 9999), minOf(fullmoves, 9999),
            ).joinToString(" ")
        }

    private fun legalEpSquare(): Square? {
        val ep = epSquare ?: return null
        val rank = ep.rank + if (turn == Side.WHITE) -1 else 1
        return ep.takeIf {
            listOf(ep.file - 1, ep.file + 1).any { file ->
                val from = Square.at(file, rank)
                from != null && pieceAt(from) == Piece(turn, Role.PAWN) && isLegal(Move(from, ep))
            }
        }
    }

    private fun reaches(from: Square, to: Square, role: Role): Boolean {
        val df = to.file - from.file
        val dr = to.rank - from.rank
        return when (role) {
            Role.KNIGHT -> df * df + dr * dr == 5
            Role.KING -> maxOf(kotlin.math.abs(df), kotlin.math.abs(dr)) == 1
            Role.PAWN -> {
                val up = if (turn == Side.WHITE) 1 else -1
                when {
                    kotlin.math.abs(df) == 1 && dr == up -> pieceAt(to) != null || to == epSquare
                    df != 0 || pieceAt(to) != null -> false
                    else -> dr == up || (dr == 2 * up && from.rank == (if (turn == Side.WHITE) 1 else 6) && squares[from.index + 8 * up] == null)
                }
            }
            else -> {
                val line = df == 0 || dr == 0
                val slant = kotlin.math.abs(df) == kotlin.math.abs(dr)
                if (from == to || !(line && role != Role.BISHOP || slant && role != Role.ROOK)) return false
                val step = Integer.signum(dr) * 8 + Integer.signum(df)
                var i = from.index + step
                while (i != to.index) { if (squares[i] != null) return false; i += step }
                true
            }
        }
    }

    /** The castling rook when [move] is a castling move in either notation. */
    private fun castlingRook(move: Move): Square? {
        if (pieceAt(move.from) != Piece(turn, Role.KING)) return null
        if (move.to in castlingRooks && pieceAt(move.to) == Piece(turn, Role.ROOK)) return move.to
        if (kotlin.math.abs(move.to.index - move.from.index) != 2 || move.from.file != 4) return null
        val short = move.to.index > move.from.index
        return castlingRooks.firstOrNull { it.rank == move.from.rank && (it.index > move.from.index) == short }
    }

    private fun canCastle(king: Square, rook: Square): Boolean {
        val base = king.rank * 8
        val short = rook.index > king.index
        val kingTo = base + if (short) 6 else 2
        val rookTo = base + if (short) 5 else 3
        val kingPath = minOf(king.index, kingTo)..maxOf(king.index, kingTo)
        val between = minOf(king.index, rook.index)..maxOf(king.index, rook.index)
        if ((kingPath + between + rookTo).any { it != king.index && it != rook.index && squares[it] != null }) return false
        val without = squares.copyOf()
        without[king.index] = null
        if (kingPath.any { it != kingTo && attacked(without, Square(it), turn.opposite) }) return false
        without[rook.index] = null
        without[rookTo] = Piece(turn, Role.ROOK)
        return !attacked(without, Square(kingTo), turn.opposite)
    }

    fun isLegal(move: Move): Boolean {
        val piece = pieceAt(move.from) ?: return false
        if (piece.side != turn) return false
        move.promotion?.let {
            if (piece.role != Role.PAWN || move.to.rank !in listOf(0, 7) || it == Role.PAWN || it == Role.KING) return false
        }
        castlingRook(move)?.let { if (canCastle(move.from, it)) return true }
        if (pieceAt(move.to)?.side == turn || !reaches(move.from, move.to, piece.role)) return false
        val after = after(move)
        return !attacked(after.squares, after.king(turn)!!, turn.opposite)
    }

    /** Who has given mate; null when the side to move still has a move. */
    val winner: Side?
        get() {
            if (!isCheck) return null
            val escapes = squares.indices.any { from -> squares[from]?.side == turn && (0..63).any { isLegal(Move(Square(from), Square(it))) } }
            return if (escapes) null else turn.opposite
        }

    /** The position after a move the caller has checked with [isLegal]. */
    fun after(move: Move): Position {
        val piece = pieceAt(move.from) ?: return this
        val board = squares.copyOf()
        val next = fullmoves + if (turn == Side.BLACK) 1 else 0
        val rook = castlingRook(move)
        board[move.from.index] = null
        if (rook != null && canCastle(move.from, rook)) {
            val base = move.from.rank * 8
            val short = rook.index > move.from.index
            board[rook.index] = null
            board[base + if (short) 6 else 2] = piece
            board[base + if (short) 5 else 3] = Piece(turn, Role.ROOK)
            return Position(board, turn.opposite, castlingRooks.filterTo(mutableSetOf()) { it.rank != move.from.rank }, null, halfmoves + 1, next)
        }
        val quiet = pieceAt(move.to) == null && piece.role != Role.PAWN
        board[move.to.index] = Piece(turn, move.promotion ?: piece.role)
        var rooks = castlingRooks - move.to
        var ep: Square? = null
        when (piece.role) {
            Role.PAWN -> {
                if (move.to == epSquare) board[move.to.index + if (turn == Side.WHITE) -8 else 8] = null
                if (kotlin.math.abs(move.to.index - move.from.index) == 16) ep = Square((move.to.index + move.from.index) / 2)
            }
            Role.ROOK -> rooks = rooks - move.from
            Role.KING -> rooks = rooks.filterTo(mutableSetOf()) { it.rank != if (turn == Side.WHITE) 0 else 7 }
            else -> {}
        }
        return Position(board, turn.opposite, rooks, ep, if (quiet) halfmoves + 1 else 0, next)
    }

    /** A legal move in standard notation, without `+` or `#`. */
    fun san(move: Move): String {
        val piece = pieceAt(move.from) ?: return ""
        castlingRook(move)?.let { if (canCastle(move.from, it)) return if (it.index > move.from.index) "O-O" else "O-O-O" }
        val takes = pieceAt(move.to) != null || (piece.role == Role.PAWN && move.from.file != move.to.file)
        if (piece.role == Role.PAWN) {
            return (if (takes) move.from.name.take(1) + "x" else "") + move.to.name + (move.promotion?.let { "=" + it.letter.uppercaseChar() } ?: "")
        }
        val rivals = squares.indices.map(::Square).filter { it != move.from && pieceAt(it) == piece && isLegal(Move(it, move.to)) }
        val origin = when {
            rivals.isEmpty() -> ""
            rivals.none { it.file == move.from.file } -> move.from.name.take(1)
            rivals.none { it.rank == move.from.rank } -> move.from.name.drop(1)
            else -> move.from.name
        }
        return "${piece.role.letter.uppercaseChar()}$origin${if (takes) "x" else ""}${move.to.name}"
    }

    /** Reads a move in standard notation. Null when it is illegal, ambiguous or not a move. */
    fun parse(text: String): Move? {
        var san = text.takeWhile { it !in "!?#+" }
        if (san == "O-O" || san == "O-O-O") {
            val king = king(turn) ?: return null
            val rook = castlingRooks.firstOrNull { it.rank == king.rank && (it.index > king.index) == (san.length == 3) } ?: return null
            return if (canCastle(king, rook)) Move(king, rook) else null
        }
        val captures = 'x' in san
        var pawnRank: Int? = null
        if (san.firstOrNull() in '1'..'8') { pawnRank = san[0] - '1'; san = san.drop(1) }
        val first = san.firstOrNull() ?: return null
        if (first in 'a'..'h') {
            if (captures) { if (san.length < 3 || san[1] != 'x') return null; san = san.drop(2) }
            var promotion: Role? = null
            if ('=' in san) {
                if (san.length < 3 || san[san.length - 2] != '=') return null
                promotion = Role.of(san.last())
                san = san.dropLast(2)
            }
            val to = Square.of(san) ?: return null
            // The nearest pawn behind the destination on its file.
            val step = if (turn == Side.WHITE) -1 else 1
            var rank = to.rank + step
            while (rank in 0..7) {
                val from = Square(rank * 8 + (first - 'a'))
                if (pieceAt(from) == Piece(turn, Role.PAWN) && (pawnRank == null || pawnRank == rank)) {
                    return Move(from, to, promotion).takeIf(::isLegal)
                }
                rank += step
            }
            return null
        }
        if (san.length < 3) return null
        val to = Square.of(san.takeLast(2)) ?: return null
        san = san.dropLast(2)
        if (captures) { if (san.last() != 'x') return null; san = san.dropLast(1) }
        val role = san.firstOrNull()?.let(Role::of)?.takeIf { it != Role.PAWN } ?: return null
        val origin = san.drop(1)
        if (origin.length > 2 || (origin.length == 2 && Square.of(origin) == null)) return null
        if (origin.length == 1 && origin[0] !in '1'..'8' && origin[0] !in 'a'..'h') return null
        return squares.indices.map(::Square).filter { from ->
            pieceAt(from) == Piece(turn, role) && when {
                origin.length == 2 -> from.name == origin
                origin.isEmpty() -> true
                else -> origin[0] in from.name
            } && isLegal(Move(from, to))
        }.singleOrNull()?.let { Move(it, to) }
    }

    companion object {
        private val straight = listOf(1 to 0, -1 to 0, 0 to 1, 0 to -1)
        private val diagonal = listOf(1 to 1, 1 to -1, -1 to 1, -1 to -1)
        private val jumps = listOf(1 to 2, 2 to 1, 2 to -1, 1 to -2, -1 to -2, -2 to -1, -2 to 1, -1 to 2)

        val initial = of("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")!!

        private fun attacked(board: Array<Piece?>, target: Square, by: Side): Boolean {
            fun has(df: Int, dr: Int, role: Role) =
                Square.at(target.file + df, target.rank + dr)?.let { board[it.index] == Piece(by, role) } ?: false
            val behind = if (by == Side.WHITE) -1 else 1
            if (has(-1, behind, Role.PAWN) || has(1, behind, Role.PAWN)) return true
            if (jumps.any { has(it.first, it.second, Role.KNIGHT) }) return true
            for ((rays, slider) in listOf(straight to Role.ROOK, diagonal to Role.BISHOP)) for ((df, dr) in rays) {
                if (has(df, dr, Role.KING)) return true
                var square = Square.at(target.file + df, target.rank + dr)
                while (square != null) {
                    val piece = board[square.index]
                    if (piece != null) {
                        if (piece.side == by && (piece.role == slider || piece.role == Role.QUEEN)) return true
                        break
                    }
                    square = Square.at(square.file + df, square.rank + dr)
                }
            }
            return false
        }

        fun of(fen: String): Position? {
            val parts = fen.trim().split(Regex("[\\s_]+"))
            if (parts.size > 6) return null
            val ranks = parts[0].split("/")
            if (ranks.size != 8) return null
            val board = arrayOfNulls<Piece>(64)
            ranks.forEachIndexed { row, text ->
                var file = 0
                for (c in text) {
                    if (c in '1'..'8') { file += c - '0'; continue }
                    if (file > 7) return null
                    board[(7 - row) * 8 + file++] = Piece.of(c) ?: return null
                }
                if (file != 8) return null
            }
            val turn = when (parts.getOrElse(1) { "w" }) { "w" -> Side.WHITE; "b" -> Side.BLACK; else -> return null }
            fun king(side: Side) = board.indexOf(Piece(side, Role.KING)).takeIf { it >= 0 }?.let(::Square)
            // The same positions dartchess refuses to set up.
            if (board.count { it?.role == Role.KING } != 2 || king(turn) == null) return null
            if (attacked(board, king(turn.opposite) ?: return null, turn)) return null
            if ((0..7).any { board[it]?.role == Role.PAWN || board[56 + it]?.role == Role.PAWN }) return null
            val rooks = mutableSetOf<Square>()
            for (c in parts.getOrElse(2) { "-" }.takeIf { it != "-" } ?: "") {
                val side = if (c.isUpperCase()) Side.WHITE else Side.BLACK
                val base = if (side == Side.WHITE) 0 else 56
                val men = (base..base + 7).filter { board[it]?.side == side && board[it]?.role in listOf(Role.ROOK, Role.KING) }
                val rook = when (val lower = c.lowercaseChar()) {
                    in 'a'..'h' -> base + (lower - 'a')
                    'k' -> men.lastOrNull()
                    'q' -> men.firstOrNull()
                    else -> return null
                }
                // Rights only count with the rook in place and the king on its back rank.
                if (rook != null && board[rook] == Piece(side, Role.ROOK) && king(side)?.rank == base / 8) rooks += Square(rook)
            }
            var ep = parts.getOrElse(3) { "-" }.takeIf { it != "-" }?.let { Square.of(it) ?: return null }
            // An en passant square must sit behind a pawn that just moved two.
            ep?.let {
                val step = if (turn == Side.WHITE) -8 else 8
                if (it.rank != (if (turn == Side.WHITE) 5 else 2) || board[it.index] != null || board[it.index - step] != null ||
                    board[it.index + step] != Piece(turn.opposite, Role.PAWN)) ep = null
            }
            fun counter(i: Int, fallback: Int) = parts.getOrNull(i).let { if (it == null) fallback else it.takeIf { n -> n.matches(Regex("\\d{1,4}")) }?.toInt() }
            return Position(board, turn, rooks, ep, counter(4, 0) ?: return null, maxOf(1, counter(5, 1) ?: return null))
        }
    }
}

/** Only the pieces of a FEN: a relay may publish a position our rules would refuse. */
fun piecesIn(fen: String): Map<Square, Piece> = buildMap {
    fen.substringBefore(' ').split("/").take(8).forEachIndexed { row, text ->
        var file = 0
        for (c in text) {
            if (c in '1'..'8') { file += c - '0'; continue }
            val piece = Piece.of(c)
            if (piece != null && file < 8) put(Square((7 - row) * 8 + file), piece)
            file++
        }
    }
}
