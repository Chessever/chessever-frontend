package com.chessever.watch

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** One line of an event's table, as the feed publishes it. */
data class Standing(val name: String, val fideId: Int?, val rank: Int?, val score: Double?, val played: Int?, val fed: String?,
    val rating: Int? = null, val title: String? = null, val performance: Int? = null, val ratingDiff: Int? = null) {
    companion object {
        /** Numbers arrive as numbers or as text. */
        fun of(row: JsonObject): Standing {
            fun text(key: String) = (row[key] as? JsonPrimitive)?.contentOrNull
            fun number(key: String) = text(key)?.toDoubleOrNull()
            // Newer rows keep one figure for each time control.
            fun metric(flat: String, nested: String) = number(flat)?.toInt()
                ?: (row[nested] as? JsonObject)?.let { kinds -> listOf("standard", "classical", "rapid", "blitz").firstNotNullOfOrNull { (kinds[it] as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull()?.toInt() } }
            return Standing(
                text("name") ?: "Player", number("fideId")?.toInt()?.takeIf { it > 0 }, number("rank")?.toInt(),
                number("score"), number("played")?.toInt(), text("fed"),
                number("rating")?.toInt(), text("title")?.ifEmpty { null }, metric("performance", "performances"), metric("ratingDiff", "ratingDiffs"),
            )
        }
    }
}

/**
 * Published ranks win. Without a rank for everyone only the score orders, and
 * equal scores keep the feed's order: nothing is invented.
 */
fun table(players: List<Standing>): List<Standing> =
    if (players.all { it.rank != null }) players.sortedBy { it.rank } else players.sortedByDescending { it.score ?: -1.0 }

/** `5½`, `6`; other fractions as they are. */
fun scoreText(value: Double): String {
    val whole = value.toInt()
    return when (value - whole) { 0.0 -> "$whole"; 0.5 -> if (whole == 0) "½" else "$whole½"; else -> "$value" }
}
