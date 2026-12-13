package com.plata.darkroom.ui.camera

import android.graphics.Paint
import android.graphics.RuntimeShader
import android.graphics.Typeface
import android.os.Build
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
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
import androidx.compose.ui.graphics.ShaderBrush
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
 * 5-layer preview-only coated optical viewfinder overlay (sculptural 3-step molded recessed bezel).
 * Zero pointer interception, zero mutation of exported JPEG/DNG or Darkroom buffers.
 */
@Composable
internal fun OpticalCoatedViewfinderOverlay(
    serial: String,
    totalShutterCount: Long,
    roll: () -> Float,
    exposureValue: () -> Float,
    isPreciseLevel: () -> Boolean,
    modifier: Modifier = Modifier,
    useCyclesHousing: Boolean = false,
    isLandscapeHousing: Boolean = false
) {
    val bezelShader = remember(useCyclesHousing) {
        if (!useCyclesHousing && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            RuntimeShader(QuickSnapHardwareShaders.BEZEL_AGSL)
        } else null
    }
    val opticalGlassShader = remember {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            RuntimeShader(QuickSnapHardwareShaders.OPTICAL_GLASS_AGSL)
        } else null
    }
    Box(modifier.drawWithCache {
        val tight = minOf(size.width, size.height)
        if (tight < 64.dp.toPx()) return@drawWithCache onDrawBehind {}
        val w = size.width
        val h = size.height

        // Ultra-slim precision 3-step recessed optical rim (~5.5dp side wall on Pro; exact Cycles opening on QuickSnap).
        val s1 = minOf(2.0.dp.toPx(), tight * .0076f)
        val s2 = minOf(1.8.dp.toPx(), tight * .0068f)
        val s3 = minOf(1.7.dp.toPx(), tight * .0064f)
        val sideWall = if (useCyclesHousing) w * (if (isLandscapeHousing) .0568f else .0798f) else (s1 + s2 + s3)
        val topWall = if (useCyclesHousing) h * (if (isLandscapeHousing) .0778f else .0558f) else sideWall
        val botWall = if (useCyclesHousing) h * (if (isLandscapeHousing) .1027f else .0734f) else (sideWall + minOf(5.0.dp.toPx(), tight * .017f))
        val bottomExtra = botWall - topWall

        val rOuter = minOf(11.dp.toPx(), tight * .038f)
        val rStep2 = maxOf(7.dp.toPx(), rOuter - s1 * .92f)
        val rStep3 = maxOf(5.5.dp.toPx(), rStep2 - s2 * .92f)
        val rGlass = if (useCyclesHousing) maxOf(8.dp.toPx(), tight * .0385f) else maxOf(4.5.dp.toPx(), rStep3 - s3 * .85f)

        val tierRects = listOf(
            Rect(0f, 0f, w, h),
            Rect(s1, s1, w - s1, h - s1),
            Rect(s1 + s2, s1 + s2, w - s1 - s2, h - s1 - s2),
            Rect(sideWall, topWall, (w - sideWall).coerceAtLeast(sideWall + 24f), (h - botWall).coerceAtLeast(topWall + 24f))
        )
        val tierRadii = listOf(rOuter, rStep2, rStep3, rGlass)
        val opening = tierRects.last()

        fun roundedRectPath(rect: Rect, radius: Float): Path = Path().apply {
            addRoundRect(RoundRect(rect, CornerRadius(radius)))
        }

        val glass = roundedRectPath(opening, rGlass)
        val coldRim = roundedRectPath(
            Rect(opening.left + .75.dp.toPx(), opening.top + .75.dp.toPx(), opening.right - .75.dp.toPx(), opening.bottom - .75.dp.toPx()),
            maxOf(2f, rGlass - .75.dp.toPx())
        )

        val tierBrushes = listOf(
            Brush.linearGradient(
                0.00f to Color(0xFF363638),
                0.44f to Color(0xFF1C1C1E),
                1.00f to Color(0xFF0F0F10),
                start = tierRects[0].topLeft,
                end = tierRects[0].bottomRight
            ),
            Brush.linearGradient(
                0.00f to Color(0xFF262628),
                0.44f to Color(0xFF151516),
                1.00f to Color(0xFF0B0B0C),
                start = tierRects[1].topLeft,
                end = tierRects[1].bottomRight
            ),
            Brush.linearGradient(
                0.00f to Color(0xFF181819),
                0.44f to Color(0xFF0D0D0E),
                1.00f to Color(0xFF070708),
                start = tierRects[2].topLeft,
                end = tierRects[2].bottomRight
            )
        )
        val outerSpandrel = Path().apply {
            fillType = PathFillType.EvenOdd
            addRect(Rect(0f, 0f, w, h))
            addPath(roundedRectPath(tierRects[0], tierRadii[0]))
        }
        val ringPaths = (0..2).map { i ->
            Path().apply {
                fillType = PathFillType.EvenOdd
                addPath(roundedRectPath(tierRects[i], tierRadii[i]))
                addPath(roundedRectPath(tierRects[i + 1], tierRadii[i + 1]))
            }
        }
        val stepShadowTraces = (1..2).map { i ->
            val rct = tierRects[i]
            roundedRectPath(Rect(rct.left + .5f, rct.top + .5f, rct.right - .5f, rct.bottom - .5f), tierRadii[i])
        }
        val shoulderTraces = (0..2).map { i ->
            val rct = tierRects[i]
            val ins = 1.3.dp.toPx()
            roundedRectPath(Rect(rct.left + ins, rct.top + ins, rct.right - ins, rct.bottom - ins), maxOf(4f, tierRadii[i] - ins))
        }
        val shoulderBrushes = (0..2).map { i ->
            val topAlpha = when (i) { 0 -> .25f; 1 -> .14f; else -> .09f }
            val midAlpha = if (i == 0) .07f else .04f
            val botAlpha = if (i == 0) .11f else .05f
            Brush.linearGradient(
                0.00f to Color.White.copy(alpha = topAlpha),
                0.30f to Color.White.copy(alpha = midAlpha),
                0.55f to Color.Transparent,
                1.00f to Color.White.copy(alpha = botAlpha),
                start = tierRects[i].topLeft,
                end = tierRects[i].bottomRight
            )
        }

        // Layer 1 (inner depth): Deep feathered recessed baffle cast shadow on all 4 sides of the glass.
        val shadowTop = minOf(18.dp.toPx(), opening.height * .16f)
        val shadowBot = minOf(14.dp.toPx(), opening.height * .13f)
        val shadowSide = minOf(15.dp.toPx(), opening.width * .14f)
        val innerShadows = listOf(
            Brush.verticalGradient(
                0.00f to Color.Black.copy(alpha = .54f),
                0.45f to Color.Black.copy(alpha = .18f),
                1.00f to Color.Transparent,
                startY = opening.top,
                endY = opening.top + shadowTop
            ),
            Brush.verticalGradient(
                listOf(Color.Transparent, Color.Black.copy(alpha = .36f)),
                startY = opening.bottom - shadowBot,
                endY = opening.bottom
            ),
            Brush.horizontalGradient(
                listOf(Color.Black.copy(alpha = .42f), Color.Transparent),
                startX = opening.left,
                endX = opening.left + shadowSide
            ),
            Brush.horizontalGradient(
                listOf(Color.Transparent, Color.Black.copy(alpha = .34f)),
                startX = opening.right - shadowSide,
                endX = opening.right
            )
        )

        // Layer 2a: 4-corner radial cosine vignette (center 80% pure).
        val corners = listOf(
            Offset(opening.left, opening.top),
            Offset(opening.right, opening.top),
            Offset(opening.left, opening.bottom),
            Offset(opening.right, opening.bottom)
        )
        val cornerShading = corners.map { center ->
            Brush.radialGradient(
                0.00f to Color.Black.copy(alpha = .20f),
                0.46f to Color.Black.copy(alpha = .09f),
                1.00f to Color.Transparent,
                center = center,
                radius = tight * .44f
            )
        }

        // Layer 3: Soft feathered curved spherical meniscus sky glow in upper-left glass corner (zero hard stripe edges).
        val meniscusCenter = Offset(opening.left + opening.width * .08f, opening.top + opening.height * .06f)
        val meniscusGlow = Brush.radialGradient(
            0.00f to Color.White.copy(alpha = .08f),
            0.35f to Color.White.copy(alpha = .04f),
            1.00f to Color.Transparent,
            center = meniscusCenter,
            radius = tight * .28f
        )

        // Layer 4: Multi-coated interference iridescence strictly masked to top-left & bottom-right 16% corner arcs (center 80% strictly 0%).
        val cornerExtent = tight * .165f
        val magenta = Color(0xFFFF5E9E)
        val amber = Color(0xFFFFB35C)
        val jade = Color(0xFF4CE0B3)
        data class CoatingCorner(val wash: Brush, val maskOval: Path, val arc: Path, val arcBrush: Brush)
        val coatingRegions = listOf(corners.first() to 1f, corners.last() to -1f).map { (corner, dir) ->
            val washCenter = Offset(corner.x + dir * cornerExtent * .18f, corner.y + dir * cornerExtent * .18f)
            val wash = Brush.radialGradient(
                0.00f to magenta.copy(alpha = .11f),
                0.36f to amber.copy(alpha = .095f),
                0.66f to jade.copy(alpha = .065f),
                1.00f to Color.Transparent,
                center = washCenter,
                radius = cornerExtent * 1.15f
            )
            val maskOval = Path().apply {
                val left = corner.x - (if (dir > 0f) cornerExtent * .20f else cornerExtent * 1.15f)
                val top = corner.y - (if (dir > 0f) cornerExtent * .20f else cornerExtent * 1.15f)
                addOval(Rect(left, top, left + cornerExtent * 1.35f, top + cornerExtent * 1.35f))
            }
            val arcRadius = cornerExtent * .82f
            val arcCenter = Offset(corner.x - dir * cornerExtent * .12f, corner.y - dir * cornerExtent * .12f)
            val arc = Path().apply {
                arcTo(Rect(arcCenter, arcRadius), if (dir > 0f) 4f else 184f, 82f, true)
            }
            val arcBrush = Brush.linearGradient(
                0.00f to Color.Transparent,
                0.25f to magenta.copy(alpha = .09f),
                0.55f to amber.copy(alpha = .085f),
                0.82f to jade.copy(alpha = .075f),
                1.00f to Color.Transparent,
                start = Offset(corner.x + dir * cornerExtent, corner.y),
                end = Offset(corner.x, corner.y + dir * cornerExtent)
            )
            CoatingCorner(wash, maskOval, arc, arcBrush)
        }

        // Layer 5: Floating bright-line frame (1.9dp #EEF0F4 @ 84%, R6, soft halo, ±1.5dp parallax) + bold left/right horizon pins.
        val frameInset = minOf(14.dp.toPx(), tight * .052f)
        val frameRect = Rect(
            opening.left + frameInset,
            opening.top + frameInset,
            opening.right - frameInset,
            opening.bottom - frameInset
        )
        val cornerR = minOf(6.dp.toPx(), frameRect.height * .14f)
        val leg = minOf(28.dp.toPx(), tight * .14f)
        val frameMarks = Path().apply {
            listOf(
                Triple(frameRect.topLeft, 1f, 1f),
                Triple(frameRect.topRight, -1f, 1f),
                Triple(frameRect.bottomLeft, 1f, -1f),
                Triple(frameRect.bottomRight, -1f, -1f)
            ).forEach { (c, sx, sy) ->
                moveTo(c.x, c.y + sy * leg)
                lineTo(c.x, c.y + sy * cornerR)
                quadraticTo(c.x, c.y, c.x + sx * cornerR, c.y)
                lineTo(c.x + sx * leg, c.y)
            }
        }

        // Subtle anodized champagne-brass outer shoulder sheen (base 0.32 fresh housing -> progressive wear 300..3000 shots).
        val wearNormalized = (CoatedOpticsMath.wear(totalShutterCount) / .18f).coerceIn(0f, 1f)
        val brassLevel = .32f + .68f * wearNormalized
        val brassBright = Color(0xFFC4AA76)
        val brassMid = Color(0xFF967C50)
        val brassInset = 1.dp.toPx()
        val brassTrace = roundedRectPath(Rect(brassInset, brassInset, w - brassInset, h - brassInset), maxOf(4f, rOuter - brassInset))
        val brassBrush = Brush.linearGradient(
            0.00f to brassBright.copy(alpha = .55f * brassLevel),
            0.28f to brassMid.copy(alpha = .28f * brassLevel),
            0.52f to Color.Transparent,
            0.84f to brassMid.copy(alpha = .26f * brassLevel),
            1.00f to brassBright.copy(alpha = .42f * brassLevel),
            start = Offset.Zero,
            end = Offset(w, h)
        )

        val opticWhite = Color(0xFFEEF0F4)
        val coldRimBrush = Brush.linearGradient(
            listOf(opticWhite.copy(alpha = .15f), opticWhite.copy(alpha = .06f), opticWhite.copy(alpha = .12f)),
            start = opening.topLeft,
            end = opening.bottomRight
        )

        // Engraved bottom terrace serial number: crisp satin silver (#D0D3D8 @ 66%).
        val serialPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = 0xA8D0D3D8.toInt()
            textSize = if (useCyclesHousing) 9.0.dp.toPx() else minOf(6.5.dp.toPx(), botWall * .56f)
            typeface = Typeface.MONOSPACE
            textAlign = Paint.Align.CENTER
            letterSpacing = 0.08f
        }
        val serialShadowPaint = Paint(serialPaint).apply {
            color = 0xEE000000.toInt()
        }
        val engraving = "MULTI-COATED · SN $serial"

        onDrawBehind {
            val drift = CoatedOpticsMath.tilt(roll())
            val light = CoatedOpticsMath.reflectionGain(exposureValue())

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && opticalGlassShader != null) {
                opticalGlassShader.setFloatUniform("uSize", w, h)
                opticalGlassShader.setFloatUniform("uDensity", density)
                opticalGlassShader.setFloatUniform(
                    "uOpeningRect",
                    opening.left / density,
                    opening.top / density,
                    opening.width / density,
                    opening.height / density
                )
                opticalGlassShader.setFloatUniform("uRGlass", rGlass / density)
                opticalGlassShader.setFloatUniform("uTiltX", drift)
                opticalGlassShader.setFloatUniform("uGain", light)
                drawRect(ShaderBrush(opticalGlassShader))
            } else {
                clipPath(glass) {
                    cornerShading.forEach { drawRect(it) }
                    innerShadows.forEach { drawRect(it) }
                    translate(-6.dp.toPx() * drift, 2.dp.toPx() * drift) {
                        drawRect(meniscusGlow, alpha = light, blendMode = BlendMode.Screen)
                    }
                    coatingRegions.forEach { region ->
                        translate(-9.dp.toPx() * drift, -3.dp.toPx() * drift) {
                            drawRect(region.wash, alpha = light, blendMode = BlendMode.Screen)
                        }
                        clipPath(region.maskOval) {
                            translate(-9.dp.toPx() * drift, -3.dp.toPx() * drift) {
                                drawPath(
                                    region.arc,
                                    region.arcBrush,
                                    alpha = light,
                                    style = Stroke(minOf(11.dp.toPx(), cornerExtent * .26f), cap = StrokeCap.Round),
                                    blendMode = BlendMode.Screen
                                )
                            }
                        }
                    }
                }
            }

            // Slim 3-step precision bezel: skipped when Cycles 3D housing image is mounted underneath in QuickSnap;
            // Pro Camera uses real-time slim zero-leak 2.5D SDF PBR AGSL shader on Android 13+, Canvas fallback on API 26-32.
            if (!useCyclesHousing) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && bezelShader != null) {
                    bezelShader.setFloatUniform("uSize", w, h)
                    bezelShader.setFloatUniform("uDensity", density)
                    bezelShader.setFloatUniform("uWear", wearNormalized)
                    bezelShader.setFloatUniform("uTiltX", drift)
                    drawRect(ShaderBrush(bezelShader))
                } else {
                    drawPath(outerSpandrel, Color(0xFF040405))
                    ringPaths.forEachIndexed { i, path ->
                        drawPath(path, tierBrushes[i])
                        if (i > 0) {
                            drawPath(stepShadowTraces[i - 1], Color.Black.copy(alpha = .90f), style = Stroke(1.4.dp.toPx()))
                        }
                        drawPath(
                            shoulderTraces[i],
                            shoulderBrushes[i],
                            style = Stroke(if (i == 0) 1.2.dp.toPx() else 0.9.dp.toPx())
                        )
                    }
                    drawPath(brassTrace, brassBrush, style = Stroke(1.0.dp.toPx()))
                    drawPath(coldRim, coldRimBrush, style = Stroke(1.3.dp.toPx()))
                }
            }

            // Layer 5: Floating bright-line frame + ±1.5dp parallax + bold left/right horizon pins.
            translate(-1.5.dp.toPx() * drift, 0f) {
                drawPath(
                    frameMarks,
                    opticWhite.copy(alpha = .14f),
                    style = Stroke(4.2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                )
                drawPath(
                    frameMarks,
                    opticWhite.copy(alpha = .84f),
                    style = Stroke(1.9.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                )
                val midY = opening.center.y
                val pinLen = 10.5.dp.toPx()
                val pinInset = 2.5.dp.toPx()
                val pinColor = opticWhite.copy(alpha = if (isPreciseLevel()) .98f else .86f)
                drawLine(Color.Black.copy(alpha = .48f), Offset(opening.left + pinInset, midY), Offset(opening.left + pinInset + pinLen, midY), 3.8.dp.toPx(), StrokeCap.Round)
                drawLine(Color.Black.copy(alpha = .48f), Offset(opening.right - pinInset - pinLen, midY), Offset(opening.right - pinInset, midY), 3.8.dp.toPx(), StrokeCap.Round)
                drawLine(pinColor, Offset(opening.left + pinInset, midY), Offset(opening.left + pinInset + pinLen, midY), 2.0.dp.toPx(), StrokeCap.Round)
                drawLine(pinColor, Offset(opening.right - pinInset - pinLen, midY), Offset(opening.right - pinInset, midY), 2.0.dp.toPx(), StrokeCap.Round)
            }

            // Engraved serial number centered cleanly inside the bottom terrace apron.
            val textY = h - (if (useCyclesHousing) 15.dp.toPx() else 2.6.dp.toPx())
            drawContext.canvas.nativeCanvas.drawText(engraving, w / 2f, textY - .5.dp.toPx(), serialShadowPaint)
            drawContext.canvas.nativeCanvas.drawText(engraving, w / 2f, textY, serialPaint)
        }
    })
}
