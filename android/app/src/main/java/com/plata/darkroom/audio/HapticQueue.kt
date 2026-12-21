package com.plata.darkroom.audio

import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit

/** The vibrator service may block even when looking up the first device.
 * Resolve, build and issue effects in order, off the sensor and input threads.
 */
internal class HapticQueue<T : Any>(
    private val clockMs: () -> Long,
    private val prepare: (HapticPattern) -> T?,
    private val play: (T) -> Unit
) {
    private val worker = ThreadPoolExecutor(
        1, 1, 15L, TimeUnit.SECONDS, LinkedBlockingQueue(),
        { task -> Thread(task, "PlataHaptics").apply { isDaemon = true } },
        ThreadPoolExecutor.DiscardPolicy() // A late submission after release is harmless.
    ).apply { allowCoreThreadTimeOut(true) }

    @Volatile private var session: Any? = null

    // Called from the activity lifecycle and the user's haptics switch.
    fun setActive(active: Boolean) {
        if (!active) {
            session = null
            worker.queue.clear()
        } else if (session == null && !worker.isShutdown) {
            session = Any()
        }
    }

    fun submit(pattern: HapticPattern) {
        val owner = session ?: return
        val start = clockMs()
        fun current() = session === owner && clockMs() - start <= MAX_START_DELAY_MS
        worker.execute {
            if (!current()) return@execute
            try {
                val effect = prepare(pattern) ?: return@execute
                if (current()) play(effect)
            } catch (_: RuntimeException) {
                // A missing or disconnected vibration service must not interrupt the camera.
            }
        }
    }

    fun release() {
        setActive(false)
        worker.shutdown()
    }

    private companion object {
        // Bound only the wait to START a cue. A multi-pulse effect runs in full.
        const val MAX_START_DELAY_MS = 250L
    }
}
