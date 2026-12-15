package com.plata.darkroom.gl

import java.lang.ref.WeakReference

/** Weak identity cache for the bitmap currently uploaded to a static-preview GL texture. */
internal class StaticBitmapUploadCache<T : Any> {
    private var uploadedBitmap: WeakReference<T>? = null
    private var uploadedGenerationId = Int.MIN_VALUE
    private var uploadedWidth = 0
    private var uploadedHeight = 0

    @Synchronized
    fun needsUpload(bitmap: T, generationId: Int, width: Int, height: Int): Boolean =
        uploadedBitmap?.get() !== bitmap ||
            uploadedGenerationId != generationId ||
            uploadedWidth != width ||
            uploadedHeight != height

    @Synchronized
    fun recordUpload(bitmap: T, generationId: Int, width: Int, height: Int) {
        uploadedBitmap = WeakReference(bitmap)
        uploadedGenerationId = generationId
        uploadedWidth = width
        uploadedHeight = height
    }

    /** Returns the previous source, if still alive, and invalidates residency for a new EGL context. */
    @Synchronized
    fun onContextCreated(): T? {
        val previous = uploadedBitmap?.get()
        clearLocked()
        return previous
    }

    /** Drops weak identity and key metadata when the renderer is disposed. */
    @Synchronized
    fun clear() = clearLocked()

    private fun clearLocked() {
        uploadedBitmap?.clear()
        uploadedBitmap = null
        uploadedGenerationId = Int.MIN_VALUE
        uploadedWidth = 0
        uploadedHeight = 0
    }
}
