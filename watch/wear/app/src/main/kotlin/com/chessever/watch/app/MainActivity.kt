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
import androidx.lifecycle.LifecycleEventObserver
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
        // A tap on tile or face brings no test options: keep the last ones.
        test?.getString("feed")?.let { FaceStore(this).test(it, test.getString("follow")) }
        test?.getString("snapshot")?.let { PhoneLink.pretendPhone(this, String(android.util.Base64.decode(it, android.util.Base64.DEFAULT))) }
        // A new snapshot changes players, board or key: start over with it.
        var model by mutableStateOf(WatchModel(this))
        val stop = FaceStore(this).onAccount { runOnUiThread { model = WatchModel(this) } }
        lifecycle.addObserver(LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_DESTROY) stop() })
        lifecycleScope.launch { PhoneLink.catchUp(this@MainActivity) }
        val forcedDown = test?.getString("down") != null
        lifecycle.addObserver(AmbientLifecycleObserver(this, object : AmbientLifecycleObserver.AmbientLifecycleCallback {
            override fun onEnterAmbient(ambientDetails: AmbientLifecycleObserver.AmbientDetails) { wristDown = true }
            override fun onExitAmbient() { wristDown = false }
        }))
        // Up: listen. Down or away: stop at once and keep the last position.
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) { snapshotFlow { model to wristDown }.collectLatest { (current, down) -> if (!down) current.listen() } }
        }
        setContent {
            CompositionLocalProvider(LocalWristDown provides (wristDown || forcedDown), LocalBoardLook provides model.look) {
                ChessEverWatch(model, open = test?.getString("open")?.toIntOrNull(), game = intent.getStringExtra("game"))
            }
        }
    }
}
