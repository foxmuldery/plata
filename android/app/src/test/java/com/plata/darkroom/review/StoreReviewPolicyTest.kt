package com.plata.darkroom.review

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.TimeZone
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

class StoreReviewPolicyTest {

    private class InMemoryReviewStore(var value: StoreReviewHistory = StoreReviewHistory()) : ReviewHistoryStore {
        override fun load(): StoreReviewHistory = value
        override fun save(history: StoreReviewHistory) {
            value = history
        }
    }

    private fun dayMs(year: Int, month: Int, day: Int): Long {
        val cal = Calendar.getInstance(TimeZone.getTimeZone("UTC"))
        cal.set(year, month - 1, day, 12, 0, 0)
        cal.set(Calendar.MILLISECOND, 0)
        return cal.timeInMillis
    }

    @Test
    fun blocksWhenEngagementThresholdNotReached() {
        val history = StoreReviewHistory(
            activeDayKeys = setOf("2026-12-01", "2026-12-02"),
            savedPrintCount = 2,
            completedExportCount = 2,
            developedRollCount = 1,
            savedRecipeCount = 1,
            capturedPhotoCount = 2
        )
        assertFalse(StoreReviewPolicy.hasReachedEngagementThreshold(history))
        assertFalse(StoreReviewPolicy.shouldRequestReview(StoreReviewMilestone.PRINT_EXPORTED, history, "2.9.58", dayMs(2026, 12, 31)))
        assertFalse(StoreReviewPolicy.shouldRequestReview(StoreReviewMilestone.SUPERSNAP_ROLL_DEVELOPED, history, "2.9.58", dayMs(2026, 12, 31)))
        assertFalse(StoreReviewPolicy.shouldRequestReview(StoreReviewMilestone.CUSTOM_RECIPE_SAVED, history, "2.9.58", dayMs(2026, 12, 31)))
        assertFalse(StoreReviewPolicy.shouldRequestReview(StoreReviewMilestone.CAMERA_CAPTURE_REVIEWED, history, "2.9.58", dayMs(2026, 12, 31)))
    }

    @Test
    fun singleVersionDedupAndNinetyDayCooldown() {
        val day0 = dayMs(2026, 12, 1)
        val day89 = day0 + 89L * StoreReviewPolicy.MILLIS_PER_DAY
        val day91 = day0 + 91L * StoreReviewPolicy.MILLIS_PER_DAY
        val history = StoreReviewHistory(
            activeDayKeys = setOf("2026-11-29", "2026-11-30", "2026-12-01"),
            savedPrintCount = 4,
            completedExportCount = 4
        ).withPrompted("2.9.58", day0)

        assertFalse(StoreReviewPolicy.shouldRequestReview(StoreReviewMilestone.PRINT_EXPORTED, history, "2.9.58", day91))
        assertFalse(StoreReviewPolicy.shouldRequestReview(StoreReviewMilestone.PRINT_EXPORTED, history, "2.9.59", day89))
        assertTrue(StoreReviewPolicy.shouldRequestReview(StoreReviewMilestone.PRINT_EXPORTED, history, "2.9.59", day91))
    }

    @Test
    fun urlConstantsMatchProduction() {
        assertEquals("https://play.google.com/store/apps/details?id=com.plata.darkroom", StoreReviewPolicy.PLAY_STORE_WEB_URL)
        assertEquals("market://details?id=com.plata.darkroom", StoreReviewPolicy.PLAY_STORE_MARKET_URL)
        assertEquals("https://ag47.foxlaoy.com/support", StoreReviewPolicy.SUPPORT_URL)
    }

    @Test
    fun historySerializationRoundTripBackwardCompatible() {
        val legacy = """
            activeDayKeys=2026-12-01,2026-12-02,2026-12-03
            savedPrintCount=3
            completedExportCount=1
        """.trimIndent()
        val decoded = AppReviewPrompter.decodeHistory(legacy)
        assertEquals(3, decoded.activeDayKeys.size)
        assertEquals(3, decoded.savedPrintCount)
        assertEquals(0, decoded.capturedPhotoCount)
        assertNull(decoded.lastPromptedVersion)

        val roundTrip = AppReviewPrompter.decodeHistory(AppReviewPrompter.encodeHistory(decoded.copy(capturedPhotoCount = 5)))
        assertEquals(5, roundTrip.capturedPhotoCount)
        assertEquals(3, roundTrip.savedPrintCount)
    }

    @Test
    fun flavorGatingPreventsSchedulingWhenDisabled() {
        val store = InMemoryReviewStore(
            StoreReviewHistory(activeDayKeys = setOf("2026-12-01", "2026-12-02", "2026-12-03"))
        )
        var launched = false
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
        try {
            val prompter = AppReviewPrompter(
                store = store,
                scope = scope,
                appVersionProvider = { "2.9.58" },
                inAppReviewEnabled = false,
                launcher = PlayReviewLauncher { _, cb ->
                    launched = true
                    cb(true)
                }
            )
            prompter.recordCustomRecipeSavedAndMaybePrompt(
                activityProvider = { null },
                isBusyProvider = { false }
            )
            assertFalse(prompter.hasPendingPrompt)
            assertFalse(launched)
            assertEquals(1, prompter.currentHistory().savedRecipeCount)
        } finally {
            scope.cancel()
        }
    }

    @Test
    fun postSettleBusyReCheckQueuesWhileDismissingAndChecksAfterDelay() = runBlocking {
        val store = InMemoryReviewStore(
            StoreReviewHistory(activeDayKeys = setOf("2026-12-01", "2026-12-02", "2026-12-03"))
        )
        val isBusyAtCall = AtomicBoolean(true)
        val observedBusyChecks = AtomicInteger(0)
        val gate = CompletableDeferred<Unit>()
        val done = CompletableDeferred<Unit>()
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val prompter = AppReviewPrompter(
                store = store,
                scope = scope,
                appVersionProvider = { "2.9.58" },
                inAppReviewEnabled = true,
                launcher = PlayReviewLauncher { _, cb -> cb(true) },
                settleDelayMs = 700L,
                delayFn = {
                    gate.await()
                }
            )

            prompter.recordCustomRecipeSavedAndMaybePrompt(
                activityProvider = { null },
                isBusyProvider = {
                    observedBusyChecks.incrementAndGet()
                    val busy = isBusyAtCall.get()
                    done.complete(Unit)
                    busy
                }
            )
            assertTrue(prompter.hasPendingPrompt)
            assertEquals(0, observedBusyChecks.get())

            // Simulate sheet dismissal completing before settle delay finishes.
            isBusyAtCall.set(false)
            gate.complete(Unit)
            done.await()
            assertEquals(1, observedBusyChecks.get())
        } finally {
            scope.cancel()
        }
    }

    @Test
    fun superSnapRollPreservesTransitionCancelWhilePrintCancels() = runBlocking {
        val store = InMemoryReviewStore(
            StoreReviewHistory(activeDayKeys = setOf("2026-12-01", "2026-12-02", "2026-12-03"))
        )
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val prompter = AppReviewPrompter(
                store = store,
                scope = scope,
                appVersionProvider = { "2.9.58" },
                inAppReviewEnabled = true,
                launcher = PlayReviewLauncher { _, cb -> cb(true) },
                settleDelayMs = 10_000L,
                delayFn = { delay(it) }
            )

            prompter.recordPrintExportedAndMaybePrompt(activityProvider = { null }, isBusyProvider = { false })
            assertTrue(prompter.hasPendingPrompt)
            prompter.cancelPendingPrompt()
            assertFalse(prompter.hasPendingPrompt)

            prompter.recordSuperSnapRollDevelopedAndMaybePrompt(frameCount = 6, activityProvider = { null }, isBusyProvider = { false })
            assertTrue(prompter.hasPendingPrompt)
            prompter.cancelPendingPrompt()
            assertTrue(prompter.hasPendingPrompt)
            prompter.cancelPendingPrompt(includeTransitionMilestones = true)
            assertFalse(prompter.hasPendingPrompt)
        } finally {
            scope.cancel()
        }
    }

    @Test
    fun cameraCapturesCountSilentlyAndOnlyPromptWhenIdle() {
        val store = InMemoryReviewStore()
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val prompter = AppReviewPrompter(
                store = store,
                scope = scope,
                appVersionProvider = { "2.9.58" },
                inAppReviewEnabled = true,
                launcher = PlayReviewLauncher { _, cb -> cb(true) },
                settleDelayMs = 10_000L
            )
            prompter.recordCameraCaptureSaved(dedupToken = "cap-1")
            prompter.recordCameraCaptureSaved(dedupToken = "cap-2")
            prompter.recordCameraCaptureSaved(dedupToken = "cap-2")
            assertFalse(prompter.hasPendingPrompt)
            assertEquals(2, prompter.currentHistory().capturedPhotoCount)
            prompter.maybePromptAfterCameraCapturesIfIdle(activityProvider = { null }, isBusyProvider = { false })
            assertFalse(prompter.hasPendingPrompt)

            prompter.recordCameraCaptureSaved(dedupToken = "cap-3")
            assertFalse(prompter.hasPendingPrompt)
            prompter.maybePromptAfterCameraCapturesIfIdle(activityProvider = { null }, isBusyProvider = { false })
            assertTrue(prompter.hasPendingPrompt)
            assertEquals(StoreReviewMilestone.CAMERA_CAPTURE_REVIEWED, prompter.pendingMilestone)
            prompter.cancelPendingPrompt()
        } finally {
            scope.cancel()
        }
    }
}
