package com.chessEver.app

import android.content.Context
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Hands the phone's watch snapshot (WatchCompanionService) to the Wear OS app.
 * Google's data layer keeps it and delivers it when the watch is back in reach.
 * The snapshot never holds a login.
 */
class WatchBridge(private val context: Context, messenger: BinaryMessenger) {
  private val channel = MethodChannel(messenger, "com.chessever/watch")

  init {
    channel.setMethodCallHandler { call, result ->
      when (call.method) {
        // Without the watch app the phone reads and sends nothing. Phones
        // without Google Play services answer with a failure: no watch.
        "hasWatch" -> Wearable.getCapabilityClient(context)
          .getCapability("chessever_watch", CapabilityClient.FILTER_ALL)
          .addOnSuccessListener { result.success(it.nodes.isNotEmpty()) }
          .addOnFailureListener { result.success(false) }
        "publish" -> {
          val request = PutDataMapRequest.create("/chessever/account").apply {
            dataMap.putString("snapshot", call.arguments as String)
          }
          Wearable.getDataClient(context).putDataItem(request.asPutDataRequest().setUrgent())
            .addOnSuccessListener { result.success(null) }
            .addOnFailureListener { result.error("WATCH", "The watch data layer refused the snapshot", null) }
        }
        else -> result.notImplemented()
      }
    }
  }

  fun dispose() = channel.setMethodCallHandler(null)
}
