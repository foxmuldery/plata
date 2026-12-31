package com.plata.darkroom.review

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Lightweight Android adapter wrapping [StoreReviewPolicy] with SharedPreferences persistence,
 * 700ms post-settle live idle verification (matching iOS P0 fix), and flavor-isolated Play launch.
 */
class AppReviewPrompter(
    private val store: ReviewHistoryStore,
    private val scope: CoroutineScope,
    private val appVersionProvider: () -> String,
    private val inAppReviewEnabled: Boolean,
    private val launcher: PlayReviewLauncher = createPlatformPlayReviewLauncher(),
    private val settleDelayMs: Long = StoreReviewPolicy.SETTLE_DELAY_MS,
    private val clock: () -> Long = System::currentTimeMillis,
    private val delayFn: suspend (Long) -> Unit = { delay(it) },
    private val onPromptedLog: (StoreReviewMilestone, String, StoreReviewHistory) -> Unit = { _, _, _ -> }
) {
    private var history: StoreReviewHistory = store.load()
    private var pendingJob: Job? = null
    var pendingMilestone: StoreReviewMilestone? = null
        private set
    private val recordedSessionPrintTokens = mutableSetOf<String>()
    private val recordedSessionCaptureTokens = mutableSetOf<String>()

    val hasPendingPrompt: Boolean
        get() = pendingJob?.isActive == true

    fun currentHistory(): StoreReviewHistory = history

    fun recordActiveDay(nowMs: Long = clock()) {
        val updated = history.withActiveDay(nowMs)
        if (updated.activeDayKeys.size != history.activeDayKeys.size) {
            history = updated
            store.save(history)
        }
    }

    fun recordCameraCaptureSaved(dedupToken: String? = null, nowMs: Long = clock()) {
        if (dedupToken != null && !recordedSessionCaptureTokens.add(dedupToken)) return
        history = history.withActiveDay(nowMs).copy(
            savedPrintCount = history.savedPrintCount + 1,
            capturedPhotoCount = history.capturedPhotoCount + 1
        )
        store.save(history)
    }

    fun maybePromptAfterCameraCapturesIfIdle(
        activityProvider: () -> Activity?,
        isBusyProvider: () -> Boolean,
        isKeyboardVisibleProvider: () -> Boolean = { false }
    ) {
        schedulePromptIfEligible(
            milestone = StoreReviewMilestone.CAMERA_CAPTURE_REVIEWED,
            activityProvider = activityProvider,
            isBusyProvider = isBusyProvider,
            isKeyboardVisibleProvider = isKeyboardVisibleProvider
        )
    }

    fun recordPrintExportedAndMaybePrompt(
        dedupToken: String? = null,
        activityProvider: () -> Activity?,
        isBusyProvider: () -> Boolean,
        isKeyboardVisibleProvider: () -> Boolean = { false },
        nowMs: Long = clock()
    ) {
        if (dedupToken != null && !recordedSessionPrintTokens.add(dedupToken)) return
        history = history.withActiveDay(nowMs).copy(
            savedPrintCount = history.savedPrintCount + 1,
            completedExportCount = history.completedExportCount + 1
        )
        store.save(history)
        schedulePromptIfEligible(
            milestone = StoreReviewMilestone.PRINT_EXPORTED,
            activityProvider = activityProvider,
            isBusyProvider = isBusyProvider,
            isKeyboardVisibleProvider = isKeyboardVisibleProvider
        )
    }

    fun recordSuperSnapRollDevelopedAndMaybePrompt(
        frameCount: Int,
        activityProvider: () -> Activity?,
        isBusyProvider: () -> Boolean,
        isKeyboardVisibleProvider: () -> Boolean = { false },
        nowMs: Long = clock()
    ) {
        if (frameCount < StoreReviewPolicy.MINIMUM_SUPERSNAP_FRAMES) return
        history = history.withActiveDay(nowMs).copy(
            developedRollCount = history.developedRollCount + 1
        )
        store.save(history)
        schedulePromptIfEligible(
            milestone = StoreReviewMilestone.SUPERSNAP_ROLL_DEVELOPED,
            activityProvider = activityProvider,
            isBusyProvider = isBusyProvider,
            isKeyboardVisibleProvider = isKeyboardVisibleProvider
        )
    }

    fun recordCustomRecipeSavedAndMaybePrompt(
        activityProvider: () -> Activity?,
        isBusyProvider: () -> Boolean,
        isKeyboardVisibleProvider: () -> Boolean = { false },
        nowMs: Long = clock()
    ) {
        history = history.withActiveDay(nowMs).copy(
            savedRecipeCount = history.savedRecipeCount + 1
        )
        store.save(history)
        schedulePromptIfEligible(
            milestone = StoreReviewMilestone.CUSTOM_RECIPE_SAVED,
            activityProvider = activityProvider,
            isBusyProvider = isBusyProvider,
            isKeyboardVisibleProvider = isKeyboardVisibleProvider
        )
    }

    fun cancelPendingPrompt(includeTransitionMilestones: Boolean = false) {
        if (!includeTransitionMilestones && pendingMilestone == StoreReviewMilestone.SUPERSNAP_ROLL_DEVELOPED) {
            return
        }
        pendingJob?.cancel()
        pendingJob = null
        pendingMilestone = null
    }

    private fun schedulePromptIfEligible(
        milestone: StoreReviewMilestone,
        activityProvider: () -> Activity?,
        isBusyProvider: () -> Boolean,
        isKeyboardVisibleProvider: () -> Boolean
    ) {
        if (!inAppReviewEnabled) return

        val appVersion = appVersionProvider()
        // Defer live `isBusyProvider()` until after settleDelayMs so dismissing sheets do not
        // kill the milestone before the transition completes (mirrors iOS P0 fix).
        if (!StoreReviewPolicy.shouldRequestReview(
                milestone = milestone,
                history = history,
                appVersion = appVersion,
                nowMs = clock(),
                isBusy = false,
                isKeyboardVisible = isKeyboardVisibleProvider()
            )
        ) {
            return
        }

        pendingJob?.cancel()
        pendingMilestone = milestone
        pendingJob = scope.launch {
            if (settleDelayMs > 0L) {
                delayFn(settleDelayMs)
            }
            val nowMs = clock()
            val version = appVersionProvider()
            try {
                if (!StoreReviewPolicy.shouldRequestReview(
                        milestone = milestone,
                        history = history,
                        appVersion = version,
                        nowMs = nowMs,
                        isBusy = isBusyProvider(),
                        isKeyboardVisible = isKeyboardVisibleProvider()
                    )
                ) {
                    return@launch
                }
                val activity = activityProvider() ?: return@launch
                if (activity.isFinishing || activity.isDestroyed) return@launch
                launcher.launch(activity) { launched ->
                    if (launched) {
                        history = history.withPrompted(version, nowMs)
                        store.save(history)
                        onPromptedLog(milestone, version, history)
                    }
                }
            } finally {
                if (pendingMilestone == milestone) {
                    pendingMilestone = null
                    pendingJob = null
                }
            }
        }
    }

    companion object {
        private const val PREFS_NAME = "ag47_store_review_history_v1"
        private const val KEY_JSON = "history_json"

        fun fromContext(
            context: Context,
            scope: CoroutineScope,
            appVersion: String,
            inAppReviewEnabled: Boolean,
            onPromptedLog: (StoreReviewMilestone, String, StoreReviewHistory) -> Unit = { _, _, _ -> }
        ): AppReviewPrompter {
            val prefs = context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val store = object : ReviewHistoryStore {
                override fun load(): StoreReviewHistory {
                    val raw = prefs.getString(KEY_JSON, null) ?: return StoreReviewHistory()
                    return runCatching { decodeHistory(raw) }.getOrDefault(StoreReviewHistory())
                }

                override fun save(history: StoreReviewHistory) {
                    prefs.edit().putString(KEY_JSON, encodeHistory(history)).apply()
                }
            }
            return AppReviewPrompter(
                store = store,
                scope = scope,
                appVersionProvider = { appVersion },
                inAppReviewEnabled = inAppReviewEnabled,
                onPromptedLog = onPromptedLog
            )
        }

        fun openPlayStoreReview(context: Context) {
            val marketIntent = Intent(Intent.ACTION_VIEW, Uri.parse(StoreReviewPolicy.PLAY_STORE_MARKET_URL)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            val openedMarket = runCatching {
                context.startActivity(marketIntent)
            }.isSuccess
            if (!openedMarket) {
                val webIntent = Intent(Intent.ACTION_VIEW, Uri.parse(StoreReviewPolicy.PLAY_STORE_WEB_URL)).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                runCatching { context.startActivity(webIntent) }
            }
        }

        fun openSupportPage(context: Context) {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(StoreReviewPolicy.SUPPORT_URL)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            runCatching { context.startActivity(intent) }
        }

        internal fun encodeHistory(history: StoreReviewHistory): String = buildString {
            append("activeDayKeys=").append(history.activeDayKeys.sorted().joinToString(",")).append('\n')
            append("savedPrintCount=").append(history.savedPrintCount).append('\n')
            append("completedExportCount=").append(history.completedExportCount).append('\n')
            append("developedRollCount=").append(history.developedRollCount).append('\n')
            append("savedRecipeCount=").append(history.savedRecipeCount).append('\n')
            append("capturedPhotoCount=").append(history.capturedPhotoCount).append('\n')
            history.lastPromptedVersion?.let { append("lastPromptedVersion=").append(it).append('\n') }
            history.lastPromptedAtMs?.let { append("lastPromptedAtMs=").append(it).append('\n') }
        }

        internal fun decodeHistory(raw: String): StoreReviewHistory {
            val map = mutableMapOf<String, String>()
            raw.lineSequence().forEach { line ->
                val idx = line.indexOf('=')
                if (idx > 0) {
                    map[line.substring(0, idx).trim()] = line.substring(idx + 1).trim()
                }
            }
            val days = map["activeDayKeys"]
                ?.split(',')
                ?.map { it.trim() }
                ?.filter { it.isNotEmpty() }
                ?.toSet()
                ?: emptySet()
            return StoreReviewHistory(
                activeDayKeys = days,
                savedPrintCount = map["savedPrintCount"]?.toIntOrNull() ?: 0,
                completedExportCount = map["completedExportCount"]?.toIntOrNull() ?: 0,
                developedRollCount = map["developedRollCount"]?.toIntOrNull() ?: 0,
                savedRecipeCount = map["savedRecipeCount"]?.toIntOrNull() ?: 0,
                capturedPhotoCount = map["capturedPhotoCount"]?.toIntOrNull() ?: 0,
                lastPromptedVersion = map["lastPromptedVersion"]?.takeIf { it.isNotBlank() },
                lastPromptedAtMs = map["lastPromptedAtMs"]?.toLongOrNull()
            )
        }
    }
}

interface ReviewHistoryStore {
    fun load(): StoreReviewHistory
    fun save(history: StoreReviewHistory)
}
