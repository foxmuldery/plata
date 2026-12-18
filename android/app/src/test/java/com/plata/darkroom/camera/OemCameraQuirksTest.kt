package com.plata.darkroom.camera

import com.plata.darkroom.model.CaptureSourceMode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OemCameraQuirksTest {

    @Test
    fun alignToHalSwitchThreshold_handlesPixelSonyOppoSamsungAndPreservesVivoX200Ultra() {
        // Pixel 11 Pro (106mm/24mm = 4.42x) & Pixel 8/9/10 Pro (4.57x) -> 5.0x
        assertEquals(5.0f, OemCameraQuirks.alignToHalSwitchThreshold("Google", 4.39f), 0.001f)
        assertEquals(5.0f, OemCameraQuirks.alignToHalSwitchThreshold("Google", 4.57f), 0.001f)

        // Sony Xperia 1 V/VI/VII 85mm periscope (3.54x -> 3.68x HAL step)
        assertEquals(3.68f, OemCameraQuirks.alignToHalSwitchThreshold("Sony", 3.54f), 0.001f)

        // OPPO Find X7 Ultra 65mm (2.84x -> 3.0x) and 135mm (5.87x -> 6.0x)
        assertEquals(3.0f, OemCameraQuirks.alignToHalSwitchThreshold("OPPO", 2.84f), 0.001f)
        assertEquals(6.0f, OemCameraQuirks.alignToHalSwitchThreshold("OPPO", 5.87f), 0.001f)

        // Samsung 3x / 5x / 10x
        assertEquals(3.0f, OemCameraQuirks.alignToHalSwitchThreshold("samsung", 2.77f), 0.001f)
        assertEquals(5.0f, OemCameraQuirks.alignToHalSwitchThreshold("samsung", 4.88f), 0.001f)
        assertEquals(10.0f, OemCameraQuirks.alignToHalSwitchThreshold("samsung", 9.80f), 0.001f)

        // vivo X200 Ultra (35mm main + 85mm 2.43x periscope) & X100U (3.71x) & Xiaomi 15U (4.30x) MUST NOT distort!
        assertEquals(2.43f, OemCameraQuirks.alignToHalSwitchThreshold("vivo", 2.43f), 0.001f)
        assertEquals(3.71f, OemCameraQuirks.alignToHalSwitchThreshold("vivo", 3.71f), 0.001f)
        assertEquals(4.30f, OemCameraQuirks.alignToHalSwitchThreshold("Xiaomi", 4.30f), 0.001f)
    }

    @Test
    fun vivoX200Ultra_35mmMainAnd85mmTele_buildsCleanNativeStops() {
        val lenses = listOf(
            Camera2Controller.Companion.PhysicalLensSpec("2", 14.0f),
            Camera2Controller.Companion.PhysicalLensSpec("3", 35.0f),
            Camera2Controller.Companion.PhysicalLensSpec("4", 85.0f)
        )
        val (nativeStops, _, _) = Camera2Controller.buildAdaptiveFocalStopsPure(
            minZ = 0.40f,
            maxZ = 10.0f,
            physicalLenses = lenses,
            manufacturer = "vivo"
        )
        val main = nativeStops.first { it.lensTag == "1×" }
        assertEquals(35, main.mm)
        val tele = nativeStops.first { it.zoomRatio > 1.5f }
        assertEquals(85f / 35f, tele.zoomRatio, 0.02f)
        assertEquals("2.4×", tele.lensTag)
    }

    @Test
    fun golden43JpegSelector_prefersPixel4080x3072_unionsHighRes16MP_andBlocksUnbinnedOom() {
        // Google Pixel: 4080x3072 (r=1.3281) beats 4032x3024 (r=1.3333) and rejects 8160x6144 50MP
        val pixelPicked = OemCameraQuirks.selectGolden43JpegDimensions(
            regularSizes = listOf(8160 to 6144, 4080 to 3072, 4032 to 3024, 2048 to 1536, 1600 to 1200)
        )
        assertEquals(4080 to 3072, pixelPicked)

        // Realme/OPPO 64MP 4-in-1 16MP hidden in highResSizes beats regular 3264x2448
        val realmePicked = OemCameraQuirks.selectGolden43JpegDimensions(
            regularSizes = listOf(3264 to 2448, 2048 to 1536),
            highResSizes = listOf(4624 to 3468)
        )
        assertEquals(4624 to 3468, realmePicked)

        // Redmi Note 9 Pro (joyeuse) corrupted 9280x6944 filtered out
        val redmiPicked = OemCameraQuirks.selectGolden43JpegDimensions(
            regularSizes = listOf(9280 to 6944, 4624 to 3468, 3264 to 2448),
            deviceName = "joyeuse"
        )
        assertEquals(4624 to 3468, redmiPicked)

        // 8MP ultrawide falls back to Tier 2 [2400..3399] cleanly without dropping to 1600x1200
        val uwPicked = OemCameraQuirks.selectGolden43JpegDimensions(
            regularSizes = listOf(3264 to 2448, 2048 to 1536, 1600 to 1200)
        )
        assertEquals(3264 to 2448, uwPicked)
    }

    @Test
    fun safe43PreviewSelector_avoids1920x1440FreezeQuirk() {
        val picked = OemCameraQuirks.selectSafe43PreviewDimensions(
            listOf(4080 to 3072, 1920 to 1440, 1600 to 1200, 1440 to 1080, 1280 to 960)
        )
        assertEquals(1600 to 1200, picked)
    }

    @Test
    fun filterAndClusterOpticalLenses_stripsPixelVirtualISZNodesAnd2MPFillers() {
        val raw = listOf(
            // Ultrawide
            OemCameraQuirks.RawPhysicalLensCandidate("2", 2.2f, 23.5f, 48_000_000L, 10f, 13.0f, true),
            // Main 24mm parent
            OemCameraQuirks.RawPhysicalLensCandidate("3", 6.9f, 72.0f, 50_000_000L, 10f, 24.0f, true),
            // Pixel virtual 2x ISZ crop of main (identical focal 6.9mm, quarter sensor area -> MUST BE STRIPPED!)
            OemCameraQuirks.RawPhysicalLensCandidate("5", 6.9f, 18.0f, 12_500_000L, 10f, 48.0f, true),
            // 5x Periscope parent
            OemCameraQuirks.RawPhysicalLensCandidate("4", 18.0f, 23.5f, 48_000_000L, 2.5f, 110.0f, true),
            // Pixel virtual 10x ISZ crop of periscope (identical focal 18.0mm -> MUST BE STRIPPED!)
            OemCameraQuirks.RawPhysicalLensCandidate("6", 18.0f, 5.9f, 12_000_000L, 2.5f, 220.0f, true),
            // Fake 2MP macro filler
            OemCameraQuirks.RawPhysicalLensCandidate("7", 1.7f, 4.0f, 1_920_000L, 0f, 26.0f, true),
            // Auxiliary monochrome sensor
            OemCameraQuirks.RawPhysicalLensCandidate("8", 4.0f, 10.0f, 12_000_000L, 5f, 32.0f, false)
        )
        val cleaned = OemCameraQuirks.filterAndClusterOpticalLenses(raw)
        assertEquals(listOf("2", "3", "4"), cleaned.map { it.id })
    }

    @Test
    fun oplusSimultaneousRawBan_andZoomAwareJpegQuality_andExcludedPhysicalStreamTable() {
        // OPPO / OnePlus / Realme forbid simultaneous Preview + RAW + JPEG even in FORCE_RAW
        assertFalse(
            Camera2Controller.shouldConfigureRawStreamInSession(
                isRawSupported = true,
                saveRawDngToGallery = true,
                captureSourceMode = CaptureSourceMode.FORCE_RAW,
                isLogicalMultiCamera = true,
                manufacturer = "OnePlus"
            )
        )
        assertTrue(
            Camera2Controller.shouldConfigureRawStreamInSession(
                isRawSupported = true,
                saveRawDngToGallery = true,
                captureSourceMode = CaptureSourceMode.FORCE_RAW,
                isLogicalMultiCamera = true,
                manufacturer = "Google"
            )
        )

        // Zoom > 1.01x -> JPEG_QUALITY 100; 1.0x -> 97
        assertEquals(97.toByte(), OemCameraQuirks.stillCaptureJpegQuality(1.0f))
        assertEquals(100.toByte(), OemCameraQuirks.stillCaptureJpegQuality(2.0f))

        // CameraX ExcludePhysicalCameraIdQuirk table
        assertTrue(OemCameraQuirks.isPhysicalStreamExcluded("SM-S938B", "2"))
        assertTrue(OemCameraQuirks.isPhysicalStreamExcluded("25010PN30C", "4"))
        assertFalse(OemCameraQuirks.isPhysicalStreamExcluded("Pixel 11 Pro Fold", "4"))
    }
}
