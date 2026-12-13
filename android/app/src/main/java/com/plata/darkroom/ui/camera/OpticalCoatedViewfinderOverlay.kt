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
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.StrokeCap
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

/** Draws a separate preview-only layer. No input modifiers and no access to camera/export textures. */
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
        if (size.width < 32.dp.toPx() || size.height < 32.dp.toPx()) return@drawWithCache onDrawBehind {}
        val w = size.width
        val h = size.height
        val step = minOf(4.dp.toPx(), h * .022f)
        fun rounded(inset: Float, radius: Float): Path = Path().apply {
            addRoundRect(RoundRect(Rect(inset, inset, w - inset, h - inset), CornerRadius(radius)))
        }
        val stepRadii = listOf(24.dp.toPx(), 19.dp.toPx(), 14.dp.toPx(), 12.dp.toPx())
        val stepColors = listOf(Color(0xFF14161A), Color(0xFF101217), Color(0xFF0A0B0E))
        val ringPaths = stepColors.indices.map { i ->
            Path().apply {
                fillType = PathFillType.EvenOdd
                addPath(rounded(step * i, stepRadii[i]))
                addPath(rounded(step * (i + 1), stepRadii[i + 1]))
            }
        }
        val bevelTraces = stepColors.indices.map { i -> rounded(step * i + .5f, stepRadii[i]) }
        val bevelShine = Brush.verticalGradient(0f to Color.White.copy(alpha = .08f),
            .38f to Color.Transparent, 1f to Color.Transparent)
        val lip = 3 * step
        val glass = rounded(lip, stepRadii.last())
        val coldRim = rounded(lip + .6.dp.toPx(), 12.dp.toPx())
        val tx = minOf(14.dp.toPx(), w * .17f)
        val ty = minOf(14.dp.toPx(), h * .17f)
        val innerShadows = listOf(
            Brush.verticalGradient(listOf(Color(0x90000000), Color.Transparent), lip, lip + ty),
            Brush.verticalGradient(listOf(Color.Transparent, Color(0x90000000)), h - lip - ty, h - lip),
            Brush.horizontalGradient(listOf(Color(0x90000000), Color.Transparent), lip, lip + tx),
            Brush.horizontalGradient(listOf(Color.Transparent, Color(0x90000000)), w - lip - tx, w - lip)
        )
        val corners = listOf(Offset(lip, lip), Offset(w - lip, lip), Offset(lip, h - lip), Offset(w - lip, h - lip))
        val cornerShading = corners.map { center ->
            Brush.radialGradient(0f to Color.Black.copy(alpha = .16f), .5f to Color.Black.copy(alpha = .08f),
                1f to Color.Transparent, center = center, radius = minOf(w, h) * .31f)
        }
        // Wide spherical arc, grazing only the upper-left flank of the chamber.
        val glint = Path().apply {
            moveTo(-w * .05f, h * .49f)
            quadraticTo(w * .23f, h * .01f, w * .75f, -h * .08f)
            quadraticTo(w * .27f, h * .075f, -w * .05f, h * .55f)
            close()
        }
        val glintLight = Brush.linearGradient(0f to Color.Transparent, .48f to Color.White.copy(alpha = .075f),
            1f to Color.Transparent, start = Offset(.02f * w, .47f * h), end = Offset(.78f * w, 0f))

        val cornerT = minOf(w, h) * .13f
        val pink = Color(0xFFFF5E9E)
        val amber = Color(0xFFFFB35C)
        val jade = Color(0xFF4CE0B3)
        val coatingArcs = listOf(corners.first() to 1f, corners.last() to -1f).map { (corner, direction) ->
            val radius = .82f * cornerT
            val center = corner - Offset(direction * cornerT * .19f, direction * cornerT * .19f)
            val shape = Path().apply { arcTo(Rect(center, radius), if (direction > 0f) 8f else 188f, 79f, true) }
            val color = Brush.linearGradient(
                0f to pink.copy(alpha = 0f), .23f to pink.copy(alpha = .09f), .5f to amber.copy(alpha = .10f),
                .75f to jade.copy(alpha = .085f), 1f to jade.copy(alpha = 0f),
                start = corner + Offset(direction * cornerT, 0f),
                end = corner + Offset(0f, direction * cornerT)
            )
            shape to color
        }

        val frameInset = lip + minOf(9.dp.toPx(), h * .06f)
        val frameRect = Rect(frameInset, frameInset, w - frameInset, h - frameInset)
        val rad = minOf(6.dp.toPx(), frameRect.height * .14f)
        val leg = minOf(16.dp.toPx(), frameRect.height * .16f)
        val frameMarks = Path().apply {
            listOf(
                Triple(frameRect.topLeft, 1f, 1f), Triple(frameRect.topRight, -1f, 1f),
                Triple(frameRect.bottomLeft, 1f, -1f), Triple(frameRect.bottomRight, -1f, -1f)
            ).forEach { (c, sx, sy) ->
                moveTo(c.x, c.y + sy * leg)
                lineTo(c.x, c.y + sy * rad)
                quadraticTo(c.x, c.y, c.x + sx * rad, c.y)
                lineTo(c.x + sx * leg, c.y)
            }
        }
        val pin = 3.dp.toPx()
        val serialPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xFF555960.toInt()
            textSize = (7.5.dp.toPx()).coerceAtMost(step * 1.9f)
            typeface = Typeface.MONOSPACE
            textAlign = Paint.Align.CENTER
        }
        val engraving = "MULTI-COATED · SN $serial"
        val wearAlpha = CoatedOpticsMath.wear(totalShutterCount)
        onDrawBehind {
            val drift = CoatedOpticsMath.tilt(roll())
            val light = CoatedOpticsMath.reflectionGain(exposureValue())
            clipPath(glass) {
                innerShadows.forEach { drawRect(it) }
                cornerShading.forEach { drawRect(it) }
                translate(-6.dp.toPx() * drift, 0f) {
                    drawPath(glint, glintLight, alpha = light, blendMode = BlendMode.Screen)
                }
                translate(-9.dp.toPx() * drift, 0f) {
                    coatingArcs.forEach { (shape, color) ->
                        drawPath(shape, color, alpha = light, style = Stroke(cornerT * .30f, cap = StrokeCap.Round),
                            blendMode = BlendMode.Screen)
                    }
                }
            }
            ringPaths.forEachIndexed { i, path ->
                drawPath(path, stepColors[i])
                drawPath(bevelTraces[i], bevelShine, style = Stroke(1f))
            }
            if (wearAlpha > 0f) drawPath(bevelTraces.first(), Color(0xFF8C7048).copy(alpha = wearAlpha), style = Stroke(.5f))
            drawPath(coldRim, Color.White.copy(alpha = .11f), style = Stroke(1.5.dp.toPx()))
            val opticWhite = Color(0xFFEEF0F4)
            drawPath(frameMarks, opticWhite.copy(alpha = .08f), style = Stroke(3.6.dp.toPx(), cap = StrokeCap.Round))
            drawPath(frameMarks, opticWhite.copy(alpha = .82f), style = Stroke(1.6.dp.toPx(), cap = StrokeCap.Round))
            val y = h / 2f
            val pinColor = opticWhite.copy(alpha = if (isPreciseLevel()) .85f else .37f)
            drawLine(pinColor, Offset(frameInset, y), Offset(frameInset + pin, y), 1.dp.toPx(), StrokeCap.Round)
            drawLine(pinColor, Offset(w - frameInset - pin, y), Offset(w - frameInset, y), 1.dp.toPx(), StrokeCap.Round)
            drawContext.canvas.nativeCanvas.drawText(engraving, w / 2, h - step * .46f, serialPaint)
        }
    })
}
