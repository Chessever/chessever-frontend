package com.chessever.watch.app

import android.content.Context
import com.chessever.watch.Account
import com.google.android.gms.wearable.DataEvent
import com.google.android.gms.wearable.DataEventBuffer
import com.google.android.gms.wearable.DataItem
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import com.google.android.gms.wearable.WearableListenerService
import kotlinx.coroutines.tasks.await

private const val PATH = "/chessever/account"

/** Receives the phone's snapshot, also while the app is closed. */
class PhoneLink : WearableListenerService() {
    override fun onDataChanged(events: DataEventBuffer) {
        events.filter { it.type == DataEvent.TYPE_CHANGED }.forEach { take(this, it.dataItem) }
    }

    companion object {
        /** Puts a snapshot into the data layer as WatchBridge.kt on the phone does; debug builds only. */
        fun pretendPhone(context: Context, snapshot: String) {
            val request = PutDataMapRequest.create(PATH).apply { dataMap.putString("snapshot", snapshot) }
            Wearable.getDataClient(context).putDataItem(request.asPutDataRequest().setUrgent())
        }

        /** What the phone left before this app was installed or while it was away. */
        suspend fun catchUp(context: Context) {
            runCatching {
                val items = Wearable.getDataClient(context).dataItems.await()
                try { items.forEach { take(context, it) } } finally { items.release() }
            }
        }

        private fun take(context: Context, item: DataItem) {
            if (item.uri.path != PATH) return
            val account = Account.decode(DataMapItem.fromDataItem(item).dataMap.getString("snapshot") ?: return) ?: return
            FaceStore(context).take(account)
        }
    }
}
