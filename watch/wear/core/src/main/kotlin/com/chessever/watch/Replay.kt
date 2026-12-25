package com.chessever.watch

import kotlin.math.abs
import kotlin.math.min
import kotlin.math.roundToInt
import kotlinx.serialization.Serializable

/** One position of a game as the watch replays it. */
@Serializable
data class ReplayPosition(
    val fen: String,
    /** The move that led here in the feed's notation; empty at the start. */
    val san: String = "",
    val uci: String? = null,
    /** `22… Qxb2`, or `Start position`. */
    val label: String = "Start position",
    /** Seconds the player had left after this move, when the feed says so. */
    val clock: Double? = null,
    val eval: Evaluation? = null,
)

private val standardVariants = setOf(
    "chess", "chess960", "chess 960", "standard", "from position", "classical", "normal", "fischerandom", "fischerrandom", "fischer random",
)

private fun label(position: Position, san: String) = "${position.fullmoves}${if (position.turn == Side.WHITE) "." else "…"} $san"

/**
 * The main line of a PGN. Empty when the game has no moves, contains an
 * illegal one, or is a variant other than Chess960: the watch then keeps the
 * relay's position instead of showing a wrong one.
 */
fun replayPositions(pgn: String?): List<ReplayPosition> {
    if (pgn == null || pgn.length > 262_144) return emptyList()
    val game = PgnMainline(pgn)
    if ((game.headers["Variant"]?.lowercase() ?: "chess") !in standardVariants) return emptyList()
    var position = game.headers["FEN"].let { if (it == null) Position.initial else Position.of(it) ?: return emptyList() }
    if (game.moves.size !in 1..512) return emptyList()
    val out = mutableListOf(ReplayPosition(position.fen))
    for ((san, comments) in game.moves) {
        val move = position.parse(san) ?: return emptyList()
        val name = label(position, san)
        position = position.after(move)
        out += ReplayPosition(
            position.fen, san, move.uci, name,
            comments.firstNotNullOfOrNull(PgnMainline::clock), comments.firstNotNullOfOrNull(PgnMainline::eval),
        )
    }
    return out
}

/**
 * Where a slip has just handed the side to move a winning advantage that its
 * next move kept. Read from the evaluations inside the PGN.
 */
fun turningPoint(moves: List<ReplayPosition>): Int? = (16 until moves.size - 1).firstOrNull { i ->
    val before = moves[i - 1].eval?.pawns ?: return@firstOrNull false
    val now = moves[i].eval?.pawns ?: return@firstOrNull false
    val after = moves[i + 1].eval?.pawns ?: return@firstOrNull false
    val side = if (" w " in moves[i].fen) 1 else -1
    before * side < 1 && now * side >= 2.5 && after * side >= now * side - 0.5
}

/**
 * Going through a game with the crown while it is still being played. At the
 * last move the board follows the game; an earlier move stays put.
 */
data class Replay(val positions: List<ReplayPosition> = emptyList(), val index: Int = 0) {
    val last get() = maxOf(0, positions.size - 1)
    val followsGame get() = index == last
    val shown get() = positions.getOrNull(index)

    fun update(new: List<ReplayPosition>) =
        if (new.isEmpty()) this else Replay(new, if (followsGame) new.size - 1 else min(index, new.size - 1))

    fun go(to: Int) = copy(index = to.coerceIn(0, last))

    /** The relay's position when it is already past the loaded moves. */
    fun isBehind(fen: String?): Boolean {
        val end = positions.lastOrNull() ?: return fen != null
        return fen != null && end.fen.split(" ").take(2) != fen.split(" ").take(2)
    }

    /** Adds the relay's newest move. Null when it does not continue the loaded moves, which then have to be read again. */
    fun follow(game: GameRow): Replay? {
        if (!isBehind(game.fen)) return this
        val before = positions.lastOrNull()?.let { Position.of(it.fen) } ?: return null
        val move = game.lastMove?.let(Move::of)?.takeIf(before::isLegal) ?: return null
        val after = before.after(move)
        val san = before.san(move) + if (after.isCheck) "+" else ""
        if (after.fen.split(" ").take(2) != game.fen!!.split(" ").take(2)) return null
        return update(positions + ReplayPosition(after.fen, san, move.uci, label(before, san)))
    }

    /** A move that changed the game: worth a stronger tap under the finger. */
    val isTurningPoint: Boolean
        get() {
            val a = positions.getOrNull(index - 1)?.eval?.pawns ?: return false
            val b = shown?.eval?.pawns ?: return false
            return abs(a - b) >= 1.5 && min(abs(a), abs(b)) < 5
        }
}

/** Headers and main line with their comments; variations are skipped. */
internal class PgnMainline(pgn: String) {
    val headers = mutableMapOf<String, String>()
    val moves = mutableListOf<Pair<String, MutableList<String>>>()

    init {
        val text = pgn.removePrefix("\uFEFF")
        fun end(of: Char, from: Int) = text.indexOf(of, from).let { if (it < 0) text.length else it }
        var i = 0
        var depth = 0
        var lineStart = true
        while (i < text.length) {
            val c = text[i]
            if (c == '\n') { lineStart = true; i++; continue }
            if (lineStart && c == '%') { i = end('\n', i); continue }
            if (c == ' ' || c == '\t' || c == '\r') { i++; continue }
            lineStart = false
            val header = if (c == '[' && moves.isEmpty() && depth == 0) headerPattern.matchAt(text, i) else null
            when {
                header != null -> {
                    headers[header.groupValues[1]] = header.groupValues[2].replace("\\\"", "\"").replace("\\\\", "\\")
                    i = header.range.last + 1
                }
                c == '{' -> {
                    val close = end('}', i)
                    if (depth == 0) moves.lastOrNull()?.second?.add(text.substring(i + 1, close))
                    i = minOf(close + 1, text.length)
                }
                c == ';' -> i = end('\n', i)
                c == '(' -> { depth++; i++ }
                c == ')' -> { depth = maxOf(0, depth - 1); i++ }
                else -> {
                    val move = movePattern.matchAt(text, i)
                    if (move != null && depth == 0) {
                        moves += (if (move.value[0] == '0') move.value.replace('0', 'O') else move.value) to mutableListOf()
                    }
                    i += move?.value?.length ?: 1
                }
            }
        }
    }

    companion object {
        private val headerPattern = Regex("""\[([^\s"\]]+)\s+"((?:[^"\\\n]|\\"|\\\\)*)"]""")
        // A null move counts: it is not legal, so it ends the replay as it does on the phone.
        private val movePattern = Regex("""O-O-O[+#]?|0-0-0[+#]?|O-O[+#]?|0-0[+#]?|--|Z0|0000|@@@@|[NBKRQ]?[a-h]?[1-8]?[-x]?[a-h][1-8](?:=?[nbrqkNBRQK])?[+#]?""")
        private val clockPattern = Regex("""\[%clk (\d+):(\d+):(\d+(?:\.\d+)?)]""")
        private val evalPattern = Regex("""\[%eval (#?)([+-]?[\d.]+)""")

        fun clock(comment: String) = clockPattern.find(comment)?.destructured?.let { (h, m, s) -> h.toInt() * 3600 + m.toInt() * 60 + s.toDouble() }

        fun eval(comment: String): Evaluation? = evalPattern.find(comment)?.destructured?.let { (mate, value) ->
            if (mate == "#") value.toIntOrNull()?.let { Evaluation(mate = it) }
            else value.toDoubleOrNull()?.let { Evaluation(cp = (it * 100).roundToInt()) }
        }
    }
}
