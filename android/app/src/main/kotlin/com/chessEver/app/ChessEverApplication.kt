package com.chessEver.app

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import io.flutter.FlutterInjector

class ChessEverApplication : Application() {
  override fun onCreate() {
    super.onCreate()
    drawWithoutVulkanWhereItFreezes()
    createNotificationChannels()
  }

  /**
   * Pixel 10 and 11 draw with a PowerVR chip. On those, Flutter 3.50's Vulkan
   * drawing can wait for the chip without end (flutter/flutter#197315): the app
   * freezes as it is left and is still frozen when it is opened again. They
   * draw with Skia instead.
   *
   * Flutter reads this once per process, and an alert can start it before any
   * activity does (direct_push_service.dart), so it is said here and not in
   * MainActivity.
   *
   * Remove it when SHOREBIRD_FLUTTER_VERSION has flutter/flutter#197793 (not in
   * 3.50.4) and a Pixel 10 stays alive without it.
   */
  private fun drawWithoutVulkanWhereItFreezes() {
    if (!hasPowerVrPixelChip()) return
    val loader = FlutterInjector.instance().flutterLoader()
    loader.startInitialization(this)
    loader.ensureInitializationComplete(this, arrayOf("--enable-impeller=false"))
  }

  private fun hasPowerVrPixelChip(): Boolean {
    if (!Build.MANUFACTURER.equals("Google", ignoreCase = true)) return false
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
      Build.SOC_MODEL in setOf("Tensor G5", "Tensor G6")
    ) {
      return true
    }
    // Pixel 10a has the older chip of the Pixel 9.
    return Regex("Pixel 1[01]( .*)?").matches(Build.MODEL)
  }

  private fun createNotificationChannels() {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return

    val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    val silentAttrs = AudioAttributes.Builder()
      .setUsage(AudioAttributes.USAGE_NOTIFICATION)
      .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
      .build()

    val defaultSound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)

    // Live Activity feature removed — delete its channels on existing installs so
    // the stale "Live Game Updates" / "Live Game Alerts" entries disappear from the
    // system notification settings after an app update. No-op on fresh installs.
    manager.deleteNotificationChannel("live_updates")
    manager.deleteNotificationChannel("live_alerts")

    val favorites = NotificationChannel(
      CHANNEL_FAVORITES,
      "Favorite Updates",
      NotificationManager.IMPORTANCE_DEFAULT
    ).apply {
      description = "Alerts for favorite players and events"
      setShowBadge(true)
      setSound(defaultSound, silentAttrs)
    }

    val headsUp = NotificationChannel(
      CHANNEL_HEADS_UP,
      "Heads-up Alerts",
      NotificationManager.IMPORTANCE_DEFAULT
    ).apply {
      description = "Reminders before rounds start"
      setShowBadge(true)
      setSound(defaultSound, silentAttrs)
    }

    val general = NotificationChannel(
      CHANNEL_GENERAL,
      "General Notifications",
      NotificationManager.IMPORTANCE_DEFAULT
    ).apply {
      description = "General notifications"
      setShowBadge(true)
      setSound(defaultSound, silentAttrs)
    }

    manager.createNotificationChannels(
      listOf(favorites, headsUp, general)
    )
  }

  companion object {
    const val CHANNEL_FAVORITES = "fav_updates"
    const val CHANNEL_HEADS_UP = "heads_up"
    const val CHANNEL_GENERAL = "general"
  }
}
