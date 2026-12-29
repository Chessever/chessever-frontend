package com.chessever.watch.app

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.items
import androidx.wear.compose.material3.CircularProgressIndicator
import androidx.wear.compose.material3.Text
import com.chessever.watch.GameRow
import com.chessever.watch.Side
import com.chessever.watch.Standing
import com.chessever.watch.scoreText
import com.chessever.watch.table
import kotlinx.coroutines.delay

/** `8½ / 11`. */
private fun standingScore(p: Standing) = p.score?.let(::scoreText).orEmpty() + p.played?.let { " / $it" }.orEmpty()

private fun details(p: Standing) = listOfNotNull(p.rank?.let { "#$it" }, p.title, p.rating?.toString(), if (p.score == null) null else standingScore(p)).joinToString(" · ")

@Composable
private fun Loading(failed: Boolean) = if (failed) Note("No connection. ChessEver tries again by itself.") else CircularProgressIndicator(Modifier.size(32.dp))

/** Everybody in a section with rank, rating and score. */
@Composable
fun TablePage(model: WatchModel, tour: String, open: (Page) -> Unit) {
    val event = model.events[tour]
    val table = remember(event) { table(event?.standings.orEmpty()) }
    var failed by remember { mutableStateOf(false) }
    WhileAwake(tour) { while (!model.loadEvent(tour)) { failed = true; delay(10_000) }; failed = false }
    RoundList {
        title("Players & scores")
        if (event == null) item { Loading(failed) }
        else if (table.isEmpty()) item { Note("Standings have not been published yet.") }
        items(table) { player ->
            DetailRow(
                player.name, Modifier.press(enabled = player.fideId != null) { open(Page.Player(player.name, player.fideId!!, tour)) },
                after = { if (player.fideId != null) Icon(Icons.forward, 16.dp) },
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Flag(player.fed, 13.dp)
                    FadingText(details(player), type(12, color = Quiet))
                }
            }
        }
    }
}

/** One player's tournament: the score large, then game by game. */
@Composable
fun PlayerPage(model: WatchModel, page: Page.Player, open: (Page) -> Unit) {
    var games by remember { mutableStateOf<List<Pair<GameRow, String>>?>(null) }
    var failed by remember { mutableStateOf(false) }
    val player = model.events[page.tour]?.standings?.firstOrNull { it.fideId == page.fide }
    WhileAwake(page) {
        if (model.events[page.tour] == null) model.loadEvent(page.tour)
        while (true) {
            val found = model.scorecard(page.fide, page.tour)
            failed = found == null
            if (found != null) { games = found; break }
            delay(10_000)
        }
    }
    RoundList {
        title(page.name)
        if (player != null) {
            item { Text(if (player.score == null) "Score unavailable" else standingScore(player), style = type(if (player.score == null) 15 else 30, FontWeight.SemiBold), maxLines = 1) }
            player.rank?.let { rank -> item { Note("Rank $rank") } }
            listOfNotNull(player.performance?.let { "Performance $it" }, player.ratingDiff?.let { "Rating ${if (it >= 0) "+" else ""}$it" }).takeIf { it.isNotEmpty() }?.let { item { Note(it.joinToString("\n")) } }
        }
        val found = games
        if (found == null) item { Loading(failed) } else if (found.isEmpty()) item { Note("No individual games have been published.") }
        items(found.orEmpty(), key = { it.first.id }) { (game, round) ->
            val side = if (game.player(Side.WHITE)?.fideId?.toInt() == page.fide) Side.WHITE else Side.BLACK
            DetailRow(
                game.player(side.opposite)?.name ?: "Opponent unavailable", Modifier.press { open(Page.Game(game.id)) },
                before = { ResultMark(game, side) }, after = { Icon(Icons.forward, 16.dp) },
            ) { FadingText("$round · ${if (side == Side.WHITE) "White" else "Black"}", type(12, color = Quiet)) }
        }
    }
}

/** A result as a scoresheet has it, in the phone's result colours. */
@Composable
private fun ResultMark(game: GameRow, side: Side) = Box(Modifier.width(28.dp), Alignment.Center) {
    val score = game.score(side)
    if (score != null) Text(score, style = type(26, FontWeight.Bold, resultColor(score)), maxLines = 1)
    else if (game.isPlaying) Text("Live", style = type(12, FontWeight.Bold), maxLines = 1, softWrap = false)
    else Text("–", style = type(26, FontWeight.Bold, Quiet))
}
