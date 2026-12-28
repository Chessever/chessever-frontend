package com.chessever.watch

import java.net.URLEncoder
import java.time.Duration
import java.time.Instant
import kotlin.coroutines.CoroutineContext
import kotlin.math.min
import kotlin.random.Random
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import kotlinx.serialization.json.addJsonObject

/** The twin of watch/apple/ChessEverCore/Sources/ChessEverLive. */
data class Request(val url: String, val headers: Map<String, String>, val body: String? = null, val timeoutSeconds: Int = 12)

/** Sends one HTTPS request and returns the body, or throws [FeedException]. */
typealias Send = suspend (Request) -> String

class FeedException(val status: Int) : Exception("The feed answered $status")

internal val json = Json { ignoreUnknownKeys = true; coerceInputValues = true }

/** The game on chessever.com at the shown position; the phone app opens the same link on its board. */
fun gameLink(id: String, fen: String?): String? {
    if (!id.matches(Regex("[A-Za-z0-9_-]{1,100}"))) return null
    return "https://chessever.com/games/$id" + (fen?.let { "?fen=" + URLEncoder.encode(it, "UTF-8").replace("+", "%20") } ?: "")
}

/** Public, read-only reads with the public key. */
class Feed(private val base: String, internal val key: String, private val work: CoroutineContext = Dispatchers.Default, internal val send: Send) {
    internal fun request(path: String, vararg query: Pair<String, String>, timeout: Int = 12): Request {
        if (key.isEmpty()) throw FeedException(401)
        val text = query.joinToString("&") { (k, v) -> "$k=" + URLEncoder.encode(v, "UTF-8") }
        return Request("$base/$path?$text", mapOf("apikey" to key, "Authorization" to "Bearer $key"), timeoutSeconds = timeout)
    }

    // A large tournament is thousands of rows: never read on the thread that draws.
    private suspend inline fun <reified T> rows(table: String, vararg query: Pair<String, String>): List<T> = page<T>(table, *query).first

    /** The rows that can be read, and how many the server sent. */
    private suspend inline fun <reified T> page(table: String, vararg query: Pair<String, String>): Pair<List<T>, Int> {
        val text = send(request("rest/v1/$table", *query))
        return withContext(work) {
            runCatching { json.decodeFromString<List<T>>(text).let { it to it.size } }.getOrElse { problem ->
                // One malformed row must not take the others with it.
                val all = json.parseToJsonElement(text) as? JsonArray ?: throw problem
                all.mapNotNull { runCatching { json.decodeFromJsonElement<T>(it) }.getOrNull() }.ifEmpty { throw problem } to all.size
            }
        }
    }

    /** Every page of a table, a thousand rows at a time. */
    private suspend inline fun <reified T> all(table: String, vararg query: Pair<String, String>): List<T> {
        val found = mutableListOf<T>()
        var sent = 0
        while (true) {
            val (page, size) = page<T>(table, *query, "offset" to "$sent", "limit" to "1000")
            found += page
            sent += size
            if (size < 1000) return found
        }
    }

    private fun list(ids: List<String>) = "in.(${ids.joinToString(",") { "\"$it\"" }})"

    /** A tournament in the phone feed's own list. */
    @Serializable
    data class Tournament(
        val id: String, val name: String, @SerialName("time_control") val timeControl: String? = null,
        @SerialName("date_closest_round") val closestRound: String? = null,
    ) { val nextRound get() = closestRound?.let(::timestamp) }

    suspend fun tournaments(): List<Tournament> = rows(
        "group_broadcasts_current", "select" to "id,name,time_control,date_closest_round", "order" to "max_avg_elo.desc.nullslast,id.asc", "limit" to "30",
    )

    @Serializable private data class Artwork(val image: String? = null)

    /** Where the tournament's own photo is, or null. */
    suspend fun artwork(tournament: String) = rows<Artwork>(
        "tours", "select" to "image", "group_broadcast_id" to "eq.$tournament", "image" to "not.is.null", "order" to "avg_elo.desc.nullslast,id.asc", "limit" to "1",
    ).firstOrNull()?.image

    /** Who plays whom in every round of a tournament, without positions. */
    suspend fun rounds(tournament: Tournament, now: Instant = Instant.now()): List<RoundBlock> = coroutineScope {
        val sections = all<EventSection>("tours", "select" to "id,name,slug,avg_elo,dates,is_mirror", "group_broadcast_id" to "eq.${tournament.id}", "order" to "avg_elo.desc.nullslast,id.asc")
        if (sections.isEmpty()) return@coroutineScope emptyList()
        val ids = list(sections.map { it.id })
        val rounds = async { all<EventRound>("rounds", "select" to "id,name,starts_at,tour_id", "tour_id" to ids, "order" to "tour_id.asc,created_at.asc,id.asc") }
        val pages = all<GameRow>("games", "select" to "id,round_id,round_slug,tour_id,status,board_nr,last_move,last_move_time,players", "tour_id" to ids, "order" to "board_nr.asc.nullslast,id.asc")
        // Pairings published between two pages push a row onto the next one as well.
        val games = pages.distinctBy { it.id }
        val plan = rounds.await()
        withContext(work) { eventOrder(sections, plan, games, tournament.name, now) }
    }

    /** One player's games in an event, first round first, with each round's name. */
    suspend fun scorecard(player: Int, tourId: String): List<Pair<GameRow, String>> = coroutineScope {
        val plan = async { rows<EventRound>("rounds", "select" to "id,name,starts_at,tour_id", "tour_id" to "eq.$tourId", "order" to "created_at.asc,id.asc") }
        val games = rows<GameRow>("games", "select" to COLUMNS, "tour_id" to "eq.$tourId", "player_fide_ids" to "ov.{$player}", "order" to "id.asc", "limit" to "100")
        val rounds = plan.await()
        games.sortedWith(compareBy({ g -> rounds.indexOfFirst { it.id == g.roundId }.let { if (it < 0) Int.MAX_VALUE else it } }, { it.id }))
            .map { g -> g to (rounds.firstOrNull { it.id == g.roundId }?.title ?: roundName(g.roundSlug.orEmpty())) }
    }

    @Serializable private data class Pgn(val pgn: String? = null)

    suspend fun games(ids: List<String>): List<GameRow> =
        if (ids.isEmpty()) emptyList() else rows("games", "select" to COLUMNS, "id" to list(ids), "limit" to "${ids.size}")

    @Serializable
    data class Event(val name: String = "", val players: List<JsonObject>? = null) {
        val standings get() = players.orEmpty().map(Standing::of)
    }

    /** The event a game belongs to, with its published table. */
    suspend fun event(tourId: String): Event? = rows<Event>("tours", "select" to "name,players", "id" to "eq.$tourId", "limit" to "1").firstOrNull()

    suspend fun replay(id: String): List<ReplayPosition> {
        val pgn = rows<Pgn>("games", "select" to "pgn", "id" to "eq.$id", "limit" to "1").firstOrNull()?.pgn
        return withContext(work) { replayPositions(pgn) }
    }

    @Serializable private data class EvalAnswer(val data: Lines? = null)
    @Serializable private data class Lines(val pvs: List<Line> = emptyList())
    @Serializable private data class Line(val cp: Double? = null, val mate: Int? = null, val whitePerspective: Boolean = true)

    /** ChessEver's stored evaluation; null while there is none. */
    suspend fun evaluation(fen: String) =
        // The server knows nothing about a finished position.
        Position.of(fen)?.winner?.let { Evaluation(won = it) } ?: lines(fen).firstOrNull()

    private suspend fun lines(fen: String): List<Evaluation> {
        val position = fen.split(" ").take(4).joinToString(" ")
        return try {
            json.decodeFromString<EvalAnswer>(send(request("functions/v1/gamebase-proxy/api/eval", "fen" to position, timeout = 4)))
                .data?.pvs.orEmpty().mapNotNull { line ->
                    // Older rows are written from the side to move.
                    val sign = if (!line.whitePerspective && " b " in position) -1 else 1
                    if (line.mate != null && line.mate != 0) Evaluation(mate = line.mate * sign) else line.cp?.let { Evaluation(cp = it.toInt() * sign) }
                }
        } catch (e: FeedException) {
            if (e.status == 404) emptyList() else throw e
        }
    }

    companion object {
        const val PRODUCTION = "https://oelbsuggrzyqwzmvidju.supabase.co"
        internal const val COLUMNS = "id,round_id,round_slug,tour_id,board_nr,fen,players,last_move,status,last_move_time,last_clock_white,last_clock_black"
    }
}

sealed interface FeedChange {
    /** Listening. Whatever happened before this was missed, so read once. */
    data object Joined : FeedChange
    data class Game(val row: GameRow) : FeedChange
    /** Something moved whose row did not fit into the message. */
    data object Reload : FeedChange
}

/** Where live moves come from; a purpose-made server stream can take over here. */
fun interface ChangeSource { fun changes(gameIds: List<String>): Flow<FeedChange> }

/** Supabase Realtime over held HTTPS requests, the same way the Apple Watch app has to use. */
class HeldRequests(private val feed: Feed) : ChangeSource {
    @Serializable private data class Answer(val status: Int, val token: String? = null, val messages: List<String> = emptyList())
    @Serializable private data class Event(val event: String, val payload: Payload? = null)
    @Serializable private data class Payload(val status: String? = null, val data: Change? = null)
    @Serializable private data class Change(val record: GameRow? = null, val errors: List<String>? = null)

    override fun changes(gameIds: List<String>) = flow {
        val opened = call(null)
        var token = opened.token ?: throw FeedException(opened.status)
        call(token, join(gameIds, feed.key)).let { if (it.status != 200) throw FeedException(it.status) }
        while (true) {
            val answer = call(token)
            token = answer.token ?: token
            when (answer.status) {
                200 -> answer.messages.forEach { text -> read(text)?.let { emit(it) } }
                204 -> continue
                // The session is gone: start over with a fresh read.
                else -> throw FeedException(answer.status)
            }
        }
    }

    private suspend fun call(token: String?, body: String? = null): Answer {
        val query = listOfNotNull("apikey" to feed.key, "vsn" to "1.0.0", token?.let { "token" to it })
        val request = feed.request("realtime/v1/longpoll", *query.toTypedArray(), timeout = 30)
        val headers = request.headers + listOfNotNull(token?.let { "X-Phoenix-Longpoll-Token" to it }, 
            // As `application/x-ndjson` the server would read a message that starts with `{` as base64, and answer 500.
            body?.let { "Content-Type" to "application/json" })
        return json.decodeFromString(feed.send(request.copy(headers = headers, body = body)))
    }

    companion object {
        internal fun join(ids: List<String>, key: String) = buildJsonObject {
            put("topic", "realtime:watch"); put("event", "phx_join"); put("ref", "1"); put("join_ref", "1")
            putJsonObject("payload") {
                put("access_token", key)
                putJsonObject("config") {
                    putJsonObject("broadcast") { put("ack", false); put("self", false) }
                    putJsonObject("presence") { put("key", "") }
                    put("private", false)
                    putJsonArray("postgres_changes") {
                        addJsonObject {
                            put("event", "*"); put("schema", "public"); put("table", "games"); put("filter", "id=in.(${ids.joinToString(",")})")
                            // Without this every move carries the whole game text.
                            putJsonArray("select") { Feed.COLUMNS.split(",").forEach { add(it) } }
                        }
                    }
                }
            }
        }.toString()

        /** `system ok` arrives once the database side listens; the join's own reply comes earlier and would leave a gap. */
        internal fun read(text: String): FeedChange? {
            // A row that was too large arrives cut short and does not parse.
            val event = runCatching { json.decodeFromString<Event>(text) }.getOrElse { return FeedChange.Reload }
            return when (event.event) {
                "system", "phx_reply" -> {
                    if (event.payload?.status == "error") throw FeedException(500)
                    if (event.event == "system") FeedChange.Joined else null
                }
                "phx_error", "phx_close" -> throw FeedException(410)
                "postgres_changes" -> event.payload?.data?.takeIf { it.errors.isNullOrEmpty() }?.record?.let(FeedChange::Game) ?: FeedChange.Reload
                else -> null
            }
        }
    }
}

/**
 * The live games on the wrist. [run] lives as long as the screen is up, so
 * nothing is fetched with the wrist down and the last known games stay visible.
 */
class LiveGames(
    private val feed: Feed,
    private val source: ChangeSource = HeldRequests(feed),
    private val pause: suspend (Int) -> Unit = { delay(it * 1000L) },
    private val now: () -> Instant = Instant::now,
    /** Milliseconds that never jump, unlike the time of day. */
    private val steady: () -> Long = { System.nanoTime() / 1_000_000 },
) {
    private companion object { val QUIET = listOf(25, 50, 100) }

    data class State(val games: List<GameRow> = emptyList(), val hasLoaded: Boolean = false, val isOffline: Boolean = false)

    private val state = MutableStateFlow(State())
    val current: StateFlow<State> get() = state

    /** For any set of games, such as the boards near the one on screen. */
    suspend fun run(find: suspend (Feed) -> List<GameRow>) {
        var failures = 0
        while (true) {
            var hasRead = false
            var since = 0L
            try {
                val found = find(feed)
                // A game that ended while the wrist was down shows its result instead of vanishing.
                val gone = state.value.games.filter { old -> !old.isFinished && found.none { it.id == old.id } }
                val ended = feed.games(gone.map { it.id }).filter { it.isFinished }
                state.value = State(found + ended, hasLoaded = true)
                hasRead = true
                // Nothing to listen to: the next look at the wrist asks again.
                val playing = found.filter { !it.isFinished }
                if (playing.isEmpty()) return
                since = System.nanoTime()
                coroutineScope {
                    val arrivals = MutableStateFlow(Arrival(0, steady()))
                    val lost = launch { findLost(playing.map { it.id }, arrivals) }
                    source.changes(playing.map { it.id }).collect { change ->
                        when (change) {
                            is FeedChange.Game -> { noteMove(change.row); merge(change.row) }
                            else -> feed.games(state.value.games.map { it.id }).forEach(::merge)
                        }
                        state.update { it.copy(isOffline = false) }
                        arrivals.value = Arrival(arrivals.value.number + 1, steady(), arrivals.value.at)
                    }
                    lost.cancel()
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // Only a stream that held for a while clears the waiting time: one that joins
                // and breaks again and again would turn into polling.
                if (since != 0L && System.nanoTime() - since > 60_000_000_000) failures = 0
                failures++
                // Without the live stream the games still come with every retry.
                state.update { it.copy(isOffline = !hasRead) }
            }
            // While reading works, a missing stream costs seconds and not half minutes.
            pause(min(if (hasRead) 10 else 30, 1 shl min(failures, 5)))
        }
    }

    /** A change that came, and the one before it. */
    private class Arrival(val number: Int, val at: Long, val before: Long = at)

    /** How far the watch's time was past the last moves that just came in. */
    private val behind = ArrayDeque<Long>()

    private fun noteMove(row: GameRow) {
        val moved = row.movedAt ?: return
        if (state.value.games.firstOrNull { it.id == row.id }?.movedAt == moved) return
        behind += Duration.between(moved, now()).toMillis()
        if (behind.size > 9) behind.removeFirst()
    }

    /**
     * The server's time as far as the moves tell, by the middle one of them. With a wrong
     * watch every chess clock would be at zero, or no game running.
     */
    private fun serverNow(): Instant = now().minusMillis(if (behind.isEmpty()) 0 else behind.sorted()[behind.size / 2])

    /**
     * Under load the feed loses changes for minutes and reports no error: the clock runs
     * to zero and jumps back, a last move or result stays missing. So the games are read
     * when a clock reaches zero, when nothing came for a while, and once after a silence
     * ends. The phone and the website follow the same rule (live_catch_up.dart).
     */
    private suspend fun findLost(ids: List<String>, arrivals: Flow<Arrival>) {
        val atZero = mutableMapOf<String, Instant?>()
        var last = steady()
        // Kept while more changes come, which start the waiting below anew.
        var soonAt: Long? = null
        arrivals.collectLatest { arrival ->
            var looks = 0
            if (soonAt == null && arrival.number > 0 && arrival.at - arrival.before >= QUIET[0] * 1000) {
                soonAt = steady() + 2000 + Random.nextLong(3000)
            }
            while (true) {
                // An abandoned game is not asked for ever.
                val playing = state.value.games.filter { it.isPlaying && Duration.between(it.movedAt ?: Instant.EPOCH, serverNow()).toHours() < 3 }
                if (playing.isEmpty()) awaitCancellation()
                // Every reader loses the feed in the same second, so the first wait spreads widely.
                var wait = QUIET[min(looks, 2)] * (1 + Random.nextDouble() * if (looks == 0) 1.0 else 0.2)
                soonAt?.let { wait = min(wait, (it - steady()) / 1000.0) }
                for (game in playing) if (atZero[game.id] != game.movedAt) {
                    val left = game.sideToMove?.let { game.remainingSeconds(it, serverNow()) } ?: continue
                    // A clock often touches zero just before the move arrives.
                    wait = min(wait, left + 10 + Random.nextDouble() * 10)
                }
                // Every five minutes in any case, and never twice within ten seconds.
                val ago = (steady() - last) / 1000
                wait = min(wait, 300.0 - ago).coerceAtLeast(10.0 - ago).coerceAtLeast(1.0)
                delay((wait * 1000).toLong())
                last = steady()
                soonAt = null
                playing.forEach { game -> if (game.sideToMove?.let { game.remainingSeconds(it, serverNow()) } == 0) atZero[game.id] = game.movedAt }
                val before = state.value.games
                try { feed.games(ids).forEach(::merge) } catch (e: CancellationException) { throw e } catch (_: Exception) {}
                looks = if (state.value.games == before) looks + 1 else 0
            }
        }
    }

    private fun merge(row: GameRow) {
        val old = state.value.games.firstOrNull { it.id == row.id } ?: return
        if (row.replaces(old)) state.update { s -> s.copy(games = s.games.map { if (it.id == row.id) row else it }) }
    }
}
