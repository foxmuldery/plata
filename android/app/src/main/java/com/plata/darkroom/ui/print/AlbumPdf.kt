package com.plata.darkroom.ui.print

import java.io.File
import java.io.FileOutputStream
import java.io.OutputStream
import java.util.Locale

/** One JPEG XObject per page, written straight to disk. Only cross-reference offsets
 * survive a page, even on Android versions whose PdfDocument buffers all bitmaps. */
internal object AlbumPdf {
    fun write(file: File, pages: Int, width: Int, height: Int, jpeg: (Int, OutputStream) -> Unit) {
        require(pages > 0 && width > 0 && height > 0)
        FileOutputStream(file).use { stream ->
            val offsets = mutableListOf<Long>()
            fun text(s: String) = stream.write(s.toByteArray(Charsets.US_ASCII))
            fun obj(body: String) {
                offsets.add(stream.channel.position())
                text("${offsets.size} 0 obj\n$body\n")
            }
            text("%PDF-1.4\n")
            obj("<< /Type /Catalog /Pages 2 0 R >>\nendobj")
            val kids = (0 until pages).joinToString(" ") { "${3 + 4 * it} 0 R" }
            obj("<< /Type /Pages /Count $pages /Kids [$kids] >>\nendobj")
            repeat(pages) { page ->
                val id = 3 + 4 * page
                obj("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] " +
                    "/Resources << /XObject << /Im ${id + 2} 0 R >> >> /Contents ${id + 1} 0 R >>\nendobj")
                val commands = "q 595 0 0 842 0 0 cm /Im Do Q\n"
                obj("<< /Length ${commands.length} >>\nstream\n${commands}endstream\nendobj")
                obj("<< /Type /XObject /Subtype /Image /Width $width /Height $height /ColorSpace /DeviceRGB " +
                    "/BitsPerComponent 8 /Filter /DCTDecode /Length ${id + 3} 0 R >>\nstream")
                val start = stream.channel.position()
                jpeg(page, stream)
                val length = stream.channel.position() - start
                check(length > 0)
                text("\nendstream\nendobj\n")
                obj("$length\nendobj")
            }
            val start = stream.channel.position()
            val count = offsets.size + 1
            text("xref\n0 $count\n0000000000 65535 f \n")
            offsets.forEach { text(String.format(Locale.ROOT, "%010d 00000 n \n", it)) }
            text("trailer\n<< /Size $count /Root 1 0 R >>\nstartxref\n$start\n%%EOF\n")
        }
    }
}
