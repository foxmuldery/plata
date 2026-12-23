package com.plata.darkroom.license

import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Base64

/**
 * Pure-Kotlin core for Ag47 unified commercial licensing (`https://license.foxlaoy.com`).
 *
 * Zero Android framework stubs so every rule (Crockford Base32 + CRC-10 extraction,
 * Ed25519 offline verification, strict app_id isolation, 3-choose-2 hardware fingerprint check,
 * clock-rollback & grace-period validation, and CST daily dedupe) runs identically on
 * Android API 26–35 and JVM unit tests.
 */
object Ag47LicenseCore {

    const val APP_ID: String = "ag47"
    const val LICENSE_API_BASE: String = "https://license.foxlaoy.com"
    const val LICENSE_API_BACKUP: String = "https://license.foxlaoylab.cn"
    const val OFFICIAL_BUY_URL: String = "https://ag47.foxlaoy.com/buy"
    const val OFFICIAL_REDEEM_URL: String = "https://ag47.foxlaoy.com/#redeem"

    /**
     * Compile-time pinned 32-byte Ed25519 public key (Base64) for `app_id = "ag47"`.
     * NEVER trust a public key returned by the network or carried inside a certificate file.
     */
    const val EMBEDDED_ED25519_PUBLIC_KEY_B64: String = "2K8GGt7InFr4yfkWSUwfK3DUs0sTqmmM8HmxuL1pnT0="

    const val CROCKFORD_ALPHABET: String = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
    const val GRACE_RENEWAL_LEAD_SECS: Long = 3L * 86400L
    const val CLOCK_SKEW_TOLERANCE_SECS: Long = 1800L
    const val OFFLINE_ANY_MAX_DURATION_SECS: Long = 31L * 86400L
    const val FP_PREFIX_MARKER: String = "FP_PREFIX:"
    const val OFFLINE_ANY_MARKER: String = "OFFLINE_ANY"
    const val DEFAULT_FAILOVER_TIMEOUT_MS: Int = 10_000
    private val OFFLINE_RESCUE_REGEX = Regex("""GR-OFFLINE-V1\.([A-Za-z0-9_-]{16,})\.([A-Za-z0-9_-]{60,120})""")
    private val URL_SPLIT_REGEX = Regex("""[\s,;]+""")
    private val BEIJING_ZONE: ZoneOffset = ZoneOffset.ofHours(8)
    private val DATE_FMT: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd")

    /**
     * Parses comma/semicolon/whitespace-separated primary & backup license server URLs,
     * stripping trailing slashes and deduplicating while preserving priority order.
     */
    fun resolveLicenseApiCandidates(vararg rawSources: String?): List<String> {
        val seen = LinkedHashSet<String>()
        for (src in rawSources) {
            if (src.isNullOrBlank()) continue
            for (part in src.split(URL_SPLIT_REGEX)) {
                val clean = part.trim().trimEnd('/')
                if (clean.startsWith("https://", ignoreCase = true) ||
                    clean.startsWith("http://", ignoreCase = true)
                ) {
                    seen.add(clean)
                }
            }
        }
        return seen.toList()
    }

    /**
     * Extracts a pure-offline emergency rescue token `GR-OFFLINE-V1.<payload_b64u>.<sig_b64u>`
     * from arbitrary pasted text (e.g. WeChat/support message). Does NOT perform network IO.
     */
    fun parseOfflineRescueToken(rawInput: String?): OfflineRescueParseResult {
        val raw = rawInput.orEmpty()
        if (!raw.contains("GR-OFFLINE-V1.")) {
            return OfflineRescueParseResult.NotOfflineToken
        }
        val match = OFFLINE_RESCUE_REGEX.find(raw)
            ?: return OfflineRescueParseResult.Invalid("检测到 GR-OFFLINE-V1 离线凭证前缀，但格式不完整，请核对是否漏复制。")

        val payloadB64u = match.groupValues[1]
        val sigB64u = match.groupValues[2]
        return try {
            val payloadBytes = Base64.getDecoder().decode(base64UrlToStandard(payloadB64u))
            val payloadJson = String(payloadBytes, Charsets.UTF_8)
            val payload = parseLicensePayload(payloadJson)
                ?: return OfflineRescueParseResult.Invalid("离线应急凭证载荷损坏或缺少必要字段。")
            val sigB64 = base64UrlToStandard(sigB64u)
            val sigBytes = Base64.getDecoder().decode(sigB64)
            if (sigBytes.size != 64) {
                return OfflineRescueParseResult.Invalid("离线应急凭证签名长度无效。")
            }
            OfflineRescueParseResult.Valid(
                cert = SignedLicenseCert(payloadJson = payloadJson, signatureB64 = sigB64),
                payload = payload
            )
        } catch (_: Exception) {
            OfflineRescueParseResult.Invalid("离线应急凭证解码失败，请核对是否复制完整。")
        }
    }

    private fun base64UrlToStandard(b64u: String): String {
        val norm = b64u.replace('-', '+').replace('_', '/')
        val pad = when (norm.length % 4) {
            0 -> ""
            2 -> "=="
            3 -> "="
            else -> throw IllegalArgumentException("Invalid base64url length")
        }
        return norm + pad
    }

    /**
     * Computes 2-char Crockford Base32 CRC-10 checksum over the 16-char activation code body.
     * Byte-for-byte identical to `cloudflare/gaoren-license/src/index.ts#crockfordCrc10`.
     */
    fun crockfordCrc10(body: String): String {
        var crc = 0
        for (i in body.indices) {
            crc = crc xor ((body[i].code and 0xFF) shl 2)
            repeat(8) {
                crc = if ((crc and 0x0200) != 0) {
                    ((crc shl 1) xor 0x0233) and 0x03FF
                } else {
                    (crc shl 1) and 0x03FF
                }
            }
        }
        val hi = CROCKFORD_ALPHABET[(crc ushr 5) and 0x1F]
        val lo = CROCKFORD_ALPHABET[crc and 0x1F]
        return "$hi$lo"
    }

    /**
     * Extracts and validates an 18-char Crockford Base32 + 2-char CRC-10 activation code from
     * arbitrary pasted text (including full WeChat / Taobao / Xiaohongshu order delivery messages).
     * Automatically strips spaces/Chinese/hyphens/punctuation and normalizes O->0, I/L->1.
     */
    fun extractAndValidateCode(rawInput: String?): CodeParseResult {
        val raw = rawInput.orEmpty()
        val cleaned = buildString(raw.length) {
            for (ch in raw.uppercase()) {
                when (ch) {
                    in '0'..'9' -> append(ch)
                    'O' -> append('0')
                    'I', 'L' -> append('1')
                    in 'A'..'Z' -> append(ch)
                }
            }
        }

        if (cleaned.length < 18) {
            return CodeParseResult.Invalid(
                "检测到激活码位数不足（当前 ${cleaned.length} 位，完整激活码为 18 位），请核对是否漏复制末尾。"
            )
        }

        for (start in 0..(cleaned.length - 18)) {
            val cand = cleaned.substring(start, start + 18)
            var allAllowed = true
            for (ch in cand) {
                if (CROCKFORD_ALPHABET.indexOf(ch) < 0) {
                    allAllowed = false
                    break
                }
            }
            if (!allAllowed) continue

            val body = cand.substring(0, 16)
            val check = cand.substring(16, 18)
            if (crockfordCrc10(body) == check) {
                val formatted = buildString(22) {
                    append(cand.substring(0, 4)).append('-')
                    append(cand.substring(4, 8)).append('-')
                    append(cand.substring(8, 12)).append('-')
                    append(cand.substring(12, 16)).append('-')
                    append(cand.substring(16, 18))
                }
                return CodeParseResult.Valid(formatted)
            }
        }

        return CodeParseResult.Invalid("未识别到有效的激活码，请检查是否输错字符（已自动忽略空格与中文）。")
    }

    /**
     * Strict 3-choose-2 hardware fingerprint matcher:
     * requires exact length 3 on both sides and at least 2 non-empty identical slots.
     */
    fun matchesFingerprint(certParts: List<String>, localParts: List<String>): Boolean {
        if (certParts.size != 3 || localParts.size != 3) return false
        var hits = 0
        for (i in 0 until 3) {
            val a = certParts[i].trim()
            val b = localParts[i].trim()
            if (a.isNotEmpty() && a == b) {
                hits += 1
            }
        }
        return hits >= 2
    }

    /**
     * Validates hardware binding for both online certs (strict 3-choose-2) and pure-offline
     * `GR-OFFLINE-V1` emergency certificates:
     * - `FP_PREFIX:<8+ hex prefix of local fp_hash>` -> single-device offline binding
     * - `OFFLINE_ANY` -> universal offline rescue capped strictly at `expires_at != null` and `<= 31 days`
     * - Standard online cert -> strict 3-choose-2 `fp_parts` match
     */
    fun matchesDeviceOrOfflineRescue(
        payload: LicensePayload,
        localFpParts: List<String>,
        localFpHash: String
    ): Boolean {
        val p0 = payload.fpParts.firstOrNull()?.trim().orEmpty()
        if (p0.startsWith(FP_PREFIX_MARKER)) {
            val prefix = p0.removePrefix(FP_PREFIX_MARKER).trim().lowercase()
            val localHashLower = localFpHash.trim().lowercase()
            return prefix.length >= 8 && localHashLower.startsWith(prefix)
        }
        if (p0 == OFFLINE_ANY_MARKER) {
            val exp = payload.expiresAt ?: return false
            return exp > payload.issuedAt && (exp - payload.issuedAt) <= OFFLINE_ANY_MAX_DURATION_SECS
        }
        return matchesFingerprint(payload.fpParts, localFpParts)
    }

    /**
     * Performs full offline verification of a signed license certificate using ONLY the
     * compile-time embedded Ed25519 public key.
     */
    fun verifySignedCertificate(
        cert: SignedLicenseCert,
        localFpParts: List<String>,
        nowEpochSec: Long,
        embeddedPublicKeyB64: String = EMBEDDED_ED25519_PUBLIC_KEY_B64,
        expectedAppId: String = APP_ID,
        lastSeenClockUtc: Long? = null,
        localFpHash: String = ""
    ): LicenseVerificationResult {
        val pubKeyBytes = try {
            Base64.getDecoder().decode(embeddedPublicKeyB64.trim())
        } catch (_: IllegalArgumentException) {
            return LicenseVerificationResult.Invalid(
                reason = "内置授权公钥格式异常。",
                code = VerificationErrorCode.INVALID_PUBLIC_KEY
            )
        }
        if (pubKeyBytes.size != 32) {
            return LicenseVerificationResult.Invalid(
                reason = "内置授权公钥长度异常。",
                code = VerificationErrorCode.INVALID_PUBLIC_KEY
            )
        }

        val sigBytes = try {
            Base64.getDecoder().decode(cert.signatureB64.trim())
        } catch (_: IllegalArgumentException) {
            return LicenseVerificationResult.Invalid(
                reason = "授权证书签名格式损坏。",
                code = VerificationErrorCode.INVALID_SIGNATURE
            )
        }
        if (sigBytes.size != 64) {
            return LicenseVerificationResult.Invalid(
                reason = "授权证书签名长度无效。",
                code = VerificationErrorCode.INVALID_SIGNATURE
            )
        }

        val payloadBytes = cert.payloadJson.toByteArray(Charsets.UTF_8)
        if (!Ed25519Verifier.verify(pubKeyBytes, payloadBytes, sigBytes)) {
            return LicenseVerificationResult.Invalid(
                reason = "授权证书 Ed25519 离线验签失败，已拒绝启用。",
                code = VerificationErrorCode.INVALID_SIGNATURE
            )
        }

        val payload = parseLicensePayload(cert.payloadJson)
            ?: return LicenseVerificationResult.Invalid(
                reason = "授权证书载荷解析失败。",
                code = VerificationErrorCode.MALFORMED_PAYLOAD
            )

        if (payload.appId != expectedAppId) {
            return LicenseVerificationResult.Invalid(
                reason = "证书归属应用不匹配（期望 $expectedAppId，实际 ${payload.appId}），已拒绝。",
                code = VerificationErrorCode.APP_ID_MISMATCH
            )
        }

        if (!matchesDeviceOrOfflineRescue(payload, localFpParts, localFpHash)) {
            val p0 = payload.fpParts.firstOrNull()?.trim().orEmpty()
            val msg = when {
                p0.startsWith(FP_PREFIX_MARKER) ->
                    "该离线应急凭证绑定的设备码与本机不匹配，请核对本机 8 位设备码。"
                p0 == OFFLINE_ANY_MARKER ->
                    "该通用离线应急凭证有效期超出 31 天上限或格式非法，已拒绝。"
                else ->
                    "当前授权证书与本机设备指纹不匹配（需满足 3 选 2），请重新联网激活。"
            }
            return LicenseVerificationResult.Invalid(
                reason = msg,
                code = VerificationErrorCode.FINGERPRINT_MISMATCH
            )
        }

        if (lastSeenClockUtc != null && nowEpochSec < lastSeenClockUtc - CLOCK_SKEW_TOLERANCE_SECS) {
            return LicenseVerificationResult.Invalid(
                reason = "检测到系统时间异常回拨，请校准时间后重新联网验证授权。",
                code = VerificationErrorCode.CLOCK_ROLLBACK
            )
        }
        if (nowEpochSec < payload.issuedAt - CLOCK_SKEW_TOLERANCE_SECS) {
            return LicenseVerificationResult.Invalid(
                reason = "检测到设备时间早于证书签发时间，请同步系统时间后重试。",
                code = VerificationErrorCode.CLOCK_ROLLBACK
            )
        }

        if (payload.expiresAt != null && nowEpochSec >= payload.expiresAt) {
            return LicenseVerificationResult.Invalid(
                reason = "当前授权已到期，请续费或更换有效激活码。",
                code = VerificationErrorCode.EXPIRED
            )
        }

        if (nowEpochSec >= payload.graceUntil) {
            return LicenseVerificationResult.Invalid(
                reason = "离线宽限期已届满，请联网自动续租证书以继续使用 Ag47+。",
                code = VerificationErrorCode.GRACE_EXPIRED
            )
        }

        val remainingGrace = payload.graceUntil - nowEpochSec
        val needsRenewal = remainingGrace < GRACE_RENEWAL_LEAD_SECS
        return LicenseVerificationResult.Valid(
            payload = payload,
            needsSilentRenewal = needsRenewal
        )
    }

    fun formatBeijingDate(epochSec: Long): String {
        return Instant.ofEpochSecond(epochSec).atOffset(BEIJING_ZONE).format(DATE_FMT)
    }

    fun parseLicensePayload(json: String): LicensePayload? {
        val obj = MinimalJson.parseObject(json) ?: return null
        val appId = obj.string("app_id")?.trim().orEmpty()
        val licId = obj.string("lic_id")?.trim().orEmpty()
        val plan = obj.string("plan")?.trim().orEmpty()
        val fpParts = obj.stringList("fp_parts") ?: return null
        val issuedAt = obj.long("issued_at") ?: return null
        val expiresAt = obj.nullableLong("expires_at")
        val graceUntil = obj.long("grace_until") ?: return null
        val revEpoch = obj.long("rev_epoch")?.toInt() ?: 1
        val features = obj.stringList("features") ?: emptyList()
        if (appId.isEmpty() || licId.isEmpty() || plan.isEmpty() || fpParts.size != 3) return null
        return LicensePayload(
            appId = appId,
            licId = licId,
            plan = plan,
            features = features,
            fpParts = fpParts,
            issuedAt = issuedAt,
            expiresAt = expiresAt,
            graceUntil = graceUntil,
            revEpoch = revEpoch
        )
    }
}

sealed class CodeParseResult {
    data class Valid(val canonicalCode: String) : CodeParseResult()
    data class Invalid(val errorMessage: String) : CodeParseResult()
}

sealed class OfflineRescueParseResult {
    data object NotOfflineToken : OfflineRescueParseResult()
    data class Valid(
        val cert: SignedLicenseCert,
        val payload: LicensePayload
    ) : OfflineRescueParseResult()
    data class Invalid(val errorMessage: String) : OfflineRescueParseResult()
}

data class SignedLicenseCert(
    val payloadJson: String,
    val signatureB64: String
)

data class LicensePayload(
    val appId: String,
    val licId: String,
    val plan: String,
    val features: List<String>,
    val fpParts: List<String>,
    val issuedAt: Long,
    val expiresAt: Long?,
    val graceUntil: Long,
    val revEpoch: Int
)

data class BoundDeviceInfo(
    val fpHash: String,
    val deviceName: String,
    val boundAt: Long
)

data class DeviceFingerprint(
    val fpParts: List<String>,
    val fpHash: String,
    val deviceName: String,
    val platform: String
)

enum class VerificationErrorCode {
    INVALID_PUBLIC_KEY,
    INVALID_SIGNATURE,
    MALFORMED_PAYLOAD,
    APP_ID_MISMATCH,
    FINGERPRINT_MISMATCH,
    CLOCK_ROLLBACK,
    EXPIRED,
    GRACE_EXPIRED
}

sealed class LicenseVerificationResult {
    data class Valid(
        val payload: LicensePayload,
        val needsSilentRenewal: Boolean
    ) : LicenseVerificationResult()

    data class Invalid(
        val reason: String,
        val code: VerificationErrorCode
    ) : LicenseVerificationResult()
}

data class PersistedCertEnvelope(
    val cert: SignedLicenseCert,
    val canonicalCode: String
)

data class OfflineLicenseSnapshot(
    val isLicensed: Boolean,
    val payload: LicensePayload? = null,
    val canonicalCode: String? = null,
    val needsSilentRenewal: Boolean = false,
    val errorReason: String? = null,
    val errorCode: VerificationErrorCode? = null
)

sealed class ActivateResult {
    data class Success(
        val cert: SignedLicenseCert,
        val payload: LicensePayload,
        val devices: List<BoundDeviceInfo>
    ) : ActivateResult()

    data class DeviceFull(
        val error: String,
        val devices: List<BoundDeviceInfo>,
        val canonicalCode: String
    ) : ActivateResult()

    data class Forbidden(
        val error: String,
        val riskLocked: Boolean
    ) : ActivateResult()

    data class RateLimited(
        val error: String
    ) : ActivateResult()

    data class Error(
        val error: String,
        val httpStatus: Int? = null
    ) : ActivateResult()
}

sealed class UnbindResult {
    data class Success(
        val revEpoch: Int,
        val remainingDevices: Int
    ) : UnbindResult()

    data class RateLimited(val error: String) : UnbindResult()
    data class Forbidden(val error: String) : UnbindResult()
    data class Error(val error: String, val httpStatus: Int? = null) : UnbindResult()
}

/**
 * Self-contained strict RFC 8259 JSON parser & builder so unit tests never fail on Android `org.json` stubs.
 */
internal object MinimalJson {

    class JsonObj(private val map: Map<String, Any?>) {
        fun string(key: String): String? = map[key] as? String
        fun bool(key: String): Boolean? = map[key] as? Boolean
        fun long(key: String): Long? = (map[key] as? Number)?.toLong()
        fun nullableLong(key: String): Long? {
            val v = map[key] ?: return null
            return (v as? Number)?.toLong()
        }
        fun obj(key: String): JsonObj? {
            @Suppress("UNCHECKED_CAST")
            val m = map[key] as? Map<String, Any?> ?: return null
            return JsonObj(m)
        }
        fun stringList(key: String): List<String>? {
            val list = map[key] as? List<*> ?: return null
            val out = ArrayList<String>(list.size)
            for (item in list) {
                val s = item as? String ?: return null
                out.add(s)
            }
            return out
        }
        fun objList(key: String): List<JsonObj>? {
            val list = map[key] as? List<*> ?: return null
            val out = ArrayList<JsonObj>(list.size)
            for (item in list) {
                @Suppress("UNCHECKED_CAST")
                val m = item as? Map<String, Any?> ?: continue
                out.add(JsonObj(m))
            }
            return out
        }
    }

    fun parseObject(raw: String): JsonObj? {
        return try {
            val parser = Parser(raw)
            val value = parser.parseValue()
            parser.skipWs()
            if (!parser.isAtEnd()) return null
            @Suppress("UNCHECKED_CAST")
            val m = value as? Map<String, Any?> ?: return null
            JsonObj(m)
        } catch (_: Exception) {
            null
        }
    }

    fun quote(s: String): String = buildString(s.length + 2) {
        append('"')
        for (ch in s) {
            when (ch) {
                '\\' -> append("\\\\")
                '"' -> append("\\\"")
                '\b' -> append("\\b")
                '\u000C' -> append("\\f")
                '\n' -> append("\\n")
                '\r' -> append("\\r")
                '\t' -> append("\\t")
                else -> {
                    if (ch.code < 0x20) {
                        append(String.format("\\u%04x", ch.code))
                    } else {
                        append(ch)
                    }
                }
            }
        }
        append('"')
    }

    fun buildObject(entries: List<Pair<String, Any?>>): String = buildString {
        append('{')
        entries.forEachIndexed { index, (k, v) ->
            if (index > 0) append(',')
            append(quote(k)).append(':').append(encodeValue(v))
        }
        append('}')
    }

    private fun encodeValue(v: Any?): String = when (v) {
        null -> "null"
        is String -> quote(v)
        is Boolean -> if (v) "true" else "false"
        is Number -> v.toString()
        is List<*> -> v.joinToString(prefix = "[", postfix = "]") { encodeValue(it) }
        is Map<*, *> -> buildObject(v.entries.map { (k, mv) -> k.toString() to mv })
        else -> quote(v.toString())
    }

    private class Parser(private val s: String) {
        private var pos = 0

        fun isAtEnd(): Boolean = pos >= s.length

        fun skipWs() {
            while (pos < s.length && s[pos].isWhitespace()) pos++
        }

        fun parseValue(): Any? {
            skipWs()
            if (pos >= s.length) throw IllegalArgumentException("Unexpected EOF")
            return when (val ch = s[pos]) {
                '{' -> parseObjectInternal()
                '[' -> parseArrayInternal()
                '"' -> parseStringInternal()
                't' -> {
                    expectLiteral("true")
                    true
                }
                'f' -> {
                    expectLiteral("false")
                    false
                }
                'n' -> {
                    expectLiteral("null")
                    null
                }
                '-', in '0'..'9' -> parseNumberInternal()
                else -> throw IllegalArgumentException("Unexpected char $ch at $pos")
            }
        }

        private fun parseObjectInternal(): Map<String, Any?> {
            pos++ // '{'
            skipWs()
            val out = LinkedHashMap<String, Any?>()
            if (pos < s.length && s[pos] == '}') {
                pos++
                return out
            }
            while (true) {
                skipWs()
                if (pos >= s.length || s[pos] != '"') throw IllegalArgumentException("Expected key at $pos")
                val key = parseStringInternal()
                skipWs()
                if (pos >= s.length || s[pos] != ':') throw IllegalArgumentException("Expected ':' at $pos")
                pos++
                val value = parseValue()
                out[key] = value
                skipWs()
                if (pos >= s.length) throw IllegalArgumentException("Unterminated object")
                when (s[pos]) {
                    ',' -> pos++
                    '}' -> {
                        pos++
                        return out
                    }
                    else -> throw IllegalArgumentException("Expected ',' or '}' at $pos")
                }
            }
        }

        private fun parseArrayInternal(): List<Any?> {
            pos++ // '['
            skipWs()
            val out = ArrayList<Any?>()
            if (pos < s.length && s[pos] == ']') {
                pos++
                return out
            }
            while (true) {
                out.add(parseValue())
                skipWs()
                if (pos >= s.length) throw IllegalArgumentException("Unterminated array")
                when (s[pos]) {
                    ',' -> pos++
                    ']' -> {
                        pos++
                        return out
                    }
                    else -> throw IllegalArgumentException("Expected ',' or ']' at $pos")
                }
            }
        }

        private fun parseStringInternal(): String {
            pos++ // '"'
            val sb = StringBuilder()
            while (pos < s.length) {
                val ch = s[pos++]
                when (ch) {
                    '"' -> return sb.toString()
                    '\\' -> {
                        if (pos >= s.length) throw IllegalArgumentException("Unterminated escape")
                        when (val esc = s[pos++]) {
                            '"' -> sb.append('"')
                            '\\' -> sb.append('\\')
                            '/' -> sb.append('/')
                            'b' -> sb.append('\b')
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (pos + 4 > s.length) throw IllegalArgumentException("Bad unicode escape")
                                val hex = s.substring(pos, pos + 4)
                                pos += 4
                                sb.append(hex.toInt(16).toChar())
                            }
                            else -> throw IllegalArgumentException("Invalid escape \\$esc")
                        }
                    }
                    else -> sb.append(ch)
                }
            }
            throw IllegalArgumentException("Unterminated string")
        }

        private fun parseNumberInternal(): Number {
            val start = pos
            if (s[pos] == '-') pos++
            while (pos < s.length && s[pos] in '0'..'9') pos++
            var isFloat = false
            if (pos < s.length && s[pos] == '.') {
                isFloat = true
                pos++
                while (pos < s.length && s[pos] in '0'..'9') pos++
            }
            if (pos < s.length && (s[pos] == 'e' || s[pos] == 'E')) {
                isFloat = true
                pos++
                if (pos < s.length && (s[pos] == '+' || s[pos] == '-')) pos++
                while (pos < s.length && s[pos] in '0'..'9') pos++
            }
            val token = s.substring(start, pos)
            return if (isFloat) token.toDouble() else token.toLong()
        }

        private fun expectLiteral(lit: String) {
            if (!s.startsWith(lit, pos)) throw IllegalArgumentException("Expected $lit at $pos")
            pos += lit.length
        }
    }
}
