package com.plata.darkroom.ui.print

import android.content.Context
import android.graphics.*
import com.plata.darkroom.data.NegativeStorage
import com.plata.darkroom.gl.PlataOffscreenExporter
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.PrintMatStyle
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.io.File
import java.util.Locale
import java.util.UUID
import java.text.Normalizer
import java.time.LocalDate
import kotlin.math.*

internal enum class AlbumStyle(val label: String, val poster: Boolean = false, val dark: Boolean = false) {
    WARM("暖纸画册"), BLACK("黑纸画册", dark = true), DIPTYCH("双联画册"),
    DARK_GRID("黑底印样", true, true), LIGHT_GRID("白底印样", true), HERO("主图海报", true);

    val perPage get() = if (this == DIPTYCH) 2 else 1
}

internal enum class AlbumNaming(val label: String) {
    STYLED("标题和款式"), DATED("日期、标题和款式"), TITLE_ONLY("仅标题");

    private fun component(text: String, limit: Int): String {
        val result = StringBuilder()
        val input = Normalizer.normalize(text, Normalizer.Form.NFC)
        var bytes = 0
        var i = 0
        while (i < input.length) {
            val scalar = input.codePointAt(i)
            i += Character.charCount(scalar)
            val unsafe = Character.isISOControl(scalar) || scalar in 0x2028..0x202E ||
                scalar in 0x2066..0x2069 || "/\\:*?\"<>|".indexOf(scalar.toChar()) >= 0 && scalar <= 65535
            val part = if (unsafe) "-" else String(Character.toChars(scalar))
            bytes += part.toByteArray().size
            if (bytes > limit) break
            result.append(part)
        }
        return result.toString().trim { it.isWhitespace() || it == '.' || it == '-' }.ifEmpty { "Ag47" }
    }

    fun filename(draft: AlbumDraft, styleName: String, date: LocalDate): String {
        val parts = buildList {
            if (this@AlbumNaming == DATED) add(date.toString())
            add(component(draft.title, 144))
            if (this@AlbumNaming != TITLE_ONLY) add(component(styleName, 72))
        }
        return parts.joinToString("_") + if (draft.style.poster) ".jpg" else ".pdf"
    }
}

internal data class AlbumDraft(
    val files: List<File>,
    val excluded: Set<File> = emptySet(),
    val preferredCover: File? = files.firstOrNull(),
    val title: String = "",
    val style: AlbumStyle = AlbumStyle.WARM
) {
    val selection = files.filterNot { it in excluded }
    val cover = preferredCover?.takeIf { it in selection } ?: selection.firstOrNull()
    fun move(file: File, delta: Int): AlbumDraft {
        val from = files.indexOf(file)
        if (from < 0 || from + delta !in files.indices) return this
        return copy(files = files.toMutableList().apply { add(from + delta, removeAt(from)) })
    }
    val columns get() = gridColumns(selection.size)
    val printPages get() = selection.chunked(style.perPage)
    fun gridColumns(count: Int) = if (count <= 2) 1 else max(2, ceil(sqrt(count * 0.55)).toInt())
}

internal enum class AlbumPage { COVER, PRINT, INDEX, POSTER }

internal class AlbumExporter(context: Context, private val storage: NegativeStorage, snapshot: DarkroomParams) {
    private val app = context.applicationContext
    private val params = snapshot.copy(
        zoom = 1f, panX = 0f, panY = 0f, straightenDegrees = 0f,
        showOriginal = false, showHighlightZebra = false, showZoneMap = false,
        dodgeBurnPrimitives = emptyList(), showDodgeBurnMask = false,
        matStyle = PrintMatStyle.FULL_BLEED, paperBorder = false,
        isoNoiseFactor = 0f
    )
    private val lock = Mutex()

    private fun frame(file: File, edge: Int): Bitmap {
        val source = checkNotNull(storage.loadNegativeFile(file, maxEdge = edge))
        return try {
            PlataOffscreenExporter.developAlbumFrame(app, source, params)
        } finally {
            source.recycle()
        }
    }

    suspend fun thumbnail(file: File) = withContext(Dispatchers.IO) { lock.withLock { frame(file, 220) } }

    suspend fun proof(draft: AlbumDraft, page: AlbumPage, focus: File?) = withContext(Dispatchers.IO) {
        lock.withLock { raster(draft, page, focus, 1100, coroutineContext.job) }
    }

    private fun raster(draft: AlbumDraft, page: AlbumPage, focus: File?, height: Int, job: Job): Bitmap {
        job.ensureActive()
        val scale = height / 842f
        val bitmap = Bitmap.createBitmap((595 * scale).roundToInt(), height, Bitmap.Config.ARGB_8888)
        try {
            val canvas = Canvas(bitmap)
            canvas.scale(scale, scale)
            val ink = Color.rgb(19, 19, 19)
            val paper = Color.rgb(247, 244, 236)
            val dark = draft.style.dark
            canvas.drawColor(if (dark) ink else paper)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
                color = if (dark) paper else ink
            }
            fun label(text: String, x: Float, y: Float, size: Float, width: Float = 499f,
                      mono: Boolean = true, right: Boolean = false) {
                paint.typeface = if (mono) Typeface.MONOSPACE else Typeface.create("sans-serif-medium", Typeface.NORMAL)
                paint.textSize = size
                val measured = paint.measureText(text)
                if (measured > width) paint.textSize = size * width / measured
                paint.textAlign = if (right) Paint.Align.RIGHT else Paint.Align.LEFT
                canvas.drawText(text, x, y - paint.ascent(), paint)
            }
            fun rule(y: Float) {
                paint.alpha = 140
                canvas.drawRect(48f, y, 547f, y + 0.6f, paint)
                paint.alpha = 255
            }
            fun photo(file: File, x: Float, y: Float, w: Float, h: Float): RectF {
                job.ensureActive()
                val image = frame(file, min(2400, ceil(max(w, h) * scale).toInt()))
                try {
                    val fit = min(w / image.width, h / image.height)
                    val dx = (w - fit * image.width) / 2
                    val dy = (h - fit * image.height) / 2
                    val bounds = RectF(x + dx, y + dy, x + w - dx, y + h - dy)
                    canvas.drawBitmap(image, null, bounds, paint)
                    return bounds
                } finally { image.recycle() }
            }
            val files = draft.selection
            val count = files.size.toString().padStart(2, '0')
            when (page) {
                AlbumPage.COVER -> when (draft.style) {
                    AlbumStyle.BLACK -> {
                        photo(checkNotNull(draft.cover), 26f, 48f, 543f, 590f)
                        rule(676f)
                        label(draft.title, 48f, 706f, 32f, width = 420f, mono = false)
                        label(count, 547f, 720f, 12f, right = true)
                    }
                    AlbumStyle.DIPTYCH -> {
                        label(draft.title, 48f, 56f, 32f, width = 418f, mono = false)
                        label(count, 547f, 68f, 12f, right = true)
                        rule(114f)
                        val cover = checkNotNull(draft.cover)
                        val pair = listOfNotNull(cover, files.firstOrNull { it != cover })
                        pair.forEachIndexed { i, file ->
                            photo(file, 48f, 148f + i * 314, 499f, if (pair.size == 1) 603f else 290f)
                        }
                        rule(780f)
                    }
                    else -> {
                        label("01 — $count", 48f, 50f, 11f)
                        rule(77f)
                        label(draft.title, 48f, 98f, 38f, mono = false)
                        photo(checkNotNull(draft.cover), 48f, 202f, 499f, 536f)
                        rule(780f)
                    }
                }
                AlbumPage.PRINT -> {
                    val file = checkNotNull(focus)
                    val position = files.indexOf(file)
                    check(position >= 0)
                    val first = position - position % draft.style.perPage
                    val paired = draft.style == AlbumStyle.DIPTYCH && first + 1 < files.size
                    val number = (first + 1).toString().padStart(2, '0') +
                        if (paired) "–" + (first + 2).toString().padStart(2, '0') else ""
                    label(draft.title, 48f, 46f, 13f, 400f, mono = false)
                    label("$number / $count", 547f, 48f, 10f, right = true)
                    rule(73f)
                    if (paired) {
                        repeat(2) { i -> photo(files[first + i], 48f, 98f + i * 337, 499f, 309f) }
                    } else {
                        val inset = if (dark) 26f else 48f
                        photo(file, inset, 102f, 595 - 2 * inset, 638f)
                    }
                    rule(770f)
                    val data = String.format(Locale.ROOT, "H %+.1f    S %+.1f    G %+.1f    GR %+.1f",
                        params.highlights, params.shadows, params.grade, params.grain)
                    label(data, 48f, 786f, 10f)
                    label(params.colorFilter.code, 547f, 786f, 10f, right = true)
                }
                AlbumPage.INDEX, AlbumPage.POSTER -> {
                    label(draft.title, 48f, 47f, 23f, 420f, mono = false)
                    label(count, 547f, 57f, 12f, right = true)
                    rule(91f)
                    val hero = draft.style == AlbumStyle.HERO
                    val entries = files.withIndex().filterNot { hero && it.value == draft.cover }
                    val available = if (!hero) 680f else if (entries.size > 16) 370f else 228f
                    if (hero) {
                        val cover = checkNotNull(draft.cover)
                        val bounds = photo(cover, 48f, 114f, 499f, if (entries.isEmpty()) 640f else 632f - available)
                        label((files.indexOf(cover) + 1).toString().padStart(2, '0'), bounds.left, bounds.bottom + 5, 9f)
                    }
                    if (entries.isNotEmpty()) {
                        val columns = if (hero) min(entries.size, max(3, ceil(sqrt(entries.size * 1.4)).toInt())) else draft.columns
                        val w = 511f / columns
                        val rows = (entries.size + columns - 1) / columns
                        val h = min(available / rows, w * 1.08f + 24f)
                        val top = 794f - (available + h * rows) / 2
                        entries.forEachIndexed { i, entry ->
                            val x = 48 + (i % columns) * w
                            val y = top + (i / columns) * h
                            val bounds = photo(entry.value, x, y, w - 12, h - 24)
                            label((entry.index + 1).toString().padStart(2, '0'), bounds.left, bounds.bottom + 5, 9f)
                        }
                    }
                    rule(790f)
                }
            }
            return bitmap
        } catch (error: Throwable) {
            bitmap.recycle()
            throw error
        }
    }

    suspend fun export(
        draft: AlbumDraft, naming: AlbumNaming = AlbumNaming.STYLED,
        styleName: String = draft.style.label, date: LocalDate = LocalDate.now()
    ): File = withContext(Dispatchers.IO) {
        require(draft.selection.isNotEmpty())
        lock.withLock {
            val dir = File(app.cacheDir, "prints/albums").apply { mkdirs() }
            // Shared URIs may be read asynchronously. Keep those files available for a day.
            val cutoff = System.currentTimeMillis() - 86_400_000L
            dir.listFiles()?.filter { it.lastModified() < cutoff }?.forEach { it.deleteRecursively() }
            val folder = File(dir, UUID.randomUUID().toString())
            check(folder.mkdir())
            val file = File(folder, naming.filename(draft, styleName, date))
            val job = coroutineContext.job
            try {
                if (draft.style.poster) {
                    val image = raster(draft, AlbumPage.POSTER, null, 4096, job)
                    try {
                        file.outputStream().use { check(image.compress(Bitmap.CompressFormat.JPEG, 95, it)) }
                    } finally { image.recycle() }
                } else {
                    val spreads = draft.printPages
                    val pages = spreads.size + 2
                    val height = 2800
                    AlbumPdf.write(file, pages, (595 * (height / 842f)).roundToInt(), height) { i, stream ->
                        val page = when (i) {
                            0 -> AlbumPage.COVER
                            pages - 1 -> AlbumPage.INDEX
                            else -> AlbumPage.PRINT
                        }
                        val image = raster(draft, page, spreads.getOrNull(i - 1)?.first(), height, job)
                        try { check(image.compress(Bitmap.CompressFormat.JPEG, 94, stream)) }
                        finally { image.recycle() }
                    }
                }
                job.ensureActive()
                file
            } catch (error: Throwable) {
                folder.deleteRecursively()
                throw error
            }
        }
    }
}
