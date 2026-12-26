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
