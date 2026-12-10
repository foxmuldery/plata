package com.plata.darkroom.data

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.DashPathEffect
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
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
import org.json.JSONObject
import java.util.Base64
import java.util.Locale
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.roundToInt

/**
 * Compact (~90-120 byte), 100% offline cross-platform film recipe payload wire-compatible
 * with Ag47 iOS via QR PNG, `Ag47-R1:...` short codes (plus legacy `PLATA-R1:` / `PLATA1:` decode), and `plata://recipe?d=...`.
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
                val score = kotlin.math.abs(stock.filmWeightR - params.filmWeightR) * 2.0f +
                    kotlin.math.abs(stock.filmWeightG - params.filmWeightG) * 2.0f +
                    kotlin.math.abs(stock.filmWeightB - params.filmWeightB) * 2.0f +
                    kotlin.math.abs(stock.grainStrength - params.grainStrength) * 8.0f +
                    kotlin.math.abs(stock.grainMorphology - params.grainMorphology) +
                    kotlin.math.abs(stock.baseContrast - params.baseContrast) * 0.6f +
                    kotlin.math.abs(stock.halationGlow - params.halationGlow) * 1.2f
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

object RecipeShareCodec {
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

    fun encodeDeepLink(payload: PlataRecipePayload): String =
        PlataRecipePayload.URL_PREFIX + encodeToken(payload)

    fun decode(rawText: String): PlataRecipePayload {
        val trimmed = rawText.trim()
        require(trimmed.isNotEmpty()) { "未识别到有效的 Ag47 胶片配方口令或二维码" }

        val token = urlRegex.find(trimmed)?.groupValues?.getOrNull(1)
            ?: codeRegex.find(trimmed)?.groupValues?.getOrNull(1)
            ?: if (rawTokenRegex.matches(trimmed)) trimmed else null
            ?: throw IllegalArgumentException("未识别到有效的 Ag47 胶片配方口令或二维码")

        val decodedBytes = Base64.getUrlDecoder().decode(token)
        val jsonStr = String(decodedBytes, Charsets.UTF_8)
        val fields = parseFlatJsonObject(jsonStr)
        val ver = fields["v"]?.toIntOrNull() ?: 1
        require(ver <= 1) { "配方版本 v$ver 需要更新 Ag47 后导入" }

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

    /** Lightweight zero-dependency flat JSON object parser (runs identically on Android runtime & local JVM tests). */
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
                } else {
                    sb.append(ch)
                }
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
            val value = if (i < n && json[i] == '"') {
                readString()
            } else {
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

    /** Generates a razor-sharp QR bitmap via Apache 2.0 ZXing core. */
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

    /** Decodes a PLATA recipe QR code directly from a gallery screenshot or recipe card Bitmap. */
    fun decodeFromBitmap(source: Bitmap): PlataRecipePayload {
        // Downsample overly massive screenshots to <= 1600px long edge for fast reliable ZXing decoding
        val maxEdge = maxOf(source.width, source.height)
        val bmp = if (maxEdge > 1600) {
            val scale = 1600f / maxEdge
            Bitmap.createScaledBitmap(
                source,
                (source.width * scale).roundToInt().coerceAtLeast(64),
                (source.height * scale).roundToInt().coerceAtLeast(64),
                true
            )
        } else {
            source
        }
        val pixels = IntArray(bmp.width * bmp.height)
        bmp.getPixels(pixels, 0, bmp.width, 0, 0, bmp.width, bmp.height)
        val rgbSource = RGBLuminanceSource(bmp.width, bmp.height, pixels)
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

        if (bmp !== source) bmp.recycle()
        require(!resultText.isNullOrBlank()) { "图片中未检测到 Ag47 配方二维码，请确认二维码清晰完整" }
        return decode(resultText)
    }
}

/**
 * Renders the 1440x1920 3:4 German Precision Optical Archival Darkroom Recipe Card
 * matching PLATA iOS 1:1 for Xiaohongshu Dual-Image Flow (Photo 1 clean print + Photo 2 Recipe Card).
 */
object DarkroomRecipeCardRenderer {
    fun renderCard(
        payload: PlataRecipePayload,
        previewPrint: Bitmap?,
        cardWidth: Int = 1440,
        cardHeight: Int = 1920
    ): Bitmap {
        val bmp = Bitmap.createBitmap(cardWidth, cardHeight, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val w = cardWidth.toFloat()
        val h = cardHeight.toFloat()
        val s = w / 1440f
        val pad = 88f * s

        val params = payload.toDarkroomParams()
        val base = payload.resolvedBaseStock()
        val filter = payload.resolvedFilter()
        val qrBmp = RecipeShareCodec.generateQRCodeBitmap(payload, (320 * s).roundToInt().coerceAtLeast(120))

        // 1. Matte anodized charcoal archival plate (#131417)
        canvas.drawColor(Color.rgb(19, 20, 23))

        val strokePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            color = Color.argb(38, 255, 255, 255)
            strokeWidth = 2f * s
        }
        canvas.drawRect(40f * s, 40f * s, w - 40f * s, h - 40f * s, strokePaint)

        // 2. Top Header
        val redPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(200, 35, 44) }
        canvas.drawCircle(pad + 11f * s, 103f * s, 11f * s, redPaint)

        val monoBold = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            color = Color.rgb(230, 230, 230)
            textSize = 28f * s
            letterSpacing = 0.12f
        }
        canvas.drawText("Ag47  ·  DARKROOM RECIPE SHEET", pad + 38f * s, 113f * s, monoBold)

        val monoDim = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.MONOSPACE
            color = Color.rgb(142, 142, 146)
            textSize = 21f * s
            textAlign = Paint.Align.RIGHT
        }
        canvas.drawText("35mm SILVER-HALIDE", w - pad, 112f * s, monoDim)

        canvas.drawLine(pad, 152f * s, w - pad, 152f * s, strokePaint)

        // 3. Recipe Title & Emulsion
        val titlePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            color = Color.rgb(248, 248, 248)
            textSize = 56f * s
        }
        canvas.drawText(payload.displayTitle().uppercase(Locale.US), pad, 236f * s, titlePaint)

        val subPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.MONOSPACE
            color = Color.rgb(168, 168, 172)
            textSize = 23f * s
        }
        canvas.drawText("BASE EMULSION · ${base.name} (ISO ${base.iso})  ·  ${base.displayNameZh}", pad, 286f * s, subPaint)

        // 4. Center Hero Row: Left Preview Contact Print | Right Real H&D Characteristic Curve
        val heroTop = 336f * s
        val heroH = 560f * s
        val leftW = 460f * s
        val gap = 42f * s
        val rightX = pad + leftW + gap
        val rightW = w - pad - rightX

        val wellFill = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(12, 13, 15) }
        val previewRect = RectF(pad, heroTop, pad + leftW, heroTop + heroH)
        canvas.drawRect(previewRect, wellFill)
        canvas.drawRect(previewRect, strokePaint)

        if (previewPrint != null && previewPrint.width > 0 && previewPrint.height > 0) {
            val inset = 22f * s
            val availW = previewRect.width() - inset * 2
            val availH = previewRect.height() - inset * 2
            val fitScale = minOf(availW / previewPrint.width, availH / previewPrint.height)
            val dw = previewPrint.width * fitScale
            val dh = previewPrint.height * fitScale
            val dst = RectF(
                previewRect.centerX() - dw * 0.5f,
                previewRect.centerY() - dh * 0.5f,
                previewRect.centerX() + dw * 0.5f,
                previewRect.centerY() + dh * 0.5f
            )
            canvas.drawBitmap(previewPrint, null, dst, Paint(Paint.FILTER_BITMAP_FLAG))
            canvas.drawRect(dst, strokePaint)
        }

        // H&D Curve box
        val curveRect = RectF(rightX, heroTop, rightX + rightW, heroTop + heroH)
        drawHDCurveBox(canvas, curveRect, params, s)

        // 5. Architecture 4-Tile Row
        val tileTop = heroTop + heroH + 46f * s
        val tileGap = 24f * s
        val tileW = (w - pad * 2 - tileGap * 3) / 4f
        val tileH = 138f * s
        val archTiles = listOf(
            Triple("FILTER", filter.code, filter.labelZh),
            Triple("CHEMISTRY", payload.resolvedChemistry().code, "${payload.resolvedChemistry().shortZh}显影"),
            Triple("TONING", payload.resolvedToning().code, "${payload.resolvedToning().labelZh}相纸"),
            Triple("MOUNT", payload.m, "${payload.resolvedMatStyle().shortZh}装裱")
        )
        archTiles.forEachIndexed { idx, (lbl, vTxt, subTxt) ->
            val tx = pad + idx * (tileW + tileGap)
            val r = RectF(tx, tileTop, tx + tileW, tileTop + tileH)
            canvas.drawRect(r, Paint().apply { color = Color.rgb(24, 25, 29) })
            canvas.drawRect(r, strokePaint)
            canvas.drawText(lbl, tx + 20f * s, tileTop + 34f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = Typeface.MONOSPACE; color = Color.rgb(128, 128, 132); textSize = 17f * s
            })
            canvas.drawText(vTxt, tx + 20f * s, tileTop + 76f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
                color = if (idx == 0 && filter != OpticalColorFilter.OFF) Color.rgb(245, 200, 92) else Color.rgb(235, 235, 235)
                textSize = 28f * s
            })
            canvas.drawText(subTxt, tx + 20f * s, tileTop + 114f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = Color.rgb(164, 164, 168); textSize = 19f * s
            })
        }

        // 6. Vernier Matrix
        val vernierTop = tileTop + tileH + 46f * s
        val vernierH = 344f * s
        val vernierRect = RectF(pad, vernierTop, w - pad, vernierTop + vernierH)
        canvas.drawRect(vernierRect, Paint().apply { color = Color.rgb(14, 15, 18) })
        canvas.drawRect(vernierRect, strokePaint)

        val rows = listOf(
            Triple("HIGHLIGHTS", "高光调节", payload.h),
            Triple("SHADOWS", "低光调节", payload.s),
            Triple("GRADE", "反差号数", payload.g),
            Triple("GRAIN", "银盐颗粒", payload.r)
        )
        rows.forEachIndexed { i, (eng, zh, v) ->
            val ry = vernierTop + 28f * s + i * 76f * s
            drawVernierRow(canvas, pad + 34f * s, ry, w - pad * 2 - 68f * s, eng, zh, v, s)
        }

        // 7. Bottom Footer with Offline QR
        val footerTop = vernierTop + vernierH + 48f * s
        canvas.drawLine(pad, footerTop, w - pad, footerTop, strokePaint)

        val qrBoxSize = 296f * s
        val qrBox = RectF(pad, footerTop + 36f * s, pad + qrBoxSize, footerTop + 36f * s + qrBoxSize)
        canvas.drawRect(qrBox, Paint().apply { color = Color.rgb(244, 242, 238) })
        val qrInset = 18f * s
        val qrDst = RectF(qrBox.left + qrInset, qrBox.top + qrInset, qrBox.right - qrInset, qrBox.bottom - qrInset)
        canvas.drawBitmap(qrBmp, Rect(0, 0, qrBmp.width, qrBmp.height), qrDst, Paint().apply { isFilterBitmap = false })
        qrBmp.recycle()

        val infoX = pad + qrBoxSize + 48f * s
        canvas.drawText("IMPORT INTO Ag47 · 离线扫码复刻", infoX, footerTop + 78f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            color = Color.rgb(240, 240, 240); textSize = 27f * s
        })
        val descPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(174, 174, 178); textSize = 24f * s
        }
        canvas.drawText("打开 Ag47 → 胶卷清单 → 导入配方 → 相册识码", infoX, footerTop + 128f * s, descPaint)
        canvas.drawText("直接载入此完整黑白暗房曲线与颗粒参数", infoX, footerTop + 164f * s, descPaint)

        val pillRect = RectF(infoX, footerTop + 210f * s, w - pad, footerTop + 266f * s)
        canvas.drawRect(pillRect, Paint().apply { color = Color.rgb(28, 29, 33) })
        canvas.drawRect(pillRect, strokePaint)
        val summary = String.format(
            Locale.US, "%s · %s · H%+.1f S%+.1f G%+.1f GR%+.1f",
            base.name, filter.code, payload.h, payload.s, payload.g, payload.r
        )
        canvas.drawText(summary, infoX + 20f * s, footerTop + 247f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
            color = Color.rgb(245, 232, 196); textSize = 21f * s
        })
        canvas.drawText("100% OFFLINE RECIPE  ·  ZERO WATERMARK PRINT", infoX, footerTop + 314f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.MONOSPACE; color = Color.rgb(118, 118, 122); textSize = 18f * s
        })

        return bmp
    }

    private fun drawHDCurveBox(canvas: Canvas, rect: RectF, params: DarkroomParams, s: Float) {
        canvas.drawRect(rect, Paint().apply { color = Color.rgb(12, 13, 15) })
        canvas.drawRect(rect, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; color = Color.argb(40, 255, 255, 255); strokeWidth = 1.8f * s
        })
        canvas.drawText("H&D CHARACTERISTIC CURVE", rect.left + 28f * s, rect.top + 44f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD); color = Color.rgb(198, 198, 202); textSize = 20f * s
        })

        val plot = RectF(rect.left + 36f * s, rect.top + 76f * s, rect.right - 36f * s, rect.bottom - 58f * s)
        val gridPaint = Paint().apply { color = Color.argb(22, 255, 255, 255); strokeWidth = 1f * s }
        for (c in 0..8) {
            val x = plot.left + plot.width() * c / 8f
            canvas.drawLine(x, plot.top, x, plot.bottom, gridPaint)
        }
        for (r in 0..4) {
            val y = plot.top + plot.height() * r / 4f
            canvas.drawLine(plot.left, y, plot.right, y, gridPaint)
        }

        // Reference dashed linear curve
        val refPath = Path()
        val refParams = DarkroomParams.NEUTRAL_DIGITAL_REFERENCE
        val steps = 64
        for (i in 0..steps) {
            val t = i.toFloat() / steps
            val ev = -4f + t * 8f
            val yVal = SensitometryMath.evalHDCurve(0.18f * 2.0.pow(ev.toDouble()).toFloat(), refParams)
            val px = plot.left + t * plot.width()
            val py = plot.bottom - yVal * plot.height()
            if (i == 0) refPath.moveTo(px, py) else refPath.lineTo(px, py)
        }
        canvas.drawPath(refPath, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; color = Color.argb(62, 255, 255, 255); strokeWidth = 2f * s
            pathEffect = DashPathEffect(floatArrayOf(8f * s, 8f * s), 0f)
        })

        // Active recipe curve
        val activePath = Path()
        for (i in 0..steps) {
            val t = i.toFloat() / steps
            val ev = -4f + t * 8f
            val yVal = SensitometryMath.evalHDCurve(0.18f * 2.0.pow(ev.toDouble()).toFloat(), params)
            val px = plot.left + t * plot.width()
            val py = plot.bottom - yVal * plot.height()
            if (i == 0) activePath.moveTo(px, py) else activePath.lineTo(px, py)
        }
        canvas.drawPath(activePath, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE; color = Color.rgb(245, 236, 214); strokeWidth = 4.5f * s
            strokeCap = Paint.Cap.ROUND; strokeJoin = Paint.Join.ROUND
        })

        val zvY = SensitometryMath.evalHDCurve(0.18f, params)
        canvas.drawCircle(plot.centerX(), plot.bottom - zvY * plot.height(), 7f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(200, 35, 44)
        })
    }

    private fun drawVernierRow(
        canvas: Canvas,
        x: Float,
        y: Float,
        width: Float,
        eng: String,
        zh: String,
        value: Float,
        s: Float
    ) {
        canvas.drawText(eng, x, y + 28f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD); color = Color.rgb(220, 220, 224); textSize = 21f * s
        })
        canvas.drawText(zh, x + 178f * s, y + 28f * s, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(140, 140, 145); textSize = 20f * s
        })

        val barX = x + 310f * s
        val barW = width - 440f * s
        val barY = y + 18f * s
        canvas.drawRect(barX, barY, barX + barW, barY + 10f * s, Paint().apply { color = Color.rgb(42, 42, 46) })

        val midX = barX + barW * 0.5f
        canvas.drawRect(midX - 1.5f * s, barY - 6f * s, midX + 1.5f * s, barY + 16f * s, Paint().apply {
            color = Color.rgb(200, 35, 44)
        })

        val norm = (value / 5f).coerceIn(-1f, 1f)
        if (abs(norm) > 0.01f) {
            val l = if (norm >= 0f) midX else midX + norm * (barW * 0.5f)
            val r = if (norm >= 0f) midX + norm * (barW * 0.5f) else midX
            canvas.drawRect(l, barY, r, barY + 10f * s, Paint().apply { color = Color.rgb(245, 232, 196) })
        }
        val knobX = midX + norm * (barW * 0.5f)
        canvas.drawRect(knobX - 5f * s, barY - 5f * s, knobX + 5f * s, barY + 15f * s, Paint().apply {
            color = Color.rgb(235, 235, 235)
        })

        canvas.drawText(
            String.format(Locale.US, "%+.1f", value),
            x + width,
            y + 29f * s,
            Paint(Paint.ANTI_ALIAS_FLAG).apply {
                typeface = Typeface.create(Typeface.MONOSPACE, Typeface.BOLD)
                color = if (abs(value) > 0.05f) Color.rgb(245, 232, 196) else Color.rgb(140, 140, 145)
                textSize = 25f * s
                textAlign = Paint.Align.RIGHT
            }
        )
    }
}
