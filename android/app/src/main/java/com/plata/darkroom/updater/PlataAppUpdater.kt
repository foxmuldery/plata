package com.plata.darkroom.updater

import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.plata.darkroom.BuildConfig
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.UUID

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
    val deltas: List<DeltaPatchInfo> = emptyList(),
    val signerCertSha256: String = ""
) {
    fun deltaFor(currentVersionCode: Int): DeltaPatchInfo? =
        deltas.firstOrNull {
            it.fromVersionCode == currentVersionCode &&
                PlataAppUpdater.isTrustedUpdateUrl(it.patchUrl) &&
                PlataAppUpdater.isValidSha256(it.fromSha256) &&
                PlataAppUpdater.isValidSha256(it.patchSha256) &&
                it.patchSizeBytes in 1L..PlataAppUpdater.MAX_DOWNLOAD_BYTES
        }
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
 * Self-contained HTTPS OTA updater (direct distribution flavor only) backed by GitHub Releases
 * (`foxmuldery/plata`) with China-direct Cloudflare proxy, incremental binary delta patches
 * (`AG47BDP1`), fail-closed SHA-256 verification, strict HTTPS host allowlist on every redirect
 * hop, bounded transfer limits, and PackageManager archive package/version/signing-certificate
 * verification before launching the system installer.
 */
object PlataAppUpdater {

    const val CHINA_DIRECT_MANIFEST_URL =
        "https://plata-diag.foxlaoy.com/ota/android/latest.json"
    private const val CHINA_DIRECT_APK_PREFIX =
        "https://plata-diag.foxlaoy.com/ota/android/apk/"
    private const val GITHUB_DOWNLOAD_PREFIX =
        "https://github.com/foxmuldery/plata/releases/download/"

    const val MANIFEST_URL =
        "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json"

    const val MAX_DOWNLOAD_BYTES: Long = 64L * 1024L * 1024L
    private const val MAX_MANIFEST_BYTES: Int = 256 * 1024
    private const val MAX_REDIRECT_HOPS: Int = 5
    private const val MAX_DOWNLOAD_DURATION_MS: Long = 180_000L

    private val SHA256_REGEX = Regex("^[0-9a-fA-F]{64}$")

    internal val TRUSTED_HOSTS: Set<String> = setOf(
        "plata-diag.foxlaoy.com",
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com"
    )

    internal fun isValidSha256(value: String?): Boolean =
        !value.isNullOrBlank() && SHA256_REGEX.matches(value.trim())

    internal fun isTrustedUpdateUrl(rawUrl: String): Boolean {
        if (rawUrl.isBlank()) return false
        return runCatching {
            val url = URL(rawUrl.trim())
            if (!url.protocol.equals("https", ignoreCase = true)) return false
            if (!url.userInfo.isNullOrEmpty()) return false
            if (url.port != -1 && url.port != 443) return false
            val host = url.host.lowercase()
            host in TRUSTED_HOSTS
        }.getOrDefault(false)
    }

    internal fun buildDownloadCandidates(rawAssetUrl: String): List<String> {
        val candidates = LinkedHashSet<String>()
        if (rawAssetUrl.startsWith(CHINA_DIRECT_APK_PREFIX)) {
            if (isTrustedUpdateUrl(rawAssetUrl)) candidates.add(rawAssetUrl)
            val tail = rawAssetUrl.removePrefix(CHINA_DIRECT_APK_PREFIX)
            val ghUrl = GITHUB_DOWNLOAD_PREFIX + tail
            if (isTrustedUpdateUrl(ghUrl)) candidates.add(ghUrl)
        } else if (rawAssetUrl.startsWith(GITHUB_DOWNLOAD_PREFIX)) {
            val tail = rawAssetUrl.removePrefix(GITHUB_DOWNLOAD_PREFIX)
            val directUrl = CHINA_DIRECT_APK_PREFIX + tail
            if (isTrustedUpdateUrl(directUrl)) candidates.add(directUrl)
            if (isTrustedUpdateUrl(rawAssetUrl)) candidates.add(rawAssetUrl)
        } else if (isTrustedUpdateUrl(rawAssetUrl)) {
            candidates.add(rawAssetUrl)
        }
        return candidates.toList()
    }

    suspend fun checkForUpdate(currentVersionCode: Int): UpdateCheckResult = withContext(Dispatchers.IO) {
        if (!BuildConfig.ENABLE_SELF_UPDATER) {
            return@withContext UpdateCheckResult.Error("当前分发渠道不支持应用内更新")
        }
        // Fail closed: ONLY accept verified signed-digest manifests (no empty-SHA GitHub API fallback)
        val manifest = fetchManifestWithFallback()
            ?: return@withContext UpdateCheckResult.Error("无法获取有效更新清单，请检查网络后重试")

        if (manifest.versionCode > currentVersionCode) {
            UpdateCheckResult.UpdateAvailable(manifest)
        } else {
            UpdateCheckResult.UpToDate(manifest.versionName, manifest.versionCode)
        }
    }

    /**
     * Checks whether the installed APK can use a small incremental delta patch for [release].
     * Performs strict local base SHA-256 verification before eligibility is granted.
     */
    fun findEligibleDelta(
        context: Context,
        release: UpdateReleaseInfo,
        currentVersionCode: Int
    ): DeltaPatchInfo? {
        if (!BuildConfig.ENABLE_SELF_UPDATER) return null
        val delta = release.deltaFor(currentVersionCode) ?: return null
        if (release.sizeBytes > 0L && delta.patchSizeBytes >= (release.sizeBytes * 85L / 100L)) {
            return null
        }
        val basePath = runCatching { context.applicationInfo.sourceDir }.getOrNull() ?: return null
        val baseFile = File(basePath)
        if (!baseFile.exists() || !baseFile.canRead()) return null
        val actualBaseSha = runCatching { ApkDeltaPatcher.sha256Hex(baseFile) }.getOrNull() ?: return null
        if (!actualBaseSha.equals(delta.fromSha256.trim(), ignoreCase = true)) {
            return null
        }
        return delta
    }

    /**
     * Downloads the update using an incremental `.agdelta` patch whenever eligible, reconstructs the
     * byte-exact signed APK locally, verifies mandatory SHA-256, and verifies PackageManager package
     * name, versionCode, and signing certificate lineage before returning the APK.
     */
    suspend fun downloadAndVerifyUpdate(
        context: Context,
        release: UpdateReleaseInfo,
        currentVersionCode: Int,
        onProgress: (Float) -> Unit,
        onStageText: ((String) -> Unit)? = null
    ): Result<UpdateDownloadOutcome> = withContext(Dispatchers.IO) {
        if (!BuildConfig.ENABLE_SELF_UPDATER) {
            return@withContext Result.failure(IllegalStateException("当前分发渠道已禁用应用内自更新"))
        }
        if (!isValidSha256(release.sha256)) {
            return@withContext Result.failure(IllegalArgumentException("更新清单缺少有效 SHA-256 摘要，已拒绝下载"))
        }
        if (release.sizeBytes < 0L || release.sizeBytes > MAX_DOWNLOAD_BYTES) {
            return@withContext Result.failure(IllegalArgumentException("更新包大小超出安全上限"))
        }
        if (release.versionCode <= currentVersionCode) {
            return@withContext Result.failure(IllegalArgumentException("目标版本号不高于当前已安装版本"))
        }

        val updatesRoot = File(context.cacheDir, "updates").apply { if (!exists()) mkdirs() }
        cleanupStaleUpdateDirs(updatesRoot)

        // Safe fixed internal filenames inside a unique per-session directory (NEVER interpolate versionName)
        val sessionDir = File(updatesRoot, "session-${UUID.randomUUID()}").apply { mkdirs() }
        val targetFile = File(sessionDir, "update.apk")
        val tempFile = File(sessionDir, "download.tmp")
        val patchTempFile = File(sessionDir, "delta.agdelta.tmp")

        try {
            // 1) Fast Path: Incremental Binary Delta Patch (~1-2 MB)
            val delta = runCatching { findEligibleDelta(context, release, currentVersionCode) }.getOrNull()
            if (delta != null) {
                val baseFile = File(context.applicationInfo.sourceDir)
                val deltaOutcome = try {
                    val mb = String.format(java.util.Locale.US, "%.1f", delta.patchSizeBytes / (1024.0 * 1024.0))
                    onStageText?.invoke("正在下载增量补丁 ($mb MB)...")
                    var downloaded = false
                    var lastDeltaErr: Throwable? = null
                    val patchCandidates = buildDownloadCandidates(delta.patchUrl)
                    if (patchCandidates.isEmpty()) error("增量补丁地址不在受信任域名白名单内")

                    for (candidateUrl in patchCandidates) {
                        currentCoroutineContext().ensureActive()
                        try {
                            downloadFile(candidateUrl, patchTempFile, delta.patchSizeBytes) { p ->
                                onProgress((p * 0.78f).coerceIn(0f, 0.78f))
                            }
                            val actualPatchSha = sha256Hex(patchTempFile)
                            if (!actualPatchSha.equals(delta.patchSha256.trim(), ignoreCase = true)) {
                                patchTempFile.delete()
                                error("增量补丁 SHA-256 校验失败")
                            }
                            downloaded = true
                            break
                        } catch (ce: CancellationException) {
                            throw ce
                        } catch (t: Throwable) {
                            patchTempFile.delete()
                            lastDeltaErr = t
                        }
                    }
                    if (!downloaded) {
                        throw (lastDeltaErr ?: IllegalStateException("增量补丁下载失败"))
                    }

                    currentCoroutineContext().ensureActive()
                    onStageText?.invoke("正在本地合成并校验完整签名安装包...")
                    ApkDeltaPatcher.applyPatch(
                        baseApk = baseFile,
                        patchFile = patchTempFile,
                        outApk = tempFile,
                        expectedTargetSha256 = release.sha256,
                        maxOutputBytes = MAX_DOWNLOAD_BYTES
                    ) { patchProg ->
                        onProgress((0.78f + patchProg * 0.22f).coerceIn(0.78f, 1f))
                    }
                    patchTempFile.delete()

                    // Double-check SHA-256 & archive package/version/signing-cert before committing
                    val rebuiltSha = sha256Hex(tempFile)
                    if (!rebuiltSha.equals(release.sha256.trim(), ignoreCase = true)) {
                        tempFile.delete()
                        error("合成安装包 SHA-256 校验失败")
                    }
                    verifyApkArchive(
                        context = context,
                        apkFile = tempFile,
                        expectedMinVersionCode = release.versionCode.toLong(),
                        expectedSignerCertSha256 = release.signerCertSha256.takeIf { isValidSha256(it) }
                    ).getOrThrow()

                    moveAtomically(tempFile, targetFile)
                    UpdateDownloadOutcome(
                        apkFile = targetFile,
                        usedDelta = true,
                        downloadedBytes = delta.patchSizeBytes,
                        fullApkBytes = release.sizeBytes.takeIf { it > 0L } ?: targetFile.length()
                    )
                } catch (ce: CancellationException) {
                    sessionDir.deleteRecursively()
                    throw ce
                } catch (_: Throwable) {
                    patchTempFile.delete()
                    tempFile.delete()
                    null
                }

                if (deltaOutcome != null) {
                    return@withContext Result.success(deltaOutcome)
                }
                onStageText?.invoke("增量通道未命中，自动切换全量安装包...")
            }

            // 2) Guaranteed Fallback: Full Signed APK Download + Mandatory SHA-256 + Cert Verification
            var lastError: Throwable? = null
            val candidates = buildDownloadCandidates(release.apkUrl)
            if (candidates.isEmpty()) {
                sessionDir.deleteRecursively()
                return@withContext Result.failure(IllegalArgumentException("安装包地址不在受信任域名白名单内"))
            }

            for (candidateUrl in candidates) {
                currentCoroutineContext().ensureActive()
                try {
                    downloadFile(candidateUrl, tempFile, release.sizeBytes, onProgress)
                    val actualHash = sha256Hex(tempFile)
                    if (!actualHash.equals(release.sha256.trim(), ignoreCase = true)) {
                        tempFile.delete()
                        error("安装包 SHA-256 校验失败，已拒绝安装")
                    }
                    verifyApkArchive(
                        context = context,
                        apkFile = tempFile,
                        expectedMinVersionCode = release.versionCode.toLong(),
                        expectedSignerCertSha256 = release.signerCertSha256.takeIf { isValidSha256(it) }
                    ).getOrThrow()

                    moveAtomically(tempFile, targetFile)
                    return@withContext Result.success(
                        UpdateDownloadOutcome(
                            apkFile = targetFile,
                            usedDelta = false,
                            downloadedBytes = targetFile.length(),
                            fullApkBytes = release.sizeBytes.takeIf { it > 0L } ?: targetFile.length()
                        )
                    )
                } catch (ce: CancellationException) {
                    sessionDir.deleteRecursively()
                    throw ce
                } catch (t: Throwable) {
                    tempFile.delete()
                    lastError = t
                }
            }
            sessionDir.deleteRecursively()
            Result.failure(lastError ?: IllegalStateException("APK 下载失败"))
        } catch (ce: CancellationException) {
            sessionDir.deleteRecursively()
            throw ce
        }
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
        if (!BuildConfig.ENABLE_SELF_UPDATER) return false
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

    /**
     * Verifies [apkFile] package name, versionCode, and signing certificate against the installed
     * app BEFORE invoking the Android package installer.
     */
    fun verifyApkArchive(
        context: Context,
        apkFile: File,
        expectedMinVersionCode: Long = 0L,
        expectedSignerCertSha256: String? = null
    ): Result<Unit> = runCatching {
        if (!apkFile.exists() || !apkFile.isFile || apkFile.length() <= 0L) {
            error("安装包文件不存在或为空")
        }
        val pm = context.packageManager
        val flags = signingPackageFlags()
        @Suppress("DEPRECATION")
        val archiveInfo: PackageInfo = pm.getPackageArchiveInfo(apkFile.absolutePath, flags)
            ?: error("无法解析安装包元数据或签名信息")

        if (archiveInfo.packageName != context.packageName) {
            error("安装包包名不匹配：期望 ${context.packageName}，实际 ${archiveInfo.packageName}")
        }

        val archiveVersion = packageLongVersionCode(archiveInfo)
        val installedInfo = getInstalledPackageInfo(pm, context.packageName, flags)
            ?: error("无法读取当前已安装应用签名信息")
        val installedVersion = packageLongVersionCode(installedInfo)

        if (expectedMinVersionCode > 0L && archiveVersion < expectedMinVersionCode) {
            error("安装包版本号 ($archiveVersion) 低于预期版本 ($expectedMinVersionCode)")
        }
        if (archiveVersion < installedVersion) {
            error("拒绝降级安装：安装包版本 ($archiveVersion) 低于当前版本 ($installedVersion)")
        }

        val archiveDigests = extractSigningCertSha256Set(archiveInfo)
        if (archiveDigests.isEmpty()) {
            error("安装包缺少有效签名证书")
        }
        val installedDigests = extractSigningCertSha256Set(installedInfo)
        if (installedDigests.isEmpty()) {
            error("无法获取当前应用签名证书摘要")
        }
        if (archiveDigests.intersect(installedDigests).isEmpty()) {
            error("安装包签名证书与当前应用不一致，已拒绝安装")
        }
        if (!expectedSignerCertSha256.isNullOrBlank()) {
            val expectedNorm = expectedSignerCertSha256.trim().lowercase()
            if (expectedNorm !in archiveDigests) {
                error("安装包签名证书与清单声明摘要不一致")
            }
        }
    }

    fun launchApkInstaller(
        context: Context,
        apkFile: File,
        expectedMinVersionCode: Long = 0L,
        expectedSignerCertSha256: String? = null
    ): Result<Unit> = runCatching {
        if (!BuildConfig.ENABLE_SELF_UPDATER) {
            error("当前分发渠道已禁用应用内安装")
        }
        verifyApkArchive(context, apkFile, expectedMinVersionCode, expectedSignerCertSha256).getOrThrow()
        val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", apkFile)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.startActivity(intent)
    }

    internal fun validateManifest(
        versionCode: Int,
        versionName: String,
        releasedAt: String,
        apkUrl: String,
        sha256: String,
        notes: String,
        sizeBytes: Long,
        rawDeltas: List<DeltaPatchInfo>,
        signerCertSha256: String = ""
    ): UpdateReleaseInfo? {
        val name = versionName.trim()
        val url = apkUrl.trim()
        val sha = sha256.trim().lowercase()
        val signerCert = signerCertSha256.trim().lowercase()

        // Fail closed: require valid versionCode, versionName, trusted HTTPS apkUrl, and valid 64-hex SHA-256
        if (versionCode <= 0 || name.isBlank() || !isTrustedUpdateUrl(url) || !isValidSha256(sha)) {
            return null
        }
        if (sizeBytes < 0L || sizeBytes > MAX_DOWNLOAD_BYTES) {
            return null
        }

        val validDeltas = rawDeltas.mapNotNull { d ->
            val pUrl = d.patchUrl.trim()
            val fromSha = d.fromSha256.trim().lowercase()
            val patchSha = d.patchSha256.trim().lowercase()
            if (d.fromVersionCode > 0 &&
                isTrustedUpdateUrl(pUrl) &&
                d.patchSizeBytes in 1L..MAX_DOWNLOAD_BYTES &&
                isValidSha256(fromSha) &&
                isValidSha256(patchSha)
            ) {
                d.copy(fromSha256 = fromSha, patchUrl = pUrl, patchSha256 = patchSha)
            } else {
                null
            }
        }

        return UpdateReleaseInfo(
            versionCode = versionCode,
            versionName = name,
            releasedAt = releasedAt,
            apkUrl = url,
            sha256 = sha,
            notes = notes,
            sizeBytes = sizeBytes,
            deltas = validDeltas,
            signerCertSha256 = if (isValidSha256(signerCert)) signerCert else ""
        )
    }

    internal fun parseManifestJson(raw: String): UpdateReleaseInfo? = runCatching {
        val obj = JSONObject(raw)
        val rawDeltas = mutableListOf<DeltaPatchInfo>()
        val deltaArr = obj.optJSONArray("deltas")
        if (deltaArr != null) {
            for (i in 0 until deltaArr.length()) {
                val d = deltaArr.optJSONObject(i) ?: continue
                rawDeltas.add(
                    DeltaPatchInfo(
                        fromVersionCode = d.optInt("fromVersionCode", 0),
                        fromSha256 = d.optString("fromSha256", ""),
                        patchUrl = d.optString("patchUrl", ""),
                        patchSha256 = d.optString("patchSha256", ""),
                        patchSizeBytes = d.optLong("patchSizeBytes", 0L)
                    )
                )
            }
        }
        validateManifest(
            versionCode = obj.optInt("versionCode", 0),
            versionName = obj.optString("versionName", ""),
            releasedAt = obj.optString("releasedAt", ""),
            apkUrl = obj.optString("apkUrl", ""),
            sha256 = obj.optString("sha256", ""),
            notes = obj.optString("notes", "常规优化与修复"),
            sizeBytes = obj.optLong("sizeBytes", 0L),
            rawDeltas = rawDeltas,
            signerCertSha256 = obj.optString("signerCertSha256", "")
        )
    }.getOrNull()

    private fun fetchManifestWithFallback(): UpdateReleaseInfo? {
        // 1. China-direct custom domain first (fast & zero-VPN in Mainland China)
        httpGetText(CHINA_DIRECT_MANIFEST_URL, timeoutMs = 7_000)?.let { text ->
            parseManifestJson(text)?.let { return it }
        }
        // 2. Direct GitHub Releases manifest (strictly trusted HTTPS host, no third-party proxies)
        httpGetText(MANIFEST_URL, timeoutMs = 8_000)?.let { text ->
            parseManifestJson(text)?.let { return it }
        }
        return null
    }

    private fun httpGetText(urlStr: String, timeoutMs: Int): String? = runCatching {
        val conn = openFollowedConnection(urlStr, timeoutMs)
        try {
            if (conn.responseCode in 200..299) {
                val contentLen = conn.contentLengthLong
                if (contentLen > MAX_MANIFEST_BYTES) error("Manifest too large: $contentLen")
                conn.inputStream.use { input ->
                    val out = java.io.ByteArrayOutputStream()
                    val buf = ByteArray(8 * 1024)
                    var total = 0
                    while (true) {
                        val read = input.read(buf)
                        if (read <= 0) break
                        total += read
                        if (total > MAX_MANIFEST_BYTES) error("Manifest exceeded $MAX_MANIFEST_BYTES bytes")
                        out.write(buf, 0, read)
                    }
                    out.toString(Charsets.UTF_8.name())
                }
            } else {
                null
            }
        } finally {
            conn.disconnect()
        }
    }.getOrNull()

    private suspend fun downloadFile(
        urlStr: String,
        dest: File,
        fallbackLength: Long,
        onProgress: (Float) -> Unit
    ) {
        val startedMs = System.currentTimeMillis()
        val conn = openFollowedConnection(urlStr, timeoutMs = 20_000)
        try {
            val code = conn.responseCode
            if (code !in 200..299) error("HTTP $code")
            val headerLen = conn.contentLengthLong
            if (headerLen > MAX_DOWNLOAD_BYTES) {
                error("远端文件大小 ($headerLen B) 超出安全上限 ($MAX_DOWNLOAD_BYTES B)")
            }
            val total = headerLen.takeIf { it > 0 } ?: fallbackLength
            var copied = 0L
            val buf = ByteArray(16 * 1024)
            conn.inputStream.use { input ->
                FileOutputStream(dest).use { output ->
                    while (true) {
                        currentCoroutineContext().ensureActive()
                        if (System.currentTimeMillis() - startedMs > MAX_DOWNLOAD_DURATION_MS) {
                            error("下载超时，请重试")
                        }
                        val read = input.read(buf)
                        if (read <= 0) break
                        copied += read
                        if (copied > MAX_DOWNLOAD_BYTES) {
                            error("下载体积超出安全上限 ($MAX_DOWNLOAD_BYTES B)")
                        }
                        output.write(buf, 0, read)
                        if (total > 0) {
                            onProgress((copied.toFloat() / total.toFloat()).coerceIn(0f, 1f))
                        }
                    }
                    output.flush()
                }
            }
            if (copied <= 0L) error("下载内容为空")
            onProgress(1f)
        } catch (t: Throwable) {
            if (dest.exists()) dest.delete()
            throw t
        } finally {
            conn.disconnect()
        }
    }

    internal fun openFollowedConnection(urlStr: String, timeoutMs: Int): HttpURLConnection {
        var currentUrl = urlStr
        if (!isTrustedUpdateUrl(currentUrl)) {
            error("Untrusted update URL rejected: $currentUrl")
        }
        repeat(MAX_REDIRECT_HOPS + 1) { hop ->
            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                connectTimeout = timeoutMs
                readTimeout = timeoutMs
                instanceFollowRedirects = false
                setRequestProperty("User-Agent", "Ag47-Android-Updater/2.0")
                setRequestProperty("Accept", "application/json, application/octet-stream, */*")
            }
            val code = conn.responseCode
            if (code in 300..399) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (hop >= MAX_REDIRECT_HOPS) error("Too many redirects (>$MAX_REDIRECT_HOPS)")
                if (loc.isNullOrBlank()) error("Empty redirect location")
                val resolved = URL(URL(currentUrl), loc).toString()
                if (!isTrustedUpdateUrl(resolved)) {
                    error("Untrusted redirect target rejected")
                }
                currentUrl = resolved
            } else {
                return conn
            }
        }
        error("Too many redirects")
    }

    private fun cleanupStaleUpdateDirs(updatesRoot: File) {
        val now = System.currentTimeMillis()
        updatesRoot.listFiles()?.forEach { child ->
            val ageMs = now - child.lastModified()
            if (child.isFile || ageMs > 10 * 60 * 1000L) {
                child.deleteRecursively()
            }
        }
    }

    private fun moveAtomically(src: File, dst: File) {
        if (dst.exists()) dst.delete()
        if (!src.renameTo(dst)) {
            src.copyTo(dst, overwrite = true)
            src.delete()
        }
    }

    private fun signingPackageFlags(): Int =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            @Suppress("DEPRECATION")
            PackageManager.GET_SIGNATURES
        }

    private fun getInstalledPackageInfo(pm: PackageManager, pkg: String, flags: Int): PackageInfo? =
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                pm.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(flags.toLong()))
            } else {
                @Suppress("DEPRECATION")
                pm.getPackageInfo(pkg, flags)
            }
        }.getOrNull()

    private fun packageLongVersionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }

    private fun extractSigningCertSha256Set(info: PackageInfo): Set<String> {
        val digest = MessageDigest.getInstance("SHA-256")
        val rawSigs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = info.signingInfo ?: return emptySet()
            if (signingInfo.hasMultipleSigners()) {
                signingInfo.apkContentsSigners
            } else {
                signingInfo.signingCertificateHistory
            }
        } else {
            @Suppress("DEPRECATION")
            info.signatures
        } ?: return emptySet()

        return rawSigs.map { sig ->
            digest.reset()
            digest.digest(sig.toByteArray()).joinToString("") { "%02x".format(it) }
        }.toSet()
    }

    private fun sha256Hex(file: File): String = ApkDeltaPatcher.sha256Hex(file)
}
