package com.plata.darkroom.ui.camera

import android.graphics.Paint
import android.graphics.Typeface
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.unit.dp
import kotlin.math.abs

internal object CoatedOpticsMath {
    fun wear(totalShutterCount: Long): Float = (totalShutterCount.coerceIn(300L, 3_000L) - 300L) / 2_700f * .18f
    fun reflectionGain(ev: Float): Float = if (ev.isFinite()) .5f + .5f * ((ev - 1f) / 6f).coerceIn(0f, 1f) else 1f
    fun tilt(roll: Float): Float = if (roll.isFinite()) (roll / 8f).coerceIn(-1f, 1f) else 0f
    fun levelLock(wasLocked: Boolean, roll: Float, flat: Boolean): Boolean =
        !flat && roll.isFinite() && abs(roll) <= (if (wasLocked) 1.2f else .4f)
}

/**
 * 5-layer preview-only coated optical viewfinder overlay.
 * Zero pointer interception, zero mutation of exported JPEG/DNG or Darkroom buffers.
 */
@Composable
internal fun OpticalCoatedViewfinderOverlay(
    serial: String,
    totalShutterCount: Long,
    roll: () -> Float,
    exposureValue: () -> Float,
    isPreciseLevel: () -> Boolean,
    modifier: Modifier = Modifier
) {
    Box(modifier.drawWithCache {
        val tight = minOf(size.width, size.height)
        if (tight < 48.dp.toPx()) return@drawWithCache onDrawBehind {}
        val w = size.width
        val h = size.height
        // Single-side 3-step matte-black baffle wall thickness: 15dp (3 × 5dp), safely scaled on compact frames.
        val step = minOf(5.dp.toPx(), tight * .029f)
        fun rounded(inset: Float, radius: Float): Path = Path().apply {
            addRoundRect(RoundRect(Rect(inset, inset, w - inset, h - inset), CornerRadius(radius)))
        }
        val stepRadii = listOf(24.dp.toPx(), 19.dp.toPx(), 14.dp.toPx(), 14.dp.toPx())
        val stepColors = listOf(Color(0xFF16181D), Color(0xFF101217), Color(0xFF0A0B0E))
        val ringPaths = stepColors.indices.map { i ->
            Path().apply {
                fillType = PathFillType.EvenOdd
                addPath(rounded(step * i, stepRadii[i]))
                addPath(rounded(step * (i + 1), stepRadii[i + 1]))
            }
        }
        val bevelTraces = stepColors.indices.map { i -> rounded(step * i + .5f, stepRadii[i]) }
        val stepDropTraces = (1..2).map { i -> rounded(step * i + .5f, stepRadii[i]) }
        val bevelShine = Brush.verticalGradient(
            0f to Color.White.copy(alpha = .085f),
            .28f to Color.White.copy(alpha = .025f),
            .55f to Color.Transparent,
            1f to Color.White.copy(alpha = .03f)
        )
        val lip = 3f * step
        val innerR = minOf(stepRadii.last(), (w - 2 * lip) * .14f)
        val glass = rounded(lip, innerR)
        val coldRim = rounded(lip + .75.dp.toPx(), (innerR - .75.dp.toPx()).coerceAtLeast(2f))

        // Layer 1 (inner depth): 14dp feathered dark inner shadow cast inward onto the live preview glass.
        val shadowX = minOf(14.dp.toPx(), (w - 2 * lip) * .14f)
        val shadowY = minOf(14.dp.toPx(), (h - 2 * lip) * .14f)
        val innerShadows = listOf(
            Brush.verticalGradient(
                0f to Color.Black.copy(alpha = .40f),
                .45f to Color.Black.copy(alpha = .12f),
                1f to Color.Transparent,
                startY = lip, endY = lip + shadowY
            ),
            Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = .30f)), h - lip - shadowY, h - lip),
            Brush.horizontalGradient(listOf(Color.Black.copy(alpha = .28f), Color.Transparent), lip, lip + shadowX),
            Brush.horizontalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = .28f)), w - lip - shadowX, w - lip)
        )

        // Layer 2a: 4-corner radial cosine vignette (14–18% corner darkening, center 100% pure).
        val corners = listOf(Offset(lip, lip), Offset(w - lip, lip), Offset(lip, h - lip), Offset(w - lip, h - lip))
        val cornerShading = corners.map { center ->
            Brush.radialGradient(
                0f to Color.Black.copy(alpha = .17f),
                .48f to Color.Black.copy(alpha = .08f),
                1f to Color.Transparent,
                center = center,
                radius = tight * .44f
            )
        }

        // Layer 3: Upper-left 32° spherical meniscus grazing highlight (6–8% Screen, ±6dp parallax).
        val openW = w - 2 * lip
        val openH = h - 2 * lip
        val glint = Path().apply {
            moveTo(lip - openW * .06f, lip + openH * .42f)
            quadraticTo(lip + openW * .16f, lip + openH * .02f, lip + openW * .66f, lip - openH * .08f)
            quadraticTo(lip + openW * .21f, lip + openH * .08f, lip - openW * .06f, lip + openH * .49f)
            close()
        }
        val glintLight = Brush.linearGradient(
            0f to Color.Transparent,
            .48f to Color.White.copy(alpha = .072f),
            1f to Color.Transparent,
            start = Offset(lip, lip + openH * .44f),
            end = Offset(lip + openW * .68f, lip)
        )

        // Layer 4: Multi-coated interference iridescence strictly clipped to top-left & bottom-right 12% corner ellipses.
        // Center 80% remains strictly 0% opacity; corner peak <= 9% Screen.
        val cornerExtent = tight * .125f
        val magenta = Color(0xFFFF5E9E)
        val amber = Color(0xFFFFB35C)
        val jade = Color(0xFF4CE0B3)
        val coatingRegions = listOf(corners.first() to 1f, corners.last() to -1f).map { (corner, dir) ->
            val maskOval = Path().apply {
                val left = corner.x - (if (dir > 0f) cornerExtent * .20f else cornerExtent * 1.18f)
                val top = corner.y - (if (dir > 0f) cornerExtent * .20f else cornerExtent * 1.18f)
                addOval(Rect(left, top, left + cornerExtent * 1.38f, top + cornerExtent * 1.38f))
            }
            val arcRadius = cornerExtent * .92f
            val arcCenter = corner - Offset(dir * cornerExtent * .18f, dir * cornerExtent * .18f)
            val arcShape = Path().apply {
                arcTo(Rect(arcCenter, arcRadius), if (dir > 0f) 4f else 184f, 82f, true)
            }
            val arcBrush = Brush.linearGradient(
                0f to Color.Transparent,
                .24f to magenta.copy(alpha = .088f),
                .52f to amber.copy(alpha = .085f),
                .78f to jade.copy(alpha = .082f),
                1f to Color.Transparent,
                start = corner + Offset(dir * cornerExtent * .95f, 0f),
                end = corner + Offset(0f, dir * cornerExtent * .95f)
            )
            Triple(maskOval, arcShape, arcBrush)
        }

        // Layer 5: Floating bright-line brackets (1.6dp #EEF0F4 @ 82%, R6, 2dp soft halo, ±1.5dp parallax) + 3dp level pins.
        val frameInset = lip + minOf(13.dp.toPx(), tight * .05f)
        val frameRect = Rect(frameInset, frameInset, w - frameInset, h - frameInset)
        val cornerR = minOf(6.dp.toPx(), frameRect.height * .14f)
        val leg = minOf(24.dp.toPx(), tight * .125f)
        val frameMarks = Path().apply {
            listOf(
                Triple(frameRect.topLeft, 1f, 1f), Triple(frameRect.topRight, -1f, 1f),
                Triple(frameRect.bottomLeft, 1f, -1f), Triple(frameRect.bottomRight, -1f, -1f)
            ).forEach { (c, sx, sy) ->
                moveTo(c.x, c.y + sy * leg)
                lineTo(c.x, c.y + sy * cornerR)
                quadraticTo(c.x, c.y, c.x + sx * cornerR, c.y)
                lineTo(c.x + sx * leg, c.y)
            }
        }
        val pinLen = 3.dp.toPx()

        // Bottom inner matte bevel engraved serial: rgba(180,186,198,0.28) 8.5dp monospace.
        val serialPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0x47B4BAC6
            textSize = minOf(8.5.dp.toPx(), lip * .62f)
            typeface = Typeface.MONOSPACE
            textAlign = Paint.Align.CENTER
            letterSpacing = 0.08f
        }
        val serialShadowPaint = Paint(serialPaint).apply {
            color = 0xD8000000.toInt()
        }
        val engraving = "MULTI-COATED · SN $serial"
        val wearAlpha = CoatedOpticsMath.wear(totalShutterCount)
        val brassBrush = Brush.linearGradient(
            0f to Color(0xFF8C7048).copy(alpha = wearAlpha),
            .45f to Color(0xFF8C7048).copy(alpha = wearAlpha * .55f),
            1f to Color(0xFF8C7048).copy(alpha = wearAlpha * .88f),
            start = Offset.Zero,
            end = Offset(w, h)
        )
        val opticWhite = Color(0xFFEEF0F4)

        onDrawBehind {
            val drift = CoatedOpticsMath.tilt(roll())
            val light = CoatedOpticsMath.reflectionGain(exposureValue())

            clipPath(glass) {
                cornerShading.forEach { drawRect(it) }
                innerShadows.forEach { drawRect(it) }
                translate(-6.dp.toPx() * drift, 2.dp.toPx() * drift) {
                    drawPath(glint, glintLight, alpha = light, blendMode = BlendMode.Screen)
                }
                coatingRegions.forEach { (maskOval, shape, brush) ->
                    clipPath(maskOval) {
                        translate(-9.dp.toPx() * drift, -3.dp.toPx() * drift) {
                            drawPath(
                                shape, brush, alpha = light,
                                style = Stroke(minOf(9.5.dp.toPx(), cornerExtent * .28f), cap = StrokeCap.Round),
                                blendMode = BlendMode.Screen
                            )
                        }
                    }
                }
            }

            // 3-step matte-black recessed baffle rings + inner step drop shadows + 1px top catchlights.
            ringPaths.forEachIndexed { i, path ->
                drawPath(path, stepColors[i])
                if (i > 0) drawPath(stepDropTraces[i - 1], Color.Black.copy(alpha = .65f), style = Stroke(1.dp.toPx()))
                drawPath(bevelTraces[i], bevelShine, style = Stroke(1f))
            }

            // Progressive Brassing along outermost bezel crease (0.5px #8C7048, 0% <= 300 -> 18% >= 3000).
            if (wearAlpha > 0f) {
                drawPath(bevelTraces.first(), brassBrush, style = Stroke(maxOf(.5f, .5.dp.toPx())))
            }

            // Layer 2b: 1.5dp 11% cool-white optical glass chamfer refraction rim.
            drawPath(coldRim, opticWhite.copy(alpha = .11f), style = Stroke(1.5.dp.toPx()))

            // Layer 5: Floating bright-line frame + ±1.5dp optical parallax + 3dp level pins (25% idle -> 85% latched).
            translate(-1.5.dp.toPx() * drift, 0f) {
                drawPath(
                    frameMarks, opticWhite.copy(alpha = .11f),
                    style = Stroke(3.6.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                )
                drawPath(
                    frameMarks, opticWhite.copy(alpha = .82f),
                    style = Stroke(1.6.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                )
                val midY = frameRect.center.y
                val pinLenLong = 4.5.dp.toPx()
                val pinColor = opticWhite.copy(alpha = if (isPreciseLevel()) .88f else .30f)
                drawLine(Color.Black.copy(alpha = .32f), Offset(frameInset, midY), Offset(frameInset + pinLenLong, midY), 2.6.dp.toPx(), StrokeCap.Round)
                drawLine(Color.Black.copy(alpha = .32f), Offset(w - frameInset - pinLenLong, midY), Offset(w - frameInset, midY), 2.6.dp.toPx(), StrokeCap.Round)
                drawLine(pinColor, Offset(frameInset, midY), Offset(frameInset + pinLenLong, midY), 1.4.dp.toPx(), StrokeCap.Round)
                drawLine(pinColor, Offset(w - frameInset - pinLenLong, midY), Offset(w - frameInset, midY), 1.4.dp.toPx(), StrokeCap.Round)
            }

            // Engraved serial number on bottom recessed bezel ledge.
            val textY = h - lip * .34f
            drawContext.canvas.nativeCanvas.drawText(engraving, w / 2f, textY - .5.dp.toPx(), serialShadowPaint)
            drawContext.canvas.nativeCanvas.drawText(engraving, w / 2f, textY, serialPaint)
        }
    })
}
