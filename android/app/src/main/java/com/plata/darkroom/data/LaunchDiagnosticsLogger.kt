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

data class CloudCameraTelemetry(
    val previewSize: String,
    val captureSize: String,
    val rawSupported: Boolean,
    val rawConfigured: Boolean,
    val logicalMultiCam: Boolean,
    val physicalLensCount: Int,
    val focalStops: List<String>,
    val hardwareTier: String
)

data class CloudExportTelemetry(
    val route: String,
    val preset: String,
    val sourceSize: String,
    val outputSize: String,
    val jpegQuality: Int,
    val aspect: String,
    val matStyle: String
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
    private val telemetrySnapshotFile = File(storageDir, "telemetry_snapshot.meta")
    private var cachedCameraTelemetry: CloudCameraTelemetry? = null
    private var cachedExportTelemetry: CloudExportTelemetry? = null

    init {
        if (!storageDir.exists()) storageDir.mkdirs()
        loadTelemetrySnapshot()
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
                    "Ag47 Android v$appVersion (Build $buildNumber) launch #${snapshot.totalLaunchCount}"
                )
            )
        )
        activeSession = session
        writeSession(session)
        pruneOldSessions()
        if (context != null && snapshot.cameraHardwareSummary == CAMERA_PROBE_PENDING) {
            val app = context.applicationContext
            // Binder may stall on the first CameraManager call. Never probe while
            // holding the session lock or keep the launching Activity alive.
            kotlin.concurrent.thread(name = "PlataCameraInfo", isDaemon = true) {
                val summary = probeCamera2Summary(app)
                synchronized(lock) {
                    val current = loadFirstLaunchSnapshot()
                    if (current?.firstInstalledAtIso == snapshot.firstInstalledAtIso &&
                        current.cameraHardwareSummary == CAMERA_PROBE_PENDING
                    ) {
                        // Merge into the latest record so GPU updates and launch counts survive.
                        saveFirstLaunchSnapshot(current.copy(cameraHardwareSummary = summary))
                    }
                }
            }
        }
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
        sb.appendLine("Ag47 — DIAGNOSTIC LAUNCH REPORT (LAST 10 LAUNCHES)")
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
            sb.appendLine("Launch #${idx + 1} | ${s.startedAtIso.take(13)}:00Z | v${s.appVersion} (${s.buildNumber})")
            sb.appendLine("Device: ${s.deviceModel} | ${s.osVersion} | GPU: ${s.gpuRenderer}")
            sb.appendLine("Warnings: ${s.warningCount}, Errors/Fatal: ${s.errorCount}")
            s.events.forEach { ev ->
                sb.appendLine("  [${ev.level}] [${ev.category}] ${scrubDiagnosticText(ev.message)}")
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
        sb.appendLine("Ag47 — ERROR & CRASH REPORT")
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
                    sb.appendLine("  [${ev.level}] [${ev.category}] ${scrubDiagnosticText(ev.message)}")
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
        val prefix = if (errorsOnly) "Ag47_ErrorReport_" else "Ag47_Diagnostics_Last10Launches_"
        val outFile = File(dir, "$prefix$stamp.txt")
        val content = if (errorsOnly) exportErrorReportText() else exportLastTenLaunchesText()
        outFile.writeText(content, Charsets.UTF_8)
        return FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", outFile)
    }

    private fun scrubDiagnosticText(raw: String): String {
        return raw
            .replace(Regex("[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"), "<redacted>")
            .replace(Regex("/storage/emulated/[^\\s,);]+"), "<redacted>")
            .replace(Regex("/data/user/[^\\s,);]+"), "<redacted>")
            .replace(Regex("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}"), "<redacted>")
    }

    private fun buildRedactedCloudReportText(sessions: List<LaunchSessionRecord>): String {
        val sb = StringBuilder()
        sb.appendLine("============================================================")
        sb.appendLine("Ag47 — DIAGNOSTIC LAUNCH REPORT (LAST 10 LAUNCHES)")
        sb.appendLine("Generated (UTC)   : ${isoNow().take(13)}:00Z")
        sb.appendLine("App Version       : v$appVersion (Build $buildNumber)")
        sb.appendLine("Sessions Included : ${sessions.size} / $maxSessions")
        sb.appendLine("============================================================")
        sb.appendLine()
        val totalWarnings = sessions.sumOf { it.warningCount }
        val totalErrors = sessions.sumOf { it.errorCount }
        sb.appendLine("ERROR & WARNING SUMMARY: Errors/Fatal=$totalErrors, Warnings=$totalWarnings")
        sb.appendLine()
        sessions.forEachIndexed { idx, s ->
            sb.appendLine("------------------------------------------------------------")
            sb.appendLine("Launch #${idx + 1} | ${s.startedAtIso.take(13)}:00Z | v${s.appVersion} (${s.buildNumber})")
            sb.appendLine("Device: ${s.deviceModel} | ${s.osVersion} | GPU: ${s.gpuRenderer}")
            sb.appendLine("Warnings: ${s.warningCount}, Errors/Fatal: ${s.errorCount}")
            s.events.forEach { ev ->
                sb.appendLine("  [${ev.level}] [${ev.category}] ${scrubDiagnosticText(ev.message)}")
            }
            sb.appendLine()
        }
        return sb.toString()
    }

    fun recordCameraTelemetry(
        previewWidth: Int,
        previewHeight: Int,
        captureWidth: Int,
        captureHeight: Int,
        rawSupported: Boolean,
        rawConfigured: Boolean,
        logicalMultiCam: Boolean,
        physicalLensCount: Int,
        focalStops: List<String>,
        hardwareTier: String
    ) = synchronized(lock) {
        val safeStops = focalStops
            .map { it.trim() }
            .filter { Regex("^\\d{1,3}(?:\\.\\d)?(?:x|mm)$").matches(it) }
            .distinct()
            .take(12)
        cachedCameraTelemetry = CloudCameraTelemetry(
            previewSize = "${previewWidth.coerceAtLeast(0)}x${previewHeight.coerceAtLeast(0)}",
            captureSize = "${captureWidth.coerceAtLeast(0)}x${captureHeight.coerceAtLeast(0)}",
            rawSupported = rawSupported,
            rawConfigured = rawConfigured,
            logicalMultiCam = logicalMultiCam,
            physicalLensCount = physicalLensCount.coerceIn(0, 16),
            focalStops = safeStops,
            hardwareTier = hardwareTier.trim().uppercase(Locale.US).ifBlank { "UNKNOWN" }
        )
        saveTelemetrySnapshot()
    }

    fun recordExportTelemetry(
        route: String,
        preset: String,
        sourceWidth: Int,
        sourceHeight: Int,
        outputWidth: Int,
        outputHeight: Int,
        jpegQuality: Int,
        aspect: String,
        matStyle: String
    ) = synchronized(lock) {
        cachedExportTelemetry = CloudExportTelemetry(
            route = route.trim().uppercase(Locale.US).ifBlank { "UNKNOWN" },
            preset = preset.trim().uppercase(Locale.US).ifBlank { "UNKNOWN" },
            sourceSize = "${sourceWidth.coerceAtLeast(0)}x${sourceHeight.coerceAtLeast(0)}",
            outputSize = "${outputWidth.coerceAtLeast(0)}x${outputHeight.coerceAtLeast(0)}",
            jpegQuality = jpegQuality.coerceIn(1, 100),
            aspect = aspect.trim().uppercase(Locale.US).ifBlank { "UNKNOWN" },
            matStyle = matStyle.trim().uppercase(Locale.US).ifBlank { "UNKNOWN" }
        )
        saveTelemetrySnapshot()
    }

    private fun saveTelemetrySnapshot() {
        runCatching {
            val sb = StringBuilder()
            cachedCameraTelemetry?.let { c ->
                sb.appendLine("cam.previewSize=${esc(c.previewSize)}")
                sb.appendLine("cam.captureSize=${esc(c.captureSize)}")
                sb.appendLine("cam.rawSupported=${c.rawSupported}")
                sb.appendLine("cam.rawConfigured=${c.rawConfigured}")
                sb.appendLine("cam.logicalMultiCam=${c.logicalMultiCam}")
                sb.appendLine("cam.physicalLensCount=${c.physicalLensCount}")
                sb.appendLine("cam.focalStops=${esc(c.focalStops.joinToString(","))}")
                sb.appendLine("cam.hardwareTier=${esc(c.hardwareTier)}")
            }
            cachedExportTelemetry?.let { e ->
                sb.appendLine("exp.route=${esc(e.route)}")
                sb.appendLine("exp.preset=${esc(e.preset)}")
                sb.appendLine("exp.sourceSize=${esc(e.sourceSize)}")
                sb.appendLine("exp.outputSize=${esc(e.outputSize)}")
                sb.appendLine("exp.jpegQuality=${e.jpegQuality}")
                sb.appendLine("exp.aspect=${esc(e.aspect)}")
                sb.appendLine("exp.matStyle=${esc(e.matStyle)}")
            }
            telemetrySnapshotFile.writeText(sb.toString(), Charsets.UTF_8)
        }
    }

    private fun loadTelemetrySnapshot() {
        if (!telemetrySnapshotFile.isFile) return
        runCatching {
            val map = telemetrySnapshotFile.readLines(Charsets.UTF_8)
                .mapNotNull { line ->
                    val idx = line.indexOf('=')
                    if (idx <= 0) null else line.substring(0, idx) to unesc(line.substring(idx + 1))
                }.toMap()
            val camCapture = map["cam.captureSize"]
            if (!camCapture.isNullOrBlank()) {
                cachedCameraTelemetry = CloudCameraTelemetry(
                    previewSize = map["cam.previewSize"] ?: "0x0",
                    captureSize = camCapture,
                    rawSupported = map["cam.rawSupported"] == "true",
                    rawConfigured = map["cam.rawConfigured"] == "true",
                    logicalMultiCam = map["cam.logicalMultiCam"] == "true",
                    physicalLensCount = map["cam.physicalLensCount"]?.toIntOrNull() ?: 0,
                    focalStops = map["cam.focalStops"]?.split(",")?.map { it.trim() }?.filter { it.isNotEmpty() }.orEmpty(),
                    hardwareTier = map["cam.hardwareTier"] ?: "UNKNOWN"
                )
            }
            val expOut = map["exp.outputSize"]
            if (!expOut.isNullOrBlank()) {
                cachedExportTelemetry = CloudExportTelemetry(
                    route = map["exp.route"] ?: "UNKNOWN",
                    preset = map["exp.preset"] ?: "UNKNOWN",
                    sourceSize = map["exp.sourceSize"] ?: "0x0",
                    outputSize = expOut,
                    jpegQuality = map["exp.jpegQuality"]?.toIntOrNull() ?: 95,
                    aspect = map["exp.aspect"] ?: "UNKNOWN",
                    matStyle = map["exp.matStyle"] ?: "UNKNOWN"
                )
            }
        }
    }

    /** Builds the strictly structured JSON payload (ag47.diag.v4: ZERO free-form logs, ZERO user notes, ZERO IDs). */
    fun buildCloudPayloadJson(triggerKind: String = "manual"): String {
        val sessions = recentSessions()
        val (camSnap, expSnap) = synchronized(lock) { cachedCameraTelemetry to cachedExportTelemetry }
        val totalWarnings = sessions.sumOf { it.warningCount }
        val totalErrors = sessions.sumOf { it.errorCount }
        val normalizedTrigger = if (triggerKind == "auto_prev_session") "auto_prev_session" else "manual"
        val latest = sessions.firstOrNull()
        val deviceModel = (latest?.deviceModel ?: safeDeviceModel()).take(48)
        val releaseMajor = runCatching { Build.VERSION.RELEASE }
            .getOrNull()
            ?.substringBefore('.')
            ?.filter { it.isDigit() }
            ?.takeIf { it.isNotBlank() }
            ?: Build.VERSION.SDK_INT.toString()
        val osMajor = "Android $releaseMajor"
        val gpuName = (latest?.gpuRenderer ?: "OpenGL ES 3.0").take(64)

        val buckets = LinkedHashMap<Pair<String, String>, Int>()
        for (s in sessions) {
            for (ev in s.events) {
                val safeCat = canonicalCloudCategory(ev.category)
                val safeLvl = when (ev.level.uppercase(Locale.US)) {
                    "WARN" -> "WARN"
                    "ERROR", "FATAL" -> "ERROR"
                    else -> "INFO"
                }
                val key = safeCat to safeLvl
                buckets[key] = (buckets[key] ?: 0) + 1
            }
        }
        val structuredList = buckets.entries
            .sortedWith(compareBy({ it.key.first }, { it.key.second }))
            .take(64)

        return buildString(1024) {
            append('{')
            append("\"platform\":\"Android\",")
            append("\"appVersion\":\"").append(jsonEsc(appVersion)).append("\",")
            append("\"buildNumber\":\"").append(jsonEsc(buildNumber)).append("\",")
            append("\"deviceModel\":\"").append(jsonEsc(deviceModel)).append("\",")
            append("\"osVersion\":\"").append(jsonEsc(osMajor)).append("\",")
            append("\"gpuName\":\"").append(jsonEsc(gpuName)).append("\",")
            append("\"triggerKind\":\"").append(normalizedTrigger).append("\",")
            append("\"launchCount\":").append(sessions.size).append(',')
            append("\"warningsCount\":").append(totalWarnings).append(',')
            append("\"errorsCount\":").append(totalErrors).append(',')
            append("\"structuredEvents\":[")
            structuredList.forEachIndexed { idx, (k, count) ->
                if (idx > 0) append(',')
                append("{\"category\":\"").append(jsonEsc(k.first))
                    .append("\",\"level\":\"").append(jsonEsc(k.second))
                    .append("\",\"count\":").append(count).append('}')
            }
            append(']')
            if (camSnap != null) {
                append(",\"cameraTelemetry\":{")
                append("\"previewSize\":\"").append(jsonEsc(camSnap.previewSize)).append("\",")
                append("\"captureSize\":\"").append(jsonEsc(camSnap.captureSize)).append("\",")
                append("\"rawSupported\":").append(camSnap.rawSupported).append(',')
                append("\"rawConfigured\":").append(camSnap.rawConfigured).append(',')
                append("\"logicalMultiCam\":").append(camSnap.logicalMultiCam).append(',')
                append("\"physicalLensCount\":").append(camSnap.physicalLensCount).append(',')
                append("\"focalStops\":[")
                camSnap.focalStops.forEachIndexed { idx, stop ->
                    if (idx > 0) append(',')
                    append('"').append(jsonEsc(stop)).append('"')
                }
                append("],\"hardwareTier\":\"").append(jsonEsc(camSnap.hardwareTier)).append("\"}")
            }
            if (expSnap != null) {
                append(",\"exportTelemetry\":{")
                append("\"route\":\"").append(jsonEsc(expSnap.route)).append("\",")
                append("\"preset\":\"").append(jsonEsc(expSnap.preset)).append("\",")
                append("\"sourceSize\":\"").append(jsonEsc(expSnap.sourceSize)).append("\",")
                append("\"outputSize\":\"").append(jsonEsc(expSnap.outputSize)).append("\",")
                append("\"jpegQuality\":").append(expSnap.jpegQuality).append(',')
                append("\"aspect\":\"").append(jsonEsc(expSnap.aspect)).append("\",")
                append("\"matStyle\":\"").append(jsonEsc(expSnap.matStyle)).append("\"}")
            }
            append(",\"recentSessions\":[")
            sessions.take(maxSessions).forEachIndexed { idx, s ->
                if (idx > 0) append(',')
                val codes = s.events
                    .filter { it.level == "WARN" || it.level == "ERROR" || it.level == "FATAL" }
                    .map { canonicalErrorCode(it.category, it.level, it.message) }
                    .distinct()
                    .take(8)
                append("{\"appVersion\":\"").append(jsonEsc(s.appVersion))
                    .append("\",\"buildNumber\":\"").append(jsonEsc(s.buildNumber))
                    .append("\",\"warnings\":").append(s.warningCount)
                    .append(",\"errors\":").append(s.errorCount)
                    .append(",\"events\":").append(s.events.size)
                    .append(",\"errorCodes\":[")
                codes.forEachIndexed { cIdx, code ->
                    if (cIdx > 0) append(',')
                    append('"').append(code).append('"')
                }
                append("]}")
            }
            append("]}")
        }
    }

    /**
     * Uploads strictly structured anonymous diagnostic counts to Ag47's Cloudflare collector.
     * Must be invoked on a background IO dispatcher. Returns the short server-assigned report ID.
     */
    fun uploadLastTenLaunchesReport(
        triggerKind: String = "manual"
    ): Result<String> = runCatching {
        val normalizedTrigger = if (triggerKind == "auto_prev_session") "auto_prev_session" else "manual"
        val jsonBody = buildCloudPayloadJson(normalizedTrigger)
        val conn = (java.net.URL(CLOUD_INGEST_URL).openConnection() as java.net.HttpURLConnection).apply {
            requestMethod = "POST"
            connectTimeout = 10_000
            readTimeout = 12_000
            useCaches = false
            doOutput = true
            setRequestProperty("Content-Type", "application/json; charset=utf-8")
            setRequestProperty("Accept", "application/json")
        }
        try {
            conn.outputStream.use { out ->
                out.write(jsonBody.toByteArray(Charsets.UTF_8))
                out.flush()
            }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val respText = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() }.orEmpty()
            if (code !in 200..299) {
                error("HTTP $code")
            }
            val match = Regex("\"reportId\"\\s*:\\s*\"([^\"]+)\"").find(respText)
            val reportId = match?.groupValues?.getOrNull(1)?.takeIf { it.isNotBlank() }
                ?: error("Missing reportId")
            log("Diagnostics", "Uploaded anonymous report #$reportId (trigger=$normalizedTrigger)")
            reportId
        } finally {
            conn.disconnect()
        }
    }

    /**
     * If the user explicitly opted in (`enabled == true`), silently uploads the last 10 sessions
     * once if the previous completed launch session recorded any warnings, errors, or crashes.
     */
    fun autoUploadPreviousSessionIfNeeded(context: Context, enabled: Boolean) {
        if (!enabled) return
        val currentId = synchronized(lock) { activeSession?.sessionId }
        val previous = recentSessions().firstOrNull { it.sessionId != currentId } ?: return
        if (previous.warningCount <= 0 && previous.errorCount <= 0) return

        val prefs = context.getSharedPreferences(AUTO_UPLOAD_PREFS_NAME, Context.MODE_PRIVATE)
        if (prefs.getString(KEY_LAST_AUTO_UPLOADED_SESSION, null) == previous.sessionId) return

        uploadLastTenLaunchesReport(triggerKind = "auto_prev_session").onSuccess {
            prefs.edit().putString(KEY_LAST_AUTO_UPLOADED_SESSION, previous.sessionId).apply()
        }
    }

    private fun jsonEsc(s: String): String {
        val sb = StringBuilder(s.length + 16)
        for (ch in s) {
            when (ch) {
                '\\' -> sb.append("\\\\")
                '"' -> sb.append("\\\"")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                else -> if (ch.code < 0x20) {
                    sb.append(String.format(Locale.US, "\\u%04x", ch.code))
                } else {
                    sb.append(ch)
                }
            }
        }
        return sb.toString()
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
            cameraHardwareSummary = if (context == null) "unavailable" else CAMERA_PROBE_PENDING,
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
        private const val CAMERA_PROBE_PENDING = "pending"
        const val CLOUD_INGEST_URL = "https://plata-diag.foxlaoy.com/v1/report"
        private const val AUTO_UPLOAD_PREFS_NAME = "plata_darkroom_prefs"
        private const val KEY_LAST_AUTO_UPLOADED_SESSION = "last_auto_uploaded_session_id_v1"

        private val ALLOWED_CLOUD_CATEGORIES = setOf(
            "Camera", "Darkroom", "PrintRoom", "Export", "Storage", "Updater",
            "Audio", "Permissions", "Lifecycle", "Optical", "SuperSnap", "Other"
        )

        fun canonicalErrorCode(category: String, level: String, message: String): String {
            val cat = canonicalCloudCategory(category)
            val lower = message.lowercase(Locale.US)
            return when {
                level.equals("FATAL", ignoreCase = true) || cat == "Crash" -> "CRASH_FATAL"
                lower.contains("oom") || lower.contains("fallback") && lower.contains("downscale") -> "EXPORT_OOM_FALLBACK"
                lower.contains("raw") && (lower.contains("fallback") || lower.contains("护稳")) -> "RAW_FALLBACK"
                lower.contains("glreadpixels") || lower.contains("egl") || lower.contains("shader") -> "GL_PIPELINE_ERROR"
                lower.contains("recipe card") -> "RECIPE_CARD_FAIL"
                lower.contains("gallery save skipped") -> "SHARE_GALLERY_SKIP"
                lower.contains("print failed") || lower.contains("print export failed") -> "PRINT_RENDER_FAIL"
                lower.contains("negative") && lower.contains("fail") -> "NEGATIVE_SAVE_FAIL"
                cat == "Camera" && level.equals("ERROR", ignoreCase = true) -> "CAMERA_ERROR"
                cat == "Camera" -> "CAMERA_WARN"
                cat == "Export" || cat == "PrintRoom" -> if (level.equals("ERROR", ignoreCase = true)) "EXPORT_ERROR" else "EXPORT_WARN"
                cat == "Storage" -> if (level.equals("ERROR", ignoreCase = true)) "STORAGE_ERROR" else "STORAGE_WARN"
                cat == "Updater" -> if (level.equals("ERROR", ignoreCase = true)) "UPDATER_ERROR" else "UPDATER_WARN"
                level.equals("ERROR", ignoreCase = true) -> "GENERIC_ERROR"
                else -> "GENERIC_WARN"
            }
        }

        fun canonicalCloudCategory(raw: String): String {
            val trimmed = raw.trim()
            if (trimmed in ALLOWED_CLOUD_CATEGORIES) return trimmed
            return when (trimmed.lowercase(Locale.US)) {
                "negativevault", "storage" -> "Storage"
                "recipe", "darkroom" -> "Darkroom"
                "printroom" -> "PrintRoom"
                "camera", "camera2" -> "Camera"
                "export" -> "Export"
                "updater", "ota" -> "Updater"
                "audio", "haptics" -> "Audio"
                "permissions" -> "Permissions"
                "optical", "metal", "gl" -> "Optical"
                "supersnap" -> "SuperSnap"
                "lifecycle", "app", "system", "diagnostics", "crash", "navigation", "settings", "ui" -> "Lifecycle"
                else -> "Other"
            }
        }

        fun default(
            context: Context,
            appVersion: String = "1.9.4",
            buildNumber: String = "23"
        ): LaunchDiagnosticsLogger {
            val resolvedVersion = runCatching {
                context.packageManager.getPackageInfo(context.packageName, 0).versionName
            }.getOrNull()?.takeIf { it.isNotBlank() } ?: appVersion
            val resolvedBuild = runCatching {
                val info = context.packageManager.getPackageInfo(context.packageName, 0)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    info.longVersionCode.toString()
                } else {
                    @Suppress("DEPRECATION")
                    info.versionCode.toString()
                }
            }.getOrNull()?.takeIf { it.isNotBlank() } ?: buildNumber
            return LaunchDiagnosticsLogger(
                storageDir = File(context.filesDir, "launch-sessions"),
                appVersion = resolvedVersion,
                buildNumber = resolvedBuild
            )
        }
    }
}
