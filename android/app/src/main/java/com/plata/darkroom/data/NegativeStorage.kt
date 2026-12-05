package com.plata.darkroom.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.net.Uri
import androidx.exifinterface.media.ExifInterface
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class NegativeStorage(private val context: Context) {

    private val negativesDir: File
        get() = File(context.filesDir, "negatives").apply {
            if (!exists()) mkdirs()
        }

    fun saveSilentNegative(bitmap: Bitmap): File {
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).format(Date())
        val outFile = File(negativesDir, "NEG_$stamp.jpg")
        FileOutputStream(outFile).use { fos ->
            bitmap.compress(Bitmap.CompressFormat.JPEG, 95, fos)
        }
        trimOldNegativesIfNeeded()
        return outFile
    }

    fun saveRawJpegNegative(jpegBytes: ByteArray): Bitmap? {
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).format(Date())
        val outFile = File(negativesDir, "NEG_$stamp.jpg")
        FileOutputStream(outFile).use { it.write(jpegBytes) }
        val oriented = decodeOrientedBitmap(outFile.absolutePath, maxEdge = 2400) ?: return null
        // Overwrite with orientation-normalized negative for consistent darkroom rendering
        FileOutputStream(outFile).use { fos ->
            oriented.compress(Bitmap.CompressFormat.JPEG, 95, fos)
        }
        trimOldNegativesIfNeeded()
        return oriented
    }

    fun importFromGalleryUri(uri: Uri, maxEdge: Int = 2400): Bitmap? {
        val tempFile = File(context.cacheDir, "import_temp_${System.currentTimeMillis()}.jpg")
        try {
            context.contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(tempFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return null
            val bitmap = decodeOrientedBitmap(tempFile.absolutePath, maxEdge) ?: return null
            saveSilentNegative(bitmap)
            return bitmap
        } catch (_: Exception) {
            return null
        } finally {
            tempFile.delete()
        }
    }

    fun loadLatestNegative(): Bitmap? {
        val latest = negativesDir.listFiles()
            ?.filter { it.isFile && it.extension.equals("jpg", ignoreCase = true) }
            ?.maxByOrNull { it.lastModified() }
            ?: return null
        return decodeOrientedBitmap(latest.absolutePath, maxEdge = 2048)
    }

    fun loadNegativeCount(): Int {
        return negativesDir.listFiles()
            ?.count { it.isFile && it.extension.equals("jpg", ignoreCase = true) }
            ?: 0
    }

    private fun trimOldNegativesIfNeeded(maxKeep: Int = 40) {
        val files = negativesDir.listFiles()
            ?.filter { it.isFile && it.extension.equals("jpg", ignoreCase = true) }
            ?.sortedByDescending { it.lastModified() }
            ?: return
        if (files.size > maxKeep) {
            files.drop(maxKeep).forEach { it.delete() }
        }
    }

    private fun decodeOrientedBitmap(path: String, maxEdge: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sampleSize = 1
        while ((bounds.outWidth / sampleSize) > maxEdge * 2 || (bounds.outHeight / sampleSize) > maxEdge * 2) {
            sampleSize *= 2
        }

        val decodeOpts = BitmapFactory.Options().apply {
            inSampleSize = sampleSize
            inPreferredConfig = Bitmap.Config.ARGB_8888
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
        if (maxDim > maxEdge) {
            val scale = maxEdge.toFloat() / maxDim.toFloat()
            matrix.postScale(scale, scale)
        }

        if (matrix.isIdentity) return decoded
        val transformed = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
        if (transformed !== decoded) decoded.recycle()
        return transformed
    }
}
