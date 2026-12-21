package com.plata.darkroom.audio

import org.junit.Assert.*
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference

class HapticQueueTest {
    private val received = LinkedBlockingQueue<HapticPattern>()
    private val clock = AtomicLong(100L)

    private fun next() = received.poll(5, TimeUnit.SECONDS)

    @Test fun firstLookupAndPlaybackRunOnTheSameWorkerAndPreserveEveryPattern() {
        val entry = AtomicReference<Thread>()
        val playback = AtomicReference<Thread>()
        val queue = HapticQueue(clock::get, { pattern ->
            entry.set(Thread.currentThread())
            pattern
        }, { effect ->
            playback.set(Thread.currentThread())
            received.offer(effect)
        })
        try {
            queue.setActive(true)
            HapticPattern.entries.forEach(queue::submit)
            HapticPattern.entries.forEach { assertEquals(it, next()) }
            assertNotSame(Thread.currentThread(), entry.get())
            assertSame(entry.get(), playback.get())
            assertTrue(received.isEmpty())
        } finally {
            queue.release()
        }
    }

    @Test fun pausingOrMutingInvalidatesQueuedAndInFlightWorkAcrossResume() {
        val entered = CountDownLatch(1)
        val resume = CountDownLatch(1)
        val prepared = LinkedBlockingQueue<HapticPattern>()
        val queue = HapticQueue(clock::get, { pattern ->
            prepared.add(pattern)
            if (pattern == HapticPattern.LEVEL) {
                entered.countDown()
                resume.await(5, TimeUnit.SECONDS)
            }
            pattern
        }, { received.offer(it) })
        try {
            queue.submit(HapticPattern.FILTER)
            queue.setActive(true)
            queue.submit(HapticPattern.LEVEL)
            assertTrue(entered.await(5, TimeUnit.SECONDS))
            queue.submit(HapticPattern.DETENT)
            queue.setActive(false)
            queue.submit(HapticPattern.CELEBRATION)
            queue.setActive(true)
            queue.submit(HapticPattern.SHUTTER)
            resume.countDown()
            assertEquals(HapticPattern.SHUTTER, next())
            assertEquals(listOf(HapticPattern.LEVEL, HapticPattern.SHUTTER), prepared.toList())
        } finally {
            resume.countDown()
            queue.release()
        }
    }

    @Test fun slowServiceCannotReplayExpiredCuesOrShortenAnEffect() {
        val delayed = CountDownLatch(1)
        val queue = HapticQueue(clock::get, { pattern ->
            if (pattern == HapticPattern.SWITCH) {
                clock.addAndGet(5_009)
                delayed.countDown()
            }
            pattern
        }, { received.offer(it) })
        try {
            queue.setActive(true)
            queue.submit(HapticPattern.SWITCH)
            assertTrue(delayed.await(5, TimeUnit.SECONDS))
            assertEquals(5_109L, clock.get())
            queue.submit(HapticPattern.CELEBRATION)
            val effect = next()
            assertEquals(HapticPattern.CELEBRATION, effect)
            assertTrue(requireNotNull(effect).pulses.sumOf { it.delayMs } > 250)
        } finally {
            queue.release()
        }
    }

    @Test fun releaseDoesNotWaitForLookupOrDeliverLateResults() {
        val entered = CountDownLatch(1)
        val resume = CountDownLatch(1)
        val worker = AtomicReference<Thread>()
        val queue = HapticQueue(clock::get, { pattern ->
            worker.set(Thread.currentThread())
            entered.countDown()
            resume.await(5, TimeUnit.SECONDS)
            pattern
        }, { received.offer(it) })
        try {
            queue.setActive(true)
            queue.submit(HapticPattern.LEVEL)
            assertTrue(entered.await(5, TimeUnit.SECONDS))
            queue.release()
            queue.setActive(true)
            queue.submit(HapticPattern.FILTER)
            resume.countDown()
            worker.get().join(5000L)
            assertFalse(worker.get().isAlive)
            assertTrue(received.isEmpty())
        } finally {
            resume.countDown()
            queue.release()
        }
    }

    @Test fun disconnectedOrMissingVibratorCannotBreakTheNextAction() {
        val queue = HapticQueue(clock::get, { pattern ->
            when (pattern) {
                HapticPattern.FILTER -> throw SecurityException()
                HapticPattern.LEVEL -> null
                else -> pattern
            }
        }, {
            if (it == HapticPattern.DETENT) throw IllegalStateException()
            received.offer(it)
        })
        try {
            queue.setActive(true)
            queue.submit(HapticPattern.FILTER)
            queue.submit(HapticPattern.LEVEL)
            queue.submit(HapticPattern.DETENT)
            queue.submit(HapticPattern.FRONT_CURTAIN)
            assertEquals(HapticPattern.FRONT_CURTAIN, next())
            assertTrue(received.isEmpty())
        } finally {
            queue.release()
        }
    }
}
