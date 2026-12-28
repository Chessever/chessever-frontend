package com.chessever.watch

import kotlin.test.Test
import kotlin.test.assertTrue
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Reads ChessEver's real server once, as the watch does. Runs only where the public
 * key is, on the release run; its log is public, so it prints counts.
 */
class RealServerTest {
    @Test fun readsTheRealServer() = runBlocking {
        val key = System.getenv("SUPABASE_ANON_KEY").orEmpty()
        if (key.isEmpty()) return@runBlocking
        val feed = Feed(Feed.PRODUCTION, key, send = ::send)
        val tournaments = feed.tournaments()
        assertTrue(tournaments.isNotEmpty())
        val rounds = tournaments.take(3).associateWith { feed.rounds(it) }
        println("Real server: ${tournaments.size} tournaments, ${rounds.values.sumOf { r -> r.sumOf { it.games.size } }} boards in the first three")
        val boards = rounds.values.flatten().flatMap { it.games }
        assertTrue(boards.isNotEmpty())
        // Any board can be listened to, also one that is over.
        val near = (boards.filter { it.isPlaying }.ifEmpty { boards }).take(3).map { it.id }
        assertTrue(feed.games(near).size == near.size)
        val joined = runCatching { withTimeoutOrNull(20_000) { HeldRequests(feed).changes(near).first() } }
        println("Real server: live stream " + (joined.getOrNull()?.let { "works" } ?: "FAILED, moves come every ten seconds"))
    }
}
