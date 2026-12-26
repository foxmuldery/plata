package com.plata.darkroom.ui.print

import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.io.IOException

class AlbumExportTest {
    @Test fun reorderAndExcludeNeverMutateOriginalList() {
        val input = listOf(File("a"), File("b"), File("c"))
        val draft = AlbumDraft(input).move(input.first(), 1)
        assertEquals(input.first(), draft.cover)
        assertEquals(listOf(input[1], input[0], input[2]), draft.selection)
        val filtered = draft.copy(excluded = setOf(input.first()))
        assertEquals(input.drop(1), filtered.selection)
        assertEquals(input[1], filtered.cover)
        assertNull(draft.copy(excluded = input.toSet()).cover)
        assertEquals(listOf("a", "b", "c"), input.map { it.name })
        assertSame(draft, draft.move(input[1], -1))
        assertEquals(5, AlbumDraft(List(40) { File(it.toString()) }).columns)
    }

    @Test fun diptychsRespectSelectionAndNamingRules() {
        val files = List(5) { File("image-$it") }
        val draft = AlbumDraft(files, title = "  街/巷:夜  ", style = AlbumStyle.DIPTYCH)
        assertEquals(listOf(2, 2, 1), draft.printPages.map { it.size })
        val selected = draft.copy(excluded = setOf(files[1]))
        assertEquals(listOf(listOf(files[0], files[2]), files.drop(3)), selected.printPages)
        val date = java.time.LocalDate.of(2026, 12, 26)
        assertEquals("街-巷-夜_双联画册.pdf", AlbumNaming.STYLED.filename(draft, "双联画册", date))
        assertEquals("2026-12-26_街-巷-夜_双联画册.pdf", AlbumNaming.DATED.filename(draft, "双联画册", date))
        val poster = draft.copy(style = AlbumStyle.HERO)
        assertEquals("街-巷-夜.jpg", AlbumNaming.TITLE_ONLY.filename(poster, "主图海报", date))
        assertEquals("Ag47.jpg", AlbumNaming.TITLE_ONLY.filename(poster.copy(title = "../"), "", date))
        val long = AlbumNaming.DATED.filename(poster.copy(title = "光".repeat(100)), "海".repeat(50), date)
        assertTrue(long.toByteArray().size < 255)
        assertTrue(long.endsWith(".jpg"))
    }

    @Test fun pdfOffsetsAndLengthsStayCorrectAtCapacity() {
        val file = File.createTempFile("album", ".pdf")
        try {
            val data = ByteArray(512) { it.toByte() }
            val written = mutableListOf<Int>()
            AlbumPdf.write(file, 42, 400, 600) { i, stream ->
                written += i
                stream.write(data)
            }
            assertEquals((0..41).toList(), written)
            val pdf = file.readText(Charsets.ISO_8859_1)
            val start = pdf.substringAfterLast("startxref\n").substringBefore('\n').toInt()
            assertTrue(pdf.startsWith("xref\n0 171\n", start))
            assertTrue(pdf.contains("/Count 42 "))
            pdf.substring(start).lines().drop(3).take(170).forEachIndexed { i, line ->
                val offset = line.take(10).toInt()
                assertTrue(pdf.startsWith("${i + 1} 0 obj\n", offset))
                if ((i + 1) % 4 == 2 && i > 1) assertTrue(pdf.startsWith("${i + 1} 0 obj\n512\n", offset))
            }
        } finally { file.delete() }
    }

    @Test fun failedPageStopsWriterBeforeTrailer() {
        val file = File.createTempFile("album", ".pdf")
        try {
            val result = runCatching {
                AlbumPdf.write(file, 4, 400, 600) { i, stream ->
                    if (i == 2) throw IOException()
                    stream.write(1)
                }
            }
            assertTrue(result.exceptionOrNull() is IOException)
            assertFalse(file.readText().contains("%%EOF"))
        } finally { file.delete() }
    }
}
