package com.plata.darkroom.gl

import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import java.io.Closeable
import java.util.concurrent.CountDownLatch
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

class PrintSessionWorkerTest {
    private val executor = ScheduledThreadPoolExecutor(1)
    private val worker = PrintSessionWorker<Session>(60_000, executor)
    private var opened = 0
    private var closed = 0

    private inner class Session : Closeable {
        val id = ++opened
        val owner = Thread.currentThread()
        override fun close() {
            assertSame(owner, Thread.currentThread())
            closed++
        }
    }

    private fun render(width: Int = 2400, draw: (Session) -> Int = { it.id }) =
        worker.render(width, 1808, { Session() }) {
            assertSame(it.owner, Thread.currentThread())
            draw(it)
        }

    @After fun shutdown() {
        worker.trim()
        executor.submit {}.get()
        executor.shutdownNow()
        assertEquals(opened, closed)
    }

    @Test fun burstSharesOneSessionUntilSizeChangeOrTrim() {
        repeat(20) { assertEquals(1, render()) }
        assertEquals(2, render(1808))
        assertEquals(1, closed)
        worker.trim()
        assertEquals(3, render(1808))
        assertEquals(2, closed)
    }

    @Test fun cachedFailureRebuildsOnceAndFreshFailurePropagates() {
        assertEquals(1, render())
        assertEquals(2, render { check(it.id != 1); it.id })
        assertThrows(IllegalStateException::class.java) { render { error("lost context") } }
        assertEquals(3, opened)
        assertEquals(3, closed)
        assertEquals(4, render())
    }

    @Test fun idleEvictionReleasesOnOwnerThread() {
        val evicted = CountDownLatch(1)
        val short = PrintSessionWorker<Closeable>(10, executor)
        short.render(4, 4, {
            val owner = Thread.currentThread()
            Closeable { if (owner === Thread.currentThread()) evicted.countDown() }
        }) { Unit }
        assertTrue(evicted.await(3, TimeUnit.SECONDS))
    }

    @Test fun interruptionNeverReturnsAnInUseBitmapToCaller() {
        val entered = CountDownLatch(1)
        val resume = CountDownLatch(1)
        val finished = AtomicBoolean()
        val safeReturn = AtomicBoolean()
        val caller = thread {
            render {
                entered.countDown()
                check(resume.await(3, TimeUnit.SECONDS))
                finished.set(true)
                it.id
            }
            safeReturn.set(finished.get() && Thread.currentThread().isInterrupted)
        }
        try {
            assertTrue(entered.await(3, TimeUnit.SECONDS))
            caller.interrupt()
            worker.trim()
        } finally {
            resume.countDown()
        }
        caller.join(3000)
        assertTrue(safeReturn.get())
        assertEquals(2, render())
    }
}
