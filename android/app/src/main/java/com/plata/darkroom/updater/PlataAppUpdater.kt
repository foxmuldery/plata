package com.plata.darkroom.updater

import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.plata.darkroom.BuildConfig
import com.plata.darkroom.HkRoute
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.math.BigInteger
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.Signature
import java.security.interfaces.ECPublicKey
import java.security.spec.ECFieldFp
import java.security.spec.X509EncodedKeySpec
import java.util.Base64
import java.util.UUID
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong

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
    val signerCertSha256: String = "",
    val notesI18n: Map<String, String> = emptyMap()
) {
    /**
     * 4-level localized release-notes lookup:
     * 1) Exact normalized BCP-47 match (e.g. zh-Hant, zh-Hans, ja)
     * 2) Primary language match (e.g. pt-BR -> pt, zh -> zh-Hans)
     * 3) English fallback (`en`)
     * 4) Legacy `notes` string fallback
     */
    fun localizedNotes(languageCode: String?): String {
        if (notesI18n.isEmpty()) return notes
        val normalizedMap = LinkedHashMap<String, String>(notesI18n.size)
        for ((k, v) in notesI18n) {
            val cleanVal = v.trim()
            if (cleanVal.isNotEmpty()) {
                normalizedMap[normalizeLocaleTag(k)] = cleanVal
            }
        }
        if (normalizedMap.isEmpty()) return notes

        val target = normalizeLocaleTag(languageCode)
        if (target.isNotEmpty()) {
            normalizedMap[target]?.let { return it }
            val primary = target.substringBefore('-')
            if (primary.isNotEmpty()) {
                normalizedMap[primary]?.let { return it }
                if (primary == "zh") {
                    normalizedMap["zh-hans"]?.let { return it }
                }
            }
        }
        normalizedMap["en"]?.let { return it }
        return notes
    }

    companion object {
        private fun normalizeLocaleTag(raw: String?): String {
            val cleaned = raw?.trim()?.replace('_', '-')?.lowercase() ?: return ""
            if (cleaned.isEmpty() || cleaned == "auto" || cleaned == "system") return ""
            return when {
                cleaned == "zh" || cleaned == "zh-cn" || cleaned == "zh-sg" || cleaned.startsWith("zh-hans") -> "zh-hans"
                cleaned == "zh-tw" || cleaned == "zh-hk" || cleaned == "zh-mo" || cleaned.startsWith("zh-hant") -> "zh-hant"
                cleaned == "in" -> "id"
                cleaned == "iw" -> "he"
                else -> cleaned
            }
        }
    }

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

data class SavedPartialInfo(
    val downloadedBytes: Long,
    val totalBytes: Long,
    val isDelta: Boolean
)

sealed class UpdateCheckResult {
    data class UpdateAvailable(val release: UpdateReleaseInfo) : UpdateCheckResult()
    data class UpToDate(val latestVersionName: String, val latestVersionCode: Int) : UpdateCheckResult()
    data class Error(val message: String) : UpdateCheckResult()
}

/**
 * Self-contained HTTPS OTA updater (direct distribution flavor only) backed by Volcengine TOS
 * Beijing direct origin (`foxlaoy-public-ota`), Cloudflare China proxy fallback, and GitHub Releases
 * (`foxmuldery/plata`), with ECDSA P-256 manifest signature verification, incremental binary delta
 * patches (`AG47BDP1`), fail-closed SHA-256 verification, strict HTTPS host + path allowlist on
 * every redirect hop, aggregate transfer deadline & byte cap, single-stream HTTP Range resume,
 * and PackageManager archive exact-version / non-debuggable / current-active-signer verification.
 */
object PlataAppUpdater {

    const val TOS_DIRECT_MANIFEST_URL =
        "https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/latest.json"
    const val TOS_DIRECT_PRO_MANIFEST_URL =
        "https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/pro/latest.json"
    private const val TOS_DIRECT_ASSET_PREFIX =
        "https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/"

    const val CHINA_DIRECT_MANIFEST_URL =
        "https://plata-diag.foxlaoy.com/ota/android/latest.json"
    const val CHINA_DIRECT_PRO_MANIFEST_URL =
        "https://plata-diag.foxlaoy.com/ota/android/pro/latest.json"
    private const val CHINA_DIRECT_APK_PREFIX =
        "https://plata-diag.foxlaoy.com/ota/android/apk/"
    private const val HK_APK_PREFIX = "https://download.hisscraft.com/ag47/ota/"
    private val HK_APK_PATH = Regex("""^/ag47/ota/android-v(\d+\.\d+\.\d+)-b(\d+)/Ag47-Android-v\1-Build\2\.apk$""")
    private const val GITHUB_DOWNLOAD_PREFIX =
        "https://github.com/foxmuldery/plata/releases/download/"

    const val MANIFEST_URL =
        "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json"
    const val PRO_MANIFEST_URL =
        "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-pro-latest.json"

    internal fun mutableManifestUrls(track: String = BuildConfig.OTA_TRACK): List<String> =
        if (track.equals("pro", ignoreCase = true)) {
            listOf(TOS_DIRECT_PRO_MANIFEST_URL, CHINA_DIRECT_PRO_MANIFEST_URL, PRO_MANIFEST_URL)
        } else {
            listOf(TOS_DIRECT_MANIFEST_URL, CHINA_DIRECT_MANIFEST_URL, MANIFEST_URL)
        }

    const val MAX_DOWNLOAD_BYTES: Long = 64L * 1024L * 1024L
    private const val MAX_MANIFEST_BYTES: Int = 256 * 1024
    private const val MAX_SIG_BYTES: Int = 4 * 1024
    private const val MAX_REDIRECT_HOPS: Int = 5
    private const val MAX_TOTAL_OPERATION_MS: Long = 360_000L
    private const val MAX_RESUME_ATTEMPTS_PER_URL: Int = 4
    private const val PARALLEL_CONNECTIONS: Int = 4
    private const val PARALLEL_CHUNK_BYTES: Long = 512L * 1024L
    private const val PARALLEL_MIN_FILE_BYTES: Long = 1024L * 1024L
    private const val STREAM_BUFFER_BYTES: Int = 128 * 1024
    private const val PARTIAL_RETENTION_MS: Long = 24L * 60L * 60L * 1000L
    private val CONTENT_RANGE_REGEX = Regex("^bytes\\s+(\\d+)-(\\d+)/(\\d+)$", RegexOption.IGNORE_CASE)

    internal data class ContentRangeInfo(
        val start: Long,
        val end: Long,
        val total: Long
    )

    internal fun parseContentRange(header: String?): ContentRangeInfo? {
        if (header.isNullOrBlank()) return null
        val m = CONTENT_RANGE_REGEX.matchEntire(header.trim()) ?: return null
        val start = m.groupValues[1].toLongOrNull() ?: return null
        val end = m.groupValues[2].toLongOrNull() ?: return null
        val total = m.groupValues[3].toLongOrNull() ?: return null
        if (start < 0L || end < start || total <= end || total > MAX_DOWNLOAD_BYTES) return null
        return ContentRangeInfo(start = start, end = end, total = total)
    }

    private val SHA256_REGEX = Regex("^[0-9a-fA-F]{64}$")
    // Volcengine TOS default endpoint serves .agdelta + manifest/sig publicly (forbids .apk without ICP CNAME).
    private val TOS_DIRECT_ASSET_PATH_RE =
        Regex("^/ag47/ota/android-(?:free-)?v[0-9]+\\.[0-9]+\\.[0-9]+-b[0-9]+/[A-Za-z0-9._-]+\\.agdelta$")
    private val TOS_DIRECT_VERSIONED_MANIFEST_RE =
        Regex("^/ag47/ota/android-(?:free-)?v[0-9]+\\.[0-9]+\\.[0-9]+-b[0-9]+/plata-android-(?:pro-)?latest\\.json(\\.sig)?$")
    private val CHINA_DIRECT_ASSET_PATH_RE =
        Regex("^/ota/android/apk/android-(?:free-)?v[0-9]+\\.[0-9]+\\.[0-9]+-b[0-9]+/[A-Za-z0-9._-]+\\.(apk|agdelta)$")
    private val CHINA_DIRECT_VERSIONED_MANIFEST_RE =
        Regex("^/ota/android/v/android-(?:free-)?v[0-9]+\\.[0-9]+\\.[0-9]+-b[0-9]+/(?:pro-)?manifest\\.json(\\.sig)?$")
    private val GITHUB_RELEASE_PATH_RE =
        Regex("^/foxmuldery/plata/releases/(latest/download/[A-Za-z0-9._-]+|download/android-(?:free-)?v[0-9]+\\.[0-9]+\\.[0-9]+-b[0-9]+/[A-Za-z0-9._-]+)$")
    private val GITHUB_CDN_ASSET_PATH_RE =
        Regex("^/(github-production-release-asset-[0-9a-fA-F]+/[A-Za-z0-9._/%-]+|[A-Za-z0-9._/%-]+\\.(apk|agdelta|json|sig))$")

    // Exact NIST P-256 (secp256r1 / prime256v1) domain parameters for strict curve enforcement
    private val P256_P = BigInteger("FFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFF", 16)
    private val P256_A = BigInteger("FFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFC", 16)
    private val P256_B = BigInteger("5AC635D8AA3A93E7B3EBBD55769886BC651D06B0CC53B0F63BCE3C3E27D2604B", 16)
    private val P256_ORDER = BigInteger("FFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551", 16)

    internal val TRUSTED_HOSTS: Set<String> = setOf(
        "download.hisscraft.com",
        "foxlaoy-public-ota.tos-cn-beijing.volces.com",
        "plata-diag.foxlaoy.com",
        "github.com",
        "objects.githubusercontent.com",
        "release-assets.githubusercontent.com"
    )

    internal fun isValidSha256(value: String?): Boolean =
        !value.isNullOrBlank() && SHA256_REGEX.matches(value.trim())

    /**
     * Validates HTTPS scheme, no userinfo, default port 443, trusted host allowlist, AND strict path
     * prefix constraints per host (preventing arbitrary repo/path fetches on github.com or proxy).
     */
    internal fun isTrustedUpdateUrl(rawUrl: String): Boolean {
        if (rawUrl.isBlank()) return false
        return runCatching {
            val url = URL(rawUrl.trim())
            if (!url.protocol.equals("https", ignoreCase = true)) return false
            if (!url.userInfo.isNullOrEmpty()) return false
            if (url.port != -1 && url.port != 443) return false
            val host = url.host.lowercase()
            if (host !in TRUSTED_HOSTS) return false
            val path = url.path ?: return false
            if (path.contains("..")) return false
            when (host) {
                "download.hisscraft.com" ->
                    url.query == null && url.ref == null && HK_APK_PATH.matches(path)
                "foxlaoy-public-ota.tos-cn-beijing.volces.com" ->
                    path == "/ag47/ota/latest.json" ||
                        path == "/ag47/ota/latest.json.sig" ||
                        path == "/ag47/ota/pro/latest.json" ||
                        path == "/ag47/ota/pro/latest.json.sig" ||
                        TOS_DIRECT_ASSET_PATH_RE.matches(path) ||
                        TOS_DIRECT_VERSIONED_MANIFEST_RE.matches(path)
                "plata-diag.foxlaoy.com" ->
                    path == "/ota/android/latest.json" ||
                        path == "/ota/android/latest.json.sig" ||
                        path == "/ota/android/pro/latest.json" ||
                        path == "/ota/android/pro/latest.json.sig" ||
                        CHINA_DIRECT_ASSET_PATH_RE.matches(path) ||
                        CHINA_DIRECT_VERSIONED_MANIFEST_RE.matches(path)
                "github.com" ->
                    GITHUB_RELEASE_PATH_RE.matches(path)
                "objects.githubusercontent.com",
                "release-assets.githubusercontent.com" ->
                    GITHUB_CDN_ASSET_PATH_RE.matches(path)
                else -> false
            }
        }.getOrDefault(false)
    }

    /**
     * Pure JCA `SHA256withECDSA` manifest signature verification enforcing strict NIST P-256
     * (`secp256r1` / `prime256v1`) domain parameters on the decoded X.509 SPKI public key.
     */
    internal fun verifyManifestSignature(
        manifestBytes: ByteArray,
        signatureB64: String,
        publicKeySpkiB64: String
    ): Boolean {
        val cleanSig = signatureB64.trim()
        val cleanPub = publicKeySpkiB64.trim()
        if (manifestBytes.isEmpty() || cleanSig.isBlank() || cleanPub.isBlank()) return false
        return runCatching {
            val pubBytes = Base64.getDecoder().decode(cleanPub)
            val sigBytes = Base64.getDecoder().decode(cleanSig)
            val keySpec = X509EncodedKeySpec(pubBytes)
            val rawKey = KeyFactory.getInstance("EC").generatePublic(keySpec)
            val ecKey = rawKey as? ECPublicKey ?: return false
            val params = ecKey.params ?: return false
            val field = params.curve.field as? ECFieldFp ?: return false
            // Strictly enforce NIST P-256 (reject P-384, P-521, secp256k1, or arbitrary curves)
            if (field.fieldSize != 256 ||
                field.p != P256_P ||
                params.curve.a != P256_A ||
                params.curve.b != P256_B ||
                params.order != P256_ORDER ||
                params.cofactor != 1
            ) {
                return false
            }
            val verifier = Signature.getInstance("SHA256withECDSA")
            verifier.initVerify(ecKey)
            verifier.update(manifestBytes)
            verifier.verify(sigBytes)
        }.getOrDefault(false)
    }

    internal fun buildDownloadCandidates(
        rawAssetUrl: String, route: HkRoute = HkRoute.OFF
    ): List<String> {
        val candidates = LinkedHashSet<String>()
        val tail = when {
            rawAssetUrl.startsWith(HK_APK_PREFIX) && isTrustedUpdateUrl(rawAssetUrl) ->
                rawAssetUrl.removePrefix(HK_APK_PREFIX)
            rawAssetUrl.startsWith(TOS_DIRECT_ASSET_PREFIX) -> rawAssetUrl.removePrefix(TOS_DIRECT_ASSET_PREFIX)
            rawAssetUrl.startsWith(CHINA_DIRECT_APK_PREFIX) -> rawAssetUrl.removePrefix(CHINA_DIRECT_APK_PREFIX)
            rawAssetUrl.startsWith(GITHUB_DOWNLOAD_PREFIX) -> rawAssetUrl.removePrefix(GITHUB_DOWNLOAD_PREFIX)
            else -> null
        }
        if (tail != null) {
            val tosUrl = TOS_DIRECT_ASSET_PREFIX + tail
            val cfUrl = CHINA_DIRECT_APK_PREFIX + tail
            val ghUrl = GITHUB_DOWNLOAD_PREFIX + tail
            if (isTrustedUpdateUrl(tosUrl)) candidates.add(tosUrl)
            if (isTrustedUpdateUrl(cfUrl)) candidates.add(cfUrl)
            if (isTrustedUpdateUrl(ghUrl)) candidates.add(ghUrl)
            // Deltas remain on TOS. Mirror only canonical production APKs.
            val hk = HK_APK_PREFIX + tail
            if (isTrustedUpdateUrl(hk)) return route.order(hk, candidates.toList())
        } else if (isTrustedUpdateUrl(rawAssetUrl)) {
            candidates.add(rawAssetUrl)
        }
        return candidates.toList()
    }

    suspend fun checkForUpdate(currentVersionCode: Int): UpdateCheckResult = withContext(Dispatchers.IO) {
        if (!BuildConfig.ENABLE_SELF_UPDATER) {
            return@withContext UpdateCheckResult.Error("当前分发渠道不支持应用内更新")
        }
        val budgetMs = 25_000L
        val deadlineMs = System.currentTimeMillis() + budgetMs
        val manifest = runCatching {
            withTimeout(budgetMs) {
                fetchManifestWithFallback(deadlineMs)
            }
        }.getOrNull()
            ?: return@withContext UpdateCheckResult.Error("无法获取已验证的更新清单，请检查网络后重试")

        if (manifest.versionCode > currentVersionCode) {
            UpdateCheckResult.UpdateAvailable(manifest)
        } else {
            UpdateCheckResult.UpToDate(manifest.versionName, manifest.versionCode)
        }
    }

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

    fun getSavedPartialInfo(
        context: Context,
        release: UpdateReleaseInfo,
        currentVersionCode: Int
    ): SavedPartialInfo? {
        if (!BuildConfig.ENABLE_SELF_UPDATER || !isValidSha256(release.sha256)) return null
        val targetShaPrefix = release.sha256.trim().lowercase().take(16)
        val partialDir = File(File(context.cacheDir, "updates"), "part-$targetShaPrefix")
        if (!partialDir.exists()) return null
        val delta = release.deltaFor(currentVersionCode)
        if (delta != null) {
            val patchPart = File(partialDir, "delta-${delta.patchSha256.trim().lowercase().take(16)}.agdelta.part")
            val len = savedBytesForTarget(patchPart)
            if (len in 1L..delta.patchSizeBytes) {
                return SavedPartialInfo(downloadedBytes = len, totalBytes = delta.patchSizeBytes, isDelta = true)
            }
        }
        val fullPart = File(partialDir, "full-$targetShaPrefix.apk.part")
        val fullLen = savedBytesForTarget(fullPart)
        if (fullLen > 0L && (release.sizeBytes <= 0L || fullLen <= release.sizeBytes)) {
            return SavedPartialInfo(downloadedBytes = fullLen, totalBytes = release.sizeBytes, isDelta = false)
        }
        return null
    }

    private fun savedBytesForTarget(partFile: File): Long {
        val singleLen = if (partFile.exists()) partFile.length() else 0L
        val chunksDir = File(partFile.parentFile, "${partFile.name}.chunks")
        var chunkTotal = 0L
        if (chunksDir.exists() && chunksDir.isDirectory) {
            chunksDir.listFiles()?.forEach { f ->
                if (f.isFile && f.name.endsWith(".bin")) {
                    chunkTotal += f.length()
                }
            }
        }
        return maxOf(singleLen, chunkTotal)
    }

    internal fun formatSpeedLabel(bytesPerSec: Double): String {
        if (!bytesPerSec.isFinite() || bytesPerSec <= 0.0) return ""
        return if (bytesPerSec >= 1024.0 * 1024.0) {
            String.format(java.util.Locale.US, "%.1f MB/s", bytesPerSec / (1024.0 * 1024.0))
        } else {
            String.format(java.util.Locale.US, "%.0f KB/s", bytesPerSec / 1024.0)
        }
    }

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

        val deadlineMs = System.currentTimeMillis() + MAX_TOTAL_OPERATION_MS
        val updatesRoot = File(context.cacheDir, "updates").apply { if (!exists()) mkdirs() }
        val targetShaPrefix = release.sha256.trim().lowercase().take(16)
        val partialDir = File(updatesRoot, "part-$targetShaPrefix").apply { mkdirs() }
        cleanupStaleUpdateDirs(updatesRoot, preserveDirName = partialDir.name)

        val sessionDir = File(updatesRoot, "session-${UUID.randomUUID()}").apply { mkdirs() }
        val targetFile = File(sessionDir, "update.apk")
        val rebuiltTempFile = File(sessionDir, "rebuilt.apk.tmp")
        val fullPartFile = File(partialDir, "full-$targetShaPrefix.apk.part")

        try {
            // 1) Fast Path: Incremental Binary Delta Patch (~1-4 MB) with HTTP Range Resume
            val delta = runCatching { findEligibleDelta(context, release, currentVersionCode) }.getOrNull()
            if (delta != null) {
                val baseFile = File(context.applicationInfo.sourceDir)
                val patchPartFile = File(
                    partialDir,
                    "delta-${delta.patchSha256.trim().lowercase().take(16)}.agdelta.part"
                )
                val deltaOutcome = try {
                    val mb = String.format(java.util.Locale.US, "%.1f", delta.patchSizeBytes / (1024.0 * 1024.0))
                    val existingPatchBytes = if (patchPartFile.exists()) patchPartFile.length() else 0L
                    if (existingPatchBytes in 1L until delta.patchSizeBytes) {
                        val doneMb = String.format(java.util.Locale.US, "%.1f", existingPatchBytes / (1024.0 * 1024.0))
                        onStageText?.invoke("断点续传增量补丁 ($doneMb / $mb MB)...")
                    } else {
                        onStageText?.invoke("正在下载增量补丁 ($mb MB)...")
                    }
                    var downloaded = false
                    var lastDeltaErr: Throwable? = null
                    val patchCandidates = buildDownloadCandidates(delta.patchUrl)
                    if (patchCandidates.isEmpty()) error("增量补丁地址不在受信任路径白名单内")

                    for (candidateUrl in patchCandidates) {
                        currentCoroutineContext().ensureActive()
                        try {
                            downloadFileResumable(
                                urlStr = candidateUrl,
                                dest = patchPartFile,
                                fallbackLength = delta.patchSizeBytes,
                                deadlineMs = deadlineMs,
                                onProgress = { p -> onProgress((p * 0.78f).coerceIn(0f, 0.78f)) },
                                onStageText = onStageText,
                                stageLabel = "增量补丁"
                            )
                            val actualPatchSha = sha256Hex(patchPartFile)
                            if (!actualPatchSha.equals(delta.patchSha256.trim(), ignoreCase = true)) {
                                // Only delete partial on proven SHA-256 corruption, never on network drop
                                patchPartFile.delete()
                                error("增量补丁 SHA-256 校验失败")
                            }
                            downloaded = true
                            break
                        } catch (ce: CancellationException) {
                            throw ce
                        } catch (t: Throwable) {
                            // Keep patchPartFile intact so the next mirror/retry resumes from received bytes!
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
                        patchFile = patchPartFile,
                        outApk = rebuiltTempFile,
                        expectedTargetSha256 = release.sha256,
                        maxOutputBytes = MAX_DOWNLOAD_BYTES
                    ) { patchProg ->
                        onProgress((0.78f + patchProg * 0.22f).coerceIn(0.78f, 1f))
                    }
                    patchPartFile.delete()

                    val rebuiltSha = sha256Hex(rebuiltTempFile)
                    if (!rebuiltSha.equals(release.sha256.trim(), ignoreCase = true)) {
                        rebuiltTempFile.delete()
                        error("合成安装包 SHA-256 校验失败")
                    }
                    verifyApkArchive(
                        context = context,
                        apkFile = rebuiltTempFile,
                        expectedVersionCode = release.versionCode.toLong(),
                        expectedSignerCertSha256 = release.signerCertSha256.takeIf { isValidSha256(it) }
                    ).getOrThrow()

                    moveAtomically(rebuiltTempFile, targetFile)
                    partialDir.deleteRecursively()
                    UpdateDownloadOutcome(
                        apkFile = targetFile,
                        usedDelta = true,
                        downloadedBytes = delta.patchSizeBytes,
                        fullApkBytes = release.sizeBytes.takeIf { it > 0L } ?: targetFile.length()
                    )
                } catch (ce: CancellationException) {
                    // Preserve partialDir for future resume; only remove ephemeral sessionDir
                    sessionDir.deleteRecursively()
                    throw ce
                } catch (_: Throwable) {
                    // Preserve patchPartFile for resume; only remove temporary rebuilt output
                    rebuiltTempFile.delete()
                    null
                }

                if (deltaOutcome != null) {
                    return@withContext Result.success(deltaOutcome)
                }
                onStageText?.invoke("增量通道暂未完成，自动切换全量包（支持断点续传）...")
            }

            // 2) Guaranteed Fallback: Full Signed APK Download with Persistent HTTP Range Resume
            var lastError: Throwable? = null
            val candidates = buildDownloadCandidates(release.apkUrl, HkRoute.forRequest())
            if (candidates.isEmpty()) {
                sessionDir.deleteRecursively()
                return@withContext Result.failure(IllegalArgumentException("安装包地址不在受信任路径白名单内"))
            }

            for (candidateUrl in candidates) {
                currentCoroutineContext().ensureActive()
                try {
                    downloadFileResumable(
                        urlStr = candidateUrl,
                        dest = fullPartFile,
                        fallbackLength = release.sizeBytes,
                        deadlineMs = deadlineMs,
                        onProgress = onProgress,
                        onStageText = onStageText,
                        stageLabel = "安装包"
                    )
                    val actualHash = sha256Hex(fullPartFile)
                    if (!actualHash.equals(release.sha256.trim(), ignoreCase = true)) {
                        fullPartFile.delete()
                        error("安装包 SHA-256 校验失败，已拒绝安装")
                    }
                    verifyApkArchive(
                        context = context,
                        apkFile = fullPartFile,
                        expectedVersionCode = release.versionCode.toLong(),
                        expectedSignerCertSha256 = release.signerCertSha256.takeIf { isValidSha256(it) }
                    ).getOrThrow()

                    moveAtomically(fullPartFile, targetFile)
                    partialDir.deleteRecursively()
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
                    // Keep fullPartFile intact so fallback mirror or user retry resumes seamlessly!
                    lastError = t
                }
            }
            sessionDir.deleteRecursively()
            Result.failure(lastError ?: IllegalStateException("APK 下载失败（已保留断点进度，重试可续传）"))
        } catch (ce: CancellationException) {
            sessionDir.deleteRecursively()
            throw ce
        }
    }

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
     * Pure deterministic archive metadata verification helper (unit-testable on JVM).
     * Enforces: exact packageName match, EXACT manifest versionCode match, no downgrade,
     * non-debuggable check (when [rejectDebuggable] is true), and EXACT active-signer digest match.
     */
    internal fun verifyArchiveMetadata(
        expectedPackageName: String,
        archivePackageName: String?,
        archiveVersionCode: Long,
        installedVersionCode: Long,
        expectedVersionCode: Long,
        isArchiveDebuggable: Boolean,
        rejectDebuggable: Boolean,
        archiveActiveSigners: Set<String>,
        installedActiveSigners: Set<String>,
        expectedSignerCertSha256: String? = null
    ): Result<Unit> = runCatching {
        if (archivePackageName != expectedPackageName) {
            error("安装包包名不匹配：期望 $expectedPackageName，实际 $archivePackageName")
        }
        if (rejectDebuggable && isArchiveDebuggable) {
            error("拒绝安装可调试包 (FLAG_DEBUGGABLE)")
        }
        if (expectedVersionCode > 0L && archiveVersionCode != expectedVersionCode) {
            error("安装包版本号 ($archiveVersionCode) 与清单精确版本 ($expectedVersionCode) 不一致")
        }
        if (archiveVersionCode < installedVersionCode) {
            error("拒绝降级安装：安装包版本 ($archiveVersionCode) 低于当前版本 ($installedVersionCode)")
        }
        if (archiveActiveSigners.isEmpty()) {
            error("安装包缺少有效当前签名证书")
        }
        if (installedActiveSigners.isEmpty()) {
            error("无法获取当前应用签名证书摘要")
        }
        // Require EXACT match of active signer set (no legacy history-only intersection!)
        if (archiveActiveSigners != installedActiveSigners) {
            error("安装包当前签名证书与已安装应用不一致，已拒绝安装")
        }
        if (!expectedSignerCertSha256.isNullOrBlank()) {
            val expectedNorm = expectedSignerCertSha256.trim().lowercase()
            if (expectedNorm !in archiveActiveSigners) {
                error("安装包签名证书与清单声明摘要不一致")
            }
        }
    }

    /**
     * Verifies [apkFile] package name, exact versionCode, non-debuggable flag, and CURRENT active
     * signing certificate against the installed app BEFORE invoking the Android package installer.
     */
    fun verifyApkArchive(
        context: Context,
        apkFile: File,
        expectedVersionCode: Long = 0L,
        expectedSignerCertSha256: String? = null,
        rejectDebuggable: Boolean = !BuildConfig.DEBUG
    ): Result<Unit> = runCatching {
        if (!apkFile.exists() || !apkFile.isFile || apkFile.length() <= 0L) {
            error("安装包文件不存在或为空")
        }
        val pm = context.packageManager
        val flags = signingPackageFlags()
        @Suppress("DEPRECATION")
        val archiveInfo: PackageInfo = pm.getPackageArchiveInfo(apkFile.absolutePath, flags)
            ?: error("无法解析安装包元数据或签名信息")
        val installedInfo = getInstalledPackageInfo(pm, context.packageName, flags)
            ?: error("无法读取当前已安装应用签名信息")

        val isDebuggable = ((archiveInfo.applicationInfo?.flags ?: 0) and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        verifyArchiveMetadata(
            expectedPackageName = context.packageName,
            archivePackageName = archiveInfo.packageName,
            archiveVersionCode = packageLongVersionCode(archiveInfo),
            installedVersionCode = packageLongVersionCode(installedInfo),
            expectedVersionCode = expectedVersionCode,
            isArchiveDebuggable = isDebuggable,
            rejectDebuggable = rejectDebuggable,
            archiveActiveSigners = extractActiveSignerSha256Set(archiveInfo),
            installedActiveSigners = extractActiveSignerSha256Set(installedInfo),
            expectedSignerCertSha256 = expectedSignerCertSha256
        ).getOrThrow()
    }

    fun launchApkInstaller(
        context: Context,
        apkFile: File,
        expectedVersionCode: Long = 0L,
        expectedSignerCertSha256: String? = null
    ): Result<Unit> = runCatching {
        if (!BuildConfig.ENABLE_SELF_UPDATER) {
            error("当前分发渠道已禁用应用内安装")
        }
        verifyApkArchive(
            context = context,
            apkFile = apkFile,
            expectedVersionCode = expectedVersionCode,
            expectedSignerCertSha256 = expectedSignerCertSha256
        ).getOrThrow()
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
        signerCertSha256: String = "",
        channel: String = "",
        expectedTrack: String = "",
        notesI18n: Map<String, String> = emptyMap()
    ): UpdateReleaseInfo? {
        val name = versionName.trim()
        val url = apkUrl.trim()
        val sha = sha256.trim().lowercase()
        val signerCert = signerCertSha256.trim().lowercase()
        val normChannel = channel.trim().lowercase()

        if (expectedTrack.equals("pro", ignoreCase = true) && normChannel != "production-pro") {
            return null
        }
        if (expectedTrack.equals("free", ignoreCase = true) && normChannel.isNotEmpty() && normChannel != "production") {
            return null
        }

        if (versionCode <= 0 || name.isBlank() || !isTrustedUpdateUrl(url) || !isValidSha256(sha)) {
            return null
        }
        if (sizeBytes < 0L || sizeBytes > MAX_DOWNLOAD_BYTES) {
            return null
        }
        val tagBuildCode = extractReleaseTag(url)?.let { extractReleaseBuildCode(it) }
        if (tagBuildCode != null && versionCode != tagBuildCode) {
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
            signerCertSha256 = if (isValidSha256(signerCert)) signerCert else "",
            notesI18n = notesI18n
        )
    }

    internal fun parseManifestJson(raw: String, expectedTrack: String = BuildConfig.OTA_TRACK): UpdateReleaseInfo? = runCatching {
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
        val notesI18n = linkedMapOf<String, String>()
        val i18nObj = obj.optJSONObject("notesI18n")
            ?: obj.optJSONObject("notes_i18n")
            ?: obj.optJSONObject("releaseNotesI18n")
        if (i18nObj != null) {
            val keys = i18nObj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                val v = i18nObj.optString(k, "").trim()
                if (k.isNotBlank() && v.isNotEmpty()) {
                    notesI18n[k.trim()] = v
                }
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
            signerCertSha256 = obj.optString("signerCertSha256", ""),
            channel = obj.optString("channel", ""),
            expectedTrack = expectedTrack,
            notesI18n = notesI18n
        )
    }.getOrNull()

    private val releaseTagRegex = Regex("""/(?:releases/download|ota/android/apk|ag47/ota)/(android-[A-Za-z0-9._-]+)/""")
    private val releaseTagBuildCodeRegex = Regex("""-b(\d+)$""")

    internal fun extractReleaseTag(apkUrl: String): String? =
        releaseTagRegex.find(apkUrl)?.groupValues?.getOrNull(1)

    internal fun extractReleaseBuildCode(tag: String): Int? =
        releaseTagBuildCodeRegex.find(tag)?.groupValues?.getOrNull(1)?.toIntOrNull()

    internal fun matchesReleaseTagVersion(info: UpdateReleaseInfo, expectedTag: String): Boolean {
        val apkTag = extractReleaseTag(info.apkUrl) ?: return false
        if (apkTag != expectedTag) return false
        val tagBuildCode = extractReleaseBuildCode(expectedTag)
        if (tagBuildCode != null && info.versionCode != tagBuildCode) return false
        return true
    }

    internal fun buildImmutableManifestUrls(tag: String, track: String = "free"): List<String> =
        if (track.equals("pro", ignoreCase = true)) {
            listOf(
                "https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/$tag/plata-android-pro-latest.json",
                "https://plata-diag.foxlaoy.com/ota/android/v/$tag/pro-manifest.json",
                "https://github.com/foxmuldery/plata/releases/download/$tag/plata-android-pro-latest.json"
            )
        } else {
            listOf(
                "https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/$tag/plata-android-latest.json",
                "https://plata-diag.foxlaoy.com/ota/android/v/$tag/manifest.json",
                "https://github.com/foxmuldery/plata/releases/download/$tag/plata-android-latest.json"
            )
        }

    internal fun selectHighestVerifiedManifest(
        pubKeyB64: String,
        requireSignature: Boolean,
        track: String = "free",
        parseManifest: (String) -> UpdateReleaseInfo? = { raw -> parseManifestJson(raw, expectedTrack = track) },
        fetchBytes: (url: String, maxBytes: Int) -> ByteArray?
    ): UpdateReleaseInfo? {
        if (requireSignature && pubKeyB64.isBlank()) {
            // Release builds MUST have a pinned ECDSA P-256 public key compiled in; fail closed.
            return null
        }

        // Step 1: Discover ALL candidate tags across all mutable latest sources BEFORE deciding.
        // Never early-return a verified older latest (e.g. b49) while a newer tag (e.g. b50) was discovered!
        val discoveredTags = LinkedHashMap<String, Int>()
        var bestVerified: UpdateReleaseInfo? = null

        for (manifestUrl in mutableManifestUrls(track)) {
            val manifestBytes = fetchBytes(manifestUrl, MAX_MANIFEST_BYTES) ?: continue
            val preliminary = parseManifest(manifestBytes.toString(Charsets.UTF_8)) ?: continue
            val preliminaryTag = extractReleaseTag(preliminary.apkUrl)
            val tagConsistent = preliminaryTag == null || matchesReleaseTagVersion(preliminary, preliminaryTag)
            if (!tagConsistent) continue
            if (preliminaryTag != null) {
                val prev = discoveredTags[preliminaryTag] ?: 0
                if (preliminary.versionCode > prev) discoveredTags[preliminaryTag] = preliminary.versionCode
            }

            val isVerified = if (!requireSignature) {
                true
            } else {
                val sigBytes = fetchBytes("$manifestUrl.sig", MAX_SIG_BYTES)
                sigBytes != null && verifyManifestSignature(
                    manifestBytes,
                    sigBytes.toString(Charsets.UTF_8).trim(),
                    pubKeyB64
                )
            }
            if (isVerified) {
                val currentBest = bestVerified
                if (currentBest == null || preliminary.versionCode > currentBest.versionCode) {
                    bestVerified = preliminary
                }
            }
        }

        // Step 2: Sort all discovered tags descending by versionCode and verify immutable version-bound
        // (manifest, .sig) pairs FIRST for any tag strictly newer than `bestVerified`.
        // Bind the signed manifest's own `versionCode` to both the release tag AND monotonic non-downgrade
        // against `bestVerified` so a misconfigured lower-version signed manifest can NEVER override a higher one.
        val initialBestCode = bestVerified?.versionCode ?: 0
        val tagsToVerify = discoveredTags.entries
            .sortedByDescending { it.value }
            .filter { it.value > initialBestCode }

        for ((tag, discoveredCode) in tagsToVerify) {
            if (discoveredCode <= (bestVerified?.versionCode ?: 0)) {
                break
            }
            for (versionedUrl in buildImmutableManifestUrls(tag, track)) {
                val manifestBytes = fetchBytes(versionedUrl, MAX_MANIFEST_BYTES) ?: continue
                if (requireSignature) {
                    val sigBytes = fetchBytes("$versionedUrl.sig", MAX_SIG_BYTES) ?: continue
                    if (!verifyManifestSignature(manifestBytes, sigBytes.toString(Charsets.UTF_8).trim(), pubKeyB64)) {
                        continue
                    }
                }
                val parsed = parseManifest(manifestBytes.toString(Charsets.UTF_8)) ?: continue
                if (!matchesReleaseTagVersion(parsed, tag)) {
                    continue
                }
                if (parsed.versionCode > (bestVerified?.versionCode ?: 0)) {
                    bestVerified = parsed
                    if (parsed.versionCode >= discoveredCode) {
                        return bestVerified
                    }
                }
            }
        }

        // Step 3: Return the highest verified manifest across mutable and immutable sources.
        return bestVerified
    }

    private fun fetchManifestWithFallback(deadlineMs: Long): UpdateReleaseInfo? {
        val pubKeyB64 = BuildConfig.OTA_MANIFEST_PUBKEY_B64.trim()
        val requireSignature = !BuildConfig.DEBUG || pubKeyB64.isNotBlank()
        val track = BuildConfig.OTA_TRACK.ifBlank { "free" }
        return selectHighestVerifiedManifest(
            pubKeyB64 = pubKeyB64,
            requireSignature = requireSignature,
            track = track
        ) { url, maxBytes ->
            if (System.currentTimeMillis() >= deadlineMs) null
            else httpGetBytes(url, maxBytes, deadlineMs)
        }
    }

    private fun httpGetBytes(urlStr: String, maxBytes: Int, deadlineMs: Long): ByteArray? = runCatching {
        val conn = openFollowedConnection(urlStr, deadlineMs)
        try {
            if (conn.responseCode in 200..299) {
                val contentLen = conn.contentLengthLong
                if (contentLen > maxBytes) error("Response too large: $contentLen")
                conn.inputStream.use { input ->
                    val out = ByteArrayOutputStream()
                    val buf = ByteArray(8 * 1024)
                    var total = 0
                    while (true) {
                        if (System.currentTimeMillis() > deadlineMs) error("Aggregate OTA deadline exceeded")
                        val read = input.read(buf)
                        if (read <= 0) break
                        total += read
                        if (total > maxBytes) error("Response exceeded $maxBytes bytes")
                        out.write(buf, 0, read)
                    }
                    out.toByteArray()
                }
            } else {
                null
            }
        } finally {
            conn.disconnect()
        }
    }.getOrNull()

    /**
     * High-throughput 4-way parallel 512 KB Range `206` chunked downloader with persistent
     * per-chunk resume (survives network drops, pauses, and mirror switchovers) and automatic
     * fallback to sequential [downloadFileResumable] when the server does not support Range `206`.
     */
    internal suspend fun downloadFileFastResumable(
        urlStr: String,
        dest: File,
        fallbackLength: Long,
        deadlineMs: Long,
        onProgress: (Float) -> Unit,
        onStageText: ((String) -> Unit)? = null,
        stageLabel: String = "安装包",
        enforceTrustedUrl: Boolean = true,
        parallelConnections: Int = PARALLEL_CONNECTIONS,
        chunkSizeBytes: Long = PARALLEL_CHUNK_BYTES,
        minParallelFileBytes: Long = PARALLEL_MIN_FILE_BYTES
    ) {
        if (fallbackLength > 0L && dest.exists() && dest.length() == fallbackLength) {
            onProgress(1f)
            return
        }
        val useParallel = fallbackLength in minParallelFileBytes..MAX_DOWNLOAD_BYTES && parallelConnections > 1
        if (!useParallel) {
            downloadFileResumable(
                urlStr = urlStr,
                dest = dest,
                fallbackLength = fallbackLength,
                deadlineMs = deadlineMs,
                onProgress = onProgress,
                onStageText = onStageText,
                stageLabel = stageLabel,
                enforceTrustedUrl = enforceTrustedUrl
            )
            return
        }

        val chunksDir = File(dest.parentFile, "${dest.name}.chunks").apply { if (!exists()) mkdirs() }
        val chunkCount = ((fallbackLength + chunkSizeBytes - 1L) / chunkSizeBytes).toInt()
        val ranges = Array(chunkCount) { idx ->
            val start = idx.toLong() * chunkSizeBytes
            val end = minOf(start + chunkSizeBytes - 1L, fallbackLength - 1L)
            start to end
        }

        fun chunkFile(idx: Int): File = File(chunksDir, String.format(java.util.Locale.US, "chunk-%04d.bin", idx))

        // Count already-completed valid chunks from prior sessions (zero wasted re-downloads!)
        var initialDoneBytes = 0L
        val pendingIndices = ArrayList<Int>(chunkCount)
        for (idx in 0 until chunkCount) {
            val (s, e) = ranges[idx]
            val expectedLen = e - s + 1L
            val f = chunkFile(idx)
            if (f.exists() && f.length() == expectedLen) {
                initialDoneBytes += expectedLen
            } else {
                if (f.exists()) f.delete()
                pendingIndices.add(idx)
            }
        }

        if (pendingIndices.isEmpty()) {
            assembleChunksIntoDest(chunksDir, chunkCount, dest, fallbackLength)
            onProgress(1f)
            return
        }

        val totalDownloaded = AtomicLong(initialDoneBytes)
        val sessionBytes = AtomicLong(0L)
        val startWallMs = System.currentTimeMillis()
        val lastUiUpdateMs = AtomicLong(0L)
        val totalMb = String.format(java.util.Locale.US, "%.1f", fallbackLength / (1024.0 * 1024.0))

        fun emitProgressAndSpeed(force: Boolean = false) {
            val done = totalDownloaded.get().coerceIn(0L, fallbackLength)
            onProgress((done.toFloat() / fallbackLength.toFloat()).coerceIn(0f, 0.99f))
            val nowMs = System.currentTimeMillis()
            val prev = lastUiUpdateMs.get()
            if (force || nowMs - prev >= 350L) {
                if (lastUiUpdateMs.compareAndSet(prev, nowMs)) {
                    val elapsedSec = ((nowMs - startWallMs).coerceAtLeast(250L)) / 1000.0
                    val speed = formatSpeedLabel(sessionBytes.get() / elapsedSec)
                    val doneMb = String.format(java.util.Locale.US, "%.1f", done / (1024.0 * 1024.0))
                    val prefix = if (initialDoneBytes > 0L) "断点续传" else "并发加速下载"
                    val speedSuffix = if (speed.isNotEmpty()) " · $speed" else ""
                    onStageText?.invoke("${prefix}${stageLabel} ($doneMb / $totalMb MB$speedSuffix)")
                }
            }
        }

        emitProgressAndSpeed(force = true)

        // Probe first pending chunk to verify server supports bounded Range 206; if server returns 200 OK, fall back cleanly!
        val firstIdx = pendingIndices.first()
        val firstSupported206 = downloadSingleChunk(
            urlStr = urlStr,
            start = ranges[firstIdx].first,
            end = ranges[firstIdx].second,
            expectedTotal = fallbackLength,
            outFile = chunkFile(firstIdx),
            deadlineMs = deadlineMs,
            enforceTrustedUrl = enforceTrustedUrl,
            onBytesDelta = { delta ->
                totalDownloaded.addAndGet(delta)
                sessionBytes.addAndGet(delta)
                emitProgressAndSpeed()
            }
        )
        if (!firstSupported206) {
            chunksDir.deleteRecursively()
            downloadFileResumable(
                urlStr = urlStr,
                dest = dest,
                fallbackLength = fallbackLength,
                deadlineMs = deadlineMs,
                onProgress = onProgress,
                onStageText = onStageText,
                stageLabel = stageLabel,
                enforceTrustedUrl = enforceTrustedUrl
            )
            return
        }

        val remaining = pendingIndices.drop(1)
        if (remaining.isNotEmpty()) {
            val cursor = AtomicInteger(0)
            val workers = minOf(parallelConnections, remaining.size)
            coroutineScope {
                List(workers) {
                    async(Dispatchers.IO) {
                        while (true) {
                            currentCoroutineContext().ensureActive()
                            val pos = cursor.getAndIncrement()
                            if (pos >= remaining.size) break
                            val idx = remaining[pos]
                            val (s, e) = ranges[idx]
                            var ok = false
                            var lastErr: Throwable? = null
                            repeat(3) { attempt ->
                                currentCoroutineContext().ensureActive()
                                if (ok) return@repeat
                                try {
                                    val supported = downloadSingleChunk(
                                        urlStr = urlStr,
                                        start = s,
                                        end = e,
                                        expectedTotal = fallbackLength,
                                        outFile = chunkFile(idx),
                                        deadlineMs = deadlineMs,
                                        enforceTrustedUrl = enforceTrustedUrl,
                                        onBytesDelta = { delta ->
                                            totalDownloaded.addAndGet(delta)
                                            sessionBytes.addAndGet(delta)
                                            emitProgressAndSpeed()
                                        }
                                    )
                                    if (!supported) error("服务端中途降级为非 Range 响应")
                                    ok = true
                                } catch (ce: CancellationException) {
                                    throw ce
                                } catch (t: Throwable) {
                                    lastErr = t
                                    if (attempt < 2) delay(350L * (attempt + 1))
                                }
                            }
                            if (!ok) {
                                throw (lastErr ?: IllegalStateException("分片 #$idx 下载失败"))
                            }
                        }
                    }
                }.awaitAll()
            }
        }

        emitProgressAndSpeed(force = true)
        assembleChunksIntoDest(chunksDir, chunkCount, dest, fallbackLength)
        onProgress(1f)
    }

    /**
     * Downloads a single bounded Range `[start, end]` chunk atomically.
     * Returns `true` if server honored HTTP `206`, or `false` if server returned `200 OK` (no Range support).
     */
    private suspend fun downloadSingleChunk(
        urlStr: String,
        start: Long,
        end: Long,
        expectedTotal: Long,
        outFile: File,
        deadlineMs: Long,
        enforceTrustedUrl: Boolean,
        onBytesDelta: (Long) -> Unit
    ): Boolean {
        val expectedLen = end - start + 1L
        val tmpFile = File(outFile.parentFile, "${outFile.name}.tmp")
        var accounted = 0L
        var conn: HttpURLConnection? = null
        try {
            conn = openFollowedConnection(
                urlStr = urlStr,
                deadlineMs = deadlineMs,
                rangeStartBytes = start,
                rangeEndBytes = end,
                enforceTrustedUrl = enforceTrustedUrl
            )
            val code = conn.responseCode
            if (code == 200) {
                return false
            }
            if (code != 206) {
                error("分片请求返回 HTTP $code")
            }
            val cr = parseContentRange(conn.getHeaderField("Content-Range"))
                ?: error("分片响应缺少有效 Content-Range")
            if (cr.start != start || cr.end != end || cr.total != expectedTotal) {
                error("分片区间不匹配 (${cr.start}-${cr.end}/${cr.total} != $start-$end/$expectedTotal)")
            }
            val buf = ByteArray(STREAM_BUFFER_BYTES)
            var copied = 0L
            conn.inputStream.use { input ->
                FileOutputStream(tmpFile, false).use { output ->
                    while (true) {
                        currentCoroutineContext().ensureActive()
                        val remMs = deadlineMs - System.currentTimeMillis()
                        if (remMs <= 0L) error("下载总耗时超出安全上限（已保留完成分片，重试自动续传）")
                        conn.readTimeout = minOf(20_000, remMs.toInt()).coerceAtLeast(1_000)
                        val n = input.read(buf)
                        if (n <= 0) break
                        copied += n
                        if (copied > expectedLen) {
                            error("分片返回字节超出请求范围 ($copied > $expectedLen)")
                        }
                        output.write(buf, 0, n)
                        accounted += n
                        onBytesDelta(n.toLong())
                    }
                    output.flush()
                }
            }
            if (copied != expectedLen) {
                error("分片连接提前中断 ($copied / $expectedLen B)")
            }
            moveAtomically(tmpFile, outFile)
            return true
        } catch (t: Throwable) {
            tmpFile.delete()
            if (accounted > 0L) {
                onBytesDelta(-accounted)
            }
            throw t
        } finally {
            conn?.disconnect()
        }
    }

    private fun assembleChunksIntoDest(chunksDir: File, chunkCount: Int, dest: File, expectedTotal: Long) {
        val tmpDest = File(dest.parentFile, "${dest.name}.assemble.tmp")
        val buf = ByteArray(STREAM_BUFFER_BYTES)
        var written = 0L
        try {
            FileOutputStream(tmpDest, false).use { out ->
                for (idx in 0 until chunkCount) {
                    val f = File(chunksDir, String.format(java.util.Locale.US, "chunk-%04d.bin", idx))
                    if (!f.exists()) error("缺少分片 #$idx")
                    FileInputStream(f).use { input ->
                        while (true) {
                            val n = input.read(buf)
                            if (n <= 0) break
                            out.write(buf, 0, n)
                            written += n
                        }
                    }
                }
                out.flush()
            }
            if (written != expectedTotal) {
                tmpDest.delete()
                error("分片合并长度不符 ($written != $expectedTotal)")
            }
            moveAtomically(tmpDest, dest)
            chunksDir.deleteRecursively()
        } catch (t: Throwable) {
            tmpDest.delete()
            throw t
        }
    }

    internal suspend fun downloadFileResumable(
        urlStr: String,
        dest: File,
        fallbackLength: Long,
        deadlineMs: Long,
        onProgress: (Float) -> Unit,
        onStageText: ((String) -> Unit)? = null,
        stageLabel: String = "安装包",
        maxAttempts: Int = MAX_RESUME_ATTEMPTS_PER_URL,
        enforceTrustedUrl: Boolean = true
    ) {
        var lastError: Throwable? = null
        var attempt = 0
        while (attempt < maxAttempts) {
            currentCoroutineContext().ensureActive()
            attempt++
            val remainingBudget = deadlineMs - System.currentTimeMillis()
            if (remainingBudget <= 0L) {
                error("下载总耗时超出安全上限（已保留断点，请重试续传）")
            }

            var existingBytes = if (dest.exists()) dest.length() else 0L
            if (fallbackLength > 0L && existingBytes == fallbackLength) {
                onProgress(1f)
                return
            }
            if (fallbackLength > 0L && existingBytes > fallbackLength) {
                dest.delete()
                existingBytes = 0L
            }
            if (existingBytes > MAX_DOWNLOAD_BYTES) {
                dest.delete()
                existingBytes = 0L
            }

            if (existingBytes > 0L && fallbackLength > 0L) {
                onProgress((existingBytes.toFloat() / fallbackLength.toFloat()).coerceIn(0f, 0.99f))
            }

            var conn: HttpURLConnection? = null
            try {
                conn = openFollowedConnection(
                    urlStr = urlStr,
                    deadlineMs = deadlineMs,
                    rangeStartBytes = existingBytes,
                    enforceTrustedUrl = enforceTrustedUrl
                )
                withTimeout(remainingBudget) {
                    val code = conn.responseCode
                    if (code == 416) {
                        // Local partial offset is past remote EOF — reset and retry cleanly from 0
                        dest.delete()
                        error("HTTP 416 Range Not Satisfiable (resetting partial)")
                    }
                    if (code != 200 && code != 206) error("HTTP $code")

                    val appendMode: Boolean
                    val startOffset: Long
                    val expectedTotal: Long

                    if (code == 206) {
                        val cr = parseContentRange(conn.getHeaderField("Content-Range"))
                            ?: error("服务端返回 206 但缺少有效 Content-Range")
                        if (existingBytes <= 0L || cr.start != existingBytes) {
                            dest.delete()
                            error("断点偏移不一致 (${cr.start} != $existingBytes)")
                        }
                        if (fallbackLength > 0L && cr.total != fallbackLength) {
                            dest.delete()
                            error("远端文件总长与清单不符 (${cr.total} != $fallbackLength)")
                        }
                        appendMode = true
                        startOffset = existingBytes
                        expectedTotal = cr.total
                        val doneMb = String.format(java.util.Locale.US, "%.1f", startOffset / (1024.0 * 1024.0))
                        val totalMb = String.format(java.util.Locale.US, "%.1f", expectedTotal / (1024.0 * 1024.0))
                        onStageText?.invoke("断点续传${stageLabel} ($doneMb / $totalMb MB)...")
                    } else {
                        // 200 OK: full stream from byte 0
                        val headerLen = conn.contentLengthLong
                        if (headerLen > MAX_DOWNLOAD_BYTES) {
                            error("远端文件大小 ($headerLen B) 超出安全上限 ($MAX_DOWNLOAD_BYTES B)")
                        }
                        appendMode = false
                        startOffset = 0L
                        expectedTotal = headerLen.takeIf { it > 0L } ?: fallbackLength
                    }

                    var copied = startOffset
                    val buf = ByteArray(STREAM_BUFFER_BYTES)
                    val streamStartMs = System.currentTimeMillis()
                    var sessionCopied = 0L
                    var lastSpeedUpdateMs = 0L
                    conn.inputStream.use { input ->
                        FileOutputStream(dest, appendMode).use { output ->
                            while (true) {
                                currentCoroutineContext().ensureActive()
                                val remMs = deadlineMs - System.currentTimeMillis()
                                if (remMs <= 0L) {
                                    output.flush()
                                    error("下载总耗时超出安全上限（已保留断点，请重试续传）")
                                }
                                conn.readTimeout = minOf(20_000, remMs.toInt()).coerceAtLeast(1_000)
                                val read = input.read(buf)
                                if (read <= 0) break
                                copied += read
                                sessionCopied += read
                                if (copied > MAX_DOWNLOAD_BYTES) {
                                    output.flush()
                                    dest.delete()
                                    error("下载体积超出安全上限 ($MAX_DOWNLOAD_BYTES B)")
                                }
                                output.write(buf, 0, read)
                                if (expectedTotal > 0L) {
                                    onProgress((copied.toFloat() / expectedTotal.toFloat()).coerceIn(0f, 1f))
                                    val nowMs = System.currentTimeMillis()
                                    if (nowMs - lastSpeedUpdateMs >= 450L) {
                                        lastSpeedUpdateMs = nowMs
                                        val elapsedSec = ((nowMs - streamStartMs).coerceAtLeast(250L)) / 1000.0
                                        val speed = formatSpeedLabel(sessionCopied / elapsedSec)
                                        val doneMb = String.format(java.util.Locale.US, "%.1f", copied / (1024.0 * 1024.0))
                                        val totMb = String.format(java.util.Locale.US, "%.1f", expectedTotal / (1024.0 * 1024.0))
                                        val sp = if (speed.isNotEmpty()) " · $speed" else ""
                                        val actionPrefix = if (startOffset > 0L) "断点续传" else "正在下载"
                                        onStageText?.invoke("${actionPrefix}${stageLabel} ($doneMb / $totMb MB$sp)")
                                    }
                                }
                            }
                            output.flush()
                        }
                    }

                    if (copied <= 0L) error("下载内容为空")
                    if (expectedTotal > 0L && copied < expectedTotal) {
                        // Connection dropped prematurely (short read) — keep received bytes and auto-resume!
                        error("连接中断（已下载 $copied / $expectedTotal B，自动断点续传）")
                    }
                    onProgress(1f)
                }
                return
            } catch (ce: CancellationException) {
                // Keep partial file on disk so next tap resumes from saved offset
                throw ce
            } catch (t: Throwable) {
                lastError = t
                if (attempt < maxAttempts && (deadlineMs - System.currentTimeMillis()) > 2_000L) {
                    val savedNow = if (dest.exists()) dest.length() else 0L
                    if (savedNow > 0L && fallbackLength > 0L) {
                        val doneMb = String.format(java.util.Locale.US, "%.1f", savedNow / (1024.0 * 1024.0))
                        val totalMb = String.format(java.util.Locale.US, "%.1f", fallbackLength / (1024.0 * 1024.0))
                        onStageText?.invoke("网络波动，自动断点续传中 ($doneMb / $totalMb MB)...")
                    }
                    delay(minOf(400L * attempt, 1_200L))
                }
            } finally {
                conn?.disconnect()
            }
        }
        throw (lastError ?: IllegalStateException("下载失败（已保留断点进度，请重试）"))
    }

    internal fun openFollowedConnection(
        urlStr: String,
        deadlineMs: Long,
        rangeStartBytes: Long = 0L,
        rangeEndBytes: Long? = null,
        enforceTrustedUrl: Boolean = true
    ): HttpURLConnection {
        var currentUrl = urlStr
        if (enforceTrustedUrl && !isTrustedUpdateUrl(currentUrl)) {
            error("Untrusted update URL rejected: $currentUrl")
        }
        repeat(MAX_REDIRECT_HOPS + 1) { hop ->
            val remainingMs = (deadlineMs - System.currentTimeMillis()).toInt()
            if (remainingMs <= 0) error("Aggregate OTA deadline exceeded")
            val perHopTimeout = minOf(remainingMs, 15_000).coerceAtLeast(1_000)
            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                connectTimeout = perHopTimeout
                readTimeout = perHopTimeout
                instanceFollowRedirects = false
                setRequestProperty("User-Agent", "Ag47-Android-Updater/2.5")
                setRequestProperty("Accept", "application/json, application/octet-stream, */*")
                if (rangeEndBytes != null) {
                    setRequestProperty("Range", "bytes=$rangeStartBytes-$rangeEndBytes")
                } else if (rangeStartBytes > 0L) {
                    setRequestProperty("Range", "bytes=$rangeStartBytes-")
                }
            }
            val code = conn.responseCode
            if (code in 300..399) {
                val loc = conn.getHeaderField("Location")
                conn.disconnect()
                if (hop >= MAX_REDIRECT_HOPS) error("Too many redirects (>$MAX_REDIRECT_HOPS)")
                if (loc.isNullOrBlank()) error("Empty redirect location")
                val resolved = URL(URL(currentUrl), loc).toString()
                if (enforceTrustedUrl && !isTrustedUpdateUrl(resolved)) {
                    error("Untrusted redirect target rejected")
                }
                currentUrl = resolved
            } else {
                return conn
            }
        }
        error("Too many redirects")
    }

    private fun cleanupStaleUpdateDirs(updatesRoot: File, preserveDirName: String? = null) {
        val now = System.currentTimeMillis()
        updatesRoot.listFiles()?.forEach { child ->
            if (preserveDirName != null && child.name == preserveDirName) return@forEach
            val ageMs = now - child.lastModified()
            val maxAge = if (child.isDirectory && child.name.startsWith("part-")) {
                PARTIAL_RETENTION_MS
            } else {
                10 * 60 * 1000L
            }
            if (child.isFile || ageMs > maxAge) {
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

    /**
     * Returns ONLY the currently active APK signing certificate SHA-256 digest(s) (`apkContentsSigners`),
     * never accepting arbitrary rotated/historical certificates from `signingCertificateHistory`.
     */
    private fun extractActiveSignerSha256Set(info: PackageInfo): Set<String> {
        val digest = MessageDigest.getInstance("SHA-256")
        val rawSigs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = info.signingInfo ?: return emptySet()
            signingInfo.apkContentsSigners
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
