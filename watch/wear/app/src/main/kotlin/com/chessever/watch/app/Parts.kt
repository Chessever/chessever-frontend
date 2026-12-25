package com.chessever.watch.app

import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.Text
import com.chessever.watch.BoardTheme
import com.chessever.watch.Evaluation
import com.chessever.watch.GameRow
import com.chessever.watch.LAST_MOVE_COLOR
import com.chessever.watch.Side
import com.chessever.watch.Square
import com.chessever.watch.calmClockText
import com.chessever.watch.clockText
import com.chessever.watch.pieceSet
import com.chessever.watch.piecesIn
import com.chessever.watch.surname
import java.time.Instant
import kotlinx.coroutines.delay

/** The board and pieces the reader chose on the phone. */
data class BoardLook(val theme: Int? = null, val pieces: Int? = null)

val LocalBoardLook = staticCompositionLocalOf { BoardLook() }
val LocalWristDown = staticCompositionLocalOf { false }
/** The games shown are the last known ones: no clock may claim to run. */
val LocalOffline = staticCompositionLocalOf { false }

/** The phone's brand blue: whose clock runs, what can be acted on. */
val Brand = Color(0xFF0FB4E5)
val Rail = Color(0xFF3A3A3C)
val Quiet = Color(0xFF8E8E93)
private fun rgb(value: Int) = Color(0xFF000000 or value.toLong())

private var family: FontFamily? = null

/** The phone's typeface. */
@Composable
fun inter(size: TextUnit, weight: FontWeight = FontWeight.Medium, color: Color = Color.White): TextStyle {
    val assets = LocalContext.current.assets
    val inter = family ?: FontFamily(
        Font("fonts/Inter-Regular.otf", assets, FontWeight.Normal), Font("fonts/Inter-Medium.otf", assets, FontWeight.Medium),
        Font("fonts/Inter-Bold.otf", assets, FontWeight.Bold),
    ).also { family = it }
    return TextStyle(color = color, fontSize = size, fontWeight = weight, fontFamily = inter, fontFeatureSettings = "tnum", letterSpacing = 0.sp)
}

/** Pictures decoded once, at exactly the pixels they are shown in. */
object Pictures {
    private val made = HashMap<String, Bitmap?>()

    fun get(assets: AssetManager, path: String, pixels: Int) = made.getOrPut("$path@$pixels") {
        runCatching { assets.open(path).use(BitmapFactory::decodeStream) }.getOrNull()?.let { Bitmap.createScaledBitmap(it, pixels, pixels * it.height / it.width, true) }
    }
}

/** A board at any size, with every square on whole pixels. With the wrist down it stays readable, only darker. */
@Composable
fun BoardView(fen: String, lastMove: String?, modifier: Modifier, flipped: Boolean = false, look: BoardLook = LocalBoardLook.current) {
    val down = LocalWristDown.current
    val assets = LocalContext.current.assets
    val pieces = remember(fen) { piecesIn(fen) }
    Canvas(modifier.semantics { contentDescription = if (" w " in fen) "Board, White to move" else "Board, Black to move" }) {
        val cell = (size.minDimension / 8).toInt()
        val side = cell * 8
        val left = ((size.width - side) / 2).toInt()
        val top = ((size.height - side) / 2).toInt()
        fun at(s: Square) = IntOffset(left + (if (flipped) 7 - s.file else s.file) * cell, top + (if (flipped) s.rank else 7 - s.rank) * cell)
        fun fill(s: Square, color: Color) = at(s).let { drawRect(color, Offset(it.x.toFloat(), it.y.toFloat()), Size(cell.toFloat(), cell.toFloat())) }
        val round = CornerRadius((side / 48f).coerceAtLeast(2f))
        clipPath(Path().apply { addRoundRect(RoundRect(Rect(Offset(left.toFloat(), top.toFloat()), Size(side.toFloat(), side.toFloat())), round)) }) {
            val theme = BoardTheme.at(look.theme)
            val picture = theme.image?.takeIf { !down }?.let { Pictures.get(assets, "boards/$it", side) }
            if (picture != null) drawImage(picture.asImageBitmap(), dstOffset = IntOffset(left, top))
            else for (i in 0..63) Square(i).let {
                val light = (it.file + it.rank) % 2 == 1
                fill(it, if (down) Color(if (light) 0xFF3E3E42 else 0xFF232326) else rgb(if (light) theme.light else theme.dark))
            }
            listOfNotNull(lastMove?.take(2), lastMove?.drop(2)?.take(2)).mapNotNull(Square::of).forEach {
                fill(it, if (down) Color(0xFF4A5366) else rgb(LAST_MOVE_COLOR))
            }
            val set = pieceSet(look.pieces)
            for ((square, piece) in pieces) {
                val image = Pictures.get(assets, "piece_sets/$set/${piece.fileName}.webp", cell)?.asImageBitmap() ?: continue
                val place = at(square)
                if (down && piece.side == Side.BLACK) {
                    // Black pieces would vanish on dark squares: a light contour around them.
                    for (step in listOf(IntOffset(1, 0), IntOffset(-1, 0), IntOffset(0, 1), IntOffset(0, -1))) {
                        drawImage(image, topLeft = Offset((place.x + step.x).toFloat(), (place.y + step.y).toFloat()), colorFilter = ColorFilter.tint(Color(0xFF8C8C90)))
                    }
                }
                drawImage(image, topLeft = Offset(place.x.toFloat(), place.y.toFloat()), alpha = if (down && piece.side == Side.WHITE) 0.7f else 1f)
            }
        }
    }
}

/** Who stands better, as a straight bar beside a small board. Unknown is an empty rail, never a guess. */
@Composable
fun EvalBar(evaluation: Evaluation?, modifier: Modifier) {
    val down = LocalWristDown.current
    Canvas(modifier.clip(RoundedCornerShape(50))) {
        drawRect(Rail.copy(alpha = if (down) 0.5f else 1f))
        evaluation?.let {
            val height = size.height * it.whiteShare.toFloat()
            drawRect(Color.White.copy(alpha = if (down) 0.55f else 1f), Offset(0f, size.height - height), Size(size.width, height))
        }
    }
}

/** The same bar along the rim of a round watch, White from below. */
@Composable
fun EvalRim(evaluation: Evaluation?, modifier: Modifier) {
    val down = LocalWristDown.current
    val share by animateFloatAsState(evaluation?.whiteShare?.toFloat() ?: 0f, label = "evaluation")
    Canvas(modifier.semantics { contentDescription = "Evaluation " + (evaluation?.label ?: "unknown") }) {
        rim(142f, 76f, 5.dp, Rail.copy(alpha = if (down) 0.5f else 1f))
        if (evaluation != null) rim(142f, 76f * share, 5.dp, Color.White.copy(alpha = if (down) 0.55f else 1f))
    }
}

/** An arc just inside the glass; angles run clockwise from three o'clock. */
fun DrawScope.rim(start: Float, sweep: Float, width: Dp, color: Color) {
    val inset = 1.5.dp.toPx() + width.toPx() / 2
    drawArc(color, start, sweep, false, Offset(inset, inset), Size(size.width - inset * 2, size.height - inset * 2), style = Stroke(width.toPx(), cap = StrokeCap.Round))
}

/** One line that fades out at the end instead of breaking off with dots. */
@Composable
fun FadingText(text: String, style: TextStyle, modifier: Modifier = Modifier) {
    var cut by remember(text) { mutableStateOf(false) }
    Text(
        text, style = style, maxLines = 1, softWrap = false, overflow = TextOverflow.Clip, onTextLayout = { cut = it.hasVisualOverflow },
        modifier = modifier.graphicsLayer { compositingStrategy = if (cut) CompositingStrategy.Offscreen else CompositingStrategy.Auto }.drawWithContent {
            drawContent()
            if (cut) drawRect(Brush.horizontalGradient(0.8f to Color.Black, 1f to Color.Transparent), blendMode = BlendMode.DstIn)
        },
    )
}

@Composable
fun Flag(federation: String?, height: Dp = 9.dp) {
    val picture = federation?.takeIf { it.isNotEmpty() }?.let { Pictures.get(LocalContext.current.assets, "flags/$it.png", 48) } ?: return
    Image(picture.asImageBitmap(), null, Modifier.size(height * 4 / 3, height).clip(RoundedCornerShape(1.5.dp)), contentScale = ContentScale.Crop,
        alpha = if (LocalWristDown.current) 0.7f else 1f, filterQuality = FilterQuality.High)
}

/** The player the reader follows, or who won, stands out. */
fun standsOut(game: GameRow, side: Side, followed: List<Int>) =
    game.score(side)?.let { it == "1" } ?: (game.player(side)?.fideId?.toInt() in followed)

@Composable
fun nameStyle(game: GameRow, side: Side, followed: List<Int>, size: TextUnit): TextStyle {
    val own = standsOut(game, side, followed)
    return inter(size, if (own) FontWeight.Bold else FontWeight.Medium, Color.White.copy(alpha = (if (own) 1f else 0.7f) * if (LocalWristDown.current) 0.8f else 1f))
}

@Composable
fun PlayerName(game: GameRow, side: Side, followed: List<Int>, size: TextUnit, modifier: Modifier = Modifier, flag: Boolean = false) {
    Row(modifier, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
        if (flag) Flag(game.player(side)?.fed)
        FadingText(surname(game.player(side)?.name.orEmpty()), nameStyle(game, side, followed, size))
    }
}

/** The time, renewed every [seconds]. */
@Composable
fun now(seconds: Int): Instant = produceState(Instant.now(), seconds) { while (true) { value = Instant.now(); delay(seconds * 1000L) } }.value

/**
 * One player's clock, or the result. Only the running one ticks, and only with
 * the wrist up; with it down whole minutes are all the screen can keep true.
 */
@Composable
fun PlayerClock(game: GameRow, side: Side, size: TextUnit, modifier: Modifier = Modifier) {
    val down = LocalWristDown.current
    val score = game.score(side)
    if (score != null) {
        Text(score, modifier, style = inter(size, FontWeight.Bold, Color.White.copy(alpha = if (score == "0") 0.7f else 1f)))
        return
    }
    val toMove = game.isPlaying && game.sideToMove == side && game.lastMoveTime != null
    val now = now(if (!toMove) 3600 else if (down) 60 else 1)
    val late = game.clockHasRunOut(side, now) || LocalOffline.current
    val seconds = (if (late) game.reportedSeconds(side) else game.remainingSeconds(side, now)) ?: return
    val runs = toMove && !late
    val color = if (down) Color(0xFFBFBFBF) else if (runs) Brand else Color.White.copy(alpha = 0.7f)
    Text(if (down) calmClockText(seconds) else clockText(seconds), modifier.semantics { contentDescription = "${if (side == Side.WHITE) "White" else "Black"}'s clock, ${calmClockText(seconds).replace("<", "under ")}" },
        style = inter(if (down) size * 0.85f else size, if (runs || down) FontWeight.Bold else FontWeight.Medium, color), maxLines = 1, softWrap = false)
}
