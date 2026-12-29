package com.plata.darkroom.updater

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.plata.darkroom.BuildConfig
import com.plata.darkroom.MainActivity
import com.plata.darkroom.R
import com.plata.darkroom.data.RecipeRepository
import com.plata.darkroom.model.AppLanguage
import com.plata.darkroom.model.PlataL10n
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.io.File

data class OtaDownloadUiState(
    val isDownloading: Boolean = false,
    val progress: Float? = null,
    val statusText: String? = null,
    val completedOutcome: UpdateDownloadOutcome? = null,
    val completedRelease: UpdateReleaseInfo? = null,
    val completedNonce: Long = 0L,
    val failedMessage: String? = null,
    val pausedByUser: Boolean = false
)

/**
 * Foreground Service (`FOREGROUND_SERVICE_TYPE_DATA_SYNC`) that keeps Android OTA downloads
 * alive across screen-off / Doze / background app switches with `PARTIAL_WAKE_LOCK` + `WifiLock`,
 * live notification progress bar, one-tap notification Pause button, and observable [state].
 *
 * Registered ONLY in the `direct` flavor manifest (strictly omitted from Google Play builds).
 */
class PlataOtaDownloadService : Service() {

    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var activeId = 0
    private var activeJob: Job? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null
    private var lastNotificationUpdateMs: Long = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!BuildConfig.ENABLE_SELF_UPDATER) {
            stopSelf()
            return START_NOT_STICKY
        }

        when (intent?.action) {
            ACTION_PAUSE -> {
                handlePauseRequest(startId)
                return START_NOT_STICKY
            }
            ACTION_START -> {
                val release = pendingRelease
                val currentVer = pendingCurrentVersionCode
                if (release == null) {
                    stopSelf()
                    return START_NOT_STICKY
                }
                startDownloadTask(release, currentVer, startId)
                return START_NOT_STICKY
            }
            else -> {
                stopSelf()
                return START_NOT_STICKY
            }
        }
    }

    private fun startDownloadTask(release: UpdateReleaseInfo, currentVersionCode: Int, startId: Int) {
        activeId = startId
        activeJob?.cancel()
        ensureNotificationChannel()
        acquireLocks()

        val appLang = runCatching { RecipeRepository(applicationContext).loadAppLanguage() }.getOrDefault(AppLanguage.SYSTEM)
        val initialText = PlataL10n.tr("正在连接更新节点（熄屏可继续下载）...", appLang)
        _state.value = OtaDownloadUiState(
            isDownloading = true,
            progress = _state.value.progress?.takeIf { it in 0.01f..0.99f } ?: 0.02f,
            statusText = initialText,
            pausedByUser = false
        )
        startForegroundCompat(buildProgressNotification(release.versionName, initialText, 2))

        activeJob = serviceScope.launch {
            try {
                val result = transferLock.withLock {
                    PlataAppUpdater.downloadAndVerifyUpdate(
                        context = applicationContext,
                        release = release,
                        currentVersionCode = currentVersionCode,
                        onProgress = { p -> serviceScope.launch progress@{
                            if (activeId != startId) return@progress
                            val clamped = p.coerceIn(0f, 1f)
                            val cur = _state.value
                            if (cur.isDownloading) {
                                _state.value = cur.copy(progress = clamped)
                                maybeUpdateNotification(release.versionName, cur.statusText ?: initialText, (clamped * 100f).toInt())
                            }
                        } },
                        onStageText = { stage -> serviceScope.launch stageUpdate@{
                            if (activeId != startId) return@stageUpdate
                            val cur = _state.value
                            if (cur.isDownloading) {
                                _state.value = cur.copy(statusText = stage)
                                val pct = ((cur.progress ?: 0f) * 100f).toInt().coerceIn(0, 100)
                                maybeUpdateNotification(release.versionName, stage, pct, force = false)
                            }
                        } }
                    )
                }
                if (activeId != startId) return@launch
                result.onSuccess { outcome ->
                    val dlMb = String.format(java.util.Locale.US, "%.1f", outcome.downloadedBytes / (1024.0 * 1024.0))
                    val doneText = if (outcome.usedDelta) {
                        PlataL10n.trf("增量合成校验通过（仅下载 %s MB），正在调起安装器...", appLang, dlMb)
                    } else {
                        PlataL10n.trf("校验通过（%s MB），正在调起系统安装器...", appLang, dlMb)
                    }
                    _state.value = OtaDownloadUiState(
                        isDownloading = false,
                        progress = null,
                        statusText = doneText,
                        completedOutcome = outcome,
                        completedRelease = release,
                        completedNonce = System.currentTimeMillis()
                    )
                    showReadyToInstallNotification(release, outcome.apkFile)
                    // Launch system installer directly when allowed; notification tap acts as reliable fallback when screen was locked
                    runCatching {
                        PlataAppUpdater.launchApkInstaller(
                            context = applicationContext,
                            apkFile = outcome.apkFile,
                            expectedVersionCode = release.versionCode.toLong(),
                            expectedSignerCertSha256 = release.signerCertSha256
                        )
                    }
                }.onFailure { err ->
                    val partial = withContext(Dispatchers.IO) {
                        PlataAppUpdater.getSavedPartialInfo(applicationContext, release, currentVersionCode)
                    }
                    if (activeId != startId) return@launch
                    val resumeHint = if (partial != null && partial.totalBytes > 0L) {
                        val doneMb = String.format(java.util.Locale.US, "%.1f", partial.downloadedBytes / (1024.0 * 1024.0))
                        val totalMb = String.format(java.util.Locale.US, "%.1f", partial.totalBytes / (1024.0 * 1024.0))
                        PlataL10n.trf("（已保存断点 %s/%s MB，点按钮继续）", appLang, doneMb, totalMb)
                    } else ""
                    val errText = PlataL10n.trf("更新失败：%s", appLang, err.message ?: PlataL10n.tr("网络异常", appLang)) + resumeHint
                    _state.value = OtaDownloadUiState(
                        isDownloading = false,
                        progress = null,
                        statusText = errText,
                        failedMessage = errText
                    )
                }
            } catch (_: CancellationException) {
                if (activeId != startId) return@launch
                val partial = PlataAppUpdater.getSavedPartialInfo(applicationContext, release, currentVersionCode)
                val pausedText = if (partial != null && partial.totalBytes > 0L) {
                    val doneMb = String.format(java.util.Locale.US, "%.1f", partial.downloadedBytes / (1024.0 * 1024.0))
                    val totalMb = String.format(java.util.Locale.US, "%.1f", partial.totalBytes / (1024.0 * 1024.0))
                    PlataL10n.trf("已暂停下载，断点已保留（%s / %s MB），点击可断点续传", appLang, doneMb, totalMb)
                } else {
                    PlataL10n.tr("已暂停下载，点击可重新下载", appLang)
                }
                _state.value = OtaDownloadUiState(
                    isDownloading = false,
                    progress = null,
                    statusText = pausedText,
                    pausedByUser = true
                )
            } finally {
                if (activeId == startId) finish(startId)
            }
        }
    }

    private fun finish(startId: Int) {
        activeId = 0
        releaseLocks()
        stopForegroundCompat(removeNotification = true)
        stopSelfResult(startId)
    }

    private fun handlePauseRequest(startId: Int) {
        activeId = startId
        activeJob?.cancel()
        _state.value = OtaDownloadUiState(isDownloading = false, progress = null,
            statusText = "已暂停下载，点击可继续", pausedByUser = true)
        finish(startId)
    }

    override fun onDestroy() {
        activeId = 0
        activeJob?.cancel()
        serviceScope.cancel()
        releaseLocks()
        super.onDestroy()
    }

    private fun acquireLocks() {
        releaseLocks()
        runCatching {
            val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
            wakeLock = pm?.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Ag47:OtaDownloadWakeLock")?.apply {
                setReferenceCounted(false)
                acquire(10L * 60L * 1000L) // 10 min safety cap
            }
        }
        runCatching {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                WifiManager.WIFI_MODE_FULL_LOW_LATENCY
            } else {
                @Suppress("DEPRECATION")
                WifiManager.WIFI_MODE_FULL_HIGH_PERF
            }
            wifiLock = wm?.createWifiLock(mode, "Ag47:OtaDownloadWifiLock")?.apply {
                setReferenceCounted(false)
                acquire()
            }
        }
    }

    private fun releaseLocks() {
        runCatching { wakeLock?.let { if (it.isHeld) it.release() } }
        wakeLock = null
        runCatching { wifiLock?.let { if (it.isHeld) it.release() } }
        wifiLock = null
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Ag47 应用更新",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "保持应用更新在熄屏与后台稳定下载"
                setShowBadge(false)
            }
            nm.createNotificationChannel(channel)
        }
    }

    private fun startForegroundCompat(notification: Notification) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID_PROGRESS,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            )
        } else {
            startForeground(NOTIFICATION_ID_PROGRESS, notification)
        }
    }

    private fun stopForegroundCompat(removeNotification: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(if (removeNotification) STOP_FOREGROUND_REMOVE else STOP_FOREGROUND_DETACH)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(removeNotification)
        }
    }

    private fun maybeUpdateNotification(versionName: String, stageText: String, percent: Int, force: Boolean = false) {
        val now = System.currentTimeMillis()
        if (!force && now - lastNotificationUpdateMs < 600L) return
        lastNotificationUpdateMs = now
        runCatching {
            postUpdateNotification(NOTIFICATION_ID_PROGRESS, buildProgressNotification(versionName, stageText, percent))
        }
    }

    private fun postUpdateNotification(id: Int, notification: Notification) {
        // Only direct builds have an updater and declare the notification permission.
        // The required foreground service notification is handled separately.
        if (!BuildConfig.ENABLE_SELF_UPDATER) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (nm.areNotificationsEnabled()) nm.notify(id, notification)
    }

    private fun buildProgressNotification(versionName: String, stageText: String, percent: Int): Notification {
        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPi = PendingIntent.getActivity(
            this,
            101,
            openAppIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val pauseIntent = Intent(this, PlataOtaDownloadService::class.java).apply {
            action = ACTION_PAUSE
        }
        val pausePi = PendingIntent.getService(
            this,
            102,
            pauseIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val appLang = runCatching { RecipeRepository(applicationContext).loadAppLanguage() }.getOrDefault(AppLanguage.SYSTEM)
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher_plata)
            .setContentTitle(PlataL10n.trf("Ag47 v%s 更新下载中 · %d%%", appLang, versionName, percent.coerceIn(0, 100)))
            .setContentText(stageText)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setProgress(100, percent.coerceIn(0, 100), percent <= 0)
            .setContentIntent(contentPi)
            .addAction(0, PlataL10n.tr("暂停", appLang), pausePi)
            .build()
    }

    private fun showReadyToInstallNotification(release: UpdateReleaseInfo, apkFile: File) {
        runCatching {
            val uri = FileProvider.getUriForFile(applicationContext, "${applicationContext.packageName}.fileprovider", apkFile)
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            val pi = PendingIntent.getActivity(
                this,
                103,
                installIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val appLang = runCatching { RecipeRepository(applicationContext).loadAppLanguage() }.getOrDefault(AppLanguage.SYSTEM)
            val notification = NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(R.mipmap.ic_launcher_plata)
                .setContentTitle(PlataL10n.trf("Ag47 v%s 更新包已校验就绪", appLang, release.versionName))
                .setContentText(PlataL10n.tr("点此立即安装（SHA-256 与签名校验通过）", appLang))
                .setAutoCancel(true)
                .setPriority(NotificationCompat.PRIORITY_DEFAULT)
                .setContentIntent(pi)
                .build()
            postUpdateNotification(NOTIFICATION_ID_READY, notification)
        }
    }

    companion object {
        private val transferLock = kotlinx.coroutines.sync.Mutex()
        private const val CHANNEL_ID = "ag47_ota_download_channel"
        private const val NOTIFICATION_ID_PROGRESS = 4701
        private const val NOTIFICATION_ID_READY = 4702
        private const val ACTION_START = "com.plata.darkroom.action.OTA_START"
        private const val ACTION_PAUSE = "com.plata.darkroom.action.OTA_PAUSE"

        @Volatile
        private var pendingRelease: UpdateReleaseInfo? = null

        @Volatile
        private var pendingCurrentVersionCode: Int = 0

        private val _state = MutableStateFlow(OtaDownloadUiState())
        val state: StateFlow<OtaDownloadUiState> = _state.asStateFlow()

        fun startDownload(context: Context, release: UpdateReleaseInfo, currentVersionCode: Int) {
            if (!BuildConfig.ENABLE_SELF_UPDATER) return
            pendingRelease = release
            pendingCurrentVersionCode = currentVersionCode
            val intent = Intent(context.applicationContext, PlataOtaDownloadService::class.java).apply {
                action = ACTION_START
            }
            ContextCompat.startForegroundService(context.applicationContext, intent)
        }

        fun requestPause(context: Context) {
            if (!BuildConfig.ENABLE_SELF_UPDATER) return
            val intent = Intent(context.applicationContext, PlataOtaDownloadService::class.java).apply {
                action = ACTION_PAUSE
            }
            runCatching { context.applicationContext.startService(intent) }
        }
    }
}
