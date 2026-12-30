package com.plata.darkroom.license

import android.annotation.SuppressLint
import android.content.Context
import android.os.Build
import android.provider.Settings
import com.plata.darkroom.BuildConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * Android-concrete manager wrapping [Ag47LicenseClient] with:
 * - Atomic non-backed-up certificate persistence (`noBackupFilesDir/ag47_license_cert_v1.json`)
 * - 3-factor stable hardware fingerprint (`ANDROID_ID` + hardware build identity + persistent install UUID)
 * - HMAC-SHA256-protected clock rollback high-water mark
 * - Coroutine-safe IO methods for UI activation, 409 self-service unbind, background grace renewal, and daily CST ping
 */
class Ag47AndroidLicenseManager(context: Context) {

    private val appContext: Context = context.applicationContext
    private val prefs = appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val noBackupDir: File = runCatching { appContext.noBackupFilesDir }.getOrElse { appContext.filesDir }
    private val certFile = File(noBackupDir, CERT_FILE_NAME)
    private val installIdFile = File(noBackupDir, INSTALL_ID_FILE_NAME)
    private val deviceAnchorFile = File(noBackupDir, DEVICE_ANCHOR_FILE_NAME)
    private val clockFile = File(noBackupDir, CLOCK_GUARD_FILE_NAME)

    private val cachedFingerprint: DeviceFingerprint by lazy { collectAndroidFingerprint() }

    private val store = object : Ag47LicenseStore {
        override fun readCertEnvelope(): PersistedCertEnvelope? {
            if (!certFile.exists()) return null
            val raw = runCatching { certFile.readText(Charsets.UTF_8) }.getOrNull() ?: return null
            val obj = MinimalJson.parseObject(raw) ?: return null
            val payloadJson = obj.string("payload_json")?.takeIf { it.isNotEmpty() } ?: return null
            val signatureB64 = obj.string("signature_b64")?.takeIf { it.isNotEmpty() } ?: return null
            val canonicalCode = obj.string("canonical_code").orEmpty()
            return PersistedCertEnvelope(
                cert = SignedLicenseCert(payloadJson = payloadJson, signatureB64 = signatureB64),
                canonicalCode = canonicalCode
            )
        }

        override fun writeCertEnvelope(envelope: PersistedCertEnvelope) {
            if (!noBackupDir.exists()) noBackupDir.mkdirs()
            val serialized = MinimalJson.buildObject(
                listOf(
                    "payload_json" to envelope.cert.payloadJson,
                    "signature_b64" to envelope.cert.signatureB64,
                    "canonical_code" to envelope.canonicalCode
                )
            )
            val tmp = File(noBackupDir, "$CERT_FILE_NAME.tmp")
            tmp.writeText(serialized, Charsets.UTF_8)
            if (certFile.exists()) certFile.delete()
            if (!tmp.renameTo(certFile)) {
                certFile.writeText(serialized, Charsets.UTF_8)
                tmp.delete()
            }
        }

        override fun clearCertEnvelope() {
            runCatching { if (certFile.exists()) certFile.delete() }
        }

        override fun readClockHighWaterUtc(): Long? {
            val fromFile = readSignedClockFile()
            val fromPref = readSignedClockPref()
            return when {
                fromFile != null && fromPref != null -> maxOf(fromFile, fromPref)
                fromFile != null -> fromFile
                else -> fromPref
            }
        }

        override fun writeClockHighWaterUtc(utcSec: Long) {
            val mac = computeClockMac(cachedFingerprint.fpHash, utcSec)
            val payload = MinimalJson.buildObject(listOf("utc" to utcSec, "mac" to mac))
            runCatching {
                if (!noBackupDir.exists()) noBackupDir.mkdirs()
                val tmp = File(noBackupDir, "$CLOCK_GUARD_FILE_NAME.tmp")
                tmp.writeText(payload, Charsets.UTF_8)
                if (clockFile.exists()) clockFile.delete()
                if (!tmp.renameTo(clockFile)) {
                    clockFile.writeText(payload, Charsets.UTF_8)
                    tmp.delete()
                }
            }
            prefs.edit().putString(KEY_CLOCK_GUARD_JSON, payload).apply()
        }

        override fun readLastPingDayCst(): String? = prefs.getString(KEY_LAST_PING_DAY_CST, null)

        override fun writeLastPingDayCst(dayCst: String) {
            prefs.edit().putString(KEY_LAST_PING_DAY_CST, dayCst).apply()
        }
    }

    private val endpoints = Ag47LicenseCore.resolveLicenseApiCandidates(
        BuildConfig.LICENSE_API_BASE, BuildConfig.LICENSE_API_FALLBACKS
    )

    val client: Ag47LicenseClient = Ag47LicenseClient(
        store = store,
        fingerprintProvider = { cachedFingerprint },
        appVersion = BuildConfig.VERSION_NAME,
        baseUrl = endpoints.joinToString(","),
        routeProduction = BuildConfig.HISSCRAFT_HK && BuildConfig.LICENSE_API_BASE == Ag47LicenseCore.LICENSE_API_BASE
            && BuildConfig.LICENSE_API_FALLBACKS.isBlank()
    )

    fun fingerprint(): DeviceFingerprint = cachedFingerprint

    fun evaluateOffline(): OfflineLicenseSnapshot = client.evaluateOffline()

    fun isLicensedOffline(): Boolean = client.evaluateOffline().isLicensed

    suspend fun activate(rawInput: String): ActivateResult = withContext(Dispatchers.IO) {
        client.activate(rawInput)
    }

    suspend fun unbindAndReactivate(rawCode: String, targetFpHash: String): ActivateResult =
        withContext(Dispatchers.IO) {
            client.unbindAndReactivate(rawCode, targetFpHash)
        }

    suspend fun silentRenewIfNeeded(force: Boolean = false): Boolean = withContext(Dispatchers.IO) {
        client.silentRenewIfNeeded(force = force)
    }

    suspend fun sendDailyAnonymousPingIfNeeded(): Boolean = withContext(Dispatchers.IO) {
        client.sendDailyAnonymousPingIfNeeded()
    }

    fun clearLocalLicenseForTesting() {
        store.clearCertEnvelope()
    }

    @SuppressLint("HardwareIds")
    private fun collectAndroidFingerprint(): DeviceFingerprint {
        // Factor 1: ANDROID_ID (app-signing-key + device scoped, survives app reinstall on Android 8+)
        val androidIdRaw = runCatching {
            Settings.Secure.getString(appContext.contentResolver, Settings.Secure.ANDROID_ID)
        }.getOrNull()?.trim().orEmpty()
        val factor1Raw = if (androidIdRaw.length >= 8 && androidIdRaw != "9774d56d682e549c") {
            androidIdRaw
        } else {
            loadOrCreatePersistentUuid(deviceAnchorFile, KEY_DEVICE_ANCHOR_UUID)
        }

        // Factor 2: Hardware build identity
        val factor2Raw = listOf(
            Build.BRAND,
            Build.MANUFACTURER,
            Build.MODEL,
            Build.DEVICE,
            Build.BOARD,
            Build.HARDWARE
        ).joinToString("|") { it.orEmpty().trim() }

        // Factor 3: Persistent local installation UUID (survives OS OTA updates)
        val factor3Raw = loadOrCreatePersistentUuid(installIdFile, KEY_INSTALL_UUID)

        val p0 = hashFactor("android_id", factor1Raw)
        val p1 = hashFactor("hw_build", factor2Raw)
        val p2 = hashFactor("install_id", factor3Raw)
        val parts = listOf(p0, p1, p2)

        val fpHash = sha256Hex("$p0|$p1|$p2|").take(32)

        val manufacturer = Build.MANUFACTURER.orEmpty().trim()
        val model = Build.MODEL.orEmpty().trim()
        val rawName = when {
            manufacturer.isNotEmpty() && model.startsWith(manufacturer, ignoreCase = true) -> model
            manufacturer.isNotEmpty() && model.isNotEmpty() -> "$manufacturer $model"
            model.isNotEmpty() -> model
            else -> "Android Device"
        }
        val safeDeviceName = rawName
            .replace(Regex("[\\x00-\\x1f\\x7f<>`]"), "")
            .trim()
            .take(64)
            .ifEmpty { "Android Device" }

        return DeviceFingerprint(
            fpParts = parts,
            fpHash = fpHash,
            deviceName = safeDeviceName,
            platform = "Android"
        )
    }

    private fun loadOrCreatePersistentUuid(file: File, prefKey: String): String {
        val fromFile = runCatching {
            if (file.exists()) file.readText(Charsets.UTF_8).trim() else ""
        }.getOrDefault("")
        if (fromFile.length >= 16) {
            if (prefs.getString(prefKey, null) != fromFile) {
                prefs.edit().putString(prefKey, fromFile).apply()
            }
            return fromFile
        }
        val fromPref = prefs.getString(prefKey, null)?.trim().orEmpty()
        if (fromPref.length >= 16) {
            runCatching {
                if (!noBackupDir.exists()) noBackupDir.mkdirs()
                file.writeText(fromPref, Charsets.UTF_8)
            }
            return fromPref
        }
        val created = UUID.randomUUID().toString()
        runCatching {
            if (!noBackupDir.exists()) noBackupDir.mkdirs()
            file.writeText(created, Charsets.UTF_8)
        }
        prefs.edit().putString(prefKey, created).apply()
        return created
    }

    private fun readSignedClockFile(): Long? {
        if (!clockFile.exists()) return null
        val raw = runCatching { clockFile.readText(Charsets.UTF_8) }.getOrNull() ?: return null
        return parseVerifiedClockJson(raw)
    }

    private fun readSignedClockPref(): Long? {
        val raw = prefs.getString(KEY_CLOCK_GUARD_JSON, null) ?: return null
        return parseVerifiedClockJson(raw)
    }

    private fun parseVerifiedClockJson(raw: String): Long? {
        val obj = MinimalJson.parseObject(raw) ?: return null
        val utc = obj.long("utc") ?: return null
        val mac = obj.string("mac")?.trim().orEmpty()
        if (mac.isEmpty()) return null
        val expected = computeClockMac(cachedFingerprint.fpHash, utc)
        return if (constantTimeEquals(mac, expected)) utc else null
    }

    private fun computeClockMac(fpHash: String, utcSec: Long): String {
        val secret = "$CLOCK_HMAC_PEPPER:$fpHash".toByteArray(Charsets.UTF_8)
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(secret, "HmacSHA256"))
        val digest = mac.doFinal("ag47_clock_v1:$utcSec".toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }.take(32)
    }

    private fun constantTimeEquals(a: String, b: String): Boolean {
        if (a.length != b.length) return false
        var diff = 0
        for (i in a.indices) {
            diff = diff or (a[i].code xor b[i].code)
        }
        return diff == 0
    }

    private fun hashFactor(tag: String, raw: String): String {
        val trimmed = raw.trim()
        if (trimmed.isEmpty()) return ""
        return sha256Hex("$FINGERPRINT_SALT:$tag:$trimmed").take(24)
    }

    private fun sha256Hex(input: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(input.toByteArray(Charsets.UTF_8))
        return digest.joinToString("") { "%02x".format(it) }
    }

    companion object {
        private const val PREFS_NAME = "ag47_license_prefs_v1"
        private const val CERT_FILE_NAME = "ag47_license_cert_v1.json"
        private const val INSTALL_ID_FILE_NAME = "ag47_install_id_v1"
        private const val DEVICE_ANCHOR_FILE_NAME = "ag47_device_anchor_v1"
        private const val CLOCK_GUARD_FILE_NAME = "ag47_clock_guard_v1.json"
        private const val KEY_INSTALL_UUID = "install_uuid_v1"
        private const val KEY_DEVICE_ANCHOR_UUID = "device_anchor_uuid_v1"
        private const val KEY_CLOCK_GUARD_JSON = "clock_guard_json_v1"
        private const val KEY_LAST_PING_DAY_CST = "last_ping_day_cst_v1"
        private const val FINGERPRINT_SALT = "ag47-fp-v1-2026"
        private const val CLOCK_HMAC_PEPPER = "ag47-clock-guard-pepper-2026"
    }
}
