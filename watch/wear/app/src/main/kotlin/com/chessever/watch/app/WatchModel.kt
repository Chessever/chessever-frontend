package com.chessever.watch.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.chessever.watch.Evaluation
import com.chessever.watch.Feed
import com.chessever.watch.GameRow
import com.chessever.watch.Replay
import com.chessever.watch.Request
import com.chessever.watch.read
import java.time.Duration
import java.time.Instant
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

/** Everything the screens share. */
class WatchModel(private val feed: Feed) {
    /** The pages over the list of tournaments, the top one last. */
    val pages = mutableStateListOf<Page>()

    /** The phone feed's current tournaments. */
    var tournaments by mutableStateOf(emptyList<Feed.Tournament>())
        private set
    var tournamentsFailed by mutableStateOf(false)
        private set
    var tournamentsLoaded by mutableStateOf(false)
        private set
    private var tournamentsRead = Instant.EPOCH
    val artwork = mutableStateMapOf<String, Bitmap>()
    private var opened = emptyList<RoundBoards>()

    /** Read when the list comes up, then every five minutes while someone looks at it. */
    suspend fun followTournaments() {
        // Coming back from a tournament reads nothing new.
        delay(60_000 - Duration.between(tournamentsRead, Instant.now()).toMillis().coerceIn(0, 60_000))
        var wait = 5
        while (true) {
            val found = quietly { feed.tournaments() }
            if (found != null) {
                tournaments = found
                tournamentsLoaded = true
                tournamentsRead = Instant.now()
                wait = 300
            } else wait = minOf(60, wait * 2)
            tournamentsFailed = found == null
            delay(wait * 1000L)
        }
    }

    /** A tournament opened again shows at once what was there. */
    fun boards(tournament: Feed.Tournament) = opened.firstOrNull { it.tournament?.id == tournament.id }
        ?: RoundBoards(tournament, null, feed).also { opened = opened.takeLast(2) + it }

    fun boards(game: String) = RoundBoards(null, game, feed)

    suspend fun loadArtwork(tournament: String) {
        if (tournament in artwork) return
        quietly {
            val photo = feed.artwork(tournament)?.let { read(Request(it, emptyMap())) } ?: return@quietly
            val small = withContext(Dispatchers.Default) { BitmapFactory.decodeByteArray(photo, 0, photo.size)?.let { Bitmap.createScaledBitmap(it, 440, 440 * it.height / it.width, true) } }
            small?.let { artwork[tournament] = it }
        }
    }

    private val evaluations = mutableStateMapOf<String, Evaluation>()
    /** The moves of games on screen, read once and then followed live. */
    val histories = mutableStateMapOf<String, Replay>()
    private val reading = mutableSetOf<String>()

    private fun position(fen: String) = fen.split(" ").take(4).joinToString(" ")
    fun evaluation(fen: String) = evaluations[position(fen)]

    /** Asks once per position, for the board that is on screen. */
    suspend fun evaluate(fen: String) {
        if (evaluation(fen) != null) return
        val found = quietly { feed.evaluation(fen) } ?: return
        if (evaluations.size > 400) evaluations.clear()
        evaluations[position(fen)] = found
    }

    /** The last move as the game's own list names it, once that is known. */
    fun lastMove(game: GameRow) = histories[game.id]?.takeIf { !it.isBehind(game.fen) }?.positions?.lastOrNull()?.takeIf { it.uci != null }?.label

    suspend fun catchUp(game: GameRow) {
        histories[game.id]?.follow(game)?.let { histories[game.id] = it; return }
        if (!reading.add(game.id)) return
        try {
            val moves = quietly { feed.replay(game.id) }.orEmpty()
            if (moves.isEmpty()) return
            val history = Replay().update(moves)
            if (histories.size > 40) histories.clear()
            histories[game.id] = history.follow(game) ?: history
        } finally { reading.remove(game.id) }
    }

    /** The tables someone looked at. */
    val events = mutableStateMapOf<String, Feed.Event>()

    suspend fun loadEvent(tour: String) { quietly { feed.event(tour) }?.let { events[tour] = it } }

    suspend fun scorecard(player: Int, tour: String) = quietly { feed.scorecard(player, tour) }

    private suspend fun <T> quietly(read: suspend () -> T): T? = try { read() } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
}
