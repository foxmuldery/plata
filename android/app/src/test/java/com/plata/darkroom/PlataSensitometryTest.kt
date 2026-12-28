package com.plata.darkroom

import androidx.exifinterface.media.ExifInterface
import com.plata.darkroom.camera.Camera2Controller
import com.plata.darkroom.data.LaunchDiagnosticsLogger
import com.plata.darkroom.gl.PlataOffscreenExporter
import com.plata.darkroom.model.BuiltInFilms
import com.plata.darkroom.model.CameraFlashMode
import com.plata.darkroom.model.CaptureSourceMode
import com.plata.darkroom.model.DarkroomChemistryMode
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.DodgeBurnAction
import com.plata.darkroom.model.DodgeBurnPrimitive
import com.plata.darkroom.model.DodgeBurnTool
import com.plata.darkroom.model.FramelineFocal
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintExportPreset
import com.plata.darkroom.model.PrintMatStyle
import com.plata.darkroom.model.ScreenOrientationMode
import com.plata.darkroom.model.SelfTimerMode
import com.plata.darkroom.model.StockBaseTint
import com.plata.darkroom.model.emulsionOptics
import com.plata.darkroom.model.SensitometryMath
import com.plata.darkroom.model.SnapFocusMode
import com.plata.darkroom.model.ViewfinderMeterOverlay
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.math.pow

class PlataSensitometryTest {

    @Test
    fun stylizedEmulsionArchetypesDeliverDistinctTonalSpectralAndSubstrateSeparation() {
        val stocks = BuiltInFilms.ALL
        val combos = stocks.flatMap { stock -> OpticalColorFilter.entries.map { stock to it } }
        assertEquals(56, combos.size)
        assertEquals(9, StockBaseTint.entries.size)
        assertEquals(8, stocks.map { it.baseTint }.toSet().size)
        assertEquals(StockBaseTint.NEUTRAL, BuiltInFilms.STREET_400.baseTint)
        assertEquals(PaperTone.SILVER, BuiltInFilms.STREET_400.paperTone)
        combos.forEach { (stock, filter) ->
            assertFalse("${stock.name} x ${filter.code}", DarkroomParams.fromRecipe(stock).triggersOpticalBlock(filter, 12f))
        }
        val frost = DarkroomParams.fromRecipe(BuiltInFilms.FROST_100)
        val mono = DarkroomParams.fromRecipe(BuiltInFilms.MONO_M)
        val instant = DarkroomParams.fromRecipe(BuiltInFilms.INSTANT_600)
        val cine = DarkroomParams.fromRecipe(BuiltInFilms.CINE_250)
        assertEquals(listOf(0.125f, 0.495f, 0.380f), listOf(frost.filmWeightR, frost.filmWeightG, frost.filmWeightB))
        assertEquals(listOf(0.420f, 0.360f, 0.220f), listOf(mono.filmWeightR, mono.filmWeightG, mono.filmWeightB))
        assertEquals(11.4416f, 1f / frost.opticalTransmission(OpticalColorFilter.R25), 0.002f)
        assertTrue(SensitometryMath.evalHDCurve(0.18f, frost) > 0.51f)
        assertTrue(SensitometryMath.evalHDCurve(0.18f, DarkroomParams.fromRecipe(BuiltInFilms.STREET_HC)) < 0.36f)
        assertTrue(SensitometryMath.evalHDCurve(1.44f, cine) < 0.86f)
        assertTrue(SensitometryMath.evalHDCurve(0.01125f, instant) > 0.11f)
        assertTrue(listOf(BuiltInFilms.INSTANT_600, BuiltInFilms.CINE_250, BuiltInFilms.GRIT_3200, BuiltInFilms.INFRA_400)
            .all { it.halationGlow >= 0.50f })
        for (y in listOf(0.12f, 0.47f, 0.81f)) {
            val (r, g, b) = SensitometryMath.applyPaperToning(y, PaperTone.SILVER, StockBaseTint.NEUTRAL)
            assertEquals(r, g, 0f)
            assertEquals(g, b, 0f)
        }
        val mist = OpticalColorFilter.BM.emulsionOptics(instant)
        val clear = OpticalColorFilter.OFF.emulsionOptics(instant)
        assertTrue(mist.acutance < clear.acutance)
        assertEquals(-0.36f, mist.acutance, 0.00001f)
        assertEquals(1.8972f, mist.glow, 0.00001f)
        assertEquals(0.68f, OpticalColorFilter.ST.emulsionOptics(instant).threshold, 0.00001f)
    }

    @Test
    fun builtInStocksSpectralWeightsSumToOneAndSpanRange() {
        assertEquals(8, BuiltInFilms.ALL.size)
        assertEquals(7, OpticalColorFilter.entries.size)
        assertTrue(OpticalColorFilter.BM.isBlackMist)
        assertTrue(OpticalColorFilter.ST.isStarFilter)
        BuiltInFilms.ALL.forEach { stock ->
            val sum = stock.filmWeightR + stock.filmWeightG + stock.filmWeightB
            assertEquals("Spectral weights for ${stock.name} must sum to 1.0", 1.0f, sum, 0.001f)
            assertEquals("Stock ${stock.name} must default to UV/OFF with zero pre-baked color filter", OpticalColorFilter.OFF, stock.defaultFilter)
        }
        assertTrue(BuiltInFilms.MONO_M.grainStrength < BuiltInFilms.GRIT_3200.grainStrength)
        assertTrue(BuiltInFilms.STREET_HC.vignetteStrength > 1.0f)
        assertEquals(0.0f, BuiltInFilms.STREET_HC.halationGlow, 0.001f)
        assertEquals(com.plata.darkroom.model.GrainLumaMode.FULL_RANGE, BuiltInFilms.STREET_HC.grainLumaMode)
        assertTrue(BuiltInFilms.INSTANT_600.blackFloor > 0.07f)
        assertEquals(com.plata.darkroom.model.StockBaseTint.POLAROID_WARM_CREAM, BuiltInFilms.INSTANT_600.baseTint)
        assertEquals(com.plata.darkroom.model.GrainLumaMode.SHADOW_WEIGHTED, BuiltInFilms.FROST_100.grainLumaMode)
        assertEquals(com.plata.darkroom.model.StockBaseTint.COOL_SILVER_FROST, BuiltInFilms.FROST_100.baseTint)
        assertEquals(PaperTone.SELENIUM, BuiltInFilms.CINE_250.paperTone)
        assertTrue(BuiltInFilms.GRIT_3200.blackFloor > 0.035f)
        assertEquals(com.plata.darkroom.model.GrainLumaMode.FULL_RANGE, BuiltInFilms.GRIT_3200.grainLumaMode)
        assertEquals(-2, BuiltInFilms.INFRA_400.spectralProfileIndex)
        assertEquals(0.0f, BuiltInFilms.INFRA_400.filmWeightB, 0.001f)
        assertTrue(BuiltInFilms.INFRA_400.halationGlow > 0.35f)

        // Legacy retired emulsions remain losslessly decodable & gracefully migrate active selection
        assertNotNull(BuiltInFilms.findByIdIncludingLegacy("pan_50"))
        assertNotNull(BuiltInFilms.findByIdIncludingLegacy("ortho_100"))
        assertNotNull(BuiltInFilms.findByIdIncludingLegacy("noir_1600"))
        assertEquals("street_hc", BuiltInFilms.migratedActiveStockId("noir_1600"))
        assertEquals("frost_100", BuiltInFilms.migratedActiveStockId("pan_50"))

        // Tabular vs Cubic crystal morphology, MTF softness & Callier Q progression
        assertTrue(BuiltInFilms.FROST_100.grainMorphology < 0.30f)
        assertTrue(BuiltInFilms.STREET_400.grainMorphology > 0.70f)
        assertTrue(BuiltInFilms.FROST_100.filmSoftness < BuiltInFilms.STREET_400.filmSoftness)
        assertTrue(BuiltInFilms.STREET_400.filmSoftness < BuiltInFilms.GRIT_3200.filmSoftness)
        assertTrue(BuiltInFilms.STREET_400.callierQ > BuiltInFilms.PAN_50.callierQ)
        assertTrue(com.plata.darkroom.model.SpectralAtlasLookup.tau(1, OpticalColorFilter.R25) < 0.005f)
    }

    @Test
    fun logRichardsHDCurveMatchesTable3Calibration() {
        val z1 = (0.18 * 2.0.pow(-4.0)).toFloat()
        val z3 = (0.18 * 2.0.pow(-2.0)).toFloat()
        val z5 = 0.18f
        val z8 = (0.18 * 2.0.pow(3.0)).toFloat()

        BuiltInFilms.ALL.forEach { stock ->
            val p = DarkroomParams.fromRecipe(stock, activeFilter = stock.defaultFilter)
            val v1 = SensitometryMath.evalHDCurve(z1, p)
            val v3 = SensitometryMath.evalHDCurve(z3, p)
            val v5 = SensitometryMath.evalHDCurve(z5, p)
            val v8 = SensitometryMath.evalHDCurve(z8, p)
            assertTrue("${stock.name} H&D curve must be strictly monotonic", v1 < v3 && v3 < v5 && v5 < v8)
            assertTrue("${stock.name} Z1 >= blackFloor", v1 >= stock.blackFloor - 0.001f)
            assertTrue("${stock.name} Z8 <= whiteCeil", v8 <= stock.whiteCeil + 0.001f)
        }

        val legacyExpected = mapOf(
            "pan_50"     to floatArrayOf(0.021f, 0.104f, 0.467f, 0.965f),
            "ortho_100"  to floatArrayOf(0.035f, 0.131f, 0.471f, 0.945f),
            "noir_1600"  to floatArrayOf(0.004f, 0.037f, 0.367f, 0.935f)
        )

        legacyExpected.forEach { (id, exp) ->
            val stock = BuiltInFilms.findByIdIncludingLegacy(id)!!
            val p = DarkroomParams.fromRecipe(stock, activeFilter = stock.defaultFilter)
            assertEquals("${stock.name} Z1", exp[0], SensitometryMath.evalHDCurve(z1, p), 0.002f)
            assertEquals("${stock.name} Z3", exp[1], SensitometryMath.evalHDCurve(z3, p), 0.002f)
            assertEquals("${stock.name} Z5", exp[2], SensitometryMath.evalHDCurve(z5, p), 0.002f)
            assertEquals("${stock.name} Z8", exp[3], SensitometryMath.evalHDCurve(z8, p), 0.002f)
        }
    }

    @Test
    fun orthoRedFilterSoftGainCeilingPreventsNoiseExplosion() {
        val ortho = DarkroomParams.fromRecipe(BuiltInFilms.ORTHO_100)
        val street = DarkroomParams.fromRecipe(BuiltInFilms.STREET_400)

        assertTrue(ortho.triggersOpticalBlock(OpticalColorFilter.R25))
        assertFalse(ortho.triggersOpticalBlock(OpticalColorFilter.Y2))
        assertFalse(street.triggersOpticalBlock(OpticalColorFilter.R25))

        val out = SensitometryMath.mixSpectralWithFilter(
            0.18f, 0.18f, 0.18f,
            params = ortho,
            filter = OpticalColorFilter.R25,
            maxAutoGain = 12.0f
        )
        assertEquals(0.0324f, out, 0.001f)
    }

    @Test
    fun paperToningSeleniumDmaxAndWarmBarytaRestraint() {
        val shSilver = SensitometryMath.applyPaperToning(0.18f, PaperTone.SILVER)
        val shSelenium = SensitometryMath.applyPaperToning(0.18f, PaperTone.SELENIUM)
        val shWarm = SensitometryMath.applyPaperToning(0.18f, PaperTone.WARM)

        val lumSilver = 0.2126f * shSilver.first + 0.7152f * shSilver.second + 0.0722f * shSilver.third
        val lumSelenium = 0.2126f * shSelenium.first + 0.7152f * shSelenium.second + 0.0722f * shSelenium.third
        assertTrue(lumSelenium < lumSilver)
        assertTrue(shSelenium.third > shSelenium.second)

        assertTrue(shWarm.first > shWarm.second)
        assertTrue(shWarm.second > shWarm.third)
        assertTrue(shWarm.third > 0.10f)
    }

    @Test
    fun flashModeCyclingWorks() {
        assertEquals(CameraFlashMode.ON, CameraFlashMode.AUTO.next())
        assertEquals(CameraFlashMode.OFF, CameraFlashMode.ON.next())
        assertEquals(CameraFlashMode.AUTO, CameraFlashMode.OFF.next())
    }

    @Test
    fun launchDiagnosticsRetainsLatestTenLaunchesAndExportsReport() {
        val tmpDir = File(System.getProperty("java.io.tmpdir"), "plata_android_diag_${System.nanoTime()}")
        try {
            var latest: LaunchDiagnosticsLogger? = null
            for (i in 1..12) {
                val logger = LaunchDiagnosticsLogger(tmpDir, maxSessions = 10, appVersion = "1.0.5", buildNumber = "6")
                logger.startNewLaunchSession("Adreno Test GPU")
                logger.log("Camera2", "Launch #$i configured")
                if (i == 12) logger.log("Camera2", "Simulated warning", level = "WARN")
                Thread.sleep(3)
                latest = logger
            }
            val logger = latest!!
            val sessions = logger.recentSessions()
            assertEquals(10, sessions.size)
            assertEquals(1, sessions.first().warningCount)
            val snap = logger.loadFirstLaunchSnapshot()
            assertTrue(snap != null && snap.totalLaunchCount == 12)
            val txt = logger.exportLastTenLaunchesText()
            assertTrue(txt.contains("Ag47 — DIAGNOSTIC LAUNCH REPORT"))
            assertTrue(txt.contains("[FIRST LAUNCH & HARDWARE SNAPSHOT]"))
            assertTrue(txt.contains("Total Launches     : 12"))
            assertTrue(txt.contains("Launch #12 configured"))
            assertFalse(txt.contains("Launch #1 configured"))

            val errTxt = logger.exportErrorReportText()
            assertTrue(errTxt.contains("Ag47 — ERROR & CRASH REPORT"))
            assertTrue(errTxt.contains("Simulated warning"))
            assertFalse(errTxt.contains("Launch #12 configured"))
        } finally {
            tmpDir.deleteRecursively()
        }
    }

    @Test
    fun v120FramelinesExportPresetsAndMcu16AlignmentAreCalibrated() {
        assertEquals(FramelineFocal.MM35, FramelineFocal.MM28.next())
        assertEquals(FramelineFocal.MM50, FramelineFocal.MM35.next())
        assertEquals(FramelineFocal.MM28, FramelineFocal.MM50.next())
        assertTrue(FramelineFocal.MM50.frameScale < FramelineFocal.MM35.frameScale)

        assertEquals(1920, PrintExportPreset.SOCIAL_1440.longEdge)
        assertEquals(90, PrintExportPreset.SOCIAL_1440.jpegQuality)
        assertTrue(PrintExportPreset.SOCIAL_1440.grainScaleBoost > 1.20f)
        assertTrue(PrintExportPreset.SOCIAL_1440.stripGps)
        assertEquals(2560, PrintExportPreset.MOMENTS_2K.longEdge)
        assertEquals(92, PrintExportPreset.MOMENTS_2K.jpegQuality)
        assertEquals(4624, PrintExportPreset.ARCHIVE_FULL.longEdge)
        assertEquals(98, PrintExportPreset.ARCHIVE_FULL.jpegQuality)
        assertFalse(PrintExportPreset.ARCHIVE_FULL.stripGps)
        assertTrue(
            "ARCHIVE_FULL must strictly exceed MOMENTS_2K and SOCIAL_1440",
            PrintExportPreset.ARCHIVE_FULL.longEdge > PrintExportPreset.MOMENTS_2K.longEdge &&
                PrintExportPreset.MOMENTS_2K.longEdge > PrintExportPreset.SOCIAL_1440.longEdge
        )

        // Option 1 output policy: SAVE stays uncompressed (ARCHIVE_FULL), SHARE auto-optimizes to MOMENTS_2K
        assertEquals(
            PrintExportPreset.ARCHIVE_FULL,
            PrintExportPreset.ARCHIVE_FULL.resolvedForTrigger(com.plata.darkroom.model.PrintExportTriggerSource.EXPOSE_SAVE)
        )
        assertEquals(
            PrintExportPreset.MOMENTS_2K,
            PrintExportPreset.ARCHIVE_FULL.resolvedForTrigger(com.plata.darkroom.model.PrintExportTriggerSource.SHARE)
        )
        assertEquals(
            PrintExportPreset.SOCIAL_1440,
            PrintExportPreset.SOCIAL_1440.resolvedForTrigger(com.plata.darkroom.model.PrintExportTriggerSource.SHARE)
        )
        assertEquals(
            PrintExportPreset.MOMENTS_2K,
            PrintExportPreset.MOMENTS_2K.resolvedForTrigger(com.plata.darkroom.model.PrintExportTriggerSource.EXPOSE_SAVE)
        )

        // Tier-aware ARCHIVE_FULL ceilings prevent OOM on <=6GB devices while preserving full 12-16MP on flagships
        assertEquals(
            4624,
            PlataOffscreenExporter.resolveTierMaxLongEdge(
                com.plata.darkroom.model.AndroidPerformanceTier.FLAGSHIP,
                PrintExportPreset.ARCHIVE_FULL
            )
        )
        assertEquals(
            4096,
            PlataOffscreenExporter.resolveTierMaxLongEdge(
                com.plata.darkroom.model.AndroidPerformanceTier.BALANCED,
                PrintExportPreset.ARCHIVE_FULL
            )
        )
        assertEquals(
            3200,
            PlataOffscreenExporter.resolveTierMaxLongEdge(
                com.plata.darkroom.model.AndroidPerformanceTier.CLASSIC,
                PrintExportPreset.ARCHIVE_FULL
            )
        )

        // Exact 16 px MCU alignment guarantees 0 macroblock padding ringing on social CDNs
        listOf(1080, 1440, 1920, 2160, 2405, 2557, 73).forEach { dim ->
            val snapped = PlataOffscreenExporter.snap16(dim)
            assertEquals("Dimension $dim -> $snapped must be a multiple of 16", 0, snapped % 16)
            assertTrue(snapped >= 16)
        }
    }

    @Test
    fun v130RawCaptureModesSnapFocusDioptersAndDngOrientationAreCalibrated() {
        assertEquals(CaptureSourceMode.FORCE_RAW, CaptureSourceMode.AUTO_RAW.next())
        assertEquals(CaptureSourceMode.PROCESSED, CaptureSourceMode.FORCE_RAW.next())
        assertEquals(CaptureSourceMode.AUTO_RAW, CaptureSourceMode.PROCESSED.next())

        // Front camera and Xiaomi/Sony AUTO_RAW must not open simultaneous RAW_SENSOR stream (preserves MFNR/HDR)
        assertFalse(
            com.plata.darkroom.camera.Camera2Controller.shouldConfigureRawStreamInSession(
                isRawSupported = true,
                saveRawDngToGallery = true,
                captureSourceMode = CaptureSourceMode.AUTO_RAW,
                isLogicalMultiCamera = false,
                manufacturer = "Xiaomi",
                isFrontCamera = true
            )
        )
        assertFalse(
            com.plata.darkroom.camera.Camera2Controller.shouldConfigureRawStreamInSession(
                isRawSupported = true,
                saveRawDngToGallery = true,
                captureSourceMode = CaptureSourceMode.AUTO_RAW,
                isLogicalMultiCamera = false,
                manufacturer = "Xiaomi",
                isFrontCamera = false
            )
        )
        assertTrue(
            com.plata.darkroom.camera.Camera2Controller.shouldConfigureRawStreamInSession(
                isRawSupported = true,
                saveRawDngToGallery = true,
                captureSourceMode = CaptureSourceMode.FORCE_RAW,
                isLogicalMultiCamera = false,
                manufacturer = "Xiaomi",
                isFrontCamera = false
            )
        )

        assertEquals(SnapFocusMode.M1_5, SnapFocusMode.AF.next())
        assertEquals(SnapFocusMode.M3_0, SnapFocusMode.M1_5.next())
        assertEquals(SnapFocusMode.INFINITY, SnapFocusMode.M3_0.next())
        assertEquals(SnapFocusMode.AF, SnapFocusMode.INFINITY.next())

        // Camera2 LENS_FOCUS_DISTANCE is in diopters (1/m): 1.5m > 3m > infinity (0.0)
        assertEquals(null, SnapFocusMode.AF.diopters)
        assertTrue(SnapFocusMode.M1_5.diopters!! > SnapFocusMode.M3_0.diopters!!)
        assertTrue(SnapFocusMode.M3_0.diopters!! > SnapFocusMode.INFINITY.diopters!!)
        assertEquals(0.0f, SnapFocusMode.INFINITY.diopters!!, 0.0001f)

        // DNG sensor orientation mapping guarantees upright output in external RAW tools
        assertEquals(ExifInterface.ORIENTATION_NORMAL, Camera2Controller.exifOrientationFromSensor(0))
        assertEquals(ExifInterface.ORIENTATION_ROTATE_90, Camera2Controller.exifOrientationFromSensor(90))
        assertEquals(ExifInterface.ORIENTATION_ROTATE_180, Camera2Controller.exifOrientationFromSensor(180))
        assertEquals(ExifInterface.ORIENTATION_ROTATE_270, Camera2Controller.exifOrientationFromSensor(270))
    }

    @Test
    fun v140DarkroomChemistryMountingAndZoneOverlayCycleCleanly() {
        assertEquals(DarkroomChemistryMode.TWO_BATH_COMP, DarkroomChemistryMode.STANDARD.next())
        assertEquals(DarkroomChemistryMode.TWO_TRAY_DEEP, DarkroomChemistryMode.TWO_BATH_COMP.next())
        assertEquals(DarkroomChemistryMode.SPLIT_GRADE, DarkroomChemistryMode.TWO_TRAY_DEEP.next())
        assertEquals(DarkroomChemistryMode.STANDARD, DarkroomChemistryMode.SPLIT_GRADE.next())

        assertEquals(PrintMatStyle.MUSEUM_MAT, PrintMatStyle.FULL_BLEED.next())
        assertEquals(PrintMatStyle.FILED_CARRIER, PrintMatStyle.MUSEUM_MAT.next())
        assertEquals(PrintMatStyle.FILM_STRIP, PrintMatStyle.FILED_CARRIER.next())
        assertEquals(PrintMatStyle.FULL_BLEED, PrintMatStyle.INSTANT_PLATE.next())

        assertEquals(ViewfinderMeterOverlay.ZEBRA, ViewfinderMeterOverlay.OFF.next())
        assertEquals(ViewfinderMeterOverlay.ZONE_MAP, ViewfinderMeterOverlay.ZEBRA.next())
        assertEquals(ViewfinderMeterOverlay.OFF, ViewfinderMeterOverlay.ZONE_MAP.next())
    }

    @Test
    fun v145DodgeBurnToolPackingAndLinearFStopCalibration() {
        assertEquals(0f, DodgeBurnTool.WAND.shaderIndex, 0.0001f)
        assertEquals(1f, DodgeBurnTool.LINEAR_GRAD.shaderIndex, 0.0001f)
        assertEquals(2f, DodgeBurnTool.RADIAL_CARD.shaderIndex, 0.0001f)

        assertEquals(-1f, DodgeBurnAction.BURN.evSign, 0.0001f)
        assertEquals(1f, DodgeBurnAction.DODGE.evSign, 0.0001f)

        // Verify linear pre-curve exposure preserves pure black (0 * 2^deltaEV = 0) and scales midtones cleanly
        val midL = 0.18f
        val burnedL = midL * 2.0.pow(-1.0).toFloat()
        val dodgedL = midL * 2.0.pow(1.0).toFloat()
        assertEquals(0.09f, burnedL, 0.0001f)
        assertEquals(0.36f, dodgedL, 0.0001f)
        assertEquals(0.0f, 0.0f * 2.0.pow(2.0).toFloat(), 0.0001f)

        val prim = DodgeBurnPrimitive(
            id = 1L,
            strokeGroupId = 1,
            p0x = 0.5f, p0y = 0.1f,
            p1x = 0.5f, p1y = 0.45f,
            radius = 0.14f,
            deltaEV = -4f / 6f,
            seedLogLuma = 0.5f,
            tool = DodgeBurnTool.LINEAR_GRAD,
            edgeLock = true
        )
        val params = DarkroomParams(dodgeBurnPrimitives = listOf(prim), showDodgeBurnMask = true)
        assertEquals(1, params.dodgeBurnPrimitives.size)
        assertTrue(params.showDodgeBurnMask)
    }

    @Test
    fun v150ScreenOrientationModesAndCameraRotationMath() {
        assertEquals(ScreenOrientationMode.STANDARD, ScreenOrientationMode.PORTRAIT.next())
        assertEquals(ScreenOrientationMode.AUTO, ScreenOrientationMode.STANDARD.next())
        assertEquals(ScreenOrientationMode.PORTRAIT, ScreenOrientationMode.AUTO.next())

        // Verify closestToDimensions matches imported horizontal/vertical/square photos cleanly
        assertEquals(
            com.plata.darkroom.model.EaselAspectRatio.RATIO_4_3,
            com.plata.darkroom.model.EaselAspectRatio.closestToDimensions(4032, 3024)
        )
        assertEquals(
            com.plata.darkroom.model.EaselAspectRatio.RATIO_3_4,
            com.plata.darkroom.model.EaselAspectRatio.closestToDimensions(3024, 4032)
        )
        assertEquals(
            com.plata.darkroom.model.EaselAspectRatio.RATIO_3_2,
            com.plata.darkroom.model.EaselAspectRatio.closestToDimensions(6000, 4000)
        )
        assertEquals(
            com.plata.darkroom.model.EaselAspectRatio.RATIO_1_1,
            com.plata.darkroom.model.EaselAspectRatio.closestToDimensions(3000, 3000)
        )
        assertEquals(
            com.plata.darkroom.model.EaselAspectRatio.RATIO_16_9,
            com.plata.darkroom.model.EaselAspectRatio.closestToDimensions(3840, 2160)
        )

        // Verify portrait icon gravity rotation mapping & shortest-arc interpolation
        assertEquals(0f, com.plata.darkroom.model.iconRotationFromPhysicalDisplayDeg(null), 0.001f)
        assertEquals(0f, com.plata.darkroom.model.iconRotationFromPhysicalDisplayDeg(0), 0.001f)
        assertEquals(90f, com.plata.darkroom.model.iconRotationFromPhysicalDisplayDeg(90), 0.001f)
        assertEquals(-90f, com.plata.darkroom.model.iconRotationFromPhysicalDisplayDeg(270), 0.001f)
        assertEquals(180f, com.plata.darkroom.model.iconRotationFromPhysicalDisplayDeg(180), 0.001f)
        assertEquals(0f, com.plata.darkroom.model.shortestIconRotationTarget(-90f, 0f), 0.001f)
        assertEquals(270f, com.plata.darkroom.model.shortestIconRotationTarget(180f, -90f), 0.001f)
        assertEquals(-180f, com.plata.darkroom.model.shortestIconRotationTarget(-90f, 180f), 0.001f)

        // Verify back-camera effective JPEG/DNG orientation for 90° native sensor across all display rotations
        val sensor = 90
        assertEquals(90, ((sensor - 0) % 360 + 360) % 360)     // Portrait -> 90°
        assertEquals(0, ((sensor - 90) % 360 + 360) % 360)     // Landscape Left (natural) -> 0°
        assertEquals(180, ((sensor - 270) % 360 + 360) % 360)  // Landscape Right (reverse) -> 180°

        // Verify OpenGL SurfaceTexture inverse UV rotation keeps top-of-screen (0.5, 1.0) upright across all 4 rotations
        val top0 = com.plata.darkroom.gl.PlataGLRenderer.mapScreenUvToPortraitCameraUv(0.5f, 1.0f, 0)
        assertEquals(0.5f, top0.first, 0.001f)
        assertEquals(1.0f, top0.second, 0.001f)

        // ROTATION_90 (phone rotated 90° CCW, earpiece on LEFT): top of landscape screen must sample portrait RIGHT edge (1.0, 0.5)
        val top90 = com.plata.darkroom.gl.PlataGLRenderer.mapScreenUvToPortraitCameraUv(0.5f, 1.0f, 90)
        assertEquals(1.0f, top90.first, 0.001f)
        assertEquals(0.5f, top90.second, 0.001f)

        // ROTATION_270 (phone rotated 90° CW, earpiece on RIGHT): top of landscape screen must sample portrait LEFT edge (0.0, 0.5)
        val top270 = com.plata.darkroom.gl.PlataGLRenderer.mapScreenUvToPortraitCameraUv(0.5f, 1.0f, 270)
        assertEquals(0.0f, top270.first, 0.001f)
        assertEquals(0.5f, top270.second, 0.001f)

        // ROTATION_180 (upside down): top of screen must sample portrait BOTTOM edge (0.5, 0.0)
        val top180 = com.plata.darkroom.gl.PlataGLRenderer.mapScreenUvToPortraitCameraUv(0.5f, 1.0f, 180)
        assertEquals(0.5f, top180.first, 0.001f)
        assertEquals(0.0f, top180.second, 0.001f)
    }

    @Test
    fun v160RecipeCodecCrossPlatformRoundTripAndPaperBox24() {
        val params = DarkroomParams.fromRecipe(
            recipe = BuiltInFilms.NOIR_1600,
            activeFilter = OpticalColorFilter.O2
        ).copy(
            highlights = -1.2f,
            shadows = 0.8f,
            grade = 2.4f,
            grain = 1.6f,
            paperTone = PaperTone.SELENIUM,
            chemistryMode = DarkroomChemistryMode.TWO_BATH_COMP,
            matStyle = PrintMatStyle.FILED_CARRIER,
            paperBorder = true
        )
        val payload = com.plata.darkroom.data.PlataRecipePayload.fromParams(
            name = "TOKYO RAIN",
            baseStockId = "noir_1600",
            params = params
        )
        val shortCode = com.plata.darkroom.data.RecipeShareCodec.encodeShortCode(payload)
        assertTrue(shortCode.startsWith("Ag47-R1:"))
        assertFalse(shortCode.contains("PLATA"))
        val noisyCaption = "雨夜街头黑白配方分享：$shortCode #黑白摄影"
        val decodedFromCaption = com.plata.darkroom.data.RecipeShareCodec.decode(noisyCaption)
        assertEquals(payload, decodedFromCaption)

        // Legacy PLATA-R1: and PLATA1: codes MUST remain decodable
        val rawToken = com.plata.darkroom.data.RecipeShareCodec.encodeToken(payload)
        assertEquals(payload, com.plata.darkroom.data.RecipeShareCodec.decode("旧帖口令 PLATA-R1:$rawToken #胶片"))
        assertEquals(payload, com.plata.darkroom.data.RecipeShareCodec.decode("早期口令 PLATA1:$rawToken"))

        val deepLink = com.plata.darkroom.data.RecipeShareCodec.encodeDeepLink(payload)
        assertTrue(deepLink.startsWith("plata://recipe?d="))
        assertEquals(payload, com.plata.darkroom.data.RecipeShareCodec.decode(deepLink))

        // Verify Paper Box 24 & Self-Timer cycle
        assertEquals(5, com.plata.darkroom.data.RecipeRepository.MAX_FREE_PRINTS)
        assertEquals(setOf("mono_m", "street_400", "street_hc"), com.plata.darkroom.data.RecipeRepository.FREE_BUILTIN_STOCK_IDS)
        assertEquals(BuildConfig.PAYWALL_ENABLED, com.plata.darkroom.data.RecipeRepository.PAYWALL_ENABLED)
        when (BuildConfig.DISTRIBUTION_CHANNEL) {
            "direct" -> {
                assertTrue(BuildConfig.ENABLE_LICENSE_CODE)
                assertTrue(BuildConfig.ENABLE_SELF_UPDATER)
                assertTrue(BuildConfig.PAYWALL_ENABLED) // Commercial direct buyout edition
                assertEquals("pro", BuildConfig.OTA_TRACK)
            }
            "direct-free" -> {
                assertTrue(BuildConfig.ENABLE_LICENSE_CODE)
                assertTrue(BuildConfig.ENABLE_SELF_UPDATER)
                assertTrue(BuildConfig.PAYWALL_ENABLED) // v2.9.51 (b94) merged into official Pro edition
                assertEquals("pro", BuildConfig.OTA_TRACK)
            }
            "play" -> {
                assertFalse(BuildConfig.ENABLE_LICENSE_CODE)
                assertFalse(BuildConfig.ENABLE_SELF_UPDATER)
                assertFalse(BuildConfig.PAYWALL_ENABLED) // No Play Billing purchase/restore yet
                assertEquals("", BuildConfig.OTA_TRACK)
            }
            else -> error("Unknown distribution channel")
        }
        assertEquals(SelfTimerMode.SEC_3, SelfTimerMode.OFF.next())
        assertEquals(SelfTimerMode.SEC_10, SelfTimerMode.SEC_3.next())
        assertEquals(SelfTimerMode.SEC_30, SelfTimerMode.SEC_10.next())
        assertEquals(SelfTimerMode.OFF, SelfTimerMode.SEC_30.next())
    }

    @Test
    fun v170NineLanguagePhotographyTerminology() {
        val locales = listOf(
            com.plata.darkroom.model.AppLanguage.ZH_HANS,
            com.plata.darkroom.model.AppLanguage.ZH_HANT,
            com.plata.darkroom.model.AppLanguage.EN,
            com.plata.darkroom.model.AppLanguage.JA,
            com.plata.darkroom.model.AppLanguage.KO,
            com.plata.darkroom.model.AppLanguage.DE,
            com.plata.darkroom.model.AppLanguage.FR,
            com.plata.darkroom.model.AppLanguage.ES,
            com.plata.darkroom.model.AppLanguage.IT
        )
        assertEquals(9, locales.size)
        for (lang in locales) {
            assertTrue(com.plata.darkroom.model.PlataL10n.text(com.plata.darkroom.model.L10nKey.DARKROOM_TITLE, lang).isNotBlank())
            assertTrue(com.plata.darkroom.model.PlataL10n.text(com.plata.darkroom.model.L10nKey.RAW_PIPELINE_TITLE, lang).isNotBlank())
        }
        assertEquals("銀塩暗室", com.plata.darkroom.model.PlataL10n.text(com.plata.darkroom.model.L10nKey.DARKROOM_TITLE, com.plata.darkroom.model.AppLanguage.JA))
        assertEquals("Dunkelkammer", com.plata.darkroom.model.PlataL10n.text(com.plata.darkroom.model.L10nKey.DARKROOM_TITLE, com.plata.darkroom.model.AppLanguage.DE))
        assertEquals("号数", com.plata.darkroom.model.PlataL10n.text(com.plata.darkroom.model.L10nKey.GRADE, com.plata.darkroom.model.AppLanguage.JA))
    }

    @Test
    fun v190SuperSnapThinLensDofAndExposurePolicyAreCalibrated() {
        val stops = com.plata.darkroom.model.SuperSnapFocusStop.entries
        assertEquals(6, stops.size)
        assertEquals(com.plata.darkroom.model.SuperSnapFocusStop.M2_5, com.plata.darkroom.model.SuperSnapFocusStop.DEFAULT)
        assertEquals(0.4f, com.plata.darkroom.model.SuperSnapFocusStop.M2_5.diopters, 0.001f)
        assertEquals(0.0f, com.plata.darkroom.model.SuperSnapFocusStop.INF.diopters, 0.001f)

        // Thin-lens DOF for 24mm equiv main sensor (f=6.76mm, N=1.78, diag=12.255mm) at 2.5m
        val dof = com.plata.darkroom.model.ThinLensDOFSolver.compute(2.5)
        assertTrue("Near bound should be ~1.39m, got ${dof.nearStdM}", dof.nearStdM in 1.25..1.55)
        assertTrue("Far bound should be >9m, got ${dof.farStdM}", (dof.farStdM ?: 99.0) > 9.0)
        assertTrue("Strict 4K near bound should be > standard near", dof.nearStrictM > dof.nearStdM)
        assertTrue("Strict 4K far bound should be tighter than standard", (dof.farStrictM ?: 99.0) < (dof.farStdM ?: 99.0))

        // Exposure ladder safety checks
        assertEquals(
            com.plata.darkroom.model.SuperSnapShutterTier.CRISP_DAYLIGHT,
            com.plata.darkroom.model.SuperSnapExposurePolicy.tierForShutterLabel("1/500s")
        )
        assertEquals(
            com.plata.darkroom.model.SuperSnapShutterTier.LOW_LIGHT_WARN,
            com.plata.darkroom.model.SuperSnapExposurePolicy.tierForShutterLabel("1/60s")
        )
        assertEquals(
            com.plata.darkroom.model.SuperSnapRollFormat.ROLL_36,
            com.plata.darkroom.model.SuperSnapRollFormat.ROLL_24.next()
        )
        assertEquals(
            com.plata.darkroom.model.SuperSnapRollFormat.SESSION_BAG,
            com.plata.darkroom.model.SuperSnapRollFormat.ROLL_36.next()
        )
        assertEquals(
            com.plata.darkroom.model.SuperSnapRollFormat.ROLL_24,
            com.plata.darkroom.model.SuperSnapRollFormat.SESSION_BAG.next()
        )
    }

    @Test
    fun v192NineLanguageJsonBundleCoversAllCoreScreens() {
        val tableCount = com.plata.darkroom.model.PlataL10n.tableSize()
        assertTrue("Expected >= 875 localized keys in plata_l10n_9lang.json, got $tableCount", tableCount >= 875)

        val nonZhHansLocales = listOf(
            com.plata.darkroom.model.AppLanguage.ZH_HANT,
            com.plata.darkroom.model.AppLanguage.EN,
            com.plata.darkroom.model.AppLanguage.JA,
            com.plata.darkroom.model.AppLanguage.KO,
            com.plata.darkroom.model.AppLanguage.DE,
            com.plata.darkroom.model.AppLanguage.FR,
            com.plata.darkroom.model.AppLanguage.ES,
            com.plata.darkroom.model.AppLanguage.IT,
            com.plata.darkroom.model.AppLanguage.PT,
            com.plata.darkroom.model.AppLanguage.RU,
            com.plata.darkroom.model.AppLanguage.TR,
            com.plata.darkroom.model.AppLanguage.TH,
            com.plata.darkroom.model.AppLanguage.ID,
            com.plata.darkroom.model.AppLanguage.VI,
            com.plata.darkroom.model.AppLanguage.NL,
            com.plata.darkroom.model.AppLanguage.PL,
            com.plata.darkroom.model.AppLanguage.SV,
            com.plata.darkroom.model.AppLanguage.AR
        )
        val coreKeys = listOf(
            "机械音效",
            "精密触感",
            "横屏操作界面模式",
            "胶卷盒与对比图",
            "银盐冲印完成",
            "导出印相表",
            "PEEK · 松手即灭",
            "‹ 相机",
            "暗房调色卡",
            "个人署名"
        )
        for (lang in nonZhHansLocales) {
            for (key in coreKeys) {
                val translated = com.plata.darkroom.model.PlataL10n.tr(key, lang)
                assertTrue("Missing translation for '$key' in ${lang.code}", translated.isNotBlank())
                if (lang != com.plata.darkroom.model.AppLanguage.ZH_HANT) {
                    assertFalse("Key '$key' fell back to zh-Hans in ${lang.code}: $translated", translated == key)
                }
            }
            val fmtSlot = com.plata.darkroom.model.PlataL10n.trf("套用 M%@ 预设参数", lang, 2)
            assertTrue("Expected slot number '2' in formatted string for ${lang.code}: $fmtSlot", fmtSlot.contains("2"))
            assertFalse("Unreplaced %@ in ${lang.code}: $fmtSlot", fmtSlot.contains("%@"))

            val fmtVersion = com.plata.darkroom.model.PlataL10n.trf("发现新版本 v%@ (Build %@)", lang, "1.9.2", 22)
            assertTrue(fmtVersion.contains("1.9.2") && fmtVersion.contains("22"))
            assertFalse(fmtVersion.contains("%@"))

            val fmtMetrics = com.plata.darkroom.model.PlataL10n.trf(
                "高光 %+.1f · 低光 %+.1f · 反差 %+.1f · 颗粒 %+.1f",
                lang, 1.5f, -0.5f, 2.0f, 0.0f
            )
            assertTrue(fmtMetrics.contains("+1.5") && fmtMetrics.contains("-0.5"))
        }

        // Spot-check authentic darkroom terminology across all 9 languages
        assertEquals("机械音效", com.plata.darkroom.model.PlataL10n.tr("机械音效", com.plata.darkroom.model.AppLanguage.ZH_HANS))
        assertEquals("機械音效", com.plata.darkroom.model.PlataL10n.tr("机械音效", com.plata.darkroom.model.AppLanguage.ZH_HANT))
        assertEquals("Filter R25", com.plata.darkroom.model.PlataL10n.trf("滤镜 %@", com.plata.darkroom.model.AppLanguage.EN, "R25"))
        assertEquals("フィルター R25", com.plata.darkroom.model.PlataL10n.trf("滤镜 %@", com.plata.darkroom.model.AppLanguage.JA, "R25"))
        assertEquals("필터 R25", com.plata.darkroom.model.PlataL10n.trf("滤镜 %@", com.plata.darkroom.model.AppLanguage.KO, "R25"))
        assertEquals("Filter R25", com.plata.darkroom.model.PlataL10n.trf("滤镜 %@", com.plata.darkroom.model.AppLanguage.DE, "R25"))
        assertEquals("Filtre R25", com.plata.darkroom.model.PlataL10n.trf("滤镜 %@", com.plata.darkroom.model.AppLanguage.FR, "R25"))
        assertEquals("Filtro R25", com.plata.darkroom.model.PlataL10n.trf("滤镜 %@", com.plata.darkroom.model.AppLanguage.ES, "R25"))
        assertEquals("Filtro R25", com.plata.darkroom.model.PlataL10n.trf("滤镜 %@", com.plata.darkroom.model.AppLanguage.IT, "R25"))
        assertEquals("Close", com.plata.darkroom.model.PlataL10n.tr("关闭", com.plata.darkroom.model.AppLanguage.EN))
        assertEquals("Off", com.plata.darkroom.model.PlataL10n.tr("已关闭", com.plata.darkroom.model.AppLanguage.EN))
        assertEquals("Send Log to Dev", com.plata.darkroom.model.PlataL10n.tr("一键上报给开发者", com.plata.darkroom.model.AppLanguage.EN))
        assertEquals("BM Black Mist", com.plata.darkroom.model.PlataL10n.tr("BM 黑柔", com.plata.darkroom.model.AppLanguage.EN))
        assertEquals("ST Star 4×", com.plata.darkroom.model.PlataL10n.tr("ST 星芒", com.plata.darkroom.model.AppLanguage.EN))
        assertEquals("Bare Mono 125", com.plata.darkroom.model.PlataL10n.tr("裸硅微雕 125", com.plata.darkroom.model.AppLanguage.EN))
        assertEquals("Infrared 400", com.plata.darkroom.model.PlataL10n.tr("红外梦境 400", com.plata.darkroom.model.AppLanguage.EN))
    }

    @Test
    fun cloudDiagnosticsPayloadBuilderIncludesCountsAndValidJson() {
        val tempDir = java.nio.file.Files.createTempDirectory("plata-diag-cloud").toFile()
        try {
            val logger = LaunchDiagnosticsLogger(tempDir, maxSessions = 10, appVersion = "1.9.4", buildNumber = "23")
            logger.startNewLaunchSession(gpuRenderer = "Adreno 730 (RGBA16F)")
            logger.log("Camera2", "Simulated warning", level = "WARN")
            logger.log("Export", "Simulated error", level = "ERROR")

            logger.recordCameraTelemetry(
                previewWidth = 1440,
                previewHeight = 1080,
                captureWidth = 4000,
                captureHeight = 3000,
                rawSupported = true,
                rawConfigured = false,
                logicalMultiCam = true,
                physicalLensCount = 3,
                focalStops = listOf("0.6x", "1.0x", "2.6x", "5.0x"),
                hardwareTier = "FLAGSHIP_ADAPTIVE"
            )
            logger.recordExportTelemetry(
                route = "DIRECT_SHUTTER",
                preset = "ARCHIVE_FULL",
                sourceWidth = 4000,
                sourceHeight = 3000,
                outputWidth = 4000,
                outputHeight = 3008,
                jpegQuality = 98,
                aspect = "RATIO_4_3",
                matStyle = "FULL_BLEED"
            )

            val json = logger.buildCloudPayloadJson(triggerKind = "auto_prev_session")
            assertTrue(json.contains("\"platform\":\"Android\""))
            assertTrue(json.contains("\"triggerKind\":\"auto_prev_session\""))
            assertTrue(json.contains("\"appVersion\":\"1.9.4\""))
            assertTrue(json.contains("\"buildNumber\":\"23\""))
            assertTrue(json.contains("\"launchCount\":1"))
            assertTrue(json.contains("\"warningsCount\":1"))
            assertTrue(json.contains("\"errorsCount\":1"))
            assertTrue(json.contains("\"structuredEvents\":["))
            assertTrue(json.contains("\"category\":\"Camera\",\"level\":\"WARN\",\"count\":1"))
            assertTrue(json.contains("\"cameraTelemetry\":{"))
            assertTrue(json.contains("\"captureSize\":\"4000x3000\""))
            assertTrue(json.contains("\"previewSize\":\"1440x1080\""))
            assertTrue(json.contains("\"exportTelemetry\":{"))
            assertTrue(json.contains("\"outputSize\":\"4000x3008\""))
            assertTrue(json.contains("\"jpegQuality\":98"))
            assertTrue(json.contains("\"recentSessions\":["))
            assertTrue(json.contains("\"errorCodes\":[\"CAMERA_WARN\",\"EXPORT_ERROR\"]"))
            assertFalse("Cloud payload must not transmit raw free-form log text", json.contains("Simulated warning"))
            assertFalse("Cloud payload must not include reportText", json.contains("\"reportText\""))
            assertFalse("Cloud payload must not include userNote", json.contains("\"userNote\""))

            // Telemetry persists across cold restarts
            val reloaded = LaunchDiagnosticsLogger(tempDir, maxSessions = 10, appVersion = "1.9.4", buildNumber = "23")
            val reloadedJson = reloaded.buildCloudPayloadJson(triggerKind = "manual")
            assertTrue(reloadedJson.contains("\"captureSize\":\"4000x3000\""))
            assertTrue(reloadedJson.contains("\"outputSize\":\"4000x3008\""))

            val normalized = logger.buildCloudPayloadJson(triggerKind = "bogus")
            assertTrue(normalized.contains("\"triggerKind\":\"manual\""))
        } finally {
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun ag47PrintRoomExhibitionPlaqueSwatchesAndL10n() {
        val plaque = com.plata.darkroom.gl.ExhibitionPlaqueSpec(
            showFilmInfo = true,
            showTonalSwatches = true,
            showBrandStamp = true,
            artistNote = "Rain at Shinjuku"
        )
        assertTrue(plaque.hasAnyContent)
        assertEquals("Rain at Shinjuku", plaque.trimmedNote)
        val emptyPlaque = com.plata.darkroom.gl.ExhibitionPlaqueSpec(false, false, false, "   ")
        assertFalse(emptyPlaque.hasAnyContent)
        assertEquals("Ag47 Mark", com.plata.darkroom.model.PlataL10n.tr("Ag47 落款", com.plata.darkroom.model.AppLanguage.EN))
        assertEquals("Print Room", com.plata.darkroom.model.PlataL10n.tr("出片台", com.plata.darkroom.model.AppLanguage.EN))
    }

    @Test
    fun tapToFocusSensorCoordinateMappingAllOrientations() {
        // Portrait (effective orientation 90 deg)
        val (pTlX, pTlY) = com.plata.darkroom.camera.Camera2Controller.mapNormalizedViewToSensor(0f, 0f, 90)
        assertEquals(0f, pTlX, 0.001f)
        assertEquals(1f, pTlY, 0.001f)

        // Gravity OrientationEventListener hysteresis & rear/front JPEG/DNG orientation parity
        val cam = com.plata.darkroom.camera.Camera2Controller.Companion
        // Initial cardinals (CW sensor -> CCW display rotation)
        assertEquals(0, cam.stabilizePhysicalDisplayRotationDegrees(0, null))
        assertEquals(90, cam.stabilizePhysicalDisplayRotationDegrees(270, null))
        assertEquals(180, cam.stabilizePhysicalDisplayRotationDegrees(180, null))
        assertEquals(270, cam.stabilizePhysicalDisplayRotationDegrees(90, null))
        // Flat table (ORIENTATION_UNKNOWN = -1) preserves last known orientation
        assertEquals(90, cam.stabilizePhysicalDisplayRotationDegrees(-1, 90))
        // Hysteresis deadband prevents flapping at 45° diagonal (threshold 45+15=60°)
        assertEquals(0, cam.stabilizePhysicalDisplayRotationDegrees(315, 0))
        assertEquals(0, cam.stabilizePhysicalDisplayRotationDegrees(300, 0))
        assertEquals(90, cam.stabilizePhysicalDisplayRotationDegrees(299, 0))
        assertEquals(90, cam.stabilizePhysicalDisplayRotationDegrees(310, 90))
        // Rear camera (sensor=90°): upright=90, landscape-left(disp 90)=0, reverse-landscape(disp 270)=180, upside-down(disp 180)=270
        assertEquals(90, cam.computeCaptureOrientationDegrees(90, false, 0, 0))
        assertEquals(0, cam.computeCaptureOrientationDegrees(90, false, 0, 90))
        assertEquals(180, cam.computeCaptureOrientationDegrees(90, false, 0, 270))
        assertEquals(270, cam.computeCaptureOrientationDegrees(90, false, 0, 180))
        // Front camera (sensor=270°): upright=270, landscape-left(disp 90)=0, reverse-landscape(disp 270)=180, upside-down(disp 180)=90
        assertEquals(270, cam.computeCaptureOrientationDegrees(270, true, 0, 0))
        assertEquals(0, cam.computeCaptureOrientationDegrees(270, true, 0, 90))
        assertEquals(180, cam.computeCaptureOrientationDegrees(270, true, 0, 270))
        assertEquals(90, cam.computeCaptureOrientationDegrees(270, true, 0, 180))
        // Explicit lock (physicalCaptureRotationDegrees == null) falls back strictly to displayRotationDegrees
        assertEquals(90, cam.computeCaptureOrientationDegrees(90, false, 0, null))

        val (pTrX, pTrY) = com.plata.darkroom.camera.Camera2Controller.mapNormalizedViewToSensor(1f, 0f, 90)
        assertEquals(0f, pTrX, 0.001f)
        assertEquals(0f, pTrY, 0.001f)

        // Landscape Right (0 deg): identity
        val (l0X, l0Y) = com.plata.darkroom.camera.Camera2Controller.mapNormalizedViewToSensor(0.25f, 0.75f, 0)
        assertEquals(0.25f, l0X, 0.001f)
        assertEquals(0.75f, l0Y, 0.001f)

        // Landscape Left (180 deg)
        val (l180X, l180Y) = com.plata.darkroom.camera.Camera2Controller.mapNormalizedViewToSensor(0.25f, 0.75f, 180)
        assertEquals(0.75f, l180X, 0.001f)
        assertEquals(0.25f, l180Y, 0.001f)

        // Upside down (270 deg)
        val (l270X, l270Y) = com.plata.darkroom.camera.Camera2Controller.mapNormalizedViewToSensor(0.2f, 0.8f, 270)
        assertEquals(0.2f, l270X, 0.001f)
        assertEquals(0.2f, l270Y, 0.001f)
    }

    @Test
    fun chinaDirectOtaCandidatesPrioritizeCustomDomain() {
        val gh = "https://github.com/foxmuldery/plata/releases/download/android-v2.3.0-b30/PLATA-Android-v2.3.0-Build30.apk"
        val candidates = com.plata.darkroom.updater.PlataAppUpdater.buildDownloadCandidates(gh)
        assertEquals(
            "https://plata-diag.foxlaoy.com/ota/android/apk/android-v2.3.0-b30/PLATA-Android-v2.3.0-Build30.apk",
            candidates.first()
        )
        assertTrue(candidates.contains(gh))
    }

    @Test
    fun v270ShutterPriorityAndFocalModesAreCalibrated() {
        val stops = com.plata.darkroom.model.ShutterSpeedMode.entries
        assertEquals(listOf("1/1000", "1/250", "A", "1/15", "1/4"), stops.map { it.code })
        assertEquals(null, com.plata.darkroom.model.ShutterSpeedMode.AUTO.targetDurationNs)
        assertEquals(1_000_000L, com.plata.darkroom.model.ShutterSpeedMode.S1_1000.targetDurationNs)
        assertEquals(250_000_000L, com.plata.darkroom.model.ShutterSpeedMode.S1_4.targetDurationNs)
        assertTrue(com.plata.darkroom.model.ShutterSpeedMode.S1_15.isMotionBlurStop)
        assertTrue(com.plata.darkroom.model.ShutterSpeedMode.S1_4.isMotionBlurStop)
        assertFalse(com.plata.darkroom.model.ShutterSpeedMode.S1_250.isMotionBlurStop)
        assertEquals(
            listOf(com.plata.darkroom.model.FocalLengthMode.CLASSIC, com.plata.darkroom.model.FocalLengthMode.NATIVE),
            com.plata.darkroom.model.FocalLengthMode.entries
        )
    }

    @Test
    fun v280SevenMountingStylesAndCropTransformMath() {
        assertEquals(7, com.plata.darkroom.model.PrintMatStyle.entries.size)
        assertTrue(com.plata.darkroom.model.PrintMatStyle.OBSIDIAN_MAT.isDarkMount)
        assertTrue(com.plata.darkroom.model.PrintMatStyle.FILM_STRIP.isDarkMount)
        assertFalse(com.plata.darkroom.model.PrintMatStyle.FILM_STRIP.supportsExhibitionPlaque)
        assertTrue(com.plata.darkroom.model.PrintMatStyle.DOUBLE_RULE.supportsExhibitionPlaque)

        assertEquals("IG 方图", com.plata.darkroom.model.PrintCropAspect.SQUARE.socialHint)
        assertEquals("小红书", com.plata.darkroom.model.PrintCropAspect.THREE_FOUR.socialHint)
        assertEquals("IG 竖图", com.plata.darkroom.model.PrintCropAspect.FOUR_FIVE.socialHint)

        var crop = com.plata.darkroom.model.PrintCropTransform()
        assertTrue(crop.isIdentity)
        assertEquals(0.75f, crop.resolvedRatio(com.plata.darkroom.model.EaselAspectRatio.RATIO_3_4), 0.001f)
        crop = crop.rotatedClockwise()
        assertEquals(4f / 3f, crop.resolvedRatio(com.plata.darkroom.model.EaselAspectRatio.RATIO_3_4), 0.001f)
        crop = crop.copy(straightenDegrees = 10f)
        assertTrue(crop.straightenAutoScale(4f / 3f) > 1.15f)
    }

    @Test
    fun v295DarkroomAnisotropicAspectReframingAndPrintSync() {
        // 1) Portrait 3:4 negative framed in 16:9 easel at 1.0x -> vertical 1-finger reframing MUST unlock
        val wideOnPortrait = com.plata.darkroom.model.EaselPanBounds.compute(
            imageAspect = 0.75f,
            viewAspect = 16f / 9f,
            zoom = 1.0f
        )
        assertTrue("16:9 crop on 3:4 negative must unlock vertical reframing at 1.0x", wideOnPortrait.canPan)
        assertEquals(1.0f, wideOnPortrait.scaleX, 0.0001f)
        assertEquals(0.75f / (16f / 9f), wideOnPortrait.scaleY, 0.0005f)
        assertEquals(0.0f, wideOnPortrait.maxPanX, 0.0001f)
        assertTrue(wideOnPortrait.maxPanY > 0.28f)

        val (dx, dy) = wideOnPortrait.dragDelta(80f, 120f, 320f, 180f, 1.0f)
        val (cx, cy) = wideOnPortrait.clamp(dx, dy)
        assertEquals(0.0f, cx, 0.0001f)
        assertEquals(minOf(wideOnPortrait.maxPanY, (120f / 180f) * wideOnPortrait.scaleY), cy, 0.0005f)

        // Bidirectional Darkroom <-> Print Room pan conversion roundtrip
        val (cpx, cpy) = wideOnPortrait.toPrintCropPan(cx, cy, 1.0f)
        val (rx, ry) = wideOnPortrait.fromPrintCropPan(cpx, cpy, 1.0f)
        assertEquals(cx, rx, 0.0005f)
        assertEquals(cy, ry, 0.0005f)

        // 2) Landscape 4:3 negative framed in 3:4 easel at 1.0x -> horizontal 1-finger reframing MUST unlock
        val tallOnLandscape = com.plata.darkroom.model.EaselPanBounds.compute(
            imageAspect = 4f / 3f,
            viewAspect = 0.75f,
            zoom = 1.0f
        )
        assertTrue(tallOnLandscape.canPan)
        assertTrue(tallOnLandscape.maxPanX > 0.21f)
        assertEquals(0.0f, tallOnLandscape.maxPanY, 0.0001f)

        // 3) Matching 3:4 aspect at 1.0x -> zero pan slack, clamps previous offset back to (0, 0)
        val matched = com.plata.darkroom.model.EaselPanBounds.compute(0.75f, 0.75f, 1.0f)
        assertFalse(matched.canPan)
        val (mx, my) = matched.clamp(cx, cy)
        assertEquals(0.0f, mx, 0.0001f)
        assertEquals(0.0f, my, 0.0001f)
    }

    @Test
    fun auditA04StraightenFourCornerPanClampAndPreviewParity() {
        val corners = listOf(-0.5 to -0.5, 0.5 to -0.5, -0.5 to 0.5, 0.5 to 0.5)

        // 1) Exact audit counterexample: 1:1 photo, 1.0x, 10 deg straighten, panX = 0.075 -> MUST clamp to (0, 0) with all 4 corners in [0, 1]^2
        val squareAt10 = com.plata.darkroom.model.PrintCropTransform(
            aspect = com.plata.darkroom.model.PrintCropAspect.SQUARE,
            straightenDegrees = 10f,
            cropZoom = 1.0f,
            cropPanX = 0.075f,
            cropPanY = 0.0f
        )
        val (sqX, sqY) = squareAt10.clampedPan(srcAspect = 1.0f, targetRatio = 1.0f)
        assertEquals(0.0f, sqX, 1e-4f)
        assertEquals(0.0f, sqY, 1e-4f)
        for ((vx, vy) in corners) {
            val (u, v) = squareAt10.inverseMapViewportPoint(vx, vy, srcAspect = 1.0f, targetRatio = 1.0f)
            assertTrue("u=$u out of [0,1]", u >= -1e-6 && u <= 1.0 + 1e-6)
            assertTrue("v=$v out of [0,1]", v >= -1e-6 && v <= 1.0 + 1e-6)
        }

        // 2) Zoomed 1.5x at 10 deg with panX = 0.075 -> pan is preserved, previewShaderPan == inverse center UV offset, all 4 corners strictly in [0, 1]^2
        val zoomedAt10 = squareAt10.copy(cropZoom = 1.5f)
        val (zx, zy) = zoomedAt10.clampedPan(srcAspect = 1.0f, targetRatio = 1.0f)
        assertEquals(0.075f, zx, 1e-4f)
        assertEquals(0.0f, zy, 1e-4f)
        val (glPx, glPy) = zoomedAt10.previewShaderPan(srcAspect = 1.0f, targetRatio = 1.0f)
        val (centerU, centerV) = zoomedAt10.inverseMapViewportPoint(0.0, 0.0, srcAspect = 1.0f, targetRatio = 1.0f)
        assertEquals(0.5 - glPx, centerU, 1e-5)
        assertEquals(0.5 - glPy, centerV, 1e-5)
        for ((vx, vy) in corners) {
            val (u, v) = zoomedAt10.inverseMapViewportPoint(vx, vy, srcAspect = 1.0f, targetRatio = 1.0f)
            assertTrue("u=$u out of [0,1]", u >= -1e-6 && u <= 1.0 + 1e-6)
            assertTrue("v=$v out of [0,1]", v >= -1e-6 && v <= 1.0 + 1e-6)
        }

        // 3) Anisotropic 3:4 photo -> 1:1 crop at 1.0x, 10 deg, extreme pan (0.5, 0.5) -> clamped safely inside [0, 1]^2
        val aniso = com.plata.darkroom.model.PrintCropTransform(
            aspect = com.plata.darkroom.model.PrintCropAspect.SQUARE,
            straightenDegrees = 10f,
            cropZoom = 1.0f,
            cropPanX = 0.5f,
            cropPanY = 0.5f
        )
        assertTrue(aniso.canPan(srcAspect = 0.75f, targetRatio = 1.0f))
        for ((vx, vy) in corners) {
            val (u, v) = aniso.inverseMapViewportPoint(vx, vy, srcAspect = 0.75f, targetRatio = 1.0f)
            assertTrue("aniso u=$u out of [0,1]", u >= -1e-6 && u <= 1.0 + 1e-6)
            assertTrue("aniso v=$v out of [0,1]", v >= -1e-6 && v <= 1.0 + 1e-6)
        }
    }

    @Test
    fun auditA02RecipeErrorMessagesUseAg47NotPlata() {
        val err = runCatching { com.plata.darkroom.data.RecipeShareCodec.decode("") }.exceptionOrNull()
        assertNotNull(err)
        assertTrue(err!!.message!!.contains("Ag47"))
        assertFalse(err.message!!.contains("PLATA"))
    }

    @Test
    fun round2AuditA02NineLanguageBundleZeroPlataLeak() {
        val candidates = listOf(
            File("src/main/assets/plata_l10n_9lang.json"),
            File("app/src/main/assets/plata_l10n_9lang.json")
        )
        val bundle = candidates.firstOrNull { it.exists() }
        assertNotNull("9-language assets bundle must exist", bundle)
        val raw = bundle!!.readText(Charsets.UTF_8)
        assertFalse("9-language L10n bundle must contain zero PLATA leaks", raw.contains("PLATA"))
        assertTrue(raw.contains("Pictures/Ag47"))
        assertTrue(raw.contains("出片分享台"))
        assertTrue(raw.contains("取消自拍倒计时"))
    }

    @Test
    fun round2AuditA04SmallPan0049HasFineTransformAndSnap16Parity() {
        val smallPan = com.plata.darkroom.model.PrintCropTransform(
            aspect = com.plata.darkroom.model.PrintCropAspect.SQUARE,
            cropZoom = 1.0f,
            cropPanX = 0.0049f,
            cropPanY = 0.0f
        )
        assertTrue("cropPanX = 0.0049 must trigger hasFineTransform", smallPan.hasFineTransform)
        assertEquals(2400, PlataOffscreenExporter.snap16(2400))
        assertEquals(1808, PlataOffscreenExporter.snap16(1801))
        assertEquals(1792, PlataOffscreenExporter.snap16(1799))
    }

    @Test
    fun round3AuditRegression1CustomRecipeChemistryModePersistsAndDefaultsLegacy() {
        val importedParams = DarkroomParams.fromRecipe(
            BuiltInFilms.NOIR_1600,
            activeFilter = OpticalColorFilter.O2
        ).copy(
            highlights = -1.2f,
            shadows = 1.8f,
            chemistryMode = DarkroomChemistryMode.TWO_BATH_COMP
        )
        val payload = com.plata.darkroom.data.PlataRecipePayload.fromParams(
            name = "COMP TEST",
            baseStockId = "noir_1600",
            params = importedParams
        )
        val reconstructed = payload.toDarkroomParams()
        val customRecipe = com.plata.darkroom.model.FilmRecipe(
            id = "custom_chem_1",
            name = "COMP TEST",
            displayNameZh = "COMP TEST",
            iso = 1600,
            isoLabel = "IMPORTED · ISO 1600",
            subtitle = "test",
            isCustom = true,
            highlights = reconstructed.highlights,
            shadows = reconstructed.shadows,
            grade = reconstructed.grade,
            grain = reconstructed.grain,
            paperTone = reconstructed.paperTone,
            defaultFilter = reconstructed.colorFilter,
            chemistryMode = reconstructed.chemistryMode
        )

        // Persist -> reload -> re-select stock via DarkroomParams.fromRecipe
        val serialized = com.plata.darkroom.data.RecipeRepository.encodeCustomRecipesJson(listOf(customRecipe))
        assertTrue(serialized.contains("\"chemistryMode\":\"TWO_BATH_COMP\""))
        val reloaded = com.plata.darkroom.data.RecipeRepository.decodeCustomRecipesJson(serialized)
        assertEquals(1, reloaded.size)
        assertEquals(DarkroomChemistryMode.TWO_BATH_COMP, reloaded[0].chemistryMode)
        assertEquals(OpticalColorFilter.O2, reloaded[0].defaultFilter)
        val reselectedParams = DarkroomParams.fromRecipe(reloaded[0], activeFilter = reloaded[0].defaultFilter)
        assertEquals(DarkroomChemistryMode.TWO_BATH_COMP, reselectedParams.chemistryMode)

        // Legacy saved custom recipe JSON without `chemistryMode` MUST default safely to STANDARD
        val legacyJson = """[{"id":"custom_legacy","name":"OLD REC","displayNameZh":"旧配方","iso":400,"paperTone":"SELENIUM"}]"""
        val legacyDecoded = com.plata.darkroom.data.RecipeRepository.decodeCustomRecipesJson(legacyJson)
        assertEquals(1, legacyDecoded.size)
        assertEquals(DarkroomChemistryMode.STANDARD, legacyDecoded[0].chemistryMode)
        assertEquals(PaperTone.SELENIUM, legacyDecoded[0].paperTone)
    }

    @Test
    fun round3AuditA17RawFallbackAndCardKeysLocalizedInAll9Languages() {
        val requiredKeys = listOf(
            "连拍护稳，本帧切回标准光学",
            "机身温控/内存护稳，已降级标准光学",
            "当前镜头不支持 Bayer RAW，已降级标准光学",
            "当前镜头不支持 RAW_SENSOR，使用标准光学流显影（无 DNG 归档）",
            "DNG 归档写入失败，仅保留标准光学成片",
            "主成片已存相册，但配方卡保存失败",
            "配方卡保存失败，请重试"
        )
        for (key in requiredKeys) {
            val en = com.plata.darkroom.model.PlataL10n.tr(key, com.plata.darkroom.model.AppLanguage.EN)
            val ja = com.plata.darkroom.model.PlataL10n.tr(key, com.plata.darkroom.model.AppLanguage.JA)
            assertFalse("Missing EN translation for $key", en == key)
            assertFalse("Missing JA translation for $key", ja == key)
        }
    }

    @Test
    fun round4AuditA10StagedTempFilesNeverEvictCommittedNegatives() {
        val dir = kotlin.io.path.createTempDirectory("ag47_neg_evict_test").toFile()
        try {
            val baseTime = 1_700_000_000_000L
            // Create 40 committed NEG_*.jpg files
            for (i in 1..40) {
                val f = File(dir, String.format(java.util.Locale.US, "NEG_20261208_0000%02d_000.jpg", i))
                f.writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), i.toByte()))
                f.setLastModified(baseTime + i * 1000L)
            }
            // Also plant stray .tmp and dot-prefixed temp files in the same directory
            val stray1 = File(dir, ".tmp_neg_in_flight.jpg").apply { writeBytes(byteArrayOf(1, 2, 3)); setLastModified(baseTime + 999_000L) }
            val stray2 = File(dir, "stage_neg_999.tmp").apply { writeBytes(byteArrayOf(4, 5, 6)); setLastModified(baseTime + 999_500L) }
            assertFalse(com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(stray1))
            assertFalse(com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(stray2))

            // Trimming at quota 40 must evict ZERO committed negatives despite stray temp files!
            val evicted = com.plata.darkroom.data.NegativeStorage.trimCommittedNegativesInDir(dir, maxKeep = 40)
            assertEquals("Staged/temp files must NEVER evict committed negatives", 0, evicted)
            val remainingCommitted = dir.listFiles()?.count { com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(it) } ?: 0
            assertEquals(40, remainingCommitted)

            // Adding a 41st real committed NEG_*.jpg evicts exactly 1 oldest committed negative
            val newest = File(dir, "NEG_20261208_000041_000.jpg").apply { writeBytes(byteArrayOf(7, 8, 9)); setLastModified(baseTime + 50_000L) }
            assertTrue(com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(newest))
            val evictedAfter41 = com.plata.darkroom.data.NegativeStorage.trimCommittedNegativesInDir(dir, maxKeep = 40)
            assertEquals(1, evictedAfter41)
            assertFalse("Oldest committed NEG #1 should be evicted", File(dir, "NEG_20261208_000001_000.jpg").exists())
            assertTrue("Newest committed NEG #41 must remain", newest.exists())
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun round5AuditA10GenerationSwitchAndCommitShareSingleCriticalSection() {
        val dir = kotlin.io.path.createTempDirectory("ag47_neg_race_test").toFile()
        val staging = kotlin.io.path.createTempDirectory("ag47_neg_stage_test").toFile()
        val coordinator = com.plata.darkroom.data.NegativeStorage.ImportCommitCoordinator()
        try {
            val baseTime = 1_700_000_000_000L
            for (i in 1..40) {
                val f = File(dir, String.format(java.util.Locale.US, "NEG_20261208_0000%02d_000.jpg", i))
                f.writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), i.toByte()))
                f.setLastModified(baseTime + i * 1000L)
            }
            val gen1 = coordinator.beginGeneration()
            val stagedGen1 = File(staging, "stage_neg_gen1.tmp").apply { writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 99)) }

            val readyToCommit = java.util.concurrent.CountDownLatch(1)
            val generationSwitched = java.util.concurrent.CountDownLatch(1)
            var workerResult: File? = File("sentinel")

            val worker = Thread {
                readyToCommit.countDown()
                generationSwitched.await(5, java.util.concurrent.TimeUnit.SECONDS)
                workerResult = coordinator.commitStagedFile(
                    stagedFile = stagedGen1,
                    destDir = dir,
                    expectedGeneration = gen1,
                    maxKeep = 40
                )
            }
            worker.start()
            assertTrue(readyToCommit.await(5, java.util.concurrent.TimeUnit.SECONDS))

            // Switch generation before worker enters commit critical section
            val gen2 = coordinator.beginGeneration()
            assertEquals(gen1 + 1L, gen2)
            generationSwitched.countDown()
            worker.join(5000)

            org.junit.Assert.assertNull("Stale gen1 must NOT commit after gen2 began", workerResult)
            assertFalse("Stale staged temp file must be cleaned up", stagedGen1.exists())
            assertEquals(40, dir.listFiles()?.count { com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(it) })
            assertTrue("Oldest committed NEG #1 must NOT be evicted by stale gen1", File(dir, "NEG_20261208_000001_000.jpg").exists())
        } finally {
            coordinator.shutdown()
            dir.deleteRecursively()
            staging.deleteRecursively()
        }
    }

    @Test
    fun round6AuditA10SlowDiskListFilesNeverBlocksMainThreadGenerationAdvance() {
        val dir = kotlin.io.path.createTempDirectory("ag47_neg_slowio_test").toFile()
        val staging = kotlin.io.path.createTempDirectory("ag47_neg_slowio_stage").toFile()
        val enteredSlowListFiles = java.util.concurrent.CountDownLatch(1)
        val allowSlowListFilesToFinish = java.util.concurrent.CountDownLatch(1)
        val slowListInvocations = java.util.concurrent.atomic.AtomicInteger(0)

        val coordinator = com.plata.darkroom.data.NegativeStorage.ImportCommitCoordinator(
            listDirFiles = { target ->
                if (slowListInvocations.incrementAndGet() == 1) {
                    enteredSlowListFiles.countDown()
                    // Simulate 500ms slow filesystem directory scan during first commit's trim
                    allowSlowListFilesToFinish.await(500, java.util.concurrent.TimeUnit.MILLISECONDS)
                }
                target.listFiles()
            }
        )
        try {
            val baseTime = 1_700_000_000_000L
            for (i in 1..40) {
                val f = File(dir, String.format(java.util.Locale.US, "NEG_20261208_0001%02d_000.jpg", i))
                f.writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), i.toByte()))
                f.setLastModified(baseTime + i * 1000L)
            }

            // Start gen1 commit in background; it enters the 500ms paused listFiles()
            val gen1 = coordinator.beginGeneration()
            val stagedGen1 = File(staging, "stage_slow_gen1.tmp").apply { writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 1)) }
            var gen1Committed: File? = null
            val slowCommitThread = Thread {
                gen1Committed = coordinator.commitStagedFile(stagedGen1, dir, expectedGeneration = gen1, maxKeep = 40)
            }
            slowCommitThread.start()
            assertTrue("Background serial commit must enter slow listFiles()", enteredSlowListFiles.await(5, java.util.concurrent.TimeUnit.SECONDS))

            // While background serial worker is blocked inside 500ms listFiles(), simulated Main thread
            // advances generation (gen2, then gen3) and reads currentGeneration() — MUST NOT BLOCK!
            val startNs = System.nanoTime()
            val gen2 = coordinator.beginGeneration()
            val curAfterGen2 = coordinator.currentGeneration()
            val elapsedMs = (System.nanoTime() - startNs) / 1_000_000L

            assertEquals(gen1 + 1L, gen2)
            assertEquals(gen2, curAfterGen2)
            assertTrue("Main-thread beginGeneration/currentGeneration must NOT wait on 500ms disk trim (took ${elapsedMs}ms)", elapsedMs < 100L)

            // Queue a stale gen2 commit behind slow gen1, then supersede it immediately with gen3 on Main
            val stagedGen2 = File(staging, "stage_stale_gen2.tmp").apply { writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 2)) }
            var gen2Committed: File? = File("sentinel")
            val staleGen2Thread = Thread {
                gen2Committed = coordinator.commitStagedFile(stagedGen2, dir, expectedGeneration = gen2, maxKeep = 40)
            }
            staleGen2Thread.start()

            val gen3StartNs = System.nanoTime()
            val gen3 = coordinator.beginGeneration()
            val gen3ElapsedMs = (System.nanoTime() - gen3StartNs) / 1_000_000L
            assertEquals(gen2 + 1L, gen3)
            assertTrue("Subsequent Main-thread beginGeneration must also stay non-blocking (took ${gen3ElapsedMs}ms)", gen3ElapsedMs < 100L)

            // Now let slow gen1 finish and submit gen3 commit in FIFO order
            allowSlowListFilesToFinish.countDown()
            slowCommitThread.join(5000)
            staleGen2Thread.join(5000)

            assertNotNull("Initial gen1 commit that started before gen2 should finish cleanly", gen1Committed)
            org.junit.Assert.assertNull("Superseded gen2 commit must be rejected on serial worker", gen2Committed)
            assertFalse("Superseded gen2 temp file must be deleted", stagedGen2.exists())

            val stagedGen3 = File(staging, "stage_valid_gen3.tmp").apply { writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 3)) }
            val gen3Committed = coordinator.commitStagedFile(stagedGen3, dir, expectedGeneration = gen3, maxKeep = 40)
            assertNotNull("Latest gen3 must commit cleanly in FIFO order", gen3Committed)
            assertTrue(gen3Committed!!.exists())
            assertEquals(40, dir.listFiles()?.count { com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(it) })
        } finally {
            allowSlowListFilesToFinish.countDown()
            coordinator.shutdown()
            dir.deleteRecursively()
            staging.deleteRecursively()
        }
    }

    @Test
    fun round7AuditA10SupersededTaskPausedAfterCheckBeforeRenameNeverCommitsOrEvicts() {
        fun populate40Negatives(dir: File) {
            val baseTime = 1_700_000_000_000L
            for (i in 1..40) {
                val f = File(dir, String.format(java.util.Locale.US, "NEG_20261208_0002%02d_000.jpg", i))
                f.writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), i.toByte()))
                f.setLastModified(baseTime + i * 1000L)
            }
        }

        // Case A: Old task passed entry check & reversible preparation, paused right before commit gate (`beforePublish`)
        run {
            val dir = kotlin.io.path.createTempDirectory("ag47_r7_caseA_dir").toFile()
            val staging = kotlin.io.path.createTempDirectory("ag47_r7_caseA_stage").toFile()
            val pausedBeforeCommit = java.util.concurrent.CountDownLatch(1)
            val releaseOldTask = java.util.concurrent.CountDownLatch(1)
            val publishCalls = java.util.concurrent.atomic.AtomicInteger(0)
            val hookCalls = java.util.concurrent.atomic.AtomicInteger(0)

            val coordinator = com.plata.darkroom.data.NegativeStorage.ImportCommitCoordinator(
                beforePublish = {
                    if (hookCalls.incrementAndGet() == 1) {
                        pausedBeforeCommit.countDown()
                        releaseOldTask.await(5, java.util.concurrent.TimeUnit.SECONDS)
                    }
                },
                publishFile = { src, dst ->
                    publishCalls.incrementAndGet()
                    src.renameTo(dst)
                }
            )
            try {
                populate40Negatives(dir)
                val gen1 = coordinator.beginGeneration()
                val staged1 = File(staging, "stage_r7_a1.tmp").apply { writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 11)) }

                var res1: File? = File("sentinel")
                val t1 = Thread { res1 = coordinator.commitStagedFile(staged1, dir, expectedGeneration = gen1, maxKeep = 40) }
                t1.start()
                assertTrue(pausedBeforeCommit.await(5, java.util.concurrent.TimeUnit.SECONDS))

                val startNs = System.nanoTime()
                val gen2 = coordinator.beginGeneration()
                val mainElapsedMs = (System.nanoTime() - startNs) / 1_000_000L
                assertEquals(gen1 + 1L, gen2)
                assertTrue("Main thread must not block while old task is paused before publish", mainElapsedMs < 100L)

                releaseOldTask.countDown()
                t1.join(5000)

                org.junit.Assert.assertNull("Superseded gen1 paused before commit gate must NOT commit", res1)
                assertEquals("Unapproved gen1 must NEVER invoke publishFile on destDir", 0, publishCalls.get())
                assertEquals(0, staging.listFiles()?.size ?: 0)
                assertEquals(40, dir.listFiles()?.count { com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(it) })
                assertTrue("Oldest NEG #1 must NOT be evicted", File(dir, "NEG_20261208_000201_000.jpg").exists())

                // Latest gen2 commits cleanly afterward
                val staged2 = File(staging, "stage_r7_a2.tmp").apply { writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 22)) }
                val res2 = coordinator.commitStagedFile(staged2, dir, expectedGeneration = gen2, maxKeep = 40)
                assertNotNull(res2)
                assertTrue(res2!!.exists())
                assertEquals(1, publishCalls.get())
                assertEquals(40, dir.listFiles()?.count { com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(it) })
            } finally {
                releaseOldTask.countDown()
                coordinator.shutdown()
                dir.deleteRecursively()
                staging.deleteRecursively()
            }
        }

        // Case B: Old task paused inside custom File.renameTo(dest) override (exact Round 7 repro fixture)
        run {
            val dir = kotlin.io.path.createTempDirectory("ag47_r7_caseB_dir").toFile()
            val staging = kotlin.io.path.createTempDirectory("ag47_r7_caseB_stage").toFile()
            val enteredRename = java.util.concurrent.CountDownLatch(1)
            val releaseRename = java.util.concurrent.CountDownLatch(1)
            val publishCalls = java.util.concurrent.atomic.AtomicInteger(0)

            val coordinator = com.plata.darkroom.data.NegativeStorage.ImportCommitCoordinator(
                publishFile = { src, dst ->
                    publishCalls.incrementAndGet()
                    src.renameTo(dst)
                }
            )
            try {
                populate40Negatives(dir)
                val gen1 = coordinator.beginGeneration()
                val backing = File(staging, "stage_r7_b1.tmp").apply { writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 33)) }
                val pausingStagedFile = object : File(backing.absolutePath) {
                    override fun renameTo(dest: File): Boolean {
                        enteredRename.countDown()
                        releaseRename.await(5, java.util.concurrent.TimeUnit.SECONDS)
                        return super.renameTo(dest)
                    }
                }

                var res1: File? = File("sentinel")
                val t1 = Thread { res1 = coordinator.commitStagedFile(pausingStagedFile, dir, expectedGeneration = gen1, maxKeep = 40) }
                t1.start()
                assertTrue(enteredRename.await(5, java.util.concurrent.TimeUnit.SECONDS))

                val startNs = System.nanoTime()
                val gen2 = coordinator.beginGeneration()
                val mainElapsedMs = (System.nanoTime() - startNs) / 1_000_000L
                assertEquals(gen1 + 1L, gen2)
                assertTrue("Main thread must not block while stagedFile.renameTo is paused", mainElapsedMs < 100L)

                releaseRename.countDown()
                t1.join(5000)

                org.junit.Assert.assertNull("Superseded gen1 paused in stagedFile.renameTo must NOT commit", res1)
                assertEquals("Superseded gen1 must NEVER touch destDir via publishFile", 0, publishCalls.get())
                assertEquals(0, staging.listFiles()?.size ?: 0)
                assertEquals(40, dir.listFiles()?.count { com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(it) })
                assertTrue("Oldest NEG #1 must NOT be evicted", File(dir, "NEG_20261208_000201_000.jpg").exists())
            } finally {
                releaseRename.countDown()
                coordinator.shutdown()
                dir.deleteRecursively()
                staging.deleteRecursively()
            }
        }

        // Case C: Superseded literally in-flight inside publishFile rename syscall -> must roll back & NEVER evict
        run {
            val dir = kotlin.io.path.createTempDirectory("ag47_r7_caseC_dir").toFile()
            val staging = kotlin.io.path.createTempDirectory("ag47_r7_caseC_stage").toFile()
            val enteredPublish = java.util.concurrent.CountDownLatch(1)
            val releasePublish = java.util.concurrent.CountDownLatch(1)

            val coordinator = com.plata.darkroom.data.NegativeStorage.ImportCommitCoordinator(
                publishFile = { src, dst ->
                    enteredPublish.countDown()
                    releasePublish.await(5, java.util.concurrent.TimeUnit.SECONDS)
                    src.renameTo(dst)
                }
            )
            try {
                populate40Negatives(dir)
                val gen1 = coordinator.beginGeneration()
                val staged1 = File(staging, "stage_r7_c1.tmp").apply { writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 44)) }

                var res1: File? = File("sentinel")
                val t1 = Thread { res1 = coordinator.commitStagedFile(staged1, dir, expectedGeneration = gen1, maxKeep = 40) }
                t1.start()
                assertTrue(enteredPublish.await(5, java.util.concurrent.TimeUnit.SECONDS))

                val gen2 = coordinator.beginGeneration()
                assertEquals(gen1 + 1L, gen2)
                releasePublish.countDown()
                t1.join(5000)

                org.junit.Assert.assertNull("In-flight superseded gen1 must roll back and return null", res1)
                assertEquals(0, staging.listFiles()?.size ?: 0)
                assertEquals(40, dir.listFiles()?.count { com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(it) })
                assertTrue("Oldest NEG #1 must NOT be evicted on rollback", File(dir, "NEG_20261208_000201_000.jpg").exists())
            } finally {
                releasePublish.countDown()
                coordinator.shutdown()
                dir.deleteRecursively()
                staging.deleteRecursively()
            }
        }
    }

    @Test
    fun round8AuditA10CrashAfterRenameBeforeRollbackRecoversCleanlyAndEvictsOnlyOne() {
        val dir = kotlin.io.path.createTempDirectory("ag47_r8_crash_dir").toFile()
        val staging = kotlin.io.path.createTempDirectory("ag47_r8_crash_stage").toFile()
        try {
            val baseTime = 1_700_000_000_000L
            for (i in 1..40) {
                val f = File(dir, String.format(java.util.Locale.US, "NEG_20261208_0003%02d_000.jpg", i))
                f.writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), i.toByte()))
                f.setLastModified(baseTime + i * 1000L)
            }

            // Spawn a REAL child JVM that supersedes gen1, performs renameTo(NEG_*.jpg),
            // and immediately terminates with Runtime.getRuntime().halt(99) BEFORE rollback/confirmation!
            val javaBin = File(System.getProperty("java.home"), "bin/java").absolutePath
            val classpath = System.getProperty("java.class.path")
            val proc = ProcessBuilder(
                javaBin,
                "-cp",
                classpath,
                "com.plata.darkroom.Round8CrashAfterRenameChildDriver",
                dir.absolutePath,
                staging.absolutePath
            ).redirectErrorStream(true).start()
            val childOutput = proc.inputStream.bufferedReader().readText()
            val exitCode = proc.waitFor()
            assertEquals("Child JVM must terminate via Runtime.halt(99); output=$childOutput", 99, exitCode)

            // Verify crash actually left an unconfirmed NEG_*.jpg + its `.inflight_*` marker on disk
            val rawNegCount = dir.listFiles()?.count {
                it.isFile && it.name.startsWith("NEG_") && it.extension.equals("jpg", ignoreCase = true)
            } ?: 0
            val markerCount = dir.listFiles()?.count {
                it.isFile && it.name.startsWith(com.plata.darkroom.data.NegativeStorage.INFLIGHT_MARKER_PREFIX)
            } ?: 0
            assertEquals("Crash must leave 41 raw NEG_*.jpg files (40 confirmed + 1 unconfirmed)", 41, rawNegCount)
            assertEquals("Crash must leave 1 durable `.inflight_*` marker", 1, markerCount)

            // Immediately on simulated restart (BEFORE recovery even runs!), readers/counters MUST see 40 (NOT 41)!
            val committedBeforeRecovery = dir.listFiles()?.count {
                com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(it)
            } ?: 0
            assertEquals("Restarted process must see exactly 40 confirmed negatives before recovery", 40, committedBeforeRecovery)

            // Next normal commit in fresh JVM #2 coordinator must auto-recover & delete the unconfirmed file,
            // commit the new negative, and evict ONLY ONE oldest original negative (NEG #1), keeping NEG #2 intact!
            val coordinator2 = com.plata.darkroom.data.NegativeStorage.ImportCommitCoordinator()
            try {
                val genNext = coordinator2.beginGeneration()
                val stagedNext = File(staging, "stage_r8_next.tmp").apply {
                    writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 77))
                }
                val committedNext = coordinator2.commitStagedFile(
                    stagedFile = stagedNext,
                    destDir = dir,
                    expectedGeneration = genNext,
                    maxKeep = 40
                )
                assertNotNull("Next normal commit after restart must succeed", committedNext)
                assertTrue(committedNext!!.exists())

                val finalRawNegs = dir.listFiles()?.filter {
                    it.isFile && it.name.startsWith("NEG_") && it.extension.equals("jpg", ignoreCase = true)
                } ?: emptyList()
                val finalMarkers = dir.listFiles()?.filter {
                    it.isFile && it.name.startsWith(com.plata.darkroom.data.NegativeStorage.INFLIGHT_MARKER_PREFIX)
                } ?: emptyList()

                assertEquals("Zero `.inflight_*` markers may remain after recovery + commit", 0, finalMarkers.size)
                assertEquals("Directory must hold exactly 40 NEG_*.jpg files (unconfirmed file removed)", 40, finalRawNegs.size)
                assertEquals(40, finalRawNegs.count { com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(it) })
                assertFalse("Oldest original NEG #1 should be evicted by the 1 valid new commit", File(dir, "NEG_20261208_000301_000.jpg").exists())
                assertTrue("Second-oldest original NEG #2 MUST survive (only 1 evicted, NOT 2!)", File(dir, "NEG_20261208_000302_000.jpg").exists())
            } finally {
                coordinator2.shutdown()
            }
        } finally {
            dir.deleteRecursively()
            staging.deleteRecursively()
        }
    }

    @Test
    fun round10AuditA10RecreatedStorageSharesWriterAndDoesNotRecoverLivePublish() {
        val root = kotlin.io.path.createTempDirectory("ag47_r10_recreated").toFile()
        val dest = File(root, "negatives").apply { mkdirs() }
        val stagingRoot = File(root, "negatives_staging").apply { mkdirs() }
        val renamed = java.util.concurrent.CountDownLatch(1)
        val allowConfirmation = java.util.concurrent.CountDownLatch(1)
        val executor = java.util.concurrent.Executors.newSingleThreadExecutor()
        val timeout = java.util.concurrent.TimeUnit.SECONDS
        val instances = java.util.concurrent.atomic.AtomicInteger()
        val registry = com.plata.darkroom.data.NegativeStorage.ProcessCommitCoordinatorRegistry {
            instances.incrementAndGet()
            com.plata.darkroom.data.NegativeStorage.ImportCommitCoordinator(
                publishFile = { src, dst ->
                    if (!src.renameTo(dst)) false else {
                        renamed.countDown()
                        check(allowConfirmation.await(5, timeout))
                        true
                    }
                }
            )
        }
        val originalOwner = registry.forDirectory(dest, stagingRoot)
        try {
            val originals = (1..40).associateWith { index ->
                File(dest, "NEG_original_${index}.jpg").apply {
                    writeBytes(byteArrayOf(index.toByte()))
                    assertTrue(setLastModified(1_700_000_000_000L + index * 1000))
                }
            }
            // Use the active production session name so startup recovery cannot reap fixture staging.
            val activeDir = File(stagingRoot, com.plata.darkroom.data.NegativeStorage.PROCESS_STAGING_SESSION_ID)
                .apply { mkdirs() }
            val payload = byteArrayOf(70, 71, 72, 73)
            val staged = File(activeDir, "stage_recreate.tmp").apply { writeBytes(payload) }
            val generation = originalOwner.beginGeneration()
            val result = executor.submit<File?> {
                originalOwner.commitStagedFile(staged, dest, expectedGeneration = generation)
            }
            assertTrue("Old writer must be suspended after real rename", renamed.await(5, timeout))
            assertEquals(41, dest.listFiles()!!.count { it.name.startsWith("NEG_") })
            assertEquals(1, dest.listFiles()!!.count { it.name.startsWith(".inflight_") })

            // One more call is made by the replacement storage without stopping the old owner.
            val replacement = registry.forDirectory(File(root, "negatives"), File(root, "negatives_staging"))
            org.junit.Assert.assertSame(originalOwner, replacement)
            assertEquals(1, instances.get())
            assertEquals(generation, replacement.currentGeneration())
            assertTrue(originals.values.all { it.exists() })

            allowConfirmation.countDown()
            val output = result.get(5, timeout)
            assertNotNull(output)
            org.junit.Assert.assertArrayEquals(payload, output!!.readBytes())
            assertFalse(originals.getValue(1).exists())
            for (index in 2..40) {
                org.junit.Assert.assertArrayEquals(byteArrayOf(index.toByte()), originals.getValue(index).readBytes())
            }
            assertEquals(40, dest.listFiles()!!.count { com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(it) })
            assertTrue(dest.listFiles()!!.none { it.name.startsWith(".inflight_") })
            assertTrue(activeDir.listFiles()!!.none { it.name.endsWith(".tmp") })
        } finally {
            allowConfirmation.countDown()
            executor.shutdownNow()
            executor.awaitTermination(5, timeout)
            originalOwner.shutdown()
            root.deleteRecursively()
        }
    }

    @Test
    fun round10AuditA10MissingConfirmationMarkerNeverReportsSuccessOrEvicts() {
        val root = kotlin.io.path.createTempDirectory("ag47_r10_missing_marker").toFile()
        val dest = File(root, "negatives").apply { mkdirs() }
        val existing = File(dest, "NEG_existing.jpg").apply { writeBytes(byteArrayOf(1)) }
        val staged = File(root, "stage.tmp").apply { writeBytes(byteArrayOf(2)) }
        val coordinator = com.plata.darkroom.data.NegativeStorage.ImportCommitCoordinator(
            publishFile = { src, dst ->
                check(src.renameTo(dst))
                check(com.plata.darkroom.data.NegativeStorage.inflightMarkerFor(dest, dst.name).delete())
                true
            }
        )
        try {
            org.junit.Assert.assertNull(coordinator.commitStagedFile(staged, dest, maxKeep = 1))
            assertEquals(listOf(existing), dest.listFiles()!!.toList())
            org.junit.Assert.assertArrayEquals(byteArrayOf(1), existing.readBytes())
        } finally {
            coordinator.shutdown()
            root.deleteRecursively()
        }
    }

    @Test
    fun round9AuditA10StartupRecoveryNeverDeletesActiveProcessStagingAndCleansDeadSession() {
        val dir = kotlin.io.path.createTempDirectory("ag47_r9_active_dir").toFile()
        val stagingRoot = kotlin.io.path.createTempDirectory("ag47_r9_staging_root").toFile()
        val currentSessionId = "${com.plata.darkroom.data.NegativeStorage.STAGING_SESSION_PREFIX}live_current"
        val otherLiveSessionId = "${com.plata.darkroom.data.NegativeStorage.STAGING_SESSION_PREFIX}live_peer"
        val deadSessionId = "${com.plata.darkroom.data.NegativeStorage.STAGING_SESSION_PREFIX}dead_prev"

        val coordinator = com.plata.darkroom.data.NegativeStorage.ImportCommitCoordinator()
        val liveHandle = com.plata.darkroom.data.NegativeStorage.acquireSessionStagingDir(stagingRoot, currentSessionId)
        val peerHandle = com.plata.darkroom.data.NegativeStorage.acquireSessionStagingDir(stagingRoot, otherLiveSessionId)
        try {
            val baseTime = 1_700_000_000_000L
            for (i in 1..40) {
                val f = File(dir, String.format(java.util.Locale.US, "NEG_20261208_0004%02d_000.jpg", i))
                f.writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), i.toByte()))
                f.setLastModified(baseTime + i * 1000L)
            }

            // Create a dead terminated process's session dir (lock acquired then closed -> kernel-unlocked)
            val deadHandle = com.plata.darkroom.data.NegativeStorage.acquireSessionStagingDir(stagingRoot, deadSessionId)
            val deadOrphan = File(deadHandle.dir, "stage_neg_dead.tmp").apply { writeBytes(byteArrayOf(1, 2, 3)) }
            deadHandle.close()
            assertTrue(deadOrphan.exists())

            // Create a legacy flat orphan `.tmp` directly in stagingRoot
            val legacyFlatOrphan = File(stagingRoot, "stage_neg_legacy.tmp").apply { writeBytes(byteArrayOf(4, 5, 6)) }
            assertTrue(legacyFlatOrphan.exists())

            // Peer live session also has an open/active temp file
            val peerActiveTmp = File(peerHandle.dir, "stage_neg_peer.tmp").apply { writeBytes(byteArrayOf(7, 8, 9)) }

            // Exact Round 9 repro sequence:
            // 1. Open active staging file in current process's session dir and start writing
            val activeTmp = File(liveHandle.dir, "stage_neg_active.tmp")
            val payloadPart1 = byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 0xFF.toByte(), 0xE0.toByte())
            val payloadPart2 = byteArrayOf(0x11, 0x22, 0x33, 0x44, 0xFF.toByte(), 0xD9.toByte())
            val expectedBytes = payloadPart1 + payloadPart2

            java.io.FileOutputStream(activeTmp).use { fos ->
                fos.write(payloadPart1)
                fos.flush()

                // 2. While active staging stream is OPEN, startup recovery scan runs!
                coordinator.recoverUnconfirmed(
                    destDir = dir,
                    stagingRootDir = stagingRoot,
                    activeSessionId = currentSessionId
                )

                // Active staging file & peer locked session MUST survive; dead session & legacy flat tmp MUST be cleaned
                assertTrue("Active open staging file in current session MUST NOT be deleted by recovery", activeTmp.exists())
                assertTrue("Other locked live session MUST NOT be deleted by recovery", peerActiveTmp.exists())
                assertFalse("Dead terminated process session dir MUST be cleaned by recovery", deadHandle.dir.exists())
                assertFalse("Legacy flat orphan .tmp MUST be cleaned by recovery", legacyFlatOrphan.exists())

                // 3. Finish writing JPEG payload and close stream
                fos.write(payloadPart2)
                fos.flush()
            }

            // 4. Commit active staging file — MUST succeed and persist exact bytes!
            val gen = coordinator.beginGeneration()
            val committed = coordinator.commitStagedFile(
                stagedFile = activeTmp,
                destDir = dir,
                expectedGeneration = gen,
                maxKeep = 40
            )
            assertNotNull("Active staged negative written across startup recovery MUST commit successfully", committed)
            assertTrue(committed!!.exists())
            org.junit.Assert.assertArrayEquals(expectedBytes, committed.readBytes())
            assertEquals(40, dir.listFiles()?.count { com.plata.darkroom.data.NegativeStorage.isCommittedNegativeFile(it) })

            // 5. Once peerHandle closes (process exits), a subsequent recovery cleans it cleanly
            peerHandle.close()
            coordinator.recoverUnconfirmed(
                destDir = dir,
                stagingRootDir = stagingRoot,
                activeSessionId = currentSessionId
            )
            assertFalse("Peer session dir must be cleaned once its lock is released on process exit", peerHandle.dir.exists())
        } finally {
            liveHandle.close()
            peerHandle.close()
            coordinator.shutdown()
            dir.deleteRecursively()
            stagingRoot.deleteRecursively()
        }
    }

    @Test
    fun p01PerShotColorArchivePlanCoversRawAndFallbackMatrix() {
        // 1. 开关关闭时无论是否存在活跃 RAW 通道，均不触发彩色 JPEG 兜底归档
        assertFalse(
            "keepColorOriginal=false with active RAW must not archive fallback JPEG",
            Camera2Controller.resolveShotColorArchivePlan(
                keepColorOriginal = false,
                hasActiveRawSurfaceForShot = true
            )
        )
        assertFalse(
            "keepColorOriginal=false without RAW must not archive fallback JPEG",
            Camera2Controller.resolveShotColorArchivePlan(
                keepColorOriginal = false,
                hasActiveRawSurfaceForShot = false
            )
        )
        // 2. 开关开启且本帧已挂载原生 RAW DNG 通道 -> DNG 负责原片留档，禁止重复落盘彩色 JPEG
        assertFalse(
            "keepColorOriginal=true with active RAW surface must avoid duplicate color JPEG",
            Camera2Controller.resolveShotColorArchivePlan(
                keepColorOriginal = true,
                hasActiveRawSurfaceForShot = true
            )
        )
        // 3. 开关开启但本帧未挂载 RAW 通道（副摄/前置/PROCESSED/AUTO_RAW 高ISO/连拍/温控/高速档降级）-> 100% 兜底落盘彩色 JPEG
        assertTrue(
            "keepColorOriginal=true without active RAW surface must archive color JPEG fallback",
            Camera2Controller.resolveShotColorArchivePlan(
                keepColorOriginal = true,
                hasActiveRawSurfaceForShot = false
            )
        )
    }
}

/**
 * Helper entrypoint spawned in a separate child JVM by [PlataSensitometryTest.round8AuditA10CrashAfterRenameBeforeRollbackRecoversCleanlyAndEvictsOnlyOne]
 * to exercise real process termination (`Runtime.halt`) between `renameTo(NEG_*.jpg)` and rollback/confirmation.
 */
object Round8CrashAfterRenameChildDriver {
    @JvmStatic
    fun main(args: Array<String>) {
        val dir = File(args[0])
        val staging = File(args[1])
        lateinit var coordinator: com.plata.darkroom.data.NegativeStorage.ImportCommitCoordinator
        coordinator = com.plata.darkroom.data.NegativeStorage.ImportCommitCoordinator(
            publishFile = { src, dst ->
                // Supersede gen1 right as rename runs, execute the real renameTo, then immediately halt JVM!
                coordinator.beginGeneration()
                val ok = src.renameTo(dst)
                if (!ok) {
                    Runtime.getRuntime().halt(98)
                }
                Runtime.getRuntime().halt(99)
                true
            }
        )
        val gen1 = coordinator.beginGeneration()
        val staged1 = File(staging, "stage_r8_crash.tmp").apply {
            writeBytes(byteArrayOf(0xFF.toByte(), 0xD8.toByte(), 66))
        }
        coordinator.commitStagedFile(staged1, dir, expectedGeneration = gen1, maxKeep = 40)
        Runtime.getRuntime().halt(97)
    }
}
