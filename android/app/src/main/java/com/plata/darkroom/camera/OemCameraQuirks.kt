package com.plata.darkroom.camera

import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * Pure-Kotlin Android Camera2 OEM compatibility layer grounded in the 2022–2026 multi-camera
 * architecture audit (`docs/references/android-camera2-multi-cam-research-2026-12.md`) and AOSP
 * CameraX `camera-camera2` quirks. 100% JVM-testable with zero Android framework stubs.
 */
object OemCameraQuirks {

    /**
     * AOSP CameraX `ExcludePhysicalCameraIdQuirk`: physical sub-camera IDs that hang or disconnect
     * if bound directly via `OutputConfiguration.setPhysicalCameraId()`. Read their characteristics
     * for focal discovery only; always drive lens switching via logical `"0"` `CONTROL_ZOOM_RATIO`.
     */
    private val EXCLUDE_PHYSICAL_STREAM_MODELS: Map<String, Set<String>> = mapOf(
        "SM-S938" to setOf("2", "3", "4"),   // Galaxy S25 Ultra
        "SM-S931" to setOf("2", "3", "4"),   // Galaxy S25
        "SM-S921" to setOf("2", "6"),        // Galaxy S24
        "SM-F956" to setOf("2", "5", "6"),   // Galaxy Z Fold 6 (Global)
        "SM-F966" to setOf("2", "5", "6"),   // Galaxy Z Fold 6 (US)
        "SM-F968" to setOf("2", "3", "4"),   // Galaxy Z Fold 6 Ultra
        "SM-F741" to setOf("2", "5"),        // Galaxy Z Flip 6 (Global)
        "SM-F766" to setOf("2", "3", "4"),   // Galaxy Z Flip 6
        "2410DPN6CC" to setOf("2", "3", "4"), // Xiaomi 15 Pro (haotian)
        "24129PN74" to setOf("2", "3", "4"), // Xiaomi 15 Pro (alt SKU)
        "25010PN30" to setOf("2", "3", "4"), // Xiaomi 15 Ultra
        "PHT110" to setOf("2", "3"),         // OPPO Find N3 Flip
        "CPH2437" to setOf("2"),             // OPPO Find N2 Flip
        "XQ-DQ72" to setOf("2", "3", "4")    // Sony Xperia 1 V
    )

    fun isPhysicalStreamExcluded(model: String, physicalId: String): Boolean {
        val upper = model.uppercase()
        return EXCLUDE_PHYSICAL_STREAM_MODELS.entries.any { (prefix, ids) ->
            upper.startsWith(prefix) && physicalId in ids
        }
    }

    /**
     * Qualcomm CamX HAL on OPPO / OnePlus / Realme rejects simultaneous Preview + RAW_SENSOR + JPEG
     * streams with error `-38` (`SimultaneousRawJpegNotSupportedQuirk`) or drops logical RAW.
     */
    fun forbidSimultaneousRawAndJpeg(manufacturer: String): Boolean =
        manufacturer.trim().lowercase() in setOf("oppo", "oneplus", "realme")

    /**
     * On Xiaomi / Redmi / POCO and Sony HALs, attaching a simultaneous RAW_SENSOR output stream
     * disables hardware MFNR (multi-frame noise reduction) & HDR on the JPEG develop stream.
     * Keep AUTO_RAW on clean PRIVATE+JPEG (preserving full MFNR sharpness/denoising); only open
     * RAW_SENSOR when the user explicitly opts into FORCE_RAW.
     */
    fun forbidAutoRawStream(manufacturer: String): Boolean =
        manufacturer.trim().lowercase() in setOf("xiaomi", "redmi", "poco", "sony")

    /**
     * Motorola razr 5G hangs with permanent black preview under `EXTENSION_BOKEH`.
     */
    fun isBokehExtensionBlacklisted(manufacturer: String, model: String): Boolean =
        manufacturer.equals("motorola", ignoreCase = true) && model.contains("razr 5G", ignoreCase = true)

    /**
     * Aligns a raw physical telephoto optical ratio (`teleEq / wideEq`) to the OEM HAL's actual
     * `CONTROL_ZOOM_RATIO` optical switch threshold so logical multi-camera HAL reliably engages
     * the physical telephoto lens instead of staying on 1x wide digital crop.
     *
     * Preserves non-integer optical ratios such as vivo X200 Ultra `2.4x` (35mm main + 85mm tele),
     * vivo X100U/X200P `3.7x`, and Xiaomi 15U / vivo X100P `4.3x` without distorting them.
     */
    fun alignToHalSwitchThreshold(manufacturer: String, rawGeomRatio: Float): Float {
        val mfg = manufacturer.trim().lowercase()
        return when {
            // Google Pixel 7–11 Pro / Fold 5x periscope (4.39x–4.88x optical -> 5.0x HAL threshold)
            mfg == "google" && rawGeomRatio in 4.20f..4.99f -> 5.00f
            // Sony Xperia 1 V / VI / VII 85mm periscope start (3.54x optical -> 3.68x HAL step)
            mfg == "sony" && rawGeomRatio in 3.45f..3.67f -> 3.68f
            // OPPO / OnePlus / Realme 65–70mm (2.84x -> 3.0x) and 135mm (5.87x -> 6.0x)
            mfg in setOf("oppo", "oneplus", "realme") && rawGeomRatio in 2.75f..2.99f -> 3.00f
            mfg in setOf("oppo", "oneplus", "realme") && rawGeomRatio in 5.80f..5.99f -> 6.00f
            // Samsung 3x (2.77x–2.99x -> 3.0x), 5x (4.80x–4.99x -> 5.0x), 10x (9.60x–9.99x -> 10.0x)
            mfg == "samsung" && rawGeomRatio in 2.70f..2.99f -> 3.00f
            mfg == "samsung" && rawGeomRatio in 4.80f..4.99f -> 5.00f
            mfg == "samsung" && rawGeomRatio in 9.60f..9.99f -> 10.00f
            // Generic canonical switch buckets (manufacturer unknown or other OEMs)
            rawGeomRatio in 1.85f..2.00f -> 2.00f
            rawGeomRatio in 2.70f..3.00f -> 3.00f
            rawGeomRatio in 4.35f..5.00f -> 5.00f
            rawGeomRatio in 9.40f..10.00f -> 10.00f
            else -> {
                val nearestInt = rawGeomRatio.roundToInt().toFloat()
                if (nearestInt >= 2.0f && rawGeomRatio < nearestInt && (nearestInt - rawGeomRatio) <= 0.15f) {
                    nearestInt
                } else {
                    rawGeomRatio
                }
            }
        }
    }

    /**
     * Zoom-aware JPEG quality: bump to 100 when zoomed (>1.01x) to avoid magnified 8x8 DCT blocks.
     */
    fun stillCaptureJpegQuality(zoomRatio: Float): Byte =
        if (zoomRatio > 1.01f) 100.toByte() else 97.toByte()

    /**
     * 3-Tier golden pixel-binning JPEG resolution selector:
     * - Unions regular + API 23+ `getHighResolutionOutputSizes` (never touching `MAXIMUM_RESOLUTION`).
     * - Filters known corrupted HAL entries (e.g. Redmi Note 9 Pro `joyeuse` 9280x6944).
     * - Uses `±0.015` 4:3 ratio tolerance so Google Pixel `4080x3072` (`1.3281`) qualifies cleanly
     *   alongside strict 4:3 (`3648x2736`, `4000x3000`, `4032x3024`, `4080x3060`, `4096x3072`, `4624x3468`).
     * - Tier 1: `[3400, 4700]` long edge (10MP–16MP golden binning band) -> max pixel area.
     * - Tier 2: `[2400, 3399]` long edge (8MP ultrawide/front safe fallback) -> max pixel area.
     * - Tier 3: `<= 5500` long edge max area (blocks unbinned 48/50/64/200MP slow/OOM modes).
     */
    fun selectGolden43JpegDimensions(
        regularSizes: List<Pair<Int, Int>>,
        highResSizes: List<Pair<Int, Int>> = emptyList(),
        deviceName: String = ""
    ): Pair<Int, Int> {
        val candidates = (regularSizes + highResSizes)
            .distinct()
            .filter { (w, h) -> w > 0 && h > 0 }
            .filterNot { (w, h) ->
                deviceName.equals("joyeuse", ignoreCase = true) &&
                    maxOf(w, h) == 9280 && minOf(w, h) == 6944
            }
        if (candidates.isEmpty()) return 4000 to 3000

        val native43 = candidates.filter { (w, h) ->
            val ratio = maxOf(w, h).toDouble() / minOf(w, h).toDouble()
            abs(ratio - (4.0 / 3.0)) <= 0.015
        }

        val tier1 = native43.filter { (w, h) -> maxOf(w, h) in 3400..4700 }
        if (tier1.isNotEmpty()) return tier1.maxBy { (w, h) -> w.toLong() * h.toLong() }

        val tier2 = native43.filter { (w, h) -> maxOf(w, h) in 2400..3399 }
        if (tier2.isNotEmpty()) return tier2.maxBy { (w, h) -> w.toLong() * h.toLong() }

        native43.filter { (w, h) -> maxOf(w, h) <= 5500 }
            .maxByOrNull { (w, h) -> w.toLong() * h.toLong() }
            ?.let { return it }

        return candidates.filter { (w, h) -> maxOf(w, h) <= 4700 }
            .maxByOrNull { (w, h) -> w.toLong() * h.toLong() }
            ?: candidates.minBy { (w, h) -> w.toLong() * h.toLong() }
    }

    /**
     * Safe 4:3 preview SurfaceTexture size selector: prefers 4:3 (`±0.015`) within `[960, 1600]`
     * long edge (`1440x1080` / `1600x1200`), avoiding AOSP Issue 365877975 (`1920x1440` stalls).
     */
    fun selectSafe43PreviewDimensions(sizes: List<Pair<Int, Int>>): Pair<Int, Int> {
        val valid = sizes.filter { (w, h) -> w > 0 && h > 0 }
        if (valid.isEmpty()) return 1280 to 960
        val native43 = valid.filter { (w, h) ->
            val ratio = maxOf(w, h).toDouble() / minOf(w, h).toDouble()
            abs(ratio - (4.0 / 3.0)) <= 0.015
        }
        native43.filter { (w, h) -> maxOf(w, h) in 960..1600 }
            .maxByOrNull { (w, h) -> w.toLong() * h.toLong() }
            ?.let { return it }

        native43.filter { (w, h) -> maxOf(w, h) <= 1600 }
            .maxByOrNull { (w, h) -> w.toLong() * h.toLong() }
            ?.let { return it }

        return valid.filter { (w, h) -> maxOf(w, h) <= 1600 }
            .minByOrNull { (w, h) ->
                val ratio = maxOf(w, h).toDouble() / minOf(w, h).toDouble()
                abs(ratio - 4.0 / 3.0) * 10000.0 - (w.toLong() * h.toLong()) / 100000.0
            } ?: (1280 to 960)
    }

    data class RawPhysicalLensCandidate(
        val id: String,
        val focalLengthMm: Float,
        val sensorAreaMm2: Float,
        val pixelCount: Long,
        val minFocusDistanceDiopters: Float,
        val eq35mmExact: Float,
        val isColorRgb: Boolean,
        val isSubSensor: Boolean = true
    )

    /**
     * 5-step fake-lens & virtual ISZ crop deduplication pipeline:
     * 1) Rejects <=2.3MP filler macro/depth lenses and <=5.2MP fixed-focus top-level fillers.
     * 2) Prefers true RGB sensors over MONO/NIR auxiliary sensors when RGB sensors exist.
     * 3) Clusters physical sub-cameras by 0.1mm physical focal length and retains ONLY the largest
     *    `sensorAreaMm2` parent sensor — stripping Pixel's virtual 2x ISZ crop nodes (sub-IDs 5/6)
     *    whose physical focal length matches the parent lens with half the sensor dimensions.
     * 4) Deduplicates remaining lenses within 3.5mm 35mm-equivalent tolerance.
     */
    fun filterAndClusterOpticalLenses(
        candidates: List<RawPhysicalLensCandidate>
    ): List<Camera2Controller.Companion.PhysicalLensSpec> {
        val valid = candidates.filter { c ->
            c.focalLengthMm > 0f &&
                c.sensorAreaMm2 > 0f &&
                c.eq35mmExact in 10f..280f &&
                c.pixelCount > 2_300_000L &&
                !(c.pixelCount <= 5_200_000L && c.minFocusDistanceDiopters == 0f && !c.isSubSensor)
        }
        if (valid.isEmpty()) return emptyList()

        val colorPreferred = if (valid.any { it.isColorRgb }) valid.filter { it.isColorRgb } else valid

        // Cluster by physical focal length (0.1mm bucket) and keep parent sensor with largest physical area
        val distinctOptical = colorPreferred
            .groupBy { (it.focalLengthMm * 10f).roundToInt() }
            .values
            .map { group -> group.maxBy { it.sensorAreaMm2 } }
            .sortedBy { it.eq35mmExact }

        val deduped = mutableListOf<Camera2Controller.Companion.PhysicalLensSpec>()
        for (item in distinctOptical) {
            if (deduped.none { abs(it.eq35mmExact - item.eq35mmExact) <= 3.5f }) {
                deduped.add(Camera2Controller.Companion.PhysicalLensSpec(item.id, item.eq35mmExact))
            }
        }
        return deduped
    }
}
