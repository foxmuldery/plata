package com.plata.darkroom.data

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore

/** Own the stream before opening a codec. Publish only nonempty images after close succeeds. */
internal fun publishImage(
    context: Context,
    fileName: String,
    mimeType: String = "image/jpeg",
    canPublish: () -> Boolean = { true },
    encode: (java.io.OutputStream) -> Boolean
): Uri? {
    if (!canPublish()) return null
    val resolver = context.contentResolver
    val values = ContentValues().apply {
        put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
        put(MediaStore.Images.Media.MIME_TYPE, mimeType)
        if (Build.VERSION.SDK_INT >= 29) {
            put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/Ag47")
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
    }
    var pending: Uri? = null
    return try {
        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: return null
        pending = uri
        val stream = resolver.openOutputStream(uri) ?: return null
        stream.use { dest ->
            val counted = object : java.io.FilterOutputStream(dest) {
                var count = 0L
                override fun write(b: Int) { out.write(b); count++ }
                override fun write(b: ByteArray, off: Int, len: Int) { out.write(b, off, len); count += len }
            }
            if (!encode(counted) || counted.count == 0L) return null
            counted.flush()
        }
        if (!canPublish()) return null
        if (Build.VERSION.SDK_INT >= 29) {
            val done = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
            if (resolver.update(uri, done, null, null) != 1) return null
        }
        pending = null
        uri
    } catch (_: Exception) { null } finally {
        pending?.let { runCatching { resolver.delete(it, null, null) } }
    }
}
