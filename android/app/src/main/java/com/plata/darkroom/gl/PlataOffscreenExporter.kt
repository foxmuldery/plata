package com.plata.darkroom.gl

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorSpace
import android.graphics.Paint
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
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintExportPreset
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.roundToInt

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

    fun renderAndExportPrint(
        context: Context,
        sourceBitmap: Bitmap,
        params: DarkroomParams,
        exportPreset: PrintExportPreset = PrintExportPreset.ARCHIVE_FULL,
        maxLongEdge: Int = exportPreset.longEdge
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
            exportGrainScaleBoost = exportPreset.grainScaleBoost
        )
        val rendered = renderOffscreenGLES30(context, sourceBitmap, renderParams, renderW, renderH)
        val finalBitmap = if (params.paperBorder) {
            applyBarytaPaperBorder(rendered, params.paperTone).also {
                if (it !== rendered) rendered.recycle()
            }
        } else {
            rendered
        }

        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
        val fileName = "PLATA_${params.baseRecipeName.replace(" ", "_")}_$stamp.jpg"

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

    private fun applyBarytaPaperBorder(image: Bitmap, tone: PaperTone): Bitmap {
        // Snap border padding to 16 px MCU multiples so bordered output remains exact 16 px aligned
        val rawMargin = (minOf(image.width, image.height) * 0.055f).roundToInt().coerceAtLeast(48)
        val margin = snap16(rawMargin)
        val totalW = snap16(image.width + margin * 2)
        val totalH = snap16(image.height + margin * 2)
        val offsetX = (totalW - image.width) / 2
        val offsetY = (totalH - image.height) / 2
        val bordered = Bitmap.createBitmap(
            totalW,
            totalH,
            Bitmap.Config.ARGB_8888,
            true,
            ColorSpace.get(ColorSpace.Named.SRGB)
        )
        val canvas = Canvas(bordered)

        val paperColor = when (tone) {
            PaperTone.SILVER -> Color.rgb(245, 245, 245) // Strict neutral pure baryta (R=G=B)
            PaperTone.SELENIUM -> Color.rgb(241, 242, 244)
            PaperTone.WARM -> Color.rgb(246, 241, 230)
        }
        canvas.drawColor(paperColor)

        val hairlinePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.argb(175, 24, 24, 26)
            style = Paint.Style.STROKE
            strokeWidth = 2.5f
        }
        canvas.drawBitmap(image, offsetX.toFloat(), offsetY.toFloat(), null)
        canvas.drawRect(
            offsetX.toFloat() - 1f,
            offsetY.toFloat() - 1f,
            (offsetX + image.width).toFloat() + 1f,
            (offsetY + image.height).toFloat() + 1f,
            hairlinePaint
        )
        return bordered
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
            exif.setAttribute(ExifInterface.TAG_SOFTWARE, "PLATA Darkroom 1.2.0")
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
}
