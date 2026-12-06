package com.plata.darkroom.data

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import com.plata.darkroom.model.ChinagraphMark
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.SuperSnapFocusStop
import com.plata.darkroom.model.SuperSnapFrame
import com.plata.darkroom.model.SuperSnapRoll
import com.plata.darkroom.model.SuperSnapRollFormat
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Local private roll & 512px grayscale proxy store for Super-Snap & Archival Contact Sheet.
 * Keeps all negatives 100% on-device with zero network upload or broad media permissions.
 */
class SuperSnapRollStore(private val context: Context) {

    private val baseDir = File(context.filesDir, "SuperSnapRolls").apply { if (!exists()) mkdirs() }
    private val manifestFile = File(baseDir, "rolls_manifest_v1.json")

    var activeRoll: SuperSnapRoll
        private set

    var developedRolls: List<SuperSnapRoll>
        private set

    init {
        val loaded = loadManifest()
        activeRoll = loaded.first
        developedRolls = loaded.second
    }

    fun updateActiveFormat(format: SuperSnapRollFormat): SuperSnapRoll {
        activeRoll = activeRoll.copy(format = format)
        persist()
        return activeRoll
    }

    fun syncEmptyRollStock(recipe: FilmRecipe, filter: OpticalColorFilter): SuperSnapRoll {
        if (activeRoll.frames.isEmpty()) {
            activeRoll = activeRoll.copy(
                stockId = recipe.id,
                stockCode = recipe.name,
                filterCode = filter.code
            )
            persist()
        }
        return activeRoll
    }

    fun appendShot(
        bitmap: Bitmap,
        recipe: FilmRecipe,
        filter: OpticalColorFilter,
        focusStop: SuperSnapFocusStop,
        shutterLabel: String,
        iso: Int,
        evBias: Float,
        rollDegrees: Float,
        isBlurWarning: Boolean
    ): SuperSnapFrame {
        val frameId = UUID.randomUUID().toString()
        val imgName = "${frameId}_full.jpg"
        val thumbName = "${frameId}_thumb.jpg"

        val fullFile = File(baseDir, imgName)
        FileOutputStream(fullFile).use { out ->
            bitmap.compress(Bitmap.CompressFormat.JPEG, 90, out)
        }
        val proxy = makeGrayscaleProxy(bitmap, 512)
        val thumbFile = File(baseDir, thumbName)
        FileOutputStream(thumbFile).use { out ->
            proxy.compress(Bitmap.CompressFormat.JPEG, 80, out)
        }
        if (proxy !== bitmap) proxy.recycle()

        val nextIdx = activeRoll.frames.size + 1
        val frame = SuperSnapFrame(
            id = frameId,
            frameIndex = nextIdx,
            capturedAtMs = System.currentTimeMillis(),
            focusDistanceLabel = focusStop.label,
            shutterLabel = shutterLabel,
            iso = iso,
            evBias = evBias,
            rollDegrees = rollDegrees,
            isBlurWarning = isBlurWarning,
            imageFileName = imgName,
            thumbFileName = thumbName,
            mark = ChinagraphMark.NONE
        )

        val baseRoll = if (activeRoll.frames.isEmpty()) {
            activeRoll.copy(stockId = recipe.id, stockCode = recipe.name, filterCode = filter.code)
        } else {
            activeRoll
        }
        activeRoll = baseRoll.copy(frames = baseRoll.frames + frame)
        persist()
        return frame
    }

    fun developActiveRoll(nextRecipe: FilmRecipe, nextFilter: OpticalColorFilter): SuperSnapRoll? {
        if (activeRoll.frames.isEmpty()) return null
        val finished = activeRoll.copy(developedAtMs = System.currentTimeMillis())
        val updatedDeveloped = listOf(finished) + developedRolls
        developedRolls = if (updatedDeveloped.size > 12) {
            updatedDeveloped.drop(12).forEach { cleanupFiles(it) }
            updatedDeveloped.take(12)
        } else {
            updatedDeveloped
        }
        activeRoll = SuperSnapRoll(
            id = UUID.randomUUID().toString(),
            createdAtMs = System.currentTimeMillis(),
            format = finished.format,
            stockId = nextRecipe.id,
            stockCode = nextRecipe.name,
            filterCode = nextFilter.code
        )
        persist()
        return finished
    }

    fun updateMark(rollId: String, frameId: String, mark: ChinagraphMark): SuperSnapRoll? {
        var targetRoll: SuperSnapRoll? = null
        developedRolls = developedRolls.map { roll ->
            if (roll.id == rollId) {
                val updated = roll.copy(
                    frames = roll.frames.map { f -> if (f.id == frameId) f.copy(mark = mark) else f }
                )
                targetRoll = updated
                updated
            } else {
                roll
            }
        }
        persist()
        return targetRoll
    }

    fun findRoll(rollId: String): SuperSnapRoll? = developedRolls.firstOrNull { it.id == rollId }

    fun loadThumbnail(frame: SuperSnapFrame): Bitmap? {
        val f = File(baseDir, frame.thumbFileName)
        if (f.exists()) return BitmapFactory.decodeFile(f.absolutePath)
        return loadFullBitmap(frame)
    }

    fun loadFullBitmap(frame: SuperSnapFrame): Bitmap? {
        val f = File(baseDir, frame.imageFileName)
        return if (f.exists()) BitmapFactory.decodeFile(f.absolutePath) else null
    }

    private fun cleanupFiles(roll: SuperSnapRoll) {
        roll.frames.forEach {
            File(baseDir, it.imageFileName).delete()
            File(baseDir, it.thumbFileName).delete()
        }
    }

    private fun makeGrayscaleProxy(src: Bitmap, maxEdge: Int): Bitmap {
        val scale = min(1f, maxEdge.toFloat() / max(src.width, src.height).coerceAtLeast(1))
        val w = (src.width * scale).roundToInt().coerceAtLeast(1)
        val h = (src.height * scale).roundToInt().coerceAtLeast(1)
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = Paint(Paint.FILTER_BITMAP_FLAG).apply {
            colorFilter = ColorMatrixColorFilter(ColorMatrix().apply { setSaturation(0f) })
        }
        canvas.drawBitmap(src, null, Rect(0, 0, w, h), paint)
        return out
    }

    private fun loadManifest(): Pair<SuperSnapRoll, List<SuperSnapRoll>> {
        if (!manifestFile.exists()) return defaultActiveRoll() to emptyList()
        return try {
            val root = JSONObject(manifestFile.readText())
            val active = parseRoll(root.getJSONObject("activeRoll"))
            val arr = root.optJSONArray("developedRolls") ?: JSONArray()
            val dev = (0 until arr.length()).map { parseRoll(arr.getJSONObject(it)) }
            active to dev
        } catch (_: Exception) {
            defaultActiveRoll() to emptyList()
        }
    }

    private fun defaultActiveRoll() = SuperSnapRoll(
        id = UUID.randomUUID().toString(),
        createdAtMs = System.currentTimeMillis(),
        format = SuperSnapRollFormat.ROLL_24
    )

    private fun persist() {
        val root = JSONObject().apply {
            put("activeRoll", serializeRoll(activeRoll))
            put("developedRolls", JSONArray().apply { developedRolls.forEach { put(serializeRoll(it)) } })
        }
        manifestFile.writeText(root.toString())
    }

    private fun serializeRoll(r: SuperSnapRoll) = JSONObject().apply {
        put("id", r.id)
        put("createdAtMs", r.createdAtMs)
        r.developedAtMs?.let { put("developedAtMs", it) }
        put("format", r.format.name)
        put("stockId", r.stockId)
        put("stockCode", r.stockCode)
        put("filterCode", r.filterCode)
        put("frames", JSONArray().apply {
            r.frames.forEach { f ->
                put(JSONObject().apply {
                    put("id", f.id)
                    put("frameIndex", f.frameIndex)
                    put("capturedAtMs", f.capturedAtMs)
                    put("focusDistanceLabel", f.focusDistanceLabel)
                    put("shutterLabel", f.shutterLabel)
                    put("iso", f.iso)
                    put("evBias", f.evBias.toDouble())
                    put("rollDegrees", f.rollDegrees.toDouble())
                    put("isBlurWarning", f.isBlurWarning)
                    put("imageFileName", f.imageFileName)
                    put("thumbFileName", f.thumbFileName)
                    put("mark", f.mark.name)
                })
            }
        })
    }

    private fun parseRoll(o: JSONObject): SuperSnapRoll {
        val fmt = runCatching { SuperSnapRollFormat.valueOf(o.optString("format", "ROLL_24")) }.getOrDefault(SuperSnapRollFormat.ROLL_24)
        val fArr = o.optJSONArray("frames") ?: JSONArray()
        val frames = (0 until fArr.length()).map { idx ->
            val fo = fArr.getJSONObject(idx)
            val mk = runCatching { ChinagraphMark.valueOf(fo.optString("mark", "NONE")) }.getOrDefault(ChinagraphMark.NONE)
            SuperSnapFrame(
                id = fo.getString("id"),
                frameIndex = fo.optInt("frameIndex", idx + 1),
                capturedAtMs = fo.optLong("capturedAtMs", 0L),
                focusDistanceLabel = fo.optString("focusDistanceLabel", "2.5m"),
                shutterLabel = fo.optString("shutterLabel", "1/500s"),
                iso = fo.optInt("iso", 400),
                evBias = fo.optDouble("evBias", -0.5).toFloat(),
                rollDegrees = fo.optDouble("rollDegrees", 0.0).toFloat(),
                isBlurWarning = fo.optBoolean("isBlurWarning", false),
                imageFileName = fo.getString("imageFileName"),
                thumbFileName = fo.getString("thumbFileName"),
                mark = mk
            )
        }
        return SuperSnapRoll(
            id = o.getString("id"),
            createdAtMs = o.optLong("createdAtMs", System.currentTimeMillis()),
            developedAtMs = if (o.has("developedAtMs")) o.optLong("developedAtMs") else null,
            format = fmt,
            stockId = o.optString("stockId", "street_400"),
            stockCode = o.optString("stockCode", "STREET 400"),
            filterCode = o.optString("filterCode", "OFF"),
            frames = frames
        )
    }
}

/**
 * 1,680px museum-grade 35mm Archival Red-Chinagraph Contact Sheet Poster renderer & Gallery saver.
 */
object ContactSheetPosterRenderer {
    fun render(roll: SuperSnapRoll, thumbProvider: (SuperSnapFrame) -> Bitmap?): Bitmap {
        val cols = 4
        val rows = max(1, ceil(max(roll.frames.size, 1) / cols.toDouble()).toInt())
        val width = 1680
        val sidePad = 68f
        val headerH = 176f
        val footerH = 84f
        val stripGap = 34f
        val colGap = 22f
        val cellW = (width - sidePad * 2f - colGap * (cols - 1)) / cols
        val photoH = cellW * 0.75f
        val stripH = photoH + 92f
        val totalH = (headerH + rows * stripH + max(0, rows - 1) * stripGap + footerH).roundToInt()

        val out = Bitmap.createBitmap(width, totalH, Bitmap.Config.ARGB_8888)
        val c = Canvas(out)
        c.drawColor(Color.rgb(10, 10, 12))

        val titlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(240, 240, 242)
            textSize = 30f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            letterSpacing = 0.10f
        }
        c.drawText("PLATA · 35MM CONTACT SHEET", sidePad, 82f, titlePaint)

        val df = SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.US)
        val picks = roll.frames.count { it.mark == ChinagraphMark.KEEPER || it.mark == ChinagraphMark.PRINT }
        val subPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(158, 160, 168)
            textSize = 18f
            typeface = Typeface.MONOSPACE
        }
        c.drawText(
            "${roll.stockCode}  ·  ${roll.frames.size} EXP  ·  $picks PICKS  ·  ${df.format(Date(roll.developedAtMs ?: roll.createdAtMs))}",
            sidePad,
            122f,
            subPaint
        )

        val rulePaint = Paint().apply { color = Color.rgb(52, 54, 60) }
        c.drawRect(sidePad, 144f, width - sidePad, 146f, rulePaint)

        val rebatePaint = Paint().apply { color = Color.rgb(18, 19, 22) }
        val holePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(5, 5, 7) }
        val frameBorderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1.2f
            color = Color.argb(180, 74, 76, 82)
        }
        val numPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(196, 198, 204)
            textSize = 13f
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        }
        val edgePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(142, 146, 154)
            textSize = 12f
            typeface = Typeface.MONOSPACE
        }
        val redInk = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(217, 48, 37)
            style = Paint.Style.STROKE
            strokeCap = Paint.Cap.ROUND
        }

        for (r in 0 until rows) {
            val stripY = headerH + r * (stripH + stripGap)
            c.drawRect(sidePad - 12f, stripY, width - sidePad + 12f, stripY + stripH, rebatePaint)

            var sx = sidePad
            while (sx < width - sidePad - 22f) {
                c.drawRoundRect(RectF(sx, stripY + 10f, sx + 22f, stripY + 25f), 3f, 3f, holePaint)
                c.drawRoundRect(RectF(sx, stripY + stripH - 25f, sx + 22f, stripY + stripH - 10f), 3f, 3f, holePaint)
                sx += 44f
            }

            for (col in 0 until cols) {
                val idx = r * cols + col
                if (idx >= roll.frames.size) continue
                val frame = roll.frames[idx]
                val cellX = sidePad + col * (cellW + colGap)
                val photoRect = RectF(cellX, stripY + 42f, cellX + cellW, stripY + 42f + photoH)

                c.drawText("▸ ${frame.frameCode}", cellX + 4f, stripY + 37f, numPaint)

                val bmp = thumbProvider(frame)
                if (bmp != null) {
                    val save = c.save()
                    c.clipRect(photoRect)
                    val p = Paint(Paint.FILTER_BITMAP_FLAG).apply {
                        alpha = if (frame.mark == ChinagraphMark.REJECT) 98 else 255
                    }
                    val srcAspect = bmp.width.toFloat() / bmp.height.coerceAtLeast(1)
                    val dstAspect = photoRect.width() / photoRect.height()
                    val dst = if (srcAspect > dstAspect) {
                        val w = photoRect.height() * srcAspect
                        RectF(photoRect.centerX() - w * 0.5f, photoRect.top, photoRect.centerX() + w * 0.5f, photoRect.bottom)
                    } else {
                        val h = photoRect.width() / srcAspect.coerceAtLeast(0.01f)
                        RectF(photoRect.left, photoRect.centerY() - h * 0.5f, photoRect.right, photoRect.centerY() + h * 0.5f)
                    }
                    c.drawBitmap(bmp, null, dst, p)
                    c.restoreToCount(save)
                } else {
                    c.drawRect(photoRect, Paint().apply { color = Color.rgb(34, 34, 38) })
                }
                c.drawRect(photoRect, frameBorderPaint)
                c.drawText("${frame.focusDistanceLabel} · ${frame.shutterLabel} · ISO ${frame.iso}", cellX + 4f, photoRect.bottom + 18f, edgePaint)

                when (frame.mark) {
                    ChinagraphMark.NONE -> Unit
                    ChinagraphMark.REJECT -> {
                        redInk.strokeWidth = 5f
                        c.drawLine(photoRect.left + 26f, photoRect.top + 22f, photoRect.right - 26f, photoRect.bottom - 22f, redInk)
                        c.drawLine(photoRect.right - 26f, photoRect.top + 22f, photoRect.left + 26f, photoRect.bottom - 22f, redInk)
                    }
                    ChinagraphMark.KEEPER -> {
                        redInk.strokeWidth = 6.5f
                        c.drawOval(RectF(photoRect.left - 8f, photoRect.top - 6f, photoRect.right + 8f, photoRect.bottom + 6f), redInk)
                    }
                    ChinagraphMark.PRINT -> {
                        redInk.strokeWidth = 6.5f
                        c.drawOval(RectF(photoRect.left - 8f, photoRect.top - 6f, photoRect.right + 8f, photoRect.bottom + 6f), redInk)
                        redInk.strokeWidth = 4f
                        c.drawOval(RectF(photoRect.left + 4f, photoRect.top + 4f, photoRect.right - 4f, photoRect.bottom - 4f), redInk)
                    }
                }
            }
        }

        val footerPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(112, 114, 120)
            textSize = 15f
            typeface = Typeface.MONOSPACE
        }
        c.drawText("PLATA DARKROOM · ZONE-FOCUS STREET PROOF · NO AI SHARPENING", sidePad, totalH - 34f, footerPaint)
        return out
    }

    fun savePosterToGallery(context: Context, poster: Bitmap): Boolean {
        return runCatching {
            val fileName = "PLATA_ContactSheet_${System.currentTimeMillis()}.jpg"
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/PLATA")
                }
            }
            val uri = context.contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: return false
            context.contentResolver.openOutputStream(uri)?.use { out ->
                poster.compress(Bitmap.CompressFormat.JPEG, 94, out)
            }
            true
        }.getOrDefault(false)
    }
}
