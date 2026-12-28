package com.chessever.watch.app

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import androidx.wear.compose.foundation.BasicSwipeToDismissBox
import androidx.wear.compose.foundation.hierarchicalFocusGroup
import androidx.wear.compose.foundation.lazy.items
import androidx.wear.compose.material3.CircularProgressIndicator
import androidx.wear.compose.material3.Text
import com.chessever.watch.Feed
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Date
import java.util.Locale
import kotlinx.serialization.Serializable

/** Pages over the list of tournaments; a swipe or the back button takes the top one away. */
@Serializable
sealed interface Page {
    @Serializable data class Tournament(val tournament: Feed.Tournament) : Page
    /** One of a tournament's boards, or a single game. */
    @Serializable data class Game(val id: String, val tournament: Feed.Tournament? = null) : Page
    @Serializable data class Sections(val sections: List<Pair<String, String>>) : Page
    @Serializable data class Table(val tour: String) : Page
    @Serializable data class Player(val name: String, val fide: Int, val tour: String) : Page
}

/** Only the page on top listens, reads and takes the crown. */
val LocalOnTop = staticCompositionLocalOf { true }

@Composable
fun ChessEverWatch(model: WatchModel) {
    val pages = model.pages
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        CompositionLocalProvider(LocalOnTop provides pages.isEmpty()) { Box(Modifier.hierarchicalFocusGroup(pages.isEmpty())) { Home(model) } }
        for ((i, page) in pages.withIndex()) key(i, page) {
            val onTop = i == pages.lastIndex
            val leave = { if (model.pages.lastIndex == i) model.pages.removeAt(i) }
            BackHandler(onTop) { leave() }
            // It comes in from the side it leaves to.
            val away = remember { Animatable(1f) }
            LaunchedEffect(Unit) { away.animateTo(0f) }
            CompositionLocalProvider(LocalOnTop provides onTop) {
                BasicSwipeToDismissBox(
                    onDismissed = { leave() }, userSwipeEnabled = onTop,
                    modifier = Modifier.fillMaxSize().graphicsLayer { translationX = away.value * size.width * 0.4f; alpha = 1f - away.value * 0.7f }.hierarchicalFocusGroup(onTop),
                ) { behind -> if (!behind) PageView(model, page) { model.pages += it } }
            }
        }
    }
}

@Composable
private fun PageView(model: WatchModel, page: Page, open: (Page) -> Unit) = when (page) {
    is Page.Tournament -> TournamentPage(model, model.boards(page.tournament), open)
    is Page.Game -> GamePager(model, remember { page.tournament?.let(model::boards) ?: model.boards(page.id) }, page.id, open)
    is Page.Sections -> SectionsPage(page.sections, open)
    is Page.Table -> TablePage(model, page.tour, open)
    is Page.Player -> PlayerPage(model, page, open)
}

/** Runs only while someone looks at this page: the wrist is up and the page in front. Starts again when [subject] changes. */
@Composable
fun WhileAwake(subject: Any? = null, work: suspend () -> Unit) {
    val state by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    val awake = state.isAtLeast(Lifecycle.State.STARTED) && !LocalWristDown.current && LocalOnTop.current
    LaunchedEffect(awake, subject) { if (awake) work() }
}

/** The tournaments being played, in the phone feed's order. */
@Composable
private fun Home(model: WatchModel) {
    val shown = model.tournaments
    WhileAwake(model) { model.followTournaments() }
    RoundList {
        title("Current")
        items(shown, key = { it.id }) { t -> TournamentCard(model, t, Modifier.press(fills = false) { model.pages += Page.Tournament(t) }) }
        if (shown.isEmpty()) item {
            if (model.tournamentsFailed) Note("No connection. ChessEver tries again by itself.")
            else if (model.tournamentsLoaded) Note("No current events.")
            else CircularProgressIndicator(Modifier.size(32.dp))
        }
    }
}

/**
 * A tournament as its own photo with the name on it. Without a photo the card is the
 * green-black surface, so nothing waits for the network to be readable. The heading
 * inside a tournament is the same card, lower.
 */
@Composable
fun TournamentCard(model: WatchModel, tournament: Feed.Tournament, modifier: Modifier = Modifier, isHeading: Boolean = false) {
    LaunchedEffect(tournament.id) { model.loadArtwork(tournament.id) }
    val photo = model.artwork[tournament.id]
    val dim = if (LocalWristDown.current) 0.4f else 1f
    Box(modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(Surface).heightIn(min = if (isHeading) 60.dp else 88.dp), Alignment.BottomStart) {
        if (photo != null) Image(photo.asImageBitmap(), null, Modifier.matchParentSize(), contentScale = ContentScale.Crop, alpha = dim)
        // Darkest behind the text, clear at the top.
        Box(Modifier.matchParentSize().background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.08f), 0.32f to Color.Black.copy(alpha = 0.55f), 0.6f to Color.Black.copy(alpha = 0.78f), 1f to Color.Black.copy(alpha = 0.94f))))
        Column(Modifier.fillMaxWidth().padding(start = if (isHeading) 20.dp else 14.dp, end = if (isHeading) 20.dp else 14.dp, top = if (isHeading) 12.dp else 26.dp, bottom = 9.dp), Arrangement.spacedBy(2.dp), if (isHeading) Alignment.CenterHorizontally else Alignment.Start) {
            // High up on round glass there is room only in the middle.
            Text(tournament.name, textAlign = if (isHeading) TextAlign.Center else TextAlign.Start, style = type(15, if (isHeading) FontWeight.Bold else FontWeight.SemiBold).copy(shadow = Shadow(Color.Black.copy(alpha = 0.7f), blurRadius = 4f)), maxLines = if (isHeading) 3 else 2)
            val next = if (isHeading) null else tournament.nextRound?.let { nextRoundText(it) }
            if (next != null) Text(next, style = type(12, color = Color(0xFFDCE3D7)), maxLines = 1) else TimeControl(tournament.timeControl)
        }
    }
}

/** The phone's own mark for the time control: owl, rabbit or bolt. */
@Composable
private fun TimeControl(name: String?) {
    if (name.isNullOrEmpty()) return
    val shown = if (name.lowercase() == "standard") "Classical" else name.replaceFirstChar(Char::uppercase)
    val assets = LocalContext.current.assets
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        listOf("classical", "rapid", "blitz", "bullet").firstOrNull { it in shown.lowercase() }?.let { Pictures.get(assets, "time/$it.png", 40) }
            ?.let { Image(it.asImageBitmap(), null, Modifier.size(13.dp)) }
        Text(shown, style = type(12, color = Color(0xFFDCE3D7)))
    }
}

/** "Next round 14:00", "Next round tomorrow 14:00", "Next round Fri 16:15"; null once it has begun. */
@Composable
fun nextRoundText(start: Instant, says: String = "Next round"): String? {
    if (start <= Instant.now()) return null
    val time = android.text.format.DateFormat.getTimeFormat(LocalContext.current).format(Date.from(start))
    val date = start.atZone(ZoneId.systemDefault()).toLocalDate()
    return when (ChronoUnit.DAYS.between(LocalDate.now(), date)) {
        0L -> "$says $time"
        1L -> "$says tomorrow $time"
        in 2L..6L -> "$says ${date.format(DateTimeFormatter.ofPattern("EEE", Locale.ENGLISH))} $time"
        else -> "$says ${date.format(DateTimeFormatter.ofPattern("MMM d", Locale.ENGLISH))}"
    }
}
