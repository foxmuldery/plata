package com.plata.darkroom.model

import java.util.Locale

/**
 * 6-stop Zone-Focus vernier scale grounded in Report #7 thin-lens optical physics.
 * Default stop is 2.5m (harmonic optimum for 1/1.28"-1" wide smartphone main cameras).
 */
enum class SuperSnapFocusStop(
    val label: String,
    val distanceMeters: Double?,
    val diopters: Float
) {
    M1_0("1.0m", 1.0, 1.0f),
    M1_5("1.5m", 1.5, 0.67f),
    M2_0("2.0m", 2.0, 0.50f),
    M2_5("2.5m", 2.5, 0.40f),
    M3_0("3.0m", 3.0, 0.33f),
    INF("∞", null, 0.0f);

    val isHomeDefault: Boolean get() = this == M2_5

    companion object {
        val DEFAULT = M2_5
    }
}

data class ThinLensDOFRange(
    val hyperfocalStdM: Double,
    val hyperfocalStrictM: Double,
    val nearStdM: Double,
    val farStdM: Double?,
    val nearStrictM: Double,
    val farStrictM: Double?
) {
    val formattedStandard: String
        get() {
            val nearStr = String.format(Locale.US, "%.2f", nearStdM)
            val farStr = farStdM?.let { if (it >= 100.0) "∞" else String.format(Locale.US, "%.1fm", it) } ?: "∞"
            return "$nearStr–$farStr"
        }

    val formattedStrict4K: String
        get() {
            val nearStr = String.format(Locale.US, "%.2f", nearStrictM)
            val farStr = farStrictM?.let { if (it >= 100.0) "∞" else String.format(Locale.US, "%.1fm", it) } ?: "∞"
            return "$nearStr–$farStr"
        }
}

object ThinLensDOFSolver {
    fun compute(
        distanceMeters: Double?,
        focalMm: Double = 6.76,
        aperture: Double = 1.78,
        sensorDiagMm: Double = 12.255
    ): ThinLensDOFRange {
        val fM = focalMm / 1000.0
        val cocStdM = (sensorDiagMm / 1500.0) / 1000.0
        val cocStrictM = (sensorDiagMm / 2500.0) / 1000.0

        val hStd = (fM * fM) / (aperture * cocStdM) + fM
        val hStrict = (fM * fM) / (aperture * cocStrictM) + fM

        fun limits(s: Double?, h: Double): Pair<Double, Double?> {
            if (s == null) return h to null
            val dn = (s * (h - fM)) / (h + s - 2.0 * fM)
            val df = if (s >= h) null else (s * (h - fM)) / (h - s)
            return dn.coerceAtLeast(0.05) to df
        }

        val (nStd, fStd) = limits(distanceMeters, hStd)
        val (nStr, fStr) = limits(distanceMeters, hStrict)
        return ThinLensDOFRange(hStd, hStrict, nStd, fStd, nStr, fStr)
    }
}

enum class SuperSnapShutterTier(val label: String) {
    CRISP_DAYLIGHT("1/500s+"),
    DUSK_FALLBACK("1/250s"),
    LOW_LIGHT_WARN("1/125s");

    val isBlurRisk: Boolean get() = this == LOW_LIGHT_WARN
}

object SuperSnapExposurePolicy {
    const val DEFAULT_HIGHLIGHT_PROTECTION_EV: Float = -0.5f

    fun tierForShutterLabel(label: String): SuperSnapShutterTier {
        val cleaned = label.replace("s", "").trim()
        val secs = if (cleaned.startsWith("1/")) {
            val denom = cleaned.removePrefix("1/").toDoubleOrNull() ?: 500.0
            if (denom > 0.0) 1.0 / denom else 1.0 / 500.0
        } else {
            cleaned.toDoubleOrNull() ?: (1.0 / 500.0)
        }
        return when {
            secs <= 1.0 / 450.0 -> SuperSnapShutterTier.CRISP_DAYLIGHT
            secs <= 1.0 / 200.0 -> SuperSnapShutterTier.DUSK_FALLBACK
            else -> SuperSnapShutterTier.LOW_LIGHT_WARN
        }
    }

    fun evaluate(ev100: Double): Triple<Int, Int, SuperSnapShutterTier> = when {
        ev100 >= 6.1 -> Triple(500, 1600, SuperSnapShutterTier.CRISP_DAYLIGHT)
        ev100 >= 4.1 -> Triple(250, 3200, SuperSnapShutterTier.DUSK_FALLBACK)
        else -> Triple(125, 3200, SuperSnapShutterTier.LOW_LIGHT_WARN)
    }
}

enum class SuperSnapRollFormat(val capacity: Int?, val shortLabel: String) {
    ROLL_24(24, "24张卷"),
    ROLL_36(36, "36张卷"),
    SESSION_BAG(null, "暗袋 ∞");

    fun next(): SuperSnapRollFormat {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }
}

enum class ChinagraphMark {
    NONE,
    REJECT,
    KEEPER,
    PRINT
}

data class SuperSnapFrame(
    val id: String,
    val frameIndex: Int,
    val capturedAtMs: Long,
    val focusDistanceLabel: String,
    val shutterLabel: String,
    val iso: Int,
    val evBias: Float,
    val rollDegrees: Float,
    val isBlurWarning: Boolean,
    val imageFileName: String,
    val thumbFileName: String,
    val mark: ChinagraphMark = ChinagraphMark.NONE,
    val negativeName: String? = null
) {
    val frameCode: String get() = "${frameIndex}A"
}

data class SuperSnapRoll(
    val id: String,
    val createdAtMs: Long,
    val developedAtMs: Long? = null,
    val format: SuperSnapRollFormat = SuperSnapRollFormat.ROLL_24,
    val stockId: String = "street_400",
    val stockCode: String = "STREET 400",
    val filterCode: String = "OFF",
    val frames: List<SuperSnapFrame> = emptyList()
) {
    val counterLabel: String
        get() = format.capacity?.let { String.format(Locale.US, "%03d / %03d", frames.size, it) }
            ?: String.format(Locale.US, "%03d / ∞", frames.size)

    val isAtCapacity: Boolean
        get() = format.capacity?.let { frames.size >= it } ?: false
}

/** Keep page metadata only. A retry skips gallery writes already confirmed for this exact page. */
internal class ContactSheetExport {
    private val busy = java.util.concurrent.atomic.AtomicBoolean()
    private val saved = java.util.concurrent.ConcurrentHashMap<String, MutableMap<Int, SuperSnapRoll>>()

    fun forget(rollId: String) { saved.remove(rollId) }

    fun export(roll: SuperSnapRoll, save: (SuperSnapRoll) -> Boolean): Boolean {
        if (roll.frames.isEmpty() || !busy.compareAndSet(false, true)) return false
        try {
            val pages = saved.getOrPut(roll.id) { mutableMapOf() }
            for (start in roll.frames.indices step 36) {
                val page = roll.copy(frames = roll.frames.subList(start, minOf(start + 36, roll.frames.size)).toList())
                if (pages[start] == page) continue
                if (!save(page)) return false
                pages[start] = page
            }
            forget(roll.id)
            return true
        } finally { busy.set(false) }
    }
}
