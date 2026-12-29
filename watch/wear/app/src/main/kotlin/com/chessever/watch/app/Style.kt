package com.chessever.watch.app

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import androidx.wear.compose.foundation.lazy.ScalingLazyColumnDefaults
import androidx.wear.compose.foundation.lazy.ScalingLazyListScope
import androidx.wear.compose.foundation.lazy.ScalingLazyListState
import androidx.wear.compose.foundation.lazy.rememberScalingLazyListState
import androidx.wear.compose.material3.ScrollIndicator
import androidx.wear.compose.material3.Text
import com.chessever.watch.GameRow
import com.chessever.watch.Side
import com.chessever.watch.calmClockText
import com.chessever.watch.clockText
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlin.math.sqrt

/**
 * The look of both watch apps: the board gives the colours. Rows are a green-black
 * lifted off the black glass toward the dark square, and quiet text carries the same
 * faint green. The watch's own typeface, numbers in even widths.
 * The twin of Look.swift and Style.swift in watch/apple.
 */
val Surface = Color(0xFF151A14)
val Pressed = Color(0xFF222A20)
val Ink = Color(0xFFF5F5F5)
val Quiet = Color(0xFFADB5A8)
val Lost = Color(0xFFF5453A)
val Drawn = Color(0xFF868C97)
/** The phone's brand blue: a won game. */
val Brand = Color(0xFF0FB4E5)

fun type(size: Number, weight: FontWeight = FontWeight.Normal, color: Color = Ink) =
    TextStyle(color = color, fontSize = size.toFloat().sp, fontWeight = weight, fontFamily = FontFamily.Default, fontFeatureSettings = "tnum", letterSpacing = 0.sp)

/** Sizes are drawn for a large watch; on a small one everything is a tenth smaller. */
@Composable
fun FitToGlass(content: @Composable () -> Unit) {
    val small = LocalConfiguration.current.screenWidthDp < 210
    val own = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides if (small) Density(own.density * 0.9f, own.fontScale) else own, content = content)
}

/** At least 48 dp for a finger and 12 sp for what matters, on small watches too. */
@Composable fun touch(): Dp = if (glass() < 220.dp) 54.dp else 48.dp
@Composable fun readable(): Float = if (glass() < 220.dp) 13.4f else 12.5f

/** The width of the glass, and of its circle this far above or below the middle. */
@Composable fun glass(): Dp = LocalWindowInfo.current.containerSize.let { with(LocalDensity.current) { minOf(it.width, it.height).toDp() } }
fun chord(glass: Dp, away: Dp): Dp = (glass.value / 2).let { r -> 2 * sqrt((r * r - away.value * away.value).coerceAtLeast(0f)) }.dp

object Icons {
    private fun icon(path: String) = ImageVector.Builder("icon", 24.dp, 24.dp, 24f, 24f).addPath(addPathNodes(path), fill = SolidColor(Color.White)).build()
    val forward = icon("M10,6L8.59,7.41 13.17,12l-4.58,4.59L10,18l6,-6z")
    val backward = icon("M15.41,7.41L14,6l-6,6 6,6 1.41,-1.41L10.83,12z")
    val down = icon("M16.59,8.59L12,13.17 7.41,8.59 6,10l6,6 6,-6z")
    val phone = icon("M17,1.01L7,1c-1.1,0 -2,0.9 -2,2v18c0,1.1 0.9,2 2,2h10c1.1,0 2,-0.9 2,-2V3c0,-1.1 -0.9,-1.99 -2,-1.99zM17,19H7V5h10v14z")
    val people = icon("M9,13.75c-2.34,0 -7,1.17 -7,3.5V19h14v-1.75c0,-2.33 -4.66,-3.5 -7,-3.5zM4.34,17c0.84,-0.58 2.87,-1.25 4.66,-1.25s3.82,0.67 4.66,1.25H4.34zM9,12c1.93,0 3.5,-1.57 3.5,-3.5S10.93,5 9,5 5.5,6.57 5.5,8.5 7.07,12 9,12zM9,7c0.83,0 1.5,0.67 1.5,1.5S9.83,10 9,10s-1.5,-0.67 -1.5,-1.5S8.17,7 9,7zM16.04,13.81c1.16,0.84 1.96,1.96 1.96,3.44V19h4v-1.75c0,-2.02 -3.5,-3.17 -5.96,-3.44zM15,12c1.93,0 3.5,-1.57 3.5,-3.5S16.93,5 15,5c-0.54,0 -1.04,0.13 -1.5,0.35 0.63,0.89 1,1.98 1,3.15s-0.37,2.26 -1,3.15c0.46,0.22 0.96,0.35 1.5,0.35z")
    val swap = icon("M16,17.01V10h-2v7.01h-3L15,21l4,-3.99h-3zM9,3L5,6.99h3V14h2V6.99h3L9,3z")
}

@Composable
fun Icon(icon: ImageVector, size: Dp, color: Color = Quiet) = Image(icon, null, Modifier.size(size), colorFilter = ColorFilter.tint(color))

/** A rounded row that answers the finger: lighter, and a little smaller. */
fun Modifier.press(fills: Boolean = true, enabled: Boolean = true, onLong: (() -> Unit)? = null, tap: () -> Unit) = composed {
    val touch = remember { MutableInteractionSource() }
    val pressed by touch.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed) 0.97f else 1f, label = "press")
    graphicsLayer { scaleX = scale; scaleY = scale }.clip(RoundedCornerShape(14.dp))
        .then(if (fills) Modifier.background(if (pressed) Pressed else Surface) else Modifier)
        .combinedClickable(touch, null, enabled, role = Role.Button, onLongClick = onLong, onClick = tap)
}

/** The time where round watches show it, with the round beside it; lists fade out under it instead of running into it. */
@Composable
fun BoxScope.TimeLine(note: String? = null, veil: Boolean = true) {
    val time = now(if (LocalWristDown.current) 60 else 5)
    val glass = glass()
    if (veil) Box(Modifier.fillMaxWidth().height(glass * 0.13f).align(Alignment.TopCenter).background(Brush.verticalGradient(0f to Color.Black, 0.72f to Color.Black, 1f to Color.Transparent)))
    val text = time.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern(if (android.text.format.DateFormat.is24HourFormat(LocalContext.current)) "HH:mm" else "h:mm"))
    Text(listOfNotNull(note, text).joinToString(" · "), Modifier.align(Alignment.TopCenter).padding(top = glass * 0.018f), style = type(13, FontWeight.Medium), maxLines = 1)
}

/** Rows on round glass: they shrink toward the rim, so nothing is cut off by the curve. */
@Composable
fun RoundList(
    state: ScalingLazyListState = rememberScalingLazyListState(initialCenterItemIndex = 0), top: Dp = glass() * 0.15f, content: ScalingLazyListScope.() -> Unit,
) = Box(Modifier.fillMaxSize().background(Color.Black)) {
    val glass = glass()
    ScalingLazyColumn(
        Modifier.fillMaxSize(), state, autoCentering = null,
        contentPadding = PaddingValues(start = glass * 0.052f, end = glass * 0.052f, top = top, bottom = glass * 0.27f), verticalArrangement = Arrangement.spacedBy(6.dp),
        scalingParams = ScalingLazyColumnDefaults.scalingParams(edgeScale = 0.55f, minTransitionArea = 0.45f, maxTransitionArea = 0.7f), content = content,
    )
    TimeLine()
    if (state.canScrollForward || state.canScrollBackward) ScrollIndicator(state, Modifier.align(Alignment.CenterEnd))
}

fun ScalingLazyListScope.title(text: String) = item {
    Text(text, Modifier.fillMaxWidth().padding(horizontal = 14.dp).padding(bottom = 4.dp).semantics { heading() }, style = type(20, FontWeight.Bold), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
}

@Composable
fun Note(text: String) = Text(text, Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 6.dp), style = type(readable(), color = Quiet), textAlign = androidx.compose.ui.text.style.TextAlign.Center)

/** What a row says: an icon, one line, and an arrow when it leads somewhere. */
@Composable
fun RowLabel(text: String, icon: ImageVector? = null, leads: Boolean = true, modifier: Modifier = Modifier) =
    Row(modifier.fillMaxWidth().heightIn(min = touch()).padding(horizontal = 14.dp, vertical = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        if (icon != null) Icon(icon, 20.dp)
        Text(text, Modifier.weight(1f), style = type(15, FontWeight.Medium), maxLines = 2)
        if (leads) Icon(Icons.forward, 16.dp)
    }

/** A row with a second, quiet line and room for something before and after it. */
@Composable
fun DetailRow(title: String, modifier: Modifier = Modifier, before: @Composable () -> Unit = {}, after: @Composable () -> Unit = {}, detail: @Composable () -> Unit) =
    Row(modifier.fillMaxWidth().heightIn(min = touch()).padding(horizontal = 14.dp, vertical = 9.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        before()
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Text(title, style = type(15, FontWeight.Medium), maxLines = 2)
            detail()
        }
        after()
    }

/**
 * Flag, title, name and clock, as the old scoresheet line: the whole name when it
 * fits, else the first name's letter.
 */
@Composable
fun PlayerLine(game: GameRow, side: Side, modifier: Modifier, flagWidth: Dp = 19.dp, showsClock: Boolean = true) {
    val down = LocalWristDown.current
    val player = game.player(side)
    val score = game.score(side)
    val full = player?.name ?: if (side == Side.WHITE) "White" else "Black"
    val inMiddle = score == null && !showsClock
    Row(modifier.heightIn(min = 17.dp), Arrangement.spacedBy(5.dp, if (inMiddle) Alignment.CenterHorizontally else Alignment.Start), Alignment.CenterVertically) {
        Flag(player?.fed, flagWidth * 2 / 3)
        val style = type(readable(), color = if (score == "0" || down) Quiet else Ink)
        BoxWithConstraints(Modifier.weight(1f, fill = !inMiddle)) {
            val measure = rememberTextMeasurer()
            val room = constraints.maxWidth
            val shown = remember(full, player?.title, room, style) {
                val parts = full.split(",", limit = 2).map { it.trim() }
                fun line(name: String) = titled(player?.title.orEmpty(), name)
                listOf(line(full), line(if (parts.size == 2) "${parts[0]}, ${parts[1].take(1)}." else full), line(parts[0]), AnnotatedString(parts[0]))
                    .let { all -> all.firstOrNull { measure.measure(it, style, softWrap = false).size.width <= room } ?: all.last() }
            }
            FadingText(shown, style, Modifier.semantics { contentDescription = full })
        }
        if (score != null) Text(score, style = type(15, FontWeight.ExtraBold, resultColor(score))) else if (showsClock) ScoreClock(game, side)
    }
}

private fun titled(title: String, name: String) = buildAnnotatedString {
    if (title.isNotEmpty()) withStyle(SpanStyle(color = Quiet, fontWeight = FontWeight.SemiBold)) { append("$title ") }
    append(name)
}

fun resultColor(score: String) = when (score) { "1" -> Brand; "0" -> Lost; else -> Drawn }

/** Bold for the side to move. Only that one ticks, and only with the wrist up. */
@Composable
fun ScoreClock(game: GameRow, side: Side) {
    val down = LocalWristDown.current
    val toMove = game.isPlaying && game.sideToMove == side
    val now = now(if (!toMove) 3600 else if (down) 60 else 1)
    val late = game.clockHasRunOut(side, now) || LocalOffline.current
    val seconds = (if (late) game.reportedSeconds(side) else game.remainingSeconds(side, now)) ?: return
    Text(
        if (down) calmClockText(seconds) else clockText(seconds), Modifier.semantics { contentDescription = "${if (side == Side.WHITE) "White" else "Black"}'s clock, ${calmClockText(seconds).replace("<", "under ")}" },
        style = type(readable(), if (toMove) FontWeight.SemiBold else FontWeight.Normal, if (toMove) Ink else Quiet), maxLines = 1, softWrap = false,
    )
}
