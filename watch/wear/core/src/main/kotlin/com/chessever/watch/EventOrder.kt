package com.chessever.watch

import java.time.Duration
import java.time.Instant
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** A section of a tournament: "Open", "Women", "Group A". */
@Serializable
data class EventSection(
    val id: String, val name: String? = null, val slug: String? = null, @SerialName("avg_elo") val elo: Double? = null,
    val dates: List<String?>? = null, @SerialName("is_mirror") val mirror: Boolean? = null,
) { val start get() = dates?.firstOrNull()?.let(::timestamp) }

@Serializable
data class EventRound(val id: String, val name: String? = null, @SerialName("starts_at") val startsAt: String? = null, @SerialName("tour_id") val tourId: String? = null) {
    val title get() = name ?: "Round"
    val start get() = startsAt?.let(::timestamp)
}

/** One round of one section with its boards. */
data class RoundBlock(
    val tourId: String,
    /** Strongest section first. */
    val rank: Int,
    /** The section as the phone's picker names it. */
    val label: String,
    internal val round: EventRound,
    /** Numbered boards first, the others after them in the feed's order. */
    val games: List<GameRow>,
    /** Its schedule, or its boards' latest move when that is missing. */
    val start: Instant?,
    val hasStarted: Boolean,
    val isFullyPlayed: Boolean,
) {
    val id get() = round.id
    val name get() = round.title
    /** "R9" for "Round 9". */
    val short get() = SHORT.find(name)?.let { "R${it.groupValues[1]}" } ?: name
    private companion object { val SHORT = Regex("^round\\s+(\\d+)\\b", RegexOption.IGNORE_CASE) }
}

/**
 * Every section's rounds as one list, in the order of the phone's Combined view.
 * The twin of EventOrder.swift and of `watchEventSections` in
 * lib/watch/core/watch_event_layout.dart, which explains each rule;
 * watch/fixtures/rules.json holds all three to it.
 */
fun eventOrder(sections: List<EventSection>, rounds: List<EventRound>, games: List<GameRow>, event: String?, now: Instant): List<RoundBlock> {
    val real = sections.filter { it.mirror != true && !Regex("\\bcombined\\b").containsMatchIn("${it.name.orEmpty()} ${it.slug.orEmpty()}".lowercase()) }
    val ranked = real.ifEmpty { sections }.sortedWith(compareByDescending<EventSection> { it.elo?.toInt() ?: -1 }.thenComparing { a, b -> dates(a.start, b.start, latestFirst = true) })
    val byId = rounds.associateBy { it.id }
    val roundsOf = rounds.groupBy { it.tourId.orEmpty() }
    val gamesOf = games.groupBy { it.tourId.orEmpty() }
    val copies = mirrors(ranked.map { it.id }, gamesOf, roundsOf)
    val bySection = ranked.mapIndexedNotNull { rank, section ->
        val own = gamesOf[section.id]
        if (section.id in copies || own.isNullOrEmpty()) return@mapIndexedNotNull null
        val label = categoryLabel(section.name ?: "Section", event)
        regularOrder(own.groupBy { it.roundId.orEmpty() }.map { (id, unordered) ->
            val boards = unordered.sortedBy { it.boardNr ?: Int.MAX_VALUE }
            val round = byId[id] ?: EventRound(id, roundName(boards[0].roundSlug.orEmpty()), null, section.id)
            RoundBlock(
                section.id, rank, label, round, boards, start = round.start ?: boards.mapNotNull { it.movedAt }.maxOrNull(),
                hasStarted = boards.any { it.hasStarted } || round.start?.let { it <= now } ?: false, isFullyPlayed = boards.all { it.isFinished },
            )
        }, now)
    }
    val groups = groupsSharingARound(bySection).map { members ->
        val own = members.map { bySection[it] }
        Group(merged(own, now), hasMoreToPlay(own, roundsOf, now), now)
    }
    return ordered(groups).flatMap { it.blocks }
}

private val GameRow.hasStarted get() = isFinished || !lastMove.isNullOrBlank() || movedAt != null

/** Undated sinks below dated either way. */
private fun dates(a: Instant?, b: Instant?, latestFirst: Boolean): Int = when {
    a == null || b == null -> (if (a == null) 1 else 0) - (if (b == null) 1 else 0)
    latestFirst -> b.compareTo(a)
    else -> a.compareTo(b)
}

// One section, as the phone's own Games tab orders its rounds.

private enum class Status { LIVE, ONGOING, COMPLETED, UPCOMING }

private fun status(block: RoundBlock, now: Instant): Status {
    if (block.games.any { it.isPlaying }) return Status.LIVE
    val start = block.round.start?.takeIf { it <= now } ?: return Status.UPCOMING
    return if (Duration.between(start, now) < Duration.ofDays(1)) Status.ONGOING else Status.COMPLETED
}

/** An open round with no board the phone's list would show as played. */
private fun isPairingOnly(block: RoundBlock, now: Instant) = status(block, now) != Status.COMPLETED && block.games.none { it.hasStarted }

private val NUMBERED = Regex("round\\s+(\\d+)", RegexOption.IGNORE_CASE)
private fun number(block: RoundBlock) = NUMBERED.matchEntire(block.name.trim())?.groupValues?.get(1)?.toIntOrNull()

private fun byNumber(a: RoundBlock, b: RoundBlock, ascending: Boolean = false): Int {
    val x = number(a)
    val y = number(b)
    return when {
        x == null || y == null -> ((if (x == null) 1 else 0) - (if (y == null) 1 else 0)).takeIf { it != 0 } ?: a.name.compareTo(b.name)
        x != y -> if (ascending) x.compareTo(y) else y.compareTo(x)
        else -> a.name.compareTo(b.name)
    }
}

private fun byStart(ascending: Boolean) = Comparator<RoundBlock> { a, b -> dates(a.start, b.start, latestFirst = !ascending).takeIf { it != 0 } ?: byNumber(a, b, ascending) }

private fun regularOrder(blocks: List<RoundBlock>, now: Instant): List<RoundBlock> {
    val state = blocks.associate { it.id to status(it, now) }
    val pairings = blocks.filter { isPairingOnly(it, now) }.map { it.id }.toSet()
    val source = blocks.filter { it.id !in pairings }
    val states = source.map { state.getValue(it.id) }
    val next = source.filter { state[it.id] == Status.UPCOMING }.minWithOrNull { a, b -> dates(a.round.start, b.round.start, latestFirst = false).takeIf { it != 0 } ?: a.name.compareTo(b.name) }
    val visible = source.filter { block ->
        val upcoming = state[block.id] == Status.UPCOMING
        when {
            source.all { it.round.start != null } || states.all { it == Status.UPCOMING } -> true
            Status.LIVE in states || Status.ONGOING in states -> !upcoming
            Status.COMPLETED in states && upcoming -> next?.id == block.id
            else -> !upcoming
        }
    }
    val all = visible + blocks.filter { it.id in pairings }
    if (all.size < 2) return all
    fun started(b: RoundBlock) = b.id !in pairings || state[b.id] != Status.UPCOMING || b.round.start?.let { it <= now } ?: false
    val numbered = !all.all { state[it.id] == Status.UPCOMING } && all.all { number(it) != null }
    val begun = all.filter(::started).sortedWith { a, b ->
        val live = (if (state[a.id] == Status.LIVE) 0 else 1) - (if (state[b.id] == Status.LIVE) 0 else 1)
        if (live != 0) live else (if (numbered) byNumber(a, b) else 0).takeIf { it != 0 } ?: byStart(false).compare(a, b)
    }
    val future = all.filterNot(::started).sortedWith(byStart(true))
    // The next round leads once everything begun is played out.
    val active = all.filter { it.id !in pairings }
    val promoted = if (all.none { state[it.id] == Status.LIVE } && active.isNotEmpty() && active.all { state[it.id] == Status.COMPLETED || it.isFullyPlayed }) {
        all.filter { it.id in pairings }.sortedWith(byStart(true)).firstOrNull()
    } else null
    return listOfNotNull(promoted) + (begun + future).filter { it.id != promoted?.id }
}

// Sections merged into one list.

private class Group(val blocks: List<RoundBlock>, val isOpen: Boolean, now: Instant) {
    private val begun = blocks.filter { !isPairingOnly(it, now) }
    val hasStarted = begun.isNotEmpty()
    val latest = begun.mapNotNull { it.start }.maxOrNull()
    val earliest = blocks.mapNotNull { it.start }.minOrNull()
}

/** The same name on the same day. */
private fun key(block: RoundBlock): String {
    val name = block.name.trim().lowercase().replace(Regex("\\s+"), " ")
    return block.start?.let { "$name@${Math.floorDiv(it.epochSecond, 86_400L)}" } ?: name
}

private fun groupsSharingARound(sections: List<List<RoundBlock>>): List<List<Int>> {
    class Found(val members: MutableList<Int>, val keys: MutableSet<String>)
    val groups = mutableListOf<Found>()
    sections.forEachIndexed { i, blocks ->
        if (blocks.isEmpty()) return@forEachIndexed
        val own = blocks.map(::key).toMutableSet()
        val shared = groups.filter { group -> group.keys.any { it in own } }
        val first = shared.firstOrNull()
        if (first == null) { groups += Found(mutableListOf(i), own); return@forEachIndexed }
        for (other in shared.drop(1)) { first.members += other.members; first.keys += other.keys; groups -= other }
        first.members += i
        first.keys += own
    }
    return groups.map { it.members.sorted() }
}

/**
 * A round another section already listed joins it. A new one goes right after the
 * previous round of its own section or, with none placed yet, by date.
 */
private fun merged(sections: List<List<RoundBlock>>, now: Instant): List<RoundBlock> {
    val keys = mutableListOf<String>()
    val byKey = mutableMapOf<String, MutableList<RoundBlock>>()
    val dates = mutableMapOf<String, Instant>()
    val future = mutableSetOf<String>()
    fun position(date: Instant?): Int {
        var tail = keys.size
        while (tail > 0 && keys[tail - 1] in future) tail--
        if (date == null) return tail
        return (0 until tail).firstOrNull { keys[it] !in future && (dates[keys[it]]?.let { d -> d < date } ?: true) } ?: tail
    }
    for (blocks in sections) {
        var previous: Int? = null
        for (block in blocks) {
            val k = key(block)
            var at = keys.indexOf(k)
            if (at < 0) {
                at = previous?.let { it + 1 } ?: position(block.start)
                keys.add(at, k)
                block.start?.let { dates[k] = it }
                if (isPairingOnly(block, now)) future += k
            }
            previous = at
            byKey.getOrPut(k) { mutableListOf() } += block
        }
    }
    return keys.flatMap { byKey.getValue(it) }
}

private fun hasMoreToPlay(sections: List<List<RoundBlock>>, rounds: Map<String, List<EventRound>>, now: Instant) = sections.any { blocks ->
    blocks.any { status(it, now) != Status.COMPLETED && !it.isFullyPlayed } || rounds[blocks.firstOrNull()?.tourId.orEmpty()].orEmpty().any { it.start?.let { start -> start > now } ?: false }
}

/** Being played first, the latest on top; with none, the next to start; then what is over. */
private fun ordered(groups: List<Group>): List<Group> {
    val playing = groups.filter { it.hasStarted && it.isOpen }.sortedWith { a, b -> dates(a.latest, b.latest, latestFirst = true) }
    val over = groups.filter { it.hasStarted && !it.isOpen }.sortedWith { a, b -> dates(a.latest, b.latest, latestFirst = true) }
    val coming = groups.filter { !it.hasStarted }.sortedWith { a, b -> dates(a.earliest, b.earliest, latestFirst = false) }
    return if (playing.isEmpty() && groups.size > 1) coming.take(1) + over + coming.drop(1) else playing + over + coming
}

/**
 * Sections most of whose boards are copies of boards elsewhere: the same players
 * with the same colours, starting within half an hour of each other.
 */
private fun mirrors(ids: List<String>, games: Map<String, List<GameRow>>, rounds: Map<String, List<EventRound>>): Set<String> {
    class Board(val pairing: String, val start: Instant?, val slug: String)
    fun same(a: Board, b: Board) = if (a.start != null && b.start != null) Duration.between(a.start, b.start).abs() <= Duration.ofMinutes(30) else a.slug.isNotEmpty() && a.slug == b.slug
    val boards = ids.mapNotNull { id -> games[id]?.takeIf { it.size > 1 }?.let { own ->
        val starts = rounds[id].orEmpty().associate { it.id to it.start }
        id to own.map { g -> Board((0..1).joinToString("|") { g.players?.getOrNull(it)?.name.orEmpty().trim().lowercase() }, starts[g.roundId.orEmpty()], g.roundSlug.orEmpty()) }
    } }.toMap()
    val found = mutableSetOf<String>()
    while (true) {
        val left = ids.filter { it in boards && it !in found }
        if (left.size < 2) return found
        val byPairing = left.flatMap { id -> boards.getValue(id).map { id to it } }.groupBy { it.second.pairing }
        var worst: String? = null
        var size = 0
        for (id in left.reversed()) {
            val own = boards.getValue(id)
            val copies = own.count { b -> byPairing.getValue(b.pairing).any { it.first != id && same(b, it.second) } }
            if (copies * 2 > own.size && own.size > size) { worst = id; size = own.size }
        }
        found += worst ?: return found
    }
}

private const val DASHES = "\\-–—―−"

/** "Open | Group A" under the event "Open" is "Group A". */
fun categoryLabel(full: String, event: String?): String {
    var name = full.trim()
    val parent = event.orEmpty().trim().replace(Regex("[\\s|:$DASHES/•]+$"), "")
    if (parent.isNotEmpty() && name.length > parent.length && name.lowercase().startsWith(parent.lowercase())) {
        Regex("^\\s*[|:$DASHES/•]\\s*(.+)$").find(name.drop(parent.length))?.groupValues?.get(1)?.trim()?.takeIf { it.isNotEmpty() }?.let { name = it }
    }
    for (mark in listOf("|", ":")) if (mark in name) return name.substringAfterLast(mark).trim()
    Regex("(Boards?\\s+\\d+[\\-+]?\\d*\\+?)$", RegexOption.IGNORE_CASE).find(name)?.let { return it.groupValues[1] }
    Regex("((?:Group|Section|Division|Category)\\s+\\w+)$", RegexOption.IGNORE_CASE).find(name)?.let { return it.groupValues[1] }
    return name
}

/** "quarter-final-2" reads "Quarter Final 2" until the schedule has the real name. */
fun roundName(slug: String) = slug.split('-', '_', ' ').filter { it.isNotEmpty() }.joinToString(" ") { it.replaceFirstChar(Char::uppercase) }.ifEmpty { "Round" }

/** Two teams, their score and their boards. */
data class TeamMatch(val id: String, val home: String, val away: String, val games: List<GameRow> = emptyList()) {
    /** The home team's colour in a game. */
    fun side(game: GameRow) = if (team(game, Side.WHITE)?.lowercase() == home.lowercase()) Side.WHITE else Side.BLACK

    fun score(home: Boolean) = games.sumOf { g ->
        when (g.score(if (home) side(g) else side(g).opposite)) { "1" -> 1.0; "½" -> 0.5; else -> 0.0 }
    }

    /** The same match with each game as it stands now. */
    fun updated(now: (GameRow) -> GameRow) = copy(games = games.map(now))
}

private fun team(game: GameRow, side: Side) = game.player(side)?.team?.trim()?.takeIf { it.isNotEmpty() }

/** A round's team matches, or null when fewer than three in four boards name two teams. */
fun teamMatches(games: List<GameRow>): List<TeamMatch>? {
    val teamed = games.filter { g -> team(g, Side.WHITE)?.let { w -> team(g, Side.BLACK)?.let { !it.equals(w, ignoreCase = true) } } ?: false }
    if (games.isEmpty() || teamed.size * 4 < games.size * 3) return null
    return teamed.sortedBy { it.boardNr ?: Int.MAX_VALUE }
        .groupBy { g -> Side.entries.map { team(g, it)!!.lowercase() }.sorted().joinToString("\u0000") }
        .map { (key, own) -> TeamMatch(key, team(own[0], Side.WHITE)!!, team(own[0], Side.BLACK)!!, own) }
}
