package com.chessever.watch.app

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.AutoCenteringParams
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.ScalingLazyColumnDefaults
import androidx.wear.compose.foundation.lazy.items
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import androidx.wear.compose.foundation.rotary.RotaryScrollableDefaults
import androidx.wear.compose.material3.CircularProgressIndicator
import androidx.wear.compose.material3.ScrollIndicator
import androidx.wear.compose.material3.Text
import com.chessever.watch.GameRow
import com.chessever.watch.RoundBlock
import com.chessever.watch.Side
import com.chessever.watch.TeamMatch
import com.chessever.watch.scoreText
import kotlinx.coroutines.launch

const val EMPTY = "8/8/8/8/8/8/8/8 w - - 0 1"

private sealed class Entry(val key: String) {
    class Top : Entry("top")
    class Say(val text: String?) : Entry("say")
    class Round(val round: RoundBlock) : Entry(round.id)
    class Match(val round: RoundBlock, val match: TeamMatch) : Entry("${round.id} ${match.id}")
    class Board(val id: String) : Entry(id)
    class Standings : Entry("standings")
    class Leave : Entry("leave")
}

/** The largest board of whole-pixel squares that fits. */
@Composable
fun boardSide(room: Dp): Dp = with(LocalDensity.current) { (room.toPx() / 8).toInt().times(8).toDp() }

/** One tournament as a list of boards, one to a screen, round after round. */
@Composable
fun TournamentPage(model: WatchModel, boards: RoundBoards, open: (Page) -> Unit) {
    val glass = glass()
    val scope = rememberCoroutineScope()
    val tournament = boards.tournament ?: return
    val rounds = boards.rounds
    val offline = boards.hasFailed || boards.isOffline
    val entries = remember(rounds, offline, boards.hasLoaded) {
        buildList {
            add(Entry.Top())
            if (rounds.isEmpty()) add(Entry.Say(if (boards.hasFailed) "No connection. ChessEver tries again by itself." else if (boards.hasLoaded) "Boards have not been published yet." else null))
            else if (offline) add(Entry.Say("Offline · showing the last boards."))
            for (round in rounds) {
                add(Entry.Round(round))
                for (match in boards.matches[round.id].orEmpty()) { add(Entry.Match(round, match)); match.games.forEach { add(Entry.Board(it.id)) } }
                (boards.withoutMatch[round.id] ?: round.games).forEach { add(Entry.Board(it.id)) }
            }
            if (rounds.isNotEmpty()) add(Entry.Standings())
            add(Entry.Leave())
        }
    }
    // It opens with the round in the middle, the tournament above and the first board below.
    val list = rememberScalingLazyListState(initialCenterItemIndex = 1)
    val at by remember(list) { derivedStateOf { list.layoutInfo.visibleItemsInfo.firstOrNull { it.index == list.centerItemIndex }?.key as? String } }
    val roundOf = remember(rounds) { rounds.flatMap { r -> r.games.map { it.id to r } + (r.id to r) }.toMap() }
    // Under an open game this list says nothing: both share the same boards.
    val onTop = LocalOnTop.current
    LaunchedEffect(at, onTop) { if (onTop) boards.look(at) }
    WhileAwake(boards.listening) { boards.run() }
    CompositionLocalProvider(LocalOffline provides boards.isOffline) {
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            ScalingLazyColumn(
                Modifier.fillMaxSize(), list, contentPadding = PaddingValues(horizontal = glass * 0.052f), verticalArrangement = Arrangement.spacedBy(6.dp),
                autoCentering = AutoCenteringParams(itemIndex = 1),
                // One board always comes to rest in the middle, where round glass is widest.
                flingBehavior = ScalingLazyColumnDefaults.snapFlingBehavior(list), rotaryScrollableBehavior = RotaryScrollableDefaults.snapBehavior(list),
            ) {
                items(entries, key = { it.key }) { entry ->
                    when (entry) {
                        is Entry.Top -> TournamentCard(model, tournament, isHeading = true)
                        is Entry.Say -> if (entry.text == null) CircularProgressIndicator(Modifier.size(32.dp)) else Note(entry.text)
                        is Entry.Round -> RoundHeading(entry.round, boards.title(entry.round), entry.round.games.map { boards.game(it.id) ?: it })
                        is Entry.Match -> MatchCard(entry.match.updated { boards.game(it.id) ?: it }, Modifier.press {
                            val first = entries.indexOfFirst { it.key == entry.match.games.firstOrNull()?.id }
                            if (first >= 0) scope.launch { list.animateScrollToItem(first) }
                        })
                        is Entry.Board -> {
                            LaunchedEffect(entry.id) { boards.need(entry.id, scope) }
                            boards.game(entry.id)?.let { BoardTile(it, Modifier.press(fills = false) { open(Page.Game(entry.id, tournament)) }) }
                        }
                        is Entry.Standings -> RowLabel("Standings", Icons.people, modifier = Modifier.press { boards.sections.let { open(if (it.size == 1) Page.Table(it[0].first) else Page.Sections(it)) } })
                        is Entry.Leave -> RowLabel("Back to Current", Icons.backward, leads = false, modifier = Modifier.press { model.pages.removeLastOrNull() })
                    }
                }
            }
            val round = roundOf[at]
            TimeLine(round?.short)
            if (round != null && round.games.size > 1) Spine(round.games.map { it.id == at }, round.games.map { boards.game(it.id)?.isPlaying == true })
            else ScrollIndicator(list, Modifier.align(Alignment.CenterEnd))
        }
    }
}

/** Which round follows and where it stands. */
@Composable
private fun RoundHeading(round: RoundBlock, title: String, games: List<GameRow>) {
    val done = games.count { it.isFinished }
    val playing = games.count { it.isPlaying }
    Column(Modifier.fillMaxWidth().background(Surface, RoundedCornerShape(14.dp)).padding(horizontal = 14.dp, vertical = 7.dp).semantics(mergeDescendants = true) { heading() }, Arrangement.spacedBy(1.dp)) {
        Text(title, style = type(15, FontWeight.Bold), maxLines = 2)
        Text(
            when {
                !round.hasStarted -> round.start?.let { nextRoundText(it, "Starts") } ?: "Pairings"
                playing > 0 -> if (playing == games.size) "$playing live" else "$playing of ${games.size} live"
                done == games.size -> "Finished"
                else -> "$done of ${games.size} finished"
            },
            style = type(12, if (playing > 0) FontWeight.SemiBold else FontWeight.Normal, if (playing > 0) Ink else Quiet), maxLines = 1,
        )
    }
}

/**
 * A team match with its score, and board by board from the first team's side: a dot is
 * a game still being played. Its boards follow it.
 */
@Composable
private fun MatchCard(match: TeamMatch, modifier: Modifier) {
    val home = match.score(true)
    val away = match.score(false)
    Column(modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp), Arrangement.spacedBy(3.dp)) {
        for ((name, score, leads) in listOf(Triple(match.home, home, home >= away), Triple(match.away, away, away >= home))) {
            val style = type(14, if (leads) FontWeight.Bold else FontWeight.Medium, if (leads) Ink else Quiet)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { Text(name, Modifier.weight(1f), style = style, maxLines = 2); Text(scoreText(score), style = style) }
        }
        Row(Modifier.padding(top = 2.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            Row(Modifier.weight(1f), Arrangement.spacedBy(5.dp)) {
                match.games.take(8).forEach { game -> game.score(match.side(game)).let { Text(it ?: "•", style = type(15, if (it == null) FontWeight.Normal else FontWeight.Bold, it?.let(::resultColor) ?: Quiet)) } }
            }
            if (match.games.any { it.isPlaying }) Text("Live", style = type(12, FontWeight.SemiBold)) else if (match.games.all { it.isFinished }) Text("Final", style = type(12, color = Quiet))
            Icon(Icons.down, 16.dp)
        }
    }
}

/** One whole game inside the circle: two lines and the board. */
@Composable
private fun BoardTile(game: GameRow, modifier: Modifier) {
    val glass = glass()
    val side = boardSide(glass * 0.595f)
    // The lines end where the glass does.
    val line = minOf(chord(glass, side / 2 + 19.dp) - 3.dp, side + 12.dp)
    Column(modifier.fillMaxWidth().padding(vertical = glass * 0.05f), Arrangement.spacedBy(3.dp), Alignment.CenterHorizontally) {
        PlayerLine(game, Side.BLACK, Modifier.width(line))
        BoardView(game.fen ?: EMPTY, game.lastMove, Modifier.size(side))
        PlayerLine(game, Side.WHITE, Modifier.width(line))
    }
}

/**
 * The index by the crown, along the rim: a mark for each board of the round, the live
 * ones lit, the one in view white and wider. Boards share a mark when there are many.
 */
@Composable
private fun Spine(here: List<Boolean>, live: List<Boolean>) {
    Canvas(Modifier.fillMaxSize()) {
        val radius = size.minDimension / 2
        val marks = minOf(here.size, 40)
        val each = minOf(7f, 76f / marks)
        val share = (here.size + marks - 1) / marks
        val groups = here.indices.chunked(share)
        groups.forEachIndexed { i, own ->
            val current = own.any { here[it] }
            val width = (if (current) 6.dp else 3.dp).toPx()
            val inset = 2.dp.toPx() + width / 2
            val color = if (current) Ink else Color(if (own.any { live[it] }) 0xFF6F8A5B else 0xFF3A4237)
            drawArc(
                color, (i - groups.size / 2f) * each + each * 0.2f, each * 0.6f, false, Offset(center.x - radius + inset, center.y - radius + inset), Size((radius - inset) * 2, (radius - inset) * 2),
                style = Stroke(width, cap = if (each > 3) StrokeCap.Round else StrokeCap.Butt),
            )
        }
    }
}

/** Which table, when a tournament has several sections. */
@Composable
fun SectionsPage(sections: List<Pair<String, String>>, open: (Page) -> Unit) = RoundList {
    title("Standings")
    items(sections) { (id, label) -> RowLabel(label, Icons.people, modifier = Modifier.press { open(Page.Table(id)) }) }
}
