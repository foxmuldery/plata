package com.plata.darkroom.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.model.FilmRecipe
import java.util.Locale

private data class CartonPalette(
    val board: Color,
    val ink: Color,
    val mutedInk: Color,
    val secondary: Color,
    val accent: Color,
    val railBg: Color
)

private fun cartonPaletteFor(stockId: String): CartonPalette = when (stockId) {
    "pan_50" -> CartonPalette(
        board = Color(0xFFE8E4DC),     // Archival Ivory
        ink = Color(0xFF17191D),       // Graphite
        mutedInk = Color(0xFF5C6068),
        secondary = Color(0xFF959BA3), // Steel Silver
        accent = PlataMaterialColors.CrimsonAccent,
        railBg = Color(0xFF1A1C20)
    )
    "ortho_100" -> CartonPalette(
        board = Color(0xFF1C2D40),     // Deep Cobalt Slate
        ink = Color(0xFFF0EBE1),       // Chalk Cream
        mutedInk = Color(0xFFA6B8CA),
        secondary = Color(0xFF7992AA),
        accent = Color(0xFF7AB294),    // Orthochromatic green band
        railBg = Color(0xFF101B28)
    )
    "street_400" -> CartonPalette(
        board = Color(0xFF1A1B1F),     // Matte Charcoal
        ink = Color(0xFFECEEF2),       // Satin Aluminum
        mutedInk = Color(0xFF989DA6),
        secondary = Color(0xFFD6D9DF),
        accent = PlataMaterialColors.CrimsonAccent,
        railBg = Color(0xFF0E0F12)
    )
    "cine_250" -> CartonPalette(
        board = Color(0xFF162529),     // Deep Slate Petrol
        ink = Color(0xFFCFD6DC),       // Tungsten Silver
        mutedInk = Color(0xFF889BA2),
        secondary = Color(0xFF6B687A), // Selenium Slate
        accent = Color(0xFFAABACC),
        railBg = Color(0xFF0C1619)
    )
    "noir_1600" -> CartonPalette(
        board = Color(0xFF0C0D10),     // Obsidian Black
        ink = Color(0xFFF2F3F5),       // Titanium White
        mutedInk = Color(0xFF9498A0),
        secondary = Color(0xFF2E3038),
        accent = PlataMaterialColors.CrimsonAccent,
        railBg = Color(0xFF070709)
    )
    "grit_3200" -> CartonPalette(
        board = Color(0xFF36383E),     // Raw Concrete
        ink = Color(0xFFF2F3F5),
        mutedInk = Color(0xFFB9BDC4),
        secondary = Color(0xFF121316),
        accent = PlataMaterialColors.CrimsonAccent,
        railBg = Color(0xFF101114)
    )
    "deep_sky_r25" -> CartonPalette(
        board = Color(0xFF921820),     // Deep Ruby R25 Glass
        ink = Color(0xFFF8F6F2),
        mutedInk = Color(0xFFEBC6C6),
        secondary = Color(0xFF121012),
        accent = Color(0xFFF8F6F2),
        railBg = Color(0xFF140C0E)
    )
    "selenium_gallery" -> CartonPalette(
        board = Color(0xFF1F1B27),     // Archival Selenium Plum
        ink = Color(0xFFECEAF0),
        mutedInk = Color(0xFFAEA8BA),
        secondary = Color(0xFF9E98AE),
        accent = Color(0xFFD4C4A2),
        railBg = Color(0xFF100E15)
    )
    "warm_baryta" -> CartonPalette(
        board = Color(0xFF3A2E25),     // Espresso Chlorobromide
        ink = Color(0xFFF6EFE2),
        mutedInk = Color(0xFFD0C0AC),
        secondary = Color(0xFFE8D6B8),
        accent = Color(0xFFE0943E),    // O2 Amber Glass
        railBg = Color(0xFF1C1611)
    )
    "high_key_air" -> CartonPalette(
        board = Color(0xFFF2F3F4),     // Alabaster Gallery White
        ink = Color(0xFF1C1F23),
        mutedInk = Color(0xFF70767E),
        secondary = Color(0xFFC4CCD2),
        accent = Color(0xFF529E7A),    // G11 Green Glass
        railBg = Color(0xFF24272C)
    )
    else -> CartonPalette(
        board = Color(0xFF222429),     // Custom Darkroom Lab Carbon
        ink = Color(0xFFEBECF0),
        mutedInk = Color(0xFF969AA2),
        secondary = Color(0xFFEBECE8),
        accent = PlataMaterialColors.CrimsonAccent,
        railBg = Color(0xFF111215)
    )
}

private fun batchCodeFor(recipe: FilmRecipe): String = when (recipe.id) {
    "pan_50" -> "P-050"
    "ortho_100" -> "O-100"
    "street_400" -> "S-400"
    "cine_250" -> "C-250"
    "noir_1600" -> "N-1600"
    "grit_3200" -> "G-3200"
    "deep_sky_r25" -> "R-250"
    "selenium_gallery" -> "SL-100"
    "warm_baryta" -> "WB-200"
    "high_key_air" -> "HK-100"
    else -> "LAB-01"
}

private fun isoDinStampFor(recipe: FilmRecipe): String = when (recipe.id) {
    "pan_50" -> "ISO 50/18°"
    "ortho_100" -> "ISO 100/21°"
    "street_400" -> "ISO 400/27°"
    "cine_250" -> "ISO 250/25°"
    "noir_1600" -> "ISO 1600/33°"
    "grit_3200" -> "ISO 3200/36°"
    "deep_sky_r25" -> "R25 · 200"
    "selenium_gallery" -> "Y2 · SEL"
    "warm_baryta" -> "O2 · WARM"
    "high_key_air" -> "G11 · AIR"
    else -> recipe.isoLabel.take(11)
}

/**
 * 1:1 Android port of iOS FilmBoxArtView.swift.
 * Every 35mm emulsion has its own Swiss/German industrial carton artwork with paperboard
 * fiber grain, fold creases, top semicircular tuck-flap thumb-notch, 35mm sprocket rail,
 * cassette spool glyph, dual ISO/DIN markings, and 3D carton contact shadow.
 */
@Composable
fun FilmBoxArtCard(
    recipe: FilmRecipe,
    compact: Boolean = false,
    modifier: Modifier = Modifier
) {
    val p = cartonPaletteFor(recipe.id)
    val isLight = recipe.id == "pan_50" || recipe.id == "high_key_air"
    val shape = RoundedCornerShape(6.dp)

    Box(
        modifier = modifier
            .width(if (compact) 104.dp else 114.dp)
            .height(if (compact) 68.dp else 74.dp)
    ) {
        // Subtle 3D physical carton side & bottom thickness + contact shadow
        Box(
            modifier = Modifier
                .fillMaxSize()
                .offset(x = 2.5.dp, y = 3.dp)
                .clip(shape)
                .background(Color.Black.copy(alpha = 0.75f))
        )

        Box(
            modifier = Modifier
                .fillMaxSize()
                .shadow(elevation = 6.dp, shape = shape, ambientColor = Color.Black, spotColor = Color.Black)
                .clip(shape)
                .background(p.board)
        ) {
            // 1. Stock-specific Swiss/German geometric artwork
            Canvas(modifier = Modifier.fillMaxSize()) {
                val railH = 13.dp.toPx()
                when (recipe.id) {
                    "pan_50" -> {
                        val center = Offset(size.width * 0.24f, size.height * 0.50f)
                        listOf(12.dp, 21.dp, 30.dp).forEach { rDp ->
                            drawCircle(
                                color = p.secondary.copy(alpha = 0.55f),
                                radius = rDp.toPx(),
                                center = center,
                                style = Stroke(width = 0.6.dp.toPx())
                            )
                        }
                        drawLine(p.ink.copy(alpha = 0.16f), Offset(8.dp.toPx(), center.y), Offset(size.width - 8.dp.toPx(), center.y), 0.5.dp.toPx())
                        drawLine(p.ink.copy(alpha = 0.16f), Offset(center.x, 8.dp.toPx()), Offset(center.x, size.height - railH - 1.dp.toPx()), 0.5.dp.toPx())
                        drawCircle(color = p.accent, radius = 2.5.dp.toPx(), center = center)
                    }
                    "ortho_100" -> {
                        val barY = size.height * 0.28f
                        val pad = 11.dp.toPx()
                        val stepW = (size.width - pad * 2f) / 6f
                        for (i in 0 until 6) {
                            val tone = 0.20f + i * 0.13f
                            drawRect(
                                color = Color(tone, tone, tone, 0.75f),
                                topLeft = Offset(pad + i * stepW, barY),
                                size = Size(stepW - 1.5.dp.toPx(), 5.dp.toPx())
                            )
                        }
                        drawRect(
                            color = p.accent.copy(alpha = 0.90f),
                            topLeft = Offset.Zero,
                            size = Size(5.dp.toPx(), size.height - railH)
                        )
                    }
                    "street_400" -> {
                        val diag = Path().apply {
                            moveTo(size.width * 0.58f, 0f)
                            lineTo(size.width, 0f)
                            lineTo(size.width, size.height - railH)
                            lineTo(size.width * 0.36f, size.height - railH)
                            close()
                        }
                        drawPath(diag, color = Color.White.copy(alpha = 0.06f))
                        drawRect(
                            color = p.accent,
                            topLeft = Offset(5.dp.toPx(), 8.dp.toPx()),
                            size = Size(2.6.dp.toPx(), size.height - 25.dp.toPx())
                        )
                        val rx = size.width - 14.dp.toPx()
                        val tick = Path().apply {
                            moveTo(rx - 7.dp.toPx(), 18.dp.toPx())
                            lineTo(rx, 18.dp.toPx())
                            lineTo(rx, 25.dp.toPx())
                        }
                        drawPath(tick, color = p.secondary.copy(alpha = 0.45f), style = Stroke(width = 0.8.dp.toPx()))
                    }
                    "cine_250" -> {
                        drawRect(
                            color = p.secondary.copy(alpha = 0.32f),
                            topLeft = Offset(0f, size.height * 0.30f),
                            size = Size(size.width, 14.dp.toPx())
                        )
                        val yGate = 21.dp.toPx()
                        drawLine(p.accent.copy(alpha = 0.42f), Offset(11.dp.toPx(), yGate), Offset(size.width - 11.dp.toPx(), yGate), 0.7.dp.toPx())
                        drawLine(p.accent.copy(alpha = 0.42f), Offset(size.width * 0.5f, 18.dp.toPx()), Offset(size.width * 0.5f, 24.dp.toPx()), 0.7.dp.toPx())
                    }
                    "noir_1600" -> {
                        for (i in 0 until 5) {
                            val x = size.width * 0.62f + i * 8.dp.toPx()
                            drawRect(
                                color = Color.White.copy(alpha = if (i % 2 == 0) 0.12f else 0.04f),
                                topLeft = Offset(x, 0f),
                                size = Size(3.5.dp.toPx(), size.height - railH)
                            )
                        }
                        drawRect(
                            color = p.accent.copy(alpha = 0.92f),
                            topLeft = Offset(0f, size.height - 19.dp.toPx()),
                            size = Size(size.width, 6.dp.toPx())
                        )
                    }
                    "grit_3200" -> {
                        var seed = 0x3200BEEF.toInt()
                        val blockX = size.width * 0.54f
                        val usableW = (size.width - blockX - 6.dp.toPx()).coerceAtLeast(8f)
                        val usableH = (size.height - 24.dp.toPx()).coerceAtLeast(8f)
                        for (i in 0 until 110) {
                            seed = seed * 1664525 + 1013904223
                            val u = ((seed ushr 8) and 0x3FF) / 1024f
                            seed = seed * 1664525 + 1013904223
                            val v = ((seed ushr 8) and 0x3FF) / 1024f
                            val sz = if ((seed and 1) == 0) 2.dp.toPx() else 1.3.dp.toPx()
                            drawRect(
                                color = if ((seed and 2) == 0) Color.White.copy(alpha = 0.28f) else Color.Black.copy(alpha = 0.55f),
                                topLeft = Offset(blockX + u * usableW, 8.dp.toPx() + v * usableH),
                                size = Size(sz, sz)
                            )
                        }
                        val corner = Path().apply {
                            moveTo(size.width - 20.dp.toPx(), 0f)
                            lineTo(size.width, 0f)
                            lineTo(size.width, 20.dp.toPx())
                            close()
                        }
                        drawPath(corner, color = p.accent)
                    }
                    "deep_sky_r25" -> {
                        val slash = Path().apply {
                            moveTo(size.width * 0.45f, 0f)
                            lineTo(size.width, 0f)
                            lineTo(size.width, size.height - railH)
                            lineTo(size.width * 0.72f, size.height - railH)
                            close()
                        }
                        drawPath(slash, color = p.secondary.copy(alpha = 0.82f))
                        drawCircle(
                            color = p.accent.copy(alpha = 0.82f),
                            radius = 6.dp.toPx(),
                            center = Offset(size.width - 14.dp.toPx(), size.height - railH - 11.dp.toPx()),
                            style = Stroke(width = 1.3.dp.toPx())
                        )
                    }
                    "selenium_gallery" -> {
                        drawRect(color = p.accent.copy(alpha = 0.85f), topLeft = Offset.Zero, size = Size(5.dp.toPx(), size.height - railH))
                        for (i in 0 until 5) {
                            val tone = 0.18f + i * 0.18f
                            drawRect(
                                color = Color(tone, tone, tone),
                                topLeft = Offset(size.width - 50.dp.toPx() + i * 8.dp.toPx(), size.height - railH - 9.dp.toPx()),
                                size = Size(6.5.dp.toPx(), 4.dp.toPx())
                            )
                        }
                    }
                    "warm_baryta" -> {
                        drawRect(color = p.secondary.copy(alpha = 0.18f), topLeft = Offset(0f, size.height * 0.27f), size = Size(size.width, 12.dp.toPx()))
                        drawRect(color = p.accent.copy(alpha = 0.88f), topLeft = Offset(0f, size.height - 18.dp.toPx()), size = Size(size.width, 5.dp.toPx()))
                    }
                    "high_key_air" -> {
                        drawLine(p.ink.copy(alpha = 0.15f), Offset(10.dp.toPx(), size.height * 0.34f), Offset(size.width - 10.dp.toPx(), size.height * 0.34f), 0.8.dp.toPx())
                        drawCircle(color = p.accent, radius = 3.5.dp.toPx(), center = Offset(size.width - 14.dp.toPx(), size.height - railH - 10.dp.toPx()))
                    }
                    else -> {
                        // Custom Lab adhesive paper specimen sticker
                        val lx = 9.dp.toPx()
                        val ly = 18.dp.toPx()
                        val lw = size.width - 18.dp.toPx()
                        val lh = size.height - 36.dp.toPx()
                        drawRoundRect(
                            color = p.secondary.copy(alpha = 0.94f),
                            topLeft = Offset(lx, ly),
                            size = Size(lw, lh),
                            cornerRadius = CornerRadius(2.5.dp.toPx(), 2.5.dp.toPx())
                        )
                        val ruleY = ly + lh * 0.5f + 4.dp.toPx()
                        drawLine(Color.Black.copy(alpha = 0.22f), Offset(lx + 5.dp.toPx(), ruleY), Offset(lx + lw - 5.dp.toPx(), ruleY), 0.6.dp.toPx())
                        drawRect(
                            color = p.accent,
                            topLeft = Offset(lx + lw - 8.dp.toPx(), ly),
                            size = Size(8.dp.toPx(), 6.dp.toPx())
                        )
                    }
                }

                // 2. Paperboard fiber micro-grain
                drawIntoCanvas { canvas ->
                    canvas.nativeCanvas.drawRect(0f, 0f, size.width, size.height, AnodizedGrainTexture.tilePaintPaper)
                }
            }

            // 3. Physical box typography & bottom 35mm sprocket perforation rail
            Column(
                modifier = Modifier.fillMaxSize(),
                verticalArrangement = Arrangement.SpaceBetween
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 10.dp, end = 10.dp, top = 6.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.Top
                ) {
                    Text(
                        text = batchCodeFor(recipe),
                        color = p.mutedInk,
                        fontSize = if (compact) 6.5.sp else 7.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                    Text(
                        text = isoDinStampFor(recipe),
                        color = p.mutedInk,
                        fontSize = if (compact) 6.5.sp else 7.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }

                // Hero emulsion title block
                if (recipe.isCustom) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 13.dp)
                    ) {
                        Text(
                            text = recipe.name,
                            color = Color(0xFF1A1A1A),
                            fontSize = if (compact) 10.5.sp else 11.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                        Text(
                            text = String.format(Locale.US, "H%+.0f S%+.0f G%+.0f", recipe.highlights, recipe.shadows, recipe.grade),
                            color = Color(0xFF565656),
                            fontSize = 7.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                    }
                } else {
                    val parts = recipe.name.trim().split(" ")
                    val prefix = parts.firstOrNull().orEmpty()
                    val speed = parts.drop(1).firstOrNull().orEmpty()
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = 10.dp),
                        verticalAlignment = Alignment.Bottom,
                        horizontalArrangement = Arrangement.spacedBy(3.5.dp)
                    ) {
                        Text(
                            text = prefix,
                            color = p.ink,
                            fontSize = if (compact) 11.sp else 12.5.sp,
                            fontWeight = FontWeight.Black,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = if (recipe.id == "cine_250") 1.4.sp else 0.6.sp,
                            maxLines = 1
                        )
                        if (speed.isNotEmpty()) {
                            if (recipe.id == "noir_1600") {
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(2.dp))
                                        .background(p.ink)
                                        .padding(horizontal = 3.5.dp, vertical = 0.5.dp)
                                ) {
                                    Text(
                                        text = speed,
                                        color = Color.Black,
                                        fontSize = if (compact) 12.sp else 13.5.sp,
                                        fontWeight = FontWeight.Black,
                                        fontFamily = FontFamily.Monospace,
                                        maxLines = 1
                                    )
                                }
                            } else {
                                Text(
                                    text = speed,
                                    color = p.ink.copy(alpha = 0.95f),
                                    fontSize = if (compact) 13.5.sp else 15.5.sp,
                                    fontWeight = if (recipe.id == "pan_50") FontWeight.Light else FontWeight.ExtraBold,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1
                                )
                            }
                        }
                    }
                }

                // Bottom 35mm sprocket perforation & 135-36 cassette rail
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(13.dp)
                        .background(p.railBg)
                        .padding(horizontal = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    // Miniature 35mm cassette spool glyph
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(1.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .width(2.5.dp)
                                .height(5.dp)
                                .clip(RoundedCornerShape(1.dp))
                                .background(Color.White.copy(alpha = 0.68f))
                        )
                        Box(
                            modifier = Modifier
                                .width(7.dp)
                                .height(6.dp)
                                .border(0.9.dp, Color.White.copy(alpha = 0.72f), RoundedCornerShape(1.5.dp))
                        )
                    }
                    Text(
                        text = "135-36",
                        color = Color.White.copy(alpha = 0.75f),
                        fontSize = 6.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                    Spacer(modifier = Modifier.weight(1f))
                    Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                        repeat(4) {
                            Box(
                                modifier = Modifier
                                    .width(3.2.dp)
                                    .height(3.6.dp)
                                    .clip(RoundedCornerShape(0.8.dp))
                                    .background(Color.White.copy(alpha = 0.32f))
                            )
                        }
                    }
                    Text(
                        text = "B&W",
                        color = Color.White.copy(alpha = 0.62f),
                        fontSize = 6.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }
            }

            // 4. Physical cardboard fold creases, semicircular thumb-notch & 315° studio sheen
            Canvas(modifier = Modifier.fillMaxSize()) {
                val dark = Color.Black.copy(alpha = if (isLight) 0.16f else 0.34f)
                val light = Color.White.copy(alpha = if (isLight) 0.55f else 0.12f)
                val inset = 8.5.dp.toPx()

                // Left & right tuck-flap score creases
                listOf(inset, size.width - inset).forEach { x ->
                    drawLine(dark, Offset(x, 1f), Offset(x, size.height - 1f), 0.6.dp.toPx())
                    drawLine(light, Offset(x + 0.7.dp.toPx(), 1f), Offset(x + 0.7.dp.toPx(), size.height - 1f), 0.5.dp.toPx())
                }

                // Top tuck-flap score line + semicircular thumb-notch
                drawLine(dark, Offset(9.dp.toPx(), 5.5.dp.toPx()), Offset(size.width - 9.dp.toPx(), 5.5.dp.toPx()), 0.5.dp.toPx())
                drawOval(
                    color = Color.Black.copy(alpha = 0.34f),
                    topLeft = Offset(size.width * 0.5f - 5.5.dp.toPx(), -3.dp.toPx()),
                    size = Size(11.dp.toPx(), 6.5.dp.toPx())
                )

                // 315° top-left paperboard directional studio sheen
                drawRect(
                    brush = Brush.linearGradient(
                        0.00f to Color.White.copy(alpha = if (isLight) 0.22f else 0.11f),
                        0.48f to Color.Transparent,
                        1.00f to Color.Black.copy(alpha = 0.24f),
                        start = Offset.Zero,
                        end = Offset(size.width, size.height)
                    )
                )

                // Beveled outer carton rim
                drawRoundRect(
                    brush = Brush.linearGradient(
                        0.00f to Color.White.copy(alpha = 0.36f),
                        0.50f to Color.White.copy(alpha = 0.08f),
                        1.00f to Color.Black.copy(alpha = 0.62f),
                        start = Offset.Zero,
                        end = Offset(size.width, size.height)
                    ),
                    cornerRadius = CornerRadius(6.dp.toPx(), 6.dp.toPx()),
                    style = Stroke(width = 1.dp.toPx())
                )
            }
        }
    }
}
