package com.chessever.watch.app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.SystemClock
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
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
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
    /** On the watch's own running clock: the time of day may be set back. */
    private var tournamentsRead = Long.MIN_VALUE / 2
    val artwork = mutableStateMapOf<String, Bitmap>()
    private var opened = emptyList<RoundBoards>()

    /** Read when the list comes up, then every five minutes while someone looks at it. */
    suspend fun followTournaments() {
        // Coming back from a tournament reads nothing new.
        delay(tournamentsRead + 60_000 - SystemClock.elapsedRealtime())
        var wait = 5
        while (true) {
            val found = quietly { feed.tournaments() }
            if (found != null) {
                tournaments = found
                tournamentsLoaded = true
                tournamentsRead = SystemClock.elapsedRealtime()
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
            val small = withContext(Dispatchers.Default) { small(photo) }
            small?.let { artwork[tournament] = it }
        }
    }

    private val evaluations = mutableStateMapOf<String, Evaluation>()
    /** The moves of games on screen, read once and then followed live. */
    val histories = mutableStateMapOf<String, Replay>()
    private val reading = mutableMapOf<String, Mutex>()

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
        // Without a position there is nothing to catch up with yet.
        if (game.fen == null) return
        // Asked twice, the second waits: the first may have been called off on the way.
        reading.getOrPut(game.id) { Mutex() }.withLock {
            histories[game.id]?.follow(game)?.let { histories[game.id] = it; return }
            var moves = quietly { feed.replay(game.id) }
            for (wait in listOf(3_000L, 10_000L, 30_000L)) if (moves == null) { delay(wait); moves = quietly { feed.replay(game.id) } }
            if (moves.isNullOrEmpty()) return
            val history = Replay().update(moves)
            if (histories.size > 40) histories.clear()
            histories[game.id] = history.follow(game) ?: history
        }
    }

    /** The tables someone looked at. */
    val events = mutableStateMapOf<String, Feed.Event>()

    /** False when there was no answer. */
    suspend fun loadEvent(tour: String) = quietly { feed.event(tour)?.let { events[tour] = it }; true } ?: false

    suspend fun scorecard(player: Int, tour: String) = quietly { feed.scorecard(player, tour) }

    private suspend fun <T> quietly(read: suspend () -> T): T? = try { read() } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
}

/** A photo at the width of a card. Some arrive many times larger, so they are never decoded whole. */
private fun small(photo: ByteArray): Bitmap? {
    val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeByteArray(photo, 0, photo.size, options)
    options.inJustDecodeBounds = false
    options.inSampleSize = Integer.highestOneBit(maxOf(1, options.outWidth / 440))
    return BitmapFactory.decodeByteArray(photo, 0, photo.size, options)?.let { Bitmap.createScaledBitmap(it, 440, maxOf(1, 440 * it.height / it.width), true) }
}
