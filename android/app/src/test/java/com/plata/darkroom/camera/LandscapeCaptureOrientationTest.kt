package com.plata.darkroom.camera

import com.plata.darkroom.model.EaselAspectRatio
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LandscapeCaptureOrientationTest {

    @Test
    fun aspectRatio_flipsPortraitFormatsInLandscape_andPreservesSquareAndWide() {
        assertEquals(EaselAspectRatio.RATIO_4_3, EaselAspectRatio.RATIO_3_4.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_3_2, EaselAspectRatio.RATIO_2_3.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_4_3, EaselAspectRatio.RATIO_4_3.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_3_2, EaselAspectRatio.RATIO_3_2.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_1_1, EaselAspectRatio.RATIO_1_1.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_16_9, EaselAspectRatio.RATIO_16_9.orientedForLandscape(true))

        // Portrait keeps explicit choice untouched
        assertEquals(EaselAspectRatio.RATIO_3_4, EaselAspectRatio.RATIO_3_4.orientedForLandscape(false))
        assertEquals(EaselAspectRatio.RATIO_2_3, EaselAspectRatio.RATIO_2_3.orientedForLandscape(false))
        assertEquals(EaselAspectRatio.RATIO_4_3, EaselAspectRatio.RATIO_4_3.orientedForLandscape(false))
    }

    @Test
    fun aspectRatio_alignsToLoadedNegativeDimensions_withoutDistortingSquareOrWide() {
        assertEquals(EaselAspectRatio.RATIO_4_3, EaselAspectRatio.RATIO_3_4.orientedForDimensions(4080, 3072))
        assertEquals(EaselAspectRatio.RATIO_3_2, EaselAspectRatio.RATIO_2_3.orientedForDimensions(4080, 3072))
        assertEquals(EaselAspectRatio.RATIO_3_4, EaselAspectRatio.RATIO_4_3.orientedForDimensions(3072, 4080))
        assertEquals(EaselAspectRatio.RATIO_2_3, EaselAspectRatio.RATIO_3_2.orientedForDimensions(3072, 4080))
        assertEquals(EaselAspectRatio.RATIO_1_1, EaselAspectRatio.RATIO_1_1.orientedForDimensions(4080, 3072))
        assertEquals(EaselAspectRatio.RATIO_16_9, EaselAspectRatio.RATIO_16_9.orientedForDimensions(3072, 4080))
    }

    @Test
    fun aspectRatio_cyclesWithoutDuplicateLabelsInLandscape() {
        assertEquals(EaselAspectRatio.RATIO_3_2, EaselAspectRatio.RATIO_3_4.nextForOrientation(true))
        assertEquals(EaselAspectRatio.RATIO_1_1, EaselAspectRatio.RATIO_3_2.nextForOrientation(true))
        assertEquals(EaselAspectRatio.RATIO_16_9, EaselAspectRatio.RATIO_1_1.nextForOrientation(true))
        assertEquals(EaselAspectRatio.RATIO_4_3, EaselAspectRatio.RATIO_16_9.nextForOrientation(true))
        assertEquals(EaselAspectRatio.RATIO_2_3, EaselAspectRatio.RATIO_3_4.nextForOrientation(false))
    }

    @Test
    fun quantizeGravityToDisplayRotation_mapsCardinalsWithHysteresisAndFlatGuard() {
        // Portrait upright -> Surface.ROTATION_0 (0)
        assertEquals(0, Camera2Controller.quantizeGravityToDisplayRotation(0, 90))
        assertEquals(0, Camera2Controller.quantizeGravityToDisplayRotation(355, 90))
        assertEquals(0, Camera2Controller.quantizeGravityToDisplayRotation(20, 90))

        // Top left (OrientationEventListener 270°) -> Surface.ROTATION_90 (90)
        assertEquals(90, Camera2Controller.quantizeGravityToDisplayRotation(270, 0))
        assertEquals(90, Camera2Controller.quantizeGravityToDisplayRotation(250, 0))

        // Top right (OrientationEventListener 90°) -> Surface.ROTATION_270 (270)
        assertEquals(270, Camera2Controller.quantizeGravityToDisplayRotation(90, 0))
        assertEquals(270, Camera2Controller.quantizeGravityToDisplayRotation(110, 0))

        // Upside down -> Surface.ROTATION_180 (180)
        assertEquals(180, Camera2Controller.quantizeGravityToDisplayRotation(180, 0))

        // Flat on table (-1) or diagonal dead zones preserve current rotation
        assertEquals(90, Camera2Controller.quantizeGravityToDisplayRotation(-1, 90))
        assertEquals(0, Camera2Controller.quantizeGravityToDisplayRotation(45, 0))
        assertEquals(90, Camera2Controller.quantizeGravityToDisplayRotation(315, 90))
    }

    @Test
    fun physicalLandscapeCapture_handlesAutoRotatePortraitLockAndLandscapeTablets() {
        // Portrait-natural phone, Auto-Rotate ON, rotated sideways
        assertTrue(Camera2Controller.isPhysicalLandscapeCapture(isUiLandscape = true, displayRotationDeg = 90, captureRotationDeg = 90))
        // Portrait-natural phone, Portrait Lock ON (UI stays portrait 0°), physically held sideways (90° or 270°)
        assertTrue(Camera2Controller.isPhysicalLandscapeCapture(isUiLandscape = false, displayRotationDeg = 0, captureRotationDeg = 90))
        assertTrue(Camera2Controller.isPhysicalLandscapeCapture(isUiLandscape = false, displayRotationDeg = 0, captureRotationDeg = 270))
        // Portrait-natural phone held upright
        assertFalse(Camera2Controller.isPhysicalLandscapeCapture(isUiLandscape = false, displayRotationDeg = 0, captureRotationDeg = 0))
        // Landscape-natural tablet/Fold rotated to portrait with Auto-Rotate ON
        assertFalse(Camera2Controller.isPhysicalLandscapeCapture(isUiLandscape = false, displayRotationDeg = 90, captureRotationDeg = 90))
        // Landscape-natural tablet/Fold locked landscape (0°), physically held portrait (90°)
        assertFalse(Camera2Controller.isPhysicalLandscapeCapture(isUiLandscape = true, displayRotationDeg = 0, captureRotationDeg = 90))
    }
}
