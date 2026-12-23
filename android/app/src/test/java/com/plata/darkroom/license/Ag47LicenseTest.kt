package com.plata.darkroom.license

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.InetAddress
import java.net.ServerSocket
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.PrivateKey
import java.security.Signature
import java.util.Base64
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread

class Ag47LicenseTest {

    // ---------- 1. Crockford Base32 + CRC-10 ----------

    @Test
    fun crockfordExtractFromWechatAndTaobaoMessagesWithNormalization() {
        val body16 = "AG47K9M2P5Q8R3TV" // All valid Crockford Base32 chars
        val check2 = Ag47LicenseCore.crockfordCrc10(body16)
        assertEquals("Server JS reference CRC-10 parity check #1", "BY", check2)
        val canonical = "AG47-K9M2-P5Q8-R3TV-$check2"

        // Direct formatted code
        val direct = Ag47LicenseCore.extractAndValidateCode(canonical)
        assertEquals(CodeParseResult.Valid(canonical), direct)

        // Full WeChat / Taobao shipping message with Chinese, spaces, lowercase, O->0, I/L->1
        val bodyWithZeroOne = "0123456789ABCDEF"
        val checkZeroOne = Ag47LicenseCore.crockfordCrc10(bodyWithZeroOne)
        assertEquals("Server JS reference CRC-10 parity check #2", "KS", checkZeroOne)
        val expectedZeroOne = "0123-4567-89AB-CDEF-$checkZeroOne"
        val messyMessage = """
            【淘宝自动发货】感谢购买 Ag47+ 永久买断版！
            您的专属激活码：oI23 - 4567 89ab cdef ${checkZeroOne.lowercase()}
            温馨提示：请复制到 App 内激活，支持 2 台设备。
        """.trimIndent()
        val parsed = Ag47LicenseCore.extractAndValidateCode(messyMessage)
        assertEquals(CodeParseResult.Valid(expectedZeroOne), parsed)

        // L -> 1 normalization check
        val messyL = "O l 2 3 - 4 5 6 7 - 8 9 A B - C D E F - $checkZeroOne"
        assertEquals(CodeParseResult.Valid(expectedZeroOne), Ag47LicenseCore.extractAndValidateCode(messyL))
    }

    @Test
    fun crockfordRejectsShortCodesTyposAndInvalidChars() {
        // Short code
        val shortRes = Ag47LicenseCore.extractAndValidateCode("AG47-K9M2")
        assertTrue(shortRes is CodeParseResult.Invalid)
        assertTrue((shortRes as CodeParseResult.Invalid).errorMessage.contains("位数不足"))

        // Single-char typo in body fails CRC-10
        val body16 = "AG47K9M2P5Q8R3TV"
        val check2 = Ag47LicenseCore.crockfordCrc10(body16)
        val typo = "AG47-K9M2-P5Q8-R3TW-$check2" // V -> W
        assertTrue(Ag47LicenseCore.extractAndValidateCode(typo) is CodeParseResult.Invalid)

        // Invalid Crockford char 'U'
        assertTrue(Ag47LicenseCore.extractAndValidateCode("UUUU-UUUU-UUUU-UUUU-UU") is CodeParseResult.Invalid)
    }

    // ---------- 2. Pure-Kotlin Ed25519 Verifier (RFC 8032 + Java 17 Cross-Check) ----------

    @Test
    fun ed25519MatchesOfficialRfc8032VectorsAndPinnedProductionKey() {
        // RFC 8032 Section 7.1 Test Vector 1 (empty message)
        val pk1 = hexToBytes("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
        val sig1 = hexToBytes(
            "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155" +
                "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"
        )
        assertTrue("RFC 8032 TV1 must verify", Ed25519Verifier.verify(pk1, ByteArray(0), sig1))
        assertFalse("Tampered message must fail TV1", Ed25519Verifier.verify(pk1, byteArrayOf(0x01), sig1))

        // RFC 8032 Section 7.1 Test Vector 2 (message = 0x72)
        val pk2 = hexToBytes("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c")
        val sig2 = hexToBytes(
            "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da" +
                "085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00"
        )
        assertTrue("RFC 8032 TV2 must verify", Ed25519Verifier.verify(pk2, byteArrayOf(0x72), sig2))

        // Verify pinned production ag47 public key is exact 32 bytes
        val prodPub = Base64.getDecoder().decode(Ag47LicenseCore.EMBEDDED_ED25519_PUBLIC_KEY_B64)
        assertEquals(32, prodPub.size)
        // Random 64-byte signature must fail cleanly without throwing
        assertFalse(Ed25519Verifier.verify(prodPub, "test".toByteArray(), ByteArray(64)))
    }

    @Test
    fun offlineCertVerificationAcceptsValidAndRejectsTamperedCrossAppWrongDeviceExpiredClock() {
        val kp = generateJavaEd25519KeyPair()
        val pubB64 = extractRawEd25519PubB64(kp)
        val fpParts = listOf("aaa111222333444555666777", "bbb111222333444555666777", "ccc111222333444555666777")
        val now = 1_800_000_000L

        val validCert = signTestCert(
            privateKey = kp.private,
            appId = "ag47",
            fpParts = fpParts,
            issuedAt = now - 3600L,
            graceUntil = now + 10L * 86400L,
            expiresAt = null
        )

        // 1) Valid 3/3 match, plenty of grace left
        val okRes = Ag47LicenseCore.verifySignedCertificate(
            cert = validCert,
            localFpParts = fpParts,
            nowEpochSec = now,
            embeddedPublicKeyB64 = pubB64
        )
        assertTrue(okRes is LicenseVerificationResult.Valid)
        assertFalse((okRes as LicenseVerificationResult.Valid).needsSilentRenewal)
        assertEquals("ag47", okRes.payload.appId)

        // 2) Valid 2/3 match (survives reinstall changing install_id factor 3)
        val ok2of3 = Ag47LicenseCore.verifySignedCertificate(
            cert = validCert,
            localFpParts = listOf(fpParts[0], fpParts[1], "different_after_reinstall"),
            nowEpochSec = now,
            embeddedPublicKeyB64 = pubB64
        )
        assertTrue("2-of-3 hardware match must succeed", ok2of3 is LicenseVerificationResult.Valid)

        // 3) 1/3 match -> REJECT
        val bad1of3 = Ag47LicenseCore.verifySignedCertificate(
            cert = validCert,
            localFpParts = listOf(fpParts[0], "changed_hw", "changed_install"),
            nowEpochSec = now,
            embeddedPublicKeyB64 = pubB64
        )
        assertTrue(bad1of3 is LicenseVerificationResult.Invalid)
        assertEquals(VerificationErrorCode.FINGERPRINT_MISMATCH, (bad1of3 as LicenseVerificationResult.Invalid).code)

        // 4) Tampered payload JSON -> REJECT
        val tamperedCert = validCert.copy(payloadJson = validCert.payloadJson.replace("lifetime_v2", "team"))
        val tamperedRes = Ag47LicenseCore.verifySignedCertificate(
            cert = tamperedCert,
            localFpParts = fpParts,
            nowEpochSec = now,
            embeddedPublicKeyB64 = pubB64
        )
        assertTrue(tamperedRes is LicenseVerificationResult.Invalid)
        assertEquals(VerificationErrorCode.INVALID_SIGNATURE, (tamperedRes as LicenseVerificationResult.Invalid).code)

        // 5) Signed with different key (attacker self-signed) -> REJECT
        val attackerKp = generateJavaEd25519KeyPair()
        val attackerCert = signTestCert(attackerKp.private, "ag47", fpParts, now - 60, now + 10 * 86400L, null)
        val attackerRes = Ag47LicenseCore.verifySignedCertificate(
            cert = attackerCert,
            localFpParts = fpParts,
            nowEpochSec = now,
            embeddedPublicKeyB64 = pubB64
        )
        assertTrue(attackerRes is LicenseVerificationResult.Invalid)
        assertEquals(VerificationErrorCode.INVALID_SIGNATURE, (attackerRes as LicenseVerificationResult.Invalid).code)

        // 6) Cross-app certificate (`app_id = "gaoren-tiku"`) -> REJECT
        val crossAppCert = signTestCert(kp.private, "gaoren-tiku", fpParts, now - 60, now + 10 * 86400L, null)
        val crossAppRes = Ag47LicenseCore.verifySignedCertificate(
            cert = crossAppCert,
            localFpParts = fpParts,
            nowEpochSec = now,
            embeddedPublicKeyB64 = pubB64
        )
        assertTrue(crossAppRes is LicenseVerificationResult.Invalid)
        assertEquals(VerificationErrorCode.APP_ID_MISMATCH, (crossAppRes as LicenseVerificationResult.Invalid).code)

        // 7) Grace remaining < 3 days -> Valid + needsSilentRenewal = true
        val nearGraceCert = signTestCert(kp.private, "ag47", fpParts, now - 10 * 86400L, now + 2 * 86400L, null)
        val nearGraceRes = Ag47LicenseCore.verifySignedCertificate(
            cert = nearGraceCert,
            localFpParts = fpParts,
            nowEpochSec = now,
            embeddedPublicKeyB64 = pubB64
        )
        assertTrue(nearGraceRes is LicenseVerificationResult.Valid)
        assertTrue((nearGraceRes as LicenseVerificationResult.Valid).needsSilentRenewal)

        // 8) Grace expired -> REJECT
        val graceExpiredRes = Ag47LicenseCore.verifySignedCertificate(
            cert = nearGraceCert,
            localFpParts = fpParts,
            nowEpochSec = now + 3 * 86400L,
            embeddedPublicKeyB64 = pubB64
        )
        assertTrue(graceExpiredRes is LicenseVerificationResult.Invalid)
        assertEquals(VerificationErrorCode.GRACE_EXPIRED, (graceExpiredRes as LicenseVerificationResult.Invalid).code)

        // 9) Hard expires_at reached -> REJECT
        val timedCert = signTestCert(kp.private, "ag47", fpParts, now - 1000, now + 14 * 86400L, now + 500)
        val expiredRes = Ag47LicenseCore.verifySignedCertificate(
            cert = timedCert,
            localFpParts = fpParts,
            nowEpochSec = now + 600,
            embeddedPublicKeyB64 = pubB64
        )
        assertTrue(expiredRes is LicenseVerificationResult.Invalid)
        assertEquals(VerificationErrorCode.EXPIRED, (expiredRes as LicenseVerificationResult.Invalid).code)

        // 10) Clock rollback -> REJECT
        val rollbackRes = Ag47LicenseCore.verifySignedCertificate(
            cert = validCert,
            localFpParts = fpParts,
            nowEpochSec = now,
            embeddedPublicKeyB64 = pubB64,
            lastSeenClockUtc = now + 7200L
        )
        assertTrue(rollbackRes is LicenseVerificationResult.Invalid)
        assertEquals(VerificationErrorCode.CLOCK_ROLLBACK, (rollbackRes as LicenseVerificationResult.Invalid).code)
    }

    // ---------- 3. End-to-End 409 Unbind + Retry, 403/429 Risk, Silent Renewal ----------

    @Test
    fun activate409UnbindAutoRetryAndFailClosedOnTamperedCert() {
        val kp = generateJavaEd25519KeyPair()
        val pubB64 = extractRawEd25519PubB64(kp)
        val fp = DeviceFingerprint(
            fpParts = listOf("fp_part_0_android", "fp_part_1_hw", "fp_part_2_install"),
            fpHash = "abcdef0123456789abcdef0123456789",
            deviceName = "Xiaomi 14 Ultra",
            platform = "Android"
        )
        val now = 1_800_000_000L
        val validCode = makeValidCode("AG47TEST12345678")
        val oldFpHash = "99998888777766665555444433332222"

        val unboundOnce = AtomicInteger(0)
        val recordedPaths = CopyOnWriteArrayList<Pair<String, String>>()

        withMockServer({ path, body ->
            recordedPaths.add(path to body)
            when (path) {
                "/api/v1/activate" -> {
                    val reqObj = MinimalJson.parseObject(body)!!
                    assertEquals("ag47", reqObj.string("app_id"))
                    assertEquals(validCode, reqObj.string("rawCode"))
                    assertEquals(fp.fpHash, reqObj.string("fp_hash"))
                    assertEquals("Android", reqObj.string("platform"))
                    if (unboundOnce.get() == 0) {
                        409 to """{"ok":false,"error":"该激活码已绑定 2/2 台设备，请先移出闲置旧设备后再激活。","devices":[{"fp_hash":"$oldFpHash","device_name":"Old Pixel 7","bound_at":1790000000},{"fp_hash":"1111222233334444","device_name":"Backup Phone","bound_at":1795000000}]}"""
                    } else {
                        val cert = signTestCert(kp.private, "ag47", fp.fpParts, now - 10, now + 14 * 86400L, null)
                        200 to MinimalJson.buildObject(
                            listOf(
                                "ok" to true,
                                "cert" to mapOf(
                                    "payload_json" to cert.payloadJson,
                                    "signature_b64" to cert.signatureB64
                                ),
                                "devices" to listOf(
                                    mapOf("fp_hash" to fp.fpHash, "device_name" to fp.deviceName, "bound_at" to now)
                                )
                            )
                        )
                    }
                }
                "/api/v1/unbind" -> {
                    val reqObj = MinimalJson.parseObject(body)!!
                    assertEquals(validCode, reqObj.string("rawCode"))
                    assertEquals(oldFpHash, reqObj.string("target_fp_hash"))
                    unboundOnce.incrementAndGet()
                    200 to """{"ok":true,"rev_epoch":2,"remaining_devices":1}"""
                }
                else -> 404 to """{"ok":false,"error":"Not Found"}"""
            }
        }) { baseUrl ->
            val store = InMemoryLicenseStore()
            val client = Ag47LicenseClient(
                store = store,
                fingerprintProvider = { fp },
                appVersion = "2.9.16",
                baseUrl = baseUrl,
                embeddedPublicKeyB64 = pubB64
            )

            // Step 1: Activate hits 409 -> returns DeviceFull with bound devices, nothing persisted
            val firstRes = client.activate("淘宝自动发货：$validCode 请查收", nowEpochSec = now)
            assertTrue(firstRes is ActivateResult.DeviceFull)
            val full = firstRes as ActivateResult.DeviceFull
            assertEquals(2, full.devices.size)
            assertEquals(oldFpHash, full.devices[0].fpHash)
            assertEquals("Old Pixel 7", full.devices[0].deviceName)
            assertFalse("Must NOT unlock on 409", client.evaluateOffline(now).isLicensed)

            // Step 2: Unbind old device -> automatically retries activate -> 200 + offline verified & persisted
            val retryRes = client.unbindAndReactivate(full.canonicalCode, oldFpHash, nowEpochSec = now)
            assertTrue("Unbind + auto-retry must succeed", retryRes is ActivateResult.Success)
            val snap = client.evaluateOffline(now)
            assertTrue("Persisted cert must verify offline", snap.isLicensed)
            assertEquals("lifetime_v2", snap.payload?.plan)
            assertEquals(validCode, snap.canonicalCode)
            assertEquals(listOf("/api/v1/activate", "/api/v1/unbind", "/api/v1/activate"), recordedPaths.map { it.first })
        }

        // Verify fail-closed when server returns cross-app cert on 200
        withMockServer({ _, _ ->
            val badCrossCert = signTestCert(kp.private, "other-app", fp.fpParts, now - 10, now + 14 * 86400L, null)
            200 to MinimalJson.buildObject(
                listOf(
                    "ok" to true,
                    "cert" to mapOf("payload_json" to badCrossCert.payloadJson, "signature_b64" to badCrossCert.signatureB64)
                )
            )
        }) { baseUrl ->
            val store = InMemoryLicenseStore()
            val client = Ag47LicenseClient(
                store = store,
                fingerprintProvider = { fp },
                appVersion = "2.9.16",
                baseUrl = baseUrl,
                embeddedPublicKeyB64 = pubB64
            )
            val res = client.activate(validCode, nowEpochSec = now)
            assertTrue("Cross-app cert from server must be rejected", res is ActivateResult.Error)
            assertNull("Must not persist rejected cert", store.readCertEnvelope())
            assertFalse("Must fail closed", client.evaluateOffline(now).isLicensed)
        }
    }

    @Test
    fun handles403RiskLock429UnbindLimitAndSilentGraceRenewal() {
        val kp = generateJavaEd25519KeyPair()
        val pubB64 = extractRawEd25519PubB64(kp)
        val fp = DeviceFingerprint(
            fpParts = listOf("p0", "p1", "p2"),
            fpHash = "1234567890abcdef1234567890abcdef",
            deviceName = "Pixel 9",
            platform = "Android"
        )
        val now = 1_800_000_000L
        val code = makeValidCode("AG47R1SK98765432")

        // 403 risk lock & 429 unbind limit
        withMockServer({ path, _ ->
            when (path) {
                "/api/v1/activate" -> 403 to """{"ok":false,"risk_locked":true,"error":"检测到异常多设备共享已自动锁码，请联系客服。"}"""
                "/api/v1/unbind" -> 429 to """{"ok":false,"error":"近 30 天自助换绑次数已达上限（4 次），请联系客服。"}"""
                else -> 404 to "{}"
            }
        }) { baseUrl ->
            val client = Ag47LicenseClient(
                store = InMemoryLicenseStore(),
                fingerprintProvider = { fp },
                appVersion = "2.9.16",
                baseUrl = baseUrl,
                embeddedPublicKeyB64 = pubB64
            )
            val act403 = client.activate(code, nowEpochSec = now)
            assertTrue(act403 is ActivateResult.Forbidden)
            assertTrue((act403 as ActivateResult.Forbidden).riskLocked)
            assertTrue(act403.error.contains("锁码"))

            val unbind429 = client.unbindAndReactivate(code, "deadbeef", nowEpochSec = now)
            assertTrue(unbind429 is ActivateResult.RateLimited)
            assertTrue((unbind429 as ActivateResult.RateLimited).error.contains("4 次"))
        }

        // Silent renewal when < 3 days remain before grace_until; then revoke clears cert on 403
        val mode = AtomicInteger(0) // 0 = renew 200, 1 = revoke 403
        withMockServer({ _, _ ->
            if (mode.get() == 0) {
                val renewedCert = signTestCert(kp.private, "ag47", fp.fpParts, now, now + 14 * 86400L, null)
                200 to MinimalJson.buildObject(
                    listOf(
                        "ok" to true,
                        "cert" to mapOf("payload_json" to renewedCert.payloadJson, "signature_b64" to renewedCert.signatureB64)
                    )
                )
            } else {
                403 to """{"ok":false,"error":"该激活码已被封禁或退款作废。"}"""
            }
        }) { baseUrl ->
            val store = InMemoryLicenseStore()
            // Seed cert with only 1 day of grace remaining (< 3 days threshold)
            val expiringSoon = signTestCert(kp.private, "ag47", fp.fpParts, now - 13 * 86400L, now + 1 * 86400L, null)
            store.writeCertEnvelope(PersistedCertEnvelope(expiringSoon, code))

            val client = Ag47LicenseClient(
                store = store,
                fingerprintProvider = { fp },
                appVersion = "2.9.16",
                baseUrl = baseUrl,
                embeddedPublicKeyB64 = pubB64
            )

            assertTrue(client.evaluateOffline(now).needsSilentRenewal)
            assertTrue("Silent renewal should extend grace_until", client.silentRenewIfNeeded(nowEpochSec = now))
            val afterRenew = client.evaluateOffline(now)
            assertTrue(afterRenew.isLicensed)
            assertFalse("After 14d renewal, needsSilentRenewal should be false", afterRenew.needsSilentRenewal)
            assertEquals(now + 14 * 86400L, afterRenew.payload?.graceUntil)

            // Now simulate revocation when renewing again at day +12
            mode.set(1)
            assertFalse(client.silentRenewIfNeeded(nowEpochSec = now + 12 * 86400L))
            assertNull("403 revocation must clear persisted cert", store.readCertEnvelope())
            assertFalse(client.evaluateOffline(now + 12 * 86400L).isLicensed)
        }
    }

    // ---------- 4. Daily Anonymous Ping (CST UTC+8 Deduplication) ----------

    @Test
    fun dailyAnonymousPingDeduplicatesByBeijingDayAndIgnoresOfflineErrors() {
        val fp = DeviceFingerprint(
            fpParts = listOf("p0", "p1", "p2"),
            fpHash = "fedcba9876543210fedcba9876543210",
            deviceName = "OnePlus 13",
            platform = "Android"
        )
        val pingBodies = CopyOnWriteArrayList<String>()

        withMockServer({ path, body ->
            assertEquals("/api/v1/ping", path)
            pingBodies.add(body)
            200 to """{"ok":true,"app_id":"ag47"}"""
        }) { baseUrl ->
            val store = InMemoryLicenseStore()
            val client = Ag47LicenseClient(
                store = store,
                fingerprintProvider = { fp },
                appVersion = "2.9.16",
                baseUrl = baseUrl
            )

            // 2026-12-10 23:50:00 CST == 2026-12-10 15:50:00 UTC
            val day1LateCst = 1_796_917_800L
            assertEquals("2026-12-10", Ag47LicenseCore.formatBeijingDate(day1LateCst))
            assertTrue("First ping of CST day must send", client.sendDailyAnonymousPingIfNeeded(day1LateCst))
            assertEquals(1, pingBodies.size)
            val req1 = MinimalJson.parseObject(pingBodies[0])!!
            assertEquals("ag47", req1.string("app_id"))
            assertEquals(fp.fpHash, req1.string("fp_hash"))
            assertEquals("Android", req1.string("platform"))
            assertEquals("2.9.16", req1.string("app_version"))
            assertEquals(false, req1.bool("is_licensed"))

            // 5 minutes later (23:55:00 CST, still 2026-12-10 CST) -> deduplicated!
            assertFalse("Second ping same CST day must be skipped", client.sendDailyAnonymousPingIfNeeded(day1LateCst + 300L))
            assertEquals(1, pingBodies.size)

            // 15 minutes later (00:05:00 CST on 2026-12-11) -> new Beijing day, sends once!
            val day2EarlyCst = day1LateCst + 900L
            assertEquals("2026-12-11", Ag47LicenseCore.formatBeijingDate(day2EarlyCst))
            assertTrue("Next CST day must send again", client.sendDailyAnonymousPingIfNeeded(day2EarlyCst))
            assertEquals(2, pingBodies.size)
        }

        // Offline / unreachable port: must return false silently without throwing and NOT record day as sent
        val offlineStore = InMemoryLicenseStore()
        val offlineClient = Ag47LicenseClient(
            store = offlineStore,
            fingerprintProvider = { fp },
            appVersion = "2.9.16",
            baseUrl = "http://127.0.0.1:1",
            connectTimeoutMs = 500,
            readTimeoutMs = 500
        )
        assertFalse(offlineClient.sendDailyAnonymousPingIfNeeded(1_796_917_800L))
        assertNull("Failed offline ping must not suppress retry later the same day", offlineStore.readLastPingDayCst())
    }

    // ---------- 5. Multi-Endpoint Failover (5xx/Network/Timeout Retry, 4xx No Retry) ----------

    @Test
    fun multiEndpointFailoverRetriesOn5xxAndNetworkErrorButNeverOn4xx() {
        val kp = generateJavaEd25519KeyPair()
        val pubB64 = extractRawEd25519PubB64(kp)
        val fp = DeviceFingerprint(
            fpParts = listOf("p0", "p1", "p2"),
            fpHash = "a1b2c3d4e5f607081122334455667788",
            deviceName = "Pixel 9 Pro",
            platform = "Android"
        )
        val now = 1_800_000_000L
        val code = makeValidCode("AG47FA1L0VER1234")

        // 1) URL list parsing (comma/semicolon/whitespace + dedupe + trailing slash trim)
        val cands = Ag47LicenseCore.resolveLicenseApiCandidates(
            "https://license.foxlaoy.com/, https://backup.foxlaoy.com/",
            "https://license.foxlaoy.com; https://backup2.foxlaoy.com"
        )
        assertEquals(
            listOf("https://license.foxlaoy.com", "https://backup.foxlaoy.com", "https://backup2.foxlaoy.com"),
            cands
        )

        // 2) Primary 502 -> automatically fails over to Backup 200 and verifies cert!
        val primaryHits = AtomicInteger(0)
        val backupHits = AtomicInteger(0)
        withMockServer({ _, _ ->
            primaryHits.incrementAndGet()
            502 to """{"ok":false,"error":"Bad Gateway"}"""
        }) { primaryUrl ->
            withMockServer({ _, _ ->
                backupHits.incrementAndGet()
                val cert = signTestCert(kp.private, "ag47", fp.fpParts, now - 5, now + 14 * 86400L, null)
                200 to MinimalJson.buildObject(
                    listOf(
                        "ok" to true,
                        "cert" to mapOf("payload_json" to cert.payloadJson, "signature_b64" to cert.signatureB64)
                    )
                )
            }) { backupUrl ->
                val store = InMemoryLicenseStore()
                val client = Ag47LicenseClient(
                    store = store,
                    fingerprintProvider = { fp },
                    appVersion = "2.9.16",
                    baseUrl = "$primaryUrl, $backupUrl",
                    embeddedPublicKeyB64 = pubB64,
                    connectTimeoutMs = 2000,
                    readTimeoutMs = 2000
                )
                val res = client.activate(code, nowEpochSec = now)
                assertTrue("502 on primary must fail over to backup", res is ActivateResult.Success)
                assertEquals(1, primaryHits.get())
                assertEquals(1, backupHits.get())
                assertTrue(client.evaluateOffline(now).isLicensed)
            }
        }

        // 3) Unreachable primary port -> automatically fails over to Backup 200
        backupHits.set(0)
        withMockServer({ _, _ ->
            backupHits.incrementAndGet()
            val cert = signTestCert(kp.private, "ag47", fp.fpParts, now - 5, now + 14 * 86400L, null)
            200 to MinimalJson.buildObject(
                listOf(
                    "ok" to true,
                    "cert" to mapOf("payload_json" to cert.payloadJson, "signature_b64" to cert.signatureB64)
                )
            )
        }) { backupUrl ->
            val store = InMemoryLicenseStore()
            val client = Ag47LicenseClient(
                store = store,
                fingerprintProvider = { fp },
                appVersion = "2.9.16",
                baseUrl = "http://127.0.0.1:1, $backupUrl",
                embeddedPublicKeyB64 = pubB64,
                connectTimeoutMs = 1000,
                readTimeoutMs = 1000
            )
            val res = client.activate(code, nowEpochSec = now)
            assertTrue("Network error on primary must fail over to backup", res is ActivateResult.Success)
            assertEquals(1, backupHits.get())
        }

        // 4) Primary 403 business error -> MUST NOT retry backup!
        primaryHits.set(0)
        backupHits.set(0)
        withMockServer({ _, _ ->
            primaryHits.incrementAndGet()
            403 to """{"ok":false,"risk_locked":true,"error":"风控锁码"}"""
        }) { primaryUrl ->
            withMockServer({ _, _ ->
                backupHits.incrementAndGet()
                200 to "{}"
            }) { backupUrl ->
                val client = Ag47LicenseClient(
                    store = InMemoryLicenseStore(),
                    fingerprintProvider = { fp },
                    appVersion = "2.9.16",
                    baseUrl = "$primaryUrl,$backupUrl",
                    embeddedPublicKeyB64 = pubB64
                )
                val res = client.activate(code, nowEpochSec = now)
                assertTrue(res is ActivateResult.Forbidden)
                assertEquals(1, primaryHits.get())
                assertEquals("4xx must NEVER fail over to backup endpoint", 0, backupHits.get())
            }
        }
    }

    // ---------- 6. Pure-Offline Emergency Rescue Token (GR-OFFLINE-V1) ----------

    @Test
    fun offlineRescueTokenVerifiesZeroNetworkSupportsFpPrefixAnd31DayOfflineAnyCap() {
        val kp = generateJavaEd25519KeyPair()
        val pubB64 = extractRawEd25519PubB64(kp)
        val fp = DeviceFingerprint(
            fpParts = listOf("p0", "p1", "p2"),
            fpHash = "a1b2c3d4e5f607081122334455667788",
            deviceName = "Offline Camera Phone",
            platform = "Android"
        )
        val otherFp = fp.copy(fpHash = "ffffffff000000001122334455667788")
        val now = 1_800_000_000L

        fun buildOfflineToken(
            appId: String,
            fpPart0: String,
            issuedAt: Long,
            expiresAt: Long?,
            graceUntil: Long,
            signingKey: PrivateKey = kp.private
        ): String {
            val cert = signTestCert(
                privateKey = signingKey,
                appId = appId,
                fpParts = listOf(fpPart0, "", ""),
                issuedAt = issuedAt,
                graceUntil = graceUntil,
                expiresAt = expiresAt,
                plan = "offline_rescue",
                licId = "OFF-AG4701"
            )
            val pB64u = Base64.getUrlEncoder().withoutPadding()
                .encodeToString(cert.payloadJson.toByteArray(Charsets.UTF_8))
            val sigRaw = Base64.getDecoder().decode(cert.signatureB64)
            val sB64u = Base64.getUrlEncoder().withoutPadding().encodeToString(sigRaw)
            return "GR-OFFLINE-V1.$pB64u.$sB64u"
        }

        // Point client at unreachable port 1 -> proves ZERO network calls are attempted!
        val store = InMemoryLicenseStore()
        val client = Ag47LicenseClient(
            store = store,
            fingerprintProvider = { fp },
            appVersion = "2.9.16",
            baseUrl = "http://127.0.0.1:1",
            embeddedPublicKeyB64 = pubB64,
            connectTimeoutMs = 300,
            readTimeoutMs = 300
        )

        // 1) Single-device FP_PREFIX (8-char prefix) embedded inside WeChat support text -> unlocks offline!
        val singleDevToken = buildOfflineToken(
            appId = "ag47",
            fpPart0 = "FP_PREFIX:A1B2C3D4",
            issuedAt = now - 60,
            expiresAt = null,
            graceUntil = now + 3650L * 86400L
        )
        val res1 = client.activate("断网应急凭证如下，直接粘贴：\n$singleDevToken\n无需联网", nowEpochSec = now)
        assertTrue("Valid FP_PREFIX GR-OFFLINE-V1 must activate with zero network", res1 is ActivateResult.Success)
        assertTrue(client.evaluateOffline(now).isLicensed)
        assertEquals("offline_rescue", client.evaluateOffline(now).payload?.plan)

        // 2) Wrong device with same FP_PREFIX token -> REJECT
        val otherClient = Ag47LicenseClient(
            store = InMemoryLicenseStore(),
            fingerprintProvider = { otherFp },
            appVersion = "2.9.16",
            baseUrl = "http://127.0.0.1:1",
            embeddedPublicKeyB64 = pubB64
        )
        val wrongDevRes = otherClient.activate(singleDevToken, nowEpochSec = now)
        assertTrue("FP_PREFIX mismatch must reject", wrongDevRes is ActivateResult.Error)
        assertFalse(otherClient.evaluateOffline(now).isLicensed)

        // 3) Too-short FP_PREFIX (< 8 chars) -> REJECT
        val shortPrefixToken = buildOfflineToken("ag47", "FP_PREFIX:a1b2c3", now - 60, null, now + 30 * 86400L)
        assertTrue(client.activate(shortPrefixToken, nowEpochSec = now) is ActivateResult.Error)

        // 4) Cross-app GR-OFFLINE-V1 (`app_id = "gaoren-tiku"`) -> REJECT
        val crossAppToken = buildOfflineToken("gaoren-tiku", "FP_PREFIX:a1b2c3d4", now - 60, null, now + 30 * 86400L)
        assertTrue(client.activate(crossAppToken, nowEpochSec = now) is ActivateResult.Error)

        // 5) OFFLINE_ANY universal rescue <= 31 days -> ALLOW on any device
        val okAnyToken = buildOfflineToken(
            appId = "ag47",
            fpPart0 = "OFFLINE_ANY",
            issuedAt = now - 60,
            expiresAt = now - 60 + 14L * 86400L,
            graceUntil = now - 60 + 14L * 86400L
        )
        val okAnyRes = otherClient.activate(okAnyToken, nowEpochSec = now)
        assertTrue("<=31d OFFLINE_ANY must succeed on any device", okAnyRes is ActivateResult.Success)
        assertTrue(otherClient.evaluateOffline(now).isLicensed)

        // 6) OFFLINE_ANY > 31 days OR lifetime (expires_at == null) -> REJECT
        val badAny35d = buildOfflineToken(
            appId = "ag47",
            fpPart0 = "OFFLINE_ANY",
            issuedAt = now - 60,
            expiresAt = now - 60 + 35L * 86400L,
            graceUntil = now - 60 + 35L * 86400L
        )
        val badAnyLifetime = buildOfflineToken(
            appId = "ag47",
            fpPart0 = "OFFLINE_ANY",
            issuedAt = now - 60,
            expiresAt = null,
            graceUntil = now + 365L * 86400L
        )
        val freshStoreClient = Ag47LicenseClient(
            store = InMemoryLicenseStore(),
            fingerprintProvider = { otherFp },
            appVersion = "2.9.16",
            baseUrl = "http://127.0.0.1:1",
            embeddedPublicKeyB64 = pubB64
        )
        assertTrue(">31d OFFLINE_ANY must reject", freshStoreClient.activate(badAny35d, nowEpochSec = now) is ActivateResult.Error)
        assertTrue("Lifetime OFFLINE_ANY must reject", freshStoreClient.activate(badAnyLifetime, nowEpochSec = now) is ActivateResult.Error)
        assertFalse(freshStoreClient.evaluateOffline(now).isLicensed)

        // 7) Tampered signature on GR-OFFLINE-V1 -> REJECT
        val attackerKp = generateJavaEd25519KeyPair()
        val forgedToken = buildOfflineToken("ag47", "FP_PREFIX:a1b2c3d4", now - 60, null, now + 30 * 86400L, signingKey = attackerKp.private)
        assertTrue(freshStoreClient.activate(forgedToken, nowEpochSec = now) is ActivateResult.Error)
    }

    // ---------- Test Helpers ----------

    private class InMemoryLicenseStore : Ag47LicenseStore {
        private var envelope: PersistedCertEnvelope? = null
        private var clockUtc: Long? = null
        private var lastPingDay: String? = null

        override fun readCertEnvelope(): PersistedCertEnvelope? = envelope
        override fun writeCertEnvelope(envelope: PersistedCertEnvelope) { this.envelope = envelope }
        override fun clearCertEnvelope() { this.envelope = null }
        override fun readClockHighWaterUtc(): Long? = clockUtc
        override fun writeClockHighWaterUtc(utcSec: Long) { this.clockUtc = utcSec }
        override fun readLastPingDayCst(): String? = lastPingDay
        override fun writeLastPingDayCst(dayCst: String) { this.lastPingDay = dayCst }
    }

    private fun makeValidCode(body16: String): String {
        val clean = body16.uppercase().replace('O', '0').replace('I', '1').replace('L', '1')
        val check = Ag47LicenseCore.crockfordCrc10(clean)
        return "${clean.substring(0, 4)}-${clean.substring(4, 8)}-${clean.substring(8, 12)}-${clean.substring(12, 16)}-$check"
    }

    private fun generateJavaEd25519KeyPair(): KeyPair {
        val kpg = KeyPairGenerator.getInstance("Ed25519")
        return kpg.generateKeyPair()
    }

    private fun extractRawEd25519PubB64(kp: KeyPair): String {
        val spki = kp.public.encoded
        // Ed25519 X.509 SPKI DER is 12-byte header + 32-byte raw public key
        val raw32 = spki.copyOfRange(spki.size - 32, spki.size)
        return Base64.getEncoder().encodeToString(raw32)
    }

    private fun signTestCert(
        privateKey: PrivateKey,
        appId: String,
        fpParts: List<String>,
        issuedAt: Long,
        graceUntil: Long,
        expiresAt: Long?,
        plan: String = "lifetime_v2",
        licId: String = "LIC-AG47TEST01"
    ): SignedLicenseCert {
        val payloadJson = MinimalJson.buildObject(
            listOf(
                "app_id" to appId,
                "lic_id" to licId,
                "plan" to plan,
                "features" to listOf("all_pro_local"),
                "fp_parts" to fpParts,
                "issued_at" to issuedAt,
                "expires_at" to expiresAt,
                "grace_until" to graceUntil,
                "rev_epoch" to 1
            )
        )
        val signer = Signature.getInstance("Ed25519")
        signer.initSign(privateKey)
        signer.update(payloadJson.toByteArray(Charsets.UTF_8))
        val sig = signer.sign()
        return SignedLicenseCert(
            payloadJson = payloadJson,
            signatureB64 = Base64.getEncoder().encodeToString(sig)
        )
    }

    private fun hexToBytes(hex: String): ByteArray {
        val out = ByteArray(hex.length / 2)
        for (i in out.indices) {
            out[i] = hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
        return out
    }

    private fun withMockServer(
        handler: (path: String, body: String) -> Pair<Int, String>,
        block: (baseUrl: String) -> Unit
    ) {
        val server = ServerSocket(0, 16, InetAddress.getByName("127.0.0.1"))
        val running = AtomicInteger(1)
        val worker = thread(isDaemon = true) {
            while (running.get() == 1) {
                val sock = try {
                    server.accept()
                } catch (_: Exception) {
                    break
                }
                try {
                    sock.use { s ->
                        val reader = BufferedReader(InputStreamReader(s.getInputStream(), Charsets.UTF_8))
                        val requestLine = reader.readLine() ?: return@use
                        val path = requestLine.split(" ").getOrNull(1) ?: "/"
                        var contentLength = 0
                        while (true) {
                            val line = reader.readLine() ?: break
                            if (line.isEmpty()) break
                            if (line.startsWith("Content-Length:", ignoreCase = true)) {
                                contentLength = line.substringAfter(":").trim().toIntOrNull() ?: 0
                            }
                        }
                        val bodyChars = CharArray(contentLength)
                        var read = 0
                        while (read < contentLength) {
                            val n = reader.read(bodyChars, read, contentLength - read)
                            if (n <= 0) break
                            read += n
                        }
                        val body = String(bodyChars, 0, read)
                        val (status, respJson) = handler(path, body)
                        val respBytes = respJson.toByteArray(Charsets.UTF_8)
                        val statusText = when (status) {
                            200 -> "OK"
                            403 -> "Forbidden"
                            409 -> "Conflict"
                            429 -> "Too Many Requests"
                            else -> "Error"
                        }
                        val header = "HTTP/1.1 $status $statusText\r\n" +
                            "Content-Type: application/json; charset=utf-8\r\n" +
                            "Content-Length: ${respBytes.size}\r\n" +
                            "Connection: close\r\n\r\n"
                        val out = s.getOutputStream()
                        out.write(header.toByteArray(Charsets.US_ASCII))
                        out.write(respBytes)
                        out.flush()
                    }
                } catch (_: Exception) {
                    // ignore test socket close
                }
            }
        }
        try {
            block("http://127.0.0.1:${server.localPort}")
        } finally {
            running.set(0)
            runCatching { server.close() }
            worker.join(2000)
        }
    }

    @Test
    fun officialBuyAndRedeemUrlsPinnedAndPlayIsolated() {
        assertEquals("https://ag47.foxlaoy.com/buy", Ag47LicenseCore.OFFICIAL_BUY_URL)
        assertEquals("https://ag47.foxlaoy.com/#redeem", Ag47LicenseCore.OFFICIAL_REDEEM_URL)
        assertTrue(Ag47LicenseCore.OFFICIAL_BUY_URL.startsWith("https://ag47.foxlaoy.com/"))
        assertTrue(Ag47LicenseCore.OFFICIAL_REDEEM_URL.startsWith("https://ag47.foxlaoy.com/"))

        when (com.plata.darkroom.BuildConfig.DISTRIBUTION_CHANNEL) {
            "direct" -> {
                assertTrue(com.plata.darkroom.BuildConfig.PAYWALL_ENABLED)
                assertTrue(com.plata.darkroom.BuildConfig.ENABLE_LICENSE_CODE)
            }
            "direct-free" -> {
                assertFalse(com.plata.darkroom.BuildConfig.PAYWALL_ENABLED)
                assertTrue(com.plata.darkroom.BuildConfig.ENABLE_LICENSE_CODE)
            }
            "play" -> {
                assertFalse(com.plata.darkroom.BuildConfig.ENABLE_LICENSE_CODE)
                assertFalse(com.plata.darkroom.BuildConfig.ENABLE_SELF_UPDATER)
            }
        }
    }

    @Test
    fun defaultBackupEndpointTimeoutAndWifiFallbackErrorGuidance() {
        assertEquals("https://license.foxlaoylab.cn", Ag47LicenseCore.LICENSE_API_BACKUP)
        assertEquals(10_000, Ag47LicenseCore.DEFAULT_FAILOVER_TIMEOUT_MS)

        val fp = DeviceFingerprint(
            fpParts = listOf("p0", "p1", "p2"),
            fpHash = "a1b2c3d4e5f607081122334455667788",
            deviceName = "Pixel 9 Pro",
            platform = "Android"
        )
        val prodClient = Ag47LicenseClient(
            store = InMemoryLicenseStore(),
            fingerprintProvider = { fp },
            appVersion = "2.9.30"
        )
        assertEquals(
            listOf("https://license.foxlaoy.com", "https://license.foxlaoylab.cn"),
            prodClient.apiCandidates
        )

        val offlineClient = Ag47LicenseClient(
            store = InMemoryLicenseStore(),
            fingerprintProvider = { fp },
            appVersion = "2.9.30",
            baseUrl = "http://127.0.0.1:1",
            connectTimeoutMs = 300,
            readTimeoutMs = 300
        )
        val res = offlineClient.activate(makeValidCode("AG47W1F1TEST1234"), nowEpochSec = 1_800_000_000L)
        assertTrue(res is ActivateResult.Error)
        val msg = (res as ActivateResult.Error).error
        assertTrue("Network error must guide users to try 4G/5G on restricted Wi-Fi: $msg", msg.contains("4G/5G"))
    }
}
