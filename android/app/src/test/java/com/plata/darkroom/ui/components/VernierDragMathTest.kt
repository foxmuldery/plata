package com.plata.darkroom.ui.components

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Regression tests for the Darkroom KnurledVernierSlider & Straighten ruler drag physics.
 * Verifies 120Hz/240Hz micro-deltas are never swallowed by quantization or center-zero magnetic snap.
 */
class VernierDragMathTest {

    @Test
    fun highRefreshMicroDeltasEscapeCenterZeroSnapWithoutSticking() {
        // Simulate 120Hz slow finger drag across a 300px usable track ([-5..+5] => 30px per unit).
        // Each frame moves only +1.5px (= +0.05 value, smaller than 0.1 quantization step & 0.14 zero band!).
        var raw = 0f
        val emitted = mutableListOf<Float>()
        repeat(60) {
            raw = VernierDragMath.accumulateRaw(
                raw = raw,
                deltaPx = 1.5f,
                usableSpanPx = 300f,
                valueRange = 10f,
                minVal = -5f,
                maxVal = 5f
            )
            emitted += VernierDragMath.quantizeWithZeroSnap(
                raw = raw,
                minVal = -5f,
                maxVal = 5f,
                zeroSnapBand = 0.14f
            )
        }

        // Total displacement = 90px / 300px * 10 = +3.0 exact!
        assertEquals(3.0f, raw, 0.001f)
        assertEquals(3.0f, emitted.last(), 0.001f)
        // Must stay snapped to 0.0 inside ±0.14 band (first 2 frames: 0.05, 0.10), then cleanly break free at ~0.15 -> >= 0.1!
        assertEquals(0f, emitted[0], 0.001f)
        assertEquals(0f, emitted[1], 0.001f)
        assertTrue("Expected clean escape after crossing ±0.14 band, got ${emitted[2]}", emitted[2] >= 0.1f)
    }

    @Test
    fun straightenRulerMicroDragCrossesZeroCleanlyFromNegativeToPositive() {
        // Straighten ruler range [-15°..+15°] across 300px, zeroSnapBand = 0.28°, 1.0px/frame (+0.1°/frame).
        var raw = -1.0f
        repeat(20) {
            raw = VernierDragMath.accumulateRaw(
                raw = raw,
                deltaPx = 1.0f,
                usableSpanPx = 300f,
                valueRange = 30f,
                minVal = -15f,
                maxVal = 15f
            )
        }
        assertEquals(1.0f, raw, 0.001f)
        assertEquals(
            1.0f,
            VernierDragMath.quantizeWithZeroSnap(raw, minVal = -15f, maxVal = 15f, zeroSnapBand = 0.28f),
            0.001f
        )
    }

    @Test
    fun directTapPositionMapsEdgesAndCenterAccurately() {
        // Track width 356px, thumb width 56px => usable span 300px, thumb center moves [28..328].
        assertEquals(-5f, VernierDragMath.positionToRaw(0f, 56f, 356f, -5f, 5f), 0.001f)
        assertEquals(-5f, VernierDragMath.positionToRaw(28f, 56f, 356f, -5f, 5f), 0.001f)
        assertEquals(0f, VernierDragMath.positionToRaw(178f, 56f, 356f, -5f, 5f), 0.001f)
        assertEquals(5f, VernierDragMath.positionToRaw(328f, 56f, 356f, -5f, 5f), 0.001f)
        assertEquals(5f, VernierDragMath.positionToRaw(400f, 56f, 356f, -5f, 5f), 0.001f)
    }
}
