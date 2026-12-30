package com.plata.darkroom.updater

import kotlinx.coroutines.runBlocking
import com.plata.darkroom.HkRoute
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.BufferedReader
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.InputStreamReader
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.Signature
import java.security.spec.ECGenParameterSpec
import java.util.Base64
import java.util.zip.GZIPOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class PlataUpdaterDeltaTest {

    @Test
    fun deltaSelectionAndTrustedCandidatesOnly() {
        val d46 = DeltaPatchInfo(
            fromVersionCode = 46,
            fromSha256 = "8d9973ac0b1a8575d28e6198be37b57d210e6062543530bb90e3d94af1a26fc2",
            patchUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.4-b47/Ag47-Android-delta-b46-to-b47.agdelta",
            patchSha256 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
            patchSizeBytes = 1209445L
        )
        val release = UpdateReleaseInfo(
            versionCode = 47,
            versionName = "2.9.4",
            releasedAt = "2026-12-08T00:00:00Z",
            apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.4-b47/Ag47-Android-v2.9.4-Build47.apk",
            sha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            notes = "Delta OTA",
            sizeBytes = 19325422L,
            deltas = listOf(d46)
        )

        assertEquals(d46, release.deltaFor(46))
        assertEquals(null, release.deltaFor(42))

        val candidates = PlataAppUpdater.buildDownloadCandidates(d46.patchUrl)
        assertEquals(
            "Volcengine TOS Beijing direct must be candidate #0 for .agdelta",
            "https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/android-v2.9.4-b47/Ag47-Android-delta-b46-to-b47.agdelta",
            candidates[0]
        )
        assertEquals(
            "Cloudflare China proxy must be candidate #1 for .agdelta",
            "https://plata-diag.foxlaoy.com/ota/android/apk/android-v2.9.4-b47/Ag47-Android-delta-b46-to-b47.agdelta",
            candidates[1]
        )
        assertEquals(
            "GitHub direct must be candidate #2 for .agdelta",
            d46.patchUrl,
            candidates[2]
        )
        assertTrue("Every candidate must pass trusted URL allowlist", candidates.all { PlataAppUpdater.isTrustedUpdateUrl(it) })
        assertEquals("Exactly 3 trusted origins (TOS -> Cloudflare -> GitHub)", 3, candidates.size)
    }

    @Test
    fun updaterUrlAllowlistAndManifestFailClosedOnMissingSha() {
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/latest.json"))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/latest.json.sig"))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/android-v2.9.19-b62/Ag47-Android-delta-b61-to-b62.agdelta"))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/android-v2.9.19-b62/plata-android-latest.json"))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/android-v2.9.19-b62/plata-android-latest.json.sig"))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("https://plata-diag.foxlaoy.com/ota/android/latest.json"))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("https://plata-diag.foxlaoy.com/ota/android/latest.json.sig"))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("https://github.com/foxmuldery/plata/releases/download/android-v2.9.5-b48/a.apk"))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("https://objects.githubusercontent.com/github-production-release-asset-2e65be/123456/abcdef01"))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("https://release-assets.githubusercontent.com/github-production-release-asset-2e65be/123456/a.apk"))

        assertFalse("Default TOS endpoint .apk must be excluded (HTTP 400 ApkDownloadForbidden without ICP CNAME)", PlataAppUpdater.isTrustedUpdateUrl("https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/android-v2.9.19-b62/Ag47-Android-v2.9.19-Build62.apk"))
        assertFalse("HTTP TOS must be rejected", PlataAppUpdater.isTrustedUpdateUrl("http://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/latest.json"))
        assertFalse("Other app prefix in shared TOS bucket must be rejected by Ag47", PlataAppUpdater.isTrustedUpdateUrl("https://foxlaoy-public-ota.tos-cn-beijing.volces.com/flashmemo/ota/latest.json"))
        assertFalse("Path traversal in TOS URL must be rejected", PlataAppUpdater.isTrustedUpdateUrl("https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/../other/a.apk"))
        assertFalse("Untrusted TOS bucket must be rejected", PlataAppUpdater.isTrustedUpdateUrl("https://evil-bucket.tos-cn-beijing.volces.com/ag47/ota/latest.json"))
        assertFalse("HTTP must be rejected", PlataAppUpdater.isTrustedUpdateUrl("http://github.com/foxmuldery/plata/a.apk"))
        assertFalse("Untrusted host must be rejected", PlataAppUpdater.isTrustedUpdateUrl("https://evil.example.com/a.apk"))
        assertFalse("Arbitrary GitHub repo path must be rejected", PlataAppUpdater.isTrustedUpdateUrl("https://github.com/other/repo/releases/download/v1/a.apk"))
        assertFalse("Unrecognized proxy path must be rejected", PlataAppUpdater.isTrustedUpdateUrl("https://plata-diag.foxlaoy.com/other/path"))
        assertFalse("Third-party mirror must be rejected", PlataAppUpdater.isTrustedUpdateUrl("https://ghfast.top/https://github.com/a.apk"))
        assertFalse("Userinfo must be rejected", PlataAppUpdater.isTrustedUpdateUrl("https://user:pass@github.com/a.apk"))
        assertFalse("Non-443 port must be rejected", PlataAppUpdater.isTrustedUpdateUrl("https://github.com:8443/a.apk"))

        val validSha = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        val validDeltaSha = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
        val trustedApk = "https://plata-diag.foxlaoy.com/ota/android/apk/android-v2.9.6-b49/Ag47.apk"
        val trustedPatch = "https://plata-diag.foxlaoy.com/ota/android/apk/android-v2.9.6-b49/d.agdelta"

        // Blank or short SHA-256 MUST fail closed
        assertNull(
            "Manifest with blank SHA-256 must be rejected",
            PlataAppUpdater.validateManifest(49, "2.9.6", "", trustedApk, "", "notes", 19_000_000L, emptyList())
        )
        assertNull(
            "Manifest with malformed SHA-256 must be rejected",
            PlataAppUpdater.validateManifest(49, "2.9.6", "", trustedApk, "not-a-sha", "notes", 19_000_000L, emptyList())
        )

        // Untrusted URL or oversized APK MUST fail closed
        assertNull(
            "Manifest with untrusted URL must be rejected",
            PlataAppUpdater.validateManifest(49, "2.9.6", "", "https://evil.example.com/Ag47.apk", validSha, "notes", 19_000_000L, emptyList())
        )
        assertNull(
            "Manifest exceeding 64MB cap must be rejected",
            PlataAppUpdater.validateManifest(49, "2.9.6", "", trustedApk, validSha, "notes", 128L * 1024L * 1024L, emptyList())
        )

        // Valid manifest passes, while invalid delta entries (blank fromSha256 / untrusted patchUrl) are dropped
        val badDelta = DeltaPatchInfo(48, "", trustedPatch, validDeltaSha, 1000L)
        val untrustedDelta = DeltaPatchInfo(47, validSha, "https://evil.example.com/d.agdelta", validDeltaSha, 1000L)
        val goodDelta = DeltaPatchInfo(46, validSha, trustedPatch, validDeltaSha, 1000L)
        val validated = PlataAppUpdater.validateManifest(
            versionCode = 49,
            versionName = "2.9.6",
            releasedAt = "2026-12-08T00:00:00Z",
            apkUrl = trustedApk,
            sha256 = validSha,
            notes = "notes",
            sizeBytes = 19_000_000L,
            rawDeltas = listOf(badDelta, untrustedDelta, goodDelta)
        )
        assertNotNull(validated)
        assertEquals("Only strictly valid allowlisted delta survives", 1, validated!!.deltas.size)
        assertEquals(46, validated.deltas.first().fromVersionCode)
    }

    @Test
    fun ecdsaP256ManifestSignatureVerificationAndArchiveGates() {
        // 1) ECDSA P-256 manifest signature verify & tamper rejection
        val kpg = KeyPairGenerator.getInstance("EC").apply { initialize(ECGenParameterSpec("secp256r1")) }
        val kp = kpg.generateKeyPair()
        val otherKp = kpg.generateKeyPair()
        val pubB64 = Base64.getEncoder().encodeToString(kp.public.encoded)
        val otherPubB64 = Base64.getEncoder().encodeToString(otherKp.public.encoded)
        val manifestBytes = """{"versionCode":49,"versionName":"2.9.6"}""".toByteArray(Charsets.UTF_8)

        val signer = Signature.getInstance("SHA256withECDSA").apply {
            initSign(kp.private)
            update(manifestBytes)
        }
        val sigB64 = Base64.getEncoder().encodeToString(signer.sign())

        assertTrue(PlataAppUpdater.verifyManifestSignature(manifestBytes, sigB64, pubB64))
        assertFalse("Tampered manifest must fail ECDSA verify", PlataAppUpdater.verifyManifestSignature(manifestBytes + ' '.code.toByte(), sigB64, pubB64))
        assertFalse("Wrong public key must fail ECDSA verify", PlataAppUpdater.verifyManifestSignature(manifestBytes, sigB64, otherPubB64))
        assertFalse("Blank signature must fail ECDSA verify", PlataAppUpdater.verifyManifestSignature(manifestBytes, "", pubB64))

        // 2) Exact version match, rejectDebuggable, and exact active signer match
        val prodCert = "1111111111111111111111111111111111111111111111111111111111111111"
        val oldCert = "2222222222222222222222222222222222222222222222222222222222222222"

        assertTrue(
            PlataAppUpdater.verifyArchiveMetadata(
                expectedPackageName = "com.plata.darkroom",
                archivePackageName = "com.plata.darkroom",
                archiveVersionCode = 49L,
                installedVersionCode = 48L,
                expectedVersionCode = 49L,
                isArchiveDebuggable = false,
                rejectDebuggable = true,
                archiveActiveSigners = setOf(prodCert),
                installedActiveSigners = setOf(prodCert),
                expectedSignerCertSha256 = prodCert
            ).isSuccess
        )

        // Debuggable APK MUST fail when rejectDebuggable=true
        assertTrue(
            PlataAppUpdater.verifyArchiveMetadata(
                expectedPackageName = "com.plata.darkroom",
                archivePackageName = "com.plata.darkroom",
                archiveVersionCode = 49L,
                installedVersionCode = 48L,
                expectedVersionCode = 49L,
                isArchiveDebuggable = true,
                rejectDebuggable = true,
                archiveActiveSigners = setOf(prodCert),
                installedActiveSigners = setOf(prodCert)
            ).isFailure
        )

        // Version mismatch (50 != expected 49) MUST fail (exact match required)
        assertTrue(
            PlataAppUpdater.verifyArchiveMetadata(
                expectedPackageName = "com.plata.darkroom",
                archivePackageName = "com.plata.darkroom",
                archiveVersionCode = 50L,
                installedVersionCode = 48L,
                expectedVersionCode = 49L,
                isArchiveDebuggable = false,
                rejectDebuggable = true,
                archiveActiveSigners = setOf(prodCert),
                installedActiveSigners = setOf(prodCert)
            ).isFailure
        )

        // Mismatched or extra historical active signer MUST fail
        assertTrue(
            PlataAppUpdater.verifyArchiveMetadata(
                expectedPackageName = "com.plata.darkroom",
                archivePackageName = "com.plata.darkroom",
                archiveVersionCode = 49L,
                installedVersionCode = 48L,
                expectedVersionCode = 49L,
                isArchiveDebuggable = false,
                rejectDebuggable = true,
                archiveActiveSigners = setOf(prodCert, oldCert),
                installedActiveSigners = setOf(prodCert)
            ).isFailure
        )
    }

    @Test
    fun applyPatchReconstructsByteExactTargetAndRejectsBudgetTruncationAndTrailingData() {
        val tmpDir = createTempDir("ag47_delta_test")
        try {
            val baseBytes = ByteArray(16_384) { i -> ((i * 31 + 7) and 0xFF).toByte() }
            val prefix = baseBytes.copyOfRange(0, 6_000)
            val inserted = "AG47-V296-NEW-DEX-BYTES".repeat(40).toByteArray()
            val suffix = baseBytes.copyOfRange(8_000, 16_384)
            val targetBytes = prefix + inserted + suffix

            val baseFile = File(tmpDir, "base.apk").apply { writeBytes(baseBytes) }
            val baseSha = MessageDigest.getInstance("SHA-256").digest(baseBytes)
            val targetSha = MessageDigest.getInstance("SHA-256").digest(targetBytes)
            val targetShaHex = targetSha.joinToString("") { "%02x".format(it) }

            fun writePatch(out: File, declaredTargetSize: Long, emitOps: (DataOutputStream) -> Unit) {
                val opPayload = ByteArrayOutputStream().use { bos ->
                    GZIPOutputStream(bos).use { gz ->
                        DataOutputStream(gz).use { dos -> emitOps(dos) }
                    }
                    bos.toByteArray()
                }
                ByteArrayOutputStream().use { patchBos ->
                    DataOutputStream(patchBos).use { dos ->
                        dos.write("AG47BDP1".toByteArray(Charsets.US_ASCII))
                        dos.writeLong(declaredTargetSize)
                        dos.write(baseSha)
                        dos.write(targetSha)
                        dos.write(opPayload)
                    }
                    out.writeBytes(patchBos.toByteArray())
                }
            }

            // 1) Valid roundtrip
            val validPatch = File(tmpDir, "valid.agdelta")
            writePatch(validPatch, targetBytes.size.toLong()) { dos ->
                dos.writeByte(1); dos.writeLong(0L); dos.writeInt(prefix.size)
                dos.writeByte(2); dos.writeInt(inserted.size); dos.write(inserted)
                dos.writeByte(1); dos.writeLong(8_000L); dos.writeInt(suffix.size)
                dos.writeByte(3) // OP_END
            }
            val outFile = File(tmpDir, "rebuilt.apk")
            ApkDeltaPatcher.applyPatch(baseFile, validPatch, outFile, expectedTargetSha256 = targetShaHex)
            assertArrayEquals(targetBytes, outFile.readBytes())
            assertEquals(targetShaHex, ApkDeltaPatcher.sha256Hex(outFile))

            // 2) Truncated stream (missing explicit OP_END) MUST fail & delete output
            val truncatedPatch = File(tmpDir, "truncated.agdelta")
            writePatch(truncatedPatch, targetBytes.size.toLong()) { dos ->
                dos.writeByte(1); dos.writeLong(0L); dos.writeInt(prefix.size)
                dos.writeByte(2); dos.writeInt(inserted.size); dos.write(inserted)
                dos.writeByte(1); dos.writeLong(8_000L); dos.writeInt(suffix.size)
                // Omit OP_END!
            }
            val truncOut = File(tmpDir, "trunc_out.apk")
            assertThrowsAndCleansUp(truncOut) {
                ApkDeltaPatcher.applyPatch(baseFile, truncatedPatch, truncOut, expectedTargetSha256 = targetShaHex)
            }

            // 3) Trailing garbage after OP_END MUST fail & delete output
            val trailingPatch = File(tmpDir, "trailing.agdelta")
            writePatch(trailingPatch, targetBytes.size.toLong()) { dos ->
                dos.writeByte(1); dos.writeLong(0L); dos.writeInt(prefix.size)
                dos.writeByte(2); dos.writeInt(inserted.size); dos.write(inserted)
                dos.writeByte(1); dos.writeLong(8_000L); dos.writeInt(suffix.size)
                dos.writeByte(3) // OP_END
                dos.writeByte(0x7F) // trailing garbage
            }
            val trailOut = File(tmpDir, "trail_out.apk")
            assertThrowsAndCleansUp(trailOut) {
                ApkDeltaPatcher.applyPatch(baseFile, trailingPatch, trailOut, expectedTargetSha256 = targetShaHex)
            }

            // 4) Output budget exceeded BEFORE writing MUST fail & delete output
            val budgetPatch = File(tmpDir, "budget.agdelta")
            writePatch(budgetPatch, 100L) { dos ->
                dos.writeByte(1); dos.writeLong(0L); dos.writeInt(200) // exceeds 100L budget
                dos.writeByte(3)
            }
            val budgetOut = File(tmpDir, "budget_out.apk")
            assertThrowsAndCleansUp(budgetOut) {
                ApkDeltaPatcher.applyPatch(baseFile, budgetPatch, budgetOut)
            }

            // 5) Tampered base APK MUST fail & delete output
            val tamperedBase = File(tmpDir, "tampered.apk").apply {
                val copy = baseBytes.copyOf()
                copy[100] = (copy[100].toInt() xor 0xFF).toByte()
                writeBytes(copy)
            }
            val badOut = File(tmpDir, "bad_out.apk")
            assertThrowsAndCleansUp(badOut) {
                ApkDeltaPatcher.applyPatch(tamperedBase, validPatch, badOut, expectedTargetSha256 = targetShaHex)
            }
        } finally {
            tmpDir.deleteRecursively()
        }
    }

    @Test
    fun deterministicSyntheticZipApkRoundtripBetweenPythonAndKotlin() {
        val tmpDir = createTempDir("ag47_zip_delta_fixture")
        try {
            val baseApk = File(tmpDir, "synthetic_base.apk")
            val targetApk = File(tmpDir, "synthetic_target.apk")
            val patchFile = File(tmpDir, "synthetic.agdelta")
            val rebuiltApk = File(tmpDir, "synthetic_rebuilt.apk")

            val sharedLut = ByteArray(16_384) { i -> ((i * 17 + 13) and 0xFF).toByte() }
            val dexV1 = "AG47_DEX_V1_".repeat(400).toByteArray()
            val dexV2 = "AG47_DEX_V2_UPDATED_".repeat(420).toByteArray()

            writeDeterministicZip(baseApk, mapOf("assets/lut.bin" to sharedLut, "classes.dex" to dexV1))
            writeDeterministicZip(targetApk, mapOf("assets/lut.bin" to sharedLut, "classes.dex" to dexV2))

            // Locate scripts/apk_delta.py deterministically relative to Gradle working directory (android/ or android/app/)
            val scriptCandidates = listOf(
                File("../scripts/apk_delta.py"),
                File("../../scripts/apk_delta.py"),
                File("scripts/apk_delta.py")
            )
            val deltaScript = scriptCandidates.firstOrNull { it.exists() }
            assertNotNull("scripts/apk_delta.py must be discoverable for deterministic roundtrip test", deltaScript)

            val proc = ProcessBuilder(
                "python3",
                deltaScript!!.canonicalPath,
                "make",
                baseApk.absolutePath,
                targetApk.absolutePath,
                patchFile.absolutePath
            ).redirectErrorStream(true).start()
            val output = proc.inputStream.bufferedReader().readText()
            assertEquals("apk_delta.py make must succeed: $output", 0, proc.waitFor())
            assertTrue("Generated patch must exist and be smaller than target APK", patchFile.exists() && patchFile.length() < targetApk.length())

            val expectedSha = ApkDeltaPatcher.sha256Hex(targetApk)
            ApkDeltaPatcher.applyPatch(baseApk, patchFile, rebuiltApk, expectedTargetSha256 = expectedSha)
            assertEquals(targetApk.length(), rebuiltApk.length())
            assertEquals(expectedSha, ApkDeltaPatcher.sha256Hex(rebuiltApk))
            assertArrayEquals(targetApk.readBytes(), rebuiltApk.readBytes())
        } finally {
            tmpDir.deleteRecursively()
        }
    }

    @Test
    fun round3AuditA01RejectsNonP256EcdsaCurveP384() {
        val kpg = KeyPairGenerator.getInstance("EC")
        kpg.initialize(ECGenParameterSpec("secp384r1"))
        val kp = kpg.generateKeyPair()
        val pubB64 = Base64.getEncoder().encodeToString(kp.public.encoded)
        val payload = """{"versionCode":49,"versionName":"2.9.6"}""".toByteArray(Charsets.UTF_8)

        val signer = Signature.getInstance("SHA256withECDSA")
        signer.initSign(kp.private)
        signer.update(payload)
        val sigB64 = Base64.getEncoder().encodeToString(signer.sign())

        assertFalse(
            "Updater MUST strictly enforce NIST P-256 and reject P-384 signatures",
            PlataAppUpdater.verifyManifestSignature(payload, sigB64, pubB64)
        )
    }

    @Test
    fun round3AuditA11TightenedCdnAndVersionedManifestUrls() {
        assertTrue(
            PlataAppUpdater.isTrustedUpdateUrl("https://plata-diag.foxlaoy.com/ota/android/v/android-v2.9.6-b49/manifest.json")
        )
        assertTrue(
            PlataAppUpdater.isTrustedUpdateUrl("https://plata-diag.foxlaoy.com/ota/android/v/android-v2.9.6-b49/manifest.json.sig")
        )
        assertFalse(
            PlataAppUpdater.isTrustedUpdateUrl("https://objects.githubusercontent.com/short")
        )
        assertFalse(
            PlataAppUpdater.isTrustedUpdateUrl("https://objects.githubusercontent.com/github-production-release-asset/../../evil")
        )
        assertTrue(
            PlataAppUpdater.isTrustedUpdateUrl("https://objects.githubusercontent.com/github-production-release-asset-2e65be/123456/abcdef0123456789")
        )
    }

    @Test
    fun round4AuditA11ImmutableVersionedManifestUrlsAndTagExtraction() {
        val tosDeltaUrl = "https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/android-v2.9.6-b49/Ag47-Android-delta-b48-to-b49.agdelta"
        val ghUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.6-b49/Ag47-Android-v2.9.6-Build49.apk"
        val proxyUrl = "https://plata-diag.foxlaoy.com/ota/android/apk/android-v2.9.6-b49/Ag47-Android-v2.9.6-Build49.apk"
        assertEquals("android-v2.9.6-b49", PlataAppUpdater.extractReleaseTag(tosDeltaUrl))
        assertEquals("android-v2.9.6-b49", PlataAppUpdater.extractReleaseTag(ghUrl))
        assertEquals("android-v2.9.6-b49", PlataAppUpdater.extractReleaseTag(proxyUrl))

        val hk = "https://download.hisscraft.com/ag47/ota/" + ghUrl.substringAfter("/download/")
        assertEquals(HkRoute.FIRST, HkRoute.current(true, HkRoute.country("t=1\nloc=CN\n")))
        assertEquals(HkRoute.BACKUP, HkRoute.current(true, HkRoute.country("loc=HK\n")))
        assertEquals(HkRoute.FIRST, HkRoute.current(true, HkRoute.country("loc=XX\n")))
        assertEquals(HkRoute.FIRST, HkRoute.current(true, HkRoute.country("loc=JP/other")))
        assertEquals(HkRoute.BACKUP, HkRoute.current(true, "JP"))
        assertEquals(HkRoute.OFF, HkRoute.current(false, "CN"))
        assertEquals(listOf(hk, proxyUrl, ghUrl), PlataAppUpdater.buildDownloadCandidates(ghUrl, HkRoute.FIRST))
        assertEquals(listOf(proxyUrl, hk, ghUrl), PlataAppUpdater.buildDownloadCandidates(ghUrl, HkRoute.BACKUP))
        for (bad in listOf(hk.replace("ag47/", "co27/"), hk.replace("Build49", "Build40"), hk + "?x", hk + "#x", hk.replace("https:", "http:"))) {
            assertFalse(PlataAppUpdater.isTrustedUpdateUrl(bad))
        }
        val apkCandidates = PlataAppUpdater.buildDownloadCandidates(ghUrl, HkRoute.OFF)
        assertEquals(
            "Full APK candidates must skip default TOS endpoint and prioritize Cloudflare -> GitHub",
            listOf(proxyUrl, ghUrl),
            apkCandidates
        )

        val urls = PlataAppUpdater.buildImmutableManifestUrls("android-v2.9.6-b49")
        assertEquals(3, urls.size)
        assertTrue("TOS immutable manifest must be prioritized first", urls[0].startsWith("https://foxlaoy-public-ota.tos-cn-beijing.volces.com/ag47/ota/"))
        for (u in urls) {
            assertTrue("Immutable manifest URL must be trusted: $u", PlataAppUpdater.isTrustedUpdateUrl(u))
            assertTrue("Immutable manifest .sig URL must be trusted: $u.sig", PlataAppUpdater.isTrustedUpdateUrl("$u.sig"))
        }
    }

    @Test
    fun round5AuditA11DualSourceCutoverPrefersVerifiedNewerImmutableTagOverStaleSignedLatest() {
        val kpg = java.security.KeyPairGenerator.getInstance("EC")
        kpg.initialize(java.security.spec.ECGenParameterSpec("secp256r1"))
        val kp = kpg.generateKeyPair()
        val pubB64 = java.util.Base64.getEncoder().encodeToString(kp.public.encoded)
        val sha49 = "1".repeat(64)
        val sha50 = "2".repeat(64)

        val manifest49 = """{"versionCode":49,"versionName":"2.9.6","releasedAt":"2026-12-08T00:00:00Z","apkUrl":"https://github.com/foxmuldery/plata/releases/download/android-v2.9.6-b49/Ag47-Android-v2.9.6-Build49.apk","sha256":"$sha49","sizeBytes":19000000,"notes":"b49"}""".toByteArray()
        val manifest50 = """{"versionCode":50,"versionName":"2.9.7","releasedAt":"2026-12-08T01:00:00Z","apkUrl":"https://github.com/foxmuldery/plata/releases/download/android-v2.9.7-b50/Ag47-Android-v2.9.7-Build50.apk","sha256":"$sha50","sizeBytes":19100000,"notes":"b50"}""".toByteArray()

        fun sign(data: ByteArray): ByteArray {
            val s = java.security.Signature.getInstance("SHA256withECDSA")
            s.initSign(kp.private)
            s.update(data)
            return java.util.Base64.getEncoder().encodeToString(s.sign()).toByteArray()
        }
        val sig49 = sign(manifest49)
        val sig50 = sign(manifest50)

        // Scenario 1: Source 1 (China proxy latest) has b50 manifest but stale b49.sig (cutover skew);
        // Source 2 (GitHub latest) still serves valid signed b49;
        // Immutable /v/android-v2.9.7-b50/manifest.json + .sig has valid signed b50 -> MUST return b50!
        val responses = mapOf(
            "https://plata-diag.foxlaoy.com/ota/android/latest.json" to manifest50,
            "https://plata-diag.foxlaoy.com/ota/android/latest.json.sig" to sig49,
            "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json" to manifest49,
            "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json.sig" to sig49,
            "https://plata-diag.foxlaoy.com/ota/android/v/android-v2.9.7-b50/manifest.json" to manifest50,
            "https://plata-diag.foxlaoy.com/ota/android/v/android-v2.9.7-b50/manifest.json.sig" to sig50
        )
        val info49 = PlataAppUpdater.validateManifest(
            versionCode = 49,
            versionName = "2.9.6",
            releasedAt = "2026-12-08T00:00:00Z",
            apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.6-b49/Ag47-Android-v2.9.6-Build49.apk",
            sha256 = sha49,
            notes = "b49",
            sizeBytes = 19_000_000L,
            rawDeltas = emptyList()
        )!!
        val info50 = PlataAppUpdater.validateManifest(
            versionCode = 50,
            versionName = "2.9.7",
            releasedAt = "2026-12-08T01:00:00Z",
            apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.7-b50/Ag47-Android-v2.9.7-Build50.apk",
            sha256 = sha50,
            notes = "b50",
            sizeBytes = 19_100_000L,
            rawDeltas = emptyList()
        )!!
        val jvmParser: (String) -> UpdateReleaseInfo? = { raw ->
            when {
                raw.contains("\"versionCode\":50") -> info50
                raw.contains("\"versionCode\":49") -> info49
                else -> null
            }
        }

        val picked = PlataAppUpdater.selectHighestVerifiedManifest(
            pubKeyB64 = pubB64,
            requireSignature = true,
            parseManifest = jvmParser
        ) { url, _ ->
            responses[url]
        }
        assertNotNull("Must resolve valid b50 from immutable tag endpoint", picked)
        assertEquals("Must NOT early-return stale signed b49 when valid b50 immutable tag exists", 50, picked!!.versionCode)

        // Scenario 2: If b50 immutable pair fails signature verification, safely fall back to verified b49
        val bad50Responses = responses + mapOf(
            "https://plata-diag.foxlaoy.com/ota/android/v/android-v2.9.7-b50/manifest.json.sig" to sig49
        )
        val fallbackPicked = PlataAppUpdater.selectHighestVerifiedManifest(
            pubKeyB64 = pubB64,
            requireSignature = true,
            parseManifest = jvmParser
        ) { url, _ ->
            bad50Responses[url]
        }
        assertNotNull("Must fall back cleanly to verified b49 when b50 fails signature", fallbackPicked)
        assertEquals(49, fallbackPicked!!.versionCode)
    }

    @Test
    fun round6AuditA11SignedManifestVersionBoundToTagAndNeverDowngradesVerifiedCandidate() {
        val kpg = KeyPairGenerator.getInstance("EC")
        kpg.initialize(ECGenParameterSpec("secp256r1"))
        val kp = kpg.generateKeyPair()
        val pubB64 = Base64.getEncoder().encodeToString(kp.public.encoded)
        val sha48 = "0".repeat(64)
        val sha49 = "1".repeat(64)
        val sha50 = "2".repeat(64)

        fun sign(data: ByteArray): ByteArray {
            val s = Signature.getInstance("SHA256withECDSA")
            s.initSign(kp.private)
            s.update(data)
            return Base64.getEncoder().encodeToString(s.sign()).toByteArray()
        }

        // 1. validateManifest MUST fail closed when apkUrl release tag `-b50` disagrees with manifest `versionCode = 48`
        assertNull(
            "Manifest with versionCode=48 pointing at android-v2.9.7-b50 tag must be rejected",
            PlataAppUpdater.validateManifest(
                versionCode = 48,
                versionName = "2.9.5",
                releasedAt = "2026-12-08T00:00:00Z",
                apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.7-b50/Ag47-Android-v2.9.5-Build48.apk",
                sha256 = sha48,
                notes = "misconfigured b48 under b50 tag",
                sizeBytes = 19_000_000L,
                rawDeltas = emptyList()
            )
        )

        // 2. Misconfigured signed b48 under a non-`-b` tag MUST NOT override an already-verified b49 from Source 2
        val manifest49 = """{"versionCode":49,"tag":"android-v2.9.6-b49"}""".toByteArray()
        val manifest50Custom = """{"versionCode":50,"tag":"android-v2.9.7-rc"}""".toByteArray()
        val manifest48CustomMisconfig = """{"versionCode":48,"tag":"android-v2.9.7-rc"}""".toByteArray()
        val sig49 = sign(manifest49)
        val sig48Custom = sign(manifest48CustomMisconfig)

        val info49 = PlataAppUpdater.validateManifest(
            versionCode = 49,
            versionName = "2.9.6",
            releasedAt = "2026-12-08T00:00:00Z",
            apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.6-b49/Ag47-Android-v2.9.6-Build49.apk",
            sha256 = sha49,
            notes = "b49",
            sizeBytes = 19_000_000L,
            rawDeltas = emptyList()
        )!!
        val info50Custom = UpdateReleaseInfo(
            versionCode = 50,
            versionName = "2.9.7",
            releasedAt = "2026-12-08T01:00:00Z",
            apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.7-rc/Ag47-Android-v2.9.7-Build50.apk",
            sha256 = sha50,
            notes = "b50-rc",
            sizeBytes = 19_100_000L
        )
        val info48CustomMisconfig = UpdateReleaseInfo(
            versionCode = 48,
            versionName = "2.9.5",
            releasedAt = "2026-12-08T00:00:00Z",
            apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.7-rc/Ag47-Android-v2.9.5-Build48.apk",
            sha256 = sha48,
            notes = "signed b48 under same tag",
            sizeBytes = 18_900_000L
        )

        val downgradeResponses = mapOf(
            "https://plata-diag.foxlaoy.com/ota/android/latest.json" to manifest50Custom,
            "https://plata-diag.foxlaoy.com/ota/android/latest.json.sig" to sig49, // skew mismatch
            "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json" to manifest49,
            "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json.sig" to sig49,
            // Both immutable endpoints accidentally serve validly-signed b48 carrying the same tag
            "https://plata-diag.foxlaoy.com/ota/android/v/android-v2.9.7-rc/manifest.json" to manifest48CustomMisconfig,
            "https://plata-diag.foxlaoy.com/ota/android/v/android-v2.9.7-rc/manifest.json.sig" to sig48Custom,
            "https://github.com/foxmuldery/plata/releases/download/android-v2.9.7-rc/plata-android-latest.json" to manifest48CustomMisconfig,
            "https://github.com/foxmuldery/plata/releases/download/android-v2.9.7-rc/plata-android-latest.json.sig" to sig48Custom
        )
        val customParser: (String) -> UpdateReleaseInfo? = { raw ->
            when {
                raw.contains("\"versionCode\":50") -> info50Custom
                raw.contains("\"versionCode\":49") -> info49
                raw.contains("\"versionCode\":48") -> info48CustomMisconfig
                else -> null
            }
        }

        val protectedPick = PlataAppUpdater.selectHighestVerifiedManifest(
            pubKeyB64 = pubB64,
            requireSignature = true,
            parseManifest = customParser
        ) { url, _ -> downgradeResponses[url] }
        assertNotNull("Must retain verified b49 when immutable tag serves lower signed b48", protectedPick)
        assertEquals("Signed b48 under discovered tag MUST NOT override verified b49", 49, protectedPick!!.versionCode)

        // 3. When proxy immutable endpoint serves misconfigured signed b48 under `-b50` tag,
        //    selectHighestVerifiedManifest MUST reject it and recover valid signed b50 from GitHub immutable endpoint!
        val manifest50Tag = """{"versionCode":50,"tag":"android-v2.9.7-b50"}""".toByteArray()
        val manifest48In50Tag = """{"versionCode":48,"tag":"android-v2.9.7-b50"}""".toByteArray()
        val sig50Tag = sign(manifest50Tag)
        val sig48In50Tag = sign(manifest48In50Tag)

        val info50Tag = PlataAppUpdater.validateManifest(
            versionCode = 50,
            versionName = "2.9.7",
            releasedAt = "2026-12-08T01:00:00Z",
            apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.7-b50/Ag47-Android-v2.9.7-Build50.apk",
            sha256 = sha50,
            notes = "b50",
            sizeBytes = 19_100_000L,
            rawDeltas = emptyList()
        )!!
        val info48In50Tag = UpdateReleaseInfo(
            versionCode = 48,
            versionName = "2.9.5",
            releasedAt = "2026-12-08T00:00:00Z",
            apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.7-b50/Ag47-Android-v2.9.5-Build48.apk",
            sha256 = sha48,
            notes = "misconfigured b48 in b50 tag",
            sizeBytes = 18_900_000L
        )
        val recoveryResponses = mapOf(
            "https://plata-diag.foxlaoy.com/ota/android/latest.json" to manifest50Tag,
            "https://plata-diag.foxlaoy.com/ota/android/latest.json.sig" to sig49,
            "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json" to manifest49,
            "https://github.com/foxmuldery/plata/releases/latest/download/plata-android-latest.json.sig" to sig49,
            "https://plata-diag.foxlaoy.com/ota/android/v/android-v2.9.7-b50/manifest.json" to manifest48In50Tag,
            "https://plata-diag.foxlaoy.com/ota/android/v/android-v2.9.7-b50/manifest.json.sig" to sig48In50Tag,
            "https://github.com/foxmuldery/plata/releases/download/android-v2.9.7-b50/plata-android-latest.json" to manifest50Tag,
            "https://github.com/foxmuldery/plata/releases/download/android-v2.9.7-b50/plata-android-latest.json.sig" to sig50Tag
        )
        val recoveryParser: (String) -> UpdateReleaseInfo? = { raw ->
            when {
                raw.contains("\"versionCode\":50") -> info50Tag
                raw.contains("\"versionCode\":49") -> info49
                raw.contains("\"versionCode\":48") -> info48In50Tag
                else -> null
            }
        }
        val recoveredPick = PlataAppUpdater.selectHighestVerifiedManifest(
            pubKeyB64 = pubB64,
            requireSignature = true,
            parseManifest = recoveryParser
        ) { url, _ -> recoveryResponses[url] }
        assertNotNull("Must recover valid b50 from GitHub immutable endpoint after rejecting misconfigured proxy b48", recoveredPick)
        assertEquals(50, recoveredPick!!.versionCode)
    }

    @Test
    fun parseContentRangeValidatesBoundsAndRejectsMalformed() {
        val valid = PlataAppUpdater.parseContentRange("bytes 1024-4095/4096")
        assertNotNull(valid)
        assertEquals(1024L, valid!!.start)
        assertEquals(4095L, valid.end)
        assertEquals(4096L, valid.total)

        assertNull(PlataAppUpdater.parseContentRange(null))
        assertNull(PlataAppUpdater.parseContentRange("bytes 500-400/1000"))
        assertNull(PlataAppUpdater.parseContentRange("bytes 0-1000/1000"))
        assertNull(PlataAppUpdater.parseContentRange("bytes */1000"))
        assertNull(PlataAppUpdater.parseContentRange("items 0-9/10"))
    }

    private fun startMiniHttpServer(
        handler: (attempt: Int, rangeHeader: String?, out: java.io.OutputStream) -> Unit
    ): Pair<ServerSocket, () -> Unit> {
        val ss = ServerSocket(0, 8, InetAddress.getByName("127.0.0.1"))
        val alive = AtomicBoolean(true)
        val count = AtomicInteger(0)
        val worker = thread(isDaemon = true) {
            while (alive.get()) {
                val sock = runCatching { ss.accept() }.getOrNull() ?: break
                runCatching {
                    sock.use { s ->
                        val reader = BufferedReader(InputStreamReader(s.getInputStream()))
                        var range: String? = null
                        while (true) {
                            val line = reader.readLine() ?: break
                            if (line.isEmpty()) break
                            if (line.startsWith("Range:", ignoreCase = true)) {
                                range = line.substringAfter(":").trim()
                            }
                        }
                        val out = s.getOutputStream()
                        handler(count.incrementAndGet(), range, out)
                        out.flush()
                    }
                }
            }
        }
        return ss to {
            alive.set(false)
            runCatching { ss.close() }
            runCatching { worker.join(500) }
        }
    }

    @Test
    fun downloadFileResumableRecoversMidStreamDropViaHttp206() {
        val payload = ByteArray(128 * 1024) { idx -> ((idx * 31 + 17) and 0xFF).toByte() }
        val cutoff = 49_152
        val requestsSeen = AtomicInteger(0)
        val rangeHeaders = mutableListOf<String?>()

        val (server, stopServer) = startMiniHttpServer { attempt, range, out ->
            requestsSeen.set(attempt)
            synchronized(rangeHeaders) { rangeHeaders.add(range) }
            if (attempt == 1) {
                // First attempt: promise full 200 Content-Length, drop TCP abruptly mid-stream!
                val hdr = "HTTP/1.1 200 OK\r\nAccept-Ranges: bytes\r\nContent-Length: ${payload.size}\r\nConnection: close\r\n\r\n"
                out.write(hdr.toByteArray(Charsets.US_ASCII))
                out.write(payload, 0, cutoff)
            } else {
                val start = range?.removePrefix("bytes=")?.substringBefore("-")?.toIntOrNull() ?: 0
                val sliceLen = payload.size - start
                val hdr = "HTTP/1.1 206 Partial Content\r\nAccept-Ranges: bytes\r\nContent-Range: bytes $start-${payload.size - 1}/${payload.size}\r\nContent-Length: $sliceLen\r\nConnection: close\r\n\r\n"
                out.write(hdr.toByteArray(Charsets.US_ASCII))
                out.write(payload, start, sliceLen)
            }
        }
        val dest = File.createTempFile("ag47_resume_test_", ".part")
        dest.delete()
        try {
            val url = "http://127.0.0.1:${server.localPort}/ota.agdelta"
            val progressMarks = mutableListOf<Float>()
            runBlocking {
                PlataAppUpdater.downloadFileResumable(
                    urlStr = url,
                    dest = dest,
                    fallbackLength = payload.size.toLong(),
                    deadlineMs = System.currentTimeMillis() + 30_000L,
                    onProgress = { progressMarks.add(it) },
                    enforceTrustedUrl = false
                )
            }
            assertEquals(2, requestsSeen.get())
            assertNull("First request starts at 0 without Range header", rangeHeaders[0])
            assertEquals("Second request must resume at exact cutoff offset", "bytes=$cutoff-", rangeHeaders[1])
            assertArrayEquals("Resumed file bytes must match payload exactly", payload, dest.readBytes())
            assertTrue("Final progress must reach 1.0", (progressMarks.lastOrNull() ?: 0f) >= 0.999f)

            // Calling again when file is already complete must be a zero-request cache hit
            runBlocking {
                PlataAppUpdater.downloadFileResumable(
                    urlStr = url,
                    dest = dest,
                    fallbackLength = payload.size.toLong(),
                    deadlineMs = System.currentTimeMillis() + 30_000L,
                    onProgress = {},
                    enforceTrustedUrl = false
                )
            }
            assertEquals("Completed partial file must short-circuit with zero extra HTTP calls", 2, requestsSeen.get())
        } finally {
            stopServer()
            dest.delete()
        }
    }

    @Test
    fun downloadFileResumableHandlesServer200FallbackCleanly() {
        val payload = ByteArray(32 * 1024) { idx -> ((idx * 13 + 7) and 0xFF).toByte() }
        val (server, stopServer) = startMiniHttpServer { _, _, out ->
            val hdr = "HTTP/1.1 200 OK\r\nContent-Length: ${payload.size}\r\nConnection: close\r\n\r\n"
            out.write(hdr.toByteArray(Charsets.US_ASCII))
            out.write(payload)
        }
        val dest = File.createTempFile("ag47_fallback200_", ".part")
        dest.writeBytes(payload.copyOfRange(0, 8192))
        try {
            val url = "http://127.0.0.1:${server.localPort}/no_range.apk"
            runBlocking {
                PlataAppUpdater.downloadFileResumable(
                    urlStr = url,
                    dest = dest,
                    fallbackLength = payload.size.toLong(),
                    deadlineMs = System.currentTimeMillis() + 30_000L,
                    onProgress = {},
                    enforceTrustedUrl = false
                )
            }
            assertArrayEquals("200 OK fallback must overwrite cleanly without duplicating bytes", payload, dest.readBytes())
        } finally {
            stopServer()
            dest.delete()
        }
    }

    @Test
    fun downloadFileFastResumableParallelChunksAndChunkLevelResume() {
        val totalLen = 200 * 1024 // 200 KB split into 4 x 50 KB chunks
        val chunkSize = 50L * 1024L
        val payload = ByteArray(totalLen) { idx -> ((idx * 37 + 19) and 0xFF).toByte() }
        val rangeCalls = AtomicInteger(0)

        val (server, stopServer) = startMiniHttpServer { _, rangeHeader, out ->
            rangeCalls.incrementAndGet()
            val m = Regex("^bytes=(\\d+)-(\\d+)$").matchEntire(rangeHeader ?: "")
            assertNotNull("Parallel chunk downloader must send bounded Range header", m)
            val s = m!!.groupValues[1].toInt()
            val e = m.groupValues[2].toInt()
            val slice = payload.copyOfRange(s, e + 1)
            val hdr = "HTTP/1.1 206 Partial Content\r\n" +
                "Accept-Ranges: bytes\r\n" +
                "Content-Range: bytes $s-$e/$totalLen\r\n" +
                "Content-Length: ${slice.size}\r\n" +
                "Connection: close\r\n\r\n"
            out.write(hdr.toByteArray(Charsets.US_ASCII))
            out.write(slice)
        }

        val workDir = File.createTempFile("ag47_parallel_", "_dir").apply {
            delete()
            mkdirs()
        }
        val dest = File(workDir, "target.apk.part")
        // Pre-seed chunk #1 (bytes 50KB..100KB-1) to verify chunk-level resume skips already-completed chunks!
        val chunksDir = File(workDir, "${dest.name}.chunks").apply { mkdirs() }
        File(chunksDir, "chunk-0001.bin").writeBytes(payload.copyOfRange(50 * 1024, 100 * 1024))

        try {
            val url = "http://127.0.0.1:${server.localPort}/parallel.apk"
            val stages = mutableListOf<String>()
            runBlocking {
                PlataAppUpdater.downloadFileFastResumable(
                    urlStr = url,
                    dest = dest,
                    fallbackLength = totalLen.toLong(),
                    deadlineMs = System.currentTimeMillis() + 30_000L,
                    onProgress = {},
                    onStageText = { stages.add(it) },
                    stageLabel = "安装包",
                    enforceTrustedUrl = false,
                    parallelConnections = 4,
                    chunkSizeBytes = chunkSize,
                    minParallelFileBytes = chunkSize
                )
            }
            assertArrayEquals("Parallel assembled file must match byte-for-byte", payload, dest.readBytes())
            assertEquals("Pre-seeded chunk #1 must be skipped -> only 3 HTTP Range requests", 3, rangeCalls.get())
            assertFalse("Chunks dir must be cleaned up after assembly", chunksDir.exists())
            assertTrue("Stage text must report resume progress", stages.any { it.contains("断点续传") })
        } finally {
            stopServer()
            workDir.deleteRecursively()
        }
    }

    @Test
    fun downloadFileFastResumableFallsBackCleanlyOn200Ok() {
        val payload = ByteArray(96 * 1024) { idx -> ((idx * 17 + 3) and 0xFF).toByte() }
        val (server, stopServer) = startMiniHttpServer { _, _, out ->
            val hdr = "HTTP/1.1 200 OK\r\nContent-Length: ${payload.size}\r\nConnection: close\r\n\r\n"
            out.write(hdr.toByteArray(Charsets.US_ASCII))
            out.write(payload)
        }
        val workDir = File.createTempFile("ag47_parallel_200_", "_dir").apply {
            delete()
            mkdirs()
        }
        val dest = File(workDir, "fallback.apk.part")
        try {
            val url = "http://127.0.0.1:${server.localPort}/no_range_parallel.apk"
            runBlocking {
                PlataAppUpdater.downloadFileFastResumable(
                    urlStr = url,
                    dest = dest,
                    fallbackLength = payload.size.toLong(),
                    deadlineMs = System.currentTimeMillis() + 30_000L,
                    onProgress = {},
                    enforceTrustedUrl = false,
                    parallelConnections = 4,
                    chunkSizeBytes = 32L * 1024L,
                    minParallelFileBytes = 32L * 1024L
                )
            }
            assertArrayEquals("200 OK server must fall back seamlessly to sequential download", payload, dest.readBytes())
        } finally {
            stopServer()
            workDir.deleteRecursively()
        }
    }

    @Test
    fun freeTrackRejectsExplicitNonProductionManifestChannels() {
        fun validate(channel: String) = PlataAppUpdater.validateManifest(
            versionCode = 65,
            versionName = "2.9.22",
            releasedAt = "",
            apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-free-v2.9.22-b65/Ag47-Android-free-v2.9.22-Build65.apk",
            sha256 = "a".repeat(64),
            notes = "",
            sizeBytes = 14_600_000L,
            rawDeltas = emptyList(),
            channel = channel,
            expectedTrack = "free"
        )

        assertNull(validate("beta-debug"))
        assertNull(validate("production-pro"))
        assertNotNull(validate("production"))
        assertNotNull(validate(""))
    }

    @Test
    fun dualTrackProAndFreeIsolationNeverCrossContaminates() {
        val kpg = KeyPairGenerator.getInstance("EC")
        kpg.initialize(ECGenParameterSpec("secp256r1"))
        val kp = kpg.generateKeyPair()
        val pubB64 = Base64.getEncoder().encodeToString(kp.public.encoded)
        val sha65 = "a".repeat(64)
        val sha64 = "b".repeat(64)

        // Trusted allowlist covers both pro and free endpoints
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl(PlataAppUpdater.TOS_DIRECT_PRO_MANIFEST_URL))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("${PlataAppUpdater.TOS_DIRECT_PRO_MANIFEST_URL}.sig"))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl(PlataAppUpdater.CHINA_DIRECT_PRO_MANIFEST_URL))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("${PlataAppUpdater.CHINA_DIRECT_PRO_MANIFEST_URL}.sig"))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl(PlataAppUpdater.PRO_MANIFEST_URL))
        assertTrue(PlataAppUpdater.isTrustedUpdateUrl("${PlataAppUpdater.PRO_MANIFEST_URL}.sig"))
        for (u in PlataAppUpdater.buildImmutableManifestUrls("android-v2.9.22-b65", track = "pro")) {
            assertTrue("Pro immutable URL must be trusted: $u", PlataAppUpdater.isTrustedUpdateUrl(u))
            assertTrue("Pro immutable .sig URL must be trusted: $u.sig", PlataAppUpdater.isTrustedUpdateUrl("$u.sig"))
        }
        for (u in PlataAppUpdater.buildImmutableManifestUrls("android-free-v2.9.22-b65", track = "free")) {
            assertTrue("Free immutable URL must be trusted: $u", PlataAppUpdater.isTrustedUpdateUrl(u))
            assertTrue("Free immutable .sig URL must be trusted: $u.sig", PlataAppUpdater.isTrustedUpdateUrl("$u.sig"))
        }

        val proJson = """
            {
              "versionCode": 65,
              "versionName": "2.9.22",
              "channel": "production-pro",
              "apkUrl": "https://github.com/foxmuldery/plata/releases/download/android-v2.9.22-b65/Ag47-Android-v2.9.22-Build65.apk",
              "sha256": "$sha65",
              "sizeBytes": 14600000
            }
        """.trimIndent().toByteArray(Charsets.UTF_8)
        val freeJson = """
            {
              "versionCode": 64,
              "versionName": "2.9.21",
              "channel": "production",
              "apkUrl": "https://github.com/foxmuldery/plata/releases/download/android-v2.9.21-b64/Ag47-Android-v2.9.21-Build64.apk",
              "sha256": "$sha64",
              "sizeBytes": 14585921
            }
        """.trimIndent().toByteArray(Charsets.UTF_8)

        fun signBytes(data: ByteArray): ByteArray {
            val s = Signature.getInstance("SHA256withECDSA")
            s.initSign(kp.private)
            s.update(data)
            return Base64.getEncoder().encodeToString(s.sign()).toByteArray(Charsets.UTF_8)
        }
        val proSig = signBytes(proJson)
        val freeSig = signBytes(freeJson)

        val jvmParserForTrack: (String) -> (String) -> UpdateReleaseInfo? = { expectedTrack ->
            { raw ->
                val isPro = raw.contains("production-pro")
                PlataAppUpdater.validateManifest(
                    versionCode = if (isPro) 65 else 64,
                    versionName = if (isPro) "2.9.22" else "2.9.21",
                    releasedAt = "",
                    apkUrl = if (isPro)
                        "https://github.com/foxmuldery/plata/releases/download/android-v2.9.22-b65/Ag47-Android-v2.9.22-Build65.apk"
                    else
                        "https://github.com/foxmuldery/plata/releases/download/android-v2.9.21-b64/Ag47-Android-v2.9.21-Build64.apk",
                    sha256 = if (isPro) sha65 else sha64,
                    notes = "",
                    sizeBytes = 14_600_000L,
                    rawDeltas = emptyList(),
                    channel = if (isPro) "production-pro" else "production",
                    expectedTrack = expectedTrack
                )
            }
        }

        // 1. Pro track MUST accept production-pro from pro endpoint, and REJECT free manifest even if misuploaded
        val proPicked = PlataAppUpdater.selectHighestVerifiedManifest(
            pubKeyB64 = pubB64,
            requireSignature = true,
            track = "pro",
            parseManifest = jvmParserForTrack("pro")
        ) { url, _ ->
            when (url) {
                PlataAppUpdater.TOS_DIRECT_PRO_MANIFEST_URL -> proJson
                "${PlataAppUpdater.TOS_DIRECT_PRO_MANIFEST_URL}.sig" -> proSig
                else -> null
            }
        }
        assertNotNull(proPicked)
        assertEquals(65, proPicked!!.versionCode)

        val proRejectedFree = PlataAppUpdater.selectHighestVerifiedManifest(
            pubKeyB64 = pubB64,
            requireSignature = true,
            track = "pro",
            parseManifest = jvmParserForTrack("pro")
        ) { url, _ ->
            when (url) {
                PlataAppUpdater.TOS_DIRECT_PRO_MANIFEST_URL -> freeJson
                "${PlataAppUpdater.TOS_DIRECT_PRO_MANIFEST_URL}.sig" -> freeSig
                else -> null
            }
        }
        assertNull("Pro track MUST reject free-channel manifest", proRejectedFree)

        // 2. Free track MUST accept production from free endpoint, and REJECT production-pro even if misuploaded
        val freePicked = PlataAppUpdater.selectHighestVerifiedManifest(
            pubKeyB64 = pubB64,
            requireSignature = true,
            track = "free",
            parseManifest = jvmParserForTrack("free")
        ) { url, _ ->
            when (url) {
                PlataAppUpdater.TOS_DIRECT_MANIFEST_URL -> freeJson
                "${PlataAppUpdater.TOS_DIRECT_MANIFEST_URL}.sig" -> freeSig
                else -> null
            }
        }
        assertNotNull(freePicked)
        assertEquals(64, freePicked!!.versionCode)

        val freeRejectedPro = PlataAppUpdater.selectHighestVerifiedManifest(
            pubKeyB64 = pubB64,
            requireSignature = true,
            track = "free",
            parseManifest = jvmParserForTrack("free")
        ) { url, _ ->
            when (url) {
                PlataAppUpdater.TOS_DIRECT_MANIFEST_URL -> proJson
                "${PlataAppUpdater.TOS_DIRECT_MANIFEST_URL}.sig" -> proSig
                else -> null
            }
        }
        assertNull("Free track MUST reject production-pro manifest", freeRejectedPro)
    }

    @Test
    fun localizedNotesResolvesExactPrimaryEnglishAndLegacyFallback() {
        val info = UpdateReleaseInfo(
            versionCode = 86,
            versionName = "2.9.43",
            releasedAt = "2026-12-23T12:00:00Z",
            apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.43-b86/Ag47-Android-v2.9.43-Build86.apk",
            sha256 = "a".repeat(64),
            notes = "新增暗房自动保存功能。",
            sizeBytes = 1024L,
            notesI18n = mapOf(
                "zh-Hans" to "新增暗房自动保存功能。",
                "zh-Hant" to "新增暗房自動儲存功能。",
                "en" to "Added Darkroom auto-save.",
                "ja" to "暗室の自動保存を追加しました。",
                "pt" to "Adicionado salvamento automático na câmara escura."
            )
        )
        assertEquals("新增暗房自动保存功能。", info.localizedNotes("zh-Hans"))
        assertEquals("新增暗房自動儲存功能。", info.localizedNotes("zh-TW"))
        assertEquals("暗室の自動保存を追加しました。", info.localizedNotes("ja"))
        assertEquals("Adicionado salvamento automático na câmara escura.", info.localizedNotes("pt-BR"))
        assertEquals("Added Darkroom auto-save.", info.localizedNotes("fr"))
        assertEquals("Added Darkroom auto-save.", info.localizedNotes(null))

        val legacy = info.copy(notesI18n = emptyMap())
        assertEquals("新增暗房自动保存功能。", legacy.localizedNotes("en"))
    }

    private fun assertThrowsAndCleansUp(outFile: File, block: () -> Unit) {
        var threw = false
        try {
            block()
        } catch (_: Throwable) {
            threw = true
        }
        assertTrue("Expected delta patcher to reject invalid stream", threw)
        assertFalse("Failed patch output must be deleted", outFile.exists())
    }

    private fun writeDeterministicZip(dest: File, entries: Map<String, ByteArray>) {
        ZipOutputStream(FileOutputStream(dest)).use { zos ->
            for ((name, bytes) in entries) {
                val entry = ZipEntry(name).apply { time = 1_700_000_000_000L }
                zos.putNextEntry(entry)
                zos.write(bytes)
                zos.closeEntry()
            }
        }
    }
}
