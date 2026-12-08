package com.plata.darkroom.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ColorSpace
import android.graphics.Matrix
import android.net.Uri
import androidx.exifinterface.media.ExifInterface
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.sqrt

class NegativeStorage(private val context: Context) {

    companion object {
        const val MAX_IMPORT_BYTES: Long = 50L * 1024L * 1024L
        const val MAX_DECODE_PIXELS: Long = 16_000_000L

        internal fun isCommittedNegativeFile(file: File): Boolean =
            file.isFile &&
                !file.name.startsWith(".") &&
                file.name.startsWith("NEG_") &&
                file.extension.equals("jpg", ignoreCase = true)

        internal fun trimCommittedNegativesInDir(dir: File, maxKeep: Int = 40): Int {
            val files = dir.listFiles()
                ?.filter { isCommittedNegativeFile(it) }
                ?.sortedByDescending { it.lastModified() }
                ?: return 0
            if (files.size <= maxKeep) return 0
            var deleted = 0
            files.drop(maxKeep).forEach { if (it.delete()) deleted++ }
            return deleted
        }
    }

    private val commitLock = Any()

    private val negativesDir: File
        get() = File(context.filesDir, "negatives").apply {
            if (!exists()) mkdirs()
        }

    /**
     * Dedicated staging directory on the same filesystem (`filesDir`) as `negatives/` so atomic
     * `renameTo()` succeeds while in-flight `.tmp` files are NEVER visible to eviction or loaders.
     */
    private val stagingDir: File
        get() = File(context.filesDir, "negatives_staging").apply {
            if (!exists()) mkdirs()
        }

    /**
     * Stages JPEG encoding to an isolated `.tmp` file in `negatives_staging/`, verifies `compress()`
     * + non-zero output, then enters a single [commitLock] boundary to re-verify [isStillCurrent]
     * BEFORE atomically moving the file into `negatives/` as `NEG_*.jpg` and trimming committed files.
     * Returns `null` (preserving existing negatives untouched) if encoding fails or stale.
     */
    fun saveSilentNegative(
        bitmap: Bitmap,
        isStillCurrent: () -> Boolean = { true }
    ): File? {
        val dir = negativesDir
        val tempFile = File(stagingDir, "stage_neg_${System.currentTimeMillis()}_${System.nanoTime()}.tmp")
        try {
            val encoded = FileOutputStream(tempFile).use { fos ->
                val ok = bitmap.compress(Bitmap.CompressFormat.JPEG, 95, fos)
                fos.flush()
                ok
            }
            if (!encoded || !tempFile.exists() || tempFile.length() <= 0L) {
                tempFile.delete()
                return null
            }
            synchronized(commitLock) {
                if (!isStillCurrent()) {
                    tempFile.delete()
                    return null
                }
                val stamp = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).format(Date())
                val outFile = File(dir, "NEG_$stamp.jpg")
                if (!tempFile.renameTo(outFile)) {
                    tempFile.delete()
                    return null
                }
                trimOldNegativesIfNeeded()
                return outFile
            }
        } catch (_: Throwable) {
            if (tempFile.exists()) runCatching { tempFile.delete() }
            return null
        }
    }

    fun saveRawJpegNegative(jpegBytes: ByteArray): Bitmap? {
        val dir = negativesDir
        val stage = stagingDir
        val rawTemp = File(stage, "stage_raw_${System.currentTimeMillis()}_${System.nanoTime()}.tmp")
        val normTemp = File(stage, "stage_norm_${System.currentTimeMillis()}_${System.nanoTime()}.tmp")
        try {
            FileOutputStream(rawTemp).use { it.write(jpegBytes); it.flush() }
            val oriented = decodeOrientedBitmap(rawTemp.absolutePath, maxEdge = 2400) ?: return null
            val encoded = FileOutputStream(normTemp).use { fos ->
                val ok = oriented.compress(Bitmap.CompressFormat.JPEG, 95, fos)
                fos.flush()
                ok
            }
            if (!encoded || !normTemp.exists() || normTemp.length() <= 0L) {
                return null
            }
            synchronized(commitLock) {
                val stamp = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).format(Date())
                val outFile = File(dir, "NEG_$stamp.jpg")
                if (!normTemp.renameTo(outFile)) {
                    return null
                }
                trimOldNegativesIfNeeded()
            }
            return oriented
        } catch (_: Throwable) {
            return null
        } finally {
            if (rawTemp.exists()) runCatching { rawTemp.delete() }
            if (normTemp.exists()) runCatching { normTemp.delete() }
        }
    }

    /**
     * Copies (<= 50 MB) and decodes a gallery URI into a bounded sRGB Bitmap (<= 16 MP) WITHOUT
     * persisting to `negatives/` or trimming older negatives. Caller verifies generation before
     * committing via [saveSilentNegative].
     */
    fun decodeGalleryUriWithoutPersisting(uri: Uri, maxEdge: Int = 2400): Bitmap? {
        val tempFile = File(context.cacheDir, "import_temp_${System.currentTimeMillis()}_${System.nanoTime()}.jpg")
        try {
            val copied = context.contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(tempFile).use { output ->
                    val buf = ByteArray(16 * 1024)
                    var total = 0L
                    while (true) {
                        val read = input.read(buf)
                        if (read <= 0) break
                        total += read
                        if (total > MAX_IMPORT_BYTES) {
                            return null
                        }
                        output.write(buf, 0, read)
                    }
                    output.flush()
                    total
                }
            } ?: return null
            if (copied <= 0L) return null

            return decodeOrientedBitmap(tempFile.absolutePath, maxEdge)
        } catch (_: Exception) {
            return null
        } finally {
            tempFile.delete()
        }
    }

    fun importFromGalleryUri(uri: Uri, maxEdge: Int = 2400): Bitmap? {
        val bitmap = decodeGalleryUriWithoutPersisting(uri, maxEdge) ?: return null
        saveSilentNegative(bitmap)
        return bitmap
    }

    fun loadLatestNegative(): Bitmap? {
        val latest = negativesDir.listFiles()
            ?.filter { isCommittedNegativeFile(it) }
            ?.maxByOrNull { it.lastModified() }
            ?: return null
        return decodeOrientedBitmap(latest.absolutePath, maxEdge = 2048)
    }

    fun loadNegativeCount(): Int {
        return negativesDir.listFiles()
            ?.count { isCommittedNegativeFile(it) }
            ?: 0
    }

    private fun trimOldNegativesIfNeeded(maxKeep: Int = 40) {
        trimCommittedNegativesInDir(negativesDir, maxKeep)
    }

    private fun decodeOrientedBitmap(path: String, maxEdge: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sampleSize = 1
        while (
            (bounds.outWidth / sampleSize) > maxEdge * 2 ||
            (bounds.outHeight / sampleSize) > maxEdge * 2 ||
            ((bounds.outWidth.toLong() / sampleSize) * (bounds.outHeight.toLong() / sampleSize)) > MAX_DECODE_PIXELS
        ) {
            sampleSize *= 2
        }

        val decodeOpts = BitmapFactory.Options().apply {
            inSampleSize = sampleSize
            inPreferredConfig = Bitmap.Config.ARGB_8888
            // Enforce explicit sRGB working colorspace so wide-gamut inputs (Display P3) match GLSL sRGB EOTF
            inPreferredColorSpace = ColorSpace.get(ColorSpace.Named.SRGB)
        }
        val decoded = BitmapFactory.decodeFile(path, decodeOpts) ?: return null

        val orientation = runCatching {
            ExifInterface(path).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL
            )
        }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)

        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                matrix.postRotate(90f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                matrix.postRotate(270f)
                matrix.postScale(-1f, 1f)
            }
        }

        val maxDim = maxOf(decoded.width, decoded.height)
        val totalPixels = decoded.width.toLong() * decoded.height.toLong()
        val edgeScale = if (maxDim > maxEdge) maxEdge.toFloat() / maxDim.toFloat() else 1f
        val areaScale = if (totalPixels > MAX_DECODE_PIXELS) {
            sqrt(MAX_DECODE_PIXELS.toDouble() / totalPixels.toDouble()).toFloat()
        } else {
            1f
        }
        val finalScale = minOf(edgeScale, areaScale)
        if (finalScale < 0.999f) {
            matrix.postScale(finalScale, finalScale)
        }

        if (matrix.isIdentity) return decoded
        val transformed = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
        if (transformed !== decoded) decoded.recycle()
        return transformed
    }
}
