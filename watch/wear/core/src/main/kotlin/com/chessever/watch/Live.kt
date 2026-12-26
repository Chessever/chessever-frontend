package com.chessever.watch

import java.net.URLEncoder
import java.time.Duration
import java.time.Instant
import java.time.temporal.ChronoUnit
import kotlin.math.abs
import kotlin.math.min
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.add
import kotlinx.serialization.json.buildJsonObject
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

/** What the phone tells the watch. Never a login. */
@Serializable
data class Account(
    val kind: String = "",
    val revision: Long = 0,
    val userId: String? = null,
    val eventIds: List<String> = emptyList(),
    val playerIds: List<String> = emptyList(),
    val publicApiKey: String = "",
    val boardThemeIndex: Int? = null,
    val pieceStyleIndex: Int? = null,
) {
    /** FIDE ids of the followed players; none when signed out. */
    val followed get() = if (userId == null) emptyList() else playerIds.mapNotNull { it.toIntOrNull() }.filter { it > 0 }

    companion object {
        private const val KIND = "chessever.account.v1"
        fun decode(text: String) = runCatching { json.decodeFromString<Account>(text) }.getOrNull()?.takeIf { it.kind == KIND }
    }
}

/** The game on chessever.com at the shown position; the phone app opens the same link on its board. */
fun gameLink(id: String, fen: String?): String? {
    if (!id.matches(Regex("[A-Za-z0-9_-]{1,100}"))) return null
    return "https://chessever.com/games/$id" + (fen?.let { "?fen=" + URLEncoder.encode(it, "UTF-8").replace("+", "%20") } ?: "")
}

/** Public, read-only reads with the public key. */
class Feed(private val base: String, internal val key: String, internal val send: Send) {
    internal fun request(path: String, vararg query: Pair<String, String>, timeout: Int = 12): Request {
        if (key.isEmpty()) throw FeedException(401)
        val text = query.joinToString("&") { (k, v) -> "$k=" + URLEncoder.encode(v, "UTF-8") }
        return Request("$base/$path?$text", mapOf("apikey" to key, "Authorization" to "Bearer $key"), timeoutSeconds = timeout)
    }

    private suspend inline fun <reified T> rows(table: String, vararg query: Pair<String, String>): List<T> =
        json.decodeFromString(send(request("rest/v1/$table", *query)))

    @Serializable private data class LiveRounds(@SerialName("live_round_ids") val ids: List<String> = emptyList())
    @Serializable private data class Pgn(val pgn: String? = null)

    /**
     * Games in play now, by the server's rule for "live": a live round, a move
     * within two hours, not finished, no mirror. With [followed], only games
     * of those players; otherwise the strongest boards of the last half hour.
     */
    suspend fun liveGames(followed: List<Int>, now: Instant = Instant.now()): List<GameRow> = coroutineScope {
        val since = now.minusSeconds(if (followed.isEmpty()) 1800 else 7200).truncatedTo(ChronoUnit.SECONDS)
        val scope = if (followed.isEmpty()) arrayOf("order" to "last_move_time.desc.nullslast", "limit" to "80")
        else arrayOf("player_fide_ids" to "ov.{${followed.joinToString(",")}}", "limit" to "60")
        val live = async { rows<LiveRounds>("settings", "select" to "live_round_ids", "id" to "eq.1") }
        val games = rows<GameRow>(
            "games", "is_mirror" to "is.false", "or" to "(status.is.null,status.in.(\"*\",ongoing,live))",
            "select" to COLUMNS, "last_move_time" to "gte.$since", *scope,
        )
        val rounds = live.await().firstOrNull()?.ids.orEmpty().toSet()
        val inPlay = games.filter { it.isPlaying && it.roundId in rounds }
        if (followed.isEmpty()) inPlay.sortedWith(compareByDescending<GameRow> { it.strength }.thenBy { it.id }).take(5)
        // The order the reader follows their players in.
        else inPlay.sortedWith(compareBy({ g -> g.players.orEmpty().minOfOrNull { followed.indexOf(it.fideId?.toInt()).takeIf { i -> i >= 0 } ?: Int.MAX_VALUE } }, { it.id }))
    }

    suspend fun games(ids: List<String>): List<GameRow> =
        if (ids.isEmpty()) emptyList() else rows("games", "select" to COLUMNS, "id" to "in.(${ids.joinToString(",") { "\"$it\"" }})", "limit" to "${ids.size}")

    @Serializable
    data class Event(val name: String = "", val players: List<JsonObject>? = null) {
        val standings get() = players.orEmpty().map(Standing::of)
    }

    /** The event a game belongs to, with its published table. */
    suspend fun event(tourId: String): Event? = rows<Event>("tours", "select" to "name,players", "id" to "eq.$tourId", "limit" to "1").firstOrNull()

    /** One player's games in an event, first round first. */
    suspend fun games(player: Int, tourId: String): List<GameRow> = rows(
        "games", "select" to COLUMNS, "tour_id" to "eq.$tourId", "player_fide_ids" to "ov.{$player}",
        "order" to "last_move_time.asc.nullslast,id.asc", "limit" to "40",
    )

    @Serializable private data class Photo(val url: String? = null)

    /** Where the phone's player photo is, or null. */
    suspend fun photo(player: Int) = json.decodeFromString<Photo>(send(request("functions/v1/fetch-fide-photo-webp", "fide_id" to "$player"))).url

    suspend fun replay(id: String) = replayPositions(rows<Pgn>("games", "select" to "pgn", "id" to "eq.$id", "limit" to "1").firstOrNull()?.pgn)

    @Serializable
    data class NextRound(val name: String, @SerialName("starts_at") val startsAt: String, val tours: Tour? = null) {
        @Serializable
        data class Tour(val name: String? = null, @SerialName("group_broadcast_id") val event: String? = null,
            @SerialName("avg_elo") val elo: Double? = null, @SerialName("is_mirror") val mirror: Boolean = false)
        val start get() = timestamp(startsAt)
        val event get() = tours?.name.orEmpty()
    }

    /** The next round of a followed event, else of the strongest event that starts within a day of the first one. */
    suspend fun nextRound(followedEvents: List<String>, now: Instant = Instant.now()): NextRound? {
        val open = rows<NextRound>(
            "rounds", "select" to "name,starts_at,tours(name,group_broadcast_id,avg_elo,is_mirror)",
            "starts_at" to "gt.${now.truncatedTo(ChronoUnit.SECONDS)}", "order" to "starts_at.asc", "limit" to "100",
        ).filter { it.start != null && it.tours?.mirror != true }
        open.firstOrNull { it.tours?.event in followedEvents }?.let { return it }
        val limit = open.firstOrNull()?.start?.plusSeconds(86_400) ?: return null
        return open.filter { it.start!! < limit }.maxByOrNull { it.tours?.elo ?: 0.0 }
    }

    @Serializable
    data class QuietPosition(val gameId: String, val white: String, val black: String, val position: ReplayPosition, val solution: ReplayPosition)

    /** One moment from a strong game of the last days where a single move wins. */
    suspend fun quietPosition(now: Instant = Instant.now()): QuietPosition? {
        val recent = rows<GameRow>(
            "games", "select" to COLUMNS, "is_mirror" to "is.false", "status" to "in.(\"1-0\",\"0-1\")",
            "last_move_time" to "gte.${now.minus(Duration.ofDays(3)).truncatedTo(ChronoUnit.SECONDS)}",
            "order" to "last_move_time.desc.nullslast", "limit" to "60",
        )
        for (game in recent.sortedWith(compareByDescending<GameRow> { it.strength }.thenBy { it.id }).take(5)) {
            val moves = replay(game.id)
            val i = turningPoint(moves) ?: continue
            val found = lines(moves[i].fen).map { it.pawns }
            if (found.size > 1 && abs(found[0] - found[1]) >= 2) {
                return QuietPosition(game.id, game.player(Side.WHITE)?.name.orEmpty(), game.player(Side.BLACK)?.name.orEmpty(), moves[i], moves[i + 1])
            }
        }
        return null
    }

    @Serializable private data class EvalAnswer(val data: Lines? = null)
    @Serializable private data class Lines(val pvs: List<Line> = emptyList())
    @Serializable private data class Line(val cp: Double? = null, val mate: Int? = null, val whitePerspective: Boolean = true)

    /** ChessEver's stored evaluation; null while there is none. */
    suspend fun evaluation(fen: String) = lines(fen).firstOrNull()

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
        private const val COLUMNS = "id,round_id,tour_id,fen,players,last_move,status,last_move_time,last_clock_white,last_clock_black"
    }
}

private val GameRow.strength get() = players.orEmpty().maxOfOrNull { it.rating ?: 0.0 } ?: 0.0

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
        val headers = request.headers + listOfNotNull(token?.let { "X-Phoenix-Longpoll-Token" to it }, body?.let { "Content-Type" to "application/x-ndjson" })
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
                        addJsonObject { put("event", "*"); put("schema", "public"); put("table", "games"); put("filter", "id=in.(${ids.joinToString(",")})") }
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

/** What a change means to someone who follows one of the players. */
enum class Signal { THEIR_MOVE, WON, LOST, DRAWN }

/** The followed side; null when both or neither are followed. */
fun sideOf(followed: Set<Int>, game: GameRow): Side? {
    val mine = Side.entries.map { game.player(it)?.fideId?.toInt() in followed }
    return if (mine[0] == mine[1]) null else if (mine[0]) Side.WHITE else Side.BLACK
}

fun signal(old: GameRow?, new: GameRow, followed: Set<Int>): Signal? {
    val own = sideOf(followed, new) ?: return null
    if (old == null) return null
    if (new.isFinished) return if (old.isFinished) null else when (new.score(own)) { "1" -> Signal.WON; "0" -> Signal.LOST; else -> Signal.DRAWN }
    return if (old.fen != new.fen && new.sideToMove == own.opposite) Signal.THEIR_MOVE else null
}

/**
 * The live games on the wrist. [run] lives as long as the screen is up, so
 * nothing is fetched with the wrist down and the last known games stay visible.
 */
class LiveGames(
    private val feed: Feed,
    private val source: ChangeSource = HeldRequests(feed),
    private val pause: suspend (Int) -> Unit = { delay(it * 1000L) },
    private val onSignal: (Signal) -> Unit = {},
) {
    data class State(val games: List<GameRow> = emptyList(), val hasLoaded: Boolean = false, val isOffline: Boolean = false)

    private val state = MutableStateFlow(State())
    val current: StateFlow<State> get() = state

    suspend fun run(followed: List<Int>) {
        var failures = 0
        while (true) {
            var hasRead = false
            try {
                val found = feed.liveGames(followed)
                // A game that ended while the wrist was down shows its result instead of vanishing.
                val gone = state.value.games.filter { old -> !old.isFinished && found.none { it.id == old.id } }
                val ended = feed.games(gone.map { it.id }).filter { it.isFinished }
                state.value = State(found + ended, hasLoaded = true)
                hasRead = true
                // Nothing to listen to: the next look at the wrist asks again.
                if (found.isEmpty()) return
                source.changes(found.map { it.id }).collect { change ->
                    when (change) {
                        is FeedChange.Game -> {
                            val old = state.value.games.firstOrNull { it.id == change.row.id }
                            if (merge(change.row)) signal(old, change.row, followed.toSet())?.let(onSignal)
                        }
                        else -> feed.games(state.value.games.map { it.id }).forEach(::merge)
                    }
                    state.update { it.copy(isOffline = false) }
                    // Only a working stream clears the waiting time, or a good read
                    // before a failing stream would turn into polling.
                    failures = 0
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                failures++
                // Without the live stream the games still come with every retry.
                state.update { it.copy(isOffline = !hasRead) }
            }
            pause(min(30, 1 shl min(failures, 5)))
        }
    }

    /** An older position never replaces a newer one, and a finished game stays finished. */
    private fun merge(row: GameRow): Boolean {
        val old = state.value.games.firstOrNull { it.id == row.id } ?: return false
        if (old.isFinished && !row.isFinished) return false
        val before = old.movedAt
        val after = row.movedAt
        if (!row.isFinished && before != null && after != null && after < before) return false
        state.update { s -> s.copy(games = s.games.map { if (it.id == row.id) row else it }) }
        return true
    }
}
