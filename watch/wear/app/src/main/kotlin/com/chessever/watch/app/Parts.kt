package com.chessever.watch.app

import android.content.res.AssetManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.animation.core.animateFloatAsState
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
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import androidx.wear.compose.material3.Text
import com.chessever.watch.Evaluation
import com.chessever.watch.Side
import com.chessever.watch.Square
import com.chessever.watch.piecesIn
import java.time.Instant
import kotlinx.coroutines.delay

val LocalWristDown = staticCompositionLocalOf { false }
/** Counts the minutes for which the system wakes a dimmed screen; nothing else runs then. */
val LocalMinute = compositionLocalOf { 0 }
/** The games shown are the last known ones: no clock may claim to run. */
val LocalOffline = staticCompositionLocalOf { false }

/** Pictures decoded once, at exactly the pixels they are shown in. */
object Pictures {
    private val made = HashMap<String, Bitmap?>()

    fun get(assets: AssetManager, path: String, pixels: Int) = made.getOrPut("$path@$pixels") {
        runCatching { assets.open(path).use(BitmapFactory::decodeStream) }.getOrNull()?.let { Bitmap.createScaledBitmap(it, pixels, pixels * it.height / it.width, true) }
    }
}

/** A board at any size, with every square on whole pixels. With the wrist down it stays readable, only darker. */
@Composable
fun BoardView(fen: String, lastMove: String?, modifier: Modifier, flipped: Boolean = false) {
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
        val round = CornerRadius((side / 32f).coerceAtLeast(2f))
        clipPath(Path().apply { addRoundRect(RoundRect(Rect(Offset(left.toFloat(), top.toFloat()), Size(side.toFloat(), side.toFloat())), round)) }) {
            for (i in 0..63) Square(i).let {
                val light = (it.file + it.rank) % 2 == 1
                fill(it, if (down) Color(if (light) 0xFF3E3E42 else 0xFF232326) else Color(if (light) 0xFFBDC4B8 else 0xFF596653))
            }
            listOfNotNull(lastMove?.take(2), lastMove?.drop(2)?.take(2)).mapNotNull(Square::of).forEach {
                fill(it, Color(0xFF7F9648).copy(alpha = if (down) 0.5f else 0.4f))
            }
            for ((square, piece) in pieces) {
                val image = Pictures.get(assets, "pieces/${piece.fileName}.webp", cell)?.asImageBitmap() ?: continue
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

/** White's share grows from White's side; a notch marks an even game. Unknown is an empty track. */
@Composable
fun EngineBar(evaluation: Evaluation?, modifier: Modifier, flipped: Boolean = false) {
    val share by animateFloatAsState(evaluation?.whiteShare?.toFloat() ?: 0f, label = "evaluation")
    val dim = if (LocalWristDown.current) 0.6f else 1f
    Canvas(modifier.clip(RoundedCornerShape(3.dp)).semantics { contentDescription = "Engine " + (evaluation?.label ?: "unknown") }) {
        drawRect(Color(0xFF36402F), alpha = dim)
        if (evaluation == null) return@Canvas
        val height = size.height * share
        drawRect(Color(0xFFDCE3D7), Offset(0f, if (flipped) 0f else size.height - height), Size(size.width, height), alpha = dim)
        drawRect(Color(0xFF7D8778), Offset(0f, size.height / 2 - 0.5.dp.toPx()), Size(size.width, 1.dp.toPx()))
    }
}

/** One line that fades out at the end instead of breaking off with dots. */
@Composable
fun FadingText(text: String, style: TextStyle, modifier: Modifier = Modifier) = FadingText(AnnotatedString(text), style, modifier)

@Composable
fun FadingText(text: AnnotatedString, style: TextStyle, modifier: Modifier = Modifier) {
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

/** The time, renewed every [seconds] while this page is on top and the app in front. */
@Composable
fun now(seconds: Int): Instant {
    val state by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    val seen = LocalOnTop.current && state.isAtLeast(Lifecycle.State.STARTED)
    return produceState(Instant.now(), seconds, seen, LocalMinute.current) {
        value = Instant.now()
        while (seen) { delay(seconds * 1000L); value = Instant.now() }
    }.value
}
