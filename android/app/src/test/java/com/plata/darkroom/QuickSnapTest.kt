package com.plata.darkroom

import com.plata.darkroom.ui.camera.CoatedOpticsMath
import com.plata.darkroom.ui.camera.QuickSnapCapDrag
import com.plata.darkroom.ui.camera.QuickSnapFocalState
import com.plata.darkroom.ui.camera.QuickSnapLedger
import org.junit.Assert.*
import org.junit.Test

class QuickSnapTest {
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
        assertEquals(3, initial.slotIndex)
        val rear = initial.selectSlot(4)
        val front = rear.selectSlot(0)
        assertEquals(front, rear.flip())
        assertEquals(QuickSnapFocalState(true, 50), front)
        assertEquals(rear, front.flip())
        assertEquals(1, front.selectSlot(1).slotIndex)
        assertEquals(4, QuickSnapFocalState.slotAt(1f))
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

    @Test fun adaptiveTele75AndStrictNo2428CollisionAcrossFold8AndBaseDevices() {
        val fold8 = listOf(
            com.plata.darkroom.model.AdaptiveFocalStop("c_14", 14, 0.5f, "0.5×", true),
            com.plata.darkroom.model.AdaptiveFocalStop("c_24", 24, 1.0f, "1×", true),
            com.plata.darkroom.model.AdaptiveFocalStop("c_28", 28, 1.17f, "1.2×", false),
            com.plata.darkroom.model.AdaptiveFocalStop("c_35", 35, 1.46f, "1.5×", false),
            com.plata.darkroom.model.AdaptiveFocalStop("c_50", 50, 2.08f, "2.1×", false),
            com.plata.darkroom.model.AdaptiveFocalStop("c_72", 72, 3.0f, "3×", true)
        )
        assertTrue(QuickSnapFocalState.hasTelephotoOver50(fold8))
        assertEquals(24, QuickSnapFocalState.resolveRearStop(24, fold8, true)?.mm)
        assertEquals(28, QuickSnapFocalState.resolveRearStop(28, fold8, true)?.mm)
        assertEquals(35, QuickSnapFocalState.resolveRearStop(35, fold8, true)?.mm)
        assertEquals(50, QuickSnapFocalState.resolveRearStop(50, fold8, true)?.mm)
        // 75mm detent snaps straight to Fold 8's native 72mm 3× optical telephoto!
        val tele = QuickSnapFocalState.resolveRearStop(75, fold8, true)
        assertEquals(72, tele?.mm)
        assertEquals(3.0f, tele?.zoomRatio ?: 0f, 0.01f)
        assertEquals(5, QuickSnapFocalState(false, 75).slotIndex(hasTele75 = true))
        assertEquals(5, QuickSnapFocalState.slotAt(1f, slotCount = 6))

        // Base phone without >55mm telephoto stays 5-stop and 24 never steals 28
        val base24 = fold8.filter { it.mm <= 50 }
        assertFalse(QuickSnapFocalState.hasTelephotoOver50(base24))
        assertEquals(24, QuickSnapFocalState.resolveRearStop(24, base24, false)?.mm)
        assertEquals(28, QuickSnapFocalState.resolveRearStop(28, base24, false)?.mm)
        assertEquals(50, QuickSnapFocalState.resolveRearStop(50, base24, false)?.mm)
    }
}
