package com.plata.darkroom.model

import com.plata.darkroom.ui.camera.RangefinderOptics
import org.junit.Assert.assertEquals
import org.junit.Test

class RangefinderFramingTest {
    private fun stop(mm: Int, native: Boolean = true) = AdaptiveFocalStop("$mm", mm, 1f, "", native)

    @Test fun opticalReflectionsAreClampedAndHalvedInLowLight() {
        assertEquals(-1f, RangefinderOptics.tiltUnit(-30f), 0f)
        assertEquals(0.5f, RangefinderOptics.tiltUnit(4f), 0f)
        assertEquals(1f, RangefinderOptics.tiltUnit(30f), 0f)
        assertEquals(0f, RangefinderOptics.tiltUnit(Float.NaN), 0f)
        assertEquals(1f, RangefinderOptics.reflectionGain(null), 0f)
        assertEquals(0.5f, RangefinderOptics.reflectionGain(0f), 0f)
        assertEquals(0.75f, RangefinderOptics.reflectionGain(5.5f), 0f)
        assertEquals(1f, RangefinderOptics.reflectionGain(10f), 0f)
    }

    @Test fun choosesClosestStrictlyWiderPhysicalLens() {
        val native = listOf(stop(52), stop(13), stop(26), stop(30, false))
        assertEquals(26, RangefinderFraming.lens(stop(35), native).mm)
        assertEquals(26, RangefinderFraming.lens(stop(52), native).mm)
        assertEquals(52, RangefinderFraming.lens(stop(85), native).mm)
        assertEquals(13, RangefinderFraming.lens(stop(13), native).mm)
    }

    @Test fun centersFrameInPortraitAndLandscape() {
        val p = RangefinderFraming.frame(900f, 1200f, 1f, 0.5f)
        assertEquals(RangefinderFraming.Frame(225f, 375f, 450f, 450f), p)
        val l = RangefinderFraming.frame(1200f, 900f, 16f / 9f, 0.5f)
        assertEquals(300f, l.x, 0.01f)
        assertEquals(281.25f, l.y, 0.01f)
        assertEquals(600f, l.width, 0.01f)
        assertEquals(337.5f, l.height, 0.01f)
    }
}
