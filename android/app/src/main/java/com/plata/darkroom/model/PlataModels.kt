package com.plata.darkroom.model

import androidx.compose.ui.graphics.Color
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

enum class AppSurfaceMode {
    CAMERA,
    DARKROOM,
    PRINT_ROOM
}

/**
 * Three-tier Android hardware performance profile (1:1 iOS DevicePerformanceTier parity, #886):
 * - All tiers cap live viewfinder GL surface density at 2.0x to preserve high FPS & fast capture/export.
 * - Tiered live halation cascades and Darkroom/Catalog working texture caps; offscreen EXPOSE always stays full-res.
 */
enum class AndroidPerformanceTier(
    val code: String,
    val labelZh: String,
    val liveHalationMaxCascades: Int,
    val darkroomPreviewMaxEdge: Int,
    val catalogPreviewMaxEdge: Int
) {
    CLASSIC("CLASSIC", "经典流畅 (<=6GB)", liveHalationMaxCascades = 2, darkroomPreviewMaxEdge = 1600, catalogPreviewMaxEdge = 768),
    BALANCED("BALANCED", "均衡高帧 (8GB)", liveHalationMaxCascades = 3, darkroomPreviewMaxEdge = 2400, catalogPreviewMaxEdge = 1024),
    FLAGSHIP("FLAGSHIP", "旗舰高帧 (12GB+)", liveHalationMaxCascades = 4, darkroomPreviewMaxEdge = 3200, catalogPreviewMaxEdge = 1120);

    companion object {
        const val LIVE_VIEWFINDER_MAX_DENSITY: Float = 2.0f

        fun detect(context: android.content.Context?): AndroidPerformanceTier {
            if (context == null) return BALANCED
            return runCatching {
                val am = context.getSystemService(android.content.Context.ACTIVITY_SERVICE) as? android.app.ActivityManager
                val memInfo = android.app.ActivityManager.MemoryInfo()
                am?.getMemoryInfo(memInfo)
                val totalBytes = memInfo.totalMem
                when {
                    totalBytes <= 6_500_000_000L -> CLASSIC
                    totalBytes <= 9_000_000_000L -> BALANCED
                    else -> FLAGSHIP
                }
            }.getOrDefault(BALANCED)
        }
    }
}

enum class CameraFlashMode(
    val code: String,
    val labelZh: String
) {
    AUTO("AUTO", "自动"),
    ON("ON", "开启"),
    OFF("OFF", "已关闭");

    fun next(): CameraFlashMode = when (this) {
        AUTO -> ON
        ON -> OFF
        OFF -> AUTO
    }
}

/**
 * Physical optical glass contrast filters mounted in front of a monochrome lens.
 * Multiplied with each emulsion's spectral sensitivity in linear RGB space BEFORE
 * grayscale luminance conversion, preserving true subtractive color-to-tone separation.
 */
enum class OpticalColorFilter(
    val code: String,
    val labelZh: String,
    val transR: Float,
    val transG: Float,
    val transB: Float,
    val glassTint: Color
) {
    OFF(
        code = "OFF",
        labelZh = "无滤镜",
        transR = 1.00f,
        transG = 1.00f,
        transB = 1.00f,
        glassTint = Color(0xFF24262B)
    ),
    Y2(
        code = "Y2",
        labelZh = "Y2 黄镜",
        transR = 0.88f,
        transG = 0.84f,
        transB = 0.08f,
        glassTint = Color(0xFFE0B824)
    ),
    O2(
        code = "O2",
        labelZh = "O2 橙镜",
        transR = 0.88f,
        transG = 0.36f,
        transB = 0.005f,
        glassTint = Color(0xFFDB731F)
    ),
    R25(
        code = "R25",
        labelZh = "R25 红镜",
        transR = 0.62f,
        transG = 0.02f,
        transB = 0.000f,
        glassTint = Color(0xFFC72626)
    ),
    G11(
        code = "G11",
        labelZh = "G11 绿镜",
        transR = 0.16f,
        transG = 0.58f,
        transB = 0.10f,
        glassTint = Color(0xFF298F47)
    ),
    BM(
        code = "BM",
        labelZh = "BM 黑柔",
        transR = 1.00f,
        transG = 1.00f,
        transB = 1.00f,
        glassTint = Color(0xFF9EA3AD)
    ),
    ST(
        code = "ST",
        labelZh = "ST 星芒",
        transR = 1.00f,
        transG = 1.00f,
        transB = 1.00f,
        glassTint = Color(0xFFDCE6FA)
    );

    val isBlackMist: Boolean get() = this == BM
    val isStarFilter: Boolean get() = this == ST
    val prefersNightSample: Boolean get() = this == BM || this == ST

    val moodTaglineZh: String
        get() = when (this) {
            OFF -> "原色本底 · 自然灰阶"
            Y2 -> "轻压蓝天 · 街拍常挂"
            O2 -> "立体云层 · 砖石肌理"
            R25 -> "暴风暗天 · 高反差人像"
            G11 -> "细腻肤质 · 葱郁枝叶"
            BM -> "电影光晕 · 柔焦暗部"
            ST -> "夜景星芒 · 霓虹十字"
        }

    val shortNameZh: String
        get() = when (this) {
            OFF -> "无滤镜"
            Y2 -> "黄镜"
            O2 -> "橙镜"
            R25 -> "红镜"
            G11 -> "绿镜"
            BM -> "黑柔"
            ST -> "星芒"
        }

    val opticalSpecBadge: String
        get() = when (this) {
            OFF -> "UV 400nm"
            Y2 -> "492nm 长通"
            O2 -> "555nm 长通"
            R25 -> "600nm 长通"
            G11 -> "532nm 带通"
            BM -> "1/4 黑柔漫射"
            ST -> "4线十字衍射"
        }

    val filterFactorLabel: String
        get() = when (this) {
            OFF, BM, ST -> "0 EV"
            Y2 -> "+1 EV"
            O2, G11 -> "+2 EV"
            R25 -> "+3 EV"
        }

    val opticalSummaryZh: String
        get() = when (this) {
            OFF -> "全可见光谱直通，忠实呈现当前胶卷原始影调与银盐颗粒"
            Y2 -> "轻压蓝天凸显白云、轻微削减远景薄雾，日常街拍最百搭的常挂滤镜"
            O2 -> "显著压暗蓝天并强化云层与砖石肌理，同时柔化人像肤色瑕疵"
            R25 -> "强力滤除蓝绿光：天空压至暴风墨黑、建筑反差凌厉，暖肤红唇亮如瓷白"
            G11 -> "532nm 绿带通：提亮绿叶草地层次，同时压深唇色、雕琢细腻人像立体感"
            BM -> "微粒光学漫射：在高光与灯源边缘柔化出电影感辉光，暗部黑位依然扎实"
            ST -> "精密十字刻槽光学玻璃：夜景路灯、霓虹与水面反光点自然绽放四芒星光"
        }

    val toneImpactTags: List<Pair<String, Int>>
        get() = when (this) {
            OFF -> listOf("蓝天" to 0, "肤色" to 0, "绿叶" to 0)
            Y2 -> listOf("蓝天" to -1, "暖肤" to 1, "薄雾" to -1)
            O2 -> listOf("蓝天" to -2, "砖石/云层" to 2, "暖肤" to 1)
            R25 -> listOf("蓝天" to -2, "红唇/暖肤" to 2, "绿叶" to -1)
            G11 -> listOf("绿叶" to 2, "人像立体" to 1, "红唇" to -1)
            BM -> listOf("高光辉光" to 2, "肤质柔化" to 1, "暗部黑位" to 0)
            ST -> listOf("点光源星芒" to 2, "夜景氛围" to 2, "影调反差" to 0)
        }

    val spectralRowIndex: Int
        get() = when (this) {
            OFF, BM -> 0
            Y2 -> 1
            O2 -> 2
            R25 -> 3
            G11 -> 4
            ST -> 5
        }

    fun next(): OpticalColorFilter {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }

    companion object {
        /** Symmetrical 7-plate camera barrel dial order: ST · BM · G11 | UV (OFF) | Y2 · O2 · R25. */
        val dialOrder: List<OpticalColorFilter> = listOf(ST, BM, G11, OFF, Y2, O2, R25)
    }
}

/**
 * Classic darkroom silver-gelatin paper toning options modeled via CIE D65
 * luminance-preserving 3-zone linear sRGB multipliers (shadows / midtones / paper base).
 */
enum class PaperTone(
    val code: String,
    val labelZh: String,
    val shaderIndex: Int,
    val shadowR: Float, val shadowG: Float, val shadowB: Float,
    val midR: Float, val midG: Float, val midB: Float,
    val highR: Float, val highG: Float, val highB: Float,
    val seleniumDmaxBoost: Float
) {
    SILVER(
        code = "SILVER",
        labelZh = "纯银",
        shaderIndex = 0,
        shadowR = 0.995f, shadowG = 1.000f, shadowB = 1.011f,
        midR = 0.998f, midG = 1.000f, midB = 1.012f,
        highR = 0.999f, highG = 0.998f, highB = 1.022f,
        seleniumDmaxBoost = 0.0f
    ),
    SELENIUM(
        code = "SELENIUM",
        labelZh = "硒调",
        shaderIndex = 1,
        shadowR = 1.102f, shadowG = 0.956f, shadowB = 1.133f,
        midR = 1.004f, midG = 0.995f, midB = 1.035f,
        highR = 1.001f, highG = 0.998f, highB = 1.024f,
        seleniumDmaxBoost = 0.10f
    ),
    WARM(
        code = "WARM",
        labelZh = "暖调",
        shaderIndex = 2,
        shadowR = 1.234f, shadowG = 0.957f, shadowB = 0.736f,
        midR = 1.096f, midG = 0.984f, midB = 0.872f,
        highR = 1.040f, highG = 0.994f, highB = 0.944f,
        seleniumDmaxBoost = 0.0f
    )
}

enum class EaselAspectRatio(
    val label: String,
    val ratio: Float
) {
    RATIO_3_4("3:4", 3f / 4f),
    RATIO_2_3("2:3", 2f / 3f),
    RATIO_4_3("4:3", 4f / 3f),
    RATIO_3_2("3:2", 3f / 2f),
    RATIO_1_1("1:1", 1f),
    RATIO_16_9("16:9", 16f / 9f);

    fun next(): EaselAspectRatio {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }

    /**
     * Flips portrait-native formats (`3:4 -> 4:3`, `2:3 -> 3:2`) when capturing or framing in
     * landscape so horizontal framing never gets center-cropped into a vertical strip.
     */
    fun orientedForLandscape(isLandscape: Boolean): EaselAspectRatio =
        if (!isLandscape) this else when (this) {
            RATIO_3_4 -> RATIO_4_3
            RATIO_2_3 -> RATIO_3_2
            else -> this
        }

    /**
     * Aligns portrait/landscape pair (`3:4 <-> 4:3`, `2:3 <-> 3:2`) to match a loaded negative's
     * natural image orientation while keeping `1:1` and `16:9` intact.
     */
    fun orientedForDimensions(width: Int, height: Int): EaselAspectRatio = when {
        width > height -> when (this) {
            RATIO_3_4 -> RATIO_4_3
            RATIO_2_3 -> RATIO_3_2
            else -> this
        }
        height > width -> when (this) {
            RATIO_4_3 -> RATIO_3_4
            RATIO_3_2 -> RATIO_2_3
            else -> this
        }
        else -> this
    }

    companion object {
        /** Selects the closest standard easel aspect ratio to a loaded image's natural dimensions. */
        fun closestToDimensions(width: Int, height: Int): EaselAspectRatio {
            if (width <= 0 || height <= 0) return RATIO_3_4
            val src = width.toDouble() / height.toDouble()
            return entries.minBy { kotlin.math.abs(kotlin.math.ln(src / it.ratio.toDouble())) }
        }
    }

    /**
     * Cycles aspect ratio without repeating already-equivalent landscape labels when in landscape UI.
     * In landscape, stores the canonical portrait-paired base (`3:4`, `2:3`, `1:1`, `16:9`) so
     * [orientedForLandscape] renders `4:3`/`3:2` in landscape and automatically restores portrait
     * `3:4`/`2:3` when returning to portrait without sticking horizontal.
     */
    fun nextForOrientation(isLandscape: Boolean): EaselAspectRatio {
        if (!isLandscape) return next()
        val canonicalCycle = listOf(RATIO_3_4, RATIO_2_3, RATIO_1_1, RATIO_16_9)
        val canonical = when (this) {
            RATIO_4_3 -> RATIO_3_4
            RATIO_3_2 -> RATIO_2_3
            else -> this
        }
        val idx = canonicalCycle.indexOf(canonical)
        return if (idx >= 0) canonicalCycle[(idx + 1) % canonicalCycle.size] else RATIO_3_4
    }
}

enum class FramelineFocal(
    val code: String,
    val shortLabel: String,
    val frameScale: Float
) {
    MM28("28mm", "28", 1.00f),
    MM35("35mm", "35", 0.80f),
    MM50("50mm", "50", 0.56f);

    fun next(): FramelineFocal {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }
}

enum class PrintExportPreset(
    val labelZh: String,
    val longEdge: Int,
    val jpegQuality: Int,
    val grainScaleBoost: Float,
    val stripGps: Boolean
) {
    SOCIAL_1440("社媒1440", 1920, 90, 1.28f, true),
    MOMENTS_2K("2K", 2560, 92, 1.16f, true),
    ARCHIVE_FULL("4K 原图", 4624, 98, 1.00f, false);

    fun next(): PrintExportPreset {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }

    /**
     * Option 1 output policy:
     * - Direct capture and Print Room SAVE stay uncompressed at the selected preset (default ARCHIVE_FULL).
     * - Print Room SHARE automatically uses social-CDN-safe MOMENTS_2K when the user kept default ARCHIVE_FULL,
     *   while respecting explicit SOCIAL_1440 / MOMENTS_2K overrides.
     */
    fun resolvedForTrigger(trigger: PrintExportTriggerSource): PrintExportPreset =
        if (trigger == PrintExportTriggerSource.SHARE && this == ARCHIVE_FULL) MOMENTS_2K else this
}

enum class CaptureSourceMode(
    val code: String,
    val shortBadge: String,
    val labelZh: String
) {
    AUTO_RAW("AUTO RAW", "RAW·A", "智能 RAW（日光 RAW_SENSOR / 暗光护噪）"),
    FORCE_RAW("BAYER RAW", "RAW", "纯 Bayer RAW（零锐化 + DNG）"),
    PROCESSED("STANDARD", "STD", "标准光学流（前端双向反锐化）");

    fun next(): CaptureSourceMode {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }
}

enum class SnapFocusMode(
    val shortLabel: String,
    val labelZh: String,
    val diopters: Float?
) {
    AF("AF", "连续自动对焦 (AF)", null),
    M1_5("1.5m", "估焦 1.5m（街头近距抓拍）", 1.0f / 1.5f),
    M3_0("3m", "估焦 3m（28mm 超焦距盲拍）", 1.0f / 3.0f),
    INFINITY("∞", "无穷远锁定 (∞)", 0.0f);

    fun next(): SnapFocusMode {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }
}

/** True physical Shutter Speed Priority (Tv) dial stops (`1/1000 · 1/250 · A · 1/15 · 1/4`). */
enum class ShutterSpeedMode(
    val code: String,
    val labelZh: String,
    val targetDurationNs: Long?,
    val isMotionBlurStop: Boolean,
    val virtualNDFrames: Int
) {
    S1_1000("1/1000", "1/1000s · 极速凝固", 1_000_000L, false, 1),
    S1_250("1/250", "1/250s · 精细街拍", 4_000_000L, false, 1),
    AUTO("A", "A · 自动快门", null, false, 1),
    S1_15("1/15", "1/15s · 动态拖影", 66_666_667L, true, 4),
    S1_4("1/4", "1/4s · 慢门流光", 250_000_000L, true, 7);

    companion object {
        fun fromCode(raw: String?): ShutterSpeedMode =
            entries.firstOrNull { it.code == raw } ?: AUTO
    }
}

/** Dual focal-length wheel preset selectable in Body Settings (i). */
enum class FocalLengthMode(
    val code: String,
    val shortBadge: String,
    val labelZh: String
) {
    CLASSIC("CLASSIC", "常用焦段", "经典常用焦段（自动就近切换本机物理镜头并精准等效）"),
    NATIVE("NATIVE", "原生焦段", "本机原生光学焦段（仅显示真实物理镜头，100% 零裁切）");

    companion object {
        fun fromCode(raw: String?): FocalLengthMode =
            entries.firstOrNull { it.code == raw } ?: CLASSIC
    }
}

/** Single resolved focal stop on the adaptive multi-camera lens barrel wheel. */
data class AdaptiveFocalStop(
    val id: String,
    val mm: Int,
    val zoomRatio: Float,
    val lensTag: String,
    val isNativeOptical: Boolean,
    /**
     * Optional standalone top-level Camera2 ID (e.g. Sony Xperia standalone telephoto or OEM
     * standalone ultrawide exposed outside logical `"0"`). Null means drive logical rear `"0"`.
     */
    val openCameraId: String? = null
) {
    val shortLabel: String get() = "$mm"
    val fullLabel: String get() = "${mm}mm"

    companion object {
        /**
         * Resolves the active focal stop whenever Camera2 reports detected lenses (cold start,
         * Portrait <-> Landscape rotation, Darkroom/PrintRoom return, resume, or Front <-> Rear switch).
         *
         * - On first rear-camera cold start ([hasInitializedRearFocal] == false), picks the native 1x
         *   wide main lens so the dummy launch placeholder never overrides hardware detection.
         * - On subsequent rear camera restarts (orientation changes, editor return, resume, QuickSnap exit),
         *   strictly preserves the user's selected focal/zoom stop by matching id -> mm -> zoomRatio.
         */
        fun resolveDetectedStop(
            detectedStops: List<AdaptiveFocalStop>,
            currentStop: AdaptiveFocalStop,
            hasInitializedRearFocal: Boolean,
            isFrontCamera: Boolean,
            savedRearStop: AdaptiveFocalStop? = null
        ): AdaptiveFocalStop? {
            if (detectedStops.isEmpty()) return null
            val defaultInitial = detectedStops.firstOrNull { it.isNativeOptical && it.mm in 20..30 }
                ?: detectedStops.firstOrNull { it.mm == 28 }
                ?: detectedStops.firstOrNull { it.mm == 24 }
                ?: detectedStops.first()
            if (isFrontCamera) return detectedStops.first()
            if (!hasInitializedRearFocal) return defaultInitial
            val preferred = if (currentStop.id == "front_24") {
                savedRearStop ?: return defaultInitial
            } else {
                currentStop
            }
            return detectedStops.firstOrNull { it.id == preferred.id }
                ?: detectedStops.firstOrNull { it.mm == preferred.mm }
                ?: detectedStops.minByOrNull { kotlin.math.abs(it.zoomRatio - preferred.zoomRatio) }
                    ?.takeIf { kotlin.math.abs(it.zoomRatio - preferred.zoomRatio) <= 0.25f }
                ?: defaultInitial
        }
    }
}

/** Hardware-locked capture pipeline tier determined strictly by device physical RAM. */
enum class HardwarePipelineTier(
    val code: String,
    val shortBadge: String,
    val summaryZh: String
) {
    HIGH_SPEED_OPTICAL(
        "OPTICAL-LOCKED",
        "高速锁定",
        "高速光学管线（按本机内存自动锁定 · 极速出图零闪退）"
    ),
    FLAGSHIP_ADAPTIVE(
        "FLAGSHIP-SMART",
        "旗舰智能",
        "旗舰智能管线（单拍线性 RAW · 连拍/高温自动切高速流）"
    );

    companion object {
        fun detect(context: android.content.Context): HardwarePipelineTier {
            val am = context.getSystemService(android.content.Context.ACTIVITY_SERVICE) as? android.app.ActivityManager
            val memInfo = android.app.ActivityManager.MemoryInfo()
            am?.getMemoryInfo(memInfo)
            val isLowRam = am?.isLowRamDevice == true || memInfo.totalMem <= 6_400_000_000L
            return if (isLowRam) HIGH_SPEED_OPTICAL else FLAGSHIP_ADAPTIVE
        }
    }
}

/** Three-stop combined Aperture × Shutter × Focus optical shortcut (kept for backward struct compatibility; unused on v2.7.0+ UI). */
enum class OpticalApertureMode(
    val code: String,
    val labelZh: String,
    val bokehStrength: Float,
    val deepClarityBoost: Float
) {
    SHALLOW("f/1.4", "大光圈 · 浅景深", 0.85f, 0.0f),
    BALANCED("P", "均衡曝光", 0.0f, 0.0f),
    DEEP("f/11", "小光圈 · 超焦距全景深", 0.0f, 0.24f);

    companion object {
        fun fromCode(raw: String?): OpticalApertureMode =
            entries.firstOrNull { it.code == raw } ?: BALANCED
    }
}

enum class DarkroomChemistryMode(
    val code: String,
    val shortZh: String,
    val labelZh: String,
    val shaderIndex: Float
) {
    STANDARD("STD", "标准", "标准银盐显影（经典 H&D 曲线）", 0.0f),
    TWO_BATH_COMP("2-BATH", "双浴", "双浴补偿显影（大光比高光耗尽刹车）", 1.0f),
    TWO_TRAY_DEEP("2-TRAY", "双盘", "双盘压黑显影（软高光 + 满额 Dmax）", 2.0f),
    SPLIT_GRADE("SPLIT", "分级", "三乳剂分级曝光（00# 软光 × 5# 硬光）", 3.0f);

    fun next(): DarkroomChemistryMode {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }
}

enum class PrintMatStyle(
    val shortZh: String,
    val labelZh: String,
    val isDarkMount: Boolean = false,
    val supportsExhibitionPlaque: Boolean = true
) {
    FULL_BLEED("满幅", "满幅无边框", isDarkMount = false, supportsExhibitionPlaque = false),
    MUSEUM_MAT("画廊白卡", "画廊白卡（博物馆光学重心留白）"),
    FILED_CARRIER("手工锉边", "手工锉边黑框 + 博物馆卡纸"),
    FILM_STRIP("135 齿孔", "135 胶片齿孔片边（Ag47 片号暗刻）", isDarkMount = true, supportsExhibitionPlaque = false),
    OBSIDIAN_MAT("暗房黑卡", "暗房黑卡（深炭哑光博物馆黑卡纸）", isDarkMount = true, supportsExhibitionPlaque = true),
    DOUBLE_RULE("典藏双线", "典藏双线（温润巴莱塔画册双细线框）"),
    INSTANT_PLATE("即影展片", "即影展片（经典厚底留白手写卡）");

    fun next(): PrintMatStyle {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }
}

/** Print & Framing Studio aspect ratios with calibrated social-media platform hints. */
enum class PrintCropAspect(
    val code: String,
    val socialHint: String,
    val explicitRatio: Float?
) {
    ORIGINAL("原图", "原生", null),
    THREE_FOUR("3:4", "小红书", 3f / 4f),
    SQUARE("1:1", "IG 方图", 1f),
    FOUR_FIVE("4:5", "IG 竖图", 4f / 5f),
    THREE_TWO("3:2", "135 经典", 3f / 2f),
    CINEMA_WIDE("16:9", "电影横屏", 16f / 9f),
    STORY_VERTICAL("9:16", "故事壁纸", 9f / 16f);
}

/** Non-destructive framing geometry for Gallery Print & Framing Studio (WYSIWYG preview + offscreen export). */
data class PrintCropTransform(
    val aspect: PrintCropAspect = PrintCropAspect.ORIGINAL,
    val quarterTurns: Int = 0,
    val straightenDegrees: Float = 0f,
    val isFlippedHorizontal: Boolean = false,
    val cropZoom: Float = 1f,
    val cropPanX: Float = 0f,
    val cropPanY: Float = 0f
) {
    val normalizedQuarterTurns: Int
        get() = ((quarterTurns % 4) + 4) % 4

    val hasFineTransform: Boolean
        get() = kotlin.math.abs(straightenDegrees) >= 0.01f ||
            kotlin.math.abs(cropZoom - 1f) >= 0.0005f ||
            kotlin.math.abs(cropPanX) >= 0.0001f ||
            kotlin.math.abs(cropPanY) >= 0.0001f

    val isIdentity: Boolean
        get() = aspect == PrintCropAspect.ORIGINAL &&
            normalizedQuarterTurns == 0 &&
            !isFlippedHorizontal &&
            !hasFineTransform

    fun resolvedRatio(baseAspect: EaselAspectRatio): Float {
        aspect.explicitRatio?.let { return it }
        val base = baseAspect.ratio.coerceAtLeast(0.25f)
        return if (normalizedQuarterTurns % 2 == 1) (1f / base) else base
    }

    fun straightenAutoScale(ratio: Float): Float {
        val rad = kotlin.math.abs(straightenDegrees) * kotlin.math.PI / 180.0
        if (rad <= 0.0001) return 1f
        val r = maxOf(ratio, 1f / ratio.coerceAtLeast(0.25f)).toDouble()
        return (kotlin.math.cos(rad) + kotlin.math.sin(rad) * r).toFloat()
    }

    fun effectiveScale(ratio: Float): Float =
        cropZoom.coerceIn(1f, 3f) * straightenAutoScale(ratio)

    /**
     * Exact 4-corner inverse-transform pan bounds in rotated normalized source coordinates.
     * Guarantees EVERY viewport corner `(±0.5, ±0.5)` maps strictly inside `[0, 1] × [0, 1]`
     * of the oriented negative with ZERO uncovered corners at any straighten angle.
     */
    fun rotatedPanLimits(srcAspect: Float, targetRatio: Float): Pair<Double, Double> {
        val safeSrc = srcAspect.toDouble().coerceAtLeast(0.01)
        val rv = targetRatio.toDouble().coerceAtLeast(0.01)
        val coverW = if (safeSrc > rv) (safeSrc / rv) else 1.0
        val coverH = if (safeSrc < rv) (rv / safeSrc) else 1.0
        val scale = effectiveScale(targetRatio).toDouble()
        val rad = straightenDegrees.toDouble() * kotlin.math.PI / 180.0
        val absC = kotlin.math.abs(kotlin.math.cos(rad))
        val absS = kotlin.math.abs(kotlin.math.sin(rad))
        val lx = ((scale * rv * coverW - (absC * rv + absS)) * 0.5).coerceAtLeast(0.0)
        val ly = ((scale * coverH - (absS * rv + absC)) * 0.5).coerceAtLeast(0.0)
        return lx to ly
    }

    fun canPan(srcAspect: Float, targetRatio: Float): Boolean {
        val (lx, ly) = rotatedPanLimits(srcAspect, targetRatio)
        return lx > 0.002 || ly > 0.002
    }

    /** Orthogonally projects `(cropPanX, cropPanY)` onto the exact 4-corner-safe rotated feasibility box. */
    fun clampedPan(srcAspect: Float, targetRatio: Float): Pair<Float, Float> {
        val rv = targetRatio.toDouble().coerceAtLeast(0.01)
        val rad = straightenDegrees.toDouble() * kotlin.math.PI / 180.0
        val c = kotlin.math.cos(rad)
        val s = kotlin.math.sin(rad)
        val (lx, ly) = rotatedPanLimits(srcAspect, targetRatio)
        val px = cropPanX.toDouble() * rv
        val py = cropPanY.toDouble()
        val dx = (c * px + s * py).coerceIn(-lx, lx)
        val dy = (-s * px + c * py).coerceIn(-ly, ly)
        val outX = (c * dx - s * dy) / rv
        val outY = s * dx + c * dy
        return outX.toFloat() to outY.toFloat()
    }

    /**
     * Exact GLSL shader UV pan matching `PlataOffscreenExporter.transformNegativeForPrint` 1:1 when
     * the preview applies `graphicsLayer { scaleX = rotScale; scaleY = rotScale; rotationZ = straightenDegrees }`.
     */
    fun previewShaderPan(srcAspect: Float, targetRatio: Float): Pair<Float, Float> {
        val safeSrc = srcAspect.toDouble().coerceAtLeast(0.01)
        val rv = targetRatio.toDouble().coerceAtLeast(0.01)
        val coverW = if (safeSrc > rv) (safeSrc / rv) else 1.0
        val coverH = if (safeSrc < rv) (rv / safeSrc) else 1.0
        val scaleX = 1.0 / coverW
        val scaleY = 1.0 / coverH
        val scale = effectiveScale(targetRatio).toDouble().coerceAtLeast(1.0)
        val (clampedX, clampedY) = clampedPan(srcAspect, targetRatio)
        val rad = straightenDegrees.toDouble() * kotlin.math.PI / 180.0
        val c = kotlin.math.cos(rad)
        val s = kotlin.math.sin(rad)
        val dx = c * (clampedX.toDouble() * rv) + s * clampedY.toDouble()
        val dy = -s * (clampedX.toDouble() * rv) + c * clampedY.toDouble()
        return ((dx * scaleX) / (scale * rv)).toFloat() to ((dy * scaleY) / scale).toFloat()
    }

    /** Maps a normalized viewport point `(vx, vy) ∈ [-0.5, +0.5]^2` into oriented-negative UV `[0, 1]^2`. */
    fun inverseMapViewportPoint(vx: Double, vy: Double, srcAspect: Float, targetRatio: Float): Pair<Double, Double> {
        val safeSrc = srcAspect.toDouble().coerceAtLeast(0.01)
        val rv = targetRatio.toDouble().coerceAtLeast(0.01)
        val coverW = if (safeSrc > rv) (safeSrc / rv) else 1.0
        val coverH = if (safeSrc < rv) (rv / safeSrc) else 1.0
        val scale = effectiveScale(targetRatio).toDouble().coerceAtLeast(1.0)
        val (clampedX, clampedY) = clampedPan(srcAspect, targetRatio)
        val rad = straightenDegrees.toDouble() * kotlin.math.PI / 180.0
        val c = kotlin.math.cos(rad)
        val s = kotlin.math.sin(rad)
        val relX = (vx - clampedX.toDouble()) * rv
        val relY = vy - clampedY.toDouble()
        val xs = (c * relX + s * relY) / scale
        val ys = (-s * relX + c * relY) / scale
        val u = 0.5 + xs / (rv * coverW)
        val v = 0.5 + ys / coverH
        return u to v
    }

    fun rotatedClockwise(): PrintCropTransform =
        copy(quarterTurns = (normalizedQuarterTurns + 1) % 4)

    fun rotatedCounterClockwise(): PrintCropTransform =
        copy(quarterTurns = (normalizedQuarterTurns + 3) % 4)
}

/**
 * Exact anisotropic Darkroom Easel pan/crop geometry matching `PlataGLRenderer.computeCoverTransformMatrix`
 * and `PlataOffscreenExporter`. Enables 1-finger reframing immediately at `zoom == 1.0f` whenever the easel
 * aspect ratio crops the negative (e.g. 3:4 photo inside 16:9 or 1:1 easel) with zero black edges and 1:1 tracking.
 */
data class EaselPanBounds(
    val scaleX: Float,
    val scaleY: Float,
    val maxPanX: Float,
    val maxPanY: Float
) {
    val canPan: Boolean
        get() = maxPanX > 0.002f || maxPanY > 0.002f

    fun clamp(panX: Float, panY: Float): Pair<Float, Float> =
        panX.coerceIn(-maxPanX, maxPanX) to panY.coerceIn(-maxPanY, maxPanY)

    fun dragDelta(dxPx: Float, dyPx: Float, viewW: Float, viewH: Float, zoom: Float): Pair<Float, Float> {
        val w = viewW.coerceAtLeast(1f)
        val h = viewH.coerceAtLeast(1f)
        val z = zoom.coerceAtLeast(1f)
        return ((dxPx / w) * (scaleX / z)) to ((dyPx / h) * (scaleY / z))
    }

    /** Converts Darkroom shader-UV pan into Print Room viewport-normalized offset (`cropPanX/Y`). */
    fun toPrintCropPan(panX: Float, panY: Float, zoom: Float): Pair<Float, Float> {
        val z = zoom.coerceAtLeast(1f)
        val coverW = 1f / scaleX.coerceAtLeast(0.001f)
        val coverH = 1f / scaleY.coerceAtLeast(0.001f)
        return (panX * coverW * z) to (panY * coverH * z)
    }

    /** Converts Print Room viewport-normalized offset (`cropPanX/Y`) back into clamped Darkroom shader-UV pan. */
    fun fromPrintCropPan(cropPanX: Float, cropPanY: Float, zoom: Float): Pair<Float, Float> {
        val z = zoom.coerceAtLeast(1f)
        return clamp(cropPanX * scaleX / z, cropPanY * scaleY / z)
    }

    companion object {
        fun compute(imageAspect: Float, viewAspect: Float, zoom: Float): EaselPanBounds {
            val safeImg = imageAspect.coerceAtLeast(0.001f)
            val safeView = viewAspect.coerceAtLeast(0.001f)
            val safeZoom = zoom.coerceAtLeast(1f)
            val scaleX = if (safeView > safeImg) 1f else (safeView / safeImg)
            val scaleY = if (safeView > safeImg) (safeImg / safeView) else 1f
            val maxPanX = (0.5f * (1f - scaleX / safeZoom)).coerceAtLeast(0f)
            val maxPanY = (0.5f * (1f - scaleY / safeZoom)).coerceAtLeast(0f)
            return EaselPanBounds(scaleX, scaleY, maxPanX, maxPanY)
        }
    }
}

enum class ViewfinderMeterOverlay(
    val code: String,
    val labelZh: String
) {
    OFF("OFF", "测光叠层 · 关闭"),
    ZEBRA("ZEBRA", "Zone IX–X 高光过曝斑马纹"),
    ZONE_MAP("ZONE", "亚当斯 Zone 0–X 六阶区域透视");

    fun next(): ViewfinderMeterOverlay {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }
}

enum class DarkroomParameter(
    val code: String,
    val labelZh: String,
    val headerZh: String
) {
    HIGHLIGHTS("HIGHLIGHTS", "高光", "高光细节"),
    SHADOWS("SHADOWS", "低光", "暗部层次"),
    GRADE("GRADE", "反差", "相纸反差"),
    GRAIN("GRAIN", "颗粒", "银盐颗粒")
}

/** Physical enlarger local exposure manipulation tool shapes. */
enum class DodgeBurnTool(
    val labelZh: String,
    val shaderIndex: Float
) {
    WAND("遮挡棒", 0f),
    LINEAR_GRAD("斜遮卡", 1f),
    RADIAL_CARD("聚光卡", 2f)
}

/** Local exposure direction: Burn (-EV darker) vs Dodge (+EV brighter). */
enum class DodgeBurnAction(
    val labelZh: String,
    val evSign: Float
) {
    BURN("加光", -1f),
    DODGE("减光", 1f)
}

/**
 * User-selectable landscape behavior mode for Camera & Darkroom:
 * - [PORTRAIT] ("不变"): locked portrait skeleton, icons/text stay 0°.
 * - [STANDARD] ("标准"): locked portrait skeleton, icons/labels rotate in place with gravity (slab phone default).
 * - [AUTO] ("进阶"): dedicated landscape camera layout when rotated/unfolded (foldable/tablet default).
 */
enum class ScreenOrientationMode(
    val code: String,
    val shortBadge: String,
    val labelZh: String
) {
    PORTRAIT("PORTRAIT", "不变", "锁定竖屏，按键与文字都不随手机旋转"),
    STANDARD("STANDARD", "标准", "保持竖版按键位置，横持时图标与文字转正"),
    AUTO("AUTO", "进阶", "横持或展开时切换为独立横向相机界面");

    fun next(): ScreenOrientationMode {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }
}

/** Maps stabilized CCW Display rotation degrees (0/90/180/270) to upright portrait icon rotationZ degrees. */
fun iconRotationFromPhysicalDisplayDeg(physicalDisplayDeg: Int?): Float = when (physicalDisplayDeg) {
    90 -> 90f
    270 -> -90f
    180 -> 180f
    else -> 0f
}

/** Computes the shortest-arc unwrapped target rotation angle from [currentDeg] to [targetDeg] (avoids 270° spins). */
fun shortestIconRotationTarget(currentDeg: Float, targetDeg: Float): Float {
    val delta = ((((targetDeg - currentDeg) % 360f) + 540f) % 360f) - 180f
    return currentDeg + delta
}

/** Mechanical self-timer delay modes including 30s accessibility & tripod long self-timer. */
enum class SelfTimerMode(
    val seconds: Int,
    val shortLabel: String,
    val labelZh: String
) {
    OFF(0, "OFF", "自拍倒计时 · 关闭"),
    SEC_3(3, "3s", "自拍倒计时 · 3 秒"),
    SEC_10(10, "10s", "自拍倒计时 · 10 秒"),
    SEC_30(30, "30s", "自拍倒计时 · 30 秒（三脚架 / 无障碍长延时）");

    fun next(): SelfTimerMode {
        val all = entries
        return all[(all.indexOf(this) + 1) % all.size]
    }
}

/**
 * Resolution-independent non-destructive local linear Dodge & Burn primitive.
 * Applied strictly BEFORE H&D / chemistry curves via L' = L * 2^(deltaEV),
 * with optional seed-luma Gaussian affinity edge-locking.
 */
data class DodgeBurnPrimitive(
    val id: Long,
    val strokeGroupId: Int,
    val p0x: Float,
    val p0y: Float,
    val p1x: Float,
    val p1y: Float,
    val radius: Float,
    val deltaEV: Float,
    val seedLogLuma: Float,
    val tool: DodgeBurnTool,
    val edgeLock: Boolean
)

enum class GrainLumaMode(val shaderIndex: Float) {
    MIDTONE_PEAK(0.0f),
    SHADOW_WEIGHTED(1.0f),
    FULL_RANGE(2.0f)
}

enum class StockBaseTint(
    val shadowR: Float, val shadowG: Float, val shadowB: Float,
    val midR: Float, val midG: Float, val midB: Float,
    val highR: Float, val highG: Float, val highB: Float
) {
    NEUTRAL(1.000f, 1.000f, 1.000f, 1.000f, 1.000f, 1.000f, 1.000f, 1.000f, 1.000f),
    COOL_SILVER_FROST(0.865f, 1.005f, 1.165f, 0.915f, 1.006f, 1.115f, 0.948f, 1.004f, 1.072f),
    POLAROID_WARM_CREAM(1.240f, 0.975f, 0.745f, 1.145f, 1.005f, 0.815f, 1.085f, 1.018f, 0.865f),
    INSTAX_COOL_CYAN(0.895f, 1.015f, 1.125f, 0.945f, 1.005f, 1.065f, 0.962f, 1.002f, 1.046f),
    BARYTA_WARM_IVORY(0.985f, 0.995f, 1.020f, 1.048f, 1.006f, 0.935f, 1.068f, 1.014f, 0.918f),
    CARBON_COOL_INK(0.905f, 0.985f, 1.115f, 0.952f, 0.994f, 1.062f, 0.988f, 0.998f, 1.020f),
    CINEMA_TEAL_TUNGSTEN(0.885f, 1.012f, 1.105f, 0.975f, 1.005f, 1.010f, 1.075f, 1.012f, 0.902f),
    SMOKY_OLIVE_CHARCOAL(1.065f, 1.045f, 0.885f, 1.055f, 1.028f, 0.905f, 1.042f, 1.015f, 0.932f),
    INFRARED_ROSE_PEARL(1.095f, 0.930f, 1.125f, 1.072f, 0.972f, 1.015f, 1.062f, 0.992f, 0.955f)
}

data class FilmRecipe(
    val id: String,
    val name: String,
    val displayNameZh: String,
    val iso: Int,
    val isoLabel: String,
    val subtitle: String,
    val isCustom: Boolean = false,
    // Stage 2: Intrinsic emulsion linear sRGB spectral weights (sum = 1.0)
    val filmWeightR: Float = 0.21f,
    val filmWeightG: Float = 0.38f,
    val filmWeightB: Float = 0.41f,
    // Stage 3: Generalized Asymmetric Log-Richards H&D Curve
    val blackFloor: Float = 0.014f,
    val whiteCeil: Float = 0.978f,
    val pivotEV: Float = 0.00f,
    val baseContrast: Float = 1.02f,
    val nu: Float = 1.22f,
    val eps: Float = 0.0025f,
    // Stage 3a: Pre-grain linear-domain Film Resolution MTF roll-off & Callier Q-factor bite
    val filmSoftness: Float = 0.16f,
    val callierQ: Float = 0.22f,
    // Stage 3b: Pre-grain MTF adjacency micro-contrast (DoG)
    val acutanceAmount: Float = 0.20f,
    val acutanceRadius: Float = 2.2f,
    // Stage 4: Linear-space dual-radius halation
    val halationThresh: Float = 0.92f,
    val halationGlow: Float = 0.12f,
    val halationRadiusFrac: Float = 0.008f,
    // Stage 5: Siedentopf x Print-Slope Beta-Bell organic silver-halide grain
    val grainStrength: Float = 0.036f,
    val grainSize: Float = 1.5f,
    val grainClumpMix: Float = 0.38f,
    val grainShadowFloor: Float = 0.124f,
    // 0.0 = silky flat tabular crystal, 1.0 = crisp 3D faceted cubic silver
    val grainMorphology: Float = 0.78f,
    // 0..5 = built-in 81-wavelength spectral atlas column, -1 = 3-channel fallback
    val spectralProfileIndex: Int = 2,
    // Interactive darkroom vernier offsets (-5..+5; 0 = factory calibration)
    val highlights: Float = 0.0f,
    val shadows: Float = 0.0f,
    val grade: Float = 0.0f,
    val grain: Float = 0.0f,
    val paperTone: PaperTone = PaperTone.SILVER,
    val defaultFilter: OpticalColorFilter = OpticalColorFilter.OFF,
    val chemistryMode: DarkroomChemistryMode = DarkroomChemistryMode.STANDARD,
    val vignetteStrength: Float = 0.16f,
    val grainLumaMode: GrainLumaMode = GrainLumaMode.MIDTONE_PEAK,
    val baseTint: StockBaseTint = StockBaseTint.NEUTRAL
)

internal data class EmulsionOptics(val acutance: Float, val threshold: Float, val glow: Float, val radius: Float)

internal fun OpticalColorFilter.emulsionOptics(p: DarkroomParams): EmulsionOptics = when {
    isBlackMist -> EmulsionOptics(
        // Negative acutance must become softer, not approach zero.
        if (p.acutanceAmount >= 0f) p.acutanceAmount * 0.48f else maxOf(p.acutanceAmount - 0.08f, -0.45f),
        minOf(p.halationThresh, 0.58f), minOf(1.55f + p.halationGlow * 0.62f, 2.02f),
        maxOf(p.halationRadiusFrac, 0.042f)
    )
    isStarFilter -> EmulsionOptics(p.acutanceAmount, maxOf(minOf(p.halationThresh, 0.72f), 0.68f),
        maxOf(p.halationGlow, 0.24f), maxOf(p.halationRadiusFrac, 0.010f))
    else -> EmulsionOptics(p.acutanceAmount, p.halationThresh, p.halationGlow, p.halationRadiusFrac)
}

data class DarkroomParams(
    val baseRecipeId: String = BuiltInFilms.STREET_400.id,
    val baseRecipeName: String = BuiltInFilms.STREET_400.name,
    val filmWeightR: Float = BuiltInFilms.STREET_400.filmWeightR,
    val filmWeightG: Float = BuiltInFilms.STREET_400.filmWeightG,
    val filmWeightB: Float = BuiltInFilms.STREET_400.filmWeightB,
    val blackFloor: Float = BuiltInFilms.STREET_400.blackFloor,
    val whiteCeil: Float = BuiltInFilms.STREET_400.whiteCeil,
    val pivotEV: Float = BuiltInFilms.STREET_400.pivotEV,
    val baseContrast: Float = BuiltInFilms.STREET_400.baseContrast,
    val nu: Float = BuiltInFilms.STREET_400.nu,
    val eps: Float = BuiltInFilms.STREET_400.eps,
    val filmSoftness: Float = BuiltInFilms.STREET_400.filmSoftness,
    val callierQ: Float = BuiltInFilms.STREET_400.callierQ,
    val acutanceAmount: Float = BuiltInFilms.STREET_400.acutanceAmount,
    val acutanceRadius: Float = BuiltInFilms.STREET_400.acutanceRadius,
    val halationThresh: Float = BuiltInFilms.STREET_400.halationThresh,
    val halationGlow: Float = BuiltInFilms.STREET_400.halationGlow,
    val halationRadiusFrac: Float = BuiltInFilms.STREET_400.halationRadiusFrac,
    val grainStrength: Float = BuiltInFilms.STREET_400.grainStrength,
    val grainSize: Float = BuiltInFilms.STREET_400.grainSize,
    val grainClumpMix: Float = BuiltInFilms.STREET_400.grainClumpMix,
    val grainShadowFloor: Float = BuiltInFilms.STREET_400.grainShadowFloor,
    val grainMorphology: Float = BuiltInFilms.STREET_400.grainMorphology,
    val spectralProfileIndex: Int = BuiltInFilms.STREET_400.spectralProfileIndex,
    val useSpectralLUT: Boolean = true,
    val highlights: Float = 0.0f,
    val shadows: Float = 0.0f,
    val grade: Float = 0.0f,
    val grain: Float = 0.0f,
    val colorFilter: OpticalColorFilter = OpticalColorFilter.OFF,
    val paperTone: PaperTone = BuiltInFilms.STREET_400.paperTone,
    val aspectRatio: EaselAspectRatio = EaselAspectRatio.RATIO_3_4,
    val paperBorder: Boolean = false,
    val showOriginal: Boolean = false,
    val zoom: Float = 1.0f,
    val panX: Float = 0.0f,
    val panY: Float = 0.0f,
    val straightenDegrees: Float = 0.0f,
    val grainSeed: Float = 17.3f,
    val maxAutoGain: Float = 12.0f,
    val showHighlightZebra: Boolean = false,
    val showZoneMap: Boolean = false,
    val chemistryMode: DarkroomChemistryMode = DarkroomChemistryMode.STANDARD,
    val matStyle: PrintMatStyle = PrintMatStyle.FULL_BLEED,
    val exportGrainScaleBoost: Float = 1.0f,
    val isRawOpticalSource: Boolean = false,
    val dodgeBurnPrimitives: List<DodgeBurnPrimitive> = emptyList(),
    val showDodgeBurnMask: Boolean = false,
    val opticalApertureMode: OpticalApertureMode = OpticalApertureMode.BALANCED,
    val opticalFocusX: Float = 0.5f,
    val opticalFocusY: Float = 0.5f,
    val vignetteStrength: Float = BuiltInFilms.STREET_400.vignetteStrength,
    val grainLumaMode: GrainLumaMode = BuiltInFilms.STREET_400.grainLumaMode,
    val baseTint: StockBaseTint = BuiltInFilms.STREET_400.baseTint,
    // 瞬时相机噪声强度，不写入配方；暗房、成片及静态图源默认 0。
    val isoNoiseFactor: Float = 0.0f
) {
    val effectiveMatStyle: PrintMatStyle
        get() = if (matStyle != PrintMatStyle.FULL_BLEED) {
            matStyle
        } else if (paperBorder) {
            PrintMatStyle.MUSEUM_MAT
        } else {
            PrintMatStyle.FULL_BLEED
        }
    fun valueOf(param: DarkroomParameter): Float = when (param) {
        DarkroomParameter.HIGHLIGHTS -> highlights
        DarkroomParameter.SHADOWS -> shadows
        DarkroomParameter.GRADE -> grade
        DarkroomParameter.GRAIN -> grain
    }

    fun withParameter(param: DarkroomParameter, value: Float): DarkroomParams {
        val clamped = value.coerceIn(-5f, 5f)
        return when (param) {
            DarkroomParameter.HIGHLIGHTS -> copy(highlights = clamped)
            DarkroomParameter.SHADOWS -> copy(shadows = clamped)
            DarkroomParameter.GRADE -> copy(grade = clamped)
            DarkroomParameter.GRAIN -> copy(grain = clamped)
        }
    }

    fun opticalTransmission(filter: OpticalColorFilter = colorFilter): Float {
        val tau = filmWeightR * filter.transR + filmWeightG * filter.transG + filmWeightB * filter.transB
        return max(tau, 1e-5f)
    }

    fun triggersOpticalBlock(filter: OpticalColorFilter = colorFilter, softGainCeiling: Float = 12.0f): Boolean {
        return (1.0f / opticalTransmission(filter)) > softGainCeiling
    }

    companion object {
        fun fromRecipe(
            recipe: FilmRecipe,
            activeFilter: OpticalColorFilter = OpticalColorFilter.OFF,
            aspectRatio: EaselAspectRatio = EaselAspectRatio.RATIO_3_4,
            paperBorder: Boolean = false,
            grainSeed: Float = 17.3f,
            maxAutoGain: Float = 12.0f,
            useSpectralLUT: Boolean = true
        ): DarkroomParams = DarkroomParams(
            baseRecipeId = recipe.id,
            baseRecipeName = recipe.name,
            filmWeightR = recipe.filmWeightR,
            filmWeightG = recipe.filmWeightG,
            filmWeightB = recipe.filmWeightB,
            blackFloor = recipe.blackFloor,
            whiteCeil = recipe.whiteCeil,
            pivotEV = recipe.pivotEV,
            baseContrast = recipe.baseContrast,
            nu = recipe.nu,
            eps = recipe.eps,
            filmSoftness = recipe.filmSoftness,
            callierQ = recipe.callierQ,
            acutanceAmount = recipe.acutanceAmount,
            acutanceRadius = recipe.acutanceRadius,
            halationThresh = recipe.halationThresh,
            halationGlow = recipe.halationGlow,
            halationRadiusFrac = recipe.halationRadiusFrac,
            grainStrength = recipe.grainStrength,
            grainSize = recipe.grainSize,
            grainClumpMix = recipe.grainClumpMix,
            grainShadowFloor = recipe.grainShadowFloor,
            grainMorphology = recipe.grainMorphology,
            spectralProfileIndex = recipe.spectralProfileIndex,
            useSpectralLUT = useSpectralLUT,
            highlights = recipe.highlights,
            shadows = recipe.shadows,
            grade = recipe.grade,
            grain = recipe.grain,
            colorFilter = activeFilter,
            paperTone = recipe.paperTone,
            chemistryMode = recipe.chemistryMode,
            vignetteStrength = recipe.vignetteStrength,
            grainLumaMode = recipe.grainLumaMode,
            baseTint = recipe.baseTint,
            aspectRatio = aspectRatio,
            paperBorder = paperBorder,
            showOriginal = false,
            zoom = 1.0f,
            panX = 0.0f,
            panY = 0.0f,
            grainSeed = grainSeed,
            maxAutoGain = maxAutoGain
        )

        val NEUTRAL_DIGITAL_REFERENCE = DarkroomParams(
            baseRecipeId = "neutral_ref",
            baseRecipeName = "NEUTRAL B&W",
            filmWeightR = 0.2126f,
            filmWeightG = 0.7152f,
            filmWeightB = 0.0722f,
            blackFloor = 0.0f,
            whiteCeil = 1.0f,
            pivotEV = 0.0f,
            baseContrast = 0.88f,
            nu = 1.0f,
            eps = 0.001f,
            filmSoftness = 0.0f,
            callierQ = 0.0f,
            acutanceAmount = 0.0f,
            acutanceRadius = 1.0f,
            halationThresh = 1.5f,
            halationGlow = 0.0f,
            halationRadiusFrac = 0.004f,
            grainStrength = 0.0f,
            grainSize = 1.0f,
            grainClumpMix = 0.0f,
            grainShadowFloor = 0.0f,
            grainMorphology = 0.0f,
            spectralProfileIndex = -1,
            useSpectralLUT = false,
            colorFilter = OpticalColorFilter.OFF,
            paperTone = PaperTone.SILVER
        )
    }
}

data class DarkroomMemorySlot(
    val slotIndex: Int,
    val recipeId: String,
    val recipeName: String,
    val params: DarkroomParams
)

/**
 * Exact CPU mirror of the 3-pass photochemical GLSL ES 3.0 pipeline for
 * deterministic 9-zone tonal preview strips and JUnit sensitometry tests.
 */
object SensitometryMath {
    private val LN2 = ln(2.0)

    fun srgbEOTF(v: Float): Float {
        val a = abs(v)
        val lin = if (a <= 0.04045f) a / 12.92f else ((a + 0.055f) / 1.055f).toDouble().pow(2.4).toFloat()
        return if (v < 0f) -lin else lin
    }

    fun srgbOETF(lin: Float): Float {
        val x = max(lin, 0f)
        return if (x <= 0.0031308f) 12.92f * x else (1.055 * x.toDouble().pow(1.0 / 2.4) - 0.055).toFloat()
    }

    fun mixSpectralWithFilter(
        linR: Float, linG: Float, linB: Float,
        params: DarkroomParams,
        filter: OpticalColorFilter = params.colorFilter,
        maxAutoGain: Float = params.maxAutoGain
    ): Float {
        val wR = params.filmWeightR * filter.transR
        val wG = params.filmWeightG * filter.transG
        val wB = params.filmWeightB * filter.transB
        val tau = wR + wG + wB
        val gain = min(1.0f / max(tau, 1e-4f), maxAutoGain)
        return max((linR * wR + linG * wG + linB * wB) * gain, 0.0f)
    }

    fun evalHDCurve(linearExposure: Float, params: DarkroomParams): Float {
        val m = 0.4614
        val effectiveContrast = (params.baseContrast * 2.0.pow(params.grade * 0.145)).coerceIn(0.30, 3.20)
        val effectiveNu = (params.nu * (1.0 - params.grade * 0.035)).coerceIn(0.38, 2.20)

        val mPowNu = m.pow(effectiveNu)
        val q = (1.0 / mPowNu) - 1.0
        val B = effectiveContrast * (effectiveNu / (m * (1.0 - mPowNu))) * 0.215

        val eps = params.eps.toDouble()
        val piv = params.pivotEV.toDouble()
        val x0 = ln(eps / (0.18 + eps)) / LN2 - piv
        val r0 = (1.0 + q * exp(-B * x0)).pow(-1.0 / effectiveNu)

        val x = ln((max(linearExposure.toDouble(), 0.0) + eps) / (0.18 + eps)) / LN2 - piv
        val r = (1.0 + q * exp(-B * x)).pow(-1.0 / effectiveNu)

        val yNorm = ((r - r0) / max(1.0 - r0, 1e-5)).coerceIn(0.0, 1.0)
        var y = (params.blackFloor + (params.whiteCeil - params.blackFloor) * yNorm).toFloat()

        if (abs(params.shadows) > 1e-4f || abs(params.highlights) > 1e-4f) {
            val shadowMask = (1.0f - y).toDouble().pow(2.15).toFloat()
            val highlightMask = y.toDouble().pow(1.95).toFloat()
            y = (y + (params.shadows * 0.034f) * shadowMask + (params.highlights * 0.032f) * highlightMask).coerceIn(0f, 1f)
        }
        return y
    }

    fun applyPaperToning(ySRGB: Float, tone: PaperTone, baseTint: StockBaseTint = StockBaseTint.NEUTRAL): Triple<Float, Float, Float> {
        var yAdj = ySRGB.coerceIn(0f, 1f)
        if (tone.seleniumDmaxBoost > 0f) {
            val t = (yAdj / 0.45f).coerceIn(0f, 1f)
            val shadowMask = (1f - t) * (1f - t)
            yAdj = max(yAdj * (1f - tone.seleniumDmaxBoost * shadowMask), 0f)
        }
        val yLin = srgbEOTF(yAdj)
        val tLow = smoothstep(0.18f, 0.47f, yAdj)
        val tHigh = smoothstep(0.47f, 0.95f, yAdj)

        fun lerp(a: Float, b: Float, t: Float) = a + (b - a) * t
        val r = lerp(lerp(tone.shadowR * baseTint.shadowR, tone.midR * baseTint.midR, tLow), tone.highR * baseTint.highR, tHigh)
        val g = lerp(lerp(tone.shadowG * baseTint.shadowG, tone.midG * baseTint.midG, tLow), tone.highG * baseTint.highG, tHigh)
        val b = lerp(lerp(tone.shadowB * baseTint.shadowB, tone.midB * baseTint.midB, tLow), tone.highB * baseTint.highB, tHigh)
        val tintBlend = smoothstep(0.025f, 0.036f, max(kotlin.math.abs(r - g), kotlin.math.abs(b - g)))
        val mR = lerp(1f, r, tintBlend)
        val mG = lerp(1f, g, tintBlend)
        val mB = lerp(1f, b, tintBlend)

        return Triple(
            srgbOETF((yLin * mR).coerceIn(0f, 1f)),
            srgbOETF((yLin * mG).coerceIn(0f, 1f)),
            srgbOETF((yLin * mB).coerceIn(0f, 1f))
        )
    }

    private fun smoothstep(edge0: Float, edge1: Float, x: Float): Float {
        val t = ((x - edge0) / max(edge1 - edge0, 1e-5f)).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }
}

/**
 * Exact D65 81-wavelength (380-780 nm) optical transmission tau(stock, filter)
 * baked by scripts/bake_spectral_luts.py and matched identically with iOS.
 */
object SpectralAtlasLookup {
    private val tauTable: Array<FloatArray> = arrayOf(
        // OFF,       Y2,        O2,        R25,       G11
        floatArrayOf(1.000000f, 0.443741f, 0.244970f, 0.094940f, 0.258700f), // 0: pan_50
        floatArrayOf(1.000000f, 0.365200f, 0.044500f, 0.001170f, 0.312500f), // 1: ortho_100
        floatArrayOf(1.000000f, 0.517400f, 0.319800f, 0.155160f, 0.274800f), // 2: street_400
        floatArrayOf(1.000000f, 0.482200f, 0.281500f, 0.127340f, 0.268400f), // 3: cine_250
        floatArrayOf(1.000000f, 0.502100f, 0.298000f, 0.136680f, 0.278200f), // 4: noir_1600
        floatArrayOf(1.000000f, 0.491000f, 0.335000f, 0.212450f, 0.214500f)  // 5: grit_3200
    )

    fun tau(stockIndex: Int, filter: OpticalColorFilter): Float {
        if (stockIndex !in 0..5) return 1.0f
        return tauTable[stockIndex][filter.spectralRowIndex.coerceIn(0, 4)]
    }
}

object BuiltInFilms {
    val MONO_M = FilmRecipe(
        id = "mono_m",
        name = "MONO 125",
        displayNameZh = "裸硅微雕 125",
        iso = 125,
        isoLabel = "ISO 125/22°",
        subtitle = "德系无拜耳真黑白倾向，全光谱平权油润灰阶、丝滑高光肩与极细暗部微粒。",
        filmWeightR = 0.420f, filmWeightG = 0.360f, filmWeightB = 0.220f,
        blackFloor = 0.010f, whiteCeil = 0.962f, pivotEV = -0.10f,
        baseContrast = 1.06f, nu = 1.62f, eps = 0.0022f,
        filmSoftness = 0.02f, callierQ = 0.28f,
        acutanceAmount = 0.38f, acutanceRadius = 4.2f,
        halationThresh = 1.02f, halationGlow = 0.06f, halationRadiusFrac = 0.007f,
        grainStrength = 0.010f, grainSize = 0.74f, grainClumpMix = 0.10f, grainShadowFloor = 0.07f,
        grainMorphology = 0.10f, spectralProfileIndex = -1,
        paperTone = PaperTone.SILVER, defaultFilter = OpticalColorFilter.OFF,
        vignetteStrength = 0.22f, grainLumaMode = GrainLumaMode.SHADOW_WEIGHTED, baseTint = StockBaseTint.BARYTA_WARM_IVORY
    )

    val STREET_HC = FilmRecipe(
        id = "street_hc",
        name = "HI-CON 400",
        displayNameZh = "暗巷高反差 400",
        iso = 400,
        isoLabel = "ISO 400/27°",
        subtitle = "硬核街头机内高反差倾向，零柔化零光晕压黑切白，配全域粗粒与重暗角。",
        filmWeightR = 0.240f, filmWeightG = 0.640f, filmWeightB = 0.120f,
        blackFloor = 0.000f, whiteCeil = 1.000f, pivotEV = 0.30f,
        baseContrast = 2.05f, nu = 0.46f, eps = 0.0006f,
        filmSoftness = 0.00f, callierQ = 0.34f,
        acutanceAmount = 0.58f, acutanceRadius = 2.0f,
        halationThresh = 1.30f, halationGlow = 0.00f, halationRadiusFrac = 0.004f,
        grainStrength = 0.068f, grainSize = 1.72f, grainClumpMix = 0.64f, grainShadowFloor = 0.26f,
        grainMorphology = 0.96f, spectralProfileIndex = -1,
        paperTone = PaperTone.SILVER, defaultFilter = OpticalColorFilter.OFF,
        vignetteStrength = 1.28f, grainLumaMode = GrainLumaMode.FULL_RANGE, baseTint = StockBaseTint.CARBON_COOL_INK
    )

    val INSTANT_600 = FilmRecipe(
        id = "instant_600",
        name = "INSTANT 640",
        displayNameZh = "暖雾相纸 640",
        iso = 640,
        isoLabel = "ISO 640/29°",
        subtitle = "一次性银盐即时相纸倾向，高抬暖乳灰黑场、柔焦乳白光晕与陈化暖棕纸基。",
        filmWeightR = 0.260f, filmWeightG = 0.440f, filmWeightB = 0.300f,
        blackFloor = 0.118f, whiteCeil = 0.918f, pivotEV = -0.16f,
        baseContrast = 1.42f, nu = 0.82f, eps = 0.0065f,
        filmSoftness = 0.44f, callierQ = 0.04f,
        acutanceAmount = -0.28f, acutanceRadius = 2.8f,
        halationThresh = 0.58f, halationGlow = 0.56f, halationRadiusFrac = 0.025f,
        grainStrength = 0.016f, grainSize = 1.08f, grainClumpMix = 0.24f, grainShadowFloor = 0.14f,
        grainMorphology = 0.28f, spectralProfileIndex = -1,
        paperTone = PaperTone.SILVER, defaultFilter = OpticalColorFilter.OFF,
        vignetteStrength = 0.94f, grainLumaMode = GrainLumaMode.MIDTONE_PEAK, baseTint = StockBaseTint.POLAROID_WARM_CREAM
    )

    val FROST_100 = FilmRecipe(
        id = "frost_100",
        name = "FROST 100",
        displayNameZh = "冷银微霜 100",
        iso = 100,
        isoLabel = "ISO 100/21°",
        subtitle = "日系清冷细腻倾向，中高调通透锐利、亮部洁净无粒而暗部泛起波纹细粒。",
        filmWeightR = 0.125f, filmWeightG = 0.495f, filmWeightB = 0.380f,
        blackFloor = 0.020f, whiteCeil = 0.996f, pivotEV = -0.28f,
        baseContrast = 1.16f, nu = 1.68f, eps = 0.0032f,
        filmSoftness = 0.00f, callierQ = 0.20f,
        acutanceAmount = 0.44f, acutanceRadius = 1.6f,
        halationThresh = 1.08f, halationGlow = 0.04f, halationRadiusFrac = 0.005f,
        grainStrength = 0.022f, grainSize = 0.88f, grainClumpMix = 0.20f, grainShadowFloor = 0.16f,
        grainMorphology = 0.20f, spectralProfileIndex = -1,
        paperTone = PaperTone.SILVER, defaultFilter = OpticalColorFilter.OFF,
        vignetteStrength = 0.08f, grainLumaMode = GrainLumaMode.SHADOW_WEIGHTED, baseTint = StockBaseTint.COOL_SILVER_FROST
    )

    val PAN_50 = FilmRecipe(
        id = "pan_50",
        name = "PAN 50",
        displayNameZh = "极细银盐 50",
        iso = 50,
        isoLabel = "ISO 50/18°",
        subtitle = "早截止全色乳剂，极净深黑与高频蚀刻锐度，近零光晕。",
        filmWeightR = 0.15f, filmWeightG = 0.34f, filmWeightB = 0.51f,
        blackFloor = 0.004f, whiteCeil = 0.996f, pivotEV = -0.02f,
        baseContrast = 1.28f, nu = 1.35f, eps = 0.0012f,
        filmSoftness = 0.04f, callierQ = 0.06f,
        acutanceAmount = 0.22f, acutanceRadius = 1.2f,
        halationThresh = 1.15f, halationGlow = 0.04f, halationRadiusFrac = 0.004f,
        grainStrength = 0.012f, grainSize = 0.8f, grainClumpMix = 0.15f, grainShadowFloor = 0.06f,
        grainMorphology = 0.12f, spectralProfileIndex = 0,
        paperTone = PaperTone.SILVER
    )

    val ORTHO_100 = FilmRecipe(
        id = "ortho_100",
        name = "ORTHO 100",
        displayNameZh = "正色人像 100",
        iso = 100,
        isoLabel = "ISO 100/21°",
        subtitle = "红光盲正色光谱，压深红唇砖墙并雕塑肌理，配暖调巴莱塔。",
        filmWeightR = 0.01f, filmWeightG = 0.44f, filmWeightB = 0.55f,
        blackFloor = 0.008f, whiteCeil = 0.988f, pivotEV = -0.05f,
        baseContrast = 1.14f, nu = 1.40f, eps = 0.0018f,
        filmSoftness = 0.08f, callierQ = 0.08f,
        acutanceAmount = 0.18f, acutanceRadius = 1.4f,
        halationThresh = 1.15f, halationGlow = 0.04f, halationRadiusFrac = 0.004f,
        grainStrength = 0.016f, grainSize = 0.9f, grainClumpMix = 0.18f, grainShadowFloor = 0.08f,
        grainMorphology = 0.16f, spectralProfileIndex = 1,
        paperTone = PaperTone.WARM
    )

    val STREET_400 = FilmRecipe(
        id = "street_400",
        name = "STREET 400",
        displayNameZh = "纪实全色 400",
        iso = 400,
        isoLabel = "ISO 400/27°",
        subtitle = "经典高蓝敏立方形银盐与舒展宽容中灰，全天候耐拉纪实基准。",
        filmWeightR = 0.180f, filmWeightG = 0.350f, filmWeightB = 0.470f,
        blackFloor = 0.012f, whiteCeil = 0.984f, pivotEV = 0.02f,
        baseContrast = 1.26f, nu = 1.18f, eps = 0.0022f,
        filmSoftness = 0.12f, callierQ = 0.24f,
        acutanceAmount = 0.26f, acutanceRadius = 2.2f,
        halationThresh = 0.90f, halationGlow = 0.10f, halationRadiusFrac = 0.009f,
        grainStrength = 0.044f, grainSize = 1.45f, grainClumpMix = 0.46f, grainShadowFloor = 0.15f,
        grainMorphology = 0.82f, spectralProfileIndex = -1,
        paperTone = PaperTone.SILVER, defaultFilter = OpticalColorFilter.OFF,
        vignetteStrength = 0.22f, grainLumaMode = GrainLumaMode.MIDTONE_PEAK, baseTint = StockBaseTint.NEUTRAL
    )

    val CINE_250 = FilmRecipe(
        id = "cine_250",
        name = "CINE 250",
        displayNameZh = "银幕柔肩 250",
        iso = 250,
        isoLabel = "ISO 250/25°",
        subtitle = "经典黑白电影负片倾向，均衡光谱、丝滑高光滚降、柔和银白溢光与深沉硒调暗位。",
        filmWeightR = 0.340f, filmWeightG = 0.400f, filmWeightB = 0.260f,
        blackFloor = 0.042f, whiteCeil = 0.912f, pivotEV = 0.04f,
        baseContrast = 0.96f, nu = 1.36f, eps = 0.0038f,
        filmSoftness = 0.22f, callierQ = 0.22f,
        acutanceAmount = 0.10f, acutanceRadius = 6.4f,
        halationThresh = 0.56f, halationGlow = 0.64f, halationRadiusFrac = 0.028f,
        grainStrength = 0.032f, grainSize = 1.28f, grainClumpMix = 0.36f, grainShadowFloor = 0.12f,
        grainMorphology = 0.60f, spectralProfileIndex = -1,
        paperTone = PaperTone.SELENIUM, defaultFilter = OpticalColorFilter.OFF,
        vignetteStrength = 0.38f, grainLumaMode = GrainLumaMode.MIDTONE_PEAK, baseTint = StockBaseTint.CINEMA_TEAL_TUNGSTEN
    )

    val NOIR_1600 = FilmRecipe(
        id = "noir_1600",
        name = "NOIR 1600",
        displayNameZh = "迫冲暗光 1600",
        iso = 1600,
        isoLabel = "EI 1600/33°",
        subtitle = "迫冲两档死黑剪影与凌厉陡升反差，团簇颗粒伴高反差白晕。",
        filmWeightR = 0.19f, filmWeightG = 0.39f, filmWeightB = 0.42f,
        blackFloor = 0.003f, whiteCeil = 0.994f, pivotEV = 0.32f,
        baseContrast = 1.38f, nu = 0.58f, eps = 0.0012f,
        filmSoftness = 0.28f, callierQ = 0.30f,
        acutanceAmount = 0.24f, acutanceRadius = 3.0f,
        halationThresh = 0.78f, halationGlow = 0.28f, halationRadiusFrac = 0.012f,
        grainStrength = 0.062f, grainSize = 1.9f, grainClumpMix = 0.55f, grainShadowFloor = 0.08f,
        grainMorphology = 0.90f, spectralProfileIndex = 4,
        paperTone = PaperTone.SELENIUM
    )

    val GRIT_3200 = FilmRecipe(
        id = "grit_3200",
        name = "GRIT 3200",
        displayNameZh = "夜航迫冲 3200",
        iso = 3200,
        isoLabel = "EI 3200/36°",
        subtitle = "暗光迫冲粗粒乳剂，微抬烟熏底雾、全域粗大有机团簇颗粒与夜景柔光灯晕。",
        filmWeightR = 0.150f, filmWeightG = 0.300f, filmWeightB = 0.550f,
        blackFloor = 0.064f, whiteCeil = 0.952f, pivotEV = 0.14f,
        baseContrast = 1.44f, nu = 0.84f, eps = 0.0056f,
        filmSoftness = 0.28f, callierQ = 0.22f,
        acutanceAmount = -0.08f, acutanceRadius = 2.4f,
        halationThresh = 0.60f, halationGlow = 0.50f, halationRadiusFrac = 0.022f,
        grainStrength = 0.096f, grainSize = 2.45f, grainClumpMix = 0.80f, grainShadowFloor = 0.34f,
        grainMorphology = 0.88f, spectralProfileIndex = -1,
        paperTone = PaperTone.SILVER, defaultFilter = OpticalColorFilter.OFF,
        vignetteStrength = 0.62f, grainLumaMode = GrainLumaMode.FULL_RANGE, baseTint = StockBaseTint.SMOKY_OLIVE_CHARCOAL
    )

    val INFRA_400 = FilmRecipe(
        id = "infra_400",
        name = "INFRA 400",
        displayNameZh = "红外梦境 400",
        iso = 400,
        isoLabel = "IR-720 · ISO 400",
        subtitle = "720nm 经典红外银盐倾向，树叶如雪发白、天空沉如墨砚，伴无防光晕层柔白光晕与空灵粗粒。",
        filmWeightR = 0.820f, filmWeightG = 0.180f, filmWeightB = 0.000f,
        blackFloor = 0.004f, whiteCeil = 0.996f, pivotEV = 0.04f,
        baseContrast = 1.38f, nu = 1.04f, eps = 0.0016f,
        filmSoftness = 0.16f, callierQ = 0.18f,
        acutanceAmount = 0.18f, acutanceRadius = 2.2f,
        halationThresh = 0.54f, halationGlow = 0.68f, halationRadiusFrac = 0.028f,
        grainStrength = 0.046f, grainSize = 1.54f, grainClumpMix = 0.50f, grainShadowFloor = 0.15f,
        grainMorphology = 0.76f, spectralProfileIndex = -2,
        paperTone = PaperTone.SILVER, defaultFilter = OpticalColorFilter.OFF,
        vignetteStrength = 0.44f, grainLumaMode = GrainLumaMode.MIDTONE_PEAK, baseTint = StockBaseTint.INFRARED_ROSE_PEARL
    )

    val DEEP_SKY_R25 = FilmRecipe(
        id = "deep_sky_r25",
        name = "SKY R25",
        displayNameZh = "墨空巨石",
        iso = 200,
        isoLabel = "R25 · ISO 200",
        subtitle = "内置 R25 深红滤镜与雕塑高反差，蓝天直压墨黑、白云与建筑线条凌厉。",
        filmWeightR = 0.21f, filmWeightG = 0.38f, filmWeightB = 0.41f,
        blackFloor = 0.004f, whiteCeil = 0.992f, pivotEV = 0.04f,
        baseContrast = 1.24f, nu = 1.15f, eps = 0.0016f,
        filmSoftness = 0.08f, callierQ = 0.24f,
        acutanceAmount = 0.26f, acutanceRadius = 1.8f,
        halationThresh = 0.96f, halationGlow = 0.10f, halationRadiusFrac = 0.007f,
        grainStrength = 0.024f, grainSize = 1.2f, grainClumpMix = 0.28f, grainShadowFloor = 0.08f,
        grainMorphology = 0.48f, spectralProfileIndex = 2,
        highlights = 0.8f, shadows = -1.2f, grade = 2.2f, grain = -0.5f,
        paperTone = PaperTone.SILVER,
        defaultFilter = OpticalColorFilter.R25
    )

    val SELENIUM_GALLERY = FilmRecipe(
        id = "selenium_gallery",
        name = "SELENIUM",
        displayNameZh = "硒调典藏",
        iso = 100,
        isoLabel = "Y2 · ISO 100",
        subtitle = "Y2 黄镜叠加典藏硒调深黑暗部，金属般润泽高光，一眼当代美术馆质感。",
        filmWeightR = 0.15f, filmWeightG = 0.34f, filmWeightB = 0.51f,
        blackFloor = 0.003f, whiteCeil = 0.994f, pivotEV = 0.02f,
        baseContrast = 1.26f, nu = 1.25f, eps = 0.0014f,
        filmSoftness = 0.06f, callierQ = 0.14f,
        acutanceAmount = 0.24f, acutanceRadius = 1.5f,
        halationThresh = 1.05f, halationGlow = 0.08f, halationRadiusFrac = 0.005f,
        grainStrength = 0.014f, grainSize = 0.85f, grainClumpMix = 0.16f, grainShadowFloor = 0.06f,
        grainMorphology = 0.18f, spectralProfileIndex = 0,
        highlights = 0.8f, shadows = -1.4f, grade = 1.6f, grain = -1.0f,
        paperTone = PaperTone.SELENIUM,
        defaultFilter = OpticalColorFilter.Y2
    )

    val WARM_BARYTA = FilmRecipe(
        id = "warm_baryta",
        name = "BARYTA",
        displayNameZh = "暖调人文",
        iso = 200,
        isoLabel = "O2 · ISO 200",
        subtitle = "O2 橙镜柔肤提亮配奶油暖白纸基与温润棕黑暗部，人文纪实与人像绝杀。",
        filmWeightR = 0.21f, filmWeightG = 0.38f, filmWeightB = 0.41f,
        blackFloor = 0.016f, whiteCeil = 0.976f, pivotEV = -0.04f,
        baseContrast = 1.06f, nu = 1.24f, eps = 0.0024f,
        filmSoftness = 0.16f, callierQ = 0.20f,
        acutanceAmount = 0.18f, acutanceRadius = 2.0f,
        halationThresh = 0.90f, halationGlow = 0.15f, halationRadiusFrac = 0.009f,
        grainStrength = 0.030f, grainSize = 1.35f, grainClumpMix = 0.32f, grainShadowFloor = 0.11f,
        grainMorphology = 0.64f, spectralProfileIndex = 2,
        highlights = 0.6f, shadows = 0.9f, grade = 0.8f, grain = 0.4f,
        paperTone = PaperTone.WARM,
        defaultFilter = OpticalColorFilter.O2
    )

    val HIGH_KEY_AIR = FilmRecipe(
        id = "high_key_air",
        name = "AIR 100",
        displayNameZh = "海天留白",
        iso = 100,
        isoLabel = "G11 · ISO 100",
        subtitle = "G11 绿镜配通透高调曲线与微不可察细腻颗粒，专为极简留白与明亮空间打造。",
        filmWeightR = 0.15f, filmWeightG = 0.34f, filmWeightB = 0.51f,
        blackFloor = 0.022f, whiteCeil = 0.998f, pivotEV = -0.22f,
        baseContrast = 0.92f, nu = 1.42f, eps = 0.0028f,
        filmSoftness = 0.05f, callierQ = 0.06f,
        acutanceAmount = 0.14f, acutanceRadius = 1.2f,
        halationThresh = 1.08f, halationGlow = 0.06f, halationRadiusFrac = 0.005f,
        grainStrength = 0.010f, grainSize = 0.75f, grainClumpMix = 0.12f, grainShadowFloor = 0.05f,
        grainMorphology = 0.10f, spectralProfileIndex = 0,
        highlights = 2.2f, shadows = 2.6f, grade = -0.9f, grain = -1.6f,
        paperTone = PaperTone.SILVER,
        defaultFilter = OpticalColorFilter.G11
    )

    val ALL: List<FilmRecipe> = listOf(
        MONO_M,
        STREET_HC,
        STREET_400,
        INSTANT_600,
        FROST_100,
        CINE_250,
        GRIT_3200,
        INFRA_400
    )

    val LEGACY_RETIRED: List<FilmRecipe> = listOf(
        PAN_50,
        ORTHO_100,
        NOIR_1600,
        DEEP_SKY_R25,
        SELENIUM_GALLERY,
        WARM_BARYTA,
        HIGH_KEY_AIR
    )

    fun findByIdIncludingLegacy(id: String): FilmRecipe? =
        ALL.firstOrNull { it.id == id } ?: LEGACY_RETIRED.firstOrNull { it.id == id }

    fun migratedActiveStockId(id: String): String = when {
        ALL.any { it.id == id } -> id
        id == "pan_50" || id == "high_key_air" || id == "selenium_gallery" -> "frost_100"
        id == "noir_1600" || id == "deep_sky_r25" -> "street_hc"
        id == "ortho_100" -> "mono_m"
        id == "warm_baryta" -> "instant_600"
        else -> "street_400"
    }
}
