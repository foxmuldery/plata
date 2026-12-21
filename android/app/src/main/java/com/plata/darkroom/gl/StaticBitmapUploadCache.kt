package com.plata.darkroom.gl

import java.lang.ref.WeakReference

/** Immutable input snapshot. Live frames arrive independently via SurfaceTexture. */
internal class PreviewInputs<T : Any, P : Any>(
    val live: Boolean,
    val params: P,
    source: T?,
    generation: Int,
    val previewVisible: Boolean = true
) {
    // Keep only the current static source until replaced or disposed so a new
    // EGL context can restore exactly what is on screen, even with no UI update.
    val bitmap = if (live) null else source
    private val generationId = if (bitmap == null) 0 else generation

    fun matches(live: Boolean, params: P, source: T?, generation: Int, previewVisible: Boolean = true): Boolean =
        this.live == live && this.previewVisible == previewVisible && this.params == params &&
            (live || (bitmap === source && (source == null || generationId == generation)))
}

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
