package com.plata.darkroom.data

import android.app.ActivityManager
import android.content.Context
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

data class DiagnosticEvent(
    val timestampIso: String,
    val category: String,
    val level: String,
    val message: String
)

data class FirstLaunchSnapshot(
    val firstInstalledAtIso: String,
    val firstAppVersion: String,
    val firstBuildNumber: String,
    val totalLaunchCount: Int,
    val deviceModel: String,
    val osVersion: String,
    val abiList: String,
    val totalRamMb: Long,
    val screenMetrics: String,
    val cameraHardwareSummary: String,
    val gpuSummary: String
)

data class LaunchSessionRecord(
    val sessionId: String,
    val startedAtIso: String,
    val appVersion: String,
    val buildNumber: String,
    val deviceModel: String,
    val osVersion: String,
    val gpuRenderer: String,
    val events: List<DiagnosticEvent>
) {
    val warningCount: Int get() = events.count { it.level == "WARN" }
    val errorCount: Int get() = events.count { it.level == "ERROR" || it.level == "FATAL" }
}

/**
 * Persists:
 * 1) Permanent First-Launch Hardware & Environment Snapshot (recorded on first ever install)
 * 2) Detailed event logs for the latest 10 app launch sessions
 * 3) Uncaught crash stacktraces (captured synchronously before process exit)
 * 4) Exports both full diagnostic report & focused error/crash report via FileProvider.
 */
class LaunchDiagnosticsLogger(
    private val storageDir: File,
    private val maxSessions: Int = 10,
    private val appVersion: String = "1.0.7",
    private val buildNumber: String = "8"
) {
    private val lock = Any()
    private var activeSession: LaunchSessionRecord? = null
    private val firstLaunchFile = File(storageDir, "first_launch_snapshot.meta")

    init {
        if (!storageDir.exists()) storageDir.mkdirs()
    }

    fun startNewLaunchSession(
        gpuRenderer: String = "OpenGL ES 3.0",
        context: Context? = null
    ): String = synchronized(lock) {
        activeSession?.let { return it.sessionId }
        val now = isoNow()
        val snapshot = recordOrIncrementFirstLaunch(now, gpuRenderer, context)
        val id = "${System.currentTimeMillis()}_${UUID.randomUUID().toString().take(6)}"
        val session = LaunchSessionRecord(
            sessionId = id,
            startedAtIso = now,
            appVersion = appVersion,
            buildNumber = buildNumber,
            deviceModel = snapshot.deviceModel,
            osVersion = snapshot.osVersion,
            gpuRenderer = gpuRenderer,
            events = listOf(
                DiagnosticEvent(
                    now,
                    "Lifecycle",
                    "INFO",
                    "PLATA Android v$appVersion (Build $buildNumber) launch #${snapshot.totalLaunchCount}"
                )
            )
        )
        activeSession = session
        writeSession(session)
        pruneOldSessions()
        id
    }

    fun installUncaughtCrashHandler() {
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            runCatching {
                val sw = StringWriter()
                throwable.printStackTrace(PrintWriter(sw))
                val compactTrace = sw.toString()
                    .lines()
                    .take(10)
                    .joinToString(" | ")
                log("Crash", "Uncaught exception on [${thread.name}]: $compactTrace", level = "FATAL")
            }
            previous?.uncaughtException(thread, throwable)
        }
    }

    fun updateGpuRenderer(rendererName: String, supportsFloat16Fbo: Boolean? = null) = synchronized(lock) {
        val fullGpu = when (supportsFloat16Fbo) {
            true -> "$rendererName (RGBA16F)"
            false -> "$rendererName (RGBA8 fallback)"
            null -> rendererName
        }
        val current = activeSession ?: return
        val updated = current.copy(gpuRenderer = fullGpu)
        activeSession = updated
        writeSession(updated)

        val snap = loadFirstLaunchSnapshot()
        if (snap != null && (snap.gpuSummary == "OpenGL ES 3.0" || snap.gpuSummary.isBlank())) {
            saveFirstLaunchSnapshot(snap.copy(gpuSummary = fullGpu))
        }
    }

    fun log(category: String, message: String, level: String = "INFO") = synchronized(lock) {
        val current = activeSession ?: run {
            startNewLaunchSession()
            activeSession ?: return
        }
        val ev = DiagnosticEvent(isoNow(), category, level, message)
        val updated = current.copy(events = (current.events + ev).takeLast(140))
        activeSession = updated
        writeSession(updated)
    }

    fun loadFirstLaunchSnapshot(): FirstLaunchSnapshot? = synchronized(lock) {
        if (!firstLaunchFile.exists()) return null
        runCatching {
            val map = firstLaunchFile.readLines(Charsets.UTF_8)
                .mapNotNull { line ->
                    val idx = line.indexOf('=')
                    if (idx <= 0) null else line.substring(0, idx) to unesc(line.substring(idx + 1))
                }.toMap()
            FirstLaunchSnapshot(
                firstInstalledAtIso = map["firstInstalledAtIso"] ?: "",
                firstAppVersion = map["firstAppVersion"] ?: appVersion,
                firstBuildNumber = map["firstBuildNumber"] ?: buildNumber,
                totalLaunchCount = map["totalLaunchCount"]?.toIntOrNull() ?: 1,
                deviceModel = map["deviceModel"] ?: safeDeviceModel(),
                osVersion = map["osVersion"] ?: safeOsVersion(),
                abiList = map["abiList"] ?: safeAbis(),
                totalRamMb = map["totalRamMb"]?.toLongOrNull() ?: 0L,
                screenMetrics = map["screenMetrics"] ?: "unknown",
                cameraHardwareSummary = map["cameraHardwareSummary"] ?: "unknown",
                gpuSummary = map["gpuSummary"] ?: "OpenGL ES 3.0"
            )
        }.getOrNull()
    }

    fun recentSessions(): List<LaunchSessionRecord> = synchronized(lock) {
        val files = storageDir.listFiles { f -> f.extension.equals("log", ignoreCase = true) }
            ?.sortedByDescending { it.name } ?: return emptyList()
        files.take(maxSessions).mapNotNull { readSession(it) }
    }

    fun exportLastTenLaunchesText(): String {
        val sessions = recentSessions()
        val first = loadFirstLaunchSnapshot()
        val sb = StringBuilder()
        sb.appendLine("============================================================")
        sb.appendLine("PLATA — DIAGNOSTIC LAUNCH REPORT (LAST 10 LAUNCHES)")
        sb.appendLine("Generated At      : ${isoNow()}")
        sb.appendLine("App Version       : v$appVersion (Build $buildNumber)")
        sb.appendLine("Sessions Included : ${sessions.size} / $maxSessions")
        sb.appendLine("============================================================")
        sb.appendLine()
        appendFirstLaunchBlock(sb, first)

        val totalWarnings = sessions.sumOf { it.warningCount }
        val totalErrors = sessions.sumOf { it.errorCount }
        sb.appendLine("ERROR & WARNING SUMMARY: Errors/Fatal=$totalErrors, Warnings=$totalWarnings")
        sb.appendLine()

        sessions.forEachIndexed { idx, s ->
            sb.appendLine("------------------------------------------------------------")
            sb.appendLine("Launch #${idx + 1} | ${s.startedAtIso} | v${s.appVersion} (${s.buildNumber})")
            sb.appendLine("Device: ${s.deviceModel} | ${s.osVersion} | GPU: ${s.gpuRenderer}")
            sb.appendLine("Warnings: ${s.warningCount}, Errors/Fatal: ${s.errorCount}")
            s.events.forEach { ev ->
                sb.appendLine("  [${ev.timestampIso}] [${ev.level}] [${ev.category}] ${ev.message}")
            }
            sb.appendLine()
        }
        return sb.toString()
    }

    fun exportErrorReportText(): String {
        val sessions = recentSessions()
        val first = loadFirstLaunchSnapshot()
        val sb = StringBuilder()
        sb.appendLine("============================================================")
        sb.appendLine("PLATA — ERROR & CRASH REPORT")
        sb.appendLine("Generated At      : ${isoNow()}")
        sb.appendLine("App Version       : v$appVersion (Build $buildNumber)")
        sb.appendLine("============================================================")
        sb.appendLine()
        appendFirstLaunchBlock(sb, first)

        var issueCount = 0
        sessions.forEachIndexed { idx, s ->
            val issues = s.events.filter { it.level == "WARN" || it.level == "ERROR" || it.level == "FATAL" }
            if (issues.isNotEmpty()) {
                sb.appendLine("Launch #${idx + 1} (${s.startedAtIso} | v${s.appVersion} b${s.buildNumber} | GPU: ${s.gpuRenderer}):")
                issues.forEach { ev ->
                    issueCount++
                    sb.appendLine("  [${ev.timestampIso}] [${ev.level}] [${ev.category}] ${ev.message}")
                }
                sb.appendLine()
            }
        }
        if (issueCount == 0) {
            sb.appendLine("No warnings, errors, or crashes recorded across the latest ${sessions.size} launches.")
        }
        return sb.toString()
    }

    fun exportReportUri(context: Context, errorsOnly: Boolean = false): Uri {
        val dir = File(context.cacheDir, "prints").apply { if (!exists()) mkdirs() }
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val prefix = if (errorsOnly) "PLATA_ErrorReport_" else "PLATA_Diagnostics_Last10Launches_"
        val outFile = File(dir, "$prefix$stamp.txt")
        val content = if (errorsOnly) exportErrorReportText() else exportLastTenLaunchesText()
        outFile.writeText(content, Charsets.UTF_8)
        return FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", outFile)
    }

    private fun appendFirstLaunchBlock(sb: StringBuilder, first: FirstLaunchSnapshot?) {
        if (first == null) return
        sb.appendLine("[FIRST LAUNCH & HARDWARE SNAPSHOT]")
        sb.appendLine("  First Installed At : ${first.firstInstalledAtIso}")
        sb.appendLine("  First Version      : v${first.firstAppVersion} (Build ${first.firstBuildNumber})")
        sb.appendLine("  Total Launches     : ${first.totalLaunchCount}")
        sb.appendLine("  Device             : ${first.deviceModel} (ABI: ${first.abiList})")
        sb.appendLine("  System             : ${first.osVersion}")
        sb.appendLine("  Memory / Display   : ${first.totalRamMb} MB RAM | ${first.screenMetrics}")
        sb.appendLine("  Camera2 Hardware   : ${first.cameraHardwareSummary}")
        sb.appendLine("  OpenGL GPU         : ${first.gpuSummary}")
        sb.appendLine()
    }

    private fun recordOrIncrementFirstLaunch(
        nowIso: String,
        gpuRenderer: String,
        context: Context?
    ): FirstLaunchSnapshot {
        val existing = loadFirstLaunchSnapshot()
        if (existing != null) {
            val updated = existing.copy(totalLaunchCount = existing.totalLaunchCount + 1)
            saveFirstLaunchSnapshot(updated)
            return updated
        }
        val created = FirstLaunchSnapshot(
            firstInstalledAtIso = nowIso,
            firstAppVersion = appVersion,
            firstBuildNumber = buildNumber,
            totalLaunchCount = 1,
            deviceModel = safeDeviceModel(),
            osVersion = safeOsVersion(),
            abiList = safeAbis(),
            totalRamMb = probeRamMb(context),
            screenMetrics = probeScreenMetrics(context),
            cameraHardwareSummary = probeCamera2Summary(context),
            gpuSummary = gpuRenderer
        )
        saveFirstLaunchSnapshot(created)
        return created
    }

    private fun saveFirstLaunchSnapshot(snap: FirstLaunchSnapshot) {
        runCatching {
            val lines = listOf(
                "firstInstalledAtIso=${esc(snap.firstInstalledAtIso)}",
                "firstAppVersion=${esc(snap.firstAppVersion)}",
                "firstBuildNumber=${esc(snap.firstBuildNumber)}",
                "totalLaunchCount=${snap.totalLaunchCount}",
                "deviceModel=${esc(snap.deviceModel)}",
                "osVersion=${esc(snap.osVersion)}",
                "abiList=${esc(snap.abiList)}",
                "totalRamMb=${snap.totalRamMb}",
                "screenMetrics=${esc(snap.screenMetrics)}",
                "cameraHardwareSummary=${esc(snap.cameraHardwareSummary)}",
                "gpuSummary=${esc(snap.gpuSummary)}"
            )
            firstLaunchFile.writeText(lines.joinToString("\n"), Charsets.UTF_8)
        }
    }

    private fun probeRamMb(context: Context?): Long = runCatching {
        val am = context?.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return 0L
        val info = ActivityManager.MemoryInfo()
        am.getMemoryInfo(info)
        info.totalMem / (1024L * 1024L)
    }.getOrDefault(0L)

    private fun probeScreenMetrics(context: Context?): String = runCatching {
        val dm = context?.resources?.displayMetrics ?: return "unknown"
        "${dm.widthPixels}x${dm.heightPixels} @ ${dm.densityDpi}dpi"
    }.getOrDefault("unknown")

    private fun probeCamera2Summary(context: Context?): String = runCatching {
        val mgr = context?.getSystemService(Context.CAMERA_SERVICE) as? CameraManager ?: return "unavailable"
        val ids = mgr.cameraIdList
        val backId = ids.firstOrNull { id ->
            mgr.getCameraCharacteristics(id).get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
        } ?: ids.firstOrNull() ?: return "no-camera"
        val ch = mgr.getCameraCharacteristics(backId)
        val hwLevel = when (ch.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)) {
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_3 -> "LEVEL_3"
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_FULL -> "FULL"
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LIMITED -> "LIMITED"
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LEGACY -> "LEGACY"
            CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_EXTERNAL -> "EXTERNAL"
            else -> "UNKNOWN"
        }
        val flash = ch.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
        val orient = ch.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: -1
        "Back#$backId level=$hwLevel flash=$flash orient=${orient}deg (total=${ids.size})"
    }.getOrDefault("unavailable")

    private fun safeDeviceModel(): String =
        runCatching { "${Build.MANUFACTURER ?: "Android"} ${Build.MODEL ?: "Device"}".trim() }
            .getOrDefault("Android Device")

    private fun safeOsVersion(): String =
        runCatching { "Android ${Build.VERSION.RELEASE ?: "?"} (API ${Build.VERSION.SDK_INT})" }
            .getOrDefault("Android")

    private fun safeAbis(): String =
        runCatching { Build.SUPPORTED_ABIS?.joinToString(",") ?: "arm64-v8a" }
            .getOrDefault("arm64-v8a")

    private fun writeSession(session: LaunchSessionRecord) {
        runCatching {
            val sb = StringBuilder()
            sb.appendLine("SESSION|${esc(session.sessionId)}|${esc(session.startedAtIso)}|${esc(session.appVersion)}|${esc(session.buildNumber)}|${esc(session.deviceModel)}|${esc(session.osVersion)}|${esc(session.gpuRenderer)}")
            session.events.forEach { ev ->
                sb.appendLine("EVENT|${esc(ev.timestampIso)}|${esc(ev.category)}|${esc(ev.level)}|${esc(ev.message)}")
            }
            File(storageDir, "${session.sessionId}.log").writeText(sb.toString(), Charsets.UTF_8)
        }
    }

    private fun readSession(file: File): LaunchSessionRecord? = runCatching {
        val lines = file.readLines(Charsets.UTF_8)
        val header = lines.firstOrNull { it.startsWith("SESSION|") }?.split("|") ?: return null
        if (header.size < 8) return null
        val events = lines.drop(1).mapNotNull { line ->
            if (!line.startsWith("EVENT|")) return@mapNotNull null
            val parts = line.split("|", limit = 5)
            if (parts.size < 5) return@mapNotNull null
            DiagnosticEvent(unesc(parts[1]), unesc(parts[2]), unesc(parts[3]), unesc(parts[4]))
        }
        LaunchSessionRecord(
            sessionId = unesc(header[1]),
            startedAtIso = unesc(header[2]),
            appVersion = unesc(header[3]),
            buildNumber = unesc(header[4]),
            deviceModel = unesc(header[5]),
            osVersion = unesc(header[6]),
            gpuRenderer = unesc(header[7]),
            events = events
        )
    }.getOrNull()

    private fun esc(s: String): String = s.replace("\\", "\\\\").replace("|", "\\p").replace("\n", "\\n")
    private fun unesc(s: String): String = s.replace("\\n", "\n").replace("\\p", "|").replace("\\\\", "\\")

    private fun pruneOldSessions() {
        val files = storageDir.listFiles { f -> f.extension.equals("log", ignoreCase = true) }
            ?.sortedByDescending { it.name } ?: return
        files.drop(maxSessions).forEach { runCatching { it.delete() } }
    }

    private fun isoNow(): String =
        SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).format(Date())

    companion object {
        fun default(context: Context): LaunchDiagnosticsLogger =
            LaunchDiagnosticsLogger(File(context.filesDir, "launch-sessions"))
    }
}
