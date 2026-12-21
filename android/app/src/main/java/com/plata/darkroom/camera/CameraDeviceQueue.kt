package com.plata.darkroom.camera

import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/**
 * Device close can block in the HAL for many frames. Close detached resources
 * and open the next camera in FIFO order, even across an Activity recreation.
 * This queue never handles high-frequency preview frames or image encoding.
 */
internal class CameraDeviceQueue {
    private val worker = ThreadPoolExecutor(
        1, 1, 15L, TimeUnit.SECONDS, LinkedBlockingQueue()
    ) { job -> Thread(job, "PlataDeviceIO").apply { isDaemon = true } }
        .apply { allowCoreThreadTimeOut(true) }

    fun release(close: () -> Unit) = worker.execute(close)

    /** A surface can disappear while a previous close is still in progress. */
    fun openIfCurrent(isCurrent: () -> Boolean, open: () -> Unit) {
        worker.execute { if (isCurrent()) open() }
    }

    /** A slow camera service can outlive either the surface or a lens switch. */
    fun <T> queryIfCurrent(
        isCurrent: () -> Boolean,
        query: () -> T,
        post: (() -> Unit) -> Unit,
        deliver: (T) -> Unit
    ) {
        openIfCurrent(isCurrent) {
            val result = query()
            if (isCurrent()) post { if (isCurrent()) deliver(result) }
        }
    }
}

/** Metadata only, consumed once by the next start on the same lens. */
internal class NextLensInfo<T : Any> {
    private data class Pending<T>(val front: Boolean, val result: Lazy<T?>)
    private val next = AtomicReference<Pending<T>?>(null)

    fun prepare(front: Boolean, queue: CameraDeviceQueue, query: () -> T?) {
        val pending = Pending(front, lazy(query))
        next.set(pending)
        queue.openIfCurrent({ next.get() === pending }) { pending.result.value }
    }

    // Ownership can move from the scheduled job to a start without waiting.
    fun take(front: Boolean): Lazy<T?>? = next.getAndSet(null)?.takeIf { it.front == front }?.result

    fun cancel() = next.set(null)
}

/**
 * A single, unconfigured template per open session. Only the worker prepares it.
 * Taking ownership never waits for the producer and never reuses a modified builder.
 */
internal class StillTemplate<T : Any> {
    private val prepared = AtomicReference<T?>(null)

    fun prepare(create: () -> T?) {
        if (prepared.get() == null) create()?.let { prepared.compareAndSet(null, it) }
    }

    fun take(): T? = prepared.getAndSet(null)
}
