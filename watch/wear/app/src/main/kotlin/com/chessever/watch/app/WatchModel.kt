package com.chessever.watch.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.VibrationEffect
import android.os.VibratorManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.chessever.watch.Evaluation
import com.chessever.watch.Feed
import com.chessever.watch.FeedException
import com.chessever.watch.GameRow
import com.chessever.watch.LiveGames
import com.chessever.watch.Replay
import com.chessever.watch.Request
import com.chessever.watch.Signal
import java.net.HttpURLConnection
import java.net.URL
import java.time.LocalDate
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json

/** Everything the screens share. */
class WatchModel(private val context: Context) {
    private val store = FaceStore(context)
    private val feed = store.feed
    val followed = store.followed
    val look = store.account.let { BoardLook(it?.boardThemeIndex, it?.pieceStyleIndex) }
    private val live = LiveGames(feed, onSignal = ::tap)
    val state get() = live.current

    private val evaluations = mutableStateMapOf<String, Evaluation>()
    /** The moves of games on screen, read once and then followed live. */
    val histories = mutableStateMapOf<String, Replay>()
    private val reading = mutableSetOf<String>()
    var nextRound by mutableStateOf<Feed.NextRound?>(null)
        private set
    var quiet by mutableStateOf<Feed.QuietPosition?>(null)
        private set
    var quietLoaded by mutableStateOf(false)
        private set

    /** Runs while the screen is up. */
    suspend fun listen() = try { live.run(followed) } finally {
        // The wrist is going down: leave tile and face with what was just seen.
        state.value.games.firstOrNull()?.takeIf { followed.isNotEmpty() }?.let { store.lastGame = it.id }
        store.askAgain()
    }

    private fun position(fen: String) = fen.split(" ").take(4).joinToString(" ")
    fun evaluation(fen: String) = evaluations[position(fen)]

    /** Asks once per position, for boards that are on screen. */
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
            histories[game.id] = history.follow(state.value.games.firstOrNull { it.id == game.id } ?: game) ?: history
        } finally { reading.remove(game.id) }
    }

    /** The tables of events someone looked at, and the photos in them. */
    val events = mutableStateMapOf<String, Feed.Event>()
    val photos = mutableStateMapOf<Int, Bitmap>()
    private val noPhoto = mutableSetOf<Int>()

    suspend fun loadEvent(tour: String) { quietly { feed.event(tour) }?.let { events[tour] = it } }

    suspend fun games(player: Int, tour: String) = quietly { feed.games(player, tour) }.orEmpty()

    /** Without an answer the next look asks again; "there is none" is remembered. */
    suspend fun loadPhoto(player: Int) {
        if (player in photos || player in noPhoto) return
        quietly {
            val picture = feed.photo(player)?.let { read(Request(it, emptyMap())) }?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }
            if (picture == null) noPhoto += player
            else photos[player] = Bitmap.createScaledBitmap(picture, 200, 200 * picture.height / picture.width, true)
        }
    }

    /** For a day without games. The position stays the same all day. */
    suspend fun loadQuietDay() {
        quietly { feed.nextRound(store.events) }?.let { nextRound = it }
        val store = context.getSharedPreferences("quiet", Context.MODE_PRIVATE)
        val today = LocalDate.now().toString()
        val kept = store.getString("position", null)?.takeIf { store.getString("day", null) == today }
        quiet = kept?.let { runCatching { Json.decodeFromString<Feed.QuietPosition>(it) }.getOrNull() }
            ?: quietly { feed.quietPosition() }?.also {
                store.edit().putString("day", today).putString("position", Json.encodeToString(Feed.QuietPosition.serializer(), it)).apply()
            }
        quietLoaded = true
    }

    private suspend fun <T> quietly(read: suspend () -> T): T? = try { read() } catch (e: CancellationException) { throw e } catch (_: Exception) { null }

    private fun tap(signal: Signal) {
        val effect = when (signal) {
            Signal.THEIR_MOVE -> VibrationEffect.EFFECT_TICK
            Signal.WON -> VibrationEffect.EFFECT_DOUBLE_CLICK
            Signal.LOST -> VibrationEffect.EFFECT_HEAVY_CLICK
            Signal.DRAWN -> VibrationEffect.EFFECT_CLICK
        }
        context.getSystemService(VibratorManager::class.java)?.defaultVibrator?.vibrate(VibrationEffect.createPredefined(effect))
    }
}

/** One HTTPS request; cancelling closes a request the server is holding. */
internal suspend fun read(request: Request): ByteArray = withContext(Dispatchers.IO) {
    val connection = URL(request.url).openConnection() as HttpURLConnection
    suspendCancellableCoroutine { done ->
        done.invokeOnCancellation { connection.disconnect() }
        done.resumeWith(runCatching {
            connection.connectTimeout = 10_000
            connection.readTimeout = request.timeoutSeconds * 1000
            request.headers.forEach(connection::setRequestProperty)
            request.body?.let { connection.requestMethod = "POST"; connection.doOutput = true; connection.outputStream.use { out -> out.write(it.toByteArray()) } }
            if (connection.responseCode !in 200..299) throw FeedException(connection.responseCode)
            connection.inputStream.use { it.readBytes() }
        })
    }
}

internal suspend fun send(request: Request) = read(request).decodeToString()
