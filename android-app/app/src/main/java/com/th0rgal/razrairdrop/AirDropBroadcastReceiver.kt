package com.th0rgal.razrairdrop

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.util.Log
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import java.io.File
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/** Computes smoothed live transfer speed (KB/s or MB/s), ETA, and final average speed. */
internal object TransferSpeedTracker {
    private data class Sample(
        val startMs: Long,
        val startBytes: Long,
        var lastMs: Long,
        var lastBytes: Long,
        var emaBps: Double,
    )

    private const val STALE_MS = 3_600_000L
    private val active = ConcurrentHashMap<String, Sample>()

    private fun pruneStale(now: Long) {
        if (active.size < 4) return
        val it = active.entries.iterator()
        while (it.hasNext()) {
            if (now - it.next().value.lastMs > STALE_MS) it.remove()
        }
    }

    fun markStart(key: String) {
        val now = SystemClock.elapsedRealtime()
        pruneStale(now)
        active[key] = Sample(now, 0L, now, 0L, 0.0)
    }

    fun formatSpeed(bps: Double): String = when {
        bps >= 10.0 * 1024 * 1024 -> String.format(Locale.US, "%.1f MB/s", bps / (1024.0 * 1024.0))
        bps >= 1024.0 * 1024.0 -> String.format(Locale.US, "%.2f MB/s", bps / (1024.0 * 1024.0))
        bps >= 1024.0 -> String.format(Locale.US, "%.0f KB/s", bps / 1024.0)
        else -> ""
    }

    private fun formatEta(remainingBytes: Long, bps: Double): String {
        if (remainingBytes <= 0L || bps < 1024.0) return ""
        val secs = (remainingBytes / bps).toLong().coerceAtLeast(1L)
        return when {
            secs < 60L -> "${secs}s left"
            secs < 3600L -> "${secs / 60L}m ${secs % 60L}s left"
            else -> ""
        }
    }

    fun enrichProgressDetail(key: String, baseDetail: String, bytes: Long, total: Long): String {
        val now = SystemClock.elapsedRealtime()
        if (bytes <= 0L) {
            pruneStale(now)
            active.putIfAbsent(key, Sample(now, 0L, now, 0L, 0.0))
            return baseDetail
        }
        pruneStale(now)
        val s = active.compute(key) { _, prev ->
            if (prev == null || bytes < prev.lastBytes) {
                Sample(now, bytes, now, bytes, 0.0)
            } else {
                val dtMs = now - prev.lastMs
                val dBytes = bytes - prev.lastBytes
                if (dtMs >= 250L && dBytes > 0L) {
                    val inst = (dBytes * 1000.0) / dtMs.toDouble()
                    prev.emaBps = if (prev.emaBps > 0.0) 0.35 * inst + 0.65 * prev.emaBps else inst
                    prev.lastMs = now
                    prev.lastBytes = bytes
                }
                prev
            }
        } ?: return baseDetail

        val elapsedMs = now - s.startMs
        val overallBps = if (elapsedMs >= 300L && bytes > s.startBytes) {
            ((bytes - s.startBytes) * 1000.0) / elapsedMs.toDouble()
        } else {
            0.0
        }
        val bps = if (s.emaBps > 0.0) s.emaBps else overallBps
        val speed = formatSpeed(bps)
        if (speed.isBlank()) return baseDetail
        val eta = if (total > bytes) formatEta(total - bytes, bps) else ""
        return buildString {
            if (baseDetail.isNotBlank()) {
                append(baseDetail)
                append(" · ")
            }
            append(speed)
            if (eta.isNotBlank()) {
                append(" · ")
                append(eta)
            }
        }
    }

    fun finishAvgSpeed(key: String, finalBytes: Long): String {
        val s = active.remove(key) ?: return ""
        val elapsedMs = SystemClock.elapsedRealtime() - s.startMs
        val moved = (maxOf(finalBytes, s.lastBytes) - s.startBytes).coerceAtLeast(0L)
        if (elapsedMs < 200L || moved < 4096L) return ""
        val avg = formatSpeed((moved * 1000.0) / elapsedMs.toDouble())
        return if (avg.isNotBlank()) "Avg $avg" else ""
    }

    fun clear(key: String) {
        active.remove(key)
    }
}

/**
 * Receives state / incoming-request / transfer-progress events from the root
 * airdropd daemon (sent with `am broadcast` as root) and the Accept / Decline
 * actions from our own notifications.
 *
 * The receiver is protected by a signature-level permission, so other apps can
 * not spoof "accept" or fake transfer events.
 */
class AirDropBroadcastReceiver : BroadcastReceiver() {

    companion object {
        private const val TAG = "AirDropReceiver"
        const val ACTION_STATE_CHANGED = "com.th0rgal.razrairdrop.ACTION_STATE_CHANGED"
        const val ACTION_INCOMING_REQUEST = "com.th0rgal.razrairdrop.ACTION_INCOMING_REQUEST"
        const val ACTION_ACCEPT_REQUEST = "com.th0rgal.razrairdrop.ACTION_ACCEPT_REQUEST"
        const val ACTION_DECLINE_REQUEST = "com.th0rgal.razrairdrop.ACTION_DECLINE_REQUEST"
        const val ACTION_CANCEL_RECEIVE = "com.th0rgal.razrairdrop.ACTION_CANCEL_RECEIVE"
        const val ACTION_CANCEL_SEND = "com.th0rgal.razrairdrop.ACTION_CANCEL_SEND"
        const val ACTION_DEMO_ISLAND = "com.th0rgal.razrairdrop.ACTION_DEMO_ISLAND"
        /** Receive progress from airdropd (stage=transfer|done|failed|withdrawn|declined|cancelled|hide). */
        const val ACTION_TRANSFER_PROGRESS = "com.th0rgal.razrairdrop.ACTION_TRANSFER_PROGRESS"
        /** Send progress from airdropd (stage=preparing|asking|sending|done|declined|cancelled|failed). */
        const val ACTION_SEND_PROGRESS = "com.th0rgal.razrairdrop.ACTION_SEND_PROGRESS"

        @Volatile private var cancelledReceiveId: String? = null
        @Volatile private var receiveCancelGraceUntil: Long = 0L

        /** Immediately cancel any active incoming transfer and mark its History entry cancelled. */
        fun cancelReceiveNow(context: Context, entryId: String? = null) {
            val appCtx = context.applicationContext
            AirDropController.attach(appCtx)
            val targetId = entryId ?: HistoryStore.latestActiveIncoming(appCtx)?.id
            cancelledReceiveId = targetId
            receiveCancelGraceUntil = System.currentTimeMillis() + 3_000L
            if (targetId != null) {
                HistoryStore.markCancelled(appCtx, targetId)
            }
            AirDropIsland.hideReceive(appCtx)
            CoroutineScope(Dispatchers.IO).launch {
                runCatching { AirDropController.cancelReceive(appCtx) }
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val appCtx = context.applicationContext
        AirDropController.attach(appCtx)
        when (intent.action) {
            ACTION_STATE_CHANGED -> {
                val json = intent.getStringExtra("state")
                val state = json?.let { AirDropController.cacheStateJson(it) }
                if (state != null) {
                    onState(appCtx, state)
                } else {
                    val pending = goAsync()
                    CoroutineScope(Dispatchers.IO).launch {
                        try {
                            onState(appCtx, AirDropController.getStatus())
                        } finally {
                            pending.finish()
                        }
                    }
                }
                AirDropController.requestTileSync(appCtx)
            }

            ACTION_INCOMING_REQUEST -> {
                val summary = intent.getStringExtra("summary")?.takeIf { it.isNotBlank() } ?: "Incoming AirDrop transfer"
                Log.i(TAG, "Incoming AirDrop request: $summary")
                AirDropIsland.showAsk(appCtx, AirDropIsland.parseSummary(summary))
                AirDropController.requestTileSync(appCtx)
            }

            ACTION_TRANSFER_PROGRESS -> onReceiveProgress(appCtx, intent)

            ACTION_SEND_PROGRESS -> onSendProgress(appCtx, intent)

            ACTION_DEMO_ISLAND -> {
                val p = intent.getIntExtra("progress", 42)
                val d = intent.getStringExtra("detail").orEmpty()
                when (intent.getStringExtra("stage")?.lowercase()) {
                    "ask" -> AirDropIsland.showAsk(appCtx, AirDropIsland.parseSummary("\"Thomas\" (\"iPhone\") wants to send: photo.jpg"))
                    "transfer" -> AirDropIsland.showReceiving(appCtx, "Thomas", "photo.jpg", p, d.ifBlank { "47 MB / 111 MB" })
                    "send" -> AirDropIsland.updateSending(appCtx, "iPhone", "video.mov", p, d.ifBlank { "47 MB / 111 MB" })
                    "done" -> AirDropIsland.showReceived(appCtx, "Thomas", "photo.jpg", ok = true)
                    "hide_send" -> AirDropIsland.hideSend(appCtx)
                    else -> {
                        AirDropIsland.hideReceive(appCtx)
                        AirDropIsland.hideSend(appCtx)
                    }
                }
            }

            ACTION_ACCEPT_REQUEST -> {
                Log.i(TAG, "User accepted incoming AirDrop")
                // Flip the live activity to "receiving" immediately; airdropd then drives progress -> done.
                AirDropIsland.showReceiving(appCtx, null, null, -1, "")
                val pending = goAsync()
                CoroutineScope(Dispatchers.IO).launch {
                    try {
                        val ok = AirDropController.acceptIncoming(appCtx)
                        if (!ok) AirDropIsland.showReceived(appCtx, null, null, ok = false, detail = "The request is no longer available")
                    } finally {
                        pending.finish()
                    }
                }
            }

            ACTION_DECLINE_REQUEST -> {
                Log.i(TAG, "User declined incoming AirDrop")
                AirDropIsland.hideReceive(appCtx)
                val pending = goAsync()
                CoroutineScope(Dispatchers.IO).launch {
                    try {
                        AirDropController.declineIncoming(appCtx)
                    } finally {
                        pending.finish()
                    }
                }
            }

            ACTION_CANCEL_RECEIVE -> {
                Log.i(TAG, "User cancelled incoming AirDrop")
                val targetId = HistoryStore.latestActiveIncoming(appCtx)?.id
                cancelledReceiveId = targetId
                receiveCancelGraceUntil = System.currentTimeMillis() + 3_000L
                if (targetId != null) {
                    HistoryStore.markCancelled(appCtx, targetId)
                }
                AirDropIsland.hideReceive(appCtx)
                val pending = goAsync()
                CoroutineScope(Dispatchers.IO).launch {
                    try {
                        AirDropController.cancelReceive(appCtx)
                    } finally {
                        pending.finish()
                    }
                }
            }

            ACTION_CANCEL_SEND -> {
                Log.i(TAG, "User cancelled outgoing AirDrop")
                AirDropTransferService.requestCancel(appCtx, runCtlAsync = false)
                val pending = goAsync()
                CoroutineScope(Dispatchers.IO).launch {
                    try {
                        AirDropController.cancelSend()
                    } finally {
                        pending.finish()
                    }
                }
            }
        }
    }

    // ── Receiving ──────────────────────────────────────────────────────────────

    private fun onReceiveProgress(ctx: Context, intent: Intent) {
        val stage = intent.getStringExtra("stage")?.lowercase() ?: "hide"
        val sender = AirDropIsland.cleanSender(intent.getStringExtra("sender"))
        val file = intent.getStringExtra("file").orEmpty()
        val progress = intent.getIntExtra("progress", -1)
        val detail = intent.getStringExtra("detail").orEmpty()
        val bytes = intent.getLongExtra("bytes", 0L)
        val total = intent.getLongExtra("total", 0L)
        val auto = intent.getStringExtra("mode") == "auto"
        val token = intent.getStringExtra("token").orEmpty().ifBlank { "rx-${System.currentTimeMillis() / 60_000}" }
        val id = "in-$token"
        Log.i(TAG, "Receive: stage=$stage sender=$sender file=$file pct=$progress bytes=$bytes/$total auto=$auto")

        fun create() = HistoryEntry(id = id, incoming = true, peer = sender.ifBlank { "Someone nearby" }, title = file.ifBlank { "File" })

        val suppressedByCancel =
            (cancelledReceiveId != null && id == cancelledReceiveId) ||
                (cancelledReceiveId == null && System.currentTimeMillis() < receiveCancelGraceUntil)

        when (stage) {
            "transfer" -> {
                if (suppressedByCancel) return
                val liveDetail = TransferSpeedTracker.enrichProgressDetail(id, detail, bytes, total)
                HistoryStore.upsert(ctx, id, ::create) {
                    it.copy(status = HistoryEntry.Status.ACTIVE, progress = progress, bytes = bytes, total = total, detail = liveDetail)
                }
                // Same live island + progress in Ask and Auto-accept mode.
                AirDropIsland.showReceiving(ctx, sender, file, progress, liveDetail)
            }
            "done" -> {
                val paths = intent.getStringExtra("paths").orEmpty().lines().map { it.trim() }.filter { it.isNotEmpty() }
                val files = paths.map { p -> HistoryFile(File(p).name, p, runCatching { File(p).length() }.getOrDefault(0L)) }
                val avgSpeed = TransferSpeedTracker.finishAvgSpeed(id, maxOf(bytes, total))
                HistoryStore.upsert(ctx, id, ::create) {
                    it.copy(
                        status = HistoryEntry.Status.DONE, progress = 100,
                        files = files.ifEmpty { it.files },
                        title = files.firstOrNull()?.name ?: it.title,
                        bytes = maxOf(bytes, it.bytes), total = maxOf(bytes, it.total), detail = avgSpeed,
                    )
                }
                AirDropIsland.showReceived(ctx, sender, file, ok = true, detail = avgSpeed)
                if (MotionPhotoConverter.mightContainLivePhoto(ctx, paths, id)) {
                    val pending = goAsync()
                    CoroutineScope(Dispatchers.IO).launch {
                        try {
                            val res = MotionPhotoConverter.convertReceived(ctx, paths, id)
                            if (res != null && res.convertedFiles.isNotEmpty()) {
                                val mpDetail = if (avgSpeed.isNotBlank()) "Motion Photo · $avgSpeed" else "Motion Photo"
                                HistoryStore.upsert(ctx, id, ::create) {
                                    it.copy(
                                        status = HistoryEntry.Status.DONE,
                                        progress = 100,
                                        files = res.convertedFiles,
                                        title = res.convertedFiles.firstOrNull()?.name ?: it.title,
                                        detail = mpDetail,
                                    )
                                }
                                res.consumedPartnerId?.let { partnerId ->
                                    HistoryStore.remove(ctx, partnerId)
                                }
                            }
                        } finally {
                            pending.finish()
                        }
                    }
                }
            }
            "failed" -> {
                TransferSpeedTracker.clear(id)
                if (suppressedByCancel) {
                    AirDropIsland.hideReceive(ctx)
                    return
                }
                HistoryStore.upsert(ctx, id, ::create) { it.copy(status = HistoryEntry.Status.FAILED, detail = detail) }
                AirDropIsland.showReceived(ctx, sender, file, ok = false, detail = detail)
            }
            "withdrawn", "declined", "cancelled" -> {
                TransferSpeedTracker.clear(id)
                HistoryStore.get(ctx, id)?.let {
                    HistoryStore.upsert(ctx, id, ::create) { e ->
                        e.copy(status = HistoryEntry.Status.CANCELLED, detail = if (stage == "cancelled") "" else stage)
                    }
                }
                AirDropIsland.hideReceive(ctx)
            }
            else -> {
                TransferSpeedTracker.clear(id)
                AirDropIsland.hideReceive(ctx)
            }
        }
    }

    // ── Sending ────────────────────────────────────────────────────────────────

    private fun onSendProgress(ctx: Context, intent: Intent) {
        val stage = intent.getStringExtra("stage")?.lowercase() ?: return
        val peer = AirDropIsland.cleanPeer(intent.getStringExtra("peer"))
        val file = intent.getStringExtra("file").orEmpty()
        val progress = intent.getIntExtra("progress", -1)
        val detail = intent.getStringExtra("detail").orEmpty()
        val bytes = intent.getLongExtra("bytes", 0L)
        val total = intent.getLongExtra("total", 0L)
        Log.i(TAG, "Send: stage=$stage peer=$peer pct=$progress $bytes/$total")
        val entry = HistoryStore.latestActiveOutgoing(ctx)
        val speedKey = entry?.id ?: "out-active"
        if (stage == "cancelled" || AirDropTransferService.cancelRequested) {
            TransferSpeedTracker.clear(speedKey)
            entry?.let { HistoryStore.markCancelled(ctx, it.id) }
            AirDropIsland.hideSend(ctx)
            return
        }
        val liveDetail = when (stage) {
            "preparing" -> {
                TransferSpeedTracker.clear(speedKey)
                "Looking for device…"
            }
            "asking" -> {
                TransferSpeedTracker.clear(speedKey)
                "Waiting for acceptance…"
            }
            "sending" -> TransferSpeedTracker.enrichProgressDetail(speedKey, detail, bytes, total)
            "done" -> TransferSpeedTracker.finishAvgSpeed(speedKey, maxOf(bytes, total))
            "failed", "declined" -> {
                TransferSpeedTracker.clear(speedKey)
                detail
            }
            else -> detail
        }
        if (entry != null) {
            HistoryStore.upsert(ctx, entry.id, { entry }) {
                it.copy(
                    peer = peer.ifBlank { it.peer },
                    progress = if (stage == "done") 100 else progress,
                    bytes = maxOf(bytes, it.bytes),
                    total = maxOf(total, it.total),
                    detail = liveDetail,
                )
            }
        }
        // While the send service runs, keep its foreground notification (and island) live.
        if (AirDropTransferService.isRunning) {
            when (stage) {
                "preparing" -> AirDropIsland.updateSending(ctx, peer, file, -1, liveDetail)
                "asking" -> AirDropIsland.updateSending(ctx, peer, file, -1, liveDetail)
                "sending" -> AirDropIsland.updateSending(ctx, peer, file, progress, liveDetail)
                else -> Unit // final state is posted by the service when owly returns
            }
        }
    }

    private fun onState(context: Context, state: AirDropState) {
        AirDropBleWake.setDiscoverableActive(context, state.discoverable)
        when (AirDropIsland.receiveStage) {
            // Request withdrawn / timed out / answered elsewhere -> drop the prompt.
            AirDropIsland.Stage.ASK -> if (state.pendingRequest.isBlank() && AirDropIsland.receiveIdleMs() > 3_000) {
                AirDropIsland.hideReceive(context)
            }
            // AirDrop switched off while a transfer card was still shown.
            AirDropIsland.Stage.TRANSFER -> if (!state.receiveRunning || !state.discoverable) {
                AirDropIsland.hideReceive(context)
            }
            else -> Unit
        }
    }
}
