package com.plata.darkroom.updater

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

data class DeltaPatchInfo(
    val fromVersionCode: Int,
    val fromSha256: String,
    val patchUrl: String,
    val patchSha256: String,
    val patchSizeBytes: Long
)

data class UpdateReleaseInfo(
    val versionCode: Int,
    val versionName: String,
    val releasedAt: String,
    val apkUrl: String,
    val sha256: String,
    val notes: String,
    val sizeBytes: Long = 0L,
    val deltas: List<DeltaPatchInfo> = emptyList()
) {
    fun deltaFor(currentVersionCode: Int): DeltaPatchInfo? =
        deltas.firstOrNull { it.fromVersionCode == currentVersionCode && it.patchUrl.isNotBlank() && it.patchSizeBytes > 0L }
}

data class UpdateDownloadOutcome(
    val apkFile: File,
    val usedDelta: Boolean,
    val downloadedBytes: Long,
    val fullApkBytes: Long
)

sealed class UpdateCheckResult {
    data class UpdateAvailable(val release: UpdateReleaseInfo) : UpdateCheckResult()
    data class UpToDate(val latestVersionName: String, val latestVersionCode: Int) : UpdateCheckResult()
    data class Error(val message: String) : UpdateCheckResult()
}

/**
 * Self-contained HTTPS OTA updater backed by GitHub Releases (`foxmuldery/plata`)
 * with China-direct Cloudflare proxy, incremental binary delta patches (`AG47BDP1`),
 * automatic silent fallback to full signed APK, streaming progress, SHA-256 verification,
 * and native Android FileProvider APK installation.
 */
object PlataAppUpdater {

    /**
     * Primary China-direct Cloudflare Worker proxy bound to custom domain `plata-diag.foxlaoy.com`
     * so Mainland China Wi-Fi / 5G devices can check and stream signed APKs & delta patches with zero VPN.
     */
    const val CHINA_DIRECT_MANIFEST_URL =
        "https://plata-diag.foxlaoy.com/ota/android/latest.json"
    private const val CHINA_DIRECT_APK_PREFIX =
        "https://plata-diag.foxlaoy.com/ota/android/apk/"
    private const val GITHUB_DOWNLOAD_PREFIX =
        "https://github.com/foxmuldery/plata/releases/download/"

    const val MANIFEST_URL =
        "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json"
    private const val GITHUB_API_LATEST =
        "https://api.github.com/repos/foxmuldery/plata/releases/latest"
    private val MIRROR_PREFIXES = listOf(
        "",
        "https://ghfast.top/",
        "https://mirror.ghproxy.com/"
    )

    internal fun buildDownloadCandidates(rawAssetUrl: String): List<String> {
        val candidates = LinkedHashSet<String>()
        if (rawAssetUrl.startsWith(CHINA_DIRECT_APK_PREFIX)) {
            candidates.add(rawAssetUrl)
            val tail = rawAssetUrl.removePrefix(CHINA_DIRECT_APK_PREFIX)
            val ghUrl = GITHUB_DOWNLOAD_PREFIX + tail
            for (prefix in MIRROR_PREFIXES) {
                candidates.add(if (prefix.isEmpty()) ghUrl else prefix + ghUrl)
            }
        } else if (rawAssetUrl.startsWith(GITHUB_DOWNLOAD_PREFIX)) {
            val tail = rawAssetUrl.removePrefix(GITHUB_DOWNLOAD_PREFIX)
            candidates.add(CHINA_DIRECT_APK_PREFIX + tail)
            for (prefix in MIRROR_PREFIXES) {
                candidates.add(if (prefix.isEmpty()) rawAssetUrl else prefix + rawAssetUrl)
            }
        } else {
            candidates.add(rawAssetUrl)
            for (prefix in MIRROR_PREFIXES) {
                if (prefix.isNotEmpty()) candidates.add(prefix + rawAssetUrl)
            }
        }
        return candidates.toList()
    }

    suspend fun checkForUpdate(currentVersionCode: Int): UpdateCheckResult = withContext(Dispatchers.IO) {
        val manifest = fetchManifestWithFallback()
            ?: fetchFromGitHubApiFallback()
            ?: return@withContext UpdateCheckResult.Error("无法连接更新源，请检查网络后重试")

        if (manifest.versionCode > currentVersionCode) {
            UpdateCheckResult.UpdateAvailable(manifest)
        } else {
            UpdateCheckResult.UpToDate(manifest.versionName, manifest.versionCode)
        }
    }

    /**
     * Checks whether the installed APK can use a small incremental delta patch for [release].
     * Performs a fast local check (file existence + optional base SHA-256 verification).
     */
    fun findEligibleDelta(
        context: Context,
        release: UpdateReleaseInfo,
        currentVersionCode: Int
    ): DeltaPatchInfo? {
        val delta = release.deltaFor(currentVersionCode) ?: return null
        if (release.sizeBytes > 0L && delta.patchSizeBytes >= (release.sizeBytes * 85L / 100L)) {
            return null
        }
        val basePath = runCatching { context.applicationInfo.sourceDir }.getOrNull() ?: return null
        val baseFile = File(basePath)
        if (!baseFile.exists() || !baseFile.canRead()) return null
        if (delta.fromSha256.isNotBlank()) {
            val actualBaseSha = runCatching { ApkDeltaPatcher.sha256Hex(baseFile) }.getOrNull() ?: return null
            if (!actualBaseSha.equals(delta.fromSha256.trim(), ignoreCase = true)) {
                return null
            }
        }
        return delta
    }

    /**
     * Downloads the update using a tiny incremental `.agdelta` patch whenever available for the
     * installed build, reconstructs the byte-exact signed APK locally, and verifies full SHA-256.
     * Automatically & silently falls back to downloading the full APK if delta is unavailable or fails.
     */
    suspend fun downloadAndVerifyUpdate(
        context: Context,
        release: UpdateReleaseInfo,
        currentVersionCode: Int,
        onProgress: (Float) -> Unit,
        onStageText: ((String) -> Unit)? = null
    ): Result<UpdateDownloadOutcome> = withContext(Dispatchers.IO) {
        val updatesDir = File(context.cacheDir, "updates").apply { if (!exists()) mkdirs() }
        val targetFile = File(updatesDir, "PLATA-Android-v${release.versionName}-b${release.versionCode}.apk")
        val tempFile = File(updatesDir, "PLATA-download.tmp")
        val patchTempFile = File(updatesDir, "PLATA-delta.agdelta.tmp")

        // 1) Fast Path: Incremental Binary Delta Patch (~1-2 MB instead of 19 MB!)
        val delta = runCatching { findEligibleDelta(context, release, currentVersionCode) }.getOrNull()
        if (delta != null) {
            val baseFile = File(context.applicationInfo.sourceDir)
            val deltaResult = runCatching {
                val mb = String.format(java.util.Locale.US, "%.1f", delta.patchSizeBytes / (1024.0 * 1024.0))
                onStageText?.invoke("正在下载增量补丁 ($mb MB)...")
                var downloaded = false
                var lastDeltaErr: Throwable? = null
                for (candidateUrl in buildDownloadCandidates(delta.patchUrl)) {
                    val dlAttempt = runCatching {
                        downloadFile(candidateUrl, patchTempFile, delta.patchSizeBytes) { p ->
                            onProgress((p * 0.78f).coerceIn(0f, 0.78f))
                        }
                        if (delta.patchSha256.isNotBlank()) {
                            val actualPatchSha = sha256Hex(patchTempFile)
                            if (!actualPatchSha.equals(delta.patchSha256.trim(), ignoreCase = true)) {
                                patchTempFile.delete()
                                error("增量补丁 SHA-256 校验失败")
                            }
                        }
                    }
                    if (dlAttempt.isSuccess) {
                        downloaded = true
                        break
                    }
                    lastDeltaErr = dlAttempt.exceptionOrNull()
                }
                if (!downloaded) {
                    throw (lastDeltaErr ?: IllegalStateException("增量补丁下载失败"))
                }

                onStageText?.invoke("正在本地合成并校验完整签名安装包...")
                ApkDeltaPatcher.applyPatch(
                    baseApk = baseFile,
                    patchFile = patchTempFile,
                    outApk = tempFile,
                    expectedTargetSha256 = release.sha256.takeIf { it.isNotBlank() }
                ) { patchProg ->
                    onProgress((0.78f + patchProg * 0.22f).coerceIn(0.78f, 1f))
                }
                patchTempFile.delete()

                if (targetFile.exists()) targetFile.delete()
                if (!tempFile.renameTo(targetFile)) {
                    tempFile.copyTo(targetFile, overwrite = true)
                    tempFile.delete()
                }
                UpdateDownloadOutcome(
                    apkFile = targetFile,
                    usedDelta = true,
                    downloadedBytes = delta.patchSizeBytes,
                    fullApkBytes = release.sizeBytes.takeIf { it > 0L } ?: targetFile.length()
                )
            }
            if (deltaResult.isSuccess) {
                return@withContext deltaResult
            }
            // Silent cleanup & automatic fallback to full APK
            patchTempFile.delete()
            tempFile.delete()
            onStageText?.invoke("增量通道未命中，自动切换全量安装包...")
        }

        // 2) Guaranteed Fallback: Full Signed APK Download + SHA-256 Verification
        var lastError: Throwable? = null
        val candidates = buildDownloadCandidates(release.apkUrl)
        for (candidateUrl in candidates) {
            val attempt = runCatching {
                downloadFile(candidateUrl, tempFile, release.sizeBytes, onProgress)
                if (release.sha256.isNotBlank()) {
                    val actualHash = sha256Hex(tempFile)
                    if (!actualHash.equals(release.sha256.trim(), ignoreCase = true)) {
                        tempFile.delete()
                        error("安装包 SHA-256 校验失败，请重试")
                    }
                }
                if (targetFile.exists()) targetFile.delete()
                if (!tempFile.renameTo(targetFile)) {
                    tempFile.copyTo(targetFile, overwrite = true)
                    tempFile.delete()
                }
                UpdateDownloadOutcome(
                    apkFile = targetFile,
                    usedDelta = false,
                    downloadedBytes = targetFile.length(),
                    fullApkBytes = release.sizeBytes.takeIf { it > 0L } ?: targetFile.length()
                )
            }
            if (attempt.isSuccess) return@withContext attempt
            lastError = attempt.exceptionOrNull()
        }
        Result.failure(lastError ?: IllegalStateException("APK 下载失败"))
    }

    /** Backward-compatible overload returning only the verified APK [File]. */
    suspend fun downloadAndVerifyApk(
        context: Context,
        release: UpdateReleaseInfo,
        onProgress: (Float) -> Unit
    ): Result<File> = downloadAndVerifyUpdate(
        context = context,
        release = release,
        currentVersionCode = 0,
        onProgress = onProgress
    ).map { it.apkFile }

    fun canRequestPackageInstalls(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    fun buildInstallPermissionIntent(context: Context): Intent {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${context.packageName}")
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        } else {
            Intent(Settings.ACTION_SECURITY_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
    }

    fun launchApkInstaller(context: Context, apkFile: File): Result<Unit> = runCatching {
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", apkFile)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
    }

    internal fun parseManifestJson(raw: String): UpdateReleaseInfo? = runCatching {
        val obj = JSONObject(raw)
        val code = obj.optInt("versionCode", 0)
        val name = obj.optString("versionName", "")
        val url = obj.optString("apkUrl", "")
        if (code <= 0 || name.isBlank() || url.isBlank()) return null

        val deltas = mutableListOf<DeltaPatchInfo>()
        val deltaArr = obj.optJSONArray("deltas")
        if (deltaArr != null) {
            for (i in 0 until deltaArr.length()) {
                val d = deltaArr.optJSONObject(i) ?: continue
                val fromCode = d.optInt("fromVersionCode", 0)
                val pUrl = d.optString("patchUrl", "")
                val pSize = d.optLong("patchSizeBytes", 0L)
                if (fromCode > 0 && pUrl.isNotBlank() && pSize > 0L) {
                    deltas.add(
                        DeltaPatchInfo(
                            fromVersionCode = fromCode,
                            fromSha256 = d.optString("fromSha256", ""),
                            patchUrl = pUrl,
                            patchSha256 = d.optString("patchSha256", ""),
                            patchSizeBytes = pSize
                        )
                    )
                }
            }
        }

        UpdateReleaseInfo(
            versionCode = code,
            versionName = name,
            releasedAt = obj.optString("releasedAt", ""),
            apkUrl = url,
            sha256 = obj.optString("sha256", ""),
            notes = obj.optString("notes", "常规优化与修复"),
            sizeBytes = obj.optLong("sizeBytes", 0L),
            deltas = deltas
        )
    }.getOrNull()

    private fun fetchManifestWithFallback(): UpdateReleaseInfo? {
        // 1. Try China-direct custom domain first (fast & zero-VPN in Mainland China)
        httpGetText(CHINA_DIRECT_MANIFEST_URL, timeoutMs = 7_000)?.let { text ->
            parseManifestJson(text)?.let { return it }
        }
        // 2. Fallback to GitHub Releases direct + public mirrors
        for (prefix in MIRROR_PREFIXES) {
            val url = if (prefix.isEmpty()) MANIFEST_URL else prefix + MANIFEST_URL
            val text = httpGetText(url, timeoutMs = 8_000) ?: continue
            val parsed = parseManifestJson(text)
            if (parsed != null) return parsed
        }
        return null
    }

    private fun fetchFromGitHubApiFallback(): UpdateReleaseInfo? {
        val text = httpGetText(GITHUB_API_LATEST, timeoutMs = 8_000) ?: return null
        return runCatching {
            val obj = JSONObject(text)
            val tag = obj.optString("tag_name", "")
            val body = obj.optString("body", "新版本已发布")
            val published = obj.optString("published_at", "")
            val assets = obj.optJSONArray("assets") ?: return null
            var apkUrl = ""
            var apkSize = 0L
            for (i in 0 until assets.length()) {
                val a = assets.getJSONObject(i)
                val name = a.optString("name", "")
                if (name.endsWith(".apk", ignoreCase = true)) {
                    apkUrl = a.optString("browser_download_url", "")
                    apkSize = a.optLong("size", 0L)
                    break
                }
            }
            if (apkUrl.isBlank()) return null
            val buildMatch = Regex("b(\\d+)").find(tag)
            val verMatch = Regex("v([0-9]+\\.[0-9]+\\.[0-9]+)").find(tag)
            val versionCode = buildMatch?.groupValues?.get(1)?.toIntOrNull() ?: return null
            val versionName = verMatch?.groupValues?.get(1) ?: tag
            UpdateReleaseInfo(
                versionCode = versionCode,
                versionName = versionName,
                releasedAt = published,
                apkUrl = apkUrl,
                sha256 = "",
                notes = body,
                sizeBytes = apkSize
            )
        }.getOrNull()
    }

    private fun httpGetText(urlStr: String, timeoutMs: Int): String? = runCatching {
        val conn = openFollowedConnection(urlStr, timeoutMs)
        try {
            if (conn.responseCode in 200..299) {
                conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            } else {
                null
            }
        } finally {
            conn.disconnect()
        }
    }.getOrNull()

    private fun downloadFile(
        urlStr: String,
        dest: File,
        fallbackLength: Long,
        onProgress: (Float) -> Unit
    ) {
        val conn = openFollowedConnection(urlStr, timeoutMs = 20_000)
        try {
            val code = conn.responseCode
            if (code !in 200..299) error("HTTP $code")
            val total = conn.contentLengthLong.takeIf { it > 0 } ?: fallbackLength
            var copied = 0L
            val buf = ByteArray(16 * 1024)
            conn.inputStream.use { input ->
                FileOutputStream(dest).use { output ->
                    while (true) {
                        val read = input.read(buf)
                        if (read <= 0) break
                        output.write(buf, 0, read)
                        copied += read
                        if (total > 0) {
                            onProgress((copied.toFloat() / total.toFloat()).coerceIn(0f, 1f))
                        }
                    }
                }
            }
            onProgress(1f)
        } finally {
            conn.disconnect()
        }
    }

    private fun openFollowedConnection(urlStr: String, timeoutMs: Int): HttpURLConnection {
        var currentUrl = urlStr
        repeat(6) {
            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                connectTimeout = timeoutMs
                readTimeout = timeoutMs
                instanceFollowRedirects = false
                setRequestProperty("User-Agent", "PLATA-Android-Updater/1.0")
                setRequestProperty("Accept", "application/json, application/octet-stream, */*")
            }
            val code = conn.responseCode
            if (code in 300..399) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (loc.isNullOrBlank()) error("Empty redirect")
                currentUrl = URL(URL(currentUrl), loc).toString()
            } else {
                return conn
            }
        }
        error("Too many redirects")
    }

    private fun sha256Hex(file: File): String = ApkDeltaPatcher.sha256Hex(file)
}
