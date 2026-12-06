package com.plata.darkroom.gl

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorSpace
import android.graphics.Paint
import android.graphics.Path
import android.net.Uri
import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.GLES30
import android.opengl.GLUtils
import android.opengl.Matrix
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import androidx.exifinterface.media.ExifInterface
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
        fun swatchColors(tone: PaperTone): IntArray {
            val stops = floatArrayOf(0.06f, 0.19f, 0.34f, 0.50f, 0.67f, 0.82f, 0.93f)
            return IntArray(stops.size) { i ->
                val l = stops[i]
                val (r, g, b) = when (tone) {
                    PaperTone.SILVER -> Triple(l * 0.985f, l * 0.990f, (l * 1.005f).coerceAtMost(1f))
                    PaperTone.SELENIUM -> {
                        val p = (1f - l) * 0.022f
                        Triple((l + p * 0.55f).coerceAtMost(1f), (l - p * 0.45f).coerceAtLeast(0f), (l + p).coerceAtMost(1f))
                    }
                    PaperTone.WARM -> {
                        val w = (sin(l * Math.PI).toFloat() * 0.032f) + l * 0.015f
                        Triple((l + w).coerceAtMost(1f), (l + w * 0.42f).coerceAtMost(1f), (l - w * 0.65f).coerceAtLeast(0f))
                    }
                }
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

    fun renderAndExportPrint(
        context: Context,
        sourceBitmap: Bitmap,
        params: DarkroomParams,
        exportPreset: PrintExportPreset = PrintExportPreset.ARCHIVE_FULL,
        maxLongEdge: Int = exportPreset.longEdge,
        plaque: ExhibitionPlaqueSpec? = null
    ): PrintExportResult {
        val targetAspect = params.aspectRatio.ratio
        val (rawW, rawH) = if (targetAspect >= 1f) {
            val w = maxLongEdge.coerceAtMost(maxOf(sourceBitmap.width, 1600))
            val h = (w / targetAspect).roundToInt().coerceAtLeast(320)
            w to h
        } else {
            val h = maxLongEdge.coerceAtMost(maxOf(sourceBitmap.height, 1600))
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
            exportGrainScaleBoost = exportPreset.grainScaleBoost
        )
        val rendered = renderOffscreenGLES30(context, sourceBitmap, renderParams, renderW, renderH)
        val matStyle = params.effectiveMatStyle
        val finalBitmap = if (matStyle != PrintMatStyle.FULL_BLEED) {
            applyExhibitionMount(rendered, params.aspectRatio, params.paperTone, matStyle, plaque).also {
                if (it !== rendered) rendered.recycle()
            }
        } else {
            rendered
        }

        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val fileName = "AG47_${params.baseRecipeName.replace(" ", "_")}_$stamp.jpg"

        val printsDir = File(context.cacheDir, "prints").apply { if (!exists()) mkdirs() }
        val shareFile = File(printsDir, fileName)
        FileOutputStream(shareFile).use { fos ->
            finalBitmap.compress(Bitmap.CompressFormat.JPEG, exportPreset.jpegQuality, fos)
        }
        writeDarkroomExif(shareFile, renderParams, exportPreset)

        val galleryUri = saveToMediaStore(context, shareFile, fileName)
        val shareUri = FileProvider.getUriForFile(
            context,
            "${context.packageName}.fileprovider",
            shareFile
        )

        val outW = finalBitmap.width
        val outH = finalBitmap.height
        finalBitmap.recycle()

        return PrintExportResult(
            galleryUri = galleryUri,
            shareUri = shareUri,
            fileName = fileName,
            width = outW,
            height = outH
        )
    }

    private fun renderOffscreenGLES30(
        context: Context,
        source: Bitmap,
        params: DarkroomParams,
        outWidth: Int,
        outHeight: Int
    ): Bitmap {
        val display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
        val version = IntArray(2)
        EGL14.eglInitialize(display, version, 0, version, 1)

        val configAttribs = intArrayOf(
            EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
            EGL14.EGL_SURFACE_TYPE, EGL14.EGL_PBUFFER_BIT,
            EGL14.EGL_RED_SIZE, 8,
            EGL14.EGL_GREEN_SIZE, 8,
            EGL14.EGL_BLUE_SIZE, 8,
            EGL14.EGL_ALPHA_SIZE, 8,
            EGL14.EGL_NONE
        )
        val configs = arrayOfNulls<EGLConfig>(1)
        val numConfigs = IntArray(1)
        EGL14.eglChooseConfig(display, configAttribs, 0, configs, 0, 1, numConfigs, 0)
        val eglConfig = configs[0] ?: error("Unable to find matching EGLConfig")

        val ctxAttribs = intArrayOf(
            EGL14.EGL_CONTEXT_CLIENT_VERSION, 3,
            EGL14.EGL_NONE
        )
        val eglContext = EGL14.eglCreateContext(display, eglConfig, EGL14.EGL_NO_CONTEXT, ctxAttribs, 0)
        val surfaceAttribs = intArrayOf(
            EGL14.EGL_WIDTH, outWidth,
            EGL14.EGL_HEIGHT, outHeight,
            EGL14.EGL_NONE
        )
        val eglSurface = EGL14.eglCreatePbufferSurface(display, eglConfig, surfaceAttribs, 0)
        EGL14.eglMakeCurrent(display, eglSurface, eglSurface, eglContext)

        val pipeline = PlataGLPipeline(supportOes = false)
        try {
            pipeline.initPrograms(context)

            val texIds = IntArray(1)
            GLES30.glGenTextures(1, texIds, 0)
            val texId = texIds[0]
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

            pipeline.render(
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
            GLES30.glFinish()

            val pixelBuffer = ByteBuffer.allocateDirect(outWidth * outHeight * 4)
                .order(ByteOrder.nativeOrder())
            GLES30.glReadPixels(0, 0, outWidth, outHeight, GLES30.GL_RGBA, GLES30.GL_UNSIGNED_BYTE, pixelBuffer)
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

            GLES30.glDeleteTextures(1, texIds, 0)
            return outBitmap
        } finally {
            pipeline.release()
            EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
            EGL14.eglDestroySurface(display, eglSurface)
            EGL14.eglDestroyContext(display, eglContext)
            EGL14.eglTerminate(display)
        }
    }

    private fun applyExhibitionMount(
        image: Bitmap,
        aspect: EaselAspectRatio,
        tone: PaperTone,
        matStyle: PrintMatStyle,
        plaque: ExhibitionPlaqueSpec? = null
    ): Bitmap {
        val shortEdge = minOf(image.width, image.height).toFloat()
        val hasPlaque = plaque?.hasAnyContent == true
        val hasNote = plaque?.trimmedNote?.isNotEmpty() == true
        val sideFrac = if (aspect == EaselAspectRatio.RATIO_1_1) 0.145f else 0.125f
        val bottomWeight = if (aspect == EaselAspectRatio.RATIO_3_2 || aspect == EaselAspectRatio.RATIO_1_1) 1.38f else 1.35f
        val sidePad = snap16((shortEdge * sideFrac).roundToInt().coerceAtLeast(48))
        val topPad = sidePad
        val baseBottomPad = snap16((topPad * bottomWeight).roundToInt().coerceAtLeast(sidePad + 16))
        val plaqueMinBottom = snap16((shortEdge * if (hasNote) 0.245f else 0.205f).roundToInt().coerceAtLeast(baseBottomPad))
        val bottomPad = if (hasPlaque) maxOf(baseBottomPad, plaqueMinBottom) else baseBottomPad

        val totalW = snap16(image.width + sidePad * 2)
        val totalH = snap16(image.height + topPad + bottomPad)
        val offsetX = (totalW - image.width) / 2
        val offsetY = topPad

        val bordered = Bitmap.createBitmap(
            totalW,
            totalH,
            Bitmap.Config.ARGB_8888,
            true,
            ColorSpace.get(ColorSpace.Named.SRGB)
        )
        val canvas = Canvas(bordered)

        // Spectrophotometric OLED anti-glare baryta / 4-ply museum cotton paper whites (L* 95.0-95.5, never #FFFFFF)
        val paperColor = when (tone) {
            PaperTone.SILVER -> Color.rgb(242, 242, 244)    // #F2F2F4 Classic Baryta
            PaperTone.SELENIUM -> Color.rgb(242, 240, 239)  // #F2F0EF 4-Ply Museum Cotton
            PaperTone.WARM -> Color.rgb(245, 241, 236)      // #F5F1EC Warmtone FB
        }
        canvas.drawColor(paperColor)

        // Subtle 1.2% museum cotton fiber micro-texture
        val grainPaint = Paint().apply { style = Paint.Style.FILL }
        var seed = 0x51A7A140L
        for (i in 0 until 2400) {
            seed = seed * 6364136223846793005L + 1442695040888963407L
            val rx = ((seed ushr 33) % totalW.toLong()).toFloat()
            seed = seed * 6364136223846793005L + 1442695040888963407L
            val ry = ((seed ushr 33) % totalH.toLong()).toFloat()
            grainPaint.color = if ((seed and 1L) == 0L) Color.argb(4, 0, 0, 0) else Color.argb(4, 255, 255, 255)
            canvas.drawRect(rx, ry, rx + 2f, ry + 1.5f, grainPaint)
        }

        if (matStyle == PrintMatStyle.FILED_CARRIER) {
            // Restrained 1.3% hand-filed negative carrier frame anchored to authentic silver Dmax (sRGB ~12)
            val carrierW = (shortEdge * 0.013f).coerceAtLeast(6f)
            val left = offsetX - carrierW
            val top = offsetY - carrierW
            val right = offsetX + image.width + carrierW
            val bottom = offsetY + image.height + carrierW
            val dmaxColor = when (tone) {
                PaperTone.SILVER -> Color.rgb(12, 12, 13)
                PaperTone.SELENIUM -> Color.rgb(13, 11, 15)
                PaperTone.WARM -> Color.rgb(16, 13, 10)
            }
            val amp = (shortEdge * 0.0011f).coerceAtLeast(0.8f)
            fun jitter(idx: Int, salt: Int): Float =
                (sin(idx * 1.73 + salt * 4.19) * 0.6 + cos(idx * 3.11 + salt.toDouble()) * 0.4).toFloat() * amp
            val steps = 48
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
            val carrierPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = dmaxColor
                style = Paint.Style.FILL
            }
            canvas.drawPath(path, carrierPaint)
        } else {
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

        canvas.drawBitmap(image, offsetX.toFloat(), offsetY.toFloat(), null)
        if (plaque != null && plaque.hasAnyContent) {
            drawContemporaryExhibitionPlaque(
                canvas = canvas,
                leftX = offsetX.toFloat(),
                rightX = (offsetX + image.width).toFloat(),
                photoBottomY = (offsetY + image.height).toFloat(),
                bottomPad = bottomPad.toFloat(),
                shortEdge = shortEdge,
                tone = tone,
                plaque = plaque
            )
        }
        return bordered
    }

    private fun drawContemporaryExhibitionPlaque(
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
        val hairlineColor = Color.argb(36, 28, 28, 31)
        val crimsonDot = Color.rgb(200, 35, 44)

        val plaqueTop = photoBottomY + bottomPad * 0.24f
        val lineY = plaqueTop - maxOf(10f, shortEdge * 0.012f)
        val hairlinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = hairlineColor
            strokeWidth = maxOf(1f, shortEdge * 0.0009f)
        }
        canvas.drawLine(leftX, lineY, rightX, lineY, hairlinePaint)

        val titleSize = maxOf(14f, (shortEdge * 0.0185f).roundToInt().toFloat())
        val metaSize = maxOf(11f, (shortEdge * 0.0135f).roundToInt().toFloat())
        val noteSize = maxOf(15f, (shortEdge * 0.0205f).roundToInt().toFloat())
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
            cursorY += titleSize * 1.15f

            val sub = listOf(plaque.paramsReadout, plaque.dateStamp).filter { it.isNotBlank() }.joinToString("  ·  ")
            if (sub.isNotBlank()) {
                val subPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = inkSecondary
                    textSize = metaSize
                    typeface = android.graphics.Typeface.MONOSPACE
                    letterSpacing = 0.05f
                }
                canvas.drawText(sub, leftX, cursorY, subPaint)
                cursorY += metaSize * 1.45f
            }
        }

        val note = plaque.trimmedNote
        if (note.isNotEmpty()) {
            val notePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkPrimary
                textSize = noteSize
                typeface = android.graphics.Typeface.create(android.graphics.Typeface.SERIF, android.graphics.Typeface.ITALIC)
            }
            canvas.drawText("“$note”", leftX, cursorY + if (plaque.showFilmInfo) 4f else 0f, notePaint)
        }

        // Right column: 7-Step Silver-Gelatin Tonal Swatches + AG47 Colophon
        var rightY = plaqueTop + 2f
        if (plaque.showTonalSwatches) {
            val swatches = ExhibitionPlaqueSpec.swatchColors(tone)
            val sw = maxOf(16f, (shortEdge * 0.022f).roundToInt().toFloat())
            val sh = maxOf(12f, (shortEdge * 0.015f).roundToInt().toFloat())
            val gap = maxOf(2f, (shortEdge * 0.0028f).roundToInt().toFloat())
            val totalBarW = swatches.size * sw + (swatches.size - 1) * gap
            val startX = rightX - totalBarW
            val fillPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
            val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                color = Color.argb(38, 28, 28, 31)
                strokeWidth = maxOf(0.8f, shortEdge * 0.0007f)
            }
            swatches.forEachIndexed { idx, c ->
                val rx = startX + idx * (sw + gap)
                fillPaint.color = c
                canvas.drawRect(rx, rightY, rx + sw, rightY + sh, fillPaint)
                canvas.drawRect(rx, rightY, rx + sw, rightY + sh, strokePaint)
            }
            rightY += sh + maxOf(10f, shortEdge * 0.014f)
        }

        if (plaque.showBrandStamp) {
            val brandSize = maxOf(11.5f, (shortEdge * 0.0145f).roundToInt().toFloat())
            val brandText = "AG47 · SILVER GELATIN"
            val brandPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = inkPrimary
                textSize = brandSize
                typeface = android.graphics.Typeface.create(android.graphics.Typeface.MONOSPACE, android.graphics.Typeface.BOLD)
                letterSpacing = 0.12f
            }
            val textW = brandPaint.measureText(brandText)
            val textX = rightX - textW
            val baselineY = rightY + brandSize
            canvas.drawText(brandText, textX, baselineY, brandPaint)

            val dotR = maxOf(3f, brandSize * 0.22f)
            val dotCx = textX - dotR - maxOf(6f, brandSize * 0.42f)
            val dotCy = baselineY - brandSize * 0.34f
            val dotPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = crimsonDot
                style = Paint.Style.FILL
            }
            canvas.drawCircle(dotCx, dotCy, dotR, dotPaint)
        }
    }

    private fun writeDarkroomExif(file: File, params: DarkroomParams, preset: PrintExportPreset) {
        runCatching {
            val exif = ExifInterface(file.absolutePath)
            val recipeSummary = "PLATA Film=${params.baseRecipeName}; Filter=${params.colorFilter.code}; " +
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
            exif.setAttribute(ExifInterface.TAG_SOFTWARE, "AG47 Darkroom 2.0.0")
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

    private fun saveToMediaStore(context: Context, sourceFile: File, fileName: String): Uri? {
        return runCatching {
            val resolver = context.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/PLATA")
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
            }
            val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: return null
            resolver.openOutputStream(uri)?.use { out ->
                sourceFile.inputStream().use { input -> input.copyTo(out) }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val complete = ContentValues().apply {
                    put(MediaStore.Images.Media.IS_PENDING, 0)
                }
                resolver.update(uri, complete, null, null)
            }
            uri
        }.getOrNull()
    }

    /** Saves a standalone rendered bitmap (e.g. 1440x1920 Darkroom Recipe Card) to MediaStore & share cache. */
    fun saveStandaloneBitmapToGallery(
        context: Context,
        bitmap: Bitmap,
        fileNamePrefix: String = "PLATA_RECIPE"
    ): PrintExportResult {
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val safePrefix = fileNamePrefix.replace(Regex("[^A-Za-z0-9_\\-]"), "_").take(24)
        val fileName = "${safePrefix}_$stamp.jpg"
        val printsDir = File(context.cacheDir, "prints").apply { if (!exists()) mkdirs() }
        val shareFile = File(printsDir, fileName)
        FileOutputStream(shareFile).use { fos ->
            bitmap.compress(Bitmap.CompressFormat.JPEG, 92, fos)
        }
        val galleryUri = saveToMediaStore(context, shareFile, fileName)
        val shareUri = FileProvider.getUriForFile(
            context,
            "${context.packageName}.fileprovider",
            shareFile
        )
        return PrintExportResult(
            galleryUri = galleryUri,
            shareUri = shareUri,
            fileName = fileName,
            width = bitmap.width,
            height = bitmap.height
        )
    }
}
