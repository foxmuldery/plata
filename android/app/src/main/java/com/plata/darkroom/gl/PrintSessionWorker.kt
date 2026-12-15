package com.plata.darkroom.gl

import java.io.Closeable
import java.util.concurrent.ExecutionException
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.TimeUnit

/** Owns a single thread-affine print session. Never runs JPEG or gallery I/O on the GL thread. */
internal class PrintSessionWorker<S : Closeable>(
    private val idleMillis: Long = 5_000,
    private val executor: ScheduledThreadPoolExecutor = ScheduledThreadPoolExecutor(1) { task ->
        Thread(task, "ag47-print-gl").apply { isDaemon = true }
    }
) {
    init { executor.removeOnCancelPolicy = true }

    // Accessed only from the executor, including eviction and lifecycle callbacks.
    private var current: S? = null
    private var size: Pair<Int, Int>? = null
    private var eviction: ScheduledFuture<*>? = null

    private fun discard() {
        eviction?.cancel(false)
        eviction = null
        val old = current
        current = null
        size = null
        old?.close()
    }

    fun trim() { executor.execute { discard() } }

    fun <T> render(width: Int, height: Int, open: () -> S, draw: (S) -> T): T {
        val job = executor.submit<T> {
            val requested = width to height
            if (size != requested) discard()
            val cached = current
            fun attempt(session: S): T {
                current = session
                size = requested
                try {
                    return draw(session).also {
                        eviction?.cancel(false)
                        eviction = executor.schedule({ discard() }, idleMillis, TimeUnit.MILLISECONDS)
                    }
                } catch (failure: Throwable) {
                    discard()
                    throw failure
                }
            }
            if (cached == null) {
                attempt(open())
            } else {
                try {
                    attempt(cached)
                } catch (lost: IllegalStateException) {
                    // A stale EGL context can be rebuilt once. Drawing has no external side effects.
                    attempt(open())
                }
            }
        }
        // Caller owns the source Bitmap and recycles it in finally. Even on interruption,
        // never return before GL has finished reading it.
        var interrupted = false
        try {
            while (true) {
                try {
                    return job.get()
                } catch (_: InterruptedException) {
                    interrupted = true
                } catch (failed: ExecutionException) {
                    throw failed.cause ?: failed
                }
            }
        } finally {
            if (interrupted) Thread.currentThread().interrupt()
        }
    }
}
