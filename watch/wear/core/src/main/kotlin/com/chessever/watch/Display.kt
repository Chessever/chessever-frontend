package com.chessever.watch

import java.time.Instant
import java.time.OffsetDateTime
import kotlin.math.abs
import kotlin.math.exp
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * An engine's view from White's side: centipawns, or a mate in [mate] moves (negative for Black).
 * With checkmate on the board no engine is asked: the bar is full for who has [won].
 */
@Serializable
data class Evaluation(val cp: Int? = null, val mate: Int? = null, val won: Side? = null) {
    /** In pawns; a mate counts as ten, as on the phone. */
    val pawns get() = if (won != null) (if (won == Side.WHITE) 10.0 else -10.0) else if (mate != null) (if (mate > 0) 10.0 else -10.0) else (cp ?: 0) / 100.0

    /** White's share of the bar, the phone's curve (`_normalizedEvalToRatio` in evaluation_bar_widget.dart). */
    val whiteShare get() = if (won != null) (if (won == Side.WHITE) 1.0 else 0.0) else (1 / (1 + exp(-pawns.coerceIn(-20.0, 20.0) / 3))).coerceIn(0.02, 0.98)

    /** `+1.3`, `−0.4`, `#3`, `#−2`, and `#` for a mate on the board. */
    val label: String
        get() = if (won != null) "#" else if (mate != null) (if (mate > 0) "#$mate" else "#−${-mate}")
        else (if (abs(cp!!) < 5) "" else if (cp < 0) "−" else "+") + String.format(java.util.Locale.ROOT, "%.1f", abs(cp / 100.0))
}

/** The part of a `games` row the watch needs. Missing values stay missing. */
@Serializable
data class GameRow(
    val id: String,
    @SerialName("round_id") val roundId: String? = null,
    @SerialName("tour_id") val tourId: String? = null,
    @SerialName("round_slug") val roundSlug: String? = null,
    @SerialName("board_nr") val boardNr: Int? = null,
    val fen: String? = null,
    val status: String? = null,
    val players: List<Player>? = null,
    @SerialName("last_move") val lastMove: String? = null,
    @SerialName("last_move_time") val lastMoveTime: String? = null,
    @SerialName("last_clock_white") val lastClockWhite: Double? = null,
    @SerialName("last_clock_black") val lastClockBlack: Double? = null,
) {
    @Serializable
    data class Player(
        val name: String? = null, val title: String? = null, val rating: Double? = null,
        val fideId: Double? = null, val fed: String? = null, val team: String? = null,
        /** Hundredths of a second. */
        val clock: Double? = null,
    )

    val isFinished get() = status?.trim() in setOf("1-0", "0-1", "1/2-1/2")

    /** Unfinished with moves on the board, not just a published pairing. */
    val isPlaying get() = status?.trim()?.lowercase() in setOf("*", "live", "ongoing") && (!lastMove.isNullOrBlank() || lastMoveTime != null)

    val sideToMove get() = fen?.split(" ")?.getOrNull(1)?.let { if (it == "w") Side.WHITE else Side.BLACK }

    val movedAt get() = lastMoveTime?.let(::timestamp)

    /**
     * Answers cross each other: an older position never replaces a newer one. A result
     * stays, unless the relay took it back with a later move.
     */
    fun replaces(old: GameRow): Boolean {
        val before = old.movedAt
        val after = movedAt
        if (old.isFinished && !isFinished) return before != null && after != null && after > before
        return isFinished || before == null || after == null || after >= before
    }

    fun player(side: Side) = players?.takeIf { it.size == 2 }?.get(side.ordinal)

    fun reportedSeconds(side: Side): Int? = (if (side == Side.WHITE) lastClockWhite else lastClockBlack)?.toInt()
        ?: players?.getOrNull(side.ordinal)?.clock?.toInt()?.takeIf { it > 0 }?.let { it / 100 }

    /**
     * Relay clocks are the seconds left at `last_move_time`; only the side to
     * move spends time after it. Without that time nothing is guessed.
     */
    fun remainingSeconds(side: Side, now: Instant): Int? {
        val reported = reportedSeconds(side) ?: return null
        val anchor = movedAt
        if (!isPlaying || sideToMove != side || anchor == null) return maxOf(0, reported)
        return maxOf(0, reported - maxOf(0L, java.time.Duration.between(anchor, now).seconds).toInt())
    }

    /** The running clock would be at zero and the feed has said nothing since: the relay is late, not the player. */
    fun clockHasRunOut(side: Side, now: Instant) =
        isPlaying && sideToMove == side && lastMoveTime != null && remainingSeconds(side, now) == 0

    /** `1`, `0` or `½` once the game is over. */
    fun score(side: Side) = when (status?.trim()) {
        "1-0" -> if (side == Side.WHITE) "1" else "0"
        "0-1" -> if (side == Side.BLACK) "1" else "0"
        "1/2-1/2" -> "½"
        else -> null
    }
}

/** Database timestamps: ISO 8601 with a `T` or a space and a zone of `Z`, `+00` or `+00:00`. */
fun timestamp(text: String): Instant? = runCatching {
    OffsetDateTime.parse(text.replace(' ', 'T').replace(Regex("([+-]\\d\\d)$"), "$1:00")).toInstant()
}.getOrNull()

private fun two(value: Int) = value.toString().padStart(2, '0')

/** A chess clock with the wrist up: `0:32`, `104:05`. */
fun clockText(seconds: Int) = maxOf(0, seconds).let { "${it / 60}:${two(it % 60)}" }

/** With the wrist down the screen changes about once a minute, so seconds would be wrong there. */
fun calmClockText(seconds: Int) = if (seconds < 60) "<1 min" else "${seconds / 60} min"
