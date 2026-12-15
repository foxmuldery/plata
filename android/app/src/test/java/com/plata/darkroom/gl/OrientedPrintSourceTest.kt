package com.plata.darkroom.gl

import com.plata.darkroom.model.PrintCropAspect
import com.plata.darkroom.model.PrintCropTransform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

class OrientedPrintSourceTest {
    @Test fun reusesOnlyMatchingPixelsRegardlessOfFineCrop() {
        val original = Any()
        val rotated = Any()
        val crop = PrintCropTransform(quarterTurns = -1, isFlippedHorizontal = true)
        var calls = 0
        val cached = OrientedPrintSource(original, 7, crop) { input, turns, flipped ->
            calls++
            assertSame(original, input)
            assertEquals(3, turns)
            assertEquals(true, flipped)
            rotated
        }
        val fine = crop.copy(quarterTurns = 3, aspect = PrintCropAspect.THREE_TWO,
            cropZoom = 1.2f, straightenDegrees = 4f, cropPanX = 0.02f)
        assertSame(rotated, cached.matching(original, 7, fine))
        assertNull(cached.matching(Any(), 7, crop))
        assertNull(cached.matching(original, 8, crop))
        assertNull(cached.matching(original, 7, crop.copy(quarterTurns = 0)))
        assertNull(cached.matching(original, 7, crop.copy(isFlippedHorizontal = false)))
        assertEquals(1, calls)
    }
}
