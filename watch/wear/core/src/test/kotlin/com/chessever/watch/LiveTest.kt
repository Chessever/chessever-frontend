package com.chessever.watch

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.runTest

private fun game(id: String, at: String, move: String = "e2e4", status: String = "*", fide: Int = 1, rating: Int = 2500, round: String = "r1") =
    """{"id":"$id","round_id":"$round","fen":"8/8/8/8/8/8/8/8 w - - 0 1","status":"$status","last_move":"$move",
       "last_move_time":"2026-12-25T14:$at+00:00","players":[{"name":"A","fideId":$fide,"rating":$rating},{"fideId":2}]}"""

private const val ROUNDS = """[{"live_round_ids":["r1"]}]"""

/** Answers requests from a script and remembers them. */
private class Server(vararg answers: Pair<String, String>) {
    private val left = answers.toMutableList()
    val asked = mutableListOf<Request>()
    val feed = Feed("https://test.invalid", "public") { request ->
        asked += request
        val line = (if (request.body == null) "GET " else "POST ") + java.net.URLDecoder.decode(request.url, "UTF-8")
        val i = left.indexOfFirst { it.first in line }
        if (i < 0) throw FeedException(404)
        left.removeAt(i).second
    }
}

class LiveTest {
    @Test fun followedPlayersComeInTheReadersOrder() = runTest {
        val server = Server("settings" to ROUNDS, "games" to "[${game("b", "40:00", fide = 9)},${game("a", "41:00", fide = 5)},${game("x", "40:00", fide = 5, round = "over")}]")
        assertEquals(listOf("a", "b"), server.feed.liveGames(listOf(5, 9)).map { it.id })
    }

    @Test fun withoutAnAccountTheStrongestBoardLeads() = runTest {
        val server = Server("settings" to ROUNDS, "games" to "[${game("weak", "40:00", rating = 2100)},${game("top", "40:00", rating = 2780)}]")
        assertEquals(listOf("top", "weak"), server.feed.liveGames(emptyList()).map { it.id })
    }

    @Test fun heldRequestsJoinThenDeliverMoves() = runTest {
        fun held(status: Int, vararg events: String) =
            """{"status":$status,"token":"t","messages":[${events.joinToString(",") { "\"" + it.replace("\n", "").replace("\"", "\\\"") + "\"" }}]}"""
        val server = Server(
            "GET" to held(410), "POST" to held(200), "GET" to held(204),
            "GET" to held(200, """{"event":"phx_reply","payload":{"status":"ok"}}""", """{"event":"system","payload":{"status":"ok"}}""",
                """{"event":"postgres_changes","payload":{"data":{"table":"games","record":${game("a", "42:00")}}}}"""),
            "GET" to held(200, """{"event":"postgres_changes","payload":{"data":{"record":{"id":"a"},"errors":["Error 413: Payload Too Large"]}}}"""),
            "GET" to held(410),
        )
        val seen = mutableListOf<String>()
        assertFailsWith<FeedException> {
            HeldRequests(server.feed).changes(listOf("a", "b")).collect { seen += if (it is FeedChange.Game) it.row.id else it.toString() }
        }
        assertEquals(listOf("Joined", "a", "Reload"), seen)
        assertTrue("id=in.(a,b)" in server.asked[1].body!!)
    }

    @Test fun aLateReadNeverTakesAMoveBack() = runTest {
        val server = Server("settings" to ROUNDS, "ov." to "[${game("a", "40:00", "one")}]", "id=in" to "[${game("a", "41:00", "two")}]")
        val live = LiveGames(server.feed, { flowOf(FeedChange.Game(json.decodeFromString(game("a", "42:00", "three"))), FeedChange.Joined) }, { throw CancellationException() })
        assertFailsWith<CancellationException> { live.run(listOf(1)) }
        assertEquals(listOf("three"), live.current.value.games.map { it.lastMove })
    }

    @Test fun aGameThatEndedMeanwhileShowsItsResult() = runTest {
        val server = Server("settings" to ROUNDS, "ov." to "[${game("a", "40:00")}]", "settings" to ROUNDS, "ov." to "[]", "id=in" to "[${game("a", "50:00", status = "1-0")}]")
        val live = LiveGames(server.feed, { flowOf() }, { throw CancellationException() })
        assertFailsWith<CancellationException> { live.run(listOf(1)) }
        live.run(listOf(1))
        assertEquals(listOf("1-0"), live.current.value.games.map { it.status })
    }

    @Test fun aFailingStreamIsAskedLessAndLessOften() = runTest {
        val server = Server(*Array(12) { if (it % 2 == 0) "settings" to ROUNDS else "ov." to "[${game("a", "40:00")}]" })
        val waits = mutableListOf<Int>()
        val live = LiveGames(server.feed, { flow { throw FeedException(500) } }, { waits += it; if (waits.size == 6) throw CancellationException() })
        assertFailsWith<CancellationException> { live.run(listOf(1)) }
        assertEquals(listOf(2, 4, 8, 16, 30, 30), waits)
        // The games themselves were read every time.
        assertTrue(!live.current.value.isOffline)
    }

    @Test fun tapsOnlyForWhatConcernsTheReader() {
        fun g(fen: String, status: String = "*") = json.decodeFromString<GameRow>(game("a", "40:00", status = status)).copy(fen = fen)
        val white = g("8/8 w")
        val black = g("8/7p b")
        assertEquals(Signal.THEIR_MOVE, signal(white, black, setOf(1)))
        assertNull(signal(white, black, setOf(2)))
        assertNull(signal(white, black, setOf(1, 2)))
        assertEquals(Signal.WON, signal(white, g("8/7p b", "1-0"), setOf(1)))
        assertEquals(Signal.LOST, signal(white, g("8/7p b", "1-0"), setOf(2)))
        assertEquals("https://chessever.com/games/abc?fen=8%2F8%20w", gameLink("abc", "8/8 w"))
    }

    @Test fun theFaceShowsTheGameThenItsResultThenTheNextRound() = runTest {
        val now = timestamp("2026-12-25T15:00:00Z")!!
        val round = """[{"name":"Round 5","starts_at":"2026-12-25T19:00:00+00:00","tours":{"name":"Open"}}]"""
        suspend fun load(last: String?, vararg answers: Pair<String, String>) = FaceState.load(Server("settings" to ROUNDS, *answers).feed, listOf(1), emptyList(), last, now)
        val during = load(null, "ov." to "[${game("a", "50:00")}]")
        assertEquals("a" to now.epochSecond + 900, during.game?.id to during.refresh)
        assertEquals("1", load("a", "ov." to "[]", "id=in" to "[${game("a", "55:00", status = "1-0")}]").game?.score(Side.WHITE))
        val later = load(null, "ov." to "[]", "rounds" to round)
        assertEquals("Round 5" to "4h 0m", later.round?.name to later.countdownText(now))
    }

    @Test fun aSlotSaysWhoseGameItIs() {
        assertEquals("NIE", slotName("Niemann, Hans Moke", letters = 5))
        assertEquals(listOf("Niemann", "ERD", "SUL"), listOf("Niemann, Hans Moke", "Erdogmus, Yagiz Kaan", "Suleymanli, Aydin").map { slotName(it) })
    }

    @Test fun theFaceNeverPretendsToKnowAFastClock() {
        fun clocks(white: Double, black: Double) = json.decodeFromString<GameRow>(game("a", "00:00")).copy(lastClockWhite = white, lastClockBlack = black)
        assertEquals("1h 12", FaceState.clock(clocks(4330.0, 900.0), Side.WHITE))
        assertEquals("<1 min", FaceState.clock(clocks(4330.0, 40.0), Side.BLACK))
        assertNull(FaceState.clock(clocks(170.0, 180.0), Side.WHITE))
        val moved = timestamp("2026-12-25T14:00:00Z")!!
        assertTrue(!FaceState.isStale(clocks(4330.0, 900.0), moved.plusSeconds(600)) && FaceState.isStale(clocks(4330.0, 900.0), moved.plusSeconds(1500)))
    }
}
