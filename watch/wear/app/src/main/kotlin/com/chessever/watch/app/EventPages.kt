package com.chessever.watch.app

import android.content.Intent
import android.icu.text.MessageFormat
import android.net.Uri
import androidx.compose.animation.core.LinearEasing
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.foundation.lazy.AutoCenteringParams
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.ScalingLazyColumnDefaults
import androidx.wear.compose.foundation.lazy.ScalingLazyListScope
import androidx.wear.compose.foundation.lazy.itemsIndexed
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import androidx.wear.compose.material3.CircularProgressIndicator
import androidx.wear.compose.material3.Text
import androidx.wear.remote.interactions.RemoteActivityHelper
import com.chessever.watch.GameRow
import com.chessever.watch.Side
import com.chessever.watch.Standing
import com.chessever.watch.gameLink
import com.chessever.watch.place
import com.chessever.watch.scoreText
import com.chessever.watch.surname
import com.chessever.watch.table
import java.util.Locale
import kotlinx.coroutines.guava.await
import kotlinx.coroutines.launch

/** Pages that lie over a game; a swipe or the back button takes the top one away. */
sealed interface Page {
    class More(val game: GameRow, val fen: String?) : Page
    class Player(val name: String, val fide: Int, val federation: String?, val tour: String) : Page
    class Table(val tour: String) : Page
}

@Composable
fun PageView(model: WatchModel, page: Page, open: (Page) -> Unit) = when (page) {
    is Page.More -> MorePage(model, page.game, page.fen, open)
    is Page.Player -> PlayerPage(model, page)
    is Page.Table -> TablePage(model, page.tour, open)
}

/** Sizes are drawn for a large watch and shrink with the glass. */
@Composable
private fun glass() = (LocalConfiguration.current.screenWidthDp / 227f).coerceAtMost(1f)

/** The phone's photo of a player, or their initial while there is none. */
@Composable
private fun PlayerPhoto(model: WatchModel, fide: Int?, name: String, size: Dp) {
    LaunchedEffect(fide) { if (fide != null) model.loadPhoto(fide) }
    Box(Modifier.size(size).clip(CircleShape).background(Color.White.copy(alpha = 0.1f)).clearAndSetSemantics {}, Alignment.Center) {
        val photo = model.photos[fide]
        if (photo == null) Text(surname(name).take(1), style = inter((size.value * 0.45f).sp, FontWeight.Bold, Quiet))
        else Image(photo.asImageBitmap(), null, Modifier.fillMaxSize(), Alignment.TopCenter, ContentScale.Crop, if (LocalWristDown.current) 0.6f else 1f, filterQuality = FilterQuality.High)
    }
}

/** More about a game: a long press away. */
@Composable
private fun MorePage(model: WatchModel, game: GameRow, fen: String?, open: (Page) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var answer by remember { mutableStateOf<String?>(null) }
    ScalingLazyColumn(
        Modifier.fillMaxSize(), rememberScalingLazyListState(initialCenterItemIndex = 0), autoCentering = null,
        contentPadding = PaddingValues(start = 22.dp, end = 22.dp, top = 42.dp * glass(), bottom = 40.dp), verticalArrangement = Arrangement.spacedBy(5.dp),
    ) {
        game.tourId?.let { tour ->
            for (side in Side.entries) {
                val player = game.player(side) ?: continue
                val fide = player.fideId?.toInt()?.takeIf { it > 0 } ?: continue
                pill({ open(Page.Player(player.name.orEmpty(), fide, player.fed, tour)) }) {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 10.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                        PlayerPhoto(model, fide, player.name.orEmpty(), 28.dp)
                        FadingText(surname(player.name.orEmpty()), inter(14.sp, FontWeight.Bold))
                    }
                }
            }
            pill({ open(Page.Table(tour)) }) { Text("Standings", style = inter(14.sp, FontWeight.Bold, Brand)) }
        }
        // The phone app already knows this link.
        pill({
            scope.launch {
                answer = runCatching {
                    RemoteActivityHelper(context).startRemoteActivity(Intent(Intent.ACTION_VIEW, Uri.parse(gameLink(game.id, fen))).addCategory(Intent.CATEGORY_BROWSABLE)).await()
                }.fold({ "Look at your phone." }, { "Your phone was not reached." })
            }
        }) { Text("Open on phone", style = inter(14.sp, FontWeight.Bold, Brand)) }
        item { Text(answer ?: if (fen == null) "At the newest move" else "At this move", Modifier.padding(horizontal = 20.dp), style = inter(12.sp, color = Quiet), textAlign = TextAlign.Center) }
    }
}

private fun ScalingLazyListScope.pill(tap: () -> Unit, content: @Composable () -> Unit) = item {
    Box(Modifier.fillMaxWidth().height(48.dp).clip(RoundedCornerShape(24.dp)).background(Color.White.copy(alpha = 0.13f)).clickable(onClick = tap), Alignment.Center) { content() }
}

/** How one player's event is going. */
@Composable
private fun PlayerPage(model: WatchModel, player: Page.Player) {
    var games by remember { mutableStateOf(emptyList<GameRow>()) }
    LaunchedEffect(player) {
        if (model.events[player.tour] == null) model.loadEvent(player.tour)
        games = model.games(player.fide, player.tour)
    }
    val event = model.events[player.tour]
    val table = remember(event) { table(event?.standings.orEmpty()) }
    val index = table.indexOfFirst { it.fideId == player.fide }
    val k = glass()
    ScalingLazyColumn(
        Modifier.fillMaxSize(), rememberScalingLazyListState(initialCenterItemIndex = 0), autoCentering = null,
        contentPadding = PaddingValues(start = 14.dp, end = 14.dp, top = 25.dp, bottom = 20.dp * k), verticalArrangement = Arrangement.spacedBy(2.dp),
        scalingParams = ScalingLazyColumnDefaults.scalingParams(edgeScale = 1f, edgeAlpha = 1f),
    ) {
        item { PlayerPhoto(model, player.fide, player.name, 60.dp * k) }
        item {
            Row(Modifier.padding(horizontal = 14.dp), Arrangement.spacedBy(5.dp), Alignment.CenterVertically) {
                Flag(player.federation, 11.dp)
                FadingText(surname(player.name), inter(17.sp * k, FontWeight.Bold))
            }
        }
        if (event != null) item { FadingText(event.name, inter(12.sp * k, color = Quiet), Modifier.padding(horizontal = 8.dp)) }
        table.getOrNull(index)?.let { row ->
            if (row.score != null) item { Text(scoreText(row.score!!) + row.played?.let { " / $it" }.orEmpty(), style = inter(25.sp * k, FontWeight.Bold)) }
        }
        if (games.isNotEmpty()) item { Results(games, player.fide, k) }
        if (index >= 0) item { Text(placeText(index, table), style = inter(12.sp * k, color = Quiet)) }
    }
}

/** One mark a round, first round first; a game in play is a blue dot. */
@Composable
private fun Results(games: List<GameRow>, fide: Int, k: Float) {
    fun score(game: GameRow) = game.score(if (game.player(Side.WHITE)?.fideId?.toInt() == fide) Side.WHITE else Side.BLACK)
    val spoken = "Results: " + games.mapNotNull(::score).joinToString { if (it == "1") "win" else if (it == "0") "loss" else "draw" }
    Column(Modifier.clearAndSetSemantics { contentDescription = spoken }, horizontalAlignment = Alignment.CenterHorizontally) {
        for (row in games.chunked(10)) Row {
            for (game in row) Box(Modifier.size(16.dp * k, 18.dp * k), Alignment.Center) {
                val score = score(game)
                if (score == null) Box(Modifier.size(6.dp).clip(CircleShape).background(if (game.isPlaying) Brand else Color.White.copy(alpha = 0.25f)))
                else Text(score, style = inter(13.sp * k, FontWeight.Bold, when (score) { "1" -> Color(0xFF45C86E); "0" -> Color(0xFFF5453A); else -> Color.White.copy(alpha = 0.7f) }))
            }
        }
    }
}

private fun placeText(index: Int, table: List<Standing>): String {
    val ordinal = MessageFormat("{0,ordinal}", Locale.ENGLISH).format(arrayOf(place(index, table)))
    return if (table.any { it.rank == null } && table.count { it.score == table[index].score } > 1) "Shared $ordinal" else ordinal
}

/** An event's table, opened where the reader's player stands. */
@Composable
private fun TablePage(model: WatchModel, tour: String, open: (Page) -> Unit) {
    LaunchedEffect(tour) { model.loadEvent(tour) }
    val event = model.events[tour]
    val table = remember(event) { table(event?.standings.orEmpty()) }
    if (table.isEmpty()) return Box(Modifier.fillMaxSize(), Alignment.Center) { CircularProgressIndicator() }
    val own = remember(tour) { table.indexOfFirst { it.fideId in model.followed } }
    val k = glass()
    // The title is the first line; the leader stands just above the middle.
    val first = minOf(2, table.size)
    ScalingLazyColumn(
        Modifier.fillMaxSize(), rememberScalingLazyListState(initialCenterItemIndex = maxOf(own + 1, first)), autoCentering = AutoCenteringParams(first),
        contentPadding = PaddingValues(horizontal = 19.dp * k), verticalArrangement = Arrangement.spacedBy(3.dp),
        // Rows shrink with the curve of the glass, so no score is cut off.
        scalingParams = ScalingLazyColumnDefaults.scalingParams(edgeScale = 0.5f, edgeAlpha = 0.5f, minTransitionArea = 0.5f, maxTransitionArea = 0.5f, scaleInterpolator = LinearEasing),
    ) {
        item { Text("Standings", style = inter(13.sp, FontWeight.Bold)) }
        itemsIndexed(table) { index, player ->
            val mine = player.fideId in model.followed
            Row(
                Modifier.fillMaxWidth().height(34.dp * k).clickable(player.fideId != null) { open(Page.Player(player.name, player.fideId!!, player.fed, tour)) },
                Arrangement.spacedBy(6.dp), Alignment.CenterVertically,
            ) {
                Text("${place(index, table)}", Modifier.widthIn(min = 12.dp), style = inter(12.sp * k, color = Quiet), textAlign = TextAlign.End, maxLines = 1)
                // Faces for a closed field; an open with hundreds would only load pictures.
                if (table.size <= 16) PlayerPhoto(model, player.fideId, player.name, 27.dp * k)
                Flag(player.fed)
                FadingText(surname(player.name), inter(14.sp * k, if (mine) FontWeight.Bold else FontWeight.Medium, Color.White.copy(alpha = if (mine) 1f else 0.7f)), Modifier.weight(1f))
                Text(player.score?.let(::scoreText).orEmpty(), style = inter(15.sp * k, FontWeight.Bold), maxLines = 1)
            }
        }
    }
}
