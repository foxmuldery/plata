package com.plata.darkroom.camera

import com.plata.darkroom.model.EaselAspectRatio
import org.junit.Assert.assertEquals
import org.junit.Test

class LandscapeCaptureOrientationTest {

    @Test
    fun aspectRatio_flipsPortraitFormatsOnlyWhenUiIsLandscape_respectingOrientationLock() {
        // Landscape UI (unlocked & rotated to landscape): flips 3:4 -> 4:3, 2:3 -> 3:2
        assertEquals(EaselAspectRatio.RATIO_4_3, EaselAspectRatio.RATIO_3_4.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_3_2, EaselAspectRatio.RATIO_2_3.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_4_3, EaselAspectRatio.RATIO_4_3.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_3_2, EaselAspectRatio.RATIO_3_2.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_1_1, EaselAspectRatio.RATIO_1_1.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_16_9, EaselAspectRatio.RATIO_16_9.orientedForLandscape(true))

        // Portrait UI (including when system or in-app Portrait Lock is enabled): strictly stays portrait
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
    fun aspectRatio_cyclesWithoutDuplicateLabelsInLandscape_andReturnsToPortraitCleanly() {
        // Cycling in landscape stores canonical portrait-paired bases so returning to portrait
        // never leaves the viewfinder stuck in horizontal 4:3 or 3:2.
        val step1 = EaselAspectRatio.RATIO_3_4.nextForOrientation(true)
        assertEquals(EaselAspectRatio.RATIO_2_3, step1)
        assertEquals(EaselAspectRatio.RATIO_3_2, step1.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_2_3, step1.orientedForLandscape(false))

        val step2 = step1.nextForOrientation(true)
        assertEquals(EaselAspectRatio.RATIO_1_1, step2)

        val step3 = step2.nextForOrientation(true)
        assertEquals(EaselAspectRatio.RATIO_16_9, step3)

        val step4 = step3.nextForOrientation(true)
        assertEquals(EaselAspectRatio.RATIO_3_4, step4)
        assertEquals(EaselAspectRatio.RATIO_4_3, step4.orientedForLandscape(true))
        assertEquals(EaselAspectRatio.RATIO_3_4, step4.orientedForLandscape(false))

        // Starting from an already-landscape value (e.g. RATIO_4_3) also normalizes cleanly
        assertEquals(EaselAspectRatio.RATIO_2_3, EaselAspectRatio.RATIO_4_3.nextForOrientation(true))
        assertEquals(EaselAspectRatio.RATIO_1_1, EaselAspectRatio.RATIO_3_2.nextForOrientation(true))

        // Portrait cycling remains unchanged so users can still explicitly choose any format
        assertEquals(EaselAspectRatio.RATIO_2_3, EaselAspectRatio.RATIO_3_4.nextForOrientation(false))
    }
}
