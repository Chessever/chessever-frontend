package com.chessever.watch.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import androidx.wear.ambient.AmbientLifecycleObserver
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private var wristDown by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // `adb shell am start ... --es feed http://10.0.2.2:8099 --es follow 44599790`, debug builds only.
        val test = intent.extras?.takeIf { BuildConfig.DEBUG }
        if (BuildConfig.DEBUG) FaceStore(this).test(test?.getString("feed"), test?.getString("follow"))
        val model = WatchModel(this)
        val forcedDown = test?.getString("down") != null
        lifecycle.addObserver(AmbientLifecycleObserver(this, object : AmbientLifecycleObserver.AmbientLifecycleCallback {
            override fun onEnterAmbient(ambientDetails: AmbientLifecycleObserver.AmbientDetails) { wristDown = true }
            override fun onExitAmbient() { wristDown = false }
        }))
        // Up: listen. Down or away: stop at once and keep the last position.
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) { snapshotFlow { wristDown }.collectLatest { down -> if (!down) model.listen() } }
        }
        setContent {
            CompositionLocalProvider(LocalWristDown provides (wristDown || forcedDown), LocalBoardLook provides model.look) {
                ChessEverWatch(model, open = test?.getString("open")?.toIntOrNull(), game = intent.getStringExtra("game"))
            }
        }
    }
}
