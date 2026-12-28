package com.chessever.watch

import java.io.File
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

/** watch/fixtures/rules.json is written by the phone's Dart code. */
@Serializable
private data class Rules(
    val games: List<Game>, val now: String, val clocks: List<Clock>, val clockTexts: List<Text>, val calmTexts: List<Text>,
    val evalLabels: List<Label>, val evalShares: List<Share>, val mates: List<Mate>,
    val standings: List<Table>, val scores: List<Score>, val events: List<Event>,
) {
    @Serializable data class Event(val now: String, val name: String, val tours: List<EventSection>, val rounds: List<EventRound>, val games: List<GameRow>, val order: List<Block>)
    @Serializable data class Block(val label: String, val games: List<String>, val matches: List<String>)
    @Serializable data class Game(val pgn: String, val positions: List<Stop>)
    @Serializable data class Stop(val fen: String, val label: String, val uci: String? = null, val clock: Double? = null, val cp: Int? = null, val mate: Int? = null)
    @Serializable data class Clock(val row: GameRow, val white: Int?, val black: Int?)
    @Serializable data class Text(val seconds: Int, val text: String)
    @Serializable data class Label(val cp: Int? = null, val mate: Int? = null, val label: String)
    @Serializable data class Mate(val fen: String, val won: String?)
    @Serializable data class Share(val pawns: Double, val share: Double)
    @Serializable data class Table(val players: List<JsonObject>, val order: List<String>)
    @Serializable data class Score(val value: Double, val text: String)
}

private val rules = Json { ignoreUnknownKeys = true }.decodeFromString<Rules>(File("../../fixtures/rules.json").readText())

class SharedRulesTest {
    @Test fun replaysTheSharedGames() {
        assertTrue(rules.games.size > 30)
        for (game in rules.games) {
            val expected = game.positions.map { p ->
                ReplayPosition(p.fen, p.label.substringAfter(' ').takeIf { p.uci != null } ?: "", p.uci, p.label, p.clock,
                    if (p.cp != null || p.mate != null) Evaluation(p.cp.takeIf { p.mate == null }, p.mate) else null)
            }
            assertEquals(expected, replayPositions(game.pgn), game.pgn.takeLast(80))
        }
    }

    @Test fun runsTheSharedClocks() {
        val now = timestamp(rules.now)!!
        rules.clocks.forEachIndexed { i, c ->
            assertEquals(c.white, c.row.remainingSeconds(Side.WHITE, now), "white, case $i")
            assertEquals(c.black, c.row.remainingSeconds(Side.BLACK, now), "black, case $i")
        }
        rules.clockTexts.forEach { assertEquals(it.text, clockText(it.seconds)) }
        rules.calmTexts.forEach { assertEquals(it.text, calmClockText(it.seconds)) }
        val row = rules.clocks[0].row
        assertTrue(!row.clockHasRunOut(Side.WHITE, now) && row.clockHasRunOut(Side.WHITE, now.plusSeconds(60)))
    }

    @Test fun readsTheSharedEvaluations() {
        rules.evalLabels.forEach { assertEquals(it.label, Evaluation(it.cp, it.mate).label) }
        rules.evalShares.forEach { assertTrue(abs(Evaluation((it.pawns * 100).roundToInt()).whiteShare - it.share) < 0.0001) }
        rules.mates.forEach { assertEquals(it.won, Position.of(it.fen)!!.winner?.name?.lowercase(), it.fen) }
        assertEquals(listOf(1.0, 0.0), Side.entries.map { Evaluation(won = it).whiteShare })
    }

    /** Going move by move, as a live game does, must name every move as the PGN does. */
    @Test fun followingLiveNamesTheSameMoves() {
        for (game in rules.games.take(3)) {
            val all = replayPositions(game.pgn)
            var replay = Replay().update(all.take(1))
            for (p in all.drop(1)) {
                replay = assertNotNull(replay.follow(GameRow("a", fen = p.fen, lastMove = p.uci)))
                assertEquals(p.san.trimEnd('+', '#'), replay.shown!!.san.trimEnd('+'))
                assertEquals(p.fen, replay.shown!!.fen)
            }
            assertNull(replay.follow(GameRow("a", fen = "8/8/8/8/8/8/8/8 w - - 0 1", lastMove = "e2e4")))
        }
    }

    @Test fun anEarlierMoveStaysWhileTheGameGoesOn() {
        val all = replayPositions("1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 *")
        assertEquals(4, Replay().update(all.take(3)).update(all.take(5)).index)
        assertEquals("e4", Replay().update(all.take(5)).go(1).update(all).shown?.san)
        assertEquals("a6", Replay().update(all).go(99).shown?.san)
    }

    @Test fun ranksAsThePhoneDoes() {
        rules.standings.forEach { t -> assertEquals(t.order, table(t.players.map(Standing::of)).map(Standing::name)) }
        rules.scores.forEach { assertEquals(it.text, scoreText(it.value)) }
    }

    @Test fun listsRoundsAsThePhoneDoes() {
        rules.events.forEachIndexed { i, c ->
            val found = eventOrder(c.tours, c.rounds, c.games, c.name, timestamp(c.now)!!)
            assertEquals(c.order.map { it.label }, found.map { "${it.label} ${it.name}" }, "event $i")
            assertEquals(c.order.map { it.games }, found.map { b -> b.games.map { it.id } }, "event $i")
            assertEquals(c.order.map { it.matches }, found.map { b -> teamMatches(b.games).orEmpty().map { "${it.home} ${scoreText(it.score(true))} ${it.away} ${scoreText(it.score(false))} ${it.games.size}" } }, "event $i")
        }
    }
}
