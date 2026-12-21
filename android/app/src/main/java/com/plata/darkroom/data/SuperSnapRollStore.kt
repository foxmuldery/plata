package com.plata.darkroom.data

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
import com.plata.darkroom.model.ChinagraphMark
import com.plata.darkroom.model.ContactSheetExport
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

    internal val sheetExport = ContactSheetExport()
    private val baseDir = File(context.filesDir, "SuperSnapRolls").apply { if (!exists()) mkdirs() }
    private val manifestFile = File(baseDir, "rolls_manifest_v1.json")

    private val backup = File(baseDir, "rolls_manifest_v1.previous")
    private data class Index(val active: SuperSnapRoll, val rolls: List<SuperSnapRoll>)
    @Volatile var needsRecovery: Boolean
        private set
    private var committedIndex: ByteArray? = null
    private companion object { val commitLock = Any() }
    @Volatile private var state: Index
    private var garbage: List<SuperSnapRoll>

    init {
        val initial = runCatching {
            val bytes = manifestFile.readBytes()
            readIndex(bytes).also { committedIndex = bytes }
        }.getOrNull()
        val previous = runCatching { readIndex(backup.readBytes()) }.getOrNull()
        needsRecovery = initial == null && (baseDir.list()?.any {
            it == manifestFile.name || it == backup.name || it.endsWith("_full.jpg")
        } ?: true)
        state = initial ?: previous ?: Index(defaultActiveRoll(), emptyList())
        garbage = previous?.rolls.orEmpty().filter { roll -> state.rolls.none { it.id == roll.id } }
    }

    val activeRoll get() = state.active
    val developedRolls get() = state.rolls

    @Synchronized
    fun updateActiveFormat(format: SuperSnapRollFormat): SuperSnapRoll {
        if (activeRoll.frames.size <= (format.capacity ?: Int.MAX_VALUE)) {
            commit(state.copy(active = activeRoll.copy(format = format)))
        }
        return activeRoll
    }

    @Synchronized
    fun syncEmptyRollStock(recipe: FilmRecipe, filter: OpticalColorFilter): SuperSnapRoll {
        if (activeRoll.frames.isEmpty()) {
            val roll = activeRoll.copy(stockId = recipe.id, stockCode = recipe.name, filterCode = filter.code)
            if (roll != activeRoll) commit(state.copy(active = roll))
        }
        return activeRoll
    }

    data class SavedShot(val frame: SuperSnapFrame, val developed: SuperSnapRoll?)

    fun appendShot(
        bitmap: Bitmap,
        recipe: FilmRecipe,
        filter: OpticalColorFilter,
        focusStop: SuperSnapFocusStop,
        shutterLabel: String,
        iso: Int,
        evBias: Float,
        rollDegrees: Float,
        isBlurWarning: Boolean,
        expectedRoll: String = activeRoll.id,
        negativeName: String? = null
    ): SavedShot? {
        if (needsRecovery || activeRoll.id != expectedRoll || activeRoll.isAtCapacity) return null
        val id = UUID.randomUUID().toString()
        val full = File(baseDir, "${id}_full.jpg")
        val thumb = File(baseDir, "${id}_thumb.jpg")
        var saved = false
        return try {
            fun encode(file: File, src: Bitmap, quality: Int) {
                FileOutputStream(file).use {
                    check(src.compress(Bitmap.CompressFormat.JPEG, quality, it))
                    it.fd.sync()
                }
                check(file.length() > 0)
            }
            encode(full, bitmap, 90)
            val proxy = makeGrayscaleProxy(bitmap, 512)
            try { encode(thumb, proxy, 80) } finally { if (proxy !== bitmap) proxy.recycle() }
            synchronized(this) {
                if (activeRoll.id != expectedRoll || activeRoll.isAtCapacity) return null
                val frame = SuperSnapFrame(
                    id = id, frameIndex = activeRoll.frames.size + 1, capturedAtMs = System.currentTimeMillis(),
                    focusDistanceLabel = focusStop.label, shutterLabel = shutterLabel, iso = iso, evBias = evBias,
                    rollDegrees = rollDegrees, isBlurWarning = isBlurWarning, imageFileName = full.name,
                    thumbFileName = thumb.name, mark = ChinagraphMark.NONE, negativeName = negativeName
                )
                val base = if (activeRoll.frames.isEmpty()) activeRoll.copy(
                    stockId = recipe.id, stockCode = recipe.name, filterCode = filter.code
                ) else activeRoll
                val roll = base.copy(frames = base.frames + frame)
                val developed = if (roll.isAtCapacity) finish(roll, recipe, filter) else null
                saved = if (roll.isAtCapacity) developed != null else commit(state.copy(active = roll))
                if (saved) SavedShot(frame, developed) else null
            }
        } catch (_: Exception) { null } finally {
            if (!saved) {
                full.delete()
                thumb.delete()
            }
        }
    }

    @Synchronized
    fun developActiveRoll(nextRecipe: FilmRecipe, nextFilter: OpticalColorFilter): SuperSnapRoll? =
        finish(activeRoll, nextRecipe, nextFilter)

    private fun finish(roll: SuperSnapRoll, recipe: FilmRecipe, filter: OpticalColorFilter): SuperSnapRoll? {
        if (roll.frames.isEmpty()) return null
        val finished = roll.copy(developedAtMs = System.currentTimeMillis())
        val next = defaultActiveRoll().copy(format = roll.format, stockId = recipe.id,
            stockCode = recipe.name, filterCode = filter.code)
        return if (commit(Index(next, listOf(finished) + developedRolls.take(11)))) finished else null
    }

    @Synchronized
    fun updateMark(rollId: String, frameId: String, mark: ChinagraphMark): SuperSnapRoll? {
        val roll = findRoll(rollId) ?: return null
        if (roll.frames.none { it.id == frameId }) return null
        val updated = roll.copy(frames = roll.frames.map { if (it.id == frameId) it.copy(mark = mark) else it })
        val rolls = developedRolls.map { if (it.id == rollId) updated else it }
        return if (commit(state.copy(rolls = rolls))) updated else null
    }

    fun findRoll(rollId: String): SuperSnapRoll? = developedRolls.firstOrNull { it.id == rollId }

    fun loadThumbnail(frame: SuperSnapFrame): Bitmap? {
        val f = File(baseDir, frame.thumbFileName)
        if (f.exists()) BitmapFactory.decodeFile(f.absolutePath)?.let { return it }
        // Missing proxy: bound the fallback during decode, including poster export.
        return decodePreview(frame, loupeShortEdge = null)
    }

    fun loadLoupeBitmap(frame: SuperSnapFrame, shortEdge: Int): Bitmap? =
        decodePreview(frame, loupeShortEdge = shortEdge)

    private fun decodePreview(frame: SuperSnapFrame, loupeShortEdge: Int?): Bitmap? {
        val file = File(baseDir, frame.imageFileName)
        if (!file.isFile) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.absolutePath, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        val options = BitmapFactory.Options().apply {
            inSampleSize = thumbnailSampleSize(bounds.outWidth, bounds.outHeight, loupeShortEdge)
        }
        return BitmapFactory.decodeFile(file.absolutePath, options)
    }

    fun fullFile(frame: SuperSnapFrame) = File(baseDir, frame.imageFileName)

    fun loadFullBitmap(frame: SuperSnapFrame): Bitmap? {
        val f = fullFile(frame)
        return if (f.exists()) BitmapFactory.decodeFile(f.absolutePath) else null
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

    private fun readIndex(bytes: ByteArray): Index {
        val root = JSONObject(bytes.toString(Charsets.UTF_8))
        val rolls = root.getJSONArray("developedRolls")
        val index = Index(parseRoll(root.getJSONObject("activeRoll")), List(rolls.length()) { parseRoll(rolls.getJSONObject(it)) })
        val rollIds = mutableSetOf<String>()
        val frameIds = mutableSetOf<String>()
        val files = mutableSetOf<String>()
        for (roll in index.rolls + index.active) {
            require(roll.id.isNotBlank() && rollIds.add(roll.id))
            for (frame in roll.frames) {
                require(frame.id.isNotBlank() && frameIds.add(frame.id))
                for (file in listOf(frame.imageFileName, frame.thumbFileName)) {
                    require(file.endsWith(".jpg", true) && '/' !in file && '\\' !in file &&
                        '\u0000' !in file && files.add(file.lowercase(Locale.ROOT)))
                }
            }
        }
        return index
    }

    private fun defaultActiveRoll() = SuperSnapRoll(
        id = UUID.randomUUID().toString(),
        createdAtMs = System.currentTimeMillis(),
        format = SuperSnapRollFormat.ROLL_24
    )

    private fun replaceFile(target: File, bytes: ByteArray) {
        val tmp = File.createTempFile("roll_", ".tmp", baseDir)
        try {
            FileOutputStream(tmp).use { it.write(bytes); it.fd.sync() }
            android.system.Os.rename(tmp.path, target.path)
        } finally { tmp.delete() }
    }

    // Caller holds the store lock. Keep both committed generations readable across a crash.
    private fun commit(next: Index): Boolean {
        if (needsRecovery) return false
        val before = state
        try {
            val bytes = JSONObject().apply {
                put("activeRoll", serializeRoll(next.active))
                put("developedRolls", JSONArray().apply { next.rolls.forEach { put(serializeRoll(it)) } })
            }.toString().toByteArray()
            // Activity recreation can briefly leave two instances pointing at the same files.
            synchronized(commitLock) {
                val current = if (manifestFile.exists()) manifestFile.readBytes() else null
                if (!current.contentEquals(committedIndex)) {
                    needsRecovery = true
                    return false
                }
                if (current != null) replaceFile(backup, current)
                replaceFile(manifestFile, bytes)
                committedIndex = bytes
            }
        } catch (_: Exception) { return false }
        state = next
        val old = garbage
        garbage = before.rolls.filter { r -> next.rolls.none { it.id == r.id } }
        garbage.forEach { sheetExport.forget(it.id) }
        if (old.isNotEmpty()) runCatching {
            val keep = (next.rolls + before.rolls + next.active + before.active).flatMap { it.frames }.map { it.id }.toSet()
            old.flatMap { it.frames }.filterNot { it.id in keep }.forEach { frame ->
                listOf(frame.imageFileName, frame.thumbFileName).filter {
                    it.startsWith(frame.id + "_") && '/' !in it
                }.forEach { File(baseDir, it).delete() }
            }
        }
        return true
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
                    f.negativeName?.let { put("negativeName", it) }
                    put("mark", f.mark.name)
                })
            }
        })
    }

    private fun parseRoll(o: JSONObject): SuperSnapRoll {
        val fmt = runCatching { SuperSnapRollFormat.valueOf(o.optString("format", "ROLL_24")) }.getOrDefault(SuperSnapRollFormat.ROLL_24)
        val fArr = o.getJSONArray("frames")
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
                negativeName = fo.optString("negativeName", "").takeIf { it.isNotEmpty() },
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
    // The provider returns a freshly decoded bitmap owned by this renderer.
    fun render(roll: SuperSnapRoll, thumbProvider: (SuperSnapFrame) -> Bitmap?): Bitmap? {
        if (roll.frames.isEmpty()) return null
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
        c.drawText("Ag47 · 35MM CONTACT SHEET", sidePad, 82f, titlePaint)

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

                val bmp = thumbProvider(frame) ?: run {
                    out.recycle()
                    return null
                }
                try {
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
                } finally { bmp.recycle() }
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
        c.drawText("Ag47 DARKROOM · ZONE-FOCUS STREET PROOF · NO AI SHARPENING", sidePad, totalH - 34f, footerPaint)
        return out
    }

    fun savePosterToGallery(context: Context, poster: Bitmap): Boolean =
        publishImage(
            context, "Ag47_ContactSheet_${UUID.randomUUID()}.jpg"
        ) { poster.compress(Bitmap.CompressFormat.JPEG, 94, it) } != null
}

/** Fit the grid by the long edge. A cropped loupe needs the entire short edge. */
internal fun thumbnailSampleSize(width: Int, height: Int, loupeShortEdge: Int? = null): Int {
    val edge = if (loupeShortEdge == null) maxOf(width, height) else minOf(width, height)
    val target = (loupeShortEdge ?: 512).coerceAtLeast(1)
    var sample = 1
    while (edge / sample / 2 >= target) sample *= 2
    return sample
}
