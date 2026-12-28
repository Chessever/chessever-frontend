package com.chessever.watch.app

import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.chessever.watch.Feed
import com.chessever.watch.GameRow
import com.chessever.watch.LiveGames
import com.chessever.watch.RoundBlock
import com.chessever.watch.TeamMatch
import com.chessever.watch.teamMatches
import java.time.Duration
import java.time.Instant
import kotlin.random.Random
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/**
 * The boards of one tournament, round by round, or a single game. Lists read who
 * plays whom at once and each position when its board comes near the glass; the
 * boards in play then follow live. The twin of RoundBoards.swift.
 */
class RoundBoards(val tournament: Feed.Tournament?, private val only: String?, private val feed: Feed) {
    private val live = LiveGames(feed)
    var rounds by mutableStateOf(emptyList<RoundBlock>())
        private set
    /** Of team rounds only: the matches, and the boards that belong to none. */
    var matches by mutableStateOf(emptyMap<String, List<TeamMatch>>())
        private set
    var withoutMatch by mutableStateOf(emptyMap<String, List<GameRow>>())
        private set
    /** Every board in the order of the list, for swiping from one to the next. */
    var ids by mutableStateOf(listOfNotNull(only))
        private set
    var hasLoaded by mutableStateOf(false)
        private set
    var hasFailed by mutableStateOf(false)
        private set
    var isOffline by mutableStateOf(false)
        private set
    /** The boards in play near the one on screen: only these are followed live. */
    var listening by mutableStateOf(listOfNotNull(only))
        private set

    private val newest = mutableStateMapOf<String, GameRow>()
    private var pairings = emptyMap<String, GameRow>()
    private var center: String? = null
    private val wanted = mutableSetOf<String>()
    /** On the watch's own running clock: the time of day may be set back. */
    private var nextLook = Long.MIN_VALUE
    private val several get() = rounds.distinctBy { it.tourId }.size > 1

    /** "Women · Round 9" when the tournament has several sections. */
    fun title(round: RoundBlock) = if (several) "${round.label} · ${round.name}" else round.name

    /** The sections with boards, strongest first. */
    val sections get() = rounds.sortedBy { it.rank }.distinctBy { it.tourId }.map { it.tourId to it.label }

    fun game(id: String): GameRow? = newest[id] ?: pairings[id]

    /**
     * The board on screen. The live ones around it change only when it comes close to
     * the edge of what is followed, not with every board that scrolls by.
     */
    fun look(id: String?) {
        if (only != null || id == null || id !in pairings) return
        center = id
        chooseLive()
    }

    private fun chooseLive() {
        if (only != null || ids.isEmpty()) return
        val at = ids.indexOf(center).coerceAtLeast(0)
        fun playing(reach: Int) = ids.subList(maxOf(0, at - reach), minOf(ids.size, at + reach + 1)).filter { game(it)?.isPlaying == true }
        if (listening.isEmpty() || !listening.containsAll(playing(2))) listening = playing(6)
    }

    /** Runs while the page is up, and starts again when [listening] changes. */
    suspend fun run() {
        while (true) {
            if (tournament != null && SystemClock.elapsedRealtime() >= nextLook) load(tournament)
            val before = listening
            chooseLive()
            // The page starts this again with the new boards.
            if (listening != before) return
            if (live.current.value.games.isNotEmpty()) delay(300)
            val near = listening
            val rest = (nextLook - SystemClock.elapsedRealtime()).coerceAtLeast(1000)
            if (near.isNotEmpty()) withTimeoutOrNull(if (tournament == null) Long.MAX_VALUE else rest) { follow(near) }
            // A single game is over; a tournament goes on with its next round.
            if (tournament == null) return
            delay(nextLook - SystemClock.elapsedRealtime())
        }
    }

    private suspend fun follow(near: List<String>) = coroutineScope {
        val copy = launch { live.current.collect(::take) }
        try { live.run { it.games(near) } } finally { copy.cancel(); take(live.current.value) }
    }

    private suspend fun load(tournament: Feed.Tournament) {
        try {
            val found = feed.rounds(tournament)
            val teams = found.mapNotNull { r -> teamMatches(r.games)?.let { r.id to it } }.toMap()
            val alone = found.filter { it.id in teams }.associate { r -> r.id to teams.getValue(r.id).flatMap { it.games }.map { it.id }.toSet().let { inside -> r.games.filter { it.id !in inside } } }
            pairings = found.flatMap { it.games }.associateBy { it.id }
            matches = teams
            withoutMatch = alone
            ids = found.flatMap { r -> teams[r.id].orEmpty().flatMap { it.games } + (alone[r.id] ?: r.games) }.map { it.id }
            rounds = found
            nextLook = SystemClock.elapsedRealtime() + secondsToNextLook(found) * 1000
            hasFailed = false
            refresh()
        } catch (e: CancellationException) { throw e } catch (_: Exception) {
            hasFailed = true
            nextLook = SystemClock.elapsedRealtime() + 20_000
        }
        hasLoaded = true
    }

    /** Boards that moved on since their position was read: those near the one on screen are read again, the others when they come up. */
    private suspend fun refresh() {
        val old = newest.filter { (id, row) -> pairings[id]?.let { it.isFinished != row.isFinished || (it.movedAt ?: Instant.MIN) > (row.movedAt ?: Instant.MIN) } ?: false }.keys.toList()
        val at = ids.indexOf(center).coerceAtLeast(0)
        val near = old.filter { ids.indexOf(it) in at - 6..at + 6 }
        (old - near.toSet()).forEach(newest::remove)
        feed.games(near).forEach(::keep)
    }

    private fun take(now: LiveGames.State) {
        now.games.forEach(::keep)
        isOffline = now.isOffline
    }

    /** Answers cross each other: an older position never replaces a newer one, and a finished game stays finished. */
    private fun keep(row: GameRow) {
        val old = newest[row.id]
        if (old == row || old != null && old.isFinished && !row.isFinished) return
        val before = old?.movedAt
        val after = row.movedAt
        if (!row.isFinished && before != null && after != null && after < before) return
        newest[row.id] = row
    }

    /** Boards that come on screen together are asked for together. */
    fun need(id: String, scope: CoroutineScope) {
        if (id in newest || !wanted.add(id) || wanted.size > 1) return
        scope.launch {
            val ids = try { delay(60); wanted.toList() } finally { wanted.clear() }
            for (wait in listOf(3_000L, 10_000L, 30_000L, 0L)) {
                try { return@launch feed.games(ids).forEach(::keep) } catch (e: CancellationException) { throw e } catch (_: Exception) { delay(wait) }
            }
        }
    }
}

/**
 * When the rounds are worth reading again: about each minute while a round is due and
 * none of its boards has a move, soon after the next start, and otherwise about every
 * five minutes. Every watch adds its own few seconds, or all of them would ask at once
 * when a round starts.
 */
internal fun secondsToNextLook(rounds: List<RoundBlock>, now: Instant = Instant.now()): Long {
    val waiting = rounds.filter { r -> r.games.none { it.isPlaying || it.isFinished } }.mapNotNull { it.start }.map { Duration.between(now, it).seconds }
    if (waiting.any { it in -3600..0 }) return 60 + Random.nextLong(30)
    return (waiting.filter { it > 0 }.minOrNull()?.let { (it + 20).coerceIn(60, 300) } ?: 300) + Random.nextLong(60)
}
