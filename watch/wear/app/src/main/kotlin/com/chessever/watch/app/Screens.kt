package com.chessever.watch.app

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.LinearEasing
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.rotary.onRotaryScrollEvent
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.guava.await
import androidx.wear.compose.foundation.BasicSwipeToDismissBox
import androidx.wear.compose.foundation.CurvedDirection
import androidx.wear.compose.foundation.CurvedLayout
import androidx.wear.compose.foundation.CurvedTextStyle
import androidx.wear.compose.foundation.lazy.AutoCenteringParams
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.ScalingLazyColumnDefaults
import androidx.wear.compose.foundation.lazy.items
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import androidx.wear.compose.foundation.pager.HorizontalPager
import androidx.wear.compose.foundation.pager.rememberPagerState
import androidx.wear.compose.foundation.requestFocusOnHierarchyActive
import androidx.wear.compose.foundation.rotary.RotaryScrollableDefaults
import androidx.wear.compose.material3.CircularProgressIndicator
import androidx.wear.compose.material3.Text
import androidx.wear.compose.material3.curvedText
import androidx.wear.remote.interactions.RemoteActivityHelper
import com.chessever.watch.GameRow
import com.chessever.watch.Replay
import com.chessever.watch.Side
import com.chessever.watch.countdown
import com.chessever.watch.gameLink
import com.chessever.watch.sideOf
import com.chessever.watch.surname
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.TextStyle as DateStyle
import java.util.Locale
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private const val EMPTY = "8/8/8/8/8/8/8/8 w - - 0 1"

@Composable
fun ChessEverWatch(model: WatchModel, open: Int? = null, game: String? = null) {
    val live by model.state.collectAsState()
    // The most important game starts in the middle, with one above and one below it.
    val state = live.copy(games = if (live.games.size > 2) listOf(live.games[1], live.games[0]) + live.games.drop(2) else live.games)
    var shown by remember { mutableStateOf(game) }
    LaunchedEffect(state.games.isEmpty()) { if (open != null && shown == null) shown = live.games.getOrNull(open)?.id }
    CompositionLocalProvider(LocalOffline provides state.isOffline) {
        val current = shown
        if (current == null || state.games.none { it.id == current }) {
            if (state.games.isEmpty()) QuietDay(model, state.hasLoaded, state.isOffline) else Home(model, state.games, state.isOffline) { shown = it }
        } else {
            BackHandler { shown = null }
            BasicSwipeToDismissBox(onDismissed = { shown = null }, modifier = Modifier.fillMaxSize().background(Color.Black)) { behind ->
                if (behind) Home(model, state.games, state.isOffline) {} else GamePager(model, state.games, current)
            }
        }
    }
}

/** Every live game at a glance, the middle one largest, as the glass is widest there. */
@Composable
private fun Home(model: WatchModel, games: List<GameRow>, offline: Boolean, open: (String) -> Unit) {
    val list = rememberScalingLazyListState(initialCenterItemIndex = if (games.size > 2) 1 else 0)
    Box(Modifier.fillMaxSize().background(Color.Black)) {
        ScalingLazyColumn(
            Modifier.fillMaxSize(), list,
            contentPadding = PaddingValues(horizontal = 12.dp), verticalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterVertically),
            // One game always sits in the middle; its neighbours shrink until they fit the curve of the glass.
            scalingParams = ScalingLazyColumnDefaults.scalingParams(
                edgeScale = if (games.size > 2) 0.36f else 0.75f, edgeAlpha = 0.5f, minTransitionArea = 0.6f, maxTransitionArea = 0.6f, scaleInterpolator = LinearEasing,
            ),
            // One or two games stand in the middle together, with nothing empty above them.
            autoCentering = if (games.size > 2) AutoCenteringParams(itemIndex = 0) else null,
            flingBehavior = ScalingLazyColumnDefaults.snapFlingBehavior(list),
            rotaryScrollableBehavior = RotaryScrollableDefaults.snapBehavior(list),
        ) {
            items(games, key = { it.id }) { GameRowItem(model, it) { open(it.id) } }
            if (model.followed.isEmpty()) item {
                Text("Follow players on your phone to see them first", Modifier.padding(horizontal = 22.dp), style = inter(12.sp, color = Quiet), textAlign = TextAlign.Center)
            }
        }
        SystemTime(if (offline) "Offline" else null)
    }
}

/** The time where round watches show it, on black so rows pass under it. */
@Composable
private fun SystemTime(note: String?) {
    val time = now(if (LocalWristDown.current) 60 else 5).atZone(ZoneId.systemDefault())
    Box(Modifier.fillMaxWidth().padding(top = 5.dp), Alignment.TopCenter) {
        val text = android.text.format.DateFormat.getTimeFormat(LocalContext.current).format(java.util.Date.from(time.toInstant()))
        Text(listOfNotNull(note, text).joinToString("  "), Modifier.background(Color.Black, RoundedCornerShape(50)).padding(horizontal = 8.dp, vertical = 1.dp), style = inter(13.sp))
    }
}

@Composable
private fun GameRowItem(model: WatchModel, game: GameRow, open: () -> Unit) {
    val fen = game.fen ?: EMPTY
    val evaluation = model.evaluation(fen)
    LaunchedEffect(fen) { launch { model.evaluate(fen) }; model.catchUp(game) }
    // Rows shrink with the glass, so a small watch shows the same three games.
    val k = (LocalConfiguration.current.screenWidthDp / 227f).coerceAtMost(1f)
    Row(Modifier.fillMaxWidth().height(62.dp * k).clickable(onClick = open), verticalAlignment = Alignment.CenterVertically) {
        BoardView(fen, game.lastMove, Modifier.size(62.dp * k))
        EvalBar(evaluation, Modifier.padding(horizontal = 3.dp).size(3.dp, 62.dp * k))
        Column(Modifier.padding(start = 3.dp).fillMaxHeight(), Arrangement.SpaceBetween) {
            PlayerLine(model, game, Side.BLACK, k)
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                Text(model.lastMove(game).orEmpty(), style = inter(11.sp * k, color = Quiet), maxLines = 1)
                Text(if (game.isFinished) "" else evaluation?.label.orEmpty(), style = inter(11.sp * k, color = Quiet), maxLines = 1)
            }
            PlayerLine(model, game, Side.WHITE, k)
        }
    }
}

@Composable
private fun PlayerLine(model: WatchModel, game: GameRow, side: Side, k: Float) = Row(verticalAlignment = Alignment.CenterVertically) {
    PlayerName(game, side, model.followed, 13.sp * k, Modifier.weight(1f))
    PlayerClock(game, side, 12.5.sp * k, Modifier.padding(start = 4.dp))
}

/** The live games side by side: swipe for the next one. */
@Composable
private fun GamePager(model: WatchModel, games: List<GameRow>, first: String) {
    val pager = rememberPagerState(games.indexOfFirst { it.id == first }.coerceAtLeast(0)) { games.size }
    val scope = rememberCoroutineScope()
    HorizontalPager(pager, Modifier.fillMaxSize().background(Color.Black), key = { games[it].id }) { page ->
        LiveGame(model, games[page], active = page == pager.currentPage) { scope.launch { pager.animateScrollToPage((page + 1) % games.size) } }
    }
}

/** One game: live at its last move, or gone through with the crown or bezel. */
@Composable
private fun LiveGame(model: WatchModel, game: GameRow, active: Boolean, next: () -> Unit) {
    var replay by remember { mutableStateOf(Replay()) }
    var asksPhone by remember { mutableStateOf(false) }
    val history = model.histories[game.id]
    LaunchedEffect(history) { history?.let { replay = replay.update(it.positions) } }
    LaunchedEffect(game.fen, active) { if (active) model.catchUp(game) }

    val reviewing = !replay.followsGame
    val fen = (if (reviewing) replay.shown?.fen else null) ?: game.fen ?: EMPTY
    LaunchedEffect(fen, active) { if (active) model.evaluate(fen) }
    val evaluation = (if (reviewing) replay.shown?.eval else null) ?: model.evaluation(fen)
    val haptics = LocalHapticFeedback.current
    fun go(step: Int) {
        val moved = replay.go(replay.index + step)
        if (moved.index == replay.index) return
        replay = moved
        haptics.performHapticFeedback(if (moved.isTurningPoint) HapticFeedbackType.LongPress else HapticFeedbackType.SegmentTick)
    }

    // One notch of a bezel is one move; a smooth crown adds up to the same.
    val notch = android.view.ViewConfiguration.get(LocalContext.current).scaledVerticalScrollFactor
    var travel by remember { mutableFloatStateOf(0f) }

    RoundLiveLayout(
        Modifier.onRotaryScrollEvent {
            if (travel * it.verticalScrollPixels < 0) travel = 0f
            travel += it.verticalScrollPixels
            val steps = (travel / notch).toInt()
            if (steps != 0) { travel -= steps * notch; go(steps) }
            true
        }.requestFocusOnHierarchyActive().focusable(),
        rim = {
            EvalRim(evaluation, Modifier.fillMaxSize())
            if (reviewing) Canvas(Modifier.fillMaxSize()) {
                rim(-28f, 56f, 4.dp, Rail)
                rim(-28f + 48f * replay.index / replay.last.coerceAtLeast(1), 8f, 4.dp, Brand)
            }
        },
        names = { size -> RimNames(game, model.followed, size) },
        above = {
            if (reviewing) Text(replay.shown?.label.orEmpty(), style = inter(14.sp, FontWeight.Bold), maxLines = 1) else PlayerClock(game, Side.BLACK, 14.sp)
        },
        board = {
            Box(it) {
                BoardView(fen, if (reviewing) replay.shown?.uci else game.lastMove, Modifier.fillMaxSize())
                // The halves of the board step back and forward, for hands off the crown.
                Row(Modifier.fillMaxSize()) {
                    for (step in listOf(-1, 1)) Spacer(
                        Modifier.weight(1f).fillMaxHeight().combinedClickable(remember { MutableInteractionSource() }, null, onLongClick = { asksPhone = true }) { go(step) },
                    )
                }
            }
        },
        below = {
            // A tap goes back to the newest move, and from there to the next game.
            Box(Modifier.size(96.dp, 22.dp).clickable(remember { MutableInteractionSource() }, null) { if (reviewing) replay = replay.go(replay.last) else next() }, Alignment.Center) {
                if (reviewing) Text(evaluation?.label.orEmpty(), style = inter(14.sp, FontWeight.Bold, Color.White.copy(alpha = 0.7f))) else PlayerClock(game, Side.WHITE, 14.sp)
            }
        },
    )
    if (asksPhone) OpenOnPhone(game, if (reviewing) replay.shown?.fen else null) { asksPhone = false }
}

/** Both names along the rim, Black above and White below, as they sit at the board. */
@Composable
private fun RimNames(game: GameRow, followed: List<Int>, size: Dp) {
    for (side in Side.entries) {
        val style = nameStyle(game, side, followed, 12.5.sp)
        val below = side == Side.WHITE
        CurvedLayout(Modifier.size(size).padding(3.dp), anchor = if (below) 90f else 270f, angularDirection = if (below) CurvedDirection.Angular.Reversed else CurvedDirection.Angular.Normal) {
            curvedText(surname(game.player(side)?.name.orEmpty()), style = CurvedTextStyle(style), maxSweepAngle = 70f)
        }
    }
}

/**
 * The whole board inside the circle with its corners clear of the rim. Names
 * and evaluation follow the glass, clocks stand straight. Swap this to change
 * how a game looks.
 */
@Composable
private fun RoundLiveLayout(
    modifier: Modifier, rim: @Composable () -> Unit, names: @Composable (Dp) -> Unit, above: @Composable () -> Unit,
    board: @Composable (Modifier) -> Unit, below: @Composable () -> Unit,
) = BoxWithConstraints(modifier.fillMaxSize(), Alignment.Center) {
    val glass = minOf(maxWidth, maxHeight)
    val pixel = LocalDensity.current
    val side = with(pixel) { ((glass * 0.66f).toPx() / 8).toInt().times(8).toDp() }
    val gap = side / 2 + glass * 0.043f
    rim()
    names(glass)
    Box(Modifier.offset(y = -gap)) { above() }
    board(Modifier.size(side))
    Box(Modifier.offset(y = gap)) { below() }
}

/** Opens the game on the phone at the shown move, through the link the phone app already knows. */
@Composable
private fun OpenOnPhone(game: GameRow, fen: String?, close: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var answer by remember { mutableStateOf<String?>(null) }
    BackHandler(onBack = close)
    Column(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.92f)).clickable(remember { MutableInteractionSource() }, null, onClick = close).padding(horizontal = 24.dp), Arrangement.spacedBy(10.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        Text("${surname(game.player(Side.WHITE)?.name.orEmpty())} – ${surname(game.player(Side.BLACK)?.name.orEmpty())}", style = inter(14.sp, FontWeight.Bold), textAlign = TextAlign.Center)
        Box(Modifier.fillMaxWidth().height(48.dp).clip(RoundedCornerShape(24.dp)).background(Brand.copy(alpha = 0.25f)).clickable {
            scope.launch {
                answer = runCatching {
                    RemoteActivityHelper(context).startRemoteActivity(Intent(Intent.ACTION_VIEW, Uri.parse(gameLink(game.id, fen))).addCategory(Intent.CATEGORY_BROWSABLE)).await()
                }.fold({ "Look at your phone." }, { "Your phone was not reached." })
            }
        }, Alignment.Center) { Text("Open on phone", style = inter(14.sp, FontWeight.Bold, Brand)) }
        Text(answer ?: if (fen == null) "At the newest move" else "At this move", style = inter(12.sp, color = Quiet), textAlign = TextAlign.Center)
    }
}

/** No live game: when the next round starts, and one position to solve. */
@Composable
private fun QuietDay(model: WatchModel, loaded: Boolean, offline: Boolean) {
    LaunchedEffect(loaded) { if (loaded) model.loadQuietDay() }
    val round = model.nextRound
    val start = round?.start
    LaunchedEffect(start) {
        // The round has begun: look for its games.
        if (start != null) { delay(Duration.between(Instant.now(), start).toMillis().coerceAtLeast(0) + 60_000); model.listen() }
    }
    var solved by remember { mutableStateOf(false) }
    val quiet = model.quiet
    val bright = Color.White.copy(alpha = if (LocalWristDown.current) 0.7f else 1f)
    Box(Modifier.fillMaxSize().background(Color.Black), Alignment.Center) {
        if (round == null && quiet == null) {
            when {
                offline -> Message("No connection", "ChessEver tries again by itself.")
                model.quietLoaded -> Message("No live games", "Raise your wrist again later.")
                else -> CircularProgressIndicator()
            }
            return@Box
        }
        Column(Modifier.fillMaxSize().padding(top = 20.dp, bottom = 14.dp), Arrangement.spacedBy(3.dp), Alignment.CenterHorizontally) {
            if (round != null && start != null) {
                FadingText("${round.event}, ${day(start)}", inter(12.sp, color = Quiet), Modifier.padding(horizontal = 30.dp))
                val soon = Duration.between(Instant.now(), start).seconds < 3700
                Text(countdown(Duration.between(now(if (soon && !LocalWristDown.current) 1 else 60), start).seconds.toInt()), style = inter(24.sp, FontWeight.Bold, bright))
            }
            if (quiet != null) {
                val shown = if (solved) quiet.solution else quiet.position
                BoardView(shown.fen, shown.uci, Modifier.weight(1f).fillMaxWidth(), flipped = " b " in quiet.position.fen)
                Box(Modifier.width(130.dp).height(22.dp).clickable(remember { MutableInteractionSource() }, null) { solved = !solved }, Alignment.Center) {
                    Text(if (solved) quiet.solution.label else if (" w " in quiet.position.fen) "White to move" else "Black to move", style = inter(13.sp, FontWeight.Bold, bright))
                }
            }
        }
    }
}

private fun day(start: Instant): String {
    val date = start.atZone(ZoneId.systemDefault()).toLocalDate()
    return when (date) {
        LocalDate.now() -> "today"
        LocalDate.now().plusDays(1) -> "tomorrow"
        else -> date.dayOfWeek.getDisplayName(DateStyle.FULL, Locale.ENGLISH)
    }
}

@Composable
private fun Message(title: String, detail: String) = Column(Modifier.padding(horizontal = 28.dp), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
    Text(title, style = inter(16.sp, FontWeight.Bold), textAlign = TextAlign.Center)
    Text(detail, style = inter(12.sp, color = Quiet), textAlign = TextAlign.Center)
}
