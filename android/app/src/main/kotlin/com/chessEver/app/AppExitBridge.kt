package com.chessEver.app

import android.app.ActivityManager
import android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec

/**
 * Says at the next start that Android killed the app while it was on screen
 * (too little memory, mostly). A killed process can report nothing itself.
 * Freezes and native crashes are left to Sentry, which reads the same system
 * record.
 *
 * Runs on its own queue: these are calls into the system process, and the main
 * thread draws the app.
 */
class AppExitBridge(context: Context, messenger: BinaryMessenger) {
  private val app = context.applicationContext
  private val manager = app.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
  private val channel =
    MethodChannel(
      messenger,
      "com.chessever/app_exit",
      StandardMethodCodec.INSTANCE,
      messenger.makeBackgroundTaskQueue(),
    )

  init {
    channel.setMethodCallHandler { call, result ->
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
        result.success(null)
      } else {
        when (call.method) {
          // Android keeps these bytes (128 at most) and hands them back with
          // the record of this process's death.
          "note" -> {
            val note = (call.arguments as? String).orEmpty().toByteArray()
            manager?.setProcessStateSummary(note.copyOf(minOf(note.size, 128)))
            result.success(null)
          }
          "lastExit" -> result.success(lastExit())
          else -> result.notImplemented()
        }
      }
    }
  }

  /** The newest kill on screen not told before, or null. */
  @RequiresApi(Build.VERSION_CODES.R)
  private fun lastExit(): Map<String, Any?>? {
    val exits =
      manager?.getHistoricalProcessExitReasons(app.packageName, 0, 0).orEmpty()
        .filter { it.processName == app.packageName }
    val prefs = app.getSharedPreferences("chessever_app_exit", Context.MODE_PRIVATE)
    // The first time there is no telling which version an old record is from.
    val first = !prefs.contains("seen")
    val seen = prefs.getLong("seen", 0)
    prefs.edit().putLong("seen", maxOf(seen, exits.maxOfOrNull { it.timestamp } ?: 0)).apply()
    if (first) return null
    val exit =
      exits.filter { it.timestamp > seen && it.importance <= IMPORTANCE_FOREGROUND }
        .firstOrNull { reasonName(it.reason) != null } ?: return null
    return mapOf(
      "reason" to reasonName(exit.reason),
      "status" to exit.status,
      "description" to exit.description,
      "timestamp" to exit.timestamp,
      "pssMb" to exit.pss / 1024,
      "rssMb" to exit.rss / 1024,
      "note" to exit.processStateSummary?.toString(Charsets.UTF_8),
    )
  }

  /** Phones that cannot name a memory kill call it a signal (9). */
  @RequiresApi(Build.VERSION_CODES.R)
  private fun reasonName(reason: Int): String? =
    when (reason) {
      ApplicationExitInfo.REASON_LOW_MEMORY -> "low_memory"
      ApplicationExitInfo.REASON_SIGNALED -> "signal"
      ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "excessive_resource_usage"
      else -> null
    }

  fun dispose() = channel.setMethodCallHandler(null)
}
