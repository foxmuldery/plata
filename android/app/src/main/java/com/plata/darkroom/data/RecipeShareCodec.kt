package com.plata.darkroom.data

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.EncodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.GlobalHistogramBinarizer
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import com.plata.darkroom.model.BuiltInFilms
import com.plata.darkroom.model.DarkroomChemistryMode
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintMatStyle
import com.plata.darkroom.model.SensitometryMath
import java.util.Base64
import java.util.Locale
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt

/**
 * Compact cross-platform film recipe payload wire-compatible with Ag47 iOS:
 * - Ag47-R2 (default): 8-byte binary + CRC-16 + XOR + RS(16,10) 2x41 optical tritone strip & `Ag47-R2 · XXXX-XXXX-XXXX-XXXX` batch code
 * - Ag47-R1 / PLATA-R1 / PLATA1 (legacy decode): QR PNG, `Ag47-R1:...` short codes, and `plata://recipe?d=...` / `ag47://recipe?d=...`.
 */
data class PlataRecipePayload(
    val v: Int = 1,
    val n: String,
    val b: String,
    val h: Float,
    val s: Float,
    val g: Float,
    val r: Float,
    val f: String,
    val t: String,
    val c: String,
    val m: String
) {
    fun resolvedBaseStock(): FilmRecipe =
        BuiltInFilms.findByIdIncludingLegacy(b) ?: BuiltInFilms.STREET_400

    fun resolvedFilter(): OpticalColorFilter =
        OpticalColorFilter.entries.firstOrNull { it.code.equals(f, ignoreCase = true) } ?: OpticalColorFilter.OFF

    fun resolvedToning(): PaperTone =
        PaperTone.entries.firstOrNull { it.code.equals(t, ignoreCase = true) } ?: PaperTone.SILVER

    fun resolvedChemistry(): DarkroomChemistryMode =
        DarkroomChemistryMode.entries.firstOrNull { it.code.equals(c, ignoreCase = true) } ?: DarkroomChemistryMode.STANDARD

    fun resolvedMatStyle(): PrintMatStyle = when (m.uppercase(Locale.US)) {
        "MAT", "卡纸", "画廊白卡" -> PrintMatStyle.MUSEUM_MAT
        "CARRIER", "黑框", "手工锉边" -> PrintMatStyle.FILED_CARRIER
        "FILMSTRIP", "135 齿孔" -> PrintMatStyle.FILM_STRIP
        "OBSIDIAN", "暗房黑卡" -> PrintMatStyle.OBSIDIAN_MAT
        "DOUBLERULE", "典藏双线" -> PrintMatStyle.DOUBLE_RULE
        "INSTANT", "拍立得" -> PrintMatStyle.INSTANT_PLATE
        else -> PrintMatStyle.FULL_BLEED
    }

    fun displayTitle(): String = n.ifBlank { "${resolvedBaseStock().name} LAB" }

    fun toDarkroomParams(): DarkroomParams {
        val base = resolvedBaseStock()
        val mat = resolvedMatStyle()
        return DarkroomParams.fromRecipe(
            recipe = base,
            activeFilter = resolvedFilter()
        ).copy(
            highlights = h.coerceIn(-5f, 5f),
            shadows = s.coerceIn(-5f, 5f),
            grade = g.coerceIn(-5f, 5f),
            grain = r.coerceIn(-5f, 5f),
            paperTone = resolvedToning(),
            chemistryMode = resolvedChemistry(),
            matStyle = mat,
            paperBorder = (mat != PrintMatStyle.FULL_BLEED)
        )
    }

    companion object {
        const val CODE_PREFIX = "Ag47-R1:"
        const val URL_PREFIX = "plata://recipe?d="

        fun inferBaseStockId(params: DarkroomParams): String {
            if (params.spectralProfileIndex == -2) return BuiltInFilms.INFRA_400.id
            var bestId = BuiltInFilms.STREET_400.id
            var bestScore = Float.MAX_VALUE
            for (stock in BuiltInFilms.ALL) {
                val score = abs(stock.filmWeightR - params.filmWeightR) * 2.0f +
                    abs(stock.filmWeightG - params.filmWeightG) * 2.0f +
                    abs(stock.filmWeightB - params.filmWeightB) * 2.0f +
                    abs(stock.grainStrength - params.grainStrength) * 8.0f +
                    abs(stock.grainMorphology - params.grainMorphology) +
                    abs(stock.baseContrast - params.baseContrast) * 0.6f +
                    abs(stock.halationGlow - params.halationGlow) * 1.2f
                if (score < bestScore) {
                    bestScore = score
                    bestId = stock.id
                }
            }
            return bestId
        }

        fun fromParams(name: String, baseStockId: String, params: DarkroomParams): PlataRecipePayload {
            val validBase = if (BuiltInFilms.ALL.any { it.id == baseStockId }) {
                baseStockId
            } else {
                inferBaseStockId(params)
            }
            fun round1(v: Float): Float = (v.coerceIn(-5f, 5f) * 10f).roundToInt() / 10f
            val matCode = when (params.effectiveMatStyle) {
                PrintMatStyle.FULL_BLEED -> "FULL"
                PrintMatStyle.MUSEUM_MAT -> "MAT"
                PrintMatStyle.FILED_CARRIER -> "CARRIER"
                PrintMatStyle.FILM_STRIP -> "FILMSTRIP"
                PrintMatStyle.OBSIDIAN_MAT -> "OBSIDIAN"
                PrintMatStyle.DOUBLE_RULE -> "DOUBLERULE"
                PrintMatStyle.INSTANT_PLATE -> "INSTANT"
            }
            return PlataRecipePayload(
                v = 1,
                n = name.trim().take(18),
                b = validBase,
                h = round1(params.highlights),
                s = round1(params.shadows),
                g = round1(params.grade),
                r = round1(params.grain),
                f = params.colorFilter.code,
                t = params.paperTone.code,
                c = params.chemistryMode.code,
                m = matCode
            )
        }
    }
}

/**
 * Pure-Kotlin Ag47-R2 Non-QR Optical Strip & Batch Cipher Protocol (Spec v1.1).
 * Zero third-party ML/native dependencies so APK stays lean (~16.5 MB) and JVM tests run directly.
 */
object Ag47R2Codec {
    val STOCKS = listOf(
        "mono_m",      // 0
        "street_hc",   // 1
        "street_400",  // 2
        "instant_600", // 3
        "frost_100",   // 4
        "cine_250",    // 5
        "grit_3200",   // 6
        "infra_400"    // 7
    )
    val FILTERS = listOf("OFF", "Y2", "O2", "R25", "G11", "BM", "ST")
    val TONINGS = listOf("SILVER", "SELENIUM", "WARM")
    val CHEMISTRIES = listOf("STD", "2-BATH", "2-TRAY", "SPLIT")
    val MATS = listOf("FULL", "MAT", "CARRIER", "FILMSTRIP", "OBSIDIAN", "DOUBLERULE", "INSTANT")

    /** First 10 bytes of SHA256("Ag47-R2-CIPHER-KEY-V1") */
    val KEY_MASK = byteArrayOf(
        0x9C.toByte(), 0x9B.toByte(), 0xF5.toByte(), 0x1A, 0xD2.toByte(),
        0x4A, 0x2E, 0x5B, 0x36, 0xAF.toByte()
    )

    private const val CROCKFORD = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
    private val CROCKFORD_MAP: Map<Char, Int> = buildMap {
        CROCKFORD.forEachIndexed { idx, ch -> put(ch, idx) }
        put('O', 0)
        put('I', 1)
        put('L', 1)
    }

    private val GF_EXP = IntArray(512)
    private val GF_LOG = IntArray(256)
    private val RS_GEN6: IntArray

    init {
        var x = 1
        for (i in 0 until 255) {
            GF_EXP[i] = x
            GF_LOG[x] = i
            x = x shl 1
            if ((x and 0x100) != 0) x = x xor 0x11D
        }
        for (i in 255 until 512) GF_EXP[i] = GF_EXP[i - 255]

        var g = intArrayOf(1)
        for (i in 0 until 6) g = gfPolyMul(g, intArrayOf(1, GF_EXP[i]))
        RS_GEN6 = g
    }

    data class EncodedPacket(
        val payload8: ByteArray,
        val crc16: Int,
        val core10: ByteArray,
        val masked10: ByteArray,
        val batchCode: String,
        val cw16: ByteArray,
        val trits82: ByteArray,
        val row0: ByteArray,
        val row1: ByteArray
    ) {
        fun payload8Hex(): String = payload8.toHex()
        fun crc16Hex(): String = String.format(Locale.US, "0x%04X", crc16)
        fun core10Hex(): String = core10.toHex()
        fun masked10Hex(): String = masked10.toHex()
        fun cw16Hex(): String = cw16.toHex()
        fun trits82String(): String = buildString(82) { trits82.forEach { append(it.toInt()) } }
        fun row0String(): String = buildString(41) { row0.forEach { append(it.toInt()) } }
        fun row1String(): String = buildString(41) { row1.forEach { append(it.toInt()) } }
        private fun ByteArray.toHex(): String = joinToString("") { String.format(Locale.US, "%02X", it.toInt() and 0xFF) }
    }

    fun quantize10(value: Float): Byte {
        val q = ((value.toDouble() + 5.0) * 10.0).roundToInt().coerceIn(0, 100)
        return q.toByte()
    }

    fun crc16CCITTFalse(data: ByteArray): Int {
        var crc = 0xFFFF
        for (b in data) {
            crc = crc xor ((b.toInt() and 0xFF) shl 8)
            for (bit in 0 until 8) {
                crc = if ((crc and 0x8000) != 0) ((crc shl 1) xor 0x1021) and 0xFFFF
                else (crc shl 1) and 0xFFFF
            }
        }
        return crc
    }

    private fun gfMul(a: Int, b: Int): Int {
        if (a == 0 || b == 0) return 0
        return GF_EXP[GF_LOG[a] + GF_LOG[b]]
    }

    private fun gfDiv(a: Int, b: Int): Int {
        require(b != 0)
        if (a == 0) return 0
        return GF_EXP[(GF_LOG[a] - GF_LOG[b] + 255) % 255]
    }

    private fun gfPolyMul(p: IntArray, q: IntArray): IntArray {
        val r = IntArray(p.size + q.size - 1)
        for (i in p.indices) {
            for (j in q.indices) {
                r[i + j] = r[i + j] xor gfMul(p[i], q[j])
            }
        }
        return r
    }

    private fun polyEval(poly: IntArray, x: Int): Int {
        var y = 0
        for (c in poly) y = gfMul(y, x) xor c
        return y
    }

    private fun polyScale(p: IntArray, x: Int): IntArray = IntArray(p.size) { gfMul(p[it], x) }

    private fun polyAdd(p: IntArray, q: IntArray): IntArray {
        val n = max(p.size, q.size)
        val r = IntArray(n)
        for (i in p.indices) r[n - p.size + i] = r[n - p.size + i] xor p[i]
        for (i in q.indices) r[n - q.size + i] = r[n - q.size + i] xor q[i]
        return r
    }

    fun rsEncode16_10(msg10: ByteArray): ByteArray {
        require(msg10.size == 10)
        val buf = IntArray(16)
        for (i in 0 until 10) buf[i] = msg10[i].toInt() and 0xFF
        for (i in 0 until 10) {
            val coef = buf[i]
            if (coef != 0) {
                for (j in 1 until RS_GEN6.size) {
                    buf[i + j] = buf[i + j] xor gfMul(RS_GEN6[j], coef)
                }
            }
        }
        return ByteArray(16) { i -> if (i < 10) msg10[i] else buf[i].toByte() }
    }

    fun rsDecode16_10(cw16: ByteArray): ByteArray? {
        if (cw16.size != 16) return null
        val nsym = 6
        val msg = IntArray(16) { cw16[it].toInt() and 0xFF }
        val synd = IntArray(nsym) { polyEval(msg, GF_EXP[it]) }
        if (synd.maxOrNull() == 0) return ByteArray(10) { msg[it].toByte() }

        var errLoc = intArrayOf(1)
        var oldLoc = intArrayOf(1)
        for (i in 0 until nsym) {
            var delta = synd[i]
            for (j in 1 until errLoc.size) {
                delta = delta xor gfMul(errLoc[errLoc.size - 1 - j], synd[i - j])
            }
            oldLoc = oldLoc + 0
            if (delta != 0) {
                if (oldLoc.size > errLoc.size) {
                    val newLoc = polyScale(oldLoc, delta)
                    oldLoc = polyScale(errLoc, gfDiv(1, delta))
                    errLoc = newLoc
                }
                errLoc = polyAdd(errLoc, polyScale(oldLoc, delta))
            }
        }

        var start = 0
        while (start < errLoc.size - 1 && errLoc[start] == 0) start++
        errLoc = errLoc.copyOfRange(start, errLoc.size)
        val numErrs = errLoc.size - 1
        if (numErrs <= 0 || numErrs * 2 > nsym) return null

        val errPos = mutableListOf<Int>()
        for (pos in msg.indices) {
            val power = msg.size - 1 - pos
            val xInv = if (power == 0) 1 else GF_EXP[(255 - power) % 255]
            if (polyEval(errLoc, xInv) == 0) errPos.add(pos)
        }
        if (errPos.size != numErrs) return null

        val lamAsc = errLoc.reversedArray()
        val omegaAsc = IntArray(nsym)
        for (i in 0 until nsym) {
            for (j in lamAsc.indices) {
                if (i + j < nsym) omegaAsc[i + j] = omegaAsc[i + j] xor gfMul(synd[i], lamAsc[j])
            }
        }

        for (pos in errPos) {
            val power = msg.size - 1 - pos
            val xInv = if (power == 0) 1 else GF_EXP[(255 - power) % 255]
            var num = 0
            var xp = 1
            for (c in omegaAsc) {
                num = num xor gfMul(c, xp)
                xp = gfMul(xp, xInv)
            }
            var den = 0
            var j = 1
            while (j < lamAsc.size) {
                val xj = GF_EXP[((j - 1) * ((255 - power) % 255)) % 255]
                den = den xor gfMul(lamAsc[j], xj)
                j += 2
            }
            if (den == 0) return null
            val xk = GF_EXP[power % 255]
            val mag = gfMul(xk, gfDiv(num, den))
            msg[pos] = msg[pos] xor mag
        }

        for (i in 0 until nsym) {
            if (polyEval(msg, GF_EXP[i]) != 0) return null
        }
        return ByteArray(10) { msg[it].toByte() }
    }

    fun encodeCrockford10(data: ByteArray): String {
        require(data.size == 10)
        var hi = 0UL
        for (i in 0 until 8) hi = (hi shl 8) or (data[i].toInt() and 0xFF).toULong()
        val lo = (((data[8].toInt() and 0xFF) shl 8) or (data[9].toInt() and 0xFF)).toULong()
        val sb = StringBuilder(16)
        for (idx in 0 until 16) {
            val shift = 75 - idx * 5
            val fiveBits = when {
                shift >= 16 -> ((hi shr (shift - 16)) and 0x1FUL).toInt()
                shift <= 11 -> ((lo shr shift) and 0x1FUL).toInt()
                else -> (((hi and 0x0FUL) shl 1) or ((lo shr 15) and 0x01UL)).toInt() and 0x1F
            }
            sb.append(CROCKFORD[fiveBits])
        }
        val s = sb.toString()
        return "${s.substring(0, 4)}-${s.substring(4, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}"
    }

    fun decodeCrockford10(text: String): ByteArray? {
        val sb = StringBuilder(text.length)
        for (ch in text.uppercase(Locale.US)) {
            if (ch !in "- \t\n\r_·.:•") sb.append(ch)
        }
        var cleaned = sb.toString()
        if (cleaned.startsWith("AG47R2")) cleaned = cleaned.substring(6)
        if (cleaned.length != 16) return null
        var hi = 0UL
        var lo = 0UL
        for (ch in cleaned) {
            val v = CROCKFORD_MAP[ch] ?: return null
            val carry = (lo shr 11) and 0x1FUL
            hi = (hi shl 5) or carry
            lo = ((lo shl 5) or v.toULong()) and 0xFFFFUL
        }
        val out = ByteArray(10)
        for (i in 0 until 8) out[i] = ((hi shr ((7 - i) * 8)) and 0xFFUL).toByte()
        out[8] = ((lo shr 8) and 0xFFUL).toByte()
        out[9] = (lo and 0xFFUL).toByte()
        return out
    }

    fun cw16ToTrits82(cw16: ByteArray): ByteArray {
        require(cw16.size == 16)
        val num = IntArray(16) { cw16[it].toInt() and 0xFF }
        val trits = ByteArray(82)
        var sum = 0
        for (i in 80 downTo 0) {
            var rem = 0
            for (k in 0 until 16) {
                val cur = (rem shl 8) or num[k]
                num[k] = cur / 3
                rem = cur % 3
            }
            trits[i + 1] = rem.toByte()
            sum += rem
        }
        trits[0] = (sum % 3).toByte()
        return trits
    }

    fun trits82ToCw16(trits82: ByteArray): ByteArray? {
        if (trits82.size != 82) return null
        val num = IntArray(16)
        for (idx in 1 until 82) {
            val t = trits82[idx].toInt()
            if (t !in 0..2) return null
            var carry = t
            for (k in 15 downTo 0) {
                val cur = num[k] * 3 + carry
                num[k] = cur and 0xFF
                carry = cur shr 8
            }
            if (carry != 0) return null
        }
        return ByteArray(16) { num[it].toByte() }
    }

    fun encode(payload: PlataRecipePayload): EncodedPacket {
        val stockIdx = STOCKS.indexOf(payload.resolvedBaseStock().id).takeIf { it >= 0 } ?: 2
        val filterIdx = FILTERS.indexOf(payload.resolvedFilter().code).takeIf { it >= 0 } ?: 0
        val toningIdx = TONINGS.indexOf(payload.resolvedToning().code).takeIf { it >= 0 } ?: 0
        val chemIdx = CHEMISTRIES.indexOf(payload.resolvedChemistry().code).takeIf { it >= 0 } ?: 0
        val matCode = when (payload.resolvedMatStyle()) {
            PrintMatStyle.FULL_BLEED -> "FULL"
            PrintMatStyle.MUSEUM_MAT -> "MAT"
            PrintMatStyle.FILED_CARRIER -> "CARRIER"
            PrintMatStyle.FILM_STRIP -> "FILMSTRIP"
            PrintMatStyle.OBSIDIAN_MAT -> "OBSIDIAN"
            PrintMatStyle.DOUBLE_RULE -> "DOUBLERULE"
            PrintMatStyle.INSTANT_PLATE -> "INSTANT"
        }
        val matIdx = MATS.indexOf(matCode).takeIf { it >= 0 } ?: 0

        val b0 = ((0x2 shl 4) or (stockIdx and 0x0F)).toByte()
        val b1 = (((filterIdx and 0x0F) shl 4) or ((toningIdx and 0x03) shl 2) or (chemIdx and 0x03)).toByte()
        val b2 = ((matIdx and 0x0F) shl 4).toByte()
        val payload8 = byteArrayOf(
            b0, b1, b2,
            quantize10(payload.h),
            quantize10(payload.s),
            quantize10(payload.g),
            quantize10(payload.r),
            0x00
        )
        val crc = crc16CCITTFalse(payload8)
        val core10 = ByteArray(10) { i ->
            when (i) {
                8 -> ((crc shr 8) and 0xFF).toByte()
                9 -> (crc and 0xFF).toByte()
                else -> payload8[i]
            }
        }
        val masked10 = ByteArray(10) { i -> ((core10[i].toInt() and 0xFF) xor (KEY_MASK[i].toInt() and 0xFF)).toByte() }
        val batchCode = "Ag47-R2 · ${encodeCrockford10(masked10)}"
        val cw16 = rsEncode16_10(masked10)
        val trits82 = cw16ToTrits82(cw16)
        val row0 = ByteArray(41) { c -> trits82[c * 2] }
        val row1 = ByteArray(41) { c -> trits82[c * 2 + 1] }
        return EncodedPacket(payload8, crc, core10, masked10, batchCode, cw16, trits82, row0, row1)
    }

    fun encodeBatchCode(payload: PlataRecipePayload): String = encode(payload).batchCode

    fun unpackMasked10(masked10: ByteArray): PlataRecipePayload? {
        if (masked10.size != 10) return null
        val core10 = ByteArray(10) { i -> ((masked10[i].toInt() and 0xFF) xor (KEY_MASK[i].toInt() and 0xFF)).toByte() }
        val payload8 = core10.copyOfRange(0, 8)
        val expectedCrc = ((core10[8].toInt() and 0xFF) shl 8) or (core10[9].toInt() and 0xFF)
        if (crc16CCITTFalse(payload8) != expectedCrc) return null

        val b0 = payload8[0].toInt() and 0xFF
        val b1 = payload8[1].toInt() and 0xFF
        val b2 = payload8[2].toInt() and 0xFF
        if ((b0 shr 4) != 2) return null

        val stockIdx = b0 and 0x0F
        val filterIdx = b1 shr 4
        val toningIdx = (b1 shr 2) and 0x03
        val chemIdx = b1 and 0x03
        val matIdx = b2 shr 4
        if (stockIdx !in STOCKS.indices || filterIdx !in FILTERS.indices ||
            toningIdx !in TONINGS.indices || chemIdx !in CHEMISTRIES.indices ||
            matIdx !in MATS.indices
        ) return null

        val qH = payload8[3].toInt() and 0xFF
        val qS = payload8[4].toInt() and 0xFF
        val qG = payload8[5].toInt() and 0xFF
        val qR = payload8[6].toInt() and 0xFF
        if (qH > 100 || qS > 100 || qG > 100 || qR > 100) return null

        val stockId = STOCKS[stockIdx]
        val filterCode = FILTERS[filterIdx]
        val stockCode = BuiltInFilms.findByIdIncludingLegacy(stockId)?.name ?: stockId.uppercase(Locale.US)
        val defaultName = if (filterCode == "OFF") "$stockCode LAB" else "$stockCode · $filterCode"

        return PlataRecipePayload(
            v = 2,
            n = defaultName,
            b = stockId,
            h = (qH - 50) / 10f,
            s = (qS - 50) / 10f,
            g = (qG - 50) / 10f,
            r = (qR - 50) / 10f,
            f = filterCode,
            t = TONINGS[toningIdx],
            c = CHEMISTRIES[chemIdx],
            m = MATS[matIdx]
        )
    }

    fun decodeFromTrits82(trits82: ByteArray): PlataRecipePayload? {
        val cw16 = trits82ToCw16(trits82) ?: return null
        val masked10 = rsDecode16_10(cw16) ?: return null
        return unpackMasked10(masked10)
    }

    private val prefixRegex = Regex("""(?:Ag47[-\s]?R2)[\s·:.\-•]*([0-9A-Za-z][0-9A-Za-z\-\s]{14,24}[0-9A-Za-z])""", RegexOption.IGNORE_CASE)
    private val bareRegex = Regex("""\b([0-9A-Za-z]{4}[-\s][0-9A-Za-z]{4}[-\s][0-9A-Za-z]{4}[-\s][0-9A-Za-z]{4})\b""")

    fun decodeBatchCode(rawText: String): PlataRecipePayload? {
        decodeCrockford10(rawText)?.let { unpackMasked10(it)?.let { p -> return p } }
        prefixRegex.findAll(rawText).forEach { m ->
            decodeCrockford10(m.groupValues[1])?.let { unpackMasked10(it)?.let { p -> return p } }
        }
        bareRegex.findAll(rawText).forEach { m ->
            decodeCrockford10(m.groupValues[1])?.let { unpackMasked10(it)?.let { p -> return p } }
        }
        return null
    }

    // MARK: - Level 1: 2x41 Tritone Optical Strip Decoder (Pure IntArray ARGB, JVM-Testable)

    private fun lumaBilinear(w: Int, h: Int, argb: IntArray, x: Double, y: Double): Double {
        val cx = x.coerceIn(0.0, (w - 1).toDouble())
        val cy = y.coerceIn(0.0, (h - 1).toDouble())
        val x0 = floor(cx).toInt()
        val y0 = floor(cy).toInt()
        val x1 = min(x0 + 1, w - 1)
        val y1 = min(y0 + 1, h - 1)
        val fx = cx - x0
        val fy = cy - y0
        fun lumaAt(px: Int, py: Int): Double {
            val p = argb[py * w + px]
            val r = (p ushr 16) and 0xFF
            val g = (p ushr 8) and 0xFF
            val b = p and 0xFF
            return 0.299 * r + 0.587 * g + 0.114 * b
        }
        val l00 = lumaAt(x0, y0)
        val l10 = lumaAt(x1, y0)
        val l01 = lumaAt(x0, y1)
        val l11 = lumaAt(x1, y1)
        return (l00 * (1 - fx) + l10 * fx) * (1 - fy) + (l01 * (1 - fx) + l11 * fx) * fy
    }

    private fun medianLumaPatch(
        w: Int, h: Int, argb: IntArray,
        cx: Double, cy: Double, ux: Double, uy: Double, vx: Double, vy: Double,
        halfU: Double, halfV: Double
    ): Double {
        val vals = DoubleArray(25)
        var k = 0
        for (iv in -2..2) {
            val dv = (iv / 2.0) * halfV
            for (iu in -2..2) {
                val du = (iu / 2.0) * halfU
                vals[k++] = lumaBilinear(w, h, argb, cx + du * ux + dv * vx, cy + du * uy + dv * vy)
            }
        }
        vals.sort()
        return vals[12]
    }

    private data class RedBlob(val cx: Double, val cy: Double, val area: Int, val fillRatio: Double)
    private data class CandidatePair(val left: RedBlob, val right: RedBlob, val flipped180: Boolean, val score: Double)

    private fun findRedPilotBlobs(w: Int, h: Int, argb: IntArray, yMin: Int, yMax: Int, minRedDelta: Int, minR: Int): List<RedBlob> {
        val roiH = (yMax - yMin).coerceAtLeast(0)
        if (roiH <= 4) return emptyList()
        val mask = BooleanArray(w * roiH)
        for (y in yMin until yMax) {
            val rowOff = y * w
            val mOff = (y - yMin) * w
            for (x in 0 until w) {
                val p = argb[rowOff + x]
                val r = (p ushr 16) and 0xFF
                val g = (p ushr 8) and 0xFF
                val b = p and 0xFF
                val mx = max(g, b)
                if (r >= minR && (r - mx) >= minRedDelta && r * 10 >= mx * 13) {
                    mask[mOff + x] = true
                }
            }
        }

        val visited = BooleanArray(w * roiH)
        val blobs = mutableListOf<RedBlob>()
        val scale = w / 1440.0
        val minArea = max(4, (8.0 * scale * scale).roundToInt())
        val maxArea = max(120, (1800.0 * scale * scale).roundToInt())
        val maxDim = max(14, (46.0 * scale).roundToInt())
        var queue = IntArray(256)

        for (idx in mask.indices) {
            if (!mask[idx] || visited[idx]) continue
            visited[idx] = true
            var head = 0
            var tail = 0
            queue[tail++] = idx

            var sumX = 0.0
            var sumY = 0.0
            var sumW = 0.0
            var minX = w
            var maxX = 0
            var minBY = roiH
            var maxBY = 0

            while (head < tail) {
                val cur = queue[head++]
                val bx = cur % w
                val by = cur / w
                if (bx < minX) minX = bx
                if (bx > maxX) maxX = bx
                if (by < minBY) minBY = by
                if (by > maxBY) maxBY = by

                val gy = yMin + by
                val p = argb[gy * w + bx]
                val redScore = max(1.0, (((p ushr 16) and 0xFF) - max((p ushr 8) and 0xFF, p and 0xFF)).toDouble())
                sumX += bx * redScore
                sumY += gy * redScore
                sumW += redScore

                fun tryPush(n: Int) {
                    if (mask[n] && !visited[n]) {
                        visited[n] = true
                        if (tail == queue.size) queue = queue.copyOf(queue.size * 2)
                        queue[tail++] = n
                    }
                }
                if (bx > 0) tryPush(cur - 1)
                if (bx + 1 < w) tryPush(cur + 1)
                if (by > 0) tryPush(cur - w)
                if (by + 1 < roiH) tryPush(cur + w)
            }

            if (tail < minArea || tail > maxArea) continue
            val bw = maxX - minX + 1
            val bh = maxBY - minBY + 1
            if (bw > maxDim || bh > maxDim) continue
            val aspect = min(bw, bh).toDouble() / max(bw, bh).toDouble()
            if (aspect < 0.45) continue

            val cx = sumX / sumW
            val cy = sumY / sumW
            val icx = cx.roundToInt().coerceIn(0, w - 1)
            val icy = cy.roundToInt().coerceIn(0, h - 1)
            val cp = argb[icy * w + icx]
            val cRed = ((cp ushr 16) and 0xFF) - max((cp ushr 8) and 0xFF, cp and 0xFF)
            // Reject hollow rings or thin '+' marks whose centroid is background
            if (cRed < minRedDelta * 0.55) continue

            blobs.add(RedBlob(cx, cy, tail, tail.toDouble() / (bw * bh)))
        }
        return blobs
    }

    private fun evaluatePair(w: Int, h: Int, argb: IntArray, pL: RedBlob, pR: RedBlob): CandidatePair? {
        val dx = pR.cx - pL.cx
        val dy = pR.cy - pL.cy
        val dist = hypot(dx, dy)
        if (dist < w * 0.58 || dist > w * 0.965) return null
        val angleDeg = abs(atan2(dy, dx) * 180.0 / Math.PI)
        if (angleDeg > 18.0) return null

        val ux = dx / 1224.0
        val uy = dy / 1224.0
        val vx = -uy
        val vy = ux
        val vOff = 15.33

        val lTop = medianLumaPatch(w, h, argb, pL.cx + 31.0 * ux - vOff * vx, pL.cy + 31.0 * uy - vOff * vy, ux, uy, vx, vy, 4.5, 3.0)
        val lMid = medianLumaPatch(w, h, argb, pL.cx + 31.0 * ux,             pL.cy + 31.0 * uy,             ux, uy, vx, vy, 4.5, 3.0)
        val lBot = medianLumaPatch(w, h, argb, pL.cx + 31.0 * ux + vOff * vx, pL.cy + 31.0 * uy + vOff * vy, ux, uy, vx, vy, 4.5, 3.0)

        val rTop = medianLumaPatch(w, h, argb, pL.cx + 1193.0 * ux - vOff * vx, pL.cy + 1193.0 * uy - vOff * vy, ux, uy, vx, vy, 4.5, 3.0)
        val rMid = medianLumaPatch(w, h, argb, pL.cx + 1193.0 * ux,             pL.cy + 1193.0 * uy,             ux, uy, vx, vy, 4.5, 3.0)
        val rBot = medianLumaPatch(w, h, argb, pL.cx + 1193.0 * ux + vOff * vx, pL.cy + 1193.0 * uy + vOff * vy, ux, uy, vx, vy, 4.5, 3.0)

        val normLeftMono = (lTop + 14.0 < lMid) && (lMid + 14.0 < lBot)
        val normRightMono = (rBot + 14.0 < rMid) && (rMid + 14.0 < rTop)
        val normContrast = (lBot - lTop) + (rTop - rBot)

        val flipLeftMono = (lBot + 14.0 < lMid) && (lMid + 14.0 < lTop)
        val flipRightMono = (rTop + 14.0 < rMid) && (rMid + 14.0 < rBot)
        val flipContrast = (lTop - lBot) + (rBot - rTop)

        val normHits = (if (normLeftMono) 1 else 0) + (if (normRightMono) 1 else 0)
        val flipHits = (if (flipLeftMono) 1 else 0) + (if (flipRightMono) 1 else 0)
        if (normHits == 0 && flipHits == 0) return null

        val isFlipped = (flipHits > normHits) || (flipHits == normHits && flipContrast > normContrast)
        val hits = if (isFlipped) flipHits else normHits
        val contrast = if (isFlipped) flipContrast else normContrast
        if (contrast < 55.0) return null

        val solidityBonus = (pL.fillRatio + pR.fillRatio) * 40.0
        val bottomBonus = ((pL.cy + pR.cy) * 0.5 / h) * 25.0
        return CandidatePair(pL, pR, isFlipped, hits * 1000.0 + contrast + solidityBonus + bottomBonus)
    }

    private fun decodePair(w: Int, h: Int, argb: IntArray, pair: CandidatePair): PlataRecipePayload? {
        val p0x = if (pair.flipped180) pair.right.cx else pair.left.cx
        val p0y = if (pair.flipped180) pair.right.cy else pair.left.cy
        val p1x = if (pair.flipped180) pair.left.cx else pair.right.cx
        val p1y = if (pair.flipped180) pair.left.cy else pair.right.cy

        val ux = (p1x - p0x) / 1224.0
        val uy = (p1y - p0y) / 1224.0
        val vx = -uy
        val vy = ux
        val vOff = 15.33

        val lB = medianLumaPatch(w, h, argb, p0x + 31.0 * ux - vOff * vx, p0y + 31.0 * uy - vOff * vy, ux, uy, vx, vy, 4.5, 3.0)
        val lG = medianLumaPatch(w, h, argb, p0x + 31.0 * ux,             p0y + 31.0 * uy,             ux, uy, vx, vy, 4.5, 3.0)
        val lW = medianLumaPatch(w, h, argb, p0x + 31.0 * ux + vOff * vx, p0y + 31.0 * uy + vOff * vy, ux, uy, vx, vy, 4.5, 3.0)

        val rW = medianLumaPatch(w, h, argb, p0x + 1193.0 * ux - vOff * vx, p0y + 1193.0 * uy - vOff * vy, ux, uy, vx, vy, 4.5, 3.0)
        val rG = medianLumaPatch(w, h, argb, p0x + 1193.0 * ux,             p0y + 1193.0 * uy,             ux, uy, vx, vy, 4.5, 3.0)
        val rB = medianLumaPatch(w, h, argb, p0x + 1193.0 * ux + vOff * vx, p0y + 1193.0 * uy + vOff * vy, ux, uy, vx, vy, 4.5, 3.0)

        val lOk = (lB + 14.0 < lG) && (lG + 14.0 < lW)
        val rOk = (rB + 14.0 < rG) && (rG + 14.0 < rW)
        val leftRef = if (lOk) Triple(lB, lG, lW) else Triple(rB, rG, rW)
        val rightRef = if (rOk) Triple(rB, rG, rW) else Triple(lB, lG, lW)

        val cellW = (1112.0 - 4.8 * 40.0) / 41.0
        val stepX = cellW + 4.8

        fun sample(du: Double, dv: Double): Pair<DoubleArray, Array<Triple<Double, Double, Double>>> {
            val lumas = DoubleArray(82)
            val refs = Array(82) { Triple(0.0, 0.0, 0.0) }
            for (c in 0 until 41) {
                val uNorm = (c + 0.5) / 41.0
                val refB = (1.0 - uNorm) * leftRef.first + uNorm * rightRef.first
                val refG = (1.0 - uNorm) * leftRef.second + uNorm * rightRef.second
                val refW = (1.0 - uNorm) * leftRef.third + uNorm * rightRef.third
                val uCenter = 56.0 + c * stepX + cellW * 0.5 + du
                for (r in 0 until 2) {
                    val vCenter = (if (r == 0) -13.0 else 13.0) + dv
                    val cx = p0x + uCenter * ux + vCenter * vx
                    val cy = p0y + uCenter * uy + vCenter * vy
                    val idx = c * 2 + r
                    lumas[idx] = medianLumaPatch(w, h, argb, cx, cy, ux, uy, vx, vy, cellW * 0.24, 4.8)
                    refs[idx] = Triple(refB, refG, refW)
                }
            }
            return lumas to refs
        }

        fun classifyAndDecode(lumas: DoubleArray, refs: Array<Triple<Double, Double, Double>>, shiftRatio: Double): PlataRecipePayload? {
            val trits = ByteArray(82)
            val runnerUp = ByteArray(82)
            val margins = DoubleArray(82)
            for (i in 0 until 82) {
                val (b, g, wt) = refs[i]
                val shift = (wt - b) * shiftRatio
                val t1 = (b + g) * 0.5 + shift
                val t2 = (g + wt) * 0.5 + shift
                val l = lumas[i]
                when {
                    l < t1 -> { trits[i] = 0; runnerUp[i] = 1; margins[i] = t1 - l }
                    l < t2 -> {
                        trits[i] = 1
                        val dL = l - t1
                        val dH = t2 - l
                        runnerUp[i] = if (dL < dH) 0 else 2
                        margins[i] = min(dL, dH)
                    }
                    else -> { trits[i] = 2; runnerUp[i] = 1; margins[i] = l - t2 }
                }
            }
            decodeFromTrits82(trits)?.let { return it }

            val weakest = (0 until 82).sortedBy { margins[it] }.take(4)
            for (mask in 1 until (1 shl weakest.size)) {
                val trial = trits.copyOf()
                for (bit in weakest.indices) {
                    if ((mask and (1 shl bit)) != 0) trial[weakest[bit]] = runnerUp[weakest[bit]]
                }
                decodeFromTrits82(trial)?.let { return it }
            }
            return null
        }

        val (baseL, baseR) = sample(0.0, 0.0)
        for (shift in doubleArrayOf(0.0, -0.04, 0.04, -0.08, 0.08)) {
            classifyAndDecode(baseL, baseR, shift)?.let { return it }
        }
        val jitters = arrayOf(0.0 to -1.5, 0.0 to 1.5, -1.5 to 0.0, 1.5 to 0.0, 0.0 to -3.0, 0.0 to 3.0)
        for ((du, dv) in jitters) {
            val (l, r) = sample(du, dv)
            for (shift in doubleArrayOf(0.0, -0.05, 0.05)) {
                classifyAndDecode(l, r, shift)?.let { return it }
            }
        }
        return null
    }

    fun decodeFromOpticalStripPixels(w: Int, h: Int, argb: IntArray): PlataRecipePayload? {
        if (w < 120 || h < 120 || argb.size < w * h) return null
        val rois = arrayOf((h * 0.74).toInt() to min(h, (h * 0.995).toInt()), 0 to h)
        val thresholds = arrayOf(40 to 95, 24 to 65)
        for ((yMin, yMax) in rois) {
            for ((minRedDelta, minR) in thresholds) {
                val blobs = findRedPilotBlobs(w, h, argb, yMin, yMax, minRedDelta, minR)
                if (blobs.size < 2) continue
                val sorted = blobs.sortedBy { it.cx }
                val pairs = mutableListOf<CandidatePair>()
                for (i in sorted.indices) {
                    for (j in i + 1 until sorted.size) {
                        evaluatePair(w, h, argb, sorted[i], sorted[j])?.let { pairs.add(it) }
                    }
                }
                pairs.sortByDescending { it.score }
                for (pair in pairs.take(6)) {
                    decodePair(w, h, argb, pair)?.let { return it }
                    // The B/G/W reference anchors are 180°-point-symmetric (L: B-G-W, R: W-G-B),
                    // so always probe the opposite orientation as well; CRC-16 rejects the wrong one.
                    decodePair(w, h, argb, pair.copy(flipped180 = !pair.flipped180))?.let { return it }
                }
            }
        }
        return null
    }

    // MARK: - Level 2: Zero-Dependency Pure-Kotlin Offline Monospace Crockford OCR

    fun decodeFromBottomOcrPixels(w: Int, h: Int, argb: IntArray): PlataRecipePayload? {
        if (w < 200 || h < 200 || argb.size < w * h) return null
        return Ag47R2OfflineOcr.decodeBottomBatchCode(w, h, argb)
    }
}

/**
 * Compact, zero-dependency (~10 KB) offline OCR engine specialized for the fixed bottom
 * `Ag47-R2 · XXXX-XXXX-XXXX-XXXX` monospace colophon line (supports Menlo / SF Mono / Monaco /
 * Andale Mono / Courier New proportions + top-2 margin beam search gated by CRC-16).
 */
internal object Ag47R2OfflineOcr {
    private const val TW = 12
    private const val TH = 18
    private const val ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

    private val FONT_HEX_TEMPLATES: Array<Array<String>> = arrayOf(
        // Menlo
        arrayOf("1F03F871C61CE1EE3EE3EE6EEEEECEFCEF8EF0EF0E70C71C3F81F0", "1E07E0FE0E600600600600600600600600600600600600F07FE7FE", "7F0FFCE1C00E00E00E00E01C01C0380700E01C0380780F00FFEFFE", "7F0FF8C1C00C00C00C01C1F81F003C01C00E00E00E00EC3CFF87F0", "00003C03C07C0FC0DC19C39C31C61CE1CFFFFFF7FE01C01C01C000", "7FC7FC6006006006007F07F863C01C00E00E00E00E01CE3CFF87F0", "1FC3FC780700E00E00EF0FF8FBCE0EE0EE0EE0EE0E60E71C3FC1F8", "FFFFFF00E00E00E01C01C0180380380700700600E00E01C01C01C0", "3F87FC71CE0EE0EE0E71C3F83F87BCE0EE0EE0EE0EE0EF1E7FC3F8", "3F07F8F1CE0CE0EC0EC0EE0EE1E7BE7FE1EE00E00C01C03C7F87F0", "0000000700F00F00D81D819819C38C38C3FE7FE606607E03000000", "FF8FFCE0EE0EE06E0EFFCFFCE1EE07E07E07E07E07E0FFFEFFC000", "0FC3FE386700600E00E00E00E00E00E00E00E006007003863FE0FC", "FF0FF8E3CE0EE0FE07E07E07E07E07E07E07E07E0FE0EE3CFF8FF0", "FFEFFEE00E00E00E00E00FFEFFCE00E00E00E00E00E00E00FFEFFE", "FFEFFEE00E00E00E00E00FFCFFCE00E00E00E00E00E00E00E00E00", "0FC3FE38E700600E00E00E00E00E3EE1EE06E0660670638E3FE0FC", "E07E07E07E07E07E07E07FFFFFFE07E07E07E07E07E07E07E07E07", "0FE0FE00E00E00E00E00E00E00E00E00E00E00E00E40E71C7FC3F8", "000C0EC1CC38C70CE0FC0FC0FE0EE0E70C38C1CC1CC0EC07000000", "000F07F0FF0FF9FF9BEDBEF3EF3E73E63E03E03E03E03E03000000", "000F07F07F87F87FC7EC7EE7E67E77E37E3FE1FE1FE0FE0F000000", "FF8FFEE1EE0FE07E07E07E0FE1EFFCFF8E00E00E00E00E00E00E00", "0F01F839C30C70E70E60E60E60E70E70E70E30C39C1F80F801C00C", "000FF0FF8E1CE0CE0CE1CE3CFF0FF0E38E1CE0CE0EE06E07000000", "1F87FC70CE00E00E00E00F807F01FC03E00E00E00E00EE1EFFC7F8", "000FFFFFF060060060060060060060060060060060060060000000", "000E07E0760660E70E30C30C39C1981981981F80F00F00F0000000", "000000C03C03C03E07E666F66F66F66F679E79E39C39C30C000000", "00000060630E38C1981F80F00700F00F819839C30C606E07000000", "000000E0770630E38C1980F80F0070060060060060060060000000", "000FFFFFF00E01C01C0380700700E01C0180380700600FFFFFF000"),
        // SFNSMono
        arrayOf("1F03F871C60CC06C0EC1EC36C66CC6F86F06E06C0660C71C3F81F0", "0000E01E07E0E608600600600600600600600600600607FFFFF000", "0F03F830C60E60640600600C00C0180300600E00C01803007FE7FE", "1F03F861C60C40C00C00C0180F80FC00E006006C06C0660C3FC1F0", "0000600600C00C0180180318318618618C18FFF018018018018000", "7FE7FC6006006006006F0FFCE0EC06007003003C07E0670E3FC1F0", "0700600C00C01803003F07F8E0CC06C06C06C06C06E0E71C3F81F0", "FFEFFE00600C00C0180180300300600600E00C01C0180180300300", "1F03F861CC0CC0CC0C60C3F83F871CC06C06C06C06C0660C7FC1F0", "1F03F871CE0EC06C06C06C06E0E71C3FC1F80180300600E00C0180", "0000600E00F00F019019819830830C3FC7FC606606C03C03000000", "FF0FF8C1CC0CC0CC0CC0CC38FF0FFCC0EC06C06C06C06C0EFFCFF8", "0F83FE706E03C03C01C00C00C00C00C00C00C03E037063FE0F8000", "000FF0FF8C0CC06C06C03C03C03C03C03C03C06C06C0CFF8FF0000", "7FE7FE6006006006006006007FC7FC6006006006006006007FE7FE", "7FE7FE6006006006006006007FC7FC600600600600600600600600", "0F83FE706E03C03C01C00C00C3FC3FC03C03C03E037063FE0F8000", "C06C06C06C06C06C06C06C06FFEFFEC06C06C06C06C06C06C06C06", "1FE0FE00600600600600600600600600600600640660670E3FC0F0", "000C0EC1CC38C30C60CC0D80F80FC0EE0C60C30C18C1CC0EC06000", "000C07E07E07E0FF0FF1BD1BD93DB3CF3CE3C63C03C03C03C03000", "C03E03E03F03F83D83CC3CC3C63C63C33C3BC1BC0FC0FC07C07000", "FF0FF8C0CC0CC06C06C06C0EC0CFF8FF0C00C00C00C00C00C00C00", "1F03F861CC0CC06C06C06C06C06C06C06C66C7463C7383F804C006", "FF0FF8C0CC0EC06C06C06C0CC1CFF8FF0C30C18C18C1CC0CC0CC06", "1F03F860CC06C06C006007803F00FC01E006006C06C0660E3FC1F0", "000FFFFFF060060060060060060060060060060060060060060000", "000C03C0360660660430C30C3081981981900F00F00E0060000000", "000000C03C03C03C624624E26F669669439C39C30C30C000000000", "000C0360630C30C1980F00F00600F01F019830C60C606C07000000", "000000C0360630C30C1980D00F0060060060060060060060000000", "FFF7FF00600E00C0180380300600E01C0180380700600FFFFFF000"),
        // Monaco
        arrayOf("0001F83FC70E70EE1EE1FE37E77EE7EC7F87F8670E70E3FC1F8000", "0E03E0FE0EE0CE00E00E00E00E00E00E00E00E00E00E00E0FFEFFE", "3F8FFCE1C00E00E00C01C0380700E01C0380300700E00E00FFEFFE", "7F0FF843C01C00C01C0383F03F803C00E00E00E00E00EC3CFF8FF0", "0000380380780F80D8198398318618E18FFFFFF018018018018000", "FFEFFEE00E00E00E00FC0FF80FC01E00E00E00E00E00EC3CFF87F0", "0FC1FE380700600E00E78FFCF8EF07E07E07E0770678E3FC1F8000", "FFEFFE00E00E00C0180380700600E01C0180180380380300300300", "1F83FC71C60E60C70C3983F81F03F873CE1EE0EE06E0EF1E7FC3F8", "1F83FC71E60EE06E07E0FE0F71F3FF1E700700600E01C7F83F0000", "0000600F00F00F01F81B819839831C30C3FC7FE60E606E07000000", "7F87FC61C60C60C60C61C6387F07F877C60C60E60E60E61C7FC7F8", "0FE1FE3C2780700600E00E00E00E00E00E006007007803C21FE0FE", "FF0FF8E3CE1CE0EE0EE06E06E06E06E06E0EE0EE0EE1CE3CFF8FF0", "7FE7FE7007007007007007007FC7FC7007007007007007007FE7FE", "7FE7FE7007007007007007007FC7FC700700700700700700700700", "0FE1FE3C6780700600E00E00E00E1EE1EE0E60E70E78E3CE1FE0FE", "E06E06E06E06E06E06E06E0EFFEFFEE06E06E06E06E06E06E06E06", "0FE0FE00E00E00E00E00E00E00E00E00E00E00E00E00E61C7FC3F0", "000E0EE1CE18E38E70EE0FC0FC0FC0EE0EF0E70E38E1CE0EE0F000", "000E07E07E07F0FF0FF0FF9FD9BD9BDF3CF3CF3CE3C03C03C03000", "E06E06F06F06F86F86FC6EC6EE6E66E76E3EE3EE1EE1EE0EE0EE0E", "FF0FFCE3CE0EE0EE0EE0EE0EE1CE78FF0FC0E00E00E00E00E00E00", "1F03F871860CE0CC0CC0CC0CC0CE0C60C61C7383F00E007003E01E", "000FF8FFCE1CE0CE0CE0CE18E78FF0FF0E70E38E3CE1CE0EE0F000", "1FC3FC700E00E00E007007801E00F803C01E00E00E00E01EFFCFF0", "000FFFFFF060060060060060060060060060060060060060060000", "000E0760660670E30C30C38C3981981D81F80F00F00F0060000000", "000C63C63EE3EF26F66F66F67B679E79E79E79C31C31C30C000000", "00060670E38C39C1F81F00F00E00F00F01F839C31C70E60EE07000", "000E0760670E38C39C1D80F00F0060060060060060060060060000", "FFEFFE00E01C01C0380300700E00E01C01C0380380700F00FFEFFE"),
        // AndaleMono
        arrayOf("1F83FC70C606E06E07E67EF7EF7EE7E07E07E0660670C3FC1F8000", "0E03E07E06E00600600600600600600600600600600600607FC7FC", "3F83FC21C00E00E00E00E00E01C0180380700600C01C03807FE7FE", "3F03F801C00C00C00C01C0F80F803C00C00E00E00E00C01C7F83F0", "00003C03C07C07C0DC1DC19C39C31C61CE1CFFF01C01C01C01C000", "3FC3FC3003003003003003F03FC01C00E00E00E00E00C01C7F83F0", "0FC1FC380700600E00E00EF0FF8F1CE0EE06E0660670E30E3FC0F8", "FFEFFE00C01C01C0180380300700600600E00C01C0180180380300", "1F03F871C60E60E60C31C3F81F83BC70EE0EE06E06E0E70E3FC1F8", "1F07F871CE0CE0EC0EE0EE0E71E3FE1EE00E00E00C01C4387F07E0", "0000000600F00F00F019819819839C3FC30C606606E07C03000000", "FF0FF8E1CE0CE0CE0CE1CFF8FF0E3CE0CE0EE0EE0EE0EE1CFF8FF0", "1FE3FE700600E00E00C00C00C00C00C00E00E006007003FF1FE000", "FE0FF0E38E1CE0CE0EE0EE06E06E06E06E0EE0EE0CE1CE38FF0FE0", "7FC7FC6006006006006007F87FC6006006006006006006007FC7FC", "7FC7FC6006006006006006007F87F8600600600600600600600600", "1FE3FE700600E00E00C00C00C00C3FC1FE07E076077073FF1FC000", "7067067067067067067067FE7FE706706706706706706706706706", "00C00C00C00C00C00C00C00C00C00C00C00C00C01C01C0187F87F0", "000C06C0CC18C30C60CE0FC0FC0FE0E60C70C38C18C1CC0EC07000", "E0EE1EF1EF1EF3EFBEDBEDEECEECEEC0EC0EC0EC0EC0EC0EC0EC0E", "E0EE0EF0EF0EF8EF8EDCECCECCEC6EC6EC7EC3EC3EC1EC1EC0EC0E", "7F87FC61E60E60660660E60E7FC7F8600600600600600600600600", "1F03F861CE0CC0CC0CC0EC0EC0EC0EC0CC0CE0C7183F81F003C01E", "000FF0FF8E1CE0CE0CE0CE1CFF8FE0E60E70E38E1CE1CE0EE07000", "1FC3FC7007006007007803E00F803C01E00E00600600E00C7FC3F0", "000FFFFFF060060060060060060060060060060060060060060000", "000000C03E0660660670C30C30C3981981980F00F00F0060000000", "000000C03C03C03C03C63C666F66F669679E79E71E70C30C000000", "000E0660E70C3181981F00F00E00F01F019831C70C606E07000000", "000E0760670E30C39C1981F00F0060060060060060060060060000", "FFE7FE00C01C0180380700600E00C01C0180380300700600FFEFFE"),
        // CourierNew
        arrayOf("1F03B860C60CC06C06C06C06C06C06C06C06C06C0640C60C3B81F0", "0C07C0E400400400400400400400400400400400400400400C0FFE", "1F839C60640200300300600C01C0380600C0180300600C03FFF000", "0001F871C40600600600601C07801C006002003003C0671C3F8000", "0380780580D8098198118318218618C18C18FFC01801801801807E", "0003FC2002002002002003F830C006003003003002C0671C1F8000", "07E0E6180300600400C00CF0DF8F0CE06C06C0640660620C3981F0", "FFFC0340200600600400C00C008008018010010030020060060000", "1F03B860C404C06C0660C7BC3F831840CC06C06C06C0660C3B81F0", "1E0338608C0CC04C06C06C0E61E3F61E600600600C018038CF0FC0", "0000000003E00E00900901981081983FC204606F0F000000000000", "000000FF820C2062062043FC3FC206203203203206FFC000000000", "0000001FB38F603403C00C00C00C00C00C006002031860FC000000", "000000FF820C20620320120120120120120320620CFF8000000000", "000000FFE2022022022303F03F0230200203203203FFF000000000", "000000FFF3013013013103F03F0310300300300300FE0000000000", "0000001FE30E606C0080080080083F806C064063061FC000000000", "00000079E2042042042043FC3FC204204204204204F9F000000000", "0000001FF018008008008008008808808818818E303E0000000000", "000000000F9E20C2182302403C0330210208208204F87000000000", "000000000E0770E70E49A4924F2462402402602F0F000000000000", "000000000F1F30238228224226222223221A20E20EF86000000000", "000000FFC30E2022032032032063FC3F0200200200300FE0000000", "0001F830C606402C03803801803C03C0260630C1F80F01FF000000", "000000000FF021820C20420C2183F023021820C204F87000000000", "0001FA39E6064024006007001F803E006003803C03C06F9C1F8000", "000000FFFC638638638610600600600600600600600603FC000000", "000000000F0F606204204108108198090090060060000000000000", "000000000F8F40242266266225229629429C38C30C30C000000000", "00000000070F20410C1980F00600600D018830C206F0F000000000", "000000F0F60430C1080900F00600600600600600603FC000000000", "FFFC06C06C0CC080180300600600C0180101301601C01C03FFF000"),
        // DejaVuSansMono (upright, Android DroidSansMono / Roboto Mono proportion match)
        arrayOf("1F03F871C60CE0CE0EE0EC0ECEECEEC4EE0EE0EE0C60C71C3F81F0", "3E07E06600600600600600600600600600600600600600607FE7FE", "7F0FF8E1C00E00E00E00E01C01C0380700E01C0380300700FFEFFE", "7F0FF841C00E00E00E01C1F81F803C00E00E00E00E00EC1CFFCFF0", "00003C03C07C0DC0DC19C39C31C61CE1CFFEFFF01C01C01C01C000", "7FC7FC6006006006007F07F803C00E00E00E00E00E00EC1CFF8FF0", "1F83FC700600E00E00DF8FFCF1CE0EE0EE0EE0EE0E60E71C3F81F0", "FFEFFE00E00C01C0180180380300700700600E00E00C01C0180380", "1F07F871CE0CE0EE0C60C7B83F07F8E0CE0EC0EC0EE0EF1C7FC3F0", "1F03F871C60CE0CE0EE0EE0EE0E71E7FE1EE00E00C01C0387F83E0", "0000E00F00F01F019819819831C30C3FC7FE60E606E07C07000000", "FF8FFCE0EE0EE06E0EE0EFFCFFCE0EE07E07E07E07E0FFFEFF8000", "0FC1FE386700600E00E00E00E00E00E00E00E006007003861FE0FC", "FF0FF8E1CE0EE06E07E07E07E07E07E07E07E06E0EE1CFF8FF0000", "FFEFFEE00E00E00E00E00FFCFFCE00E00E00E00E00E00E00FFEFFE", "7FE7FE7006006006007007FC7FC700600600600600600600600600", "0FC3FC384700600E00E00E00C00C3EC1EE06E0660670638E3FE0F8", "E07E07E07E07E07E07E07FFFFFFE07E07E07E07E07E07E07E07000", "0FE0FE00E00E00E00E00E00E00E00E00E00E00E00E00E61E7FC3F8", "000C0EC1CC38C70CE0DC0FC0FC0EE0C70C38C18C1CC0EC07000000", "000F07F0FF0FF8FD9BD9BCF3CF3C73C63C03C03C03C03C03C03000", "F07F07F07F87F87FC7EC7EE7E67E77E37E37E3FE1FE1FE0FE0F000", "FF0FFCE1CE0EE0EE0EE0EE0EE3CFF8FE0E00E00E00E00E00E00E00", "0F81FC30C30E70670660660660660670670E30E39C1F80F801C00C", "000FF0FF8C1CC0CC0CC1CE1CFF0FF0C38C1CC0CC0EC06C07000000", "1F87FC70CE00C00E00E007C07F81FC01C00E00E00E00EC1CFFC7F0", "000FFFFFF060060060060060060060060060060060060060000000", "000E0760760670630E30C30C38C1981981980F80F00F0070000000", "000000C03C03C03C066666E66F66F66B679E79C39C31C30C000000", "00000060630E38C1980F80F00700F00F819838C30E606E07000000", "000E0760670C30C1981B80F00F0060060060060060060060000000", "000FFF7FF00E00C01C0380300700E01C01C0380700600FFFFFF000")
    )

    private val DECODED_TEMPLATES: Array<Array<FloatArray>> by lazy {
        Array(FONT_HEX_TEMPLATES.size) { fIdx ->
            Array(32) { cIdx ->
                val hex = FONT_HEX_TEMPLATES[fIdx][cIdx]
                val vec = FloatArray(TW * TH)
                for (i in 0 until TW * TH) {
                    val byteVal = hex.substring((i shr 3) * 2, (i shr 3) * 2 + 2).toInt(16)
                    val bit = (byteVal ushr (7 - (i and 7))) and 1
                    vec[i] = if (bit == 1) 1f else -0.6f
                }
                vec
            }
        }
    }

    private val TEMPLATE_NORMS: Array<FloatArray> by lazy {
        Array(DECODED_TEMPLATES.size) { fIdx ->
            FloatArray(32) { cIdx ->
                var s = 0.0
                for (v in DECODED_TEMPLATES[fIdx][cIdx]) s += v * v
                kotlin.math.sqrt(s).toFloat().coerceAtLeast(1e-4f)
            }
        }
    }

    fun decodeBottomBatchCode(w: Int, h: Int, argb: IntArray): PlataRecipePayload? {
        val rois = arrayOf(
            // ROI #0 sits strictly below the 2x41 optical strip so bright strip cells don't compress colophon contrast
            intArrayOf((w * 0.03).toInt(), (h * 0.935).toInt(), (w * 0.56).toInt(), (h * 0.985).toInt()),
            intArrayOf(0, (h * 0.92).toInt(), (w * 0.65).toInt(), (h * 0.995).toInt()),
            intArrayOf(0, (h * 0.85).toInt(), (w * 0.65).toInt(), (h * 0.995).toInt()),
            intArrayOf(0, (h * 0.75).toInt(), w, (h * 0.995).toInt())
        )
        for (roi in rois) {
            decodeRoi(w, h, argb, roi[0], roi[1], roi[2], roi[3])?.let { return it }
        }
        return null
    }

    private fun decodeRoi(w: Int, h: Int, argb: IntArray, x0: Int, y0: Int, x1: Int, y1: Int): PlataRecipePayload? {
        val rx0 = x0.coerceIn(0, w - 1)
        val ry0 = y0.coerceIn(0, h - 1)
        val rx1 = x1.coerceIn(rx0 + 20, w)
        val ry1 = y1.coerceIn(ry0 + 12, h)
        val rw = rx1 - rx0
        val rh = ry1 - ry0

        val luma = FloatArray(rw * rh)
        var minL = 255f
        var maxL = 0f
        for (y in 0 until rh) {
            val rowOff = (ry0 + y) * w + rx0
            val dstOff = y * rw
            for (x in 0 until rw) {
                val p = argb[rowOff + x]
                val l = 0.299f * ((p ushr 16) and 0xFF) + 0.587f * ((p ushr 8) and 0xFF) + 0.114f * (p and 0xFF)
                luma[dstOff + x] = l
                if (l < minL) minL = l
                if (l > maxL) maxL = l
            }
        }
        val span = maxL - minL
        if (span < 35f) return null
        val norm = FloatArray(rw * rh) { ((luma[it] - minL) / span).coerceIn(0f, 1f) }

        // Find horizontal text band via row peak energy
        val rowPeak = FloatArray(rh)
        for (y in 0 until rh) {
            var active = 0
            val off = y * rw
            for (x in 0 until rw) {
                if (norm[off + x] >= 0.30f) active++
            }
            rowPeak[y] = active.toFloat()
        }
        val lineThreshold = max(6f, rw * 0.015f)
        val bands = mutableListOf<Pair<Int, Int>>()
        var inBand = false
        var bStart = 0
        for (y in 0 until rh) {
            if (!inBand && rowPeak[y] >= lineThreshold) {
                inBand = true
                bStart = y
            } else if (inBand && rowPeak[y] < lineThreshold) {
                if (y - bStart >= 7) bands.add(bStart to y)
                inBand = false
            }
        }
        if (inBand && rh - bStart >= 7) bands.add(bStart to rh)
        // Prefer bottommost band (the colophon line)
        bands.reverse()

        for ((by0, by1) in bands) {
            val lineH = by1 - by0
            // Vertical projection inside the band
            val colOn = BooleanArray(rw)
            for (x in 0 until rw) {
                var sum = 0f
                for (y in by0 until by1) {
                    val v = norm[y * rw + x]
                    if (v >= 0.28f) sum += v
                }
                colOn[x] = sum >= 0.32f
            }
            val glyphs = mutableListOf<Pair<Int, Int>>()
            var inG = false
            var gs = 0
            for (x in 0 until rw) {
                if (!inG && colOn[x]) {
                    inG = true
                    gs = x
                } else if (inG && !colOn[x]) {
                    if (x - gs >= 2) glyphs.add(gs to x)
                    inG = false
                }
            }
            if (inG && rw - gs >= 2) glyphs.add(gs to rw)
            if (glyphs.size < 16) continue

            // Filter tall glyphs (ignore hyphens '-' & middle dots '·') while keeping 16+ characters
            val tallGlyphs = glyphs.filter { (gx0, gx1) ->
                var ty0 = by1
                var ty1 = by0
                for (y in by0 until by1) {
                    for (x in gx0 until gx1) {
                        if (norm[y * rw + x] >= 0.28f) {
                            if (y < ty0) ty0 = y
                            if (y + 1 > ty1) ty1 = y + 1
                        }
                    }
                }
                val gh = ty1 - ty0
                gh >= (lineH * 0.52f)
            }
            if (tallGlyphs.size < 16) continue

            // Pad vertical bounds for classification so descender tails (e.g. 'Q') are never clipped by row projection
            val padTop = max(2, (lineH * 0.15f).roundToInt())
            val padBot = max(4, (lineH * 0.40f).roundToInt())
            val cy0 = (by0 - padTop).coerceAtLeast(0)
            val cy1 = (by1 + padBot).coerceAtMost(rh)

            // Try the last 16 tall glyphs first (which correspond to XXXX-XXXX-XXXX-XXXX in `Ag47-R2 · XXXX-XXXX-XXXX-XXXX`),
            // then slide over any other 16-glyph windows if needed.
            val startOffsets = (tallGlyphs.size - 16 downTo 0).toList()
            for (start in startOffsets) {
                val window = tallGlyphs.subList(start, start + 16)
                val ranked = Array(16) { idx ->
                    val (gx0, gx1) = window[idx]
                    classifyGlyph(rw, norm, gx0, cy0, gx1, cy1)
                }
                // Check top-1 first
                val top1 = CharArray(16) { ranked[it][0].first }
                Ag47R2Codec.decodeCrockford10(String(top1))?.let {
                    Ag47R2Codec.unpackMasked10(it)?.let { p -> return p }
                }
                // Beam-search top-2 at the 5 lowest-margin positions (2^5 - 1 = 31 CRC-checked trials)
                val margins5 = (0 until 16).sortedBy { ranked[it][0].second - ranked[it][1].second }.take(5)
                for (mask in 1 until (1 shl margins5.size)) {
                    val trial = top1.copyOf()
                    for (bit in margins5.indices) {
                        if ((mask and (1 shl bit)) != 0) {
                            val pos = margins5[bit]
                            trial[pos] = ranked[pos][1].first
                        }
                    }
                    Ag47R2Codec.decodeCrockford10(String(trial))?.let {
                        Ag47R2Codec.unpackMasked10(it)?.let { p -> return p }
                    }
                }
                // Beam-search top-3 at the 3 lowest-margin positions (3^3 = 27 CRC-checked trials)
                val margins3 = margins5.take(3)
                for (d0 in 0 until 3) {
                    for (d1 in 0 until 3) {
                        for (d2 in 0 until 3) {
                            if (d0 == 0 && d1 == 0 && d2 == 0) continue
                            val trial = top1.copyOf()
                            trial[margins3[0]] = ranked[margins3[0]][d0].first
                            trial[margins3[1]] = ranked[margins3[1]][d1].first
                            trial[margins3[2]] = ranked[margins3[2]][d2].first
                            Ag47R2Codec.decodeCrockford10(String(trial))?.let {
                                Ag47R2Codec.unpackMasked10(it)?.let { p -> return p }
                            }
                        }
                    }
                }
            }
        }
        return null
    }

    private fun classifyGlyph(rw: Int, norm: FloatArray, gx0: Int, by0: Int, gx1: Int, by1: Int): List<Pair<Char, Float>> {
        // Tight vertical bounding box around inked pixels
        var ty0 = by1
        var ty1 = by0
        var tx0 = gx1
        var tx1 = gx0
        for (y in by0 until by1) {
            for (x in gx0 until gx1) {
                if (norm[y * rw + x] >= 0.25f) {
                    if (y < ty0) ty0 = y
                    if (y + 1 > ty1) ty1 = y + 1
                    if (x < tx0) tx0 = x
                    if (x + 1 > tx1) tx1 = x + 1
                }
            }
        }
        if (tx1 <= tx0 || ty1 <= ty0) return listOf('0' to 0f, '1' to 0f)
        val cw = (tx1 - tx0).toFloat()
        val ch = (ty1 - ty0).toFloat()
        val scale = min((TW - 0.5f) / cw, (TH - 0.5f) / ch)
        val nw = max(1, (cw * scale).roundToInt())
        val nh = max(1, (ch * scale).roundToInt())
        val ox = (TW - nw) / 2
        val oy = (TH - nh) / 2

        val vec = FloatArray(TW * TH) { -0.6f }
        for (dy in 0 until nh) {
            val sy = ty0 + (dy + 0.5f) / scale - 0.5f
            val y0 = floor(sy).toInt().coerceIn(ty0, ty1 - 1)
            val y1 = min(y0 + 1, ty1 - 1)
            val fy = (sy - y0).coerceIn(0f, 1f)
            for (dx in 0 until nw) {
                val sx = tx0 + (dx + 0.5f) / scale - 0.5f
                val x0 = floor(sx).toInt().coerceIn(tx0, tx1 - 1)
                val x1 = min(x0 + 1, tx1 - 1)
                val fx = (sx - x0).coerceIn(0f, 1f)
                val v00 = norm[y0 * rw + x0]
                val v10 = norm[y0 * rw + x1]
                val v01 = norm[y1 * rw + x0]
                val v11 = norm[y1 * rw + x1]
                val v = (v00 * (1 - fx) + v10 * fx) * (1 - fy) + (v01 * (1 - fx) + v11 * fx) * fy
                vec[(oy + dy) * TW + (ox + dx)] = if (v >= 0.30f) 1f else (v * 1.6f - 0.6f)
            }
        }
        var sumSq = 0.0
        for (v in vec) sumSq += v * v
        val vNorm = kotlin.math.sqrt(sumSq).toFloat().coerceAtLeast(1e-4f)

        val scores = ArrayList<Pair<Char, Float>>(32)
        for (cIdx in 0 until 32) {
            var best = -1f
            for (fIdx in DECODED_TEMPLATES.indices) {
                val tmpl = DECODED_TEMPLATES[fIdx][cIdx]
                var dot = 0f
                for (i in 0 until TW * TH) dot += vec[i] * tmpl[i]
                val cos = dot / (vNorm * TEMPLATE_NORMS[fIdx][cIdx])
                if (cos > best) best = cos
            }
            scores.add(ALPHABET[cIdx] to best)
        }
        scores.sortByDescending { it.second }
        return scores
    }
}

object RecipeShareCodec {
    enum class DecodeLevel {
        R2_OPTICAL_STRIP,
        R2_OFFLINE_OCR,
        R1_LEGACY_QR,
        TEXT_CODE
    }

    private val urlRegex = Regex("""(?:ag47|plata)://recipe\?d=([A-Za-z0-9_\-]+)""", RegexOption.IGNORE_CASE)
    private val codeRegex = Regex("""(?:Ag47-R1|PLATA-R1|PLATA1):([A-Za-z0-9_\-]+)""")
    private val rawTokenRegex = Regex("""^[A-Za-z0-9_\-]{20,}$""")

    fun encodeToken(payload: PlataRecipePayload): String {
        fun esc(str: String): String = buildString(str.length + 4) {
            append('"')
            for (ch in str) {
                when (ch) {
                    '\\' -> append("\\\\")
                    '"' -> append("\\\"")
                    '\n' -> append("\\n")
                    '\r' -> append("\\r")
                    '\t' -> append("\\t")
                    else -> append(ch)
                }
            }
            append('"')
        }
        fun num(v: Float): String {
            val s = String.format(Locale.US, "%.1f", v)
            return if (s == "-0.0") "0.0" else s
        }
        val json = buildString {
            append("{")
            append("\"b\":").append(esc(payload.b)).append(",")
            append("\"c\":").append(esc(payload.c)).append(",")
            append("\"f\":").append(esc(payload.f)).append(",")
            append("\"g\":").append(num(payload.g)).append(",")
            append("\"h\":").append(num(payload.h)).append(",")
            append("\"m\":").append(esc(payload.m)).append(",")
            append("\"n\":").append(esc(payload.n)).append(",")
            append("\"r\":").append(num(payload.r)).append(",")
            append("\"s\":").append(num(payload.s)).append(",")
            append("\"t\":").append(esc(payload.t)).append(",")
            append("\"v\":").append(payload.v)
            append("}")
        }
        return Base64.getUrlEncoder().withoutPadding().encodeToString(json.toByteArray(Charsets.UTF_8))
    }

    fun encodeShortCode(payload: PlataRecipePayload): String =
        PlataRecipePayload.CODE_PREFIX + encodeToken(payload)

    fun encodeR2BatchCode(payload: PlataRecipePayload): String =
        Ag47R2Codec.encodeBatchCode(payload)

    fun encodeDeepLink(payload: PlataRecipePayload): String =
        PlataRecipePayload.URL_PREFIX + encodeToken(payload)

    fun decode(rawText: String): PlataRecipePayload {
        val trimmed = rawText.trim()
        require(trimmed.isNotEmpty()) { "未识别到有效的 Ag47 胶片配方口令或配方卡" }

        // 0. Preferred Ag47-R2 batch cipher
        Ag47R2Codec.decodeBatchCode(trimmed)?.let { return it }

        // 1-3. Legacy R1 deep-link / short code / raw Base64url token
        val token = urlRegex.find(trimmed)?.groupValues?.getOrNull(1)
            ?: codeRegex.find(trimmed)?.groupValues?.getOrNull(1)
            ?: if (rawTokenRegex.matches(trimmed)) trimmed else null
            ?: throw IllegalArgumentException("未识别到有效的 Ag47 胶片配方口令或配方卡")

        val decodedBytes = Base64.getUrlDecoder().decode(token)
        val jsonStr = String(decodedBytes, Charsets.UTF_8)
        val fields = parseFlatJsonObject(jsonStr)
        val ver = fields["v"]?.toIntOrNull() ?: 1
        require(ver <= 2) { "配方版本 v$ver 需要更新 Ag47 后导入" }

        return PlataRecipePayload(
            v = ver,
            n = fields["n"].orEmpty(),
            b = fields["b"] ?: BuiltInFilms.STREET_400.id,
            h = fields["h"]?.toFloatOrNull() ?: 0f,
            s = fields["s"]?.toFloatOrNull() ?: 0f,
            g = fields["g"]?.toFloatOrNull() ?: 0f,
            r = fields["r"]?.toFloatOrNull() ?: 0f,
            f = fields["f"] ?: "OFF",
            t = fields["t"] ?: "SILVER",
            c = fields["c"] ?: "STD",
            m = fields["m"] ?: "FULL"
        )
    }

    private fun parseFlatJsonObject(json: String): Map<String, String> {
        val map = mutableMapOf<String, String>()
        var i = 0
        val n = json.length
        fun skipWs() { while (i < n && json[i].isWhitespace()) i++ }
        fun readString(): String {
            require(i < n && json[i] == '"') { "Invalid JSON string" }
            i++
            val sb = StringBuilder()
            while (i < n) {
                val ch = json[i++]
                if (ch == '"') return sb.toString()
                if (ch == '\\' && i < n) {
                    when (val esc = json[i++]) {
                        '"', '\\', '/' -> sb.append(esc)
                        'n' -> sb.append('\n')
                        'r' -> sb.append('\r')
                        't' -> sb.append('\t')
                        'u' -> if (i + 4 <= n) {
                            val code = json.substring(i, i + 4).toInt(16)
                            sb.append(code.toChar())
                            i += 4
                        }
                        else -> sb.append(esc)
                    }
                } else sb.append(ch)
            }
            throw IllegalArgumentException("Unterminated JSON string")
        }
        skipWs()
        require(i < n && json[i] == '{') { "Invalid JSON object" }
        i++
        while (i < n) {
            skipWs()
            if (i < n && json[i] == '}') break
            val key = readString()
            skipWs()
            require(i < n && json[i] == ':') { "Expected ':' in JSON" }
            i++
            skipWs()
            val value = if (i < n && json[i] == '"') readString() else {
                val start = i
                while (i < n && json[i] != ',' && json[i] != '}' && !json[i].isWhitespace()) i++
                json.substring(start, i)
            }
            map[key] = value
            skipWs()
            if (i < n && json[i] == ',') i++
        }
        return map
    }

    /** Legacy R1 QR generator (retained for backward-compat tests; NOT used on Ag47-R2 recipe cards). */
    fun generateQRCodeBitmap(payload: PlataRecipePayload, size: Int = 360): Bitmap {
        val hints = mapOf(
            EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M,
            EncodeHintType.MARGIN to 1,
            EncodeHintType.CHARACTER_SET to "UTF-8"
        )
        val matrix = QRCodeWriter().encode(encodeDeepLink(payload), BarcodeFormat.QR_CODE, size, size, hints)
        val pixels = IntArray(size * size)
        for (y in 0 until size) {
            val rowOffset = y * size
            for (x in 0 until size) {
                pixels[rowOffset + x] = if (matrix.get(x, y)) Color.BLACK else Color.WHITE
            }
        }
        return Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888).apply {
            setPixels(pixels, 0, size, 0, 0, size, size)
        }
    }

    /** JVM-testable 4-level image decoder over ARGB pixel array. */
    fun decodeFromPixelsWithLevel(width: Int, height: Int, argb: IntArray): Pair<PlataRecipePayload, DecodeLevel>? {
        // Level 1: 2x41 tritone optical strip
        Ag47R2Codec.decodeFromOpticalStripPixels(width, height, argb)?.let {
            return it to DecodeLevel.R2_OPTICAL_STRIP
        }
        // Level 2: Zero-dependency pure-Kotlin offline monospace OCR on bottom colophon
        Ag47R2Codec.decodeFromBottomOcrPixels(width, height, argb)?.let {
            return it to DecodeLevel.R2_OFFLINE_OCR
        }
        // Level 3: Legacy Ag47-R1 / PLATA-R1 QR via ZXing
        val rgbSource = RGBLuminanceSource(width, height, argb)
        val hints = mapOf(
            DecodeHintType.TRY_HARDER to true,
            DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE)
        )
        val reader = MultiFormatReader()
        val resultText = runCatching {
            reader.decode(BinaryBitmap(HybridBinarizer(rgbSource)), hints).text
        }.getOrNull() ?: runCatching {
            reader.decode(BinaryBitmap(GlobalHistogramBinarizer(rgbSource)), hints).text
        }.getOrNull()
        if (!resultText.isNullOrBlank()) {
            runCatching { decode(resultText) }.getOrNull()?.let {
                return it to DecodeLevel.R1_LEGACY_QR
            }
        }
        return null
    }

    fun decodeFromBitmapWithLevel(source: Bitmap): Pair<PlataRecipePayload, DecodeLevel>? {
        val maxEdge = maxOf(source.width, source.height)
        val bmp = if (maxEdge > 1600) {
            val scale = 1600f / maxEdge
            Bitmap.createScaledBitmap(
                source,
                (source.width * scale).roundToInt().coerceAtLeast(64),
                (source.height * scale).roundToInt().coerceAtLeast(64),
                true
            )
        } else source
        val pixels = IntArray(bmp.width * bmp.height)
        bmp.getPixels(pixels, 0, bmp.width, 0, 0, bmp.width, bmp.height)
        val res = decodeFromPixelsWithLevel(bmp.width, bmp.height, pixels)
        if (bmp !== source) bmp.recycle()
        return res
    }

    fun decodeFromBitmap(source: Bitmap): PlataRecipePayload =
        decodeFromBitmapWithLevel(source)?.first
            ?: throw IllegalArgumentException("图片中未检测到 Ag47 暗房配方条、批号或旧版二维码，请确认图片完整清晰")
}

/**
 * Renders the 1440x1920 Ag47-R2 Scheme 2 Swiss Frameless Darkroom Recipe Card (Zero-QR, 3-Aspect Zero-Crop)
 * matching PLATA iOS & Golden Images 01/02/03 1:1.
 */
object DarkroomRecipeCardRenderer {
    enum class AspectLayoutMode {
        PORTRAIT,   // r < 0.88
        SQUARE,     // 0.88 <= r <= 1.15
        LANDSCAPE;  // r > 1.15

        companion object {
            fun resolve(width: Int, height: Int): AspectLayoutMode {
                if (width <= 0 || height <= 0) return PORTRAIT
                val r = width.toFloat() / height.toFloat()
                return when {
                    r < 0.88f -> PORTRAIT
                    r <= 1.15f -> SQUARE
                    else -> LANDSCAPE
                }
            }
        }
    }

    private val COLOR_CRIMSON = Color.rgb(200, 35, 44)
    private val COLOR_WARM_SILVER = Color.rgb(245, 232, 196)
    private val COLOR_CURVE_SILVER = Color.rgb(245, 236, 214)
    private val COLOR_AMBER = Color.rgb(245, 199, 92)
    private val COLOR_TEXT_PRIMARY = Color.rgb(247, 245, 240)
    private val COLOR_TEXT_BODY = Color.rgb(242, 240, 235)
    private val COLOR_BG = Color.rgb(18, 19, 22)
    private val COLOR_BG_GLOW = Color.rgb(25, 27, 32)

    private val TONE_COLORS = intArrayOf(
        Color.rgb(20, 22, 26),     // 0: #14161A
        Color.rgb(124, 128, 136),  // 1: #7C8088
        Color.rgb(244, 241, 234)   // 2: #F4F1EA
    )

    private fun alphaWhite(a: Float): Int = Color.argb((a * 255f).roundToInt().coerceIn(0, 255), 255, 255, 255)
    private fun alphaColor(rgb: Int, a: Float): Int =
        Color.argb((a * 255f).roundToInt().coerceIn(0, 255), Color.red(rgb), Color.green(rgb), Color.blue(rgb))

    fun renderCard(
        payload: PlataRecipePayload,
        previewPrint: Bitmap?,
        cardWidth: Int = 1440,
        cardHeight: Int = 1920
    ): Bitmap {
        val bmp = Bitmap.createBitmap(cardWidth, cardHeight, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val designW = 1440f
        val designH = 1920f
        val s = min(cardWidth / designW, cardHeight / designH)
        val ox = (cardWidth - designW * s) * 0.5f
        val oy = (cardHeight - designH * s) * 0.5f

        val params = payload.toDarkroomParams()
        val base = payload.resolvedBaseStock()
        val filter = payload.resolvedFilter()
        val encoded = Ag47R2Codec.encode(payload)
        val mode = if (previewPrint != null) AspectLayoutMode.resolve(previewPrint.width, previewPrint.height)
        else AspectLayoutMode.PORTRAIT

        canvas.drawColor(COLOR_BG)
        canvas.save()
        canvas.translate(ox, oy)
        canvas.scale(s, s)

        // Radial darkroom backdrop gradient
        val bgPaint = Paint().apply {
            shader = RadialGradient(
                designW * 0.30f, designH * 0.22f, designH * 0.70f,
                COLOR_BG_GLOW, COLOR_BG, Shader.TileMode.CLAMP
            )
        }
        canvas.drawRect(0f, 0f, designW, designH, bgPaint)

        val padX = 96f
        val padTop = 96f
        val contentW = 1248f
        val mono = Typeface.MONOSPACE
        val monoBold = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
        val sans = Typeface.SANS_SERIF
        val sansBold = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)

        // Top Brand Bar
        canvas.drawCircle(padX + 8f, padTop + 14f, 8f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = COLOR_CRIMSON })
        canvas.drawText("Ag47 · DARKROOM SHEET", padX + 30f, padTop + 23f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = monoBold; color = COLOR_TEXT_BODY; textSize = 24f; letterSpacing = 0.125f
        })
        val topRightLabel = if (mode == AspectLayoutMode.SQUARE) "6×6 SILVER-HALIDE" else "35mm SILVER-HALIDE"
        canvas.drawText(topRightLabel, padX + contentW, padTop + 20f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = mono; color = alphaWhite(0.44f); textSize = 16f; letterSpacing = 0.138f; textAlign = Paint.Align.RIGHT
        })

        val brandDivY = padTop + 53f
        drawHairline(canvas, padX, brandDivY, padX + contentW, brandDivY, 0.14f)

        val specRows = buildSpecRows(payload, filter, compact = (mode == AspectLayoutMode.PORTRAIT))

        when (mode) {
            AspectLayoutMode.PORTRAIT -> {
                drawHeroTitleRow(canvas, payload.displayTitle().uppercase(Locale.US), "${base.name} · ISO ${base.iso}", padX, contentW, brandDivY + 38f, sansBold, mono)
                val midTop = 304f
                val midH = 1120f
                val photoW = 840f
                val colGap = 52f
                val railX = padX + photoW + colGap
                val innerX = railX + 36f
                val innerW = contentW - photoW - colGap - 36f

                drawUncroppedPhoto(canvas, previewPrint, RectF(padX, midTop, padX + photoW, midTop + midH))
                drawHairline(canvas, railX, midTop, railX, midTop + midH, 0.12f)

                canvas.drawText("H&D CURVE · ZONE I – IX", innerX, midTop + 12f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    typeface = mono; color = alphaWhite(0.40f); textSize = 13f; letterSpacing = 0.17f
                })
                drawFramelessHDCurve(canvas, RectF(innerX, midTop + 32f, innerX + min(318f, innerW), midTop + 264f), params, mono, monoBold)
                drawSpecTable(canvas, innerX, midTop + 476f, innerW, specRows, 21f, 20f, 14f, mono, monoBold, sans)
                drawTelemetryGrid(canvas, innerX, midTop + midH - 224f, innerW, payload, 142f, 22f, 28f, mono, monoBold)
            }

            AspectLayoutMode.SQUARE -> {
                val upperTop = brandDivY + 46f
                val sqSide = 820f
                val gapH = 48f
                val railX = padX + sqSide + gapH
                val innerX = railX + 36f
                val innerW = contentW - sqSide - gapH - 36f

                drawUncroppedPhoto(canvas, previewPrint, RectF(padX, upperTop, padX + sqSide, upperTop + sqSide))
                drawHairline(canvas, railX, upperTop, railX, upperTop + sqSide, 0.12f)

                canvas.drawRect(innerX, upperTop + 6f, innerX + 28f, upperTop + 9f, Paint().apply { color = COLOR_CRIMSON })
                canvas.drawText("MEDIUM FORMAT", innerX + 40f, upperTop + 12f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    typeface = mono; color = alphaWhite(0.48f); textSize = 13f; letterSpacing = 0.18f
                })
                canvas.drawText("PLATE 01 · 6×6", innerX, upperTop + 52f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    typeface = mono; color = alphaColor(COLOR_WARM_SILVER, 0.72f); textSize = 13f; letterSpacing = 0.16f
                })

                val lines = wrapTitleIntoTwoLines(payload.displayTitle().uppercase(Locale.US), innerW, 64f, sansBold)
                val titleBaseY = upperTop + 340f
                lines.forEachIndexed { idx, line ->
                    drawFittedText(canvas, line, innerX, titleBaseY + idx * 70f, innerW, 64f, sansBold, COLOR_TEXT_PRIMARY)
                }
                val subY = titleBaseY + lines.size * 70f - 10f
                canvas.drawText("${base.name} · ISO ${base.iso}", innerX, subY, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    typeface = mono; color = alphaColor(COLOR_WARM_SILVER, 0.78f); textSize = 14f; letterSpacing = 0.11f
                })
                val emulType = if (base.id == "infra_400") "INFRARED" else "PANCHROMATIC"
                canvas.drawText(emulType, innerX, subY + 24f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    typeface = mono; color = alphaColor(COLOR_WARM_SILVER, 0.78f); textSize = 14f; letterSpacing = 0.11f
                })

                val notesTop = upperTop + sqSide - 152f
                drawHairline(canvas, innerX, notesTop, padX + contentW, notesTop, 0.10f)
                canvas.drawText("6×6 SQUARE SPECIMEN", innerX, notesTop + 36f, Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = mono; color = alphaWhite(0.58f); textSize = 12.5f; letterSpacing = 0.16f })
                canvas.drawText("PURE SILVER-HALIDE EMULSION", innerX, notesTop + 62f, Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = mono; color = alphaWhite(0.38f); textSize = 12f; letterSpacing = 0.15f })
                canvas.drawText("100% ON-DEVICE DARKROOM", innerX, notesTop + 88f, Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = mono; color = alphaWhite(0.38f); textSize = 12f; letterSpacing = 0.15f })
                canvas.drawCircle(innerX + 4f, notesTop + 118f, 4f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = COLOR_CRIMSON })
                canvas.drawText("ZERO SHARPENING", innerX + 18f, notesTop + 122f, Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = mono; color = alphaWhite(0.46f); textSize = 11.5f; letterSpacing = 0.17f })

                drawTwoColBottomTelemetry(canvas, padX, contentW, upperTop + sqSide + 48f, 42f, 290f, params, payload, specRows, mono, monoBold, sans)
            }

            AspectLayoutMode.LANDSCAPE -> {
                drawHeroTitleRow(canvas, payload.displayTitle().uppercase(Locale.US), "${base.name} · ISO ${base.iso}", padX, contentW, brandDivY + 38f, sansBold, mono)
                val photoTop = 292f
                val maxPhotoH = 832f
                val imgRatio = previewPrint?.let { (it.width.toFloat() / it.height.coerceAtLeast(1)).coerceAtLeast(1.15f) } ?: 1.5f
                val photoH = min(maxPhotoH, (contentW / imgRatio).roundToInt().toFloat())
                drawUncroppedPhoto(canvas, previewPrint, RectF(padX, photoTop, padX + contentW, photoTop + photoH))

                val lowerDivY = photoTop + photoH + 46f
                val availableH = max(320f, 1615f - lowerDivY)
                val curveH = min(286f, max(210f, availableH - 130f))
                drawTwoColBottomTelemetry(canvas, padX, contentW, lowerDivY, 38f, curveH, params, payload, specRows, mono, monoBold, sans)
            }
        }

        // Fixed Bottom 3-Part Footer (identical coordinates across all 3 aspect modes)
        drawFixedFooter(canvas, padX, contentW, encoded, s, ox, oy, mono, monoBold)
        canvas.restore()
        return bmp
    }

    private data class SpecRow(val key: String, val value: String, val subtitle: String, val isAmber: Boolean)

    private fun buildSpecRows(payload: PlataRecipePayload, filter: OpticalColorFilter, compact: Boolean): List<SpecRow> {
        val filterSub = when (filter) {
            OpticalColorFilter.OFF -> "无滤镜"
            OpticalColorFilter.Y2 -> if (compact) "黄镜" else "黄镜 · 轻压晴空"
            OpticalColorFilter.O2 -> if (compact) "橙镜" else "橙镜 · 压暗天空"
            OpticalColorFilter.R25 -> if (compact) "红镜" else "红镜 · 暴风剧照"
            OpticalColorFilter.G11 -> if (compact) "绿镜" else "绿镜 · 人像柔肤"
            OpticalColorFilter.BM -> if (compact) "黑柔" else "黑柔 · 高光晕染"
            OpticalColorFilter.ST -> if (compact) "星芒" else "星芒 · 四芒高光"
        }
        val toningSub = if (compact) payload.resolvedToning().labelZh else "${payload.resolvedToning().labelZh}相纸"
        return listOf(
            SpecRow("FILTER", filter.code, filterSub, filter != OpticalColorFilter.OFF),
            SpecRow("CHEMISTRY", payload.resolvedChemistry().code, "${payload.resolvedChemistry().shortZh}显影", false),
            SpecRow("TONING", payload.resolvedToning().code, toningSub, false),
            SpecRow("MOUNT", payload.m, payload.resolvedMatStyle().shortZh, false)
        )
    }

    private fun drawHeroTitleRow(canvas: Canvas, title: String, emulsion: String, padX: Float, contentW: Float, y: Float, sansBold: Typeface, mono: Typeface) {
        drawFittedText(canvas, title, padX, y + 66f, contentW - 330f, 74f, sansBold, COLOR_TEXT_PRIMARY)
        canvas.drawText(emulsion, padX + contentW, y + 64f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = mono; color = alphaColor(COLOR_WARM_SILVER, 0.78f); textSize = 20f; letterSpacing = 0.09f; textAlign = Paint.Align.RIGHT
        })
    }

    private fun drawUncroppedPhoto(canvas: Canvas, image: Bitmap?, slot: RectF) {
        if (image == null || image.width <= 0 || image.height <= 0) {
            canvas.drawRect(slot, Paint().apply { color = Color.rgb(14, 15, 18) })
            canvas.drawText("CONTACT PRINT", slot.centerX(), slot.centerY() + 8f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = Typeface.MONOSPACE; color = alphaWhite(0.28f); textSize = 22f; textAlign = Paint.Align.CENTER; letterSpacing = 0.11f
            })
            return
        }
        val fit = min(slot.width() / image.width, slot.height() / image.height)
        val dw = (image.width * fit).roundToInt().toFloat()
        val dh = (image.height * fit).roundToInt().toFloat()
        val dst = RectF(
            (slot.centerX() - dw * 0.5f).roundToInt().toFloat(),
            (slot.centerY() - dh * 0.5f).roundToInt().toFloat(),
            (slot.centerX() + dw * 0.5f).roundToInt().toFloat(),
            (slot.centerY() + dh * 0.5f).roundToInt().toFloat()
        )
        canvas.drawRect(dst, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.BLACK
            setShadowLayer(42f, 0f, 22f, Color.argb(148, 0, 0, 0))
        })
        canvas.drawBitmap(image, null, dst, Paint(Paint.FILTER_BITMAP_FLAG))
    }

    private fun drawTwoColBottomTelemetry(
        canvas: Canvas, padX: Float, contentW: Float, dividerY: Float, padTop: Float, curveH: Float,
        params: DarkroomParams, payload: PlataRecipePayload, specRows: List<SpecRow>,
        mono: Typeface, monoBold: Typeface, sans: Typeface
    ) {
        drawHairline(canvas, padX, dividerY, padX + contentW, dividerY, 0.12f)
        val topY = dividerY + padTop
        val colGap = 56f
        val leftW = ((contentW - colGap) * (1.04f / 2.0f)).roundToInt().toFloat()
        val rightX = padX + leftW + colGap
        val rightW = contentW - leftW - colGap

        canvas.drawText("H&D CHARACTERISTIC CURVE · ZONE I – IX", padX, topY + 12f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = mono; color = alphaWhite(0.40f); textSize = 13f; letterSpacing = 0.17f
        })
        val curveW = min(550f, leftW - 48f)
        drawFramelessHDCurve(canvas, RectF(padX, topY + 42f, padX + curveW, topY + 42f + curveH), params, mono, monoBold)
        drawHairline(canvas, padX + leftW, topY, padX + leftW, topY + max(curveH + 92f, 412f), 0.12f)

        drawSpecTable(canvas, rightX, topY, rightW, specRows, 23f, 13f, 10f, mono, monoBold, sans)
        drawTelemetryGrid(canvas, rightX, topY + 218f, rightW, payload, 198f, 28f, 18f, mono, monoBold)
    }

    private fun drawFramelessHDCurve(canvas: Canvas, rect: RectF, params: DarkroomParams, mono: Typeface, monoBold: Typeface) {
        val gridPaint = Paint().apply { color = alphaWhite(0.08f); strokeWidth = 1f }
        for (c in 0..8) {
            val x = rect.left + rect.width() * c / 8f
            canvas.drawLine(x, rect.top, x, rect.bottom, gridPaint)
        }
        for (r in 0..4) {
            val y = rect.top + rect.height() * r / 4f
            canvas.drawLine(rect.left, y, rect.right, y, gridPaint)
        }

        val steps = 64
        val refPath = Path()
        val activePath = Path()
        val refParams = DarkroomParams.NEUTRAL_DIGITAL_REFERENCE
        for (i in 0..steps) {
            val t = i.toFloat() / steps
            val expLin = 0.18f * 2.0.pow((-4f + t * 8f).toDouble()).toFloat()
            val px = rect.left + t * rect.width()
            val pyRef = rect.bottom - SensitometryMath.evalHDCurve(expLin, refParams) * rect.height()
            val pyAct = rect.bottom - SensitometryMath.evalHDCurve(expLin, params) * rect.height()
            if (i == 0) { refPath.moveTo(px, pyRef); activePath.moveTo(px, pyAct) }
            else { refPath.lineTo(px, pyRef); activePath.lineTo(px, pyAct) }
        }
        canvas.drawPath(refPath, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; color = alphaWhite(0.24f); strokeWidth = 1.8f
            pathEffect = DashPathEffect(floatArrayOf(7f, 7f), 0f)
        })
        canvas.drawPath(activePath, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; color = COLOR_CURVE_SILVER; strokeWidth = 3.6f
            strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
        })

        val zvY = rect.bottom - SensitometryMath.evalHDCurve(0.18f, params) * rect.height()
        canvas.drawCircle(rect.centerX(), zvY, 6.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = COLOR_CRIMSON })
        canvas.drawCircle(rect.centerX(), zvY, 6.5f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; color = Color.rgb(17, 18, 21); strokeWidth = 2f
        })

        val labels = arrayOf("I", "III", "V", "VII", "IX")
        for (i in labels.indices) {
            val lx = rect.left + rect.width() * i / 4f
            canvas.drawText(labels[i], lx, rect.bottom + 28f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = if (i == 2) monoBold else mono
                color = if (i == 2) Color.rgb(224, 68, 76) else alphaWhite(0.42f)
                textSize = 15f; textAlign = Paint.Align.CENTER
            })
        }
    }

    private fun drawSpecTable(
        canvas: Canvas, x: Float, y: Float, width: Float, rows: List<SpecRow>,
        valueSize: Float, rowGap: Float, padBottom: Float,
        mono: Typeface, monoBold: Typeface, sans: Typeface
    ) {
        var curY = y
        for (row in rows) {
            val baseLine = curY + valueSize
            canvas.drawText(row.key, x, baseLine - 2f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = mono; color = alphaWhite(0.42f); textSize = 14f; letterSpacing = 0.13f
            })
            val subPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = sans; color = alphaWhite(0.50f); textSize = 14.5f; textAlign = Paint.Align.RIGHT
            }
            val subW = subPaint.measureText(row.subtitle)
            canvas.drawText(row.subtitle, x + width, baseLine - 1f, subPaint)
            canvas.drawText(row.value, x + width - subW - 12f, baseLine, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = monoBold; color = if (row.isAmber) COLOR_AMBER else COLOR_TEXT_BODY; textSize = valueSize; textAlign = Paint.Align.RIGHT
            })
            val lineY = baseLine + padBottom
            drawHairline(canvas, x, lineY, x + width, lineY, 0.08f)
            curY = lineY + rowGap
        }
    }

    private fun drawTelemetryGrid(
        canvas: Canvas, x: Float, y: Float, width: Float, payload: PlataRecipePayload,
        gaugeW: Float, colGap: Float, rowGap: Float, mono: Typeface, monoBold: Typeface
    ) {
        val colW = (width - colGap) * 0.5f
        val items = listOf("HIGHLIGHTS" to payload.h, "SHADOWS" to payload.s, "GRADE" to payload.g, "GRAIN" to payload.r)
        items.forEachIndexed { idx, (lbl, v) ->
            val col = idx % 2
            val row = idx / 2
            val cx = x + col * (colW + colGap)
            val cy = y + row * (88f + rowGap)
            canvas.drawText(lbl, cx, cy + 11f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = mono; color = alphaWhite(0.42f); textSize = 13f; letterSpacing = 0.14f
            })
            canvas.drawText(String.format(Locale.US, "%+.1f", v), cx, cy + 54f, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = monoBold; color = COLOR_WARM_SILVER; textSize = 38f
            })
            drawMiniTickGauge(canvas, cx, cy + 68f, min(gaugeW, colW), 18f, v)
        }
    }

    private fun drawMiniTickGauge(canvas: Canvas, x: Float, y: Float, width: Float, height: Float, value: Float) {
        val midY = y + height * 0.5f
        val midX = x + width * 0.5f
        val halfSpan = width * 0.44f
        canvas.drawLine(x + width * 0.06f, midY, x + width * 0.94f, midY, Paint().apply { color = alphaWhite(0.18f); strokeWidth = 1f })
        for (i in -5..5) {
            val tx = midX + (i / 5f) * halfSpan
            val hh = if (i % 5 == 0) 4f else 2.5f
            canvas.drawLine(tx, midY - hh, tx, midY + hh, Paint().apply {
                color = if (i == 0) COLOR_CRIMSON else alphaWhite(0.34f); strokeWidth = if (i == 0) 1.6f else 1f
            })
        }
        val px = midX + (value / 5f).coerceIn(-1f, 1f) * halfSpan
        canvas.drawCircle(px, midY, 4.2f, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = COLOR_WARM_SILVER })
    }

    private fun drawFixedFooter(
        canvas: Canvas, padX: Float, contentW: Float, encoded: Ag47R2Codec.EncodedPacket,
        scale: Float, ox: Float, oy: Float, mono: Typeface, monoBold: Typeface
    ) {
        val bandY = 1643f
        val bandH = 44f
        val stripY = 1721f
        val colophonY = 1828f

        // 1. Inscription Band (exact 3-column centered grid, preserves exact `IMPORT IN Ag47` casing)
        drawHairline(canvas, padX, bandY, padX + contentW, bandY, 0.12f)
        drawHairline(canvas, padX, bandY + bandH, padX + contentW, bandY + bandH, 0.12f)
        val textBase = bandY + 27f
        val markPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = monoBold; color = alphaColor(COLOR_CRIMSON, 0.82f); textSize = 14f }
        val sidePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = mono; color = alphaWhite(0.42f); textSize = 12f; letterSpacing = 0.19f }

        canvas.drawText("+", padX + 2f, textBase, markPaint)
        canvas.drawText("ELEMENT 47 · SILVER", padX + 24f, textBase, sidePaint)
        canvas.drawText("A QUIET NOD TO FILM", padX + contentW * 0.5f, textBase, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = mono; color = alphaColor(COLOR_WARM_SILVER, 0.52f); textSize = 12f; letterSpacing = 0.21f; textAlign = Paint.Align.CENTER
        })
        canvas.drawText("+", padX + contentW - 11f, textBase, markPaint)
        canvas.drawText("IMPORT IN Ag47", padX + contentW - 25f, textBase, Paint(sidePaint).apply { textAlign = Paint.Align.RIGHT })

        // 2. Bare Floating 2x41 Tritone Optical Strip (integer-pixel-snapped)
        drawBareTritoneStrip(canvas, padX, stripY, contentW, 64f, encoded.row0, encoded.row1, scale, ox, oy)

        // 3. Single-Line 16px Colophon
        canvas.drawText(encoded.batchCode, padX, colophonY, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = mono; color = alphaColor(COLOR_WARM_SILVER, 0.70f); textSize = 16f; letterSpacing = 0.118f
        })
        canvas.drawText("OFFLINE RECIPE · ZERO WATERMARK", padX + contentW, colophonY, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = mono; color = alphaWhite(0.36f); textSize = 15f; letterSpacing = 0.133f; textAlign = Paint.Align.RIGHT
        })
    }

    private fun drawBareTritoneStrip(
        canvas: Canvas, x0: Float, y0: Float, width: Float, height: Float,
        row0: ByteArray, row1: ByteArray, scale: Float, ox: Float, oy: Float
    ) {
        fun snapRect(l: Float, t: Float, r: Float, b: Float): RectF {
            val px0 = (ox + l * scale).roundToInt().toFloat()
            val py0 = (oy + t * scale).roundToInt().toFloat()
            val px1 = (ox + r * scale).roundToInt().toFloat()
            val py1 = (oy + b * scale).roundToInt().toFloat()
            return RectF((px0 - ox) / scale, (py0 - oy) / scale, max(px0 + 1f, px1 - ox) / scale, max(py0 + 1f, py1 - oy) / scale)
        }

        val pilotX = 12f
        val anchorW = 18f
        val anchorGap = 16f
        val anchorLeftX = 34f
        val gridX0 = anchorLeftX + anchorW + anchorGap
        val gridX1 = width - anchorLeftX - anchorW - anchorGap
        val gridW = gridX1 - gridX0
        val cols = 41
        val gapX = 4.8f
        val gapY = 6.0f
        val cellW = (gridW - gapX * (cols - 1)) / cols
        val coreH = 46f
        val barTop = height - coreH - 4f
        val cellH = (coreH - gapY) / 2f

        for (c in 0..cols) {
            val tx = when (c) {
                0 -> gridX0
                cols -> gridX1
                else -> gridX0 + c * (cellW + gapX) - gapX * 0.5f
            }
            val th = if (c % 5 == 0) 8f else 4f
            val op = if (c % 5 == 0) 0.55f else 0.22f
            canvas.drawLine(x0 + tx, y0 + barTop - 6f - th, x0 + tx, y0 + barTop - 6f, Paint().apply {
                color = alphaColor(COLOR_WARM_SILVER, op); strokeWidth = 1.1f
            })
        }

        val fillPaint = Paint().apply { isAntiAlias = false; style = Paint.Style.FILL }
        val strokePaint = Paint().apply { isAntiAlias = false; style = Paint.Style.STROKE; color = alphaWhite(0.20f); strokeWidth = 0.9f }
        val anchorStroke = Paint().apply { isAntiAlias = false; style = Paint.Style.STROKE; color = alphaWhite(0.28f); strokeWidth = 0.9f }

        val segGap = 2f
        val segH = (coreH - segGap * 2f) / 3f
        val anchors = arrayOf(anchorLeftX to intArrayOf(0, 1, 2), (width - anchorLeftX - anchorW) to intArrayOf(2, 1, 0))
        for ((ax, order) in anchors) {
            for (i in order.indices) {
                val tone = order[i]
                val sy = barTop + i * (segH + segGap)
                val rect = snapRect(x0 + ax, y0 + sy, x0 + ax + anchorW, y0 + sy + segH)
                fillPaint.color = TONE_COLORS[tone]
                canvas.drawRect(rect, fillPaint)
                if (tone == 0) canvas.drawRect(rect, anchorStroke)
            }
        }

        drawHairline(canvas, x0 + gridX0 - anchorGap * 0.5f, y0 + barTop, x0 + gridX0 - anchorGap * 0.5f, y0 + barTop + coreH, 0.14f)
        drawHairline(canvas, x0 + gridX1 + anchorGap * 0.5f, y0 + barTop, x0 + gridX1 + anchorGap * 0.5f, y0 + barTop + coreH, 0.14f)

        val rowsData = arrayOf(row0, row1)
        for (r in 0..1) {
            val cy = barTop + r * (cellH + gapY)
            for (c in 0 until cols) {
                val tone = rowsData[r][c].toInt()
                val cx = gridX0 + c * (cellW + gapX)
                val rect = snapRect(x0 + cx, y0 + cy, x0 + cx + cellW, y0 + cy + cellH)
                fillPaint.color = TONE_COLORS[tone]
                canvas.drawRect(rect, fillPaint)
                if (tone == 0) canvas.drawRect(rect, strokePaint)
            }
        }

        val midY = y0 + barTop + coreH * 0.5f
        val dotFill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = COLOR_CRIMSON }
        val dotRing = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; color = alphaColor(COLOR_CRIMSON, 0.48f); strokeWidth = 1.2f }
        for (px in floatArrayOf(x0 + pilotX, x0 + width - pilotX)) {
            canvas.drawCircle(px, midY, 5.0f, dotFill)
            canvas.drawCircle(px, midY, 9.5f, dotRing)
        }
    }

    private fun splitTitleIntoTwoLines(title: String): List<String> {
        val parts = title.split(" ").filter { it.isNotEmpty() }
        if (parts.size >= 2) {
            val mid = max(1, parts.size / 2)
            return listOf(parts.subList(0, mid).joinToString(" "), parts.subList(mid, parts.size).joinToString(" "))
        }
        return if (title.length > 8) {
            val split = (title.length + 1) / 2
            listOf(title.substring(0, split), title.substring(split))
        } else listOf(title)
    }

    private fun drawHairline(canvas: Canvas, x0: Float, y0: Float, x1: Float, y1: Float, alpha: Float) {
        canvas.drawLine(x0, y0, x1, y1, Paint().apply { color = alphaWhite(alpha); strokeWidth = 1f })
    }

    private fun wrapTitleIntoTwoLines(title: String, maxWidth: Float, baseSize: Float, typeface: Typeface): List<String> {
        val measurePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.typeface = typeface; textSize = baseSize
        }
        val singleLineCap = maxWidth / 0.55f
        if (measurePaint.measureText(title) <= singleLineCap) {
            return listOf(title)
        }
        var bestL1 = ""
        var bestL2 = ""
        var bestMax = Float.MAX_VALUE
        val parts = title.split(" ").filter { it.isNotEmpty() }
        if (parts.size >= 2) {
            for (split in 1 until parts.size) {
                val l1 = parts.subList(0, split).joinToString(" ")
                val l2 = parts.subList(split, parts.size).joinToString(" ")
                val m = max(measurePaint.measureText(l1), measurePaint.measureText(l2))
                if (m < bestMax) {
                    bestMax = m; bestL1 = l1; bestL2 = l2
                }
            }
        }
        if (title.length >= 2 && bestMax > singleLineCap) {
            for (idx in 1 until title.length) {
                val l1 = title.substring(0, idx).trim()
                val l2 = title.substring(idx).trim()
                if (l1.isEmpty() || l2.isEmpty()) continue
                val m = max(measurePaint.measureText(l1), measurePaint.measureText(l2))
                if (m < bestMax) {
                    bestMax = m; bestL1 = l1; bestL2 = l2
                }
            }
        }
        return if (bestL1.isNotEmpty() && bestL2.isNotEmpty()) listOf(bestL1, bestL2) else listOf(title)
    }

    private fun drawFittedText(canvas: Canvas, text: String, x: Float, baselineY: Float, maxWidth: Float, baseSize: Float, typeface: Typeface, color: Int) {
        val p = android.text.TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
            this.typeface = typeface; this.color = color; textSize = baseSize
        }
        val measured = p.measureText(text)
        if (measured > maxWidth && measured > 1f) {
            p.textSize = (baseSize * (maxWidth / measured).coerceAtLeast(0.48f))
        }
        val fitted = android.text.TextUtils.ellipsize(text, p, maxWidth, android.text.TextUtils.TruncateAt.END).toString()
        canvas.drawText(fitted, x, baselineY, p)
    }
}
