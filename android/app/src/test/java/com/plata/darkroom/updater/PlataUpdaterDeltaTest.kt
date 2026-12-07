package com.plata.darkroom.updater

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.io.File
import java.security.MessageDigest
import java.util.zip.GZIPOutputStream

class PlataUpdaterDeltaTest {

    @Test
    fun deltaSelectionAndChinaDirectCandidates() {
        val d46 = DeltaPatchInfo(
            fromVersionCode = 46,
            fromSha256 = "8d9973ac0b1a8575d28e6198be37b57d210e6062543530bb90e3d94af1a26fc2",
            patchUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.4-b47/PLATA-Android-delta-b46-to-b47.agdelta",
            patchSha256 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
            patchSizeBytes = 1209445L
        )
        val release = UpdateReleaseInfo(
            versionCode = 47,
            versionName = "2.9.4",
            releasedAt = "2026-12-08T00:00:00Z",
            apkUrl = "https://github.com/foxmuldery/plata/releases/download/android-v2.9.4-b47/PLATA-Android-v2.9.4-Build47.apk",
            sha256 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            notes = "Delta OTA",
            sizeBytes = 19325422L,
            deltas = listOf(d46)
        )

        assertEquals(d46, release.deltaFor(46))
        assertEquals(null, release.deltaFor(42))

        val candidates = PlataAppUpdater.buildDownloadCandidates(d46.patchUrl)
        assertTrue(
            "China-direct proxy must be candidate #0 for .agdelta",
            candidates.first() == "https://plata-diag.foxlaoy.com/ota/android/apk/android-v2.9.4-b47/PLATA-Android-delta-b46-to-b47.agdelta"
        )
        assertTrue(candidates.contains(d46.patchUrl))
    }

    @Test
    fun applyPatchReconstructsByteExactTargetAndRejectsTampering() {
        val tmpDir = createTempDir("ag47_delta_test")
        try {
            val baseBytes = ByteArray(16_384) { i -> ((i * 31 + 7) and 0xFF).toByte() }
            val prefix = baseBytes.copyOfRange(0, 6_000)
            val inserted = "AG47-V294-NEW-DEX-BYTES".repeat(40).toByteArray()
            val suffix = baseBytes.copyOfRange(8_000, 16_384)
            val targetBytes = prefix + inserted + suffix

            val baseFile = File(tmpDir, "base.apk").apply { writeBytes(baseBytes) }
            val patchFile = File(tmpDir, "delta.agdelta")
            val outFile = File(tmpDir, "rebuilt.apk")

            val baseSha = MessageDigest.getInstance("SHA-256").digest(baseBytes)
            val targetSha = MessageDigest.getInstance("SHA-256").digest(targetBytes)
            val targetShaHex = targetSha.joinToString("") { "%02x".format(it) }

            val opPayload = ByteArrayOutputStream().use { bos ->
                GZIPOutputStream(bos).use { gz ->
                    DataOutputStream(gz).use { dos ->
                        dos.writeByte(1) // OP_COPY prefix
                        dos.writeLong(0L)
                        dos.writeInt(prefix.size)
                        dos.writeByte(2) // OP_INSERT middle
                        dos.writeInt(inserted.size)
                        dos.write(inserted)
                        dos.writeByte(1) // OP_COPY suffix
                        dos.writeLong(8_000L)
                        dos.writeInt(suffix.size)
                        dos.writeByte(3) // OP_END
                    }
                }
                bos.toByteArray()
            }

            ByteArrayOutputStream().use { patchBos ->
                DataOutputStream(patchBos).use { dos ->
                    dos.write("AG47BDP1".toByteArray(Charsets.US_ASCII))
                    dos.writeLong(targetBytes.size.toLong())
                    dos.write(baseSha)
                    dos.write(targetSha)
                    dos.write(opPayload)
                }
                patchFile.writeBytes(patchBos.toByteArray())
            }

            ApkDeltaPatcher.applyPatch(baseFile, patchFile, outFile, expectedTargetSha256 = targetShaHex)
            assertArrayEquals(targetBytes, outFile.readBytes())
            assertEquals(targetShaHex, ApkDeltaPatcher.sha256Hex(outFile))

            // Tampered base must fail & clean up output file
            val tamperedBase = File(tmpDir, "tampered.apk").apply {
                val copy = baseBytes.copyOf()
                copy[100] = (copy[100].toInt() xor 0xFF).toByte()
                writeBytes(copy)
            }
            val badOut = File(tmpDir, "bad_out.apk")
            var threw = false
            try {
                ApkDeltaPatcher.applyPatch(tamperedBase, patchFile, badOut, expectedTargetSha256 = targetShaHex)
            } catch (_: Throwable) {
                threw = true
            }
            assertTrue("Tampered base APK must be rejected", threw)
            assertFalse("Failed patch output must be deleted", badOut.exists())
        } finally {
            tmpDir.deleteRecursively()
        }
    }

    @Test
    fun realPythonGeneratedDeltaPatchMatchesSignedTargetApkBitForBit() {
        val baseApk = File("/Users/tusun/Downloads/plata/android/PLATA-Android-v2.9.2-Build45.apk")
        val targetApk = File("/Users/tusun/Downloads/plata/android/PLATA-Android-v2.9.3-Build46.apk")
        val realPatch = File("/tmp/test_45_to_46.agdelta")
        if (!baseApk.exists() || !targetApk.exists() || !realPatch.exists()) return

        val rebuilt = File("/tmp/test_kotlin_rebuilt_b46.apk")
        try {
            val expectedSha = ApkDeltaPatcher.sha256Hex(targetApk)
            ApkDeltaPatcher.applyPatch(baseApk, realPatch, rebuilt, expectedTargetSha256 = expectedSha)
            assertEquals(targetApk.length(), rebuilt.length())
            assertEquals(expectedSha, ApkDeltaPatcher.sha256Hex(rebuilt))
        } finally {
            rebuilt.delete()
        }
    }
}
