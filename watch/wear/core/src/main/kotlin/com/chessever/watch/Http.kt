package com.chessever.watch

import java.net.HttpURLConnection
import java.net.URL
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine

private val network = CoroutineScope(Dispatchers.IO)

/** One HTTPS request. Cancelling returns at once and closes a request the server is holding. */
suspend fun read(request: Request): ByteArray = suspendCancellableCoroutine { done ->
    val connection = URL(request.url).openConnection() as HttpURLConnection
    // Closing says goodbye to the server, which Android forbids on the thread that draws.
    done.invokeOnCancellation { network.launch { connection.disconnect() } }
    network.launch {
        done.resumeWith(runCatching {
            connection.connectTimeout = 10_000
            connection.readTimeout = request.timeoutSeconds * 1000
            request.headers.forEach(connection::setRequestProperty)
            request.body?.let { connection.requestMethod = "POST"; connection.doOutput = true; connection.outputStream.use { out -> out.write(it.toByteArray()) } }
            if (connection.responseCode !in 200..299) throw FeedException(connection.responseCode)
            connection.inputStream.use { it.readBytes() }
        })
    }
}

suspend fun send(request: Request) = read(request).decodeToString()
