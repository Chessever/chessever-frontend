package com.chessever.watch.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.wear.ambient.AmbientLifecycleObserver
import com.chessever.watch.Feed
import com.chessever.watch.send
import kotlinx.serialization.json.Json

class MainActivity : ComponentActivity() {
    private var wristDown by mutableStateOf(false)
    private var minute by mutableIntStateOf(0)
    private lateinit var model: WatchModel

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        // `adb shell am start ... --es feed http://10.0.2.2:8099`, never in a release.
        val test = intent.extras?.takeIf { BuildConfig.TEST }
        val feed = test?.getString("feed")
        model = WatchModel(Feed(feed ?: Feed.PRODUCTION, if (feed != null) "stub" else BuildConfig.SUPABASE_ANON_KEY, send = ::send))
        // The same page again, also when the system ended the app meanwhile.
        savedInstanceState?.getString("pages")?.let { model.pages += runCatching { Json.decodeFromString<List<Page>>(it) }.getOrDefault(emptyList()) }
        lifecycle.addObserver(AmbientLifecycleObserver(this, object : AmbientLifecycleObserver.AmbientLifecycleCallback {
            override fun onEnterAmbient(ambientDetails: AmbientLifecycleObserver.AmbientDetails) { wristDown = true }
            override fun onUpdateAmbient() { minute++ }
            override fun onExitAmbient() { wristDown = false }
        }))
        val forcedDown = test?.getString("down") != null
        setContent {
            CompositionLocalProvider(LocalWristDown provides (wristDown || forcedDown), LocalMinute provides minute) { FitToGlass { ChessEverWatch(model) } }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString("pages", Json.encodeToString<List<Page>>(model.pages.toList()))
    }
}
