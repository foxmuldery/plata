package com.plata.darkroom.license

import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.Socket
import java.net.URL
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLSocketFactory

/**
 * Abstract storage backend for persisted offline license certificates, clock guard watermark,
 * and daily CST ping deduplication. Allows deterministic in-memory unit testing alongside
 * atomic Android file storage.
 */
interface Ag47LicenseStore {
    fun readCertEnvelope(): PersistedCertEnvelope?
    fun writeCertEnvelope(envelope: PersistedCertEnvelope)
    fun clearCertEnvelope()
    fun readClockHighWaterUtc(): Long?
    fun writeClockHighWaterUtc(utcSec: Long)
    fun readLastPingDayCst(): String?
    fun writeLastPingDayCst(dayCst: String)
}

/**
 * Unified commercial license client for `https://license.foxlaoy.com` (`app_id = "ag47"`).
 *
 * Security invariants:
 * - Activation code is locally pre-validated (18-char Crockford Base32 + 2-char CRC-10) before network call.
 * - Certificates are ALWAYS verified offline using the compile-time pinned Ed25519 public key
 *   (`Ag47LicenseCore.EMBEDDED_ED25519_PUBLIC_KEY_B64`), strict `app_id == "ag47"`, 3-choose-2 hardware
 *   fingerprint matching, clock rollback guard, `now < grace_until`, and `expires_at`.
 * - NEVER degrades or fakes licensed status if persistence or Ed25519 verification fails.
 * - Background silent renewal triggers automatically when `< 3 days` remain before `grace_until`.
 * - Daily anonymous active/trial ping deduplicates once per Beijing (UTC+8) calendar day.
 */
class Ag47LicenseClient(
    private val store: Ag47LicenseStore,
    private val fingerprintProvider: () -> DeviceFingerprint,
    private val appVersion: String,
    private val baseUrl: String = Ag47LicenseCore.LICENSE_API_BASE,
    private val fallbackUrls: String = if (baseUrl == Ag47LicenseCore.LICENSE_API_BASE) Ag47LicenseCore.LICENSE_API_BACKUP else "",
    private val embeddedPublicKeyB64: String = Ag47LicenseCore.EMBEDDED_ED25519_PUBLIC_KEY_B64,
    private val expectedAppId: String = Ag47LicenseCore.APP_ID,
    private val connectTimeoutMs: Int = Ag47LicenseCore.DEFAULT_FAILOVER_TIMEOUT_MS,
    private val readTimeoutMs: Int = Ag47LicenseCore.DEFAULT_FAILOVER_TIMEOUT_MS
) {

    val apiCandidates: List<String> = Ag47LicenseCore.resolveLicenseApiCandidates(baseUrl, fallbackUrls)

    /**
     * Re-reads and offline-verifies the persisted certificate on disk.
     * Always fails closed when missing, tampered, wrong app_id, wrong device, or expired.
     */
    fun evaluateOffline(nowEpochSec: Long = System.currentTimeMillis() / 1000L): OfflineLicenseSnapshot {
        val envelope = store.readCertEnvelope() ?: return OfflineLicenseSnapshot(isLicensed = false)
        val fp = fingerprintProvider()
        val lastSeen = store.readClockHighWaterUtc()

        return when (
            val check = Ag47LicenseCore.verifySignedCertificate(
                cert = envelope.cert,
                localFpParts = fp.fpParts,
                nowEpochSec = nowEpochSec,
                embeddedPublicKeyB64 = embeddedPublicKeyB64,
                expectedAppId = expectedAppId,
                lastSeenClockUtc = lastSeen,
                localFpHash = fp.fpHash
            )
        ) {
            is LicenseVerificationResult.Valid -> {
                advanceClockWatermark(nowEpochSec, check.payload.issuedAt)
                OfflineLicenseSnapshot(
                    isLicensed = true,
                    payload = check.payload,
                    canonicalCode = envelope.canonicalCode,
                    needsSilentRenewal = check.needsSilentRenewal
                )
            }
            is LicenseVerificationResult.Invalid -> {
                if (check.code != VerificationErrorCode.CLOCK_ROLLBACK) {
                    advanceClockWatermark(nowEpochSec, null)
                }
                OfflineLicenseSnapshot(
                    isLicensed = false,
                    canonicalCode = envelope.canonicalCode,
                    errorReason = check.reason,
                    errorCode = check.code
                )
            }
        }
    }

    /**
     * Activates either:
     * 1) A pure-offline emergency token (`GR-OFFLINE-V1.<payload_b64u>.<sig_b64u>`) with ZERO network requests,
     *    verified locally via compiled-in Ed25519 public key and persisted atomically; OR
     * 2) An 18-char online Crockford Base32 + CRC-10 activation code (supports pasting full WeChat/Taobao text),
     *    sent with primary/backup automatic failover (6s timeout / network / 5xx retry; 4xx never retried).
     */
    fun activate(
        rawInput: String,
        nowEpochSec: Long = System.currentTimeMillis() / 1000L
    ): ActivateResult {
        val fp = fingerprintProvider()

        // 1) Pure-offline emergency rescue token (GR-OFFLINE-V1): ZERO network calls!
        when (val offlineParsed = Ag47LicenseCore.parseOfflineRescueToken(rawInput)) {
            is OfflineRescueParseResult.Valid -> {
                return verifyAndPersistCertificate(
                    cert = offlineParsed.cert,
                    canonicalCode = "",
                    fp = fp,
                    nowEpochSec = nowEpochSec,
                    devices = emptyList(),
                    httpStatus = null
                )
            }
            is OfflineRescueParseResult.Invalid -> {
                return ActivateResult.Error(offlineParsed.errorMessage, httpStatus = null)
            }
            OfflineRescueParseResult.NotOfflineToken -> Unit
        }

        // 2) Standard 18-char online Crockford Base32 + CRC-10 code
        val parsed = Ag47LicenseCore.extractAndValidateCode(rawInput)
        val canonicalCode = when (parsed) {
            is CodeParseResult.Valid -> parsed.canonicalCode
            is CodeParseResult.Invalid -> return ActivateResult.Error(parsed.errorMessage, httpStatus = null)
        }

        val bodyJson = MinimalJson.buildObject(
            listOf(
                "app_id" to expectedAppId,
                "rawCode" to canonicalCode,
                "fp_parts" to fp.fpParts,
                "fp_hash" to fp.fpHash,
                "device_name" to fp.deviceName,
                "platform" to fp.platform,
                "app_version" to appVersion
            )
        )

        val resp = postJsonWithFailover("/api/v1/activate", bodyJson)
            ?: return ActivateResult.Error("无法连接授权服务器。若当前连着 Wi-Fi，请临时切换手机 4G/5G 流量重试（激活仅需联网 1 秒），或联系客服协助。", httpStatus = null)

        val obj = MinimalJson.parseObject(resp.body)
        val serverError = obj?.string("error")?.takeIf { it.isNotBlank() }

        return when (resp.statusCode) {
            200 -> {
                val certObj = obj?.obj("cert")
                val payloadJson = certObj?.string("payload_json").orEmpty()
                val signatureB64 = certObj?.string("signature_b64").orEmpty()
                if (payloadJson.isEmpty() || signatureB64.isEmpty()) {
                    return ActivateResult.Error("服务端返回的授权证书不完整，已拒绝解锁。", httpStatus = 200)
                }
                verifyAndPersistCertificate(
                    cert = SignedLicenseCert(payloadJson = payloadJson, signatureB64 = signatureB64),
                    canonicalCode = canonicalCode,
                    fp = fp,
                    nowEpochSec = nowEpochSec,
                    devices = parseDevices(obj),
                    httpStatus = 200
                )
            }
            409 -> {
                val devices = parseDevices(obj)
                ActivateResult.DeviceFull(
                    error = serverError ?: "该激活码绑定设备数已满，请先移出闲置旧设备后再激活。",
                    devices = devices,
                    canonicalCode = canonicalCode
                )
            }
            403 -> {
                val riskLocked = obj?.bool("risk_locked") == true
                ActivateResult.Forbidden(
                    error = serverError ?: "该激活码已被风控锁定或封禁，请联系客服处理。",
                    riskLocked = riskLocked
                )
            }
            429 -> {
                ActivateResult.RateLimited(
                    error = serverError ?: "操作过于频繁或已达自助换绑上限，请稍后再试或联系客服。"
                )
            }
            else -> {
                ActivateResult.Error(
                    error = serverError ?: "激活失败（HTTP ${resp.statusCode}），请核对激活码或稍后重试。",
                    httpStatus = resp.statusCode
                )
            }
        }
    }

    private fun verifyAndPersistCertificate(
        cert: SignedLicenseCert,
        canonicalCode: String,
        fp: DeviceFingerprint,
        nowEpochSec: Long,
        devices: List<BoundDeviceInfo>,
        httpStatus: Int?
    ): ActivateResult {
        val check = Ag47LicenseCore.verifySignedCertificate(
            cert = cert,
            localFpParts = fp.fpParts,
            nowEpochSec = nowEpochSec,
            embeddedPublicKeyB64 = embeddedPublicKeyB64,
            expectedAppId = expectedAppId,
            lastSeenClockUtc = null,
            localFpHash = fp.fpHash
        )
        return when (check) {
            is LicenseVerificationResult.Valid -> {
                val envelope = PersistedCertEnvelope(cert = cert, canonicalCode = canonicalCode)
                try {
                    store.writeCertEnvelope(envelope)
                    advanceClockWatermark(nowEpochSec, check.payload.issuedAt)
                } catch (_: Exception) {
                    return ActivateResult.Error("授权信息写入本机失败，请检查存储空间后重试。", httpStatus = httpStatus)
                }
                val readBack = evaluateOffline(nowEpochSec)
                if (!readBack.isLicensed || readBack.payload == null) {
                    return ActivateResult.Error(
                        readBack.errorReason ?: "授权信息校验失败，请重试。",
                        httpStatus = httpStatus
                    )
                }
                ActivateResult.Success(cert = cert, payload = readBack.payload, devices = devices)
            }
            is LicenseVerificationResult.Invalid -> {
                ActivateResult.Error(check.reason, httpStatus = httpStatus)
            }
        }
    }

    /**
     * Unbinds a target idle device from the given activation code (`POST /api/v1/unbind`).
     */
    fun unbindDevice(rawCode: String, targetFpHash: String): UnbindResult {
        val parsed = Ag47LicenseCore.extractAndValidateCode(rawCode)
        val canonicalCode = when (parsed) {
            is CodeParseResult.Valid -> parsed.canonicalCode
            is CodeParseResult.Invalid -> return UnbindResult.Error(parsed.errorMessage)
        }
        val cleanTarget = targetFpHash.trim()
        if (cleanTarget.isEmpty()) {
            return UnbindResult.Error("缺少要移出的目标设备指纹。")
        }

        val bodyJson = MinimalJson.buildObject(
            listOf(
                "rawCode" to canonicalCode,
                "target_fp_hash" to cleanTarget
            )
        )
        val resp = postJsonWithFailover("/api/v1/unbind", bodyJson)
            ?: return UnbindResult.Error("无法连接授权服务器。若当前连着 Wi-Fi，请临时切换手机 4G/5G 流量重试（仅需联网 1 秒）。")

        val obj = MinimalJson.parseObject(resp.body)
        val serverError = obj?.string("error")?.takeIf { it.isNotBlank() }

        return when (resp.statusCode) {
            200 -> UnbindResult.Success(
                revEpoch = obj?.long("rev_epoch")?.toInt() ?: 1,
                remainingDevices = obj?.long("remaining_devices")?.toInt() ?: 0
            )
            429 -> UnbindResult.RateLimited(
                serverError ?: "近 30 天自助换绑次数已达上限（4 次），请联系客服处理。"
            )
            403 -> UnbindResult.Forbidden(
                serverError ?: "该激活码当前状态不支持自助换绑，请联系客服核验。"
            )
            else -> UnbindResult.Error(
                error = serverError ?: "设备移出失败（HTTP ${resp.statusCode}），请稍后重试。",
                httpStatus = resp.statusCode
            )
        }
    }

    /**
     * Convenience one-step self-service rebind: unbinds target idle device, then automatically retries activation.
     */
    fun unbindAndReactivate(
        rawCode: String,
        targetFpHash: String,
        nowEpochSec: Long = System.currentTimeMillis() / 1000L
    ): ActivateResult {
        return when (val unbindRes = unbindDevice(rawCode, targetFpHash)) {
            is UnbindResult.Success -> activate(rawCode, nowEpochSec)
            is UnbindResult.RateLimited -> ActivateResult.RateLimited(unbindRes.error)
            is UnbindResult.Forbidden -> ActivateResult.Forbidden(unbindRes.error, riskLocked = false)
            is UnbindResult.Error -> ActivateResult.Error(unbindRes.error, unbindRes.httpStatus)
        }
    }

    /**
     * Silently renews the persisted certificate in background when `< 3 days` remain before `grace_until`
     * (or when grace has already expired while a saved canonical code exists).
     *
     * If the server returns HTTP `403` (revoked / refunded / risk-locked / expired), immediately
     * clears the persisted local certificate so revoked licenses lock cleanly.
     *
     * @return true if a fresh verified certificate was persisted during this call
     */
    fun silentRenewIfNeeded(
        nowEpochSec: Long = System.currentTimeMillis() / 1000L,
        force: Boolean = false
    ): Boolean {
        val envelope = store.readCertEnvelope() ?: return false
        val code = envelope.canonicalCode.trim()
        if (code.isEmpty()) return false

        val snap = evaluateOffline(nowEpochSec)
        val shouldRenew = force ||
            (snap.isLicensed && snap.needsSilentRenewal) ||
            (!snap.isLicensed && snap.errorCode == VerificationErrorCode.GRACE_EXPIRED)
        if (!shouldRenew) return false

        return when (activate(code, nowEpochSec)) {
            is ActivateResult.Success -> true
            is ActivateResult.Forbidden -> {
                store.clearCertEnvelope()
                false
            }
            else -> false
        }
    }

    /**
     * Non-blocking anonymous daily active/trial ping (`POST /api/v1/ping`).
     * Deduplicated locally by Beijing calendar day (`YYYY-MM-DD`, UTC+8) — at most once per CST day.
     * Offline or transient errors are silently ignored; carries zero user business data or PII.
     *
     * @return true if a network ping was sent and acknowledged (HTTP 2xx)
     */
    fun sendDailyAnonymousPingIfNeeded(
        nowEpochSec: Long = System.currentTimeMillis() / 1000L
    ): Boolean {
        val todayCst = Ag47LicenseCore.formatBeijingDate(nowEpochSec)
        if (store.readLastPingDayCst() == todayCst) {
            return false
        }

        val fp = fingerprintProvider()
        val snap = evaluateOffline(nowEpochSec)
        val isLicensed = snap.isLicensed
        val plan = if (isLicensed) {
            snap.payload?.plan?.takeIf { it.isNotBlank() } ?: "lifetime_v2"
        } else {
            "free_tier"
        }

        val bodyJson = MinimalJson.buildObject(
            listOf(
                "app_id" to expectedAppId,
                "fp_hash" to fp.fpHash,
                "platform" to fp.platform,
                "app_version" to appVersion,
                "is_licensed" to isLicensed,
                "plan" to plan
            )
        )

        val resp = postJsonWithFailover("/api/v1/ping", bodyJson) ?: return false
        if (resp.statusCode in 200..299) {
            store.writeLastPingDayCst(todayCst)
            return true
        }
        return false
    }

    private fun advanceClockWatermark(nowEpochSec: Long, certIssuedAt: Long?) {
        val prev = store.readClockHighWaterUtc() ?: 0L
        var next = maxOf(prev, nowEpochSec)
        if (certIssuedAt != null) {
            next = maxOf(next, certIssuedAt)
        }
        if (next > prev) {
            store.writeClockHighWaterUtc(next)
        }
    }

    private fun parseDevices(obj: MinimalJson.JsonObj?): List<BoundDeviceInfo> {
        val rawList = obj?.objList("devices") ?: return emptyList()
        return rawList.mapNotNull { item ->
            val hash = item.string("fp_hash")?.trim().orEmpty()
            if (hash.isEmpty()) return@mapNotNull null
            BoundDeviceInfo(
                fpHash = hash,
                deviceName = item.string("device_name")?.trim().orEmpty().ifEmpty { "未命名设备" },
                boundAt = item.long("bound_at") ?: 0L
            )
        }
    }

    private data class HttpResp(val statusCode: Int, val body: String, val baseUrlUsed: String)

    /**
     * Multi-endpoint automatic failover POST:
     * - Retries the next candidate on network exception, timeout (default 6s), or HTTP 5xx.
     * - NEVER retries on HTTP 2xx/3xx/4xx business responses (e.g., 400/403/404/409/429).
     */
    private fun postJsonWithFailover(path: String, jsonBody: String): HttpResp? {
        if (apiCandidates.isEmpty()) return null
        var lastServer5xx: HttpResp? = null
        for (candidate in apiCandidates) {
            val resp = postJsonSingle(candidate, path, jsonBody)
            if (resp == null) {
                continue // network error or 6s timeout -> fail over to next endpoint
            }
            if (resp.statusCode >= 500) {
                lastServer5xx = resp
                continue // 5xx -> fail over to next endpoint
            }
            return resp // 2xx/3xx/4xx -> return immediately without retrying
        }
        return lastServer5xx
    }

    private fun postJsonSingle(candidateBase: String, path: String, jsonBody: String): HttpResp? {
        val cleanBase = candidateBase.trimEnd('/')
        val primaryBudgetMs = if (connectTimeoutMs > 6_000) (connectTimeoutMs * 55) / 100 else connectTimeoutMs
        val primary = postJsonOnce(cleanBase, path, jsonBody, primaryBudgetMs, readTimeoutMs, pinnedIpv4 = null)
        if (primary != null) return primary

        // Domestic China Wi-Fi routers frequently blackhole IPv6 (2606:4700::) or drop a single
        // Cloudflare Anycast IP. Retry over explicit IPv4 while preserving TLS SNI & hostname check.
        if (!cleanBase.startsWith("https://", ignoreCase = true)) return null
        val host = runCatching { URL(cleanBase).host }.getOrNull().orEmpty()
        if (host.isEmpty() || isLiteralIp(host)) return null
        val ipv4Candidates = runCatching {
            InetAddress.getAllByName(host).filterIsInstance<Inet4Address>().take(2)
        }.getOrDefault(emptyList())
        if (ipv4Candidates.isEmpty()) return null

        val fallbackBudgetMs = maxOf(3_000, connectTimeoutMs / 2)
        for (addr in ipv4Candidates) {
            val retry = postJsonOnce(cleanBase, path, jsonBody, fallbackBudgetMs, fallbackBudgetMs, pinnedIpv4 = addr)
            if (retry != null) return retry
        }
        return null
    }

    private fun postJsonOnce(
        cleanBase: String,
        path: String,
        jsonBody: String,
        connTimeoutMs: Int,
        rdTimeoutMs: Int,
        pinnedIpv4: Inet4Address?
    ): HttpResp? {
        var conn: HttpURLConnection? = null
        return try {
            val url = URL("$cleanBase$path")
            conn = (if (pinnedIpv4 != null) url.openConnection(Proxy.NO_PROXY) else url.openConnection()) as HttpURLConnection
            if (pinnedIpv4 != null && conn is HttpsURLConnection) {
                conn.sslSocketFactory = Ipv4PinningSslSocketFactory(
                    delegate = HttpsURLConnection.getDefaultSSLSocketFactory(),
                    pinnedIpv4 = pinnedIpv4,
                    connectTimeoutMs = connTimeoutMs
                )
            }
            conn.apply {
                requestMethod = "POST"
                connectTimeout = connTimeoutMs
                readTimeout = rdTimeoutMs
                doOutput = true
                useCaches = false
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
                setRequestProperty("Accept", "application/json")
                setRequestProperty("User-Agent", "Ag47-Android/$appVersion")
            }
            val bytes = jsonBody.toByteArray(Charsets.UTF_8)
            conn.setFixedLengthStreamingMode(bytes.size)
            conn.outputStream.use { out ->
                out.write(bytes)
                out.flush()
            }
            val code = conn.responseCode
            val stream: InputStream? = if (code in 200..399) conn.inputStream else conn.errorStream
            val body = stream?.use { readBoundedUtf8(it, MAX_RESPONSE_BYTES) }.orEmpty()
            HttpResp(code, body, cleanBase)
        } catch (_: Exception) {
            null
        } finally {
            conn?.disconnect()
        }
    }

    private fun isLiteralIp(host: String): Boolean =
        host.contains(':') || host.all { it.isDigit() || it == '.' }

    private class Ipv4PinningSslSocketFactory(
        private val delegate: SSLSocketFactory,
        private val pinnedIpv4: Inet4Address,
        private val connectTimeoutMs: Int
    ) : SSLSocketFactory() {
        override fun getDefaultCipherSuites(): Array<String> = delegate.defaultCipherSuites
        override fun getSupportedCipherSuites(): Array<String> = delegate.supportedCipherSuites

        override fun createSocket(s: Socket, host: String, port: Int, autoClose: Boolean): Socket =
            delegate.createSocket(s, host, port, autoClose)

        override fun createSocket(host: String, port: Int): Socket = connectPinned(host, port)

        override fun createSocket(host: String, port: Int, localHost: InetAddress, localPort: Int): Socket =
            connectPinned(host, port)

        override fun createSocket(host: InetAddress, port: Int): Socket =
            connectPinned(host.hostName, port)

        override fun createSocket(address: InetAddress, port: Int, localAddress: InetAddress, localPort: Int): Socket =
            connectPinned(address.hostName, port)

        private fun connectPinned(sniHost: String, port: Int): Socket {
            val tcp = Socket()
            try {
                tcp.connect(InetSocketAddress(pinnedIpv4, port), connectTimeoutMs)
                return delegate.createSocket(tcp, sniHost, port, true)
            } catch (e: Exception) {
                runCatching { tcp.close() }
                throw e
            }
        }
    }

    private fun readBoundedUtf8(input: InputStream, maxBytes: Int): String {
        val out = ByteArrayOutputStream()
        val buf = ByteArray(4096)
        var total = 0
        while (true) {
            val n = input.read(buf)
            if (n <= 0) break
            val toWrite = minOf(n, maxBytes - total)
            if (toWrite > 0) {
                out.write(buf, 0, toWrite)
                total += toWrite
            }
            if (total >= maxBytes) break
        }
        return out.toString(Charsets.UTF_8.name())
    }

    companion object {
        private const val MAX_RESPONSE_BYTES = 128 * 1024
    }
}
