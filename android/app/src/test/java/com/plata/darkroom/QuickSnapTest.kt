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
}
