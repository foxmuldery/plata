package com.plata.darkroom.camera

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/**
 * Independent Red-Team Fault-Injection Regression Suite for Android Camera2 Lifecycle (#936).
 *
 * Exercises [Camera2LifecycleCoordinator] directly under deterministic fault injection and
 * multi-threaded race stress across all audited failure modes:
 * 1) Retry-path resource disposal (HandlerThread, Surface, JPEG/RAW ImageReaders)
 * 2) Open-then-immediate-error loop cap (onOpened MUST NOT reset transientRetryCount)
 * 3) Stable-preview-only retry budget reset
 * 4) Atomic generation isolation when stop() races onOpened() / onConfigured()
 * 5) Background ON_PAUSE cancellation of pending retries (including already-dispatched runnables)
 * 6) Permission revocation mid-flight and prior to retry
 * 7) Foldable SurfaceTexture swap while active or starting
 * 8) Stale JPEG & RAW callback isolation across retry, stop, camera flip, and fold transitions
 * 9) 4-thread concurrent lifecycle race stress verifying exact 0 leaked resources
 */
class Camera2LifecycleRedTeamTest {

    private class FakeResource(val kind: String, val id: Int) {
        val disposed = AtomicInteger(0)
        fun dispose() {
            disposed.incrementAndGet()
        }
    }

    private class FakeSurfaceToken(val name: String) {
        @Volatile var isReleased: Boolean = false
    }

    private class FakeRetryToken(val id: Int) {
        val cancelled = AtomicInteger(0)
        fun cancel() {
            cancelled.incrementAndGet()
        }
    }

    private class ResourceLedger {
        private val nextId = AtomicInteger(1)
        val allocated = mutableListOf<FakeResource>()

        @Synchronized
        fun alloc(kind: String): FakeResource {
            val r = FakeResource(kind, nextId.getAndIncrement())
            allocated.add(r)
            return r
        }

        fun disposeSet(
            set: Camera2LifecycleCoordinator.ResourceSet<
                FakeResource, FakeResource, FakeResource, FakeResource, FakeResource, FakeResource
            >,
            cancelledRetry: FakeRetryToken? = null
        ) {
            cancelledRetry?.cancel()
            set.session?.dispose()
            set.device?.dispose()
            set.imageReader?.dispose()
            set.rawImageReader?.dispose()
            set.previewSurface?.dispose()
            set.handlerThread?.dispose()
        }

        @Synchronized
        fun leakedResources(): List<FakeResource> = allocated.filter { it.disposed.get() == 0 }

        @Synchronized
        fun doubleDisposedResources(): List<FakeResource> = allocated.filter { it.disposed.get() > 1 }
    }

    private fun newCoordinator() = Camera2LifecycleCoordinator<
        FakeResource, FakeResource, FakeResource, FakeResource, FakeResource, FakeResource, FakeRetryToken
    >(maxTransientRetries = 2, baseRetryDelayMs = 280L)

    private fun allocateAttemptBundle(ledger: ResourceLedger) =
        Camera2LifecycleCoordinator.ResourceSet<
            FakeResource, FakeResource, FakeResource, FakeResource, FakeResource, FakeResource
        >(
            imageReader = ledger.alloc("JpegReader"),
            rawImageReader = ledger.alloc("RawReader"),
            previewSurface = ledger.alloc("PreviewSurface"),
            handlerThread = ledger.alloc("HandlerThread")
        )

    @Test
    fun stillTemplateIsConsumedOnceAndCannotLeakTargetsToAnotherLens() {
        val first = StillTemplate<MutableList<String>>()
        val second = StillTemplate<MutableList<String>>()
        assertNull(first.take())
        first.prepare { null }
        assertNull(first.take())
        first.prepare { mutableListOf() }
        first.prepare { error("a prepared request must not be replaced") }
        val shot = requireNotNull(first.take())
        shot.add("RAW + rear")
        assertNull(first.take())
        assertNull(second.take())
        first.prepare { mutableListOf() }
        second.prepare { mutableListOf() }
        assertTrue(requireNotNull(first.take()).isEmpty())
        assertTrue(requireNotNull(second.take()).isEmpty())
        assertEquals(listOf("RAW + rear"), shot)
    }

    @Test
    fun surfaceDeliveryAndResumeOpenOnlyOneSessionUntilStop() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        val surface = FakeSurfaceToken("live_viewfinder")
        val first = requireNotNull(coord.beginStart(surface, true, false, true).ticket)
        fun sameSurfaceAgain() {
            val repeat = coord.beginStart(surface, true, false, true)
            assertNull(repeat.ticket)
            assertNull(repeat.cancelledRetry)
            assertTrue(repeat.staleResourcesToDispose.isEmpty())
            assertFalse(repeat.shouldClearPendingRaw)
            assertTrue(coord.isCallbackCurrent(first.sessionGen, first.captureGen))
        }
        sameSurfaceAgain()
        assertNull(coord.attachAttemptResources(first.sessionGen, allocateAttemptBundle(ledger)))
        assertTrue(coord.onDeviceOpened(first.sessionGen, ledger.alloc("Device"), false))
        assertTrue(coord.onSessionConfigured(first.sessionGen, ledger.alloc("Session")))
        sameSurfaceAgain()
        val stopped = coord.stop()
        ledger.disposeSet(stopped.resourcesToDispose, stopped.cancelledRetry)
        assertTrue(ledger.leakedResources().isEmpty())
        assertFalse(coord.isCallbackCurrent(first.sessionGen, first.captureGen))
        val next = requireNotNull(coord.beginStart(surface, true, false, true).ticket)
        assertTrue(coord.isCallbackCurrent(next.sessionGen, next.captureGen))
        coord.stop()
    }

    @Test
    fun preparedLensInfoIsReadyOnceAndDoesNotReachAnotherLens() {
        val queue = CameraDeviceQueue()
        val slot = NextLensInfo<String>()
        val queries = AtomicInteger()
        fun prepareAndWait() {
            val completed = CountDownLatch(1)
            slot.prepare(false, queue) {
                queries.incrementAndGet()
                "rear"
            }
            queue.release { completed.countDown() }
            assertTrue(completed.await(5, TimeUnit.SECONDS))
        }
        prepareAndWait()
        val prepared = requireNotNull(slot.take(false))
        assertTrue(prepared.isInitialized())
        assertEquals("rear", prepared.value)
        assertNull(slot.take(false))
        prepareAndWait()
        assertNull(slot.take(true))
        assertNull(slot.take(false))
        assertEquals(2, queries.get())
    }

    @Test
    fun surfaceArrivalNeverWaitsForOrRepeatsTheRunningLensQuery() {
        val queue = CameraDeviceQueue()
        val slot = NextLensInfo<String>()
        val queries = AtomicInteger()
        val began = CountDownLatch(1)
        val unblock = CountDownLatch(1)
        val finished = CountDownLatch(1)
        val results = mutableListOf<String?>()
        slot.prepare(false, queue) {
            queries.incrementAndGet()
            began.countDown()
            if (unblock.await(5, TimeUnit.SECONDS)) "rear" else null
        }
        try {
            assertTrue(began.await(5, TimeUnit.SECONDS))
            val pending = requireNotNull(slot.take(false))
            assertFalse(pending.isInitialized())
            assertNull(slot.take(false))
            queue.queryIfCurrent(
                isCurrent = { true },
                query = { pending.value },
                post = { deliver -> deliver() }
            ) { value ->
                results.add(value)
                finished.countDown()
            }
        } finally {
            unblock.countDown()
        }
        assertTrue(finished.await(5, TimeUnit.SECONDS))
        assertEquals(listOf("rear"), results)
        assertEquals(1, queries.get())
    }

    @Test
    fun canceledOrReplacedLensPreparationCannotReadOrReviveOldResults() {
        val queue = CameraDeviceQueue()
        val slot = NextLensInfo<String>()
        val unblock = CountDownLatch(1)
        val finished = CountDownLatch(1)
        val events = mutableListOf<String>()
        queue.release { unblock.await(5, TimeUnit.SECONDS) }
        try {
            slot.prepare(false, queue) {
                events.add("canceled")
                "rear"
            }
            slot.cancel()
            assertNull(slot.take(false))
            slot.prepare(false, queue) {
                events.add("replaced")
                "rear"
            }
            slot.prepare(true, queue) {
                events.add("front")
                "front"
            }
            queue.release { finished.countDown() }
        } finally {
            unblock.countDown()
        }
        assertTrue(finished.await(5, TimeUnit.SECONDS))
        assertEquals(listOf("front"), events)
        slot.cancel()
        assertNull(slot.take(true))
    }

    @Test
    fun onlyFirstLiveFramePerGenerationStartsPreparingAStillTemplate() {
        val coord = newCoordinator()
        val first = requireNotNull(coord.beginStart(Any(), true, false, true).ticket)
        assertTrue(coord.onStablePreviewFrame(first.sessionGen))
        assertFalse(coord.onStablePreviewFrame(first.sessionGen))
        coord.stop()
        val second = requireNotNull(coord.beginStart(Any(), true, false, true).ticket)
        assertFalse(coord.onStablePreviewFrame(first.sessionGen))
        assertTrue(coord.onStablePreviewFrame(second.sessionGen))
        assertFalse(coord.onStablePreviewFrame(second.sessionGen))
    }

    @Test
    fun lensDiscoveryNeverOccupiesTheCallerAndStopDiscardsItsResult() {
        val queue = CameraDeviceQueue()
        val coord = newCoordinator()
        val ticket = requireNotNull(coord.beginStart(Any(), true, false, true).ticket)
        val entered = CountDownLatch(1)
        val unblock = CountDownLatch(1)
        val drained = CountDownLatch(1)
        val caller = Thread.currentThread()
        val sameThread = java.util.concurrent.atomic.AtomicBoolean()
        val dispatched = AtomicInteger(0)
        try {
            queue.queryIfCurrent(
                isCurrent = { coord.isCallbackCurrent(ticket.sessionGen, ticket.captureGen) },
                query = {
                    sameThread.set(caller === Thread.currentThread())
                    entered.countDown()
                    unblock.await(4, TimeUnit.SECONDS)
                    "rear"
                },
                post = { dispatched.incrementAndGet(); it() },
                deliver = { dispatched.incrementAndGet() }
            )
            assertTrue(entered.await(3, TimeUnit.SECONDS))
            assertFalse(sameThread.get())
            coord.stop()
            queue.release { drained.countDown() }
        } finally {
            unblock.countDown()
        }
        assertTrue(drained.await(3, TimeUnit.SECONDS))
        assertEquals(0, dispatched.get())
    }

    @Test
    fun flippedLensDropsAlreadyPostedCharacteristicsBeforeConfiguringPreview() {
        val queue = CameraDeviceQueue()
        val coord = newCoordinator()
        val posted = java.util.concurrent.LinkedBlockingQueue<() -> Unit>()
        val applied = mutableListOf<String>()
        fun request(lens: String) {
            val ticket = requireNotNull(coord.beginStart(Any(), true, false, true).ticket)
            queue.queryIfCurrent(
                isCurrent = { coord.isCallbackCurrent(ticket.sessionGen, ticket.captureGen) },
                query = { lens },
                post = { posted.add(it) },
                deliver = { applied.add(it) }
            )
        }
        request("rear")
        val stale = requireNotNull(posted.poll(3, TimeUnit.SECONDS))
        request("front")
        stale()
        assertTrue(applied.isEmpty())
        requireNotNull(posted.poll(3, TimeUnit.SECONDS))()
        assertEquals(listOf("front"), applied)
    }

    @Test
    fun slowDeviceCloseDoesNotBlockCallerAndPrecedesTheNextOpen() {
        val queue = CameraDeviceQueue()
        val caller = Thread.currentThread()
        val started = CountDownLatch(1)
        val unblock = CountDownLatch(1)
        val opened = CountDownLatch(1)
        val timeline = java.util.Collections.synchronizedList(mutableListOf<String>())
        queue.release {
            if (caller !== Thread.currentThread()) timeline.add("worker")
            started.countDown()
            if (unblock.await(5, TimeUnit.SECONDS)) timeline.add("closed")
        }
        try {
            assertTrue(started.await(3, TimeUnit.SECONDS))
            queue.openIfCurrent({ true }) {
                timeline.add("opened")
                opened.countDown()
            }
            assertEquals(listOf("worker"), timeline)
        } finally {
            unblock.countDown()
        }
        assertTrue(opened.await(3, TimeUnit.SECONDS))
        assertEquals(listOf("worker", "closed", "opened"), timeline)
    }

    @Test
    fun stopDuringQueuedOpenSkipsObsoleteLensAndStillOpensLatest() {
        val coord = newCoordinator()
        val queue = CameraDeviceQueue()
        val barrier = CountDownLatch(1)
        val done = CountDownLatch(1)
        val opened = java.util.Collections.synchronizedList(mutableListOf<String>())
        queue.release { barrier.await(5, TimeUnit.SECONDS) }
        try {
            val rear = requireNotNull(coord.beginStart(Any(), true, false, true).ticket)
            queue.openIfCurrent({ coord.isCallbackCurrent(rear.sessionGen, rear.captureGen) }) {
                opened.add("rear")
            }
            coord.stop()
            val front = requireNotNull(coord.beginStart(Any(), true, false, true).ticket)
            queue.openIfCurrent({ coord.isCallbackCurrent(front.sessionGen, front.captureGen) }) {
                opened.add("front")
                done.countDown()
            }
        } finally {
            barrier.countDown()
        }
        assertTrue(done.await(3, TimeUnit.SECONDS))
        assertEquals(listOf("front"), opened)
    }

    @Test
    fun previewJobsCannotMixDeviceSessionSurfaceOrOwnerAcrossGenerations() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        var oldOwner: FakeResource? = null
        repeat(8) {
            val ticket = requireNotNull(coord.beginStart(Any(), true, false, true).ticket)
            val bundle = allocateAttemptBundle(ledger)
            val owner = requireNotNull(bundle.handlerThread)
            val device = ledger.alloc("device")
            val session = ledger.alloc("session")
            assertNull(coord.attachAttemptResources(ticket.sessionGen, bundle))
            assertTrue(coord.onDeviceOpened(ticket.sessionGen, device, false))
            assertNull(coord.previewFor(owner))
            assertTrue(coord.onSessionConfigured(ticket.sessionGen, session))
            oldOwner?.let { previous -> assertNull(coord.previewFor(previous)) }
            val preview = requireNotNull(coord.previewFor(owner))
            assertTrue(device === preview.device && session === preview.session)
            assertTrue(bundle.previewSurface === preview.surface)
            assertEquals(ticket.sessionGen, preview.sessionGen)
            val detached = coord.stop()
            assertNull(coord.previewFor(owner))
            ledger.disposeSet(detached.resourcesToDispose)
            oldOwner = owner
        }
        assertTrue(ledger.leakedResources().isEmpty())
        assertTrue(ledger.doubleDisposedResources().isEmpty())
    }

    @Test
    fun retryPathDisposesAllPriorAttemptResourcesBeforeAllocatingNext() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        val surface = FakeSurfaceToken("main")

        // Attempt 0 (initial start)
        val start0 = coord.beginStart(surface, hasPermission = true, isSurfaceReleased = false, resetRetries = true)
        val ticket0 = requireNotNull(start0.ticket)
        val bundle0 = allocateAttemptBundle(ledger)
        assertNull(coord.attachAttemptResources(ticket0.sessionGen, bundle0))

        // Open throws / onError(ERROR_CAMERA_IN_USE) -> ScheduleRetry #1
        val err0 = coord.onFailureOrError(
            expectedSessionGen = ticket0.sessionGen,
            isTransient = true,
            isSurfaceReleased = false,
            hasPermission = true,
            incomingDevice = ledger.alloc("Device0")
        )
        assertTrue(err0 is Camera2LifecycleCoordinator.FailureDecision.ScheduleRetry)
        val retry1 = err0 as Camera2LifecycleCoordinator.FailureDecision.ScheduleRetry
        assertEquals(1, retry1.attemptNumber)
        assertEquals(280L, retry1.delayMs)
        ledger.disposeSet(retry1.resourcesToDispose, retry1.cancelledRetry)

        // Every single resource from attempt 0 MUST be disposed BEFORE attempt 1 allocates!
        assertEquals(emptyList<FakeResource>(), ledger.leakedResources())
        assertEquals(emptyList<FakeResource>(), ledger.doubleDisposedResources())

        // Attempt 1 (retry #1)
        val retryTok1 = FakeRetryToken(1)
        assertTrue(coord.registerPendingRetry(retry1.expectedSessionGen, retryTok1))
        val start1 = coord.beginStart(
            surface,
            hasPermission = true,
            isSurfaceReleased = false,
            resetRetries = false,
            expectedRetrySessionGen = retry1.expectedSessionGen
        )
        val ticket1 = requireNotNull(start1.ticket)
        val bundle1 = allocateAttemptBundle(ledger)
        assertNull(coord.attachAttemptResources(ticket1.sessionGen, bundle1))

        // Attempt 1 also fails -> ScheduleRetry #2
        val err1 = coord.onFailureOrError(
            expectedSessionGen = ticket1.sessionGen,
            isTransient = true,
            isSurfaceReleased = false,
            hasPermission = true,
            incomingDevice = ledger.alloc("Device1")
        )
        assertTrue(err1 is Camera2LifecycleCoordinator.FailureDecision.ScheduleRetry)
        val retry2 = err1 as Camera2LifecycleCoordinator.FailureDecision.ScheduleRetry
        assertEquals(2, retry2.attemptNumber)
        assertEquals(560L, retry2.delayMs)
        ledger.disposeSet(retry2.resourcesToDispose, retry2.cancelledRetry)
        assertEquals(emptyList<FakeResource>(), ledger.leakedResources())

        // Attempt 2 (retry #2) fails -> Budget exhausted -> Suspended (NO 3rd retry!)
        val start2 = coord.beginStart(
            surface,
            hasPermission = true,
            isSurfaceReleased = false,
            resetRetries = false,
            expectedRetrySessionGen = retry2.expectedSessionGen
        )
        val ticket2 = requireNotNull(start2.ticket)
        val bundle2 = allocateAttemptBundle(ledger)
        assertNull(coord.attachAttemptResources(ticket2.sessionGen, bundle2))

        val err2 = coord.onFailureOrError(
            expectedSessionGen = ticket2.sessionGen,
            isTransient = true,
            isSurfaceReleased = false,
            hasPermission = true,
            incomingDevice = ledger.alloc("Device2")
        )
        assertTrue(err2 is Camera2LifecycleCoordinator.FailureDecision.Suspended)
        val susp = err2 as Camera2LifecycleCoordinator.FailureDecision.Suspended
        ledger.disposeSet(susp.resourcesToDispose, susp.cancelledRetry)

        assertEquals(0, ledger.leakedResources().size)
        assertEquals(0, ledger.doubleDisposedResources().size)
    }

    @Test
    fun openThenImmediateErrorDoesNotResetRetryCountAndRemainsStrictlyBounded() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        val surface = FakeSurfaceToken("flaky")

        var expectedRetryGen: Long? = null
        var retryCountObserved = 0
        var terminatedAsSuspended = false

        for (cycle in 0 until 6) {
            val begin = coord.beginStart(
                surfaceToken = surface,
                hasPermission = true,
                isSurfaceReleased = false,
                resetRetries = (cycle == 0),
                expectedRetrySessionGen = expectedRetryGen
            )
            val ticket = begin.ticket ?: break
            assertNull(coord.attachAttemptResources(ticket.sessionGen, allocateAttemptBundle(ledger)))

            // Camera OPENS successfully first, then IMMEDIATELY fails with transient error BEFORE stable preview!
            val dev = ledger.alloc("Device_$cycle")
            assertTrue(coord.onDeviceOpened(ticket.sessionGen, dev, isSurfaceReleased = false))
            // Critical invariant: onOpened MUST NOT reset transientRetryCount!
            assertEquals(retryCountObserved, coord.currentTransientRetryCount())

            val decision = coord.onFailureOrError(
                expectedSessionGen = ticket.sessionGen,
                isTransient = true,
                isSurfaceReleased = false,
                hasPermission = true,
                incomingDevice = dev
            )
            when (decision) {
                is Camera2LifecycleCoordinator.FailureDecision.ScheduleRetry -> {
                    retryCountObserved += 1
                    assertEquals(retryCountObserved, decision.attemptNumber)
                    ledger.disposeSet(decision.resourcesToDispose, decision.cancelledRetry)
                    expectedRetryGen = decision.expectedSessionGen
                }
                is Camera2LifecycleCoordinator.FailureDecision.Suspended -> {
                    ledger.disposeSet(decision.resourcesToDispose, decision.cancelledRetry)
                    terminatedAsSuspended = true
                    break
                }
                else -> throw AssertionError("Unexpected decision: $decision")
            }
        }

        assertEquals(2, retryCountObserved)
        assertTrue("Expected bounded suspension after 2 retries", terminatedAsSuspended)
        assertEquals(0, ledger.leakedResources().size)
        assertEquals(0, ledger.doubleDisposedResources().size)
    }

    @Test
    fun onlyStablePreviewFrameResetsTransientRetryBudget() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        val surface = FakeSurfaceToken("stable")

        // Fail once -> retryCount = 1
        val t0 = requireNotNull(coord.beginStart(surface, hasPermission = true, isSurfaceReleased = false, resetRetries = true).ticket)
        assertNull(coord.attachAttemptResources(t0.sessionGen, allocateAttemptBundle(ledger)))
        val r1 = coord.onFailureOrError(t0.sessionGen, isTransient = true, isSurfaceReleased = false, hasPermission = true)
            as Camera2LifecycleCoordinator.FailureDecision.ScheduleRetry
        ledger.disposeSet(r1.resourcesToDispose)
        assertEquals(1, coord.currentTransientRetryCount())

        // Retry #1 opens, configures, AND completes a real preview frame -> retryCount resets to 0
        val t1 = requireNotNull(coord.beginStart(surface, true, false, resetRetries = false, expectedRetrySessionGen = r1.expectedSessionGen).ticket)
        assertNull(coord.attachAttemptResources(t1.sessionGen, allocateAttemptBundle(ledger)))
        assertTrue(coord.onDeviceOpened(t1.sessionGen, ledger.alloc("Device1"), false))
        assertEquals(1, coord.currentTransientRetryCount())
        assertTrue(coord.onSessionConfigured(t1.sessionGen, ledger.alloc("Session1")))
        assertEquals(1, coord.currentTransientRetryCount())
        coord.onStablePreviewFrame(t1.sessionGen)
        assertEquals(0, coord.currentTransientRetryCount())

        val stopOut = coord.stop()
        ledger.disposeSet(stopOut.resourcesToDispose, stopOut.cancelledRetry)
        assertEquals(0, ledger.leakedResources().size)
    }

    @Test
    fun stopRacingOnOpenedAndOnConfiguredRejectsAndClosesLateHandles() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        val surface = FakeSurfaceToken("race")

        val t0 = requireNotNull(coord.beginStart(surface, true, false, resetRetries = true).ticket)
        assertNull(coord.attachAttemptResources(t0.sessionGen, allocateAttemptBundle(ledger)))

        // Main thread invokes stop() (e.g. ON_PAUSE) before background onOpened arrives
        val stopOut = coord.stop()
        ledger.disposeSet(stopOut.resourcesToDispose, stopOut.cancelledRetry)

        val lateDevice = ledger.alloc("LateDevice")
        assertFalse(coord.onDeviceOpened(t0.sessionGen, lateDevice, isSurfaceReleased = false))
        lateDevice.dispose()

        val lateSession = ledger.alloc("LateSession")
        assertFalse(coord.onSessionConfigured(t0.sessionGen, lateSession))
        lateSession.dispose()

        assertNull(coord.currentDevice())
        assertNull(coord.currentSession())
        assertEquals(0, ledger.leakedResources().size)
    }

    @Test
    fun backgroundPauseCancelsPendingRetryAndBlocksStaleRetryDispatch() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        val surface = FakeSurfaceToken("bg")

        val t0 = requireNotNull(coord.beginStart(surface, true, false, resetRetries = true).ticket)
        assertNull(coord.attachAttemptResources(t0.sessionGen, allocateAttemptBundle(ledger)))
        val r1 = coord.onFailureOrError(t0.sessionGen, isTransient = true, isSurfaceReleased = false, hasPermission = true)
            as Camera2LifecycleCoordinator.FailureDecision.ScheduleRetry
        ledger.disposeSet(r1.resourcesToDispose)

        val retryTok = FakeRetryToken(99)
        assertTrue(coord.registerPendingRetry(r1.expectedSessionGen, retryTok))

        // App goes to background (ON_PAUSE -> stop())
        val stopOut = coord.stop()
        ledger.disposeSet(stopOut.resourcesToDispose, stopOut.cancelledRetry)
        assertEquals(1, retryTok.cancelled.get())

        // Even if the retry Runnable was already dequeued by Main Looper before removeCallbacks took effect,
        // beginStart MUST reject it because sessionGen moved forward!
        val staleBegin = coord.beginStart(
            surface,
            hasPermission = true,
            isSurfaceReleased = false,
            resetRetries = false,
            expectedRetrySessionGen = r1.expectedSessionGen
        )
        assertNull(staleBegin.ticket)
        assertEquals(0, ledger.leakedResources().size)
    }

    @Test
    fun permissionRevocationMidFlightAndBeforeRetryTearsDownAllResources() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        val surface = FakeSurfaceToken("perm")

        val t0 = requireNotNull(coord.beginStart(surface, true, false, resetRetries = true).ticket)
        assertNull(coord.attachAttemptResources(t0.sessionGen, allocateAttemptBundle(ledger)))
        assertTrue(coord.onDeviceOpened(t0.sessionGen, ledger.alloc("Dev0"), false))

        // User revokes CAMERA permission in OS settings -> beginStart sees hasPermission = false
        val revoked = coord.beginStart(surface, hasPermission = false, isSurfaceReleased = false, resetRetries = true)
        assertNull(revoked.ticket)
        ledger.disposeSet(revoked.staleResourcesToDispose, revoked.cancelledRetry)

        assertNull(coord.currentDevice())
        assertFalse(coord.isCallbackCurrent(t0.sessionGen, t0.captureGen))
        assertEquals(0, ledger.leakedResources().size)
    }

    @Test
    fun foldableSurfaceTextureSwapAtomicallyTearsDownPreviousSession() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        val coverSurface = FakeSurfaceToken("fold_cover")
        val innerSurface = FakeSurfaceToken("fold_inner")

        val tCover = requireNotNull(coord.beginStart(coverSurface, true, false, resetRetries = true).ticket)
        assertNull(coord.attachAttemptResources(tCover.sessionGen, allocateAttemptBundle(ledger)))
        assertTrue(coord.onDeviceOpened(tCover.sessionGen, ledger.alloc("CoverDev"), false))
        assertTrue(coord.onSessionConfigured(tCover.sessionGen, ledger.alloc("CoverSess")))

        // Foldable unfolds -> brand-new SurfaceTexture arrives while cover session is still live
        val swap = coord.beginStart(innerSurface, true, false, resetRetries = true)
        val tInner = requireNotNull(swap.ticket)
        assertTrue(swap.shouldClearPendingRaw)
        ledger.disposeSet(swap.staleResourcesToDispose, swap.cancelledRetry)

        // All 6 cover resources (session, device, jpegReader, rawReader, previewSurface, handlerThread) disposed!
        assertEquals(0, ledger.leakedResources().size)
        assertFalse(coord.isCallbackCurrent(tCover.sessionGen, tCover.captureGen))
        assertTrue(coord.isCallbackCurrent(tInner.sessionGen, tInner.captureGen))

        assertNull(coord.attachAttemptResources(tInner.sessionGen, allocateAttemptBundle(ledger)))
        val stopOut = coord.stop()
        ledger.disposeSet(stopOut.resourcesToDispose, stopOut.cancelledRetry)
        assertEquals(0, ledger.leakedResources().size)
    }

    @Test
    fun staleJpegAndRawCallbacksStrictlyIsolatedAcrossRetryStopAndFoldSwap() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        val surface = FakeSurfaceToken("cb")

        val t0 = requireNotNull(coord.beginStart(surface, true, false, resetRetries = true).ticket)
        assertNull(coord.attachAttemptResources(t0.sessionGen, allocateAttemptBundle(ledger)))
        assertTrue(coord.isCallbackCurrent(t0.sessionGen, t0.captureGen))

        // Transient error immediately bumps captureGen so any queued JPEG/RAW frame from t0 is rejected!
        val r1 = coord.onFailureOrError(t0.sessionGen, isTransient = true, isSurfaceReleased = false, hasPermission = true)
            as Camera2LifecycleCoordinator.FailureDecision.ScheduleRetry
        ledger.disposeSet(r1.resourcesToDispose)
        assertFalse(coord.isCallbackCurrent(t0.sessionGen, t0.captureGen))

        // Retry #1 creates brand-new (sessionGen, captureGen); old t0 callbacks stay rejected, t1 callbacks accepted
        val t1 = requireNotNull(coord.beginStart(surface, true, false, false, expectedRetrySessionGen = r1.expectedSessionGen).ticket)
        assertNull(coord.attachAttemptResources(t1.sessionGen, allocateAttemptBundle(ledger)))
        assertFalse(coord.isCallbackCurrent(t0.sessionGen, t0.captureGen))
        assertTrue(coord.isCallbackCurrent(t1.sessionGen, t1.captureGen))

        // Explicit stop() rejects t1 callbacks too
        val stopOut = coord.stop()
        ledger.disposeSet(stopOut.resourcesToDispose, stopOut.cancelledRetry)
        assertFalse(coord.isCallbackCurrent(t1.sessionGen, t1.captureGen))
        assertEquals(0, ledger.leakedResources().size)
    }

    @Test
    fun multiThreadedConcurrentRaceStressHasZeroResourceLeaks() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        val pool = Executors.newFixedThreadPool(4)
        val latch = CountDownLatch(4)
        val errors = mutableListOf<Throwable>()

        repeat(4) { workerId ->
            pool.execute {
                try {
                    val surf = FakeSurfaceToken("surf_$workerId")
                    for (i in 0 until 100) {
                        when ((i + workerId) % 5) {
                            0 -> {
                                val out = coord.beginStart(surf, true, false, resetRetries = (i % 10 == 0))
                                ledger.disposeSet(out.staleResourcesToDispose, out.cancelledRetry)
                                val ticket = out.ticket
                                if (ticket != null) {
                                    val rej = coord.attachAttemptResources(ticket.sessionGen, allocateAttemptBundle(ledger))
                                    if (rej != null) ledger.disposeSet(rej)
                                }
                            }
                            1 -> {
                                val g = coord.currentSessionGeneration()
                                val dev = ledger.alloc("Dev_${workerId}_$i")
                                if (!coord.onDeviceOpened(g, dev, false)) {
                                    dev.dispose()
                                }
                            }
                            2 -> {
                                val g = coord.currentSessionGeneration()
                                val sess = ledger.alloc("Sess_${workerId}_$i")
                                if (!coord.onSessionConfigured(g, sess)) {
                                    sess.dispose()
                                } else {
                                    coord.onStablePreviewFrame(g)
                                }
                            }
                            3 -> {
                                val g = coord.currentSessionGeneration()
                                when (val dec = coord.onFailureOrError(g, isTransient = (i % 2 == 0), isSurfaceReleased = false, hasPermission = true)) {
                                    is Camera2LifecycleCoordinator.FailureDecision.Ignored -> dec.staleDeviceOnly?.dispose()
                                    is Camera2LifecycleCoordinator.FailureDecision.ScheduleRetry -> ledger.disposeSet(dec.resourcesToDispose, dec.cancelledRetry)
                                    is Camera2LifecycleCoordinator.FailureDecision.Suspended -> ledger.disposeSet(dec.resourcesToDispose, dec.cancelledRetry)
                                    is Camera2LifecycleCoordinator.FailureDecision.Fatal -> ledger.disposeSet(dec.resourcesToDispose, dec.cancelledRetry)
                                }
                            }
                            4 -> {
                                val stopOut = coord.stop()
                                ledger.disposeSet(stopOut.resourcesToDispose, stopOut.cancelledRetry)
                            }
                        }
                    }
                } catch (t: Throwable) {
                    synchronized(errors) { errors.add(t) }
                } finally {
                    latch.countDown()
                }
            }
        }

        assertTrue(latch.await(15, TimeUnit.SECONDS))
        pool.shutdownNow()
        val finalStop = coord.stop()
        ledger.disposeSet(finalStop.resourcesToDispose, finalStop.cancelledRetry)

        assertTrue("Unexpected concurrency errors: $errors", errors.isEmpty())
        assertEquals("Leaked resources after concurrent stress", 0, ledger.leakedResources().size)
        assertEquals("Double-disposed resources after concurrent stress", 0, ledger.doubleDisposedResources().size)
    }

    @Test
    fun onDisconnectedAndDuplicateCallbacksNeverLeakResources() {
        val coord = newCoordinator()
        val ledger = ResourceLedger()
        val surface = FakeSurfaceToken("evict")

        val t0 = requireNotNull(coord.beginStart(surface, true, false, resetRetries = true).ticket)
        assertNull(coord.attachAttemptResources(t0.sessionGen, allocateAttemptBundle(ledger)))

        // Duplicate attachAttemptResources on same generation MUST be rejected and returned for disposal
        val dupBundle = allocateAttemptBundle(ledger)
        val rejectedDup = coord.attachAttemptResources(t0.sessionGen, dupBundle)
        assertNotNull(rejectedDup)
        ledger.disposeSet(rejectedDup!!)

        val dev0 = ledger.alloc("Dev0")
        assertTrue(coord.onDeviceOpened(t0.sessionGen, dev0, isSurfaceReleased = false))
        // Duplicate onDeviceOpened on same generation MUST be rejected
        val dupDev = ledger.alloc("DupDev")
        assertFalse(coord.onDeviceOpened(t0.sessionGen, dupDev, isSurfaceReleased = false))
        dupDev.dispose()

        val sess0 = ledger.alloc("Sess0")
        assertTrue(coord.onSessionConfigured(t0.sessionGen, sess0))
        // Duplicate onSessionConfigured on same generation MUST be rejected
        val dupSess = ledger.alloc("DupSess")
        assertFalse(coord.onSessionConfigured(t0.sessionGen, dupSess))
        dupSess.dispose()

        // OS evicts camera via onDisconnected -> ALL 6 active resources MUST be detached and disposed
        val disc = requireNotNull(coord.onDeviceDisconnected(t0.sessionGen))
        ledger.disposeSet(disc.resourcesToDispose, disc.cancelledRetry)

        assertFalse(coord.isCallbackCurrent(t0.sessionGen, t0.captureGen))
        assertNull(coord.currentDevice())
        assertNull(coord.currentSession())
        assertEquals(0, ledger.leakedResources().size)
        assertEquals(0, ledger.doubleDisposedResources().size)
    }
}
