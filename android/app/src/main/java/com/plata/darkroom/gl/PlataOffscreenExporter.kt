package com.plata.darkroom.gl

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorSpace
import android.graphics.Paint
import android.graphics.Path
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import android.net.Uri
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.GLES30
import android.opengl.GLUtils
import android.opengl.Matrix
import androidx.core.content.FileProvider
import androidx.exifinterface.media.ExifInterface
import com.plata.darkroom.data.publishImage
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.EaselAspectRatio
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintExportPreset
import com.plata.darkroom.model.PrintMatStyle
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.pow
import kotlin.math.sin
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

data class ExhibitionPlaqueSpec(
    val showFilmInfo: Boolean = true,
    val showTonalSwatches: Boolean = true,
    val showBrandStamp: Boolean = true,
    val artistNote: String = "",
    val stockCode: String = "STREET 400",
    val filterCode: String = "OFF",
    val toningCode: String = "SILVER",
    val paramsReadout: String = "",
    val dateStamp: String = ""
) {
    val trimmedNote: String get() = artistNote.trim()
    val hasAnyContent: Boolean
        get() = showFilmInfo || showTonalSwatches || showBrandStamp || trimmedNote.isNotEmpty()

    companion object {
        /** 7-step silver-gelatin archival tonal palette matching the active paper toning. */
        fun swatchColors(tone: PaperTone, stockCode: String = ""): IntArray {
            val code = stockCode.uppercase(Locale.US)
            val stops: FloatArray
            var tintR = 0f
            var tintG = 0f
            var tintB = 0f

            when {
                code.contains("FROST") || code.contains("AIR") -> {
                    stops = floatArrayOf(0.22f, 0.39f, 0.55f, 0.70f, 0.83f, 0.92f, 0.98f)
                    tintR = -0.015f; tintG = 0.005f; tintB = 0.032f
                }
                code.contains("HI-CON") || code.contains("HICON") -> {
                    stops = floatArrayOf(0.02f, 0.05f, 0.14f, 0.46f, 0.83f, 0.95f, 0.99f)
                }
                code.contains("INFRA") -> {
                    stops = floatArrayOf(0.01f, 0.04f, 0.18f, 0.58f, 0.88f, 0.96f, 1.00f)
                    tintR = 0.012f; tintG = -0.004f; tintB = -0.016f
                }
                code.contains("GRIT") || code.contains("NOIR") -> {
                    stops = floatArrayOf(0.02f, 0.07f, 0.17f, 0.37f, 0.66f, 0.87f, 0.97f)
                }
                code.contains("CINE") -> {
                    stops = floatArrayOf(0.13f, 0.23f, 0.36f, 0.49f, 0.63f, 0.76f, 0.88f)
                    tintR = -0.008f; tintG = 0.006f; tintB = 0.012f
                }
                code.contains("INSTANT") -> {
                    stops = floatArrayOf(0.16f, 0.27f, 0.40f, 0.54f, 0.68f, 0.81f, 0.92f)
                    tintR = 0.024f; tintG = 0.012f; tintB = -0.022f
                }
                code.contains("MONO") || code.contains("PAN") -> {
                    stops = floatArrayOf(0.05f, 0.18f, 0.34f, 0.50f, 0.66f, 0.82f, 0.95f)
                }
                else -> {
                    stops = floatArrayOf(0.03f, 0.12f, 0.28f, 0.50f, 0.73f, 0.88f, 0.97f)
                }
            }

            return IntArray(stops.size) { i ->
                val l = stops[i]
                val base = when (tone) {
                    PaperTone.SILVER -> Triple(l * 0.955f, l * 0.985f, (l * 1.038f).coerceAtMost(1f))
                    PaperTone.SELENIUM -> {
                        val p = (sin(l * Math.PI).toFloat() * 0.072f) + (1f - l) * 0.052f
                        Triple((l + p * 0.68f).coerceAtMost(1f), (l - p * 0.52f).coerceAtLeast(0f), (l + p * 1.18f).coerceAtMost(1f))
                    }
                    PaperTone.WARM -> {
                        val w = (sin(l * Math.PI).toFloat() * 0.095f) + l * 0.032f
                        Triple((l + w * 1.08f).coerceAtMost(1f), (l + w * 0.44f).coerceAtMost(1f), (l - w * 0.95f).coerceAtLeast(0f))
                    }
                }
                val midW = sin(l * Math.PI).toFloat() * 0.85f + 0.15f
                val r = (base.first + tintR * midW).coerceIn(0f, 1f)
                val g = (base.second + tintG * midW).coerceIn(0f, 1f)
                val b = (base.third + tintB * midW).coerceIn(0f, 1f)
                Color.rgb((r * 255f).roundToInt(), (g * 255f).roundToInt(), (b * 255f).roundToInt())
            }
        }
    }
}

data class PrintExportResult(
    val galleryUri: Uri?,
    val shareUri: Uri,
    val fileName: String,
    val width: Int,
    val height: Int
)

/**
 * Offscreen OpenGL ES 3.0 (EGL14 Pbuffer) high-resolution silver-gelatin print exporter.
 * Executes the exact same 3-pass photochemical PlataGLPipeline as the live viewfinder and Darkroom easel.
 */
object PlataOffscreenExporter {

    /** Snaps any pixel dimension to an exact 16 px JPEG MCU multiple to eliminate social-CDN macroblock padding ringing. */
    fun snap16(value: Int): Int = ((value + 8) / 16).coerceAtLeast(1) * 16

    /**
     * Samples a 9x9 linear-light neighborhood around normalized photo UV [0..1]x[0..1]
     * and returns log2(L / 0.18) as the Seed-Luma anchor for Edge-Locked Dodge & Burn.
     */
    fun sampleSeedLogLuma(bitmap: Bitmap?, u: Float, v: Float): Float {
        if (bitmap == null || bitmap.width <= 0 || bitmap.height <= 0) return 0f
        val w = bitmap.width
        val h = bitmap.height
        val cx = (u.coerceIn(0f, 1f) * (w - 1)).roundToInt()
        val cy = (v.coerceIn(0f, 1f) * (h - 1)).roundToInt()
        fun srgbToLin(c: Float): Float =
            if (c <= 0.04045f) c / 12.92f else ((c + 0.055f) / 1.055f).toDouble().pow(2.4).toFloat()
        var sum = 0.0
        var count = 0
        for (dy in -4..4 step 2) {
            val py = (cy + dy).coerceIn(0, h - 1)
            for (dx in -4..4 step 2) {
                val px = (cx + dx).coerceIn(0, w - 1)
                val pixel = bitmap.getPixel(px, py)
                val r = srgbToLin(Color.red(pixel) / 255f)
                val g = srgbToLin(Color.green(pixel) / 255f)
                val b = srgbToLin(Color.blue(pixel) / 255f)
                sum += 0.2126 * r + 0.7152 * g + 0.0722 * b
                count++
            }
        }
        val avgLin = (sum / count.coerceAtLeast(1)).coerceAtLeast(1e-5)
        return (ln(avgLin / 0.18) / ln(2.0)).toFloat().coerceIn(-6f, 4f)
    }

    /** Applies 90-degree clockwise steps and optional horizontal mirror flip cleanly. */
    fun applyQuarterRotationAndFlip(
        source: Bitmap,
        quarterTurns: Int,
        isFlippedHorizontal: Boolean
    ): Bitmap {
        val turns = ((quarterTurns % 4) + 4) % 4
        if (turns == 0 && !isFlippedHorizontal) return source
        val m = android.graphics.Matrix()
        if (isFlippedHorizontal) m.postScale(-1f, 1f)
        if (turns != 0) m.postRotate(turns * 90f)
        return Bitmap.createBitmap(source, 0, 0, source.width, source.height, m, true)
    }

    /** Pre-crops and straightens source negative in exact WYSIWYG parity with PrintRoomScreen before GL silver-gelatin pass. */
    private fun transformNegativeForPrint(
        source: Bitmap,
        baseAspect: com.plata.darkroom.model.EaselAspectRatio,
        transform: com.plata.darkroom.model.PrintCropTransform,
        targetLongEdge: Int,
        sourceAlreadyOriented: Boolean = false
    ): Bitmap {
        val oriented = if (sourceAlreadyOriented) source else {
            applyQuarterRotationAndFlip(source, transform.normalizedQuarterTurns, transform.isFlippedHorizontal)
        }
        if (!transform.hasFineTransform) return oriented

        val ratio = transform.resolvedRatio(baseAspect)
        val outW = (if (ratio >= 1f) targetLongEdge else (targetLongEdge * ratio).roundToInt()).coerceAtLeast(64)
        val outH = (if (ratio >= 1f) (targetLongEdge / ratio).roundToInt() else targetLongEdge).coerceAtLeast(64)
        val dst = Bitmap.createBitmap(outW, outH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(dst)
        val srcAspect = oriented.width.toFloat() / oriented.height.coerceAtLeast(1).toFloat()
        val drawW: Float
        val drawH: Float
        if (srcAspect > ratio) {
            drawH = outH.toFloat()
            drawW = outH * srcAspect
        } else {
            drawW = outW.toFloat()
            drawH = outW / srcAspect.coerceAtLeast(0.01f)
        }
        val effScale = transform.effectiveScale(ratio)
        val (clampedPanX, clampedPanY) = transform.clampedPan(srcAspect, ratio)
        canvas.save()
        canvas.translate(outW * 0.5f + clampedPanX * outW, outH * 0.5f + clampedPanY * outH)
        canvas.rotate(transform.straightenDegrees)
        canvas.scale(effScale, effScale)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        val rect = android.graphics.RectF(-drawW * 0.5f, -drawH * 0.5f, drawW * 0.5f, drawH * 0.5f)
        canvas.drawBitmap(oriented, null, rect, paint)
        canvas.restore()
        if (oriented !== source) oriented.recycle()
        return dst
    }

    /**
     * Tier-aware full-resolution export ceiling:
     * - FLAGSHIP (>9GB RAM): full 4624px (16MP native)
     * - BALANCED (6.5-9GB RAM): 4096px (full 12.6MP native, zero downscaling on 4000x3000 / 4096x3072)
     * - CLASSIC (<=6.5GB RAM): 3200px (7.7MP safe ceiling, +78% pixels over legacy 2400px without OOM)
     */
    fun resolveTierMaxLongEdge(
        tier: com.plata.darkroom.model.AndroidPerformanceTier,
        exportPreset: PrintExportPreset
    ): Int {
        if (exportPreset != PrintExportPreset.ARCHIVE_FULL) return exportPreset.longEdge
        return when (tier) {
            com.plata.darkroom.model.AndroidPerformanceTier.FLAGSHIP -> exportPreset.longEdge
            com.plata.darkroom.model.AndroidPerformanceTier.BALANCED -> minOf(exportPreset.longEdge, 4096)
            com.plata.darkroom.model.AndroidPerformanceTier.CLASSIC -> minOf(exportPreset.longEdge, 3200)
        }
    }

    /** Renders a fast <=640px developed monochrome preview (without mount/overlays) for standalone Recipe Cards. */
    internal fun renderDevelopedPreviewBitmap(
        context: Context,
        sourceBitmap: Bitmap,
        params: DarkroomParams,
        maxLongEdge: Int = 640
    ): Bitmap? {
        if (sourceBitmap.isRecycled) return null
        val srcW = sourceBitmap.width.coerceAtLeast(1)
        val srcH = sourceBitmap.height.coerceAtLeast(1)
        val scale = (maxLongEdge.toFloat() / maxOf(srcW, srcH).toFloat()).coerceAtMost(1f)
        val renderW = snap16((srcW * scale).roundToInt().coerceAtLeast(64))
        val renderH = snap16((srcH * scale).roundToInt().coerceAtLeast(64))
        val previewParams = params.copy(
            showOriginal = false,
            showHighlightZebra = false,
            showZoneMap = false,
            showDodgeBurnMask = false,
            dodgeBurnPrimitives = emptyList(),
            matStyle = PrintMatStyle.FULL_BLEED,
            paperBorder = false,
            straightenDegrees = 0f,
            exportGrainScaleBoost = 1.0f
        )
        return runCatching {
            renderOffscreenGLES30(context, sourceBitmap, previewParams, renderW, renderH)
        }.getOrNull()
    }

    internal fun renderAndExportPrint(
        context: Context,
        sourceBitmap: Bitmap,
        params: DarkroomParams,
        exportPreset: PrintExportPreset = PrintExportPreset.ARCHIVE_FULL,
        maxLongEdge: Int = exportPreset.longEdge,
        plaque: ExhibitionPlaqueSpec? = null,
        cropTransform: com.plata.darkroom.model.PrintCropTransform = com.plata.darkroom.model.PrintCropTransform(),
        saveToGallery: Boolean = true,
        allowShareOnGalleryFailure: Boolean = false,
        orientedSource: OrientedPrintSource<Bitmap>? = null,
        onFallbackDownscale: ((Int) -> Unit)? = null
    ): PrintExportResult {
        val targetAspect = cropTransform.resolvedRatio(params.aspectRatio)
        val oriented = orientedSource?.matching(sourceBitmap, sourceBitmap.generationId, cropTransform)
            ?.takeUnless { it.isRecycled }
        val exportSource = oriented ?: sourceBitmap
        val tierCap = resolveTierMaxLongEdge(
            com.plata.darkroom.model.AndroidPerformanceTier.detect(context),
            exportPreset
        )
        val primaryLongEdge = minOf(maxLongEdge, tierCap)
        val candidateLongEdges = buildList {
            add(primaryLongEdge)
            if (primaryLongEdge > 4096) add(4096)
            if (primaryLongEdge > 2880) add(2880)
            if (primaryLongEdge > 2048) add(2048)
        }.distinct()

        val matStyle = params.effectiveMatStyle
        var lastError: Throwable? = null
        var finalBitmap: Bitmap? = null
        var usedParams: DarkroomParams? = null

        for ((attemptIdx, attemptLongEdge) in candidateLongEdges.withIndex()) {
            try {
                if (attemptIdx > 0) {
                    releasePrintResources()
                    onFallbackDownscale?.invoke(attemptLongEdge)
                }
                val prepared = transformNegativeForPrint(
                    exportSource,
                    params.aspectRatio,
                    cropTransform,
                    attemptLongEdge,
                    sourceAlreadyOriented = oriented != null
                )
                val (rawW, rawH) = if (targetAspect >= 1f) {
                    val w = attemptLongEdge.coerceAtMost(maxOf(prepared.width, 1600))
                    val h = (w / targetAspect).roundToInt().coerceAtLeast(320)
                    w to h
                } else {
                    val h = attemptLongEdge.coerceAtMost(maxOf(prepared.height, 1600))
                    val w = (h * targetAspect).roundToInt().coerceAtLeast(320)
                    w to h
                }
                val renderW = snap16(rawW)
                val renderH = snap16(rawH)

                val renderParams = params.copy(
                    showOriginal = false,
                    showHighlightZebra = false,
                    showZoneMap = false,
                    showDodgeBurnMask = false,
                    zoom = if (cropTransform.hasFineTransform) 1.0f else params.zoom,
                    panX = if (cropTransform.hasFineTransform) 0f else params.panX,
                    panY = if (cropTransform.hasFineTransform) 0f else params.panY,
                    straightenDegrees = 0f,
                    exportGrainScaleBoost = exportPreset.grainScaleBoost
                )
                val rendered = try {
                    renderOffscreenGLES30(context, prepared, renderParams, renderW, renderH)
                } finally {
                    if (prepared !== exportSource) prepared.recycle()
                }
                val mounted = try {
                    if (matStyle != PrintMatStyle.FULL_BLEED) {
                        applyExhibitionMount(rendered, targetAspect, params.paperTone, matStyle, plaque).also {
                            if (it !== rendered) rendered.recycle()
                        }
                    } else {
                        rendered
                    }
                } catch (mountErr: Throwable) {
                    if (!rendered.isRecycled) rendered.recycle()
                    throw mountErr
                }
                finalBitmap = mounted
                usedParams = renderParams
                break
            } catch (oomOrGlErr: Throwable) {
                lastError = oomOrGlErr
                if (attemptIdx == candidateLongEdges.lastIndex) throw oomOrGlErr
            }
        }

        val bitmapToExport = finalBitmap ?: throw (lastError ?: IllegalStateException("Offscreen export failed"))
        val finalRenderParams = usedParams ?: params
        return try {
            val name = params.baseRecipeName.replace(' ', '_').replace('/', '_')
            exportJpeg(context, bitmapToExport, "Ag47_$name", exportPreset.jpegQuality,
                saveToGallery, allowShareOnGalleryFailure) { writeDarkroomExif(it, finalRenderParams, exportPreset) }
        } finally {
            bitmapToExport.recycle()
        }
    }

    private val printWorker = lazy { PrintSessionWorker<PrintSession>() }

    fun releasePrintResources() {
        if (printWorker.isInitialized()) printWorker.value.trim()
    }

    private fun renderOffscreenGLES30(
        context: Context,
        source: Bitmap,
        params: DarkroomParams,
        outWidth: Int,
        outHeight: Int
    ): Bitmap {
        val app = context.applicationContext
        return printWorker.value.render(outWidth, outHeight, { openSession(app, outWidth, outHeight) }) {
            it.draw(source, params)
        }
    }

    private fun openSession(context: Context, outWidth: Int, outHeight: Int): PrintSession {
        val session = PrintSession(outWidth, outHeight)
        try {
            session.open(context)
            return session
        } catch (failure: Throwable) {
            session.close()
            throw failure
        }
    }

    private class PrintSession(private val outWidth: Int, private val outHeight: Int) : java.io.Closeable {
        private val pipeline = PlataGLPipeline(supportOes = false)
        private val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        private var initialized = false
        private var eglContext = EGL14.EGL_NO_CONTEXT
        private var eglSurface = EGL14.EGL_NO_SURFACE
        private val pixelBuffer by lazy {
            ByteBuffer.allocateDirect(outWidth * outHeight * 4).order(ByteOrder.nativeOrder())
        }

        private fun eglFailure(operation: String): Nothing =
            error("$operation failed (EGL 0x${EGL14.eglGetError().toString(16)})")

        fun open(context: Context) {
            if (display == null || display == EGL14.EGL_NO_DISPLAY) eglFailure("eglGetDisplay")
            val version = IntArray(2)
            initialized = EGL14.eglInitialize(display, version, 0, version, 1)
            if (!initialized) eglFailure("eglInitialize")

            fun chooseConfig(renderable: Int): EGLConfig? {
                val configs = arrayOfNulls<EGLConfig>(1)
                val count = IntArray(1)
                val attribs = intArrayOf(
                    EGL14.EGL_RENDERABLE_TYPE, renderable,
                    EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
                    EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8,
                    EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
                    EGL14.EGL_NONE
                )
                return if (EGL14.eglChooseConfig(display, attribs, 0, configs, 0, 1, count, 0) &&
                    count[0] > 0) configs[0] else null
            }

            // Preserve legacy config discovery. The context itself must always support ES3.
            val config = chooseConfig(android.opengl.EGLExt.EGL_OPENGL_ES3_BIT_KHR)
                ?: chooseConfig(EGL14.EGL_OPENGL_ES2_BIT)
                ?: eglFailure("eglChooseConfig")
            val attrs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 3, EGL14.EGL_NONE)
            eglContext = EGL14.eglCreateContext(display, config, EGL14.EGL_NO_CONTEXT, attrs, 0)
                ?: EGL14.EGL_NO_CONTEXT
            if (eglContext == EGL14.EGL_NO_CONTEXT) eglFailure("eglCreateContext")
            val dims = intArrayOf(EGL14.EGL_WIDTH, outWidth, EGL14.EGL_HEIGHT, outHeight, EGL14.EGL_NONE)
            eglSurface = EGL14.eglCreatePbufferSurface(display, config, dims, 0) ?: EGL14.EGL_NO_SURFACE
            if (eglSurface == EGL14.EGL_NO_SURFACE) eglFailure("eglCreatePbufferSurface")
            bind()
            pipeline.initPrograms(context)
        }

        private fun bind() {
            if (!EGL14.eglMakeCurrent(display, eglSurface, eglSurface, eglContext)) eglFailure("eglMakeCurrent")
        }

        override fun close() {
            try {
                if (eglContext != EGL14.EGL_NO_CONTEXT && EGL14.eglGetCurrentContext() == eglContext) {
                    pipeline.release()
                }
            } finally {
                if (initialized) {
                    EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
                    if (eglSurface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, eglSurface)
                    if (eglContext != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, eglContext)
                    // Never call EGL14.eglTerminate() on the process-shared EGL_DEFAULT_DISPLAY:
                    // destroying the shared display tears down live GLSurfaceView contexts on rotation!
                }
                EGL14.eglReleaseThread()
            }
        }

        fun draw(source: Bitmap, params: DarkroomParams): Bitmap {
            bind()
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
            val texIds = IntArray(1)
            try {
                GLES30.glGenTextures(1, texIds, 0)
                val texId = texIds[0]
                if (texId == 0) error("GLES30.glGenTextures failed")
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texId)
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR)
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_CLAMP_TO_EDGE)
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)
                GLUtils.texImage2D(GLES30.GL_TEXTURE_2D, 0, source, 0)

                val texMatrix = FloatArray(16)
                Matrix.setIdentityM(texMatrix, 0)
                val srcAspect = source.width.toFloat() / source.height.coerceAtLeast(1).toFloat()
                val dstAspect = outWidth.toFloat() / outHeight.coerceAtLeast(1).toFloat()
                var scaleX = 1f
                var scaleY = 1f
                if (srcAspect > dstAspect) {
                    scaleX = dstAspect / srcAspect
                } else {
                    scaleY = srcAspect / dstAspect
                }
                val safeZoom = params.zoom.coerceAtLeast(1f)
                Matrix.translateM(texMatrix, 0, 0.5f - params.panX, 0.5f - params.panY, 0f)
                Matrix.scaleM(texMatrix, 0, scaleX / safeZoom, scaleY / safeZoom, 1f)
                Matrix.translateM(texMatrix, 0, -0.5f, -0.5f, 0f)

                // Direct UVs so glReadPixels produces upright Bitmap directly
                val quad = ByteBuffer.allocateDirect(16 * 4)
                    .order(ByteOrder.nativeOrder())
                    .asFloatBuffer()
                    .apply {
                        put(
                            floatArrayOf(
                                -1f, -1f, 0f, 0f,
                                 1f, -1f, 1f, 0f,
                                -1f,  1f, 0f, 1f,
                                 1f,  1f, 1f, 1f
                            )
                        )
                        position(0)
                    }

                val renderedOk = pipeline.render(
                    sourceTextureId = texId,
                    isExternalOes = false,
                    texMatrix = texMatrix,
                    quadBuffer = quad,
                    srcWidth = source.width,
                    srcHeight = source.height,
                    targetWidth = outWidth,
                    targetHeight = outHeight,
                    params = params,
                    effectiveGrainSeed = params.grainSeed,
                    targetFbo = 0
                )
                if (!renderedOk) {
                    error("Offscreen GLES30 pipeline render failed (shader or FBO allocation error)")
                }

                // Client-memory readback already waits for the draw.
                pixelBuffer.clear()
                GLES30.glReadPixels(0, 0, outWidth, outHeight, GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, pixelBuffer)
                val glErr = GLES30.glGetError()
                if (glErr != GLES30.GL_NO_ERROR) {
                    error("GLES30.glReadPixels failed (glErr=0x${Integer.toHexString(glErr)})")
                }
                pixelBuffer.rewind()

                // Explicitly tag with sRGB ColorSpace (API 26+) so JPEG export embeds standard sRGB ICC cleanly
                val outBitmap = Bitmap.createBitmap(
                    outWidth,
                    outHeight,
                    Bitmap.Config.ARGB_8888,
                    true,
                    ColorSpace.get(ColorSpace.Named.SRGB)
                )
                outBitmap.copyPixelsFromBuffer(pixelBuffer)
                return outBitmap
            } finally {
                if (texIds[0] != 0) GLES30.glDeleteTextures(1, texIds, 0)
            }
        }
    }

    private fun applyExhibitionMount(
        image: Bitmap,
        ratio: Float,
        tone: PaperTone,
        matStyle: PrintMatStyle,
        plaque: ExhibitionPlaqueSpec? = null
    ): Bitmap {
        val shortEdge = minOf(image.width, image.height).toFloat()
        if (matStyle == PrintMatStyle.FILM_STRIP) {
            return apply35mmFilmStripMount(image, shortEdge, ratio, plaque?.stockCode ?: "STREET 400")
        }

        val hasPlaque = (plaque?.hasAnyContent == true) && matStyle.supportsExhibitionPlaque
        val hasNote = plaque?.trimmedNote?.isNotEmpty() == true
        val isSquareish = kotlin.math.abs(ratio - 1f) < 0.08f

        val isPortraitInstant = (matStyle == PrintMatStyle.INSTANT_PLATE) && (ratio < 0.96f)
        val leftPad: Int
        val rightPad: Int
        val topPad: Int
        val bottomPad: Int
        when (matStyle) {
            PrintMatStyle.INSTANT_PLATE -> {
                // Orientation-aware Instant Plate ("半张白底"):
                // Portrait photo (ratio < 0.96) -> generous ~42% white signature panel on RIGHT;
                // Landscape / square photo (ratio >= 0.96) -> generous ~42% white signature panel on BOTTOM.
                val thin = snap16((shortEdge * 0.055f).roundToInt().coerceAtLeast(24))
                if (isPortraitInstant) {
                    leftPad = thin
                    topPad = thin
                    bottomPad = thin
                    rightPad = snap16((image.width * 0.78f).roundToInt().coerceAtLeast(thin * 6))
                } else {
                    leftPad = thin
                    rightPad = thin
                    topPad = thin
                    val panelMult = if (ratio < 1.06f) 0.68f else 0.78f
                    bottomPad = snap16((image.height * panelMult).roundToInt().coerceAtLeast(thin * 6))
                }
            }
            PrintMatStyle.DOUBLE_RULE -> {
                val side = snap16((shortEdge * 0.185f).roundToInt().coerceAtLeast(72))
                leftPad = side
                rightPad = side
                topPad = side
                val baseB = snap16((topPad * 1.34f).roundToInt().coerceAtLeast(side + 16))
                val plaqueMin = snap16((shortEdge * if (hasNote) 0.27f else 0.235f).roundToInt().coerceAtLeast(baseB))
                bottomPad = if (hasPlaque) maxOf(baseB, plaqueMin) else baseB
            }
            PrintMatStyle.OBSIDIAN_MAT -> {
                val side = snap16((shortEdge * if (isSquareish) 0.15f else 0.135f).roundToInt().coerceAtLeast(48))
                leftPad = side
                rightPad = side
                topPad = side
                val baseB = snap16((topPad * 1.36f).roundToInt().coerceAtLeast(side + 16))
                val plaqueMin = snap16((shortEdge * if (hasNote) 0.245f else 0.205f).roundToInt().coerceAtLeast(baseB))
                bottomPad = if (hasPlaque) maxOf(baseB, plaqueMin) else baseB
            }
            else -> {
                val sideFrac = if (isSquareish) 0.15f else 0.13f
                val bottomWeight = if (ratio >= 1.45f || isSquareish) 1.38f else 1.35f
                val side = snap16((shortEdge * sideFrac).roundToInt().coerceAtLeast(48))
                leftPad = side
                rightPad = side
                topPad = side
                val baseB = snap16((topPad * bottomWeight).roundToInt().coerceAtLeast(side + 16))
                val plaqueMin = snap16((shortEdge * if (hasNote) 0.245f else 0.205f).roundToInt().coerceAtLeast(baseB))
                bottomPad = if (hasPlaque) maxOf(baseB, plaqueMin) else baseB
            }
        }

        val totalW = snap16(image.width + leftPad + rightPad)
        val totalH = snap16(image.height + topPad + bottomPad)
        val offsetX = if (isPortraitInstant) leftPad else (totalW - image.width) / 2
        val offsetY = topPad

        val bordered = Bitmap.createBitmap(
            totalW,
            totalH,
            Bitmap.Config.ARGB_8888,
            true,
            ColorSpace.get(ColorSpace.Named.SRGB)
        )
        val canvas = Canvas(bordered)

        val paperColor = when (matStyle) {
            PrintMatStyle.OBSIDIAN_MAT -> Color.rgb(18, 18, 20)
            PrintMatStyle.DOUBLE_RULE -> Color.rgb(245, 242, 235)
            PrintMatStyle.INSTANT_PLATE -> Color.rgb(244, 243, 239)
            else -> when (tone) {
                PaperTone.SILVER -> Color.rgb(242, 242, 244)
                PaperTone.SELENIUM -> Color.rgb(242, 240, 239)
                PaperTone.WARM -> Color.rgb(245, 241, 236)
            }
        }
        canvas.drawColor(paperColor)

        val grainPaint = Paint().apply { style = Paint.Style.FILL }
        var seed = 0x51A7A140L
        val grainAlpha = if (matStyle == PrintMatStyle.OBSIDIAN_MAT) 6 else 4
        for (i in 0 until 2400) {
            seed = seed * 6364136223846793005L + 1442695040888963407L
            val rx = ((seed ushr 33) % totalW.toLong()).toFloat()
            seed = seed * 6364136223846793005L + 1442695040888963407L
            val ry = ((seed ushr 33) % totalH.toLong()).toFloat()
            grainPaint.color = if ((seed and 1L) == 0L) Color.argb(grainAlpha, 0, 0, 0) else Color.argb(grainAlpha, 255, 255, 255)
            canvas.drawRect(rx, ry, rx + 2f, ry + 1.5f, grainPaint)
        }

        when (matStyle) {
            PrintMatStyle.FILED_CARRIER -> {
                val carrierW = (shortEdge * 0.024f).coerceAtLeast(12f)
                val left = offsetX - carrierW
                val top = offsetY - carrierW
                val right = offsetX + image.width + carrierW
                val bottom = offsetY + image.height + carrierW
                val dmaxColor = when (tone) {
                    PaperTone.SILVER -> Color.rgb(12, 12, 13)
                    PaperTone.SELENIUM -> Color.rgb(13, 11, 15)
                    PaperTone.WARM -> Color.rgb(16, 13, 10)
                }
                val amp = (shortEdge * 0.0022f).coerceAtLeast(1.4f)
                fun jitter(idx: Int, salt: Int): Float =
                    (sin(idx * 1.73 + salt * 4.19) * 0.6 + cos(idx * 3.11 + salt.toDouble()) * 0.4).toFloat() * amp
                val steps = 56
                val path = Path().apply {
                    moveTo(left, top)
                    for (i in 1..steps) {
                        val t = i.toFloat() / steps
                        lineTo(left + (right - left) * t, top + jitter(i, 1))
                    }
                    for (i in 1..steps) {
                        val t = i.toFloat() / steps
                        lineTo(right + jitter(i, 2), top + (bottom - top) * t)
                    }
                    for (i in 1..steps) {
                        val t = i.toFloat() / steps
                        lineTo(right - (right - left) * t, bottom + jitter(i, 3))
                    }
                    for (i in 1..steps) {
                        val t = i.toFloat() / steps
                        lineTo(left + jitter(i, 4), bottom - (bottom - top) * t)
                    }
                    close()
                }
                canvas.drawPath(path, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = dmaxColor; style = Paint.Style.FILL })
            }
            PrintMatStyle.OBSIDIAN_MAT -> {
                val gap = (shortEdge * 0.004f).coerceAtLeast(4f)
                val outerP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(62, 220, 220, 224)
                    style = Paint.Style.STROKE
                    strokeWidth = (shortEdge * 0.0011f).coerceAtLeast(1.2f)
                }
                canvas.drawRect(offsetX - gap, offsetY - gap, offsetX + image.width + gap, offsetY + image.height + gap, outerP)
                val innerP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(95, 236, 236, 240)
                    style = Paint.Style.STROKE
                    strokeWidth = (shortEdge * 0.0008f).coerceAtLeast(1f)
                }
                canvas.drawRect(offsetX - 0.6f, offsetY - 0.6f, offsetX + image.width + 0.6f, offsetY + image.height + 0.6f, innerP)
            }
            PrintMatStyle.DOUBLE_RULE -> {
                val ruleGap = (shortEdge * 0.016f).coerceAtLeast(12f)
                val p1 = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(88, 40, 38, 36)
                    style = Paint.Style.STROKE
                    strokeWidth = (shortEdge * 0.0012f).coerceAtLeast(1.4f)
                }
                canvas.drawRect(offsetX - ruleGap, offsetY - ruleGap, offsetX + image.width + ruleGap, offsetY + image.height + ruleGap, p1)
                val midGap = ruleGap * 0.45f
                val p2 = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(42, 40, 38, 36)
                    style = Paint.Style.STROKE
                    strokeWidth = (shortEdge * 0.0007f).coerceAtLeast(0.9f)
                }
                canvas.drawRect(offsetX - midGap, offsetY - midGap, offsetX + image.width + midGap, offsetY + image.height + midGap, p2)
                val p3 = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(122, 28, 28, 30)
                    style = Paint.Style.STROKE
                    strokeWidth = 1.5f
                }
                canvas.drawRect(offsetX - 0.75f, offsetY - 0.75f, offsetX + image.width + 0.75f, offsetY + image.height + 0.75f, p3)
            }
            PrintMatStyle.INSTANT_PLATE -> {
                // Iconic recessed glossy Polaroid film-pocket shadow bezel
                val pocketPad = (shortEdge * 0.0038f).coerceAtLeast(3.5f)
                val fillP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(56, 0, 0, 0)
                    style = Paint.Style.FILL
                }
                canvas.drawRect(offsetX - pocketPad, offsetY - pocketPad, offsetX + image.width + pocketPad, offsetY + image.height + pocketPad, fillP)
                val strokeP = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(76, 0, 0, 0)
                    style = Paint.Style.STROKE
                    strokeWidth = (shortEdge * 0.002f).coerceAtLeast(2f)
                }
                canvas.drawRect(offsetX - pocketPad, offsetY - pocketPad, offsetX + image.width + pocketPad, offsetY + image.height + pocketPad, strokeP)
            }
            else -> {
                val hairlinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = Color.argb(115, 28, 28, 30)
                    style = Paint.Style.STROKE
                    strokeWidth = 1.6f
                }
                canvas.drawRect(
                    offsetX.toFloat() - 0.8f,
                    offsetY.toFloat() - 0.8f,
                    (offsetX + image.width).toFloat() + 0.8f,
                    (offsetY + image.height).toFloat() + 0.8f,
                    hairlinePaint
                )
            }
        }

        canvas.drawBitmap(image, offsetX.toFloat(), offsetY.toFloat(), null)
        if (plaque != null && hasPlaque) {
            if (isPortraitInstant) {
                drawInstantRightPanelPlaque(
                    canvas = canvas,
                    photoRightX = (offsetX + image.width).toFloat(),
                    photoTopY = offsetY.toFloat(),
                    photoBottomY = (offsetY + image.height).toFloat(),
                    canvasW = totalW.toFloat(),
                    shortEdge = shortEdge,
                    tone = tone,
                    plaque = plaque
                )
            } else if (matStyle == PrintMatStyle.INSTANT_PLATE) {
                drawInstantBottomPanelPlaque(
                    canvas = canvas,
                    leftX = offsetX.toFloat(),
                    rightX = (offsetX + image.width).toFloat(),
                    photoBottomY = (offsetY + image.height).toFloat(),
                    bottomPad = bottomPad.toFloat(),
                    shortEdge = shortEdge,
                    tone = tone,
                    plaque = plaque
                )
            } else {
                drawContemporaryExhibitionPlaque(
                    canvas = canvas,
                    leftX = offsetX.toFloat(),
                    rightX = (offsetX + image.width).toFloat(),
                    photoBottomY = (offsetY + image.height).toFloat(),
                    bottomPad = bottomPad.toFloat(),
                    shortEdge = shortEdge,
                    tone = tone,
                    isDarkMount = matStyle.isDarkMount,
                    isInstantPlate = false,
                    plaque = plaque
                )
            }
        }
        return bordered
    }

    private fun apply35mmFilmStripMount(
        image: Bitmap,
        shortEdge: Float,
        ratio: Float,
        stockCode: String
    ): Bitmap {
        val horizontalSprockets = ratio > 1.22f
        val sprocketBand = snap16((shortEdge * 0.145f).roundToInt().coerceAtLeast(64))
        val endPad = snap16((shortEdge * 0.035f).roundToInt().coerceAtLeast(24))
        val totalW = snap16(if (horizontalSprockets) image.width + endPad * 2 else image.width + sprocketBand * 2)
        val totalH = snap16(if (horizontalSprockets) image.height + sprocketBand * 2 else image.height + endPad * 2)
        val offsetX = (totalW - image.width) / 2
        val offsetY = (totalH - image.height) / 2

        val strip = Bitmap.createBitmap(totalW, totalH, Bitmap.Config.ARGB_8888, true, ColorSpace.get(ColorSpace.Named.SRGB))
        val canvas = Canvas(strip)
        canvas.drawColor(Color.rgb(11, 11, 13))

        val holeFill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(36, 36, 39); style = Paint.Style.FILL }
        val holeRim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(38, 255, 255, 255)
            style = Paint.Style.STROKE
            strokeWidth = (shortEdge * 0.001f).coerceAtLeast(1f)
        }
        val fontSize = (shortEdge * 0.017f).roundToInt().toFloat().coerceAtLeast(12f)
        val amberPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(230, 214, 152, 62)
            textSize = fontSize
            typeface = android.graphics.Typeface.create(android.graphics.Typeface.MONOSPACE, android.graphics.Typeface.BOLD)
            letterSpacing = 0.12f
        }
        val rebateText = "Ag47 $stockCode  ·  14A ▸"

        if (horizontalSprockets) {
            val holeW = sprocketBand * 0.42f
            val holeH = sprocketBand * 0.50f
            val pitch = holeW * 1.95f
            val safeInset = maxOf(endPad.toFloat() * 0.72f, holeW * 0.55f)
            val usableW = (totalW - safeInset * 2f).coerceAtLeast(holeW)
            val count = maxOf(4, kotlin.math.floor(((usableW - holeW) / pitch).toDouble()).toInt() + 1)
            val spanW = (count - 1) * pitch + holeW
            val startX = (totalW - spanW) * 0.5f
            for (i in 0 until count) {
                val x = startX + i * pitch
                for (yc in listOf(sprocketBand * 0.42f, totalH - sprocketBand * 0.42f)) {
                    val r = android.graphics.RectF(x, yc - holeH * 0.5f, x + holeW, yc + holeH * 0.5f)
                    canvas.drawRoundRect(r, holeW * 0.22f, holeW * 0.22f, holeFill)
                    canvas.drawRoundRect(r, holeW * 0.22f, holeW * 0.22f, holeRim)
                }
            }
            canvas.drawText(rebateText, offsetX.toFloat(), offsetY - fontSize * 0.35f, amberPaint)
            canvas.drawText("13A        14        14A", offsetX.toFloat(), offsetY + image.height + fontSize * 1.15f, amberPaint)
        } else {
            val holeW = sprocketBand * 0.48f
            val holeH = sprocketBand * 0.36f
            val pitch = holeH * 1.95f
            val safeInset = maxOf(endPad.toFloat() * 0.72f, holeH * 0.55f)
            val usableH = (totalH - safeInset * 2f).coerceAtLeast(holeH)
            val count = maxOf(4, kotlin.math.floor(((usableH - holeH) / pitch).toDouble()).toInt() + 1)
            val spanH = (count - 1) * pitch + holeH
            val startY = (totalH - spanH) * 0.5f
            for (i in 0 until count) {
                val y = startY + i * pitch
                for (xc in listOf(sprocketBand * 0.42f, totalW - sprocketBand * 0.42f)) {
                    val r = android.graphics.RectF(xc - holeW * 0.5f, y, xc + holeW * 0.5f, y + holeH)
                    canvas.drawRoundRect(r, holeH * 0.24f, holeH * 0.24f, holeFill)
                    canvas.drawRoundRect(r, holeH * 0.24f, holeH * 0.24f, holeRim)
                }
            }
            val textW = amberPaint.measureText(rebateText)
            canvas.save()
            canvas.translate(offsetX - fontSize * 0.35f, totalH * 0.5f + textW * 0.5f)
            canvas.rotate(-90f)
            canvas.drawText(rebateText, 0f, 0f, amberPaint)
            canvas.restore()

            val rightRebateText = "13A        14        14A"
            val rightTextW = amberPaint.measureText(rightRebateText)
            canvas.save()
            canvas.translate(offsetX + image.width + fontSize * 1.15f, totalH * 0.5f - rightTextW * 0.5f)
            canvas.rotate(90f)
            canvas.drawText(rightRebateText, 0f, 0f, amberPaint)
            canvas.restore()
        }

        val gatePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(26, 255, 255, 255)
            style = Paint.Style.STROKE
            strokeWidth = 1.2f
        }
        canvas.drawRect(offsetX - 0.6f, offsetY - 0.6f, offsetX + image.width + 0.6f, offsetY + image.height + 0.6f, gatePaint)
        canvas.drawBitmap(image, offsetX.toFloat(), offsetY.toFloat(), null)
        return strip
    }

    /**
     * Editorial bottom white signature panel for Landscape/Square Instant Plate (横图/方图 -> 底下白),
     * matching Print Room preview 1:1 with a 2-line centered artist note above the bottom footer.
     */
    private fun drawInstantBottomPanelPlaque(
        canvas: Canvas,
        leftX: Float,
        rightX: Float,
        photoBottomY: Float,
        bottomPad: Float,
        shortEdge: Float,
        tone: PaperTone,
        plaque: ExhibitionPlaqueSpec
    ) {
        val inkPrimary = Color.argb(235, 28, 28, 31)
        val inkSecondary = Color.argb(224, 98, 98, 104)
        val crimsonDot = Color.rgb(200, 35, 44)

        val availableW = (rightX - leftX).coerceAtLeast(40f)
        val titleSize = maxOf(14f, (shortEdge * 0.018f).roundToInt().toFloat())
        val metaSize = maxOf(11.5f, (shortEdge * 0.0135f).roundToInt().toFloat())
        val noteSize = maxOf(16f, (shortEdge * 0.022f).roundToInt().toFloat())
        val brandSize = maxOf(25f, (shortEdge * 0.037f).roundToInt().toFloat())
        val showDate = plaque.showFilmInfo && plaque.dateStamp.isNotBlank()
        val note = plaque.trimmedNote
        val sh = maxOf(11f, (shortEdge * 0.014f).roundToInt().toFloat())
        val bottomMargin = maxOf(20f, shortEdge * 0.062f)

        var footerTextH = 0f
        if (plaque.showFilmInfo) footerTextH += titleSize * 1.18f
        if (showDate || plaque.showTonalSwatches) footerTextH += maxOf(metaSize, sh) * 1.25f
        val footerH = maxOf(footerTextH, if (plaque.showBrandStamp) brandSize else 0f)
        val footerTop = photoBottomY + maxOf(bottomPad * 0.24f, bottomPad - bottomMargin - footerH)

        if (note.isNotEmpty()) {
            val notePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkPrimary
                textSize = noteSize
                typeface = android.graphics.Typeface.create(android.graphics.Typeface.SERIF, android.graphics.Typeface.ITALIC)
            }
            val layout = StaticLayout.Builder
                .obtain("“$note”", 0, note.length + 2, notePaint, availableW.roundToInt().coerceAtLeast(40))
                .setAlignment(Layout.Alignment.ALIGN_NORMAL)
                .setMaxLines(2)
                .setEllipsize(TextUtils.TruncateAt.END)
                .setIncludePad(false)
                .build()
            val topBound = photoBottomY + maxOf(16f, shortEdge * 0.03f)
            val bottomBound = footerTop - maxOf(12f, shortEdge * 0.018f)
            val centeredTop = (topBound + bottomBound - layout.height) * 0.5f
            val drawTop = centeredTop.coerceAtLeast(topBound)
            canvas.save()
            canvas.translate(leftX, drawTop)
            layout.draw(canvas)
            canvas.restore()
        }

        var cursorY = footerTop + titleSize
        var lastBaselineY = footerTop + maxOf(24f, (shortEdge * 0.036f).roundToInt().toFloat())
        if (plaque.showFilmInfo) {
            val filterPart = if (plaque.filterCode == "OFF") "" else " · ${plaque.filterCode}"
            val headline = "${plaque.stockCode}$filterPart · ${plaque.toningCode}"
            val headPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkPrimary
                textSize = titleSize
                typeface = android.graphics.Typeface.create(android.graphics.Typeface.MONOSPACE, android.graphics.Typeface.BOLD)
                letterSpacing = 0.08f
            }
            canvas.drawText(headline, leftX, cursorY, headPaint)
            lastBaselineY = cursorY
            cursorY += titleSize * 1.18f
        }

        if (showDate || plaque.showTonalSwatches) {
            lastBaselineY = cursorY
            var xCursor = leftX
            val rowTop = cursorY - metaSize * 0.85f
            if (showDate) {
                val datePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = inkSecondary
                    textSize = metaSize
                    typeface = android.graphics.Typeface.MONOSPACE
                    letterSpacing = 0.05f
                }
                canvas.drawText(plaque.dateStamp, xCursor, cursorY, datePaint)
                xCursor += datePaint.measureText(plaque.dateStamp) + maxOf(12f, shortEdge * 0.016f)
            }
            if (plaque.showTonalSwatches) {
                val swatches = ExhibitionPlaqueSpec.swatchColors(tone, plaque.stockCode)
                val sw = maxOf(15f, (shortEdge * 0.020f).roundToInt().toFloat())
                val gap = maxOf(1.5f, (shortEdge * 0.0022f).roundToInt().toFloat())
                val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
                val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    color = Color.argb(42, 28, 28, 31)
                    strokeWidth = maxOf(0.8f, shortEdge * 0.0007f)
                }
                swatches.forEachIndexed { idx, c ->
                    val rx = xCursor + idx * (sw + gap)
                    fillPaint.color = c
                    canvas.drawRect(rx, rowTop, rx + sw, rowTop + sh, fillPaint)
                    canvas.drawRect(rx, rowTop, rx + sw, rowTop + sh, strokePaint)
                }
            }
        }

        if (plaque.showBrandStamp) {
            val brandText = "Ag47"
            val brandPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkPrimary
                textSize = brandSize
                typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.BOLD)
                letterSpacing = -0.028f
            }
            val textW = brandPaint.measureText(brandText)
            val textX = rightX - textW
            val baselineY = maxOf(footerTop + brandSize, lastBaselineY)
            canvas.drawText(brandText, textX, baselineY, brandPaint)

            val dotR = maxOf(4.8f, brandSize * 0.16f)
            val dotCx = textX - dotR - maxOf(6f, brandSize * 0.22f)
            val dotCy = baselineY - brandSize * 0.36f
            canvas.drawCircle(dotCx, dotCy, dotR, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = crimsonDot; style = Paint.Style.FILL })
        }
    }

    /** Contemporary gallery plaque: ZERO HI/SH/GR/GN darkroom recipe params; Film + 7-step swatches paired on left, crimson ● Ag47 on right. */
    private fun drawContemporaryExhibitionPlaque(
        canvas: Canvas,
        leftX: Float,
        rightX: Float,
        photoBottomY: Float,
        bottomPad: Float,
        shortEdge: Float,
        tone: PaperTone,
        isDarkMount: Boolean,
        isInstantPlate: Boolean = false,
        plaque: ExhibitionPlaqueSpec
    ) {
        val inkPrimary = if (isDarkMount) Color.argb(235, 232, 228, 221) else Color.argb(235, 28, 28, 31)
        val inkSecondary = if (isDarkMount) Color.argb(224, 158, 154, 147) else Color.argb(224, 98, 98, 104)
        val hairlineColor = if (isDarkMount) Color.argb(38, 255, 255, 255) else Color.argb(36, 28, 28, 31)
        val crimsonDot = Color.rgb(200, 35, 44)

        val titleSize = maxOf(14f, (shortEdge * 0.018f).roundToInt().toFloat())
        val metaSize = maxOf(11.5f, (shortEdge * 0.0135f).roundToInt().toFloat())
        val noteSize = maxOf(15f, (shortEdge * 0.020f).roundToInt().toFloat())
        val brandSize = maxOf(25f, (shortEdge * 0.037f).roundToInt().toFloat())
        val showDate = plaque.showFilmInfo && plaque.dateStamp.isNotBlank()
        val note = plaque.trimmedNote
        val sh = maxOf(11f, (shortEdge * 0.014f).roundToInt().toFloat())

        val plaqueTop = if (isInstantPlate) {
            // Anchor the instant plate footer flush near the bottom edge so the wide upper-middle
            // chin stays completely open for handwriting/notes (1:1 match with Print Room preview).
            val bottomMargin = maxOf(20f, shortEdge * 0.062f)
            var c = titleSize
            if (plaque.showFilmInfo) c += titleSize * 1.18f
            var lastB = maxOf(24f, (shortEdge * 0.036f).roundToInt().toFloat())
            if (showDate || plaque.showTonalSwatches) {
                lastB = c
                c += maxOf(metaSize, sh) * 1.45f
            }
            if (note.isNotEmpty()) lastB = c
            if (plaque.showBrandStamp) lastB = maxOf(brandSize, lastB)
            photoBottomY + maxOf(bottomPad * 0.24f, bottomPad - bottomMargin - lastB)
        } else {
            photoBottomY + bottomPad * 0.24f
        }
        if (!isInstantPlate) {
            val lineY = plaqueTop - maxOf(10f, shortEdge * 0.012f)
            val hairlinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = hairlineColor
                strokeWidth = maxOf(1f, shortEdge * 0.0009f)
            }
            canvas.drawLine(leftX, lineY, rightX, lineY, hairlinePaint)
        }

        var cursorY = plaqueTop + titleSize

        if (plaque.showFilmInfo) {
            val filterPart = if (plaque.filterCode == "OFF") "" else " · ${plaque.filterCode}"
            val headline = "${plaque.stockCode}$filterPart · ${plaque.toningCode}"
            val headPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkPrimary
                textSize = titleSize
                typeface = android.graphics.Typeface.create(android.graphics.Typeface.MONOSPACE, android.graphics.Typeface.BOLD)
                letterSpacing = 0.08f
            }
            canvas.drawText(headline, leftX, cursorY, headPaint)
            cursorY += titleSize * 1.18f
        }

        var lastBaselineY = plaqueTop + maxOf(24f, (shortEdge * 0.036f).roundToInt().toFloat())
        // Row 2 Left: Clean DateStamp + 7-Step Silver-Gelatin Tonal Swatches paired side-by-side
        if (showDate || plaque.showTonalSwatches) {
            lastBaselineY = cursorY
            var xCursor = leftX
            val rowTop = cursorY - metaSize * 0.85f
            if (showDate) {
                val datePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = inkSecondary
                    textSize = metaSize
                    typeface = android.graphics.Typeface.MONOSPACE
                    letterSpacing = 0.05f
                }
                canvas.drawText(plaque.dateStamp, xCursor, cursorY, datePaint)
                xCursor += datePaint.measureText(plaque.dateStamp) + maxOf(12f, shortEdge * 0.016f)
            }
            if (plaque.showTonalSwatches) {
                val swatches = ExhibitionPlaqueSpec.swatchColors(tone, plaque.stockCode)
                val sw = maxOf(15f, (shortEdge * 0.020f).roundToInt().toFloat())
                val gap = maxOf(1.5f, (shortEdge * 0.0022f).roundToInt().toFloat())
                val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
                val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    style = Paint.Style.STROKE
                    color = if (isDarkMount) Color.argb(56, 255, 255, 255) else Color.argb(42, 28, 28, 31)
                    strokeWidth = maxOf(0.8f, shortEdge * 0.0007f)
                }
                swatches.forEachIndexed { idx, c ->
                    val rx = xCursor + idx * (sw + gap)
                    fillPaint.color = c
                    canvas.drawRect(rx, rowTop, rx + sw, rowTop + sh, fillPaint)
                    canvas.drawRect(rx, rowTop, rx + sw, rowTop + sh, strokePaint)
                }
            }
            cursorY += maxOf(metaSize, sh) * 1.45f
        }

        if (note.isNotEmpty()) {
            val notePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkPrimary
                textSize = noteSize
                typeface = android.graphics.Typeface.create(android.graphics.Typeface.SERIF, android.graphics.Typeface.ITALIC)
            }
            val maxNoteW = ((rightX - leftX) * if (plaque.showBrandStamp) 0.72f else 0.98f).coerceAtLeast(40f)
            val ellipsized = TextUtils.ellipsize("“$note”", notePaint, maxNoteW, TextUtils.TruncateAt.END).toString()
            canvas.drawText(ellipsized, leftX, cursorY, notePaint)
            lastBaselineY = cursorY
        }

        // Right column: Tight Swiss-German geometric sans Ag47 Archival Signature flush-bottom-aligned with balance line!
        if (plaque.showBrandStamp) {
            val brandText = "Ag47"
            val brandPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkPrimary
                textSize = brandSize
                typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.BOLD)
                letterSpacing = -0.028f
            }
            val textW = brandPaint.measureText(brandText)
            val textX = rightX - textW
            val baselineY = maxOf(plaqueTop + brandSize, lastBaselineY)
            canvas.drawText(brandText, textX, baselineY, brandPaint)

            val dotR = maxOf(4.8f, brandSize * 0.16f)
            val dotCx = textX - dotR - maxOf(6f, brandSize * 0.22f)
            val dotCy = baselineY - brandSize * 0.36f
            canvas.drawCircle(dotCx, dotCy, dotR, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = crimsonDot; style = Paint.Style.FILL })
        }
    }

    /** Editorial right-side white signature panel for Portrait Instant Plate (竖图 -> 右边白). */
    private fun drawInstantRightPanelPlaque(
        canvas: Canvas,
        photoRightX: Float,
        photoTopY: Float,
        photoBottomY: Float,
        canvasW: Float,
        shortEdge: Float,
        tone: PaperTone,
        plaque: ExhibitionPlaqueSpec
    ) {
        val inkPrimary = Color.argb(235, 28, 28, 31)
        val inkSecondary = Color.argb(224, 98, 98, 104)
        val crimsonDot = Color.rgb(200, 35, 44)

        val panelW = (canvasW - photoRightX).coerceAtLeast(1f)
        val inset = maxOf(24f, (shortEdge * 0.072f).roundToInt().toFloat())
        val textX = photoRightX + inset
        val textMaxW = (panelW - inset * 2f).coerceAtLeast(40f)
        val rightX = canvasW - inset

        val titleSize = maxOf(14f, (shortEdge * 0.020f).roundToInt().toFloat())
        val metaSize = maxOf(11.5f, (shortEdge * 0.0155f).roundToInt().toFloat())
        val noteSize = maxOf(15f, (shortEdge * 0.022f).roundToInt().toFloat())

        var cursorY = photoTopY + maxOf(16f, (shortEdge * 0.045f).roundToInt().toFloat()) + titleSize
        if (plaque.showFilmInfo) {
            val headPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkPrimary
                textSize = titleSize
                typeface = android.graphics.Typeface.create(android.graphics.Typeface.MONOSPACE, android.graphics.Typeface.BOLD)
                letterSpacing = 0.08f
                textAlign = Paint.Align.RIGHT
            }
            canvas.drawText(plaque.stockCode, rightX, cursorY, headPaint)
            cursorY += titleSize * 1.35f

            val filterPart = if (plaque.filterCode == "OFF") "" else "${plaque.filterCode} · "
            val subPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkSecondary
                textSize = metaSize
                typeface = android.graphics.Typeface.MONOSPACE
                letterSpacing = 0.06f
                textAlign = Paint.Align.RIGHT
            }
            canvas.drawText("$filterPart${plaque.toningCode}", rightX, cursorY, subPaint)
            cursorY += metaSize * 1.35f

            if (plaque.dateStamp.isNotBlank()) {
                canvas.drawText(plaque.dateStamp, rightX, cursorY, subPaint)
                cursorY += metaSize * 1.45f
            }
        }

        if (plaque.showTonalSwatches) {
            val swatches = ExhibitionPlaqueSpec.swatchColors(tone, plaque.stockCode)
            val gap = maxOf(1.5f, (shortEdge * 0.0024f).roundToInt().toFloat())
            val maxTotalW = minOf(textMaxW, maxOf(120f, shortEdge * 0.175f))
            val sw = maxOf(10f, kotlin.math.floor(((maxTotalW - gap * 6f) / 7f).toDouble()).toFloat())
            val sh = maxOf(8f, (sw * 0.72f).roundToInt().toFloat())
            val totalSwW = sw * swatches.size + gap * (swatches.size - 1).coerceAtLeast(0)
            val swStartX = rightX - totalSwW
            val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
            val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                color = Color.argb(42, 28, 28, 31)
                strokeWidth = maxOf(0.8f, shortEdge * 0.0007f)
            }
            val topY = cursorY - metaSize * 0.6f
            swatches.forEachIndexed { idx, c ->
                val rx = swStartX + idx * (sw + gap)
                fillPaint.color = c
                canvas.drawRect(rx, topY, rx + sw, topY + sh, fillPaint)
                canvas.drawRect(rx, topY, rx + sw, topY + sh, strokePaint)
            }
            cursorY = topY + sh + maxOf(18f, shortEdge * 0.03f)
        }

        val brandSize = maxOf(25f, (shortEdge * 0.039f).roundToInt().toFloat())
        val brandBaselineY = photoBottomY - maxOf(10f, shortEdge * 0.014f)
        val note = plaque.trimmedNote
        if (note.isNotEmpty()) {
            val notePaint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkPrimary
                textSize = noteSize
                typeface = android.graphics.Typeface.create(android.graphics.Typeface.SERIF, android.graphics.Typeface.ITALIC)
            }
            val layout = StaticLayout.Builder
                .obtain("“$note”", 0, note.length + 2, notePaint, textMaxW.roundToInt().coerceAtLeast(40))
                .setAlignment(Layout.Alignment.ALIGN_OPPOSITE)
                .setMaxLines(3)
                .setEllipsize(TextUtils.TruncateAt.END)
                .setIncludePad(false)
                .build()
            val topBound = cursorY + shortEdge * 0.02f
            val bottomBound = if (plaque.showBrandStamp) {
                (brandBaselineY - brandSize - maxOf(14f, shortEdge * 0.02f))
            } else {
                (photoBottomY - maxOf(14f, shortEdge * 0.02f))
            }
            val centeredTop = (topBound + bottomBound - layout.height) * 0.5f
            val drawTop = centeredTop.coerceAtLeast(topBound)
            canvas.save()
            canvas.translate(textX, drawTop)
            layout.draw(canvas)
            canvas.restore()
        }

        if (plaque.showBrandStamp) {
            val brandText = "Ag47"
            val brandPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkPrimary
                textSize = brandSize
                typeface = android.graphics.Typeface.create(android.graphics.Typeface.SANS_SERIF, android.graphics.Typeface.BOLD)
                letterSpacing = -0.028f
            }
            val textW = brandPaint.measureText(brandText)
            val bx = rightX - textW
            canvas.drawText(brandText, bx, brandBaselineY, brandPaint)

            val dotR = maxOf(4.8f, brandSize * 0.16f)
            val dotCx = bx - dotR - maxOf(6f, brandSize * 0.22f)
            val dotCy = brandBaselineY - brandSize * 0.36f
            canvas.drawCircle(dotCx, dotCy, dotR, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = crimsonDot; style = Paint.Style.FILL })
        }
    }

    private fun writeDarkroomExif(file: File, params: DarkroomParams, preset: PrintExportPreset) {
        runCatching {
            val exif = ExifInterface(file.absolutePath)
            val recipeSummary = "Ag47 Film=${params.baseRecipeName}; Filter=${params.colorFilter.code}; " +
                "Tone=${params.paperTone.code}; Preset=${preset.labelZh}; " +
                "H=${"%.1f".format(Locale.US, params.highlights)}; " +
                "S=${"%.1f".format(Locale.US, params.shadows)}; G=${"%.1f".format(Locale.US, params.grade)}; " +
                "Grain=${"%.1f".format(Locale.US, params.grain)}"
            val escapedSummary = recipeSummary
                .replace("&", "&amp;")
                .replace("<", "&lt;")
                .replace(">", "&gt;")
            val xmpPacket = """<?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?>
<x:xmpmeta xmlns:x="adobe:ns:meta/">
 <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
  <rdf:Description rdf:about=""
    xmlns:dc="http://purl.org/dc/elements/1.1/"
    xmlns:Iptc4xmpExt="http://iptc.org/std/Iptc4xmpExt/2008-02-29/"
    Iptc4xmpExt:DigitalSourceType="http://cv.iptc.org/newscodes/digitalsourcetype/digitalCapture">
   <dc:description><rdf:Alt><rdf:li xml:lang="x-default">$escapedSummary</rdf:li></rdf:Alt></dc:description>
  </rdf:Description>
 </rdf:RDF>
</x:xmpmeta>
<?xpacket end="w"?>"""

            exif.setAttribute(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL.toString())
            exif.setAttribute(ExifInterface.TAG_SOFTWARE, "Ag47 Darkroom ${com.plata.darkroom.BuildConfig.VERSION_NAME}")
            exif.setAttribute(ExifInterface.TAG_IMAGE_DESCRIPTION, recipeSummary)
            exif.setAttribute(ExifInterface.TAG_USER_COMMENT, recipeSummary)
            exif.setAttribute(ExifInterface.TAG_XMP, xmpPacket)
            if (preset.stripGps) {
                exif.setAttribute(ExifInterface.TAG_GPS_LATITUDE, null)
                exif.setAttribute(ExifInterface.TAG_GPS_LATITUDE_REF, null)
                exif.setAttribute(ExifInterface.TAG_GPS_LONGITUDE, null)
                exif.setAttribute(ExifInterface.TAG_GPS_LONGITUDE_REF, null)
                exif.setAttribute(ExifInterface.TAG_GPS_ALTITUDE, null)
                exif.setAttribute(ExifInterface.TAG_GPS_ALTITUDE_REF, null)
                exif.setAttribute(ExifInterface.TAG_GPS_TIMESTAMP, null)
                exif.setAttribute(ExifInterface.TAG_GPS_DATESTAMP, null)
            }
            exif.saveAttributes()
        }
    }

    private fun saveToMediaStore(context: Context, sourceFile: File, fileName: String): Uri? =
        publishImage(context, fileName) { out -> sourceFile.inputStream().use { it.copyTo(out) == sourceFile.length() } }

    fun archiveCameraJpeg(context: Context, bytes: ByteArray): Boolean =
        publishImage(context, "Ag47_COLOR_${java.util.UUID.randomUUID()}.jpg") { out ->
            out.write(bytes)
            bytes.isNotEmpty()
        } != null

    fun saveStandaloneBitmapToGallery(
        context: Context,
        bitmap: Bitmap,
        fileNamePrefix: String = "Ag47_RECIPE",
        saveToGallery: Boolean = true,
        allowShareOnGalleryFailure: Boolean = false
    ): PrintExportResult {
        val prefix = fileNamePrefix.replace(Regex("[^A-Za-z0-9_-]"), "_").take(24)
        return exportJpeg(context, bitmap, prefix, 92, saveToGallery, allowShareOnGalleryFailure)
    }

    // Never hand out a path before its JPEG and optional EXIF have been finalized.
    private fun exportJpeg(
        context: Context, bitmap: Bitmap, prefix: String, quality: Int,
        saveToGallery: Boolean, allowShareOnGalleryFailure: Boolean,
        addMetadata: (File) -> Unit = {}
    ): PrintExportResult {
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val name = "${prefix}_${stamp}_${java.util.UUID.randomUUID()}.jpg"
        val dir = File(context.cacheDir, "prints").apply { mkdirs() }
        val file = File(dir, name)
        val tmp = File.createTempFile("print_", ".jpg", dir)
        var committed = false
        try {
            FileOutputStream(tmp).use {
                if (!bitmap.compress(Bitmap.CompressFormat.JPEG, quality, it)) {
                    throw java.io.IOException("JPEG encoding failed")
                }
                it.fd.sync()
            }
            addMetadata(tmp)
            if (tmp.length() <= 0L || !tmp.renameTo(file)) throw java.io.IOException("Cannot commit $name")
            committed = true
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
            val gallery = if (saveToGallery) saveToMediaStore(context, file, name) else null
            if (saveToGallery && gallery == null && !allowShareOnGalleryFailure) {
                throw java.io.IOException("Cannot publish $name")
            }
            return PrintExportResult(galleryUri = gallery, shareUri = uri, fileName = name,
                width = bitmap.width, height = bitmap.height)
        } catch (t: Throwable) {
            if (committed) file.delete()
            throw t
        } finally {
            tmp.delete()
        }
    }
}
