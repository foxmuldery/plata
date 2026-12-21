package com.plata.darkroom

import com.plata.darkroom.ui.camera.CoatedOpticsMath
import com.plata.darkroom.ui.camera.QuickSnapCapDrag
import com.plata.darkroom.ui.camera.QuickSnapFocalState
import com.plata.darkroom.ui.camera.QuickSnapLedger
import org.junit.Assert.*
import org.junit.Test

class QuickSnapTest {
    @Test fun unreadQuickSnapRequiresItsOwnNegativeBeforeAcknowledgement() {
        val ledger = QuickSnapLedger(3, 2, 200L)
        assertEquals(1, ledger.reviewIndex(listOf(300L, 200L, 100L)))
        assertNull(ledger.reviewIndex(listOf(300L, 100L)))
        assertNull(ledger.reviewIndex(emptyList()))
        assertEquals(2, ledger.unreviewedQuickSnapCount)
        assertEquals(0, ledger.openReview().reviewIndex(listOf(300L, 100L)))
        assertEquals(0, QuickSnapLedger(5, 1).reviewIndex(listOf(150L)))
    }

    @Test fun professionalShuttersNeverIncreaseUnreadAndReviewRetainsLifetime() {
        val initial = QuickSnapLedger(298, 98)
        val pro = initial.shutterCommitted(false)
        assertEquals(QuickSnapLedger(299, 98), pro)
        val full = pro.shutterCommitted(true).shutterCommitted(true)
        assertEquals(QuickSnapLedger(301, 99), full)
        assertEquals(QuickSnapLedger(301, 0), full.openReview())
    }

    @Test fun outOfOrderAndProfessionalCommitsCannotReplaceLatestQuickSnap() {
        val ledger = QuickSnapLedger().shutterCommitted(true, 100L)
            .shutterCommitted(false, 400L).shutterCommitted(true, 90L)
        assertEquals(QuickSnapLedger(3, 2, 100L), ledger)
        assertEquals(QuickSnapLedger(3, 0, 100L), ledger.openReview())
    }

    @Test fun pressCancelsAtTenAndMultiTurnThreadTravelReleasesAtTwoSixty() {
        val tap = QuickSnapCapDrag().move(9.99f, 9.99f)
        assertTrue(tap.mayFire)
        val dragged = tap.move(11f, 1.01f)
        assertFalse(dragged.mayFire)
        assertEquals(1, dragged.toothCount)
        val near = dragged.move(2f, 248.99f)
        assertFalse(near.mayFire)
        assertFalse(near.unscrewed)
        val released = near.move(2f, .02f)
        assertTrue(released.unscrewed)
        assertEquals(23, released.toothCount)
    }

    @Test fun lensRailAndGlassFlipResolveSamePersistentRearChoice() {
        val initial = QuickSnapFocalState()
        assertEquals(2, initial.slotIndex)
        val rear = initial.selectSlot(3)
        val front = rear.selectSlot(0)
        assertEquals(front, rear.flip())
        assertEquals(QuickSnapFocalState(true, 50), front)
        assertEquals(rear, front.flip())
        assertEquals(1, front.selectSlot(1).slotIndex)
        assertEquals(24, front.selectSlot(1).lastRearFocal)
        assertEquals(4, QuickSnapFocalState.slotAt(1f))
        assertEquals(75, initial.selectSlot(4).lastRearFocal)
        // Legacy saved 28mm migrates cleanly to slot 1 (native wide main)
        assertEquals(1, QuickSnapFocalState(false, 28).slotIndex(wideMainMm = 26))
    }

    @Test fun opticalWearDarknessAndHorizonHaveHardBoundaries() {
        assertEquals(0f, CoatedOpticsMath.wear(300), .001f)
        assertEquals(.18f, CoatedOpticsMath.wear(3_000), .001f)
        assertEquals(.5f, CoatedOpticsMath.reflectionGain(1f), .001f)
        assertEquals(.75f, CoatedOpticsMath.reflectionGain(4f), .001f)
        assertEquals(1f, CoatedOpticsMath.tilt(9f), .001f)
        assertTrue(CoatedOpticsMath.levelLock(false, -.4f, false))
        assertFalse(CoatedOpticsMath.levelLock(false, .41f, false))
        assertTrue(CoatedOpticsMath.levelLock(true, -1.2f, false))
        assertFalse(CoatedOpticsMath.levelLock(true, 1.21f, false))
        assertFalse(CoatedOpticsMath.levelLock(true, 0f, true))
    }

    @Test fun universal5SlotRailNativeWideAndTele75AcrossFold8AndBaseDevices() {
        val fold8 = listOf(
            com.plata.darkroom.model.AdaptiveFocalStop("c_14", 14, 0.5f, "0.5×", true),
            com.plata.darkroom.model.AdaptiveFocalStop("c_24", 24, 1.0f, "1×", true),
            com.plata.darkroom.model.AdaptiveFocalStop("c_35", 35, 1.46f, "1.5×", false),
            com.plata.darkroom.model.AdaptiveFocalStop("c_50", 50, 2.08f, "2.1×", false),
            com.plata.darkroom.model.AdaptiveFocalStop("c_72", 72, 3.0f, "3×", true)
        )
        assertEquals(24, QuickSnapFocalState.detectWideMainMm(fold8))
        assertEquals(listOf(24, 35, 50, 75), QuickSnapFocalState.rearStopsFor(24))
        assertEquals(24, QuickSnapFocalState.resolveRearStop(24, fold8, 24)?.mm)
        assertEquals(35, QuickSnapFocalState.resolveRearStop(35, fold8, 24)?.mm)
        assertEquals(50, QuickSnapFocalState.resolveRearStop(50, fold8, 24)?.mm)
        // 75mm detent snaps straight to Fold 8's native 72mm 3× optical telephoto!
        val tele = QuickSnapFocalState.resolveRearStop(75, fold8, 24)
        assertEquals(72, tele?.mm)
        assertEquals(3.0f, tele?.zoomRatio ?: 0f, 0.01f)
        assertEquals(4, QuickSnapFocalState(false, 75).slotIndex(wideMainMm = 24))

        // Base 26mm/52mm phone without >55mm telephoto keeps [26, 35, 50, 75] with true 75mm crop!
        val base26 = listOf(
            com.plata.darkroom.model.AdaptiveFocalStop("c_13", 13, 0.5f, "0.5×", true),
            com.plata.darkroom.model.AdaptiveFocalStop("c_26", 26, 1.0f, "1×", true),
            com.plata.darkroom.model.AdaptiveFocalStop("c_35", 35, 1.35f, "1.3×", false),
            com.plata.darkroom.model.AdaptiveFocalStop("c_52", 52, 2.0f, "2×", true)
        )
        assertEquals(26, QuickSnapFocalState.detectWideMainMm(base26))
        assertEquals(listOf(26, 35, 50, 75), QuickSnapFocalState.rearStopsFor(26))
        assertEquals(26, QuickSnapFocalState.resolveRearStop(26, base26, 26)?.mm)
        assertEquals(52, QuickSnapFocalState.resolveRearStop(50, base26, 26)?.mm)
        val crop75 = QuickSnapFocalState.resolveRearStop(75, base26, 26)
        assertEquals(75, crop75?.mm)
        assertEquals(75f / 26f, crop75?.zoomRatio ?: 0f, 0.02f)
    }
}
