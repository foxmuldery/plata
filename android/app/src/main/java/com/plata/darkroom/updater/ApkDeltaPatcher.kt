package com.plata.darkroom.updater

import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.EOFException
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.security.MessageDigest
import java.util.zip.GZIPInputStream

/**
 * Pure-Kotlin, zero-dependency, zero-GPL byte-exact APK binary delta patcher (`AG47BDP1`).
 *
 * Reconstructs the EXACT signed target APK byte-for-byte (preserving APK Signature Scheme v2/v3
 * untouched) by streaming COPY/INSERT opcodes from a GZIP-compressed `.agdelta` patch file against
 * the currently installed base APK (`context.applicationInfo.sourceDir`), with strict pre-deducted
 * output-budget enforcement, explicit OP_END termination, trailing-byte rejection, and
 * cryptographic SHA-256 verification on BOTH the base APK and the reconstructed target APK.
 */
object ApkDeltaPatcher {
    private val MAGIC = byteArrayOf(
        'A'.code.toByte(), 'G'.code.toByte(), '4'.code.toByte(), '7'.code.toByte(),
        'B'.code.toByte(), 'D'.code.toByte(), 'P'.code.toByte(), '1'.code.toByte()
    )
    private const val HEADER_SIZE = 80
    private const val OP_COPY = 1
    private const val OP_INSERT = 2
    private const val OP_END = 3
    private const val IO_BUF_SIZE = 64 * 1024
    const val MAX_TARGET_BYTES: Long = 64L * 1024L * 1024L
    const val MAX_INSERT_CHUNK_BYTES: Int = 16 * 1024 * 1024

    fun sha256Hex(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { input ->
            val buf = ByteArray(IO_BUF_SIZE)
            while (true) {
                val n = input.read(buf)
                if (n <= 0) break
                digest.update(buf, 0, n)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    /**
     * Applies [patchFile] onto [baseApk], writing the byte-exact reconstructed APK to [outApk].
     * Throws on ANY magic, base-hash, bounds, budget, truncation, trailing-data, size, or
     * target-hash mismatch and cleans up [outApk].
     */
    fun applyPatch(
        baseApk: File,
        patchFile: File,
        outApk: File,
        expectedTargetSha256: String? = null,
        maxOutputBytes: Long = MAX_TARGET_BYTES,
        onProgress: (Float) -> Unit = {}
    ) {
        if (!baseApk.exists() || !baseApk.canRead()) {
            error("Base APK is not readable: ${baseApk.absolutePath}")
        }
        if (!patchFile.exists() || patchFile.length() < HEADER_SIZE) {
            error("Delta patch file missing or truncated")
        }
        if (maxOutputBytes <= 0L || maxOutputBytes > MAX_TARGET_BYTES) {
            error("Invalid maxOutputBytes budget: $maxOutputBytes")
        }

        try {
            FileInputStream(patchFile).use { rawIn ->
                val header = ByteArray(HEADER_SIZE)
                readFully(rawIn, header, 0, HEADER_SIZE)

                for (i in MAGIC.indices) {
                    if (header[i] != MAGIC[i]) {
                        error("Invalid AG47BDP1 delta magic")
                    }
                }

                val targetSize = readLongBE(header, 8)
                if (targetSize <= 0L || targetSize > maxOutputBytes) {
                    error("Unreasonable target APK size: $targetSize (limit=$maxOutputBytes)")
                }

                val headerBaseSha = header.copyOfRange(16, 48).toHex()
                val headerTargetSha = header.copyOfRange(48, 80).toHex()

                if (!expectedTargetSha256.isNullOrBlank() &&
                    !headerTargetSha.equals(expectedTargetSha256.trim(), ignoreCase = true)
                ) {
                    error("Delta patch target SHA-256 does not match manifest")
                }

                // Pre-verify installed base APK hash before applying any bytes
                val actualBaseSha = sha256Hex(baseApk)
                if (!actualBaseSha.equals(headerBaseSha, ignoreCase = true)) {
                    error("Installed base APK SHA-256 mismatch (expected $headerBaseSha, got $actualBaseSha)")
                }

                val targetDigest = MessageDigest.getInstance("SHA-256")
                val buf = ByteArray(IO_BUF_SIZE)
                var remainingBudget = targetSize
                var writtenTotal = 0L
                val baseLen = baseApk.length()
                var sawEnd = false

                RandomAccessFile(baseApk, "r").use { baseRaf ->
                    DataInputStream(BufferedInputStream(GZIPInputStream(rawIn, IO_BUF_SIZE), IO_BUF_SIZE)).use { opIn ->
                        BufferedOutputStream(FileOutputStream(outApk), IO_BUF_SIZE).use { out ->
                            while (true) {
                                val op = opIn.read()
                                if (op == -1) {
                                    throw EOFException("Truncated delta stream: missing explicit OP_END")
                                }
                                if (op == OP_END) {
                                    sawEnd = true
                                    break
                                }
                                when (op) {
                                    OP_COPY -> {
                                        val oldOffset = opIn.readLong()
                                        val length = opIn.readInt()
                                        if (oldOffset < 0L || length <= 0 || oldOffset > baseLen || length.toLong() > baseLen - oldOffset) {
                                            error("OP_COPY out of bounds (offset=$oldOffset, len=$length, baseLen=$baseLen)")
                                        }
                                        if (length.toLong() > remainingBudget) {
                                            error("OP_COPY exceeds remaining output budget (len=$length, remaining=$remainingBudget)")
                                        }
                                        remainingBudget -= length.toLong()

                                        baseRaf.seek(oldOffset)
                                        var rem = length
                                        while (rem > 0) {
                                            val chunk = minOf(rem, buf.size)
                                            baseRaf.readFully(buf, 0, chunk)
                                            out.write(buf, 0, chunk)
                                            targetDigest.update(buf, 0, chunk)
                                            rem -= chunk
                                            writtenTotal += chunk
                                        }
                                    }

                                    OP_INSERT -> {
                                        val length = opIn.readInt()
                                        if (length <= 0 || length > MAX_INSERT_CHUNK_BYTES) {
                                            error("OP_INSERT invalid chunk length: $length")
                                        }
                                        if (length.toLong() > remainingBudget) {
                                            error("OP_INSERT exceeds remaining output budget (len=$length, remaining=$remainingBudget)")
                                        }
                                        remainingBudget -= length.toLong()

                                        var rem = length
                                        while (rem > 0) {
                                            val chunk = minOf(rem, buf.size)
                                            opIn.readFully(buf, 0, chunk)
                                            out.write(buf, 0, chunk)
                                            targetDigest.update(buf, 0, chunk)
                                            rem -= chunk
                                            writtenTotal += chunk
                                        }
                                    }

                                    else -> error("Unknown delta opcode: $op")
                                }

                                onProgress((writtenTotal.toFloat() / targetSize.toFloat()).coerceIn(0f, 1f))
                            }
                            out.flush()
                        }

                        if (!sawEnd) {
                            throw EOFException("Delta stream ended without OP_END")
                        }
                        if (opIn.read() != -1) {
                            error("Trailing data detected after OP_END in delta stream")
                        }
                    }
                }

                if (remainingBudget != 0L || writtenTotal != targetSize) {
                    error("Rebuilt APK size mismatch: expected $targetSize, got $writtenTotal")
                }

                val actualTargetSha = targetDigest.digest().toHex()
                if (!actualTargetSha.equals(headerTargetSha, ignoreCase = true)) {
                    error("Rebuilt APK SHA-256 verification failed")
                }
                onProgress(1f)
            }
        } catch (t: Throwable) {
            if (outApk.exists()) outApk.delete()
            throw t
        }
    }

    private fun readFully(input: FileInputStream, dest: ByteArray, off: Int, len: Int) {
        var read = 0
        while (read < len) {
            val n = input.read(dest, off + read, len - read)
            if (n <= 0) throw EOFException("Unexpected EOF while reading delta header")
            read += n
        }
    }

    private fun readLongBE(src: ByteArray, offset: Int): Long {
        var v = 0L
        for (i in 0 until 8) {
            v = (v shl 8) or (src[offset + i].toLong() and 0xFFL)
        }
        return v
    }

    private fun ByteArray.toHex(): String = joinToString("") { "%02x".format(it) }
}
