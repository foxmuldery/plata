package com.plata.darkroom.review

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * Natural achievement milestones where Ag47 may quietly invoke Google Play's native In-App Review API.
 * Zero sentiment pre-screening dialogs (strictly compliant with Google Play policy).
 */
enum class StoreReviewMilestone(val rawValue: String) {
    PRINT_EXPORTED("printExported"),
    SUPERSNAP_ROLL_DEVELOPED("superSnapRollDeveloped"),
    CUSTOM_RECIPE_SAVED("customRecipeSaved"),
    CAMERA_CAPTURE_REVIEWED("cameraCaptureReviewed")
}

/**
 * Strictly on-device, zero-PII local counters stored in SharedPreferences.
 * Never stores filenames, photo content, account identifiers, or network state.
 */
data class StoreReviewHistory(
    val activeDayKeys: Set<String> = emptySet(),
    val savedPrintCount: Int = 0,
    val completedExportCount: Int = 0,
    val developedRollCount: Int = 0,
    val savedRecipeCount: Int = 0,
    val capturedPhotoCount: Int = 0,
    val lastPromptedVersion: String? = null,
    val lastPromptedAtMs: Long? = null
) {
    fun withActiveDay(nowMs: Long, timeZone: TimeZone = TimeZone.getDefault()): StoreReviewHistory {
        val next = (activeDayKeys + dayKey(nowMs, timeZone)).let { keys ->
            if (keys.size > 120) keys.sorted().takeLast(60).toSet() else keys
        }
        return copy(activeDayKeys = next)
    }

    fun withPrompted(appVersion: String, nowMs: Long): StoreReviewHistory {
        val trimmed = appVersion.trim()
        return copy(
            lastPromptedVersion = if (trimmed.isNotEmpty()) trimmed else lastPromptedVersion,
            lastPromptedAtMs = nowMs
        )
    }

    companion object {
        fun dayKey(timestampMs: Long, timeZone: TimeZone = TimeZone.getDefault()): String {
            val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            fmt.timeZone = timeZone
            return fmt.format(Date(timestampMs))
        }
    }
}

/**
 * Pure Kotlin policy engine for in-app review gating (100% JVM unit-testable, mirrors iOS StoreReviewPolicy).
 */
object StoreReviewPolicy {
    const val PLAY_STORE_PACKAGE_ID = "com.plata.darkroom"
    const val PLAY_STORE_MARKET_URL = "market://details?id=$PLAY_STORE_PACKAGE_ID"
    const val PLAY_STORE_WEB_URL = "https://play.google.com/store/apps/details?id=$PLAY_STORE_PACKAGE_ID"
    const val SUPPORT_URL = "https://ag47.foxlaoy.com/support"

    const val MINIMUM_ACTIVE_DAYS = 3
    const val MINIMUM_SAVED_PRINTS = 3
    const val MINIMUM_COOLDOWN_DAYS = 90L
    const val MILLIS_PER_DAY = 86_400_000L
    const val SETTLE_DELAY_MS = 700L
    const val MINIMUM_SUPERSNAP_FRAMES = 6

    fun hasReachedEngagementThreshold(history: StoreReviewHistory): Boolean =
        history.activeDayKeys.size >= MINIMUM_ACTIVE_DAYS ||
            history.savedPrintCount >= MINIMUM_SAVED_PRINTS

    fun shouldRequestReview(
        milestone: StoreReviewMilestone,
        history: StoreReviewHistory,
        appVersion: String,
        nowMs: Long,
        isBusy: Boolean = false,
        isKeyboardVisible: Boolean = false
    ): Boolean {
        if (isBusy || isKeyboardVisible) return false
        val version = appVersion.trim()
        if (version.isEmpty() || !hasReachedEngagementThreshold(history)) return false

        val milestoneReady = when (milestone) {
            StoreReviewMilestone.PRINT_EXPORTED -> history.completedExportCount >= 1
            StoreReviewMilestone.SUPERSNAP_ROLL_DEVELOPED -> history.developedRollCount >= 1
            StoreReviewMilestone.CUSTOM_RECIPE_SAVED -> history.savedRecipeCount >= 1
            StoreReviewMilestone.CAMERA_CAPTURE_REVIEWED -> history.capturedPhotoCount >= 1
        }
        if (!milestoneReady) return false

        if (history.lastPromptedVersion == version) return false

        val lastPrompted = history.lastPromptedAtMs
        if (lastPrompted != null && (nowMs - lastPrompted) < MINIMUM_COOLDOWN_DAYS * MILLIS_PER_DAY) {
            return false
        }

        return true
    }
}
