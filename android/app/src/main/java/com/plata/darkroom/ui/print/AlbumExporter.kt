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
import kotlin.math.*

internal data class AlbumDraft(
    val files: List<File>,
    val excluded: Set<File> = emptySet(),
    val preferredCover: File? = files.firstOrNull(),
    val title: String = ""
) {
    val selection = files.filterNot { it in excluded }
    val cover = preferredCover?.takeIf { it in selection } ?: selection.firstOrNull()
    fun move(file: File, delta: Int): AlbumDraft {
        val from = files.indexOf(file)
        if (from < 0 || from + delta !in files.indices) return this
        return copy(files = files.toMutableList().apply { add(from + delta, removeAt(from)) })
    }
    val columns = if (selection.size <= 2) 1 else max(2, ceil(sqrt(selection.size * 0.55)).toInt())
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
            val dark = page == AlbumPage.POSTER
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
                AlbumPage.COVER -> {
                    label("01 — $count", 48f, 50f, 11f)
                    rule(77f)
                    label(draft.title, 48f, 98f, 38f, mono = false)
                    photo(checkNotNull(draft.cover), 48f, 202f, 499f, 536f)
                    rule(780f)
                }
                AlbumPage.PRINT -> {
                    val file = checkNotNull(focus)
                    val number = (files.indexOf(file) + 1).toString().padStart(2, '0')
                    label(draft.title, 48f, 46f, 13f, 400f, mono = false)
                    label("$number / $count", 547f, 48f, 10f, right = true)
                    rule(73f)
                    photo(file, 48f, 102f, 499f, 638f)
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
                    val columns = draft.columns
                    val w = 511f / columns
                    val rows = (files.size + columns - 1) / columns
                    val h = min(680f / rows, w * 1.08f + 24f)
                    val top = 114f + (680f - h * rows) / 2
                    files.forEachIndexed { i, file ->
                        val x = 48 + (i % columns) * w
                        val y = top + (i / columns) * h
                        val bounds = photo(file, x, y, w - 12, h - 24)
                        label((i + 1).toString().padStart(2, '0'), bounds.left, bounds.bottom + 5, 9f)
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

    suspend fun export(draft: AlbumDraft, poster: Boolean): File = withContext(Dispatchers.IO) {
        require(draft.selection.isNotEmpty())
        lock.withLock {
            val dir = File(app.cacheDir, "prints/albums").apply { mkdirs() }
            dir.listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - 86_400_000L }?.forEach { it.delete() }
            val file = File.createTempFile("Ag47-", if (poster) ".jpg" else ".pdf", dir)
            val job = coroutineContext.job
            try {
                if (poster) {
                    val image = raster(draft, AlbumPage.POSTER, null, 4096, job)
                    try {
                        file.outputStream().use { check(image.compress(Bitmap.CompressFormat.JPEG, 95, it)) }
                    } finally { image.recycle() }
                } else {
                    val pages = draft.selection.size + 2
                    val height = 2800
                    AlbumPdf.write(file, pages, (595 * (height / 842f)).roundToInt(), height) { i, stream ->
                        val page = when (i) {
                            0 -> AlbumPage.COVER
                            pages - 1 -> AlbumPage.INDEX
                            else -> AlbumPage.PRINT
                        }
                        val image = raster(draft, page, draft.selection.getOrNull(i - 1), height, job)
                        try { check(image.compress(Bitmap.CompressFormat.JPEG, 94, stream)) }
                        finally { image.recycle() }
                    }
                }
                job.ensureActive()
                file
            } catch (error: Throwable) {
                file.delete()
                throw error
            }
        }
    }
}
