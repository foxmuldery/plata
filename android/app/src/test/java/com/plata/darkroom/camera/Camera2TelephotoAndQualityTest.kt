package com.plata.darkroom.camera

import com.plata.darkroom.model.CaptureSourceMode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Unit tests for Android Camera2 telephoto detection, HAL optical switch threshold snapping,
 * 12MP capture stream selection, and logical multi-camera RAW stream gating
 * (verified against Google Pixel Pro Fold / Pixel Pro & Samsung Ultra hardware profiles).
 */
class Camera2TelephotoAndQualityTest {

    @Test
    fun pixelProFold5xPeriscopeSnapsZoomRatioToHardware5xSwitchThreshold() {
        // Google Pixel Pro Fold realistic sensor geometry:
        // Ultrawide ~13.6mm, Wide 1x ~24.5mm, 5x periscope ~112mm (raw ratio 4.57x < 5.0x HAL switch point!)
        val uwEq = Camera2Controller.computeEquivalent35mm(1.65f, 4.2f, 3.15f)
        val wideEq = Camera2Controller.computeEquivalent35mm(4.53f, 6.4f, 4.8f)
        val teleEq = Camera2Controller.computeEquivalent35mm(14.7f, 4.54f, 3.42f)

        assertTrue("Expected ultrawide ~13-14mm, got $uwEq", uwEq in 12.5f..15.0f)
        assertTrue("Expected wide ~24-25mm, got $wideEq", wideEq in 23.5f..26.0f)
        assertTrue("Expected 5x tele ~110-115mm, got $teleEq", teleEq in 108f..118f)

        val specs = listOf(
            Camera2Controller.Companion.PhysicalLensSpec("2", uwEq),
            Camera2Controller.Companion.PhysicalLensSpec("3", wideEq),
            Camera2Controller.Companion.PhysicalLensSpec("4", teleEq),
        )
        val (nativeStops, classicStops, summary) = Camera2Controller.buildAdaptiveFocalStopsPure(
            minZ = 0.5f,
            maxZ = 20.0f,
            physicalLenses = specs
        )

        val teleNative = nativeStops.firstOrNull { it.mm >= 100 }
        assertNotNull("Pixel 5x periscope must be discovered in nativeStops: $nativeStops", teleNative)
        assertEquals("5×", teleNative!!.lensTag)
        assertTrue(
            "Pixel 5x telephoto zoomRatio MUST be >= 5.0f so Pixel HAL switches to physical periscope (was ${teleNative.zoomRatio})",
            teleNative.zoomRatio >= 5.0f
        )
        assertTrue("Telephoto stop must be marked native optical", teleNative.isNativeOptical)
        assertTrue("Summary must report 5× telephoto: $summary", summary.contains("5×"))
        assertTrue("Classic stops must include the native 5× telephoto", classicStops.any { it.isNativeOptical && it.zoomRatio >= 5.0f })
    }

    @Test
    fun samsungUltraDualTelephotosPreservesBoth3xAnd10xAboveHardwareThresholds() {
        // S22 Ultra / multi-telephoto profile: 13mm UW, 24mm Wide, 70mm 3x (raw 2.91x), 230mm 10x (raw 9.58x)
        val (nativeStops, _, _) = Camera2Controller.buildAdaptiveFocalStopsPure(
            minZ = 0.6f,
            maxZ = 100.0f,
            physicalLenses = listOf(13, 24, 70, 230).mapIndexed { i, mm ->
                Camera2Controller.Companion.PhysicalLensSpec("s$i", mm.toFloat())
            }
        )
        val tele3x = nativeStops.firstOrNull { it.lensTag == "3×" }
        val tele10x = nativeStops.firstOrNull { it.lensTag == "10×" }
        assertNotNull("Expected 3× optical telephoto in $nativeStops", tele3x)
        assertNotNull("Expected 10× optical telephoto in $nativeStops", tele10x)
        assertTrue("3× optical stop must be >= 3.0f to engage 3× lens", tele3x!!.zoomRatio >= 3.0f)
        assertTrue("10× optical stop must be >= 10.0f to engage 10× lens", tele10x!!.zoomRatio >= 10.0f)
    }

    @Test
    fun activeArrayCropScalesEquivalentFocalLengthAccurately() {
        val fullSensor = Camera2Controller.computeEquivalent35mm(
            focalLengthMm = 6.81f,
            sensorWidthMm = 8.19f,
            sensorHeightMm = 6.14f,
            activeArrayWidth = 4080,
            activeArrayHeight = 3072,
            pixelArrayWidth = 4080,
            pixelArrayHeight = 3072
        )
        val croppedSensor = Camera2Controller.computeEquivalent35mm(
            focalLengthMm = 6.81f,
            sensorWidthMm = 8.19f,
            sensorHeightMm = 6.14f,
            activeArrayWidth = 3264,
            activeArrayHeight = 2448,
            pixelArrayWidth = 4080,
            pixelArrayHeight = 3072
        )
        assertTrue("Cropped active array must yield longer equivalent focal length ($croppedSensor > $fullSensor)", croppedSensor > fullSensor * 1.2f)
    }

    @Test
    fun chooseOptimalSizeSelectsPixelNative12MpInsteadOfFallingBackTo2Mp() {
        // Google Pixel StreamConfigurationMap typical 4:3 JPEG list (no 3264x2448 8MP entry!)
        val pixelJpegSizes = listOf(
            4080 to 3072, // 12.5MP native
            2048 to 1536, // 3.1MP
            1600 to 1200, // 1.9MP
            1280 to 960,
            4080 to 2296, // 16:9
        )
        val (w, h) = Camera2Controller.chooseOptimalDimensionsPure(pixelJpegSizes, maxWidth = 4200, maxHeight = 3200)
        assertEquals(4080, w)
        assertEquals(3072, h)
    }

    @Test
    fun logicalMultiCameraDoesNotLockSessionWithRawStreamInAutoRawMode() {
        // Logical multi-camera (Pixel Pro Fold / S-Ultra): keep session pure JPEG+Preview in AUTO_RAW
        // so HAL runs full HDR+, Super Res Zoom, and physical telephoto switching
        assertFalse(
            Camera2Controller.shouldConfigureRawStreamInSession(
                isRawSupported = true,
                saveRawDngToGallery = true,
                captureSourceMode = CaptureSourceMode.AUTO_RAW,
                isLogicalMultiCamera = true
            )
        )
        // Explicit FORCE_RAW still configures RAW stream
        assertTrue(
            Camera2Controller.shouldConfigureRawStreamInSession(
                isRawSupported = true,
                saveRawDngToGallery = true,
                captureSourceMode = CaptureSourceMode.FORCE_RAW,
                isLogicalMultiCamera = true
            )
        )
        // Single-camera flagship keeps AUTO_RAW enabled
        assertTrue(
            Camera2Controller.shouldConfigureRawStreamInSession(
                isRawSupported = true,
                saveRawDngToGallery = true,
                captureSourceMode = CaptureSourceMode.AUTO_RAW,
                isLogicalMultiCamera = false
            )
        )
    }

    @Test
    fun zoomedAndTelephotoShotsOnLogicalMultiCameraAlwaysBypassRawTarget() {
        assertTrue(Camera2Controller.shouldUseRawForShotContext(isLogicalMultiCamera = true, activeZoomRatio = 1.0f, quickSnapEnabled = false))
        assertFalse(Camera2Controller.shouldUseRawForShotContext(isLogicalMultiCamera = true, activeZoomRatio = 5.0f, quickSnapEnabled = false))
        assertFalse(Camera2Controller.shouldUseRawForShotContext(isLogicalMultiCamera = true, activeZoomRatio = 0.5f, quickSnapEnabled = false))
        assertFalse(Camera2Controller.shouldUseRawForShotContext(isLogicalMultiCamera = true, activeZoomRatio = 1.0f, quickSnapEnabled = true))
    }

    @Test
    fun oppoFindX6ProHiddenPeriscopeUnlocksDigital75mmWithoutFakeRedDot() {
        // Real OPPO PGEM10 ColorOS Camera2 diagnostic profile:
        // Logical "0" reports zoom=[0.60..10.00], phys=[3:14.8mm, 2:22.9mm] (65mm periscope hidden).
        val (nativeStops, classicStops, _) = Camera2Controller.buildAdaptiveFocalStopsPure(
            minZ = 0.6f,
            maxZ = 10.0f,
            physicalLenses = listOf(
                Camera2Controller.Companion.PhysicalLensSpec("3", 14.8f),
                Camera2Controller.Companion.PhysicalLensSpec("2", 22.9f)
            ),
            manufacturer = "OPPO"
        )

        // Rule 1: Native stops must strictly reflect verified physical lenses (NO fake red dot!).
        assertEquals(listOf(15, 23), nativeStops.map { it.mm })
        assertTrue(nativeStops.all { it.isNativeOptical && it.openCameraId == null })

        // Rule 1: Classic stops unlock 75mm (OEM-aligned >=3.0x, digital gray) for maxZ >= 6.0x flagships.
        val tele75 = classicStops.firstOrNull { it.mm == 75 }
        assertNotNull("Expected 75mm stop unlocked on high-zoom ColorOS flagship: $classicStops", tele75)
        assertFalse("Hidden-telephoto 75mm stop must NOT fake a native optical red dot", tele75!!.isNativeOptical)
        assertTrue("75mm zoom ratio must be >= 3.0x so OEM HAL can route to 3x lens if supported (was ${tele75.zoomRatio})", tele75.zoomRatio >= 3.0f)
        assertEquals(null, tele75.openCameraId)
    }

    @Test
    fun budgetSingleRearPhoneDoesNotUnlockDigital75mm() {
        val (_, classicStops, _) = Camera2Controller.buildAdaptiveFocalStopsPure(
            minZ = 1.0f,
            maxZ = 4.0f,
            physicalLenses = listOf(Camera2Controller.Companion.PhysicalLensSpec("0", 24.0f)),
            manufacturer = "Redmi"
        )
        assertFalse("Budget 4x-cap phone without optical tele must NOT show 75mm: $classicStops", classicStops.any { it.mm >= 75 })
    }

    @Test
    fun standaloneTopLevelTelephotoEmitsOpenCameraIdAndNativeRedDot() {
        // Sony Xperia / standalone top-level telephoto exposed in cameraIdList ("2": 85mm) outside logical "0"
        val (nativeStops, classicStops, _) = Camera2Controller.buildAdaptiveFocalStopsPure(
            minZ = 1.0f,
            maxZ = 12.0f,
            physicalLenses = listOf(
                Camera2Controller.Companion.PhysicalLensSpec("0", 24.0f, isStandaloneTopLevel = false),
                Camera2Controller.Companion.PhysicalLensSpec("2", 85.0f, isStandaloneTopLevel = true)
            ),
            manufacturer = "Sony"
        )

        val nativeTele = nativeStops.firstOrNull { it.mm == 85 }
        assertNotNull("Standalone top-level 85mm tele must appear in nativeStops: $nativeStops", nativeTele)
        assertEquals("2", nativeTele!!.openCameraId)
        assertEquals(1.0f, nativeTele.zoomRatio, 0.001f)
        assertTrue(nativeTele.isNativeOptical)

        val classicTele = classicStops.firstOrNull { it.mm == 85 }
        assertNotNull("Standalone top-level 85mm tele must appear in classicStops: $classicStops", classicTele)
        assertEquals("2", classicTele!!.openCameraId)
        assertEquals(1.0f, classicTele.zoomRatio, 0.001f)
        assertTrue(classicTele.isNativeOptical)
    }

    @Test
    fun vivoX200Ultra35mmMainAnd85mmTelePreservesTrueEquivalentFocalLengths() {
        val (nativeStops, _, _) = Camera2Controller.buildAdaptiveFocalStopsPure(
            minZ = 0.5f,
            maxZ = 10.0f,
            physicalLenses = listOf(
                Camera2Controller.Companion.PhysicalLensSpec("uw", 14.0f),
                Camera2Controller.Companion.PhysicalLensSpec("main", 35.0f),
                Camera2Controller.Companion.PhysicalLensSpec("tele", 85.0f)
            ),
            manufacturer = "vivo"
        )
        val main = nativeStops.firstOrNull { it.lensTag == "1×" }
        val tele = nativeStops.firstOrNull { it.mm >= 80 }
        assertNotNull("Expected 35mm 1x main lens in $nativeStops", main)
        assertEquals(35, main!!.mm)
        assertNotNull("Expected 85mm optical tele in $nativeStops", tele)
        assertTrue("vivo 85mm tele must be native optical", tele!!.isNativeOptical)
        assertTrue("vivo 85mm / 35mm optical ratio should be ~2.4x (was ${tele.zoomRatio})", tele.zoomRatio in 2.3f..3.0f)
    }
}
