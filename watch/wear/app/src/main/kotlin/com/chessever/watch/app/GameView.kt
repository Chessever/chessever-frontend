package com.chessever.watch.app

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.rotary.onRotaryScrollEvent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.GestureInclusion
import androidx.wear.compose.foundation.pager.HorizontalPager
import androidx.wear.compose.foundation.pager.PagerDefaults
import androidx.wear.compose.foundation.pager.rememberPagerState
import androidx.wear.compose.foundation.requestFocusOnHierarchyActive
import androidx.wear.compose.material3.CircularProgressIndicator
import androidx.wear.compose.material3.ScrollIndicator
import androidx.wear.compose.material3.Text
import androidx.wear.remote.interactions.RemoteActivityHelper
import com.chessever.watch.GameRow
import com.chessever.watch.Replay
import com.chessever.watch.Side
import com.chessever.watch.gameLink
import kotlin.math.abs
import kotlin.math.sqrt
import kotlinx.coroutines.delay
import kotlinx.coroutines.guava.await
import kotlinx.coroutines.launch

/** The boards side by side: swipe for the next one. From the left edge a swipe goes back. */
@Composable
fun GamePager(model: WatchModel, boards: RoundBoards, first: String, open: (Page) -> Unit) {
    val ids = boards.ids
    val scope = rememberCoroutineScope()
    // The board alone, or the whole page with arrows and clocks.
    var alone by remember { mutableStateOf(true) }
    // The game itself is kept, not its place: the order of the boards can change.
    var shown by rememberSaveable { mutableStateOf(first) }
    val onTop = LocalOnTop.current
    LaunchedEffect(shown, boards.rounds, onTop) { if (onTop) boards.look(shown) }
    WhileAwake(boards.listening) { boards.run() }
    if (shown !in ids) return Waiting(boards.hasFailed || boards.isOffline)
    // Another round or order of boards: start again at the same game, wherever it is now.
    key(ids) {
        val pager = rememberPagerState(ids.indexOf(shown)) { ids.size }
        LaunchedEffect(pager) { snapshotFlow { pager.currentPage }.collect { page -> ids.getOrNull(page)?.let { shown = it } } }
        CompositionLocalProvider(LocalOffline provides boards.isOffline) {
            // The pager itself leaves its left edge to the way back only on the first board.
            val inside = remember {
                object : GestureInclusion {
                    override fun ignoreGestureStart(offset: Offset, layoutCoordinates: LayoutCoordinates) =
                        layoutCoordinates.localToScreen(offset).x <= layoutCoordinates.findRootCoordinates().size.width * PagerDefaults.LeftEdgeZoneFraction
                }
            }
            HorizontalPager(pager, Modifier.fillMaxSize().background(Color.Black), key = { ids[it] }, gestureInclusion = inside) { page ->
                val id = ids[page]
                LaunchedEffect(id) { boards.need(id, scope) }
                val game = boards.game(id)
                if (game == null) Waiting(boards.hasFailed || boards.isOffline)
                else GameView(model, game, page == pager.currentPage && LocalOnTop.current, alone, open) { alone = it }
            }
        }
    }
}

/** For a page that has nothing yet: that it is loading, or that there is no connection. */
@Composable
private fun Waiting(offline: Boolean) = Box(Modifier.fillMaxSize().background(Color.Black), Alignment.Center) {
    if (offline) Note("No connection. ChessEver tries again by itself.") else CircularProgressIndicator(Modifier.size(32.dp))
}

/**
 * A game as the board itself. It opens on the board alone; a touch or the crown brings
 * clocks and arrows, and everything else is a finger scroll below.
 */
@Composable
private fun GameView(model: WatchModel, game: GameRow, active: Boolean, alone: Boolean, open: (Page) -> Unit, setAlone: (Boolean) -> Unit) {
    var replay by remember { mutableStateOf(Replay()) }
    var flipped by remember { mutableStateOf(false) }
    var answer by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val haptics = LocalHapticFeedback.current
    val history = model.histories[game.id]
    LaunchedEffect(history) { history?.let { replay = replay.update(it.positions) } }
    LaunchedEffect(game.fen, active) { if (active) model.catchUp(game) }

    val reviewing = !replay.followsGame
    val fen = (if (reviewing) replay.shown?.fen else null) ?: game.fen ?: EMPTY
    val known = if (reviewing) replay.shown?.eval else null
    val evaluation = known ?: model.evaluation(fen)
    // Not for every move the crown only passes by.
    LaunchedEffect(fen, active) { if (active && known == null) { if (reviewing) delay(250); model.evaluate(fen) } }
    fun go(to: Int) {
        val moved = replay.go(to)
        if (moved.index == replay.index) return
        replay = moved
        if (!moved.followsGame) setAlone(false)
        haptics.performHapticFeedback(if (moved.isTurningPoint) HapticFeedbackType.LongPress else HapticFeedbackType.SegmentTick)
    }

    // One notch of a bezel is one move; a smooth crown adds up to the same.
    val notch = android.view.ViewConfiguration.get(context).scaledVerticalScrollFactor
    var travel by remember { mutableFloatStateOf(0f) }
    val glass = glass()
    // With large text the names need the room that the larger board would take.
    val side = boardSide(glass * if (alone && LocalDensity.current.fontScale < 1.1f) 0.64f else 0.6f)
    // A change of size grows from the old one; at rest every square is on whole pixels.
    val grow = remember { Animatable(1f) }
    var before by remember { mutableStateOf(side) }
    LaunchedEffect(side) { if (before != side) { grow.snapTo(before / side); before = side; grow.animateTo(1f) } }
    val shows by animateFloatAsState(if (alone) 0f else 1f, label = "touched")
    val scroll = rememberScrollState()
    LaunchedEffect(alone) { if (alone) scroll.scrollTo(0) }
    val line = chord(glass, side / 2 + 20.dp) - 6.dp

    Box(
        Modifier.fillMaxSize().onRotaryScrollEvent {
            if (travel * it.verticalScrollPixels < 0) travel = 0f
            travel += it.verticalScrollPixels
            val steps = (travel / notch).toInt()
            if (steps != 0) { travel -= steps * notch; go(replay.index + steps) }
            true
        }.requestFocusOnHierarchyActive().focusable(active),
    ) {
        Column(Modifier.fillMaxSize().verticalScroll(scroll, enabled = !alone), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(
                Modifier.fillMaxWidth().height(glass)
                    .pointerInput(alone) { detectTapGestures { setAlone(!alone) } }
                    .then(if (alone) Modifier.pointerInput(Unit) { detectVerticalDragGestures { _, _ -> setAlone(false) } } else Modifier),
                Alignment.Center,
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    PlayerLine(game, if (flipped) Side.WHITE else Side.BLACK, Modifier.width(line), 16.dp, showsClock = !alone)
                    Row(Modifier.graphicsLayer { scaleX = grow.value; scaleY = grow.value }, Arrangement.spacedBy(4.dp)) {
                        EngineBar(evaluation, Modifier.size(5.dp, side), flipped)
                        BoardView(fen, if (reviewing) replay.shown?.uci else game.lastMove, Modifier.size(side), flipped)
                    }
                    PlayerLine(game, if (flipped) Side.BLACK else Side.WHITE, Modifier.width(line), 16.dp, showsClock = !alone)
                }
                // In the gutters beside the board, covering no square. A hold goes to the first or the newest move.
                Row(Modifier.fillMaxWidth().height(side).graphicsLayer { alpha = shows }) {
                    Arrow(Icons.backward, "Previous move", !alone, replay.index > 0, Alignment.CenterStart) { far -> go(if (far) 0 else replay.index - 1) }
                    Spacer(Modifier.weight(1f))
                    Arrow(Icons.forward, "Next move", !alone, replay.index < replay.last, Alignment.CenterEnd) { far -> go(if (far) replay.last else replay.index + 1) }
                }
            }
            Column(Modifier.padding(horizontal = glass * 0.075f).padding(bottom = glass * 0.3f), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
                val label = if (reviewing) replay.shown?.label else model.lastMove(game)
                val state = if (reviewing) null else if (game.isFinished) game.status?.replace("1/2", "½") else "Live"
                Text(listOfNotNull(label, state).filter { it.isNotEmpty() }.joinToString(" · "), Modifier.padding(bottom = 2.dp), style = type(12, FontWeight.SemiBold))
                for (color in if (flipped) listOf(Side.WHITE, Side.BLACK) else listOf(Side.BLACK, Side.WHITE)) {
                    val player = game.player(color) ?: continue
                    val fide = player.fideId?.toInt() ?: 0
                    PlayerRow(game, color, Modifier.onGlass().press(enabled = fide > 0 && game.tourId != null) { open(Page.Player(player.name.orEmpty(), fide, game.tourId.orEmpty())) })
                }
                RowLabel(if (flipped) "White at bottom" else "Black at bottom", Icons.swap, leads = false, modifier = Modifier.onGlass().press { flipped = !flipped })
                RowLabel("Open on phone", Icons.phone, leads = false, modifier = Modifier.onGlass().press {
                    // The phone app already knows this link.
                    scope.launch {
                        answer = runCatching {
                            RemoteActivityHelper(context).startRemoteActivity(Intent(Intent.ACTION_VIEW, Uri.parse(gameLink(game.id, if (reviewing) replay.shown?.fen else null))).addCategory(Intent.CATEGORY_BROWSABLE)).await()
                        }.fold({ "Look at your phone." }, { "Your phone was not reached." })
                    }
                })
                answer?.let { Note(it) }
                RowLabel("Back to boards", Icons.backward, leads = false, modifier = Modifier.onGlass().press { model.pages.removeLastOrNull() })
            }
        }
        TimeLine(veil = !alone)
        if (!alone) ScrollIndicator(scroll, Modifier.align(Alignment.CenterEnd))
    }
}

@Composable
private fun Arrow(icon: ImageVector, label: String, shown: Boolean, enabled: Boolean, side: Alignment, go: (far: Boolean) -> Unit) = Box(
    Modifier.width(touch()).fillMaxHeight().then(
        if (shown) Modifier.combinedClickable(remember { MutableInteractionSource() }, null, role = Role.Button, onLongClick = { go(true) }) { go(false) }.semantics { contentDescription = label } else Modifier,
    ).padding(horizontal = 6.dp),
    side,
) { Icon(icon, 26.dp, Ink.copy(alpha = if (enabled) 0.85f else 0.3f)) }

/** A row becomes narrower where the round glass does, as in the lists. */
private fun Modifier.onGlass() = composed {
    val glass = glass().value
    var top by remember { mutableFloatStateOf(0f) }
    onGloballyPositioned { top = it.positionInRoot().y }.graphicsLayer {
        val r = glass / 2 * density
        val far = maxOf(abs(top - r), abs(top + size.height - r)) - 10.dp.toPx()
        val scale = if (far >= r) 0.6f else (2 * sqrt(r * r - far * far) / size.width).coerceIn(0.6f, 1f)
        scaleX = scale; scaleY = scale
    }
}

/** A player with their side, flag, rating and clock. */
@Composable
private fun PlayerRow(game: GameRow, side: Side, modifier: Modifier) {
    val player = game.player(side)
    val king = Pictures.get(LocalContext.current.assets, "pieces/${if (side == Side.WHITE) "wK" else "bK"}.webp", 45)
    DetailRow(player?.name.orEmpty(), modifier, after = { Icon(Icons.forward, 16.dp) }) {
        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            if (king != null) Image(king.asImageBitmap(), null, Modifier.size(15.dp))
            Flag(player?.fed, 13.dp)
            player?.rating?.toInt()?.takeIf { it > 0 }?.let { Text("$it", style = type(12, color = Quiet)) }
            Spacer(Modifier.weight(1f))
            ScoreClock(game, side)
        }
    }
}
