package com.plata.darkroom.data

import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.GlobalHistogramBinarizer
import com.google.zxing.common.HybridBinarizer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.roundToInt
import kotlin.math.sin

class Ag47R2RecipeCodecTest {
    private val specDir = "/Users/tusun/.gemini/antigravity/brain/ba0c3e5e-1054-41ee-9a72-fc9c891889c4/scratch/ag47_r2_spec"

    private class ArgbImage(val width: Int, val height: Int, val pixels: IntArray)

    private fun vector1() = PlataRecipePayload(
        v = 2, n = "SELENIUM STREET", b = "street_400",
        h = -0.3f, s = 0.4f, g = 0.8f, r = 0.7f,
        f = "O2", t = "SELENIUM", c = "STD", m = "MAT"
    )

    private fun assertMatchesVector1(p: PlataRecipePayload) {
        assertEquals(2, p.v)
        assertEquals("street_400", p.b)
        assertEquals("O2", p.f)
        assertEquals("SELENIUM", p.t)
        assertEquals("STD", p.c)
        assertEquals("MAT", p.m)
        assertEquals(-0.3f, p.h, 0.01f)
        assertEquals(0.4f, p.s, 0.01f)
        assertEquals(0.8f, p.g, 0.01f)
        assertEquals(0.7f, p.r, 0.01f)
    }

    @Test
    fun goldenVectorsAndErrorCorrection() {
        data class Vec(
            val name: String,
            val payload: PlataRecipePayload,
            val payload8: String,
            val crc16: String,
            val core10: String,
            val masked10: String,
            val batch: String,
            val cw16: String,
            val trits82: String,
            val row0: String,
            val row1: String
        )

        val vectors = listOf(
            Vec(
                "V1_SELENIUM_STREET", vector1(),
                "2224102F363A3900", "0xAB10", "2224102F363A3900AB10", "BEBFE535E470175B9DBF",
                "Ag47-R2 · QTZY-ADF4-E0BN-Q7DZ", "BEBFE535E470175B9DBF89C0DDB26B66",
                "1120102211200002020122211001001121202202212102120110200001021010022102120220220212",
                "12121200002210012220220101200011020102201",
                "10021002212101011022112210001200212220222"
            ),
            Vec(
                "V2_INFRA_EXTREME",
                PlataRecipePayload(2, "INFRA 400", "infra_400", -5.0f, 5.0f, 3.2f, -2.5f, "R25", "WARM", "SPLIT", "OBSIDIAN"),
                "273B400064521900", "0xEF9A", "273B400064521900EF9A", "BBA0B51AB618375BD935",
                "Ag47-R2 · QEGB-A6NP-30VN-QP9N", "BBA0B51AB618375BD93595B550E4FCF2",
                "2120012000110211000102111121120211212000112012122221200102100022101220112021011211",
                "22020101000112101220121122200102112122011",
                "10100121012111221100102221012002020101121"
            ),
            Vec(
                "V3_NEUTRAL_MONO",
                PlataRecipePayload(2, "MONO 125", "mono_m", 0.0f, 0.0f, 0.0f, 0.0f, "OFF", "SILVER", "STD", "FULL"),
                "2000003232323200", "0x0B88", "20000032323232000B88", "BC9BF528E0781C5B3D27",
                "Ag47-R2 · QJDZ-AA70-F0E5-PF97", "BC9BF528E0781C5B3D278AC6CFF48EC6",
                "2120021011101022122212002120120212202011022210110110002002101002210222012200202222",
                "22011112121022101221021101020110202020222",
                "10201002222010222001220110002002122120022"
            )
        )

        for (v in vectors) {
            val enc = Ag47R2Codec.encode(v.payload)
            assertEquals(v.name, v.payload8, enc.payload8Hex())
            assertEquals(v.name, v.crc16, enc.crc16Hex())
            assertEquals(v.name, v.core10, enc.core10Hex())
            assertEquals(v.name, v.masked10, enc.masked10Hex())
            assertEquals(v.name, v.batch, enc.batchCode)
            assertEquals(v.name, v.cw16, enc.cw16Hex())
            assertEquals(v.name, v.trits82, enc.trits82String())
            assertEquals(v.name, v.row0, enc.row0String())
            assertEquals(v.name, v.row1, enc.row1String())

            val decT = Ag47R2Codec.decodeFromTrits82(enc.trits82)
            val decB = Ag47R2Codec.decodeBatchCode(enc.batchCode)
            assertNotNull(v.name, decT)
            assertEquals(v.name, decT, decB)

            // 3-byte arbitrary RS(16,10) corruption recovery
            val triples = listOf(Triple(0, 6, 14), Triple(1, 8, 15), Triple(2, 5, 11), Triple(10, 12, 15))
            for ((i0, i1, i2) in triples) {
                val cw = enc.cw16.copyOf()
                cw[i0] = ((cw[i0].toInt() and 0xFF) xor 0xA5).toByte()
                cw[i1] = ((cw[i1].toInt() and 0xFF) xor 0x5F).toByte()
                cw[i2] = ((cw[i2].toInt() and 0xFF) xor 0x3C).toByte()
                val rec = Ag47R2Codec.rsDecode16_10(cw)
                assertNotNull("${v.name} $i0,$i1,$i2", rec)
                assertTrue(enc.masked10.contentEquals(rec))
            }

            // OCR normalization
            val noisy = v.batch.replace('0', 'O').replace('1', 'l').lowercase()
            assertEquals(decB, RecipeShareCodec.decode(noisy))
            assertEquals(decB, RecipeShareCodec.decode("配文 $noisy #Ag47"))

            // 1-char typo MUST be rejected by CRC-16
            val tail = v.batch.substringAfterLast(" ")
            val badFirst = if (tail[0] == 'Z') 'Y' else 'Z'
            assertNull(Ag47R2Codec.decodeBatchCode("Ag47-R2 · $badFirst${tail.substring(1)}"))
        }
    }

    @Test
    fun goldenImagesLevel1Level2ZeroBarcodeAndStressSuite() {
        val names = listOf(
            "01_方案二_竖图_3比4.png",
            "02_方案二_方图_1比1.png",
            "03_方案二_横图_3比2.png"
        )
        val goldenImages = names.mapNotNull { fname ->
            val f = File(specDir, fname)
            if (f.exists()) fname to readImageViaJvm(f) else null
        }
        if (goldenImages.isEmpty()) return

        var jpegTotal = 0; var jpegPass = 0
        var rotTotal = 0; var rotPass = 0
        var colorTotal = 0; var colorPass = 0
        var occL1Total = 0; var occL1Pass = 0
        var occPipeTotal = 0; var occPipePass = 0
        var occ15PipeTotal = 0; var occ15PipePass = 0
        var tailL1Total = 0; var tailL1Pass = 0
        var ocrTotal = 0; var ocrPass = 0

        val bg = 0xFF121316.toInt()
        val smudgeWhite = 0xFFF5F5F5.toInt()

        for ((fname, img) in goldenImages) {
            // 1. Clean Level 1 decode
            val l1 = RecipeShareCodec.decodeFromPixelsWithLevel(img.width, img.height, img.pixels)
            assertNotNull("Level 1 failed on $fname", l1)
            assertEquals("Expected Level 1 on $fname", RecipeShareCodec.DecodeLevel.R2_OPTICAL_STRIP, l1!!.second)
            assertMatchesVector1(l1.first)

            // 2. Cropped-strip Level 2 offline OCR decode
            ocrTotal++
            val stripped = paintRect(img, 0, 1690, 1440, 112, bg)
            val l2 = RecipeShareCodec.decodeFromPixelsWithLevel(stripped.width, stripped.height, stripped.pixels)
            if (l2 != null && l2.second == RecipeShareCodec.DecodeLevel.R2_OFFLINE_OCR && l2.first.b == "street_400") {
                ocrPass++
                assertMatchesVector1(l2.first)
            } else {
                println("ANDROID OCR FAIL on $fname -> got=${l2?.second} ${l2?.first?.b}")
            }

            // 3. Zero standard barcode / QR detection via ZXing MultiFormatReader (ALL formats!)
            val src = RGBLuminanceSource(img.width, img.height, img.pixels)
            val hints = mapOf(DecodeHintType.TRY_HARDER to true, DecodeHintType.POSSIBLE_FORMATS to BarcodeFormat.entries)
            val hit = runCatching { MultiFormatReader().decode(BinaryBitmap(HybridBinarizer(src)), hints) }.getOrNull()
                ?: runCatching { MultiFormatReader().decode(BinaryBitmap(GlobalHistogramBinarizer(src)), hints) }.getOrNull()
            assertNull("ZXing unexpectedly detected barcode/QR on $fname: ${hit?.text}", hit)

            // 4. Stress: 720x960 + 3x JPEG Q=0.50
            jpegTotal++
            val j3 = recompressJpegViaJvm(resizeBilinear(img, 720, 960), 0.50f, 3)
            val rJ = RecipeShareCodec.decodeFromPixelsWithLevel(j3.width, j3.height, j3.pixels)
            if (rJ != null && rJ.second == RecipeShareCodec.DecodeLevel.R2_OPTICAL_STRIP && rJ.first.b == "street_400") jpegPass++
            else println("ANDROID STRESS FAIL [JPEG3x Q50] $fname")

            // 5. Stress: rotations -8, -4, +4, +8, 180
            for (deg in doubleArrayOf(-8.0, -4.0, 4.0, 8.0, 180.0)) {
                rotTotal++
                val rot = rotateBilinear(img, deg, bg)
                val rR = RecipeShareCodec.decodeFromPixelsWithLevel(rot.width, rot.height, rot.pixels)
                if (rR != null && rR.second == RecipeShareCodec.DecodeLevel.R2_OPTICAL_STRIP && rR.first.b == "street_400") rotPass++
                else println("ANDROID STRESS FAIL [ROT $deg] $fname")
            }

            // 6. Stress: +/-20% brightness & warm/cool tint
            for ((lbl, rm, gm, bm) in listOf(
                listOf("bright+20", 1.2, 1.2, 1.2),
                listOf("dark-20", 0.8, 0.8, 0.8),
                listOf("warm", 1.08, 1.0, 0.88),
                listOf("cool", 0.88, 1.0, 1.08)
            )) {
                colorTotal++
                val tinted = tint(img, rm as Double, gm as Double, bm as Double)
                val rC = RecipeShareCodec.decodeFromPixelsWithLevel(tinted.width, tinted.height, tinted.pixels)
                if (rC != null && rC.second == RecipeShareCodec.DecodeLevel.R2_OPTICAL_STRIP && rC.first.b == "street_400") colorPass++
                else println("ANDROID STRESS FAIL [COLOR $lbl] $fname")
            }

            // 7a. Stress: 10-cell contiguous smudge (5 cols x 2 rows) across 5 positions
            val colW = 1112.0 / 41.0
            for (startCol in intArrayOf(2, 10, 18, 26, 33)) {
                occL1Total++
                occPipeTotal++
                val ox = (164.0 + startCol * colW).roundToInt()
                val ow = (colW * 5.0).roundToInt()
                val occ = paintRect(img, ox, 1733, ow, 50, smudgeWhite)
                val rO = RecipeShareCodec.decodeFromPixelsWithLevel(occ.width, occ.height, occ.pixels)
                if (rO != null && rO.first.b == "street_400") {
                    occPipePass++
                    if (rO.second == RecipeShareCodec.DecodeLevel.R2_OPTICAL_STRIP) occL1Pass++
                } else println("ANDROID STRESS FAIL [OCC10 PIPE col=$startCol] $fname")
            }

            // 7b. Stress: 15-cell contiguous smudge (7 cols full height + 1 cell top row)
            for (startCol in intArrayOf(2, 10, 18, 26, 32)) {
                occ15PipeTotal++
                val ox = (164.0 + startCol * colW).roundToInt()
                val ow7 = (colW * 7.0).roundToInt()
                val ow1 = colW.roundToInt()
                val occ1 = paintRect(img, ox, 1733, ow7, 50, smudgeWhite)
                val occ2 = paintRect(occ1, ox + ow7, 1733, ow1, 25, smudgeWhite)
                val rO = RecipeShareCodec.decodeFromPixelsWithLevel(occ2.width, occ2.height, occ2.pixels)
                if (rO != null && rO.first.b == "street_400") occ15PipePass++
                else println("ANDROID STRESS FAIL [OCC15 PIPE col=$startCol] $fname")
            }

            // 7c. Low-order tail column smudge (cols 39..40 = 4 cells, inside RS(16,10) radius)
            tailL1Total++
            val tail = paintRect(img, (164.0 + 39.0 * colW).roundToInt(), 1733, (colW * 2.0).roundToInt(), 50, smudgeWhite)
            val rT = RecipeShareCodec.decodeFromPixelsWithLevel(tail.width, tail.height, tail.pixels)
            if (rT != null && rT.second == RecipeShareCodec.DecodeLevel.R2_OPTICAL_STRIP && rT.first.b == "street_400") tailL1Pass++
            else println("ANDROID STRESS FAIL [TAIL_RS cols 39..40] $fname")
        }

        println("AG47-R2 ANDROID SUMMARY | L2 OCR: $ocrPass/$ocrTotal | JPEG3x@720: $jpegPass/$jpegTotal | ROT(±8,180): $rotPass/$rotTotal | COLOR(±20%,warm/cool): $colorPass/$colorTotal | OCC10(L1-only): $occL1Pass/$occL1Total | OCC10(L1+L2): $occPipePass/$occPipeTotal | OCC15(L1+L2): $occ15PipePass/$occ15PipeTotal | TAIL_RS(L1): $tailL1Pass/$tailL1Total")
        assertEquals("Level 2 offline OCR must pass on all 3 golden images", ocrTotal, ocrPass)
        assertEquals("All 3 golden images must survive 720x960 3x JPEG Q=50", jpegTotal, jpegPass)
        assertEquals("All rotations must pass", rotTotal, rotPass)
        assertEquals("All color/brightness shifts must pass", colorTotal, colorPass)
        assertEquals("All 10-cell smudges must recover via L1->L2 pipeline", occPipeTotal, occPipePass)
        assertEquals("All 15-cell smudges must recover via L1->L2 pipeline", occ15PipeTotal, occ15PipePass)
        assertEquals("Low-order tail smudge (cols 39-40) must recover via L1 RS(16,10)", tailL1Total, tailL1Pass)
    }

    // MARK: - Reflection-based Host JDK ImageIO Helpers (Android unit test classpath omits java.awt stubs)

    private fun readImageViaJvm(file: File): ArgbImage {
        val imageIO = Class.forName("javax.imageio.ImageIO")
        val buf = imageIO.getMethod("read", File::class.java).invoke(null, file)
            ?: error("ImageIO.read returned null for ${file.path}")
        return bufferedToArgb(buf)
    }

    private fun bufferedToArgb(buf: Any): ArgbImage {
        val cls = buf.javaClass
        val w = cls.getMethod("getWidth").invoke(buf) as Int
        val h = cls.getMethod("getHeight").invoke(buf) as Int
        val out = IntArray(w * h)
        cls.getMethod(
            "getRGB",
            Int::class.javaPrimitiveType, Int::class.javaPrimitiveType,
            Int::class.javaPrimitiveType, Int::class.javaPrimitiveType,
            IntArray::class.java, Int::class.javaPrimitiveType, Int::class.javaPrimitiveType
        ).invoke(buf, 0, 0, w, h, out, 0, w)
        return ArgbImage(w, h, out)
    }

    private fun recompressJpegViaJvm(src: ArgbImage, quality: Float, rounds: Int): ArgbImage {
        val bufCls = Class.forName("java.awt.image.BufferedImage")
        val renderedCls = Class.forName("java.awt.image.RenderedImage")
        val imageIO = Class.forName("javax.imageio.ImageIO")
        val writeParamCls = Class.forName("javax.imageio.ImageWriteParam")
        val iioImageCls = Class.forName("javax.imageio.IIOImage")
        val modeExplicit = writeParamCls.getField("MODE_EXPLICIT").getInt(null)
        val typeIntRgb = bufCls.getField("TYPE_INT_RGB").getInt(null)

        var cur = src
        repeat(rounds) {
            val buf = bufCls.getConstructor(
                Int::class.javaPrimitiveType, Int::class.javaPrimitiveType, Int::class.javaPrimitiveType
            ).newInstance(cur.width, cur.height, typeIntRgb)
            bufCls.getMethod(
                "setRGB",
                Int::class.javaPrimitiveType, Int::class.javaPrimitiveType,
                Int::class.javaPrimitiveType, Int::class.javaPrimitiveType,
                IntArray::class.java, Int::class.javaPrimitiveType, Int::class.javaPrimitiveType
            ).invoke(buf, 0, 0, cur.width, cur.height, cur.pixels, 0, cur.width)

            val baos = ByteArrayOutputStream()
            val ios = imageIO.getMethod("createImageOutputStream", Any::class.java).invoke(null, baos)
            val iosCls = Class.forName("javax.imageio.stream.ImageOutputStream")
            val writerCls = Class.forName("javax.imageio.ImageWriter")
            val writers = imageIO.getMethod("getImageWritersByFormatName", String::class.java).invoke(null, "jpeg") as Iterator<*>
            val writer = writers.next()!!
            writerCls.getMethod("setOutput", Any::class.java).invoke(writer, ios)
            val param = writerCls.getMethod("getDefaultWriteParam").invoke(writer)
            param.javaClass.getMethod("setCompressionMode", Int::class.javaPrimitiveType).invoke(param, modeExplicit)
            param.javaClass.getMethod("setCompressionQuality", Float::class.javaPrimitiveType).invoke(param, quality)
            val iio = iioImageCls.getConstructor(renderedCls, List::class.java, Class.forName("javax.imageio.metadata.IIOMetadata"))
                .newInstance(buf, null, null)
            writerCls.getMethod("write", Class.forName("javax.imageio.metadata.IIOMetadata"), iioImageCls, writeParamCls)
                .invoke(writer, null, iio, param)
            iosCls.getMethod("close").invoke(ios)
            writerCls.getMethod("dispose").invoke(writer)

            val nextBuf = imageIO.getMethod("read", java.io.InputStream::class.java)
                .invoke(null, ByteArrayInputStream(baos.toByteArray()))!!
            cur = bufferedToArgb(nextBuf)
        }
        return cur
    }

    // MARK: - Pure Kotlin Pixel Transforms

    private fun paintRect(src: ArgbImage, x: Int, y: Int, w: Int, h: Int, color: Int): ArgbImage {
        val out = src.pixels.copyOf()
        val x0 = x.coerceIn(0, src.width)
        val x1 = (x + w).coerceIn(0, src.width)
        val y0 = y.coerceIn(0, src.height)
        val y1 = (y + h).coerceIn(0, src.height)
        for (yy in y0 until y1) {
            val row = yy * src.width
            for (xx in x0 until x1) {
                out[row + xx] = color
            }
        }
        return ArgbImage(src.width, src.height, out)
    }

    private fun resizeBilinear(src: ArgbImage, dstW: Int, dstH: Int): ArgbImage {
        val out = IntArray(dstW * dstH)
        val sx = (src.width - 1).toDouble() / (dstW - 1).coerceAtLeast(1)
        val sy = (src.height - 1).toDouble() / (dstH - 1).coerceAtLeast(1)
        for (y in 0 until dstH) {
            val fy = y * sy
            val y0 = floor(fy).toInt().coerceIn(0, src.height - 1)
            val y1 = (y0 + 1).coerceAtMost(src.height - 1)
            val wy = fy - y0
            for (x in 0 until dstW) {
                val fx = x * sx
                val x0 = floor(fx).toInt().coerceIn(0, src.width - 1)
                val x1 = (x0 + 1).coerceAtMost(src.width - 1)
                val wx = fx - x0
                out[y * dstW + x] = bilerp(src.pixels[y0 * src.width + x0], src.pixels[y0 * src.width + x1], src.pixels[y1 * src.width + x0], src.pixels[y1 * src.width + x1], wx, wy)
            }
        }
        return ArgbImage(dstW, dstH, out)
    }

    private fun rotateBilinear(src: ArgbImage, degrees: Double, bg: Int): ArgbImage {
        val w = src.width
        val h = src.height
        val out = IntArray(w * h)
        val rad = -Math.toRadians(degrees)
        val c = cos(rad)
        val s = sin(rad)
        val cx = w * 0.5
        val cy = h * 0.5
        for (y in 0 until h) {
            val dy = y - cy
            for (x in 0 until w) {
                val dx = x - cx
                val fx = dx * c - dy * s + cx
                val fy = dx * s + dy * c + cy
                if (fx < 0.0 || fy < 0.0 || fx > w - 1 || fy > h - 1) {
                    out[y * w + x] = bg
                } else {
                    val x0 = floor(fx).toInt()
                    val y0 = floor(fy).toInt()
                    val x1 = (x0 + 1).coerceAtMost(w - 1)
                    val y1 = (y0 + 1).coerceAtMost(h - 1)
                    out[y * w + x] = bilerp(src.pixels[y0 * w + x0], src.pixels[y0 * w + x1], src.pixels[y1 * w + x0], src.pixels[y1 * w + x1], fx - x0, fy - y0)
                }
            }
        }
        return ArgbImage(w, h, out)
    }

    private fun bilerp(p00: Int, p10: Int, p01: Int, p11: Int, wx: Double, wy: Double): Int {
        val iwx = 1.0 - wx; val iwy = 1.0 - wy
        val r = (((p00 ushr 16) and 0xFF) * iwx + ((p10 ushr 16) and 0xFF) * wx) * iwy +
            (((p01 ushr 16) and 0xFF) * iwx + ((p11 ushr 16) and 0xFF) * wx) * wy
        val g = (((p00 ushr 8) and 0xFF) * iwx + ((p10 ushr 8) and 0xFF) * wx) * iwy +
            (((p01 ushr 8) and 0xFF) * iwx + ((p11 ushr 8) and 0xFF) * wx) * wy
        val b = ((p00 and 0xFF) * iwx + (p10 and 0xFF) * wx) * iwy +
            ((p01 and 0xFF) * iwx + (p11 and 0xFF) * wx) * wy
        return (0xFF shl 24) or (r.roundToInt().coerceIn(0, 255) shl 16) or
            (g.roundToInt().coerceIn(0, 255) shl 8) or b.roundToInt().coerceIn(0, 255)
    }

    private fun tint(src: ArgbImage, rMul: Double, gMul: Double, bMul: Double): ArgbImage {
        val out = IntArray(src.pixels.size)
        for (i in src.pixels.indices) {
            val p = src.pixels[i]
            val r = (((p ushr 16) and 0xFF) * rMul).roundToInt().coerceIn(0, 255)
            val g = (((p ushr 8) and 0xFF) * gMul).roundToInt().coerceIn(0, 255)
            val b = ((p and 0xFF) * bMul).roundToInt().coerceIn(0, 255)
            out[i] = (0xFF shl 24) or (r shl 16) or (g shl 8) or b
        }
        return ArgbImage(src.width, src.height, out)
    }
}
