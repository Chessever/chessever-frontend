package com.chessever.watch

import kotlin.coroutines.EmptyCoroutineContext
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest

private fun game(id: String, at: String, move: String = "e2e4", status: String = "*", fide: Int = 1, rating: Int = 2500, round: String = "r1") =
    """{"id":"$id","round_id":"$round","fen":"8/8/8/8/8/8/8/8 w - - 0 1","status":"$status","last_move":"$move",
       "last_move_time":"2026-12-25T14:$at+00:00","players":[{"name":"A","fideId":$fide,"rating":$rating},{"fideId":2}]}"""

/** The first read of the games to follow. */
private suspend fun find(feed: Feed) = feed.games(listOf("first"))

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
        // Under any other label the real server answers 500, and moves come ten seconds late.
        assertEquals("application/json", server.asked[1].headers["Content-Type"])
    }

    @Test fun aLateReadNeverTakesAMoveBack() = runTest {
        val server = Server("first" to "[${game("a", "40:00", "one")}]", "\"a\"" to "[${game("a", "41:00", "two")}]")
        val live = LiveGames(server.feed, { flowOf(FeedChange.Game(json.decodeFromString(game("a", "42:00", "three"))), FeedChange.Joined) }, { throw CancellationException() })
        assertFailsWith<CancellationException> { live.run(::find) }
        assertEquals(listOf("three"), live.current.value.games.map { it.lastMove })
    }

    @Test fun aGameThatEndedMeanwhileShowsItsResult() = runTest {
        val server = Server("first" to "[${game("a", "40:00")}]", "first" to "[]", "\"a\"" to "[${game("a", "50:00", status = "1-0")}]")
        val live = LiveGames(server.feed, { flowOf() }, { throw CancellationException() })
        assertFailsWith<CancellationException> { live.run(::find) }
        live.run(::find)
        assertEquals(listOf("1-0"), live.current.value.games.map { it.status })
    }

    /** One that joins and breaks at once must not turn into a read every two seconds. */
    @Test fun aStreamThatKeepsBreakingIsAskedLessOften() = runTest {
        val row = "[${game("a", "40:00")}]"
        val server = Server(*Array(12) { "first" to row }, *Array(12) { "\"a\"" to row })
        val waits = mutableListOf<Int>()
        val live = LiveGames(server.feed, { flow { emit(FeedChange.Joined); throw FeedException(410) } }, { waits += it; if (waits.size == 5) throw CancellationException() })
        assertFailsWith<CancellationException> { live.run(::find) }
        assertEquals(listOf(2, 4, 8, 10, 10), waits)
    }

    /** A feed that is open and swallows a move, then the result. */
    @Test fun findsWhatTheFeedSwallowed() = runTest {
        val start = timestamp("2026-12-25T14:00:00Z")!!
        fun row(at: Int, move: String, status: String = "*") = json.decodeFromString<GameRow>(game("a", "00:00", move, status))
            .copy(lastMoveTime = start.plusSeconds(at.toLong()).toString(), lastClockWhite = 300.0, lastClockBlack = 300.0)
        var table = row(0, "one")
        var reads = 0
        val feed = Feed("https://test.invalid", "public", EmptyCoroutineContext) { reads++; "[" + json.encodeToString(GameRow.serializer(), table) + "]" }
        val live = LiveGames(feed, { flow { emit(FeedChange.Joined); awaitCancellation() } }, now = { start.plusMillis(testScheduler.currentTime) }, steady = { testScheduler.currentTime })
        val running = backgroundScope.launch { live.run(::find) }
        delay(5_000)
        table = row(5, "two")
        delay(52_000)
        assertEquals("two", live.current.value.games.single().lastMove)
        table = row(60, "three", "1-0")
        delay(60_000)
        assertEquals("1-0" to "three", live.current.value.games.single().let { it.status to it.lastMove })
        // Over: nothing more to ask for.
        val asked = reads
        delay(3_600_000)
        assertEquals(asked, reads)
        running.cancel()
    }

    /** The feed comes back with one busy game; what the other missed must not wait for a pause. */
    @Test fun looksSoonAfterASilenceThoughMovesKeepComing() = runTest {
        val start = timestamp("2026-12-25T14:00:00Z")!!
        fun row(id: String, at: Int, move: String) = json.decodeFromString<GameRow>(game(id, "00:00", move))
            .copy(lastMoveTime = start.plusSeconds(at.toLong()).toString(), lastClockWhite = 5400.0, lastClockBlack = 5400.0)
        val table = mutableMapOf("a" to row("a", 0, "one"), "b" to row("b", 0, "one"))
        val feed = Feed("https://test.invalid", "public", EmptyCoroutineContext) { "[" + table.values.joinToString { json.encodeToString(GameRow.serializer(), it) } + "]" }
        val live = LiveGames(feed, {
            flow {
                emit(FeedChange.Joined)
                delay(24_000)
                table["b"] = row("b", 24, "two")
                delay(2_000)
                repeat(60) { i -> table["a"] = row("a", 26 + i, "m$i"); emit(FeedChange.Game(table.getValue("a"))); delay(1_000) }
                awaitCancellation()
            }
        }, now = { start.plusMillis(testScheduler.currentTime) }, steady = { testScheduler.currentTime })
        val running = backgroundScope.launch { live.run(::find) }
        delay(37_000)
        assertEquals("two", live.current.value.games.first { it.id == "b" }.lastMove)
        running.cancel()
    }

    @Test fun aWrongWatchNeitherReadsAllTheTimeNorNever() = runTest {
        for (ahead in listOf(-60L, 0, 15, 240)) {
            val began = testScheduler.currentTime
            fun time() = timestamp("2026-12-25T14:00:00Z")!!.plusMillis(testScheduler.currentTime - began)
            fun row(move: Int) = json.decodeFromString<GameRow>(game("a", "00:00", "m$move")).copy(lastMoveTime = time().toString(), lastClockWhite = 600.0, lastClockBlack = 600.0)
            var table = row(0)
            var reads = 0
            val feed = Feed("https://test.invalid", "public", EmptyCoroutineContext) { reads++; "[" + json.encodeToString(GameRow.serializer(), table) + "]" }
            val live = LiveGames(feed, {
                flow {
                    repeat(150) { i -> delay(4_000); table = row(i + 1); emit(FeedChange.Game(table)) }
                    awaitCancellation()
                }
            }, now = { time().plusSeconds(ahead * 60) }, steady = { testScheduler.currentTime })
            val running = backgroundScope.launch { live.run(::find) }
            delay(601_000)
            assertTrue(reads < 6, "$ahead minutes ahead: $reads reads")
            // The feed swallows one.
            table = row(999)
            delay(52_000)
            assertEquals("m999", live.current.value.games.single().lastMove, "$ahead minutes ahead")
            running.cancel()
        }
    }

    @Test fun oneBrokenRowDoesNotTakeTheOthersAlong() = runTest {
        val server = Server("first" to """[${game("a", "40:00")},{"id":"b","players":{}},{"no":"id"},${game("c", "40:00")}]""")
        assertEquals(listOf("a", "c"), find(server.feed).map { it.id })
    }

    @Test fun aBrokenRowDoesNotEndTheList() = runTest {
        val rows = List(1000) { if (it == 5) """{"id":"bad","players":{}}""" else game("g$it", "40:00").replaceFirst("{", "{\"tour_id\":\"t\",") }
        val server = Server("offset=1000" to "[${game("last", "40:00").replaceFirst("{", "{\"tour_id\":\"t\",")}]", "tours" to """[{"id":"t","name":"Open"}]""", "rounds" to "[]", "games" to "[${rows.joinToString(",")}]")
        assertEquals(1000, server.feed.rounds(Feed.Tournament("e", "Open")).single().games.size)
    }

    @Test fun aResultStaysUnlessTheRelayPlaysOn() {
        fun g(at: String, status: String = "*") = json.decodeFromString<GameRow>(game("a", at, status = status))
        assertTrue(!g("40:00").replaces(g("41:00")) && g("42:00").replaces(g("41:00")))
        assertTrue(!g("41:00").replaces(g("41:00", "1-0")) && g("42:00").replaces(g("41:00", "1-0")) && g("40:00", "1-0").replaces(g("41:00")))
    }

    /** Pairings published between two pages push a row onto the next one as well. */
    @Test fun aGameReadTwiceIsListedOnce() = runTest {
        val rows = List(1000) { game("g$it", "40:00").replaceFirst("{", "{\"tour_id\":\"t\",") }
        val server = Server("tours" to """[{"id":"t","name":"Open"}]""", "rounds" to """[{"id":"r1","name":"Round 1","tour_id":"t"}]""",
            "games" to "[${rows.joinToString(",")}]", "offset=1000" to "[${rows.last()}]")
        assertEquals(1000, server.feed.rounds(Feed.Tournament("e", "Open")).single().games.size)
    }

    @Test fun aFailingStreamIsAskedLessAndLessOften() = runTest {
        val server = Server(*Array(6) { "first" to "[${game("a", "40:00")}]" })
        val waits = mutableListOf<Int>()
        val live = LiveGames(server.feed, { flow { throw FeedException(500) } }, { waits += it; if (waits.size == 6) throw CancellationException() })
        assertFailsWith<CancellationException> { live.run(::find) }
        assertEquals(listOf(2, 4, 8, 10, 10, 10), waits)
        // The games themselves were read every time.
        assertTrue(!live.current.value.isOffline)
    }

    @Test fun opensTheGameOnThePhoneAtTheShownMove() {
        assertEquals("https://chessever.com/games/abc?fen=8%2F8%20w", gameLink("abc", "8/8 w"))
        assertNull(gameLink("../x", null))
    }
}
