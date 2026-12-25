package com.chessever.watch

import java.time.Duration
import java.time.Instant
import kotlinx.serialization.Serializable

/**
 * What a tile or watch face has to say right now, and when it is worth asking
 * again. The twin of FaceState.swift.
 */
@Serializable
data class FaceState(
    /** A game being played, or one of today that has just ended. */
    val game: GameRow? = null,
    val evaluation: Evaluation? = null,
    val round: Feed.NextRound? = null,
    /** Epoch seconds. */
    val refresh: Long = 0,
) {
    /** The followed player stands on top, whichever colour they have. */
    fun top(followed: List<Int>) = game?.let { sideOf(followed.toSet(), it) } ?: Side.WHITE

    fun countdownText(now: Instant): String? {
        val seconds = Duration.between(now, round?.start ?: return null).seconds.toInt()
        return if (seconds < 60) "now" else if (seconds < 3600) "${seconds / 60} min" else countdown(seconds)
    }

    companion object {
        /**
         * Chess clocks here are the last ones heard. In fast games they would be
         * wrong at any moment, so those show none.
         */
        fun clock(game: GameRow, side: Side): String? {
            val own = game.reportedSeconds(side) ?: return null
            val other = game.reportedSeconds(side.opposite) ?: return null
            if (!game.isPlaying || maxOf(own, other) < 600) return null
            return if (own >= 3600) "${own / 3600}h ${own % 3600 / 60}" else calmClockText(own)
        }

        /** The last move is long ago: what is shown may have moved on. */
        fun isStale(game: GameRow, now: Instant) = game.isPlaying && game.movedAt?.let { Duration.between(it, now).toMinutes() >= 20 } ?: false

        suspend fun load(feed: Feed, followed: List<Int>, events: List<String>, last: String?, now: Instant = Instant.now()): FaceState {
            fun at(moment: Instant) = moment.epochSecond
            if (followed.isNotEmpty()) feed.liveGames(followed, now).firstOrNull()?.let { game ->
                val evaluation = runCatching { feed.evaluation(game.fen.orEmpty()) }.getOrNull()
                return FaceState(game, evaluation, refresh = at(now.plusSeconds(900)))
            }
            // The game shown before may have ended: its result stays up for the evening.
            last?.let { feed.games(listOf(it)).firstOrNull() }?.let { ended ->
                val until = ended.movedAt?.plusSeconds(4 * 3600)
                if (ended.isFinished && until != null && now < until) return FaceState(ended, refresh = at(minOf(until, now.plusSeconds(3600))))
            }
            val round = feed.nextRound(events, now)
            val start = round?.start ?: return FaceState(refresh = at(now.plusSeconds(7200)))
            // First moves take a while to arrive.
            return FaceState(round = round, refresh = at(minOf(start.plusSeconds(300), now.plusSeconds(4 * 3600))))
        }
    }
}
