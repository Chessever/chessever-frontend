package com.chessever.watch.app

import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.util.Log
import androidx.core.content.edit
import androidx.wear.protolayout.ActionBuilders
import androidx.wear.protolayout.DimensionBuilders.expand
import androidx.wear.protolayout.LayoutElementBuilders
import androidx.wear.protolayout.ModifiersBuilders
import androidx.wear.protolayout.ResourceBuilders
import androidx.wear.protolayout.TimelineBuilders
import androidx.wear.tiles.RequestBuilders
import androidx.wear.tiles.TileBuilders
import androidx.wear.tiles.TileService
import androidx.wear.watchface.complications.data.ComplicationData
import androidx.wear.watchface.complications.data.ComplicationText
import androidx.wear.watchface.complications.data.ComplicationType
import androidx.wear.watchface.complications.data.LongTextComplicationData
import androidx.wear.watchface.complications.data.MonochromaticImage
import androidx.wear.watchface.complications.data.PlainComplicationText
import androidx.wear.watchface.complications.data.RangedValueComplicationData
import androidx.wear.watchface.complications.data.ShortTextComplicationData
import androidx.wear.watchface.complications.data.CountDownTimeReference
import androidx.wear.watchface.complications.data.TimeDifferenceComplicationText
import androidx.wear.watchface.complications.data.TimeDifferenceStyle
import androidx.wear.watchface.complications.datasource.ComplicationDataSourceUpdateRequester
import androidx.wear.watchface.complications.datasource.ComplicationRequest
import androidx.wear.watchface.complications.datasource.SuspendingComplicationDataSourceService
import com.chessever.watch.Account
import com.chessever.watch.FaceState
import com.chessever.watch.Feed
import com.chessever.watch.GameRow
import com.chessever.watch.Side
import com.chessever.watch.slotName
import com.chessever.watch.surname
import com.google.common.util.concurrent.ListenableFuture
import java.io.ByteArrayOutputStream
import java.time.Instant
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.guava.future
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json

/** What app, tile and watch face share. */
class FaceStore(private val context: Context) {
    private val prefs = context.getSharedPreferences("face", Context.MODE_PRIVATE)
    private val testFeed get() = prefs.getString("feed", null)?.takeIf { BuildConfig.DEBUG }

    /** The phone's last snapshot, for the next start and for days without the phone. */
    val account get() = prefs.getString("account", null)?.let(Account::decode)

    /** The key comes with the snapshot or, before the first one, from the build. */
    val feed get() = Feed(testFeed ?: Feed.PRODUCTION, if (testFeed != null) "stub" else account?.publicApiKey?.ifEmpty { null } ?: BuildConfig.SUPABASE_ANON_KEY, ::send)
    val followed get() = prefs.getString("follow", null)?.takeIf { testFeed != null }?.split(",")?.mapNotNull { it.toIntOrNull() } ?: account?.followed.orEmpty()
    val events get() = account?.eventIds.orEmpty()

    /** Snapshots may arrive twice or late; only a newer one counts. */
    fun take(new: Account) {
        if (new.revision <= (account?.revision ?: 0)) return
        prefs.edit { putString("account", Json.encodeToString(Account.serializer(), new)) }
        askAgain()
    }

    /** Tile and watch face often ask at the same moment: one read answers both. */
    companion object { private val loading = Mutex() }

    fun onAccount(changed: () -> Unit): () -> Unit {
        val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, key -> if (key == "account") changed() }
        prefs.registerOnSharedPreferenceChangeListener(listener)
        return { prefs.unregisterOnSharedPreferenceChangeListener(listener) }
    }
    var lastGame: String?
        get() = prefs.getString("game", null)
        set(value) = prefs.edit { putString("game", value) }

    fun test(feed: String?, follow: String?) = prefs.edit { putString("feed", feed); putString("follow", follow) }

    /** The last answer until something can have changed; an old one when the network is away. */
    suspend fun state(): FaceState? = loading.withLock {
        val kept = prefs.getString("state", null)?.let { runCatching { Json.decodeFromString<FaceState>(it) }.getOrNull() }
        if (kept != null && !prefs.getBoolean("due", false) && Instant.now().epochSecond < kept.refresh) return kept
        val new = try { FaceState.load(feed, followed, events, lastGame) } catch (e: CancellationException) { throw e } catch (e: Exception) {
            if (BuildConfig.DEBUG) Log.w("ChessEverFace", "no answer", e)
            return kept
        }
        prefs.edit { putString("state", Json.encodeToString(FaceState.serializer(), new)); putBoolean("due", false) }
        new.game?.let { lastGame = it.id }
        return new
    }

    fun askAgain() {
        prefs.edit { putBoolean("due", true) }
        TileService.getUpdater(context).requestUpdate(FaceTile::class.java)
        ComplicationDataSourceUpdateRequester.create(context, ComponentName(context, FaceComplication::class.java)).requestUpdateAll()
    }
}

/** The card with both players, drawn with the phone's font: tiles cannot load one of their own. */
class FaceArt(private val context: Context, private val glass: Int) {
    private val unit = glass / 227f
    private fun font(bold: Boolean) = Typeface.createFromAsset(context.assets, if (bold) "fonts/Inter-Bold.otf" else "fonts/Inter-Medium.otf")
    private fun paint(size: Float, bold: Boolean, alpha: Float = 1f, color: Int = -1) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = font(bold); textSize = size * unit; this.color = color; this.alpha = (alpha * 255).toInt(); fontFeatureSettings = "tnum"
    }

    fun draw(state: FaceState?, followed: List<Int>, now: Instant): Bitmap = Bitmap.createBitmap(glass, glass, Bitmap.Config.ARGB_8888).also { bitmap ->
        val canvas = Canvas(bitmap)
        val middle = glass / 2f
        BitmapFactory.decodeResource(context.resources, R.mipmap.ic_launcher_foreground)?.let {
            val half = 20 * unit
            canvas.drawBitmap(it, null, RectF(middle - half, 30 * unit - half, middle + half, 30 * unit + half), Paint(Paint.FILTER_BITMAP_FLAG))
        }
        val game = state?.game
        val round = state?.round
        when {
            state == null -> centered(canvas, "No connection yet", 118f, paint(15f, true))
            game != null -> game(canvas, state, game, state.top(followed), now)
            round != null -> {
                centered(canvas, round.event, 96f, paint(17f, true))
                centered(canvas, "${round.name} starts in", 118f, paint(13f, false, color = 0xFF8E8E93.toInt()))
                centered(canvas, state.countdownText(now).orEmpty(), 154f, paint(30f, true, color = 0xFF0FB4E5.toInt()))
            }
            else -> {
                centered(canvas, "ChessEver", 108f, paint(18f, true))
                centered(canvas, "Follow players on your phone", 130f, paint(12.5f, false, color = 0xFF8E8E93.toInt()))
            }
        }
    }

    private fun centered(canvas: Canvas, text: String, y: Float, paint: Paint) {
        paint.textAlign = Paint.Align.CENTER
        canvas.drawText(text, glass / 2f, y * unit, paint)
    }

    private fun game(canvas: Canvas, state: FaceState, game: GameRow, top: Side, now: Instant) {
        val left = 24 * unit
        val right = glass - left
        val stale = FaceState.isStale(game, now)
        line(canvas, game, top, 92f, left, right, true, stale)
        line(canvas, game, top.opposite, 150f, left, right, false, stale)
        // White's share is white and the number is White's, as on the phone's board.
        val label = if (game.isPlaying) state.evaluation?.label.orEmpty() else ""
        val number = paint(16f, true, if (stale) 0.55f else 1f)
        val end = if (label.isEmpty()) right else right - number.measureText(label) - 8 * unit
        val bar = RectF(left, 113 * unit, end, 120 * unit)
        val radius = bar.height() / 2
        canvas.drawRoundRect(bar, radius, radius, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = 0xFF3A3A3C.toInt() })
        val share = when (game.score(Side.WHITE)) { "1" -> 1.0; "0" -> 0.0; "½" -> 0.5; else -> state.evaluation?.whiteShare ?: 0.0 }
        canvas.save()
        canvas.clipRect(bar.left, bar.top, bar.left + bar.width() * share.toFloat(), bar.bottom)
        canvas.drawRoundRect(bar, radius, radius, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = -1; alpha = if (stale) 140 else 255 })
        canvas.restore()
        canvas.drawText(label, right - number.measureText(label), 122.5f * unit, number)
        val how = if (game.isPlaying) "Tap to watch" else "Final"
        centered(canvas, how, 188f, paint(12.5f, false, color = 0xFF8E8E93.toInt()))
    }

    private fun line(canvas: Canvas, game: GameRow, side: Side, y: Float, left: Float, right: Float, own: Boolean, stale: Boolean) {
        val score = game.score(side)
        val strong = score?.let { it == "1" } ?: own
        val time = score ?: FaceState.clock(game, side).orEmpty()
        val timing = paint(16f, strong, if (stale) 0.45f else if (strong) 1f else 0.7f)
        val end = right - timing.measureText(time)
        canvas.drawText(time, end, y * unit, timing)
        val box = RectF(left, (y - 10.5f) * unit, left + 9 * unit, (y - 1.5f) * unit)
        val mark = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = if (side == Side.WHITE) -1 else 0xFF000000.toInt() }
        canvas.drawRoundRect(box, 2 * unit, 2 * unit, mark)
        canvas.drawRoundRect(box, 2 * unit, 2 * unit, Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = unit; color = -1; alpha = 140 })
        var x = box.right + 6 * unit
        val naming = paint(17f, strong, if (strong) 1f else 0.7f)
        val name = surname(game.player(side)?.name.orEmpty())
        // The flag gives way before the name loses a letter.
        val flag = runCatching { context.assets.open("flags/${game.player(side)?.fed}.png").use(BitmapFactory::decodeStream) }.getOrNull()
        if (flag != null && x + 21 * unit + naming.measureText(name) < end - 6 * unit) {
            canvas.drawBitmap(flag, Rect(0, 0, flag.width, flag.height), RectF(x, (y - 11.5f) * unit, x + 15 * unit, (y - 0.3f) * unit), Paint(Paint.FILTER_BITMAP_FLAG))
            x += 21 * unit
        }
        val room = end - 6 * unit - x
        if (naming.measureText(name) > room) naming.shader = LinearGradient(x + room * 0.8f, 0f, x + room, 0f, naming.color, 0, Shader.TileMode.CLAMP)
        canvas.drawText(name, x, y * unit, naming)
    }
}

private fun describe(state: FaceState, followed: List<Int>, now: Instant): String {
    val game = state.game ?: return state.round?.let { "${it.event}, ${it.name} in ${state.countdownText(now)}" } ?: "ChessEver"
    val top = state.top(followed)
    fun one(side: Side) = "${surname(game.player(side)?.name.orEmpty())} ${game.score(side) ?: FaceState.clock(game, side).orEmpty()}"
    return "${one(top)}, ${one(top.opposite)}" + (state.evaluation?.let { ", evaluation ${it.label}" } ?: "")
}

/** One swipe from the watch face: the followed player's game, its result, or the next round. */
class FaceTile : TileService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    override fun onDestroy() { super.onDestroy(); scope.cancel() }

    override fun onTileRequest(request: RequestBuilders.TileRequest): ListenableFuture<TileBuilders.Tile> = scope.future {
        val store = FaceStore(this@FaceTile)
        val state = store.state() ?: FaceState()
        val open = ActionBuilders.LaunchAction.Builder().setAndroidActivity(
            ActionBuilders.AndroidActivity.Builder().setPackageName(packageName).setClassName(MainActivity::class.java.name)
                .apply { state.game?.takeIf { it.isPlaying }?.let { addKeyToExtraMapping("game", ActionBuilders.stringExtra(it.id)) } }.build(),
        ).build()
        val picture = LayoutElementBuilders.Image.Builder().setResourceId("card").setWidth(expand()).setHeight(expand())
            .setModifiers(
                ModifiersBuilders.Modifiers.Builder()
                    .setClickable(ModifiersBuilders.Clickable.Builder().setId("open").setOnClick(open).build())
                    .setSemantics(ModifiersBuilders.Semantics.Builder().setContentDescription(androidx.wear.protolayout.TypeBuilders.StringProp.Builder(describe(state, store.followed, Instant.now())).build()).build()).build(),
            ).build()
        TileBuilders.Tile.Builder()
            // A new version makes the system ask for the picture again.
            .setResourcesVersion("${state.hashCode()}-${Instant.now().epochSecond / 60}")
            // Asked again only while someone looks at the tile.
            .setFreshnessIntervalMillis(60_000)
            .setTileTimeline(TimelineBuilders.Timeline.fromLayoutElement(picture)).build()
    }

    override fun onTileResourcesRequest(request: RequestBuilders.ResourcesRequest): ListenableFuture<ResourceBuilders.Resources> = scope.future {
        val store = FaceStore(this@FaceTile)
        val glass = (request.deviceConfiguration.screenWidthDp * request.deviceConfiguration.screenDensity).toInt()
        val png = ByteArrayOutputStream().also { FaceArt(this@FaceTile, glass).draw(store.state(), store.followed, Instant.now()).compress(Bitmap.CompressFormat.PNG, 100, it) }
        ResourceBuilders.Resources.Builder().setVersion(request.version).addIdToImageMapping(
            "card", ResourceBuilders.ImageResource.Builder().setInlineResource(
                ResourceBuilders.InlineImageResource.Builder().setData(png.toByteArray()).setWidthPx(glass).setHeightPx(glass).setFormat(ResourceBuilders.IMAGE_FORMAT_UNDEFINED).build(),
            ).build(),
        ).build()
    }
}

/** The same on a watch face: evaluation during a game, the result after it, the countdown before a round. */
class FaceComplication : SuspendingComplicationDataSourceService() {
    override fun getPreviewData(type: ComplicationType) = data(type, FaceState(), emptyList(), "+1.5", "Your player", 0.62f)

    override suspend fun onComplicationRequest(request: ComplicationRequest): ComplicationData? {
        val store = FaceStore(this)
        val state = store.state() ?: FaceState()
        val game = state.game
        val top = state.top(store.followed)
        val short = game?.let { it.score(top) ?: state.evaluation?.label ?: "–" }
        val share = game?.score(top)?.let { if (it == "1") 1f else if (it == "0") 0f else 0.5f } ?: state.evaluation?.whiteShare?.toFloat() ?: 0f
        return data(request.complicationType, state, store.followed, short, game?.let { surname(it.player(top)?.name.orEmpty()) }, share)
    }

    private fun data(type: ComplicationType, state: FaceState, followed: List<Int>, short: String?, name: String?, share: Float): ComplicationData? {
        val said = PlainComplicationText.Builder(describe(state, followed, Instant.now())).build()
        val icon = MonochromaticImage.Builder(Icon.createWithResource(this, R.drawable.ic_board)).build()
        val start = state.round?.start
        // The countdown runs on the face itself and needs no update.
        val text: ComplicationText = when {
            short != null -> PlainComplicationText.Builder(short).build()
            start != null -> TimeDifferenceComplicationText.Builder(TimeDifferenceStyle.SHORT_SINGLE_UNIT, CountDownTimeReference(start)).build()
            else -> PlainComplicationText.Builder("–").build()
        }
        val game = state.game
        // Whose game it is: a number alone does not say. Slots without a second line show the icon.
        // Inside a ring there is room for about five letters.
        val room = if (type == ComplicationType.RANGED_VALUE) 5 else 7
        val slot = game?.player(state.top(followed))?.name?.let { PlainComplicationText.Builder(slotName(it, room)).build() }
        val tap = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java).putExtra("game", game?.takeIf { it.isPlaying }?.id), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return when (type) {
            ComplicationType.RANGED_VALUE -> RangedValueComplicationData.Builder(if (short != null) share else 1f, 0f, 1f, said).setText(text).setTitle(slot).setMonochromaticImage(icon).setTapAction(tap).build()
            ComplicationType.SHORT_TEXT -> ShortTextComplicationData.Builder(text, said).setTitle(slot).setMonochromaticImage(icon).setTapAction(tap).build()
            ComplicationType.LONG_TEXT -> {
                val other = game?.player(state.top(followed).opposite)?.name?.let(::surname)
                val title = name ?: state.round?.let { "${it.event}, ${it.name}" } ?: "ChessEver"
                val long = if (other != null) PlainComplicationText.Builder("$short  against $other").build() else text
                LongTextComplicationData.Builder(long, said).setTitle(PlainComplicationText.Builder(title).build()).setMonochromaticImage(icon).setTapAction(tap).build()
            }
            else -> null
        }
    }
}
