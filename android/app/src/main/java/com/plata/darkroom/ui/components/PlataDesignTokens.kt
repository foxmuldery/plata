package com.plata.darkroom.ui.components

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Shader
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.plata.darkroom.ui.theme.PlataColors
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * 1:1 Jetpack Compose port of iOS PlataDesignTokens.swift.
 * Provides bead-blast anodized aluminum deck surfaces, deeply milled CNC cavities,
 * sculpted top-lit keycaps with physical press travel, concave crimson pilot jewels,
 * brushed silver filter rings, and crisp technical vector icons (zero Emoji).
 */
object PlataMaterialColors {
    val PitchBlack       = Color(0xFF040405)
    val RecessedWell     = Color(0xFF0A0B0D)
    val AnodizedChassis  = Color(0xFF141518)
    val AnodizedDeckTop  = Color(0xFF2E3035)
    val AnodizedDeckMid  = Color(0xFF1C1E22)
    val AnodizedDeckBot  = Color(0xFF0D0E10)
    val KeyFaceTop       = Color(0xFF2E3138)
    val KeyFaceMid       = Color(0xFF1E2025)
    val KeyFaceBot       = Color(0xFF131418)
    val SatinSilverLight = Color(0xFFEAEDF2)
    val SatinSilverMid   = Color(0xFFAEB2BA)
    val SatinSilverDark  = Color(0xFF5A5E66)
    val EngravedLabel    = Color(0xFFEEF0F3)
    val DimEngraving     = Color(0xFF989DA6)
    val CrimsonAccent    = Color(0xFFC8232C)
    val CrimsonReadout   = Color(0xFFEE5058)
}

/**
 * Pre-baked deterministic 64x64 bead-blast anodized aluminum micro-grain tile shader
 * (zero per-frame allocations).
 */
internal object AnodizedGrainTexture {
    private val tileBitmap: Bitmap by lazy {
        val size = 64
        val pixels = IntArray(size * size)
        var state = 0x51A7A001
        for (i in pixels.indices) {
            state = state * 1664525 + 1013904223
            val v = (state ushr 24) and 0xFF
            val g = when {
                v > 170 -> 226
                v < 70 -> 36
                else -> 128
            }
            pixels[i] = (0xFF shl 24) or (g shl 16) or (g shl 8) or g
        }
        Bitmap.createBitmap(pixels, size, size, Bitmap.Config.ARGB_8888)
    }

    val tilePaintLight: android.graphics.Paint by lazy {
        android.graphics.Paint().apply {
            shader = BitmapShader(tileBitmap, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT)
            alpha = 10 // ~0.038 subtle metallic micro-grain
            isFilterBitmap = false
        }
    }

    val tilePaintPaper: android.graphics.Paint by lazy {
        android.graphics.Paint().apply {
            shader = BitmapShader(tileBitmap, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT)
            alpha = 14
            isFilterBitmap = false
        }
    }
}

/**
 * Photo-realistic sculpted solid matte-black anodized aluminum deck with overhead satin crown,
 * cylindrical edge rolloff, bead-blast micro-grain, and crisp 3-layer machined silver top chamfer lip.
 */
fun Modifier.anodizedDeckBackground(topHairline: Boolean = true): Modifier = this.drawBehind {
    // 1. Overhead-lit anodized aluminum vertical gradient
    drawRect(
        brush = Brush.verticalGradient(
            0.00f to PlataMaterialColors.AnodizedDeckTop,
            0.24f to PlataMaterialColors.AnodizedDeckMid,
            0.58f to PlataMaterialColors.AnodizedChassis,
            1.00f to PlataMaterialColors.AnodizedDeckBot
        )
    )

    // 2. Soft cylindrical body curvature overhead sheen
    drawRect(
        brush = Brush.radialGradient(
            colors = listOf(Color.White.copy(alpha = 0.085f), Color.Transparent),
            center = Offset(size.width * 0.48f, size.height * 0.08f),
            radius = (size.width * 0.65f).coerceAtLeast(180f)
        )
    )

    // 3. Left / right cylindrical bezel shadow falloff
    drawRect(
        brush = Brush.horizontalGradient(
            0.00f to Color.Black.copy(alpha = 0.32f),
            0.22f to Color.Transparent,
            0.78f to Color.Transparent,
            1.00f to Color.Black.copy(alpha = 0.36f)
        )
    )

    // 4. Bead-blast anodized metal grain tile
    drawIntoCanvas { canvas ->
        canvas.nativeCanvas.drawRect(0f, 0f, size.width, size.height, AnodizedGrainTexture.tilePaintLight)
    }

    // 5. Crisp 3-layer machined silver upper chamfer lip
    if (topHairline) {
        val h1 = 1.dp.toPx()
        val h2 = 1.25.dp.toPx()
        val h3 = 2.dp.toPx()
        drawRect(
            color = Color.Black.copy(alpha = 0.95f),
            topLeft = Offset.Zero,
            size = Size(size.width, h1)
        )
        drawRect(
            brush = Brush.horizontalGradient(
                0.00f to Color.White.copy(alpha = 0.08f),
                0.35f to Color.White.copy(alpha = 0.38f),
                0.65f to Color.White.copy(alpha = 0.42f),
                1.00f to Color.White.copy(alpha = 0.08f)
            ),
            topLeft = Offset(0f, h1),
            size = Size(size.width, h2)
        )
        drawRect(
            color = Color.White.copy(alpha = 0.06f),
            topLeft = Offset(0f, h1 + h2),
            size = Size(size.width, h3)
        )
    }
}

/**
 * Deeply milled 3D CNC cavity carved into anodized aluminum:
 * dark top-left inner wall occlusion + bright metallic bottom-right catch-light chamfer rim.
 */
fun Modifier.cncRecessedWell(
    cornerRadius: Dp = 10.dp,
    strokeColor: Color = Color.White.copy(alpha = 0.08f)
): Modifier = this.drawWithContent {
    val crPx = cornerRadius.toPx()
    val cr = CornerRadius(crPx, crPx)

    // Base recessed cavity gradient
    drawRoundRect(
        brush = Brush.verticalGradient(
            colors = listOf(Color(0xFF050607), PlataMaterialColors.RecessedWell, Color(0xFF121316))
        ),
        cornerRadius = cr
    )
    // Deep inner top overhang shadow
    drawRoundRect(
        brush = Brush.verticalGradient(
            0.00f to Color.Black.copy(alpha = 0.90f),
            0.22f to Color.Black.copy(alpha = 0.25f),
            0.46f to Color.Transparent
        ),
        cornerRadius = cr
    )

    drawContent()

    // Machined chamfer lip: dark top-left drop-in rim, bright metallic bottom-right catch-light
    drawRoundRect(
        brush = Brush.linearGradient(
            0.00f to Color.Black.copy(alpha = 0.95f),
            0.50f to Color.Black.copy(alpha = 0.42f),
            1.00f to Color.White.copy(alpha = 0.28f),
            start = Offset.Zero,
            end = Offset(size.width, size.height)
        ),
        cornerRadius = cr,
        style = Stroke(width = 1.4.dp.toPx())
    )
    if (strokeColor.alpha > 0.001f) {
        drawRoundRect(
            color = strokeColor,
            cornerRadius = cr,
            style = Stroke(width = 0.6.dp.toPx())
        )
    }
}

/**
 * 3D Sculpted CNC machined aluminum keycap with top-left specular bevel & cast shadow.
 */
fun Modifier.sculptedKeyBackground(
    cornerRadius: Dp = 8.dp,
    isDepressed: Boolean = false,
    isCrimsonAccented: Boolean = false,
    accentBorderColor: Color? = null
): Modifier = this.drawWithContent {
    val crPx = cornerRadius.toPx()
    val cr = CornerRadius(crPx, crPx)

    // Subtle cast drop shadow beneath raised keycap
    if (!isDepressed) {
        drawRoundRect(
            color = Color.Black.copy(alpha = 0.52f),
            topLeft = Offset(0f, 2.dp.toPx()),
            size = Size(size.width, size.height),
            cornerRadius = cr
        )
    }

    val fillColors = when {
        isCrimsonAccented && isDepressed -> listOf(Color(0xFF160B0D), Color(0xFF241114))
        isCrimsonAccented -> listOf(Color(0xFF2E1619), Color(0xFF1B0E10), Color(0xFF120A0B))
        isDepressed -> listOf(Color(0xFF090A0C), Color(0xFF17191D))
        else -> listOf(PlataMaterialColors.KeyFaceTop, PlataMaterialColors.KeyFaceMid, PlataMaterialColors.KeyFaceBot)
    }
    drawRoundRect(
        brush = Brush.verticalGradient(fillColors),
        cornerRadius = cr
    )

    if (!isDepressed) {
        drawRoundRect(
            brush = Brush.verticalGradient(
                0.00f to Color.White.copy(alpha = if (isCrimsonAccented) 0.16f else 0.13f),
                0.45f to Color.Transparent
            ),
            cornerRadius = cr
        )
    }

    drawContent()

    // Specular beveled rim
    drawRoundRect(
        brush = Brush.linearGradient(
            colors = if (isDepressed) {
                listOf(Color.Black.copy(alpha = 0.94f), Color.Transparent, Color.White.copy(alpha = 0.22f))
            } else {
                listOf(
                    Color.White.copy(alpha = if (isCrimsonAccented) 0.34f else 0.30f),
                    Color.White.copy(alpha = 0.06f),
                    Color.Black.copy(alpha = 0.80f)
                )
            },
            start = Offset.Zero,
            end = Offset(size.width, size.height)
        ),
        cornerRadius = cr,
        style = Stroke(width = 1.05.dp.toPx())
    )

    val outerStroke = when {
        accentBorderColor != null -> accentBorderColor
        isCrimsonAccented -> PlataMaterialColors.CrimsonAccent.copy(alpha = 0.88f)
        isDepressed -> PlataMaterialColors.SatinSilverLight.copy(alpha = 0.72f)
        else -> null
    }
    if (outerStroke != null) {
        drawRoundRect(
            color = outerStroke,
            cornerRadius = cr,
            style = Stroke(width = if (accentBorderColor != null) 1.25.dp.toPx() else 0.9.dp.toPx())
        )
    }
}

/**
 * Mechanical anodized hardware key press feel: crisp 90ms press-down + damped spring release.
 */
fun Modifier.machinedPressFeedback(
    interactionSource: InteractionSource,
    pressedScale: Float = 0.96f,
    pressTravelDp: Dp = 1.2.dp
): Modifier = composed {
    val pressed by interactionSource.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed) pressedScale else 1f,
        animationSpec = if (pressed) tween(90) else spring(stiffness = Spring.StiffnessMediumLow, dampingRatio = Spring.DampingRatioNoBouncy),
        label = "machinedScale"
    )
    val travel by animateDpAsState(
        targetValue = if (pressed) pressTravelDp else 0.dp,
        animationSpec = if (pressed) tween(90) else spring(stiffness = Spring.StiffnessMediumLow, dampingRatio = Spring.DampingRatioNoBouncy),
        label = "machinedTravel"
    )
    this.graphicsLayer {
        scaleX = scale
        scaleY = scale
        translationY = travel.toPx()
    }
}

/**
 * Glossy crimson enamel pilot jewel (supports recessed concave shutter dimple or convex pilot lamp).
 */
@Composable
fun CrimsonPilotDot(
    size: Dp = 7.dp,
    glow: Boolean = true,
    concave: Boolean = false,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size + 3.dp)) {
        val cx = this.size.width * 0.5f
        val cy = this.size.height * 0.5f
        val r = size.toPx() * 0.5f

        if (glow) {
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(PlataMaterialColors.CrimsonAccent.copy(alpha = 0.55f), Color.Transparent),
                    center = Offset(cx, cy),
                    radius = r * 1.9f
                ),
                radius = r * 1.9f,
                center = Offset(cx, cy)
            )
        }

        // Recessed socket
        drawCircle(color = Color.Black.copy(alpha = 0.88f), radius = r + 1.dp.toPx(), center = Offset(cx, cy))
        drawCircle(
            brush = Brush.linearGradient(
                colors = listOf(Color.Black.copy(alpha = 0.95f), Color.White.copy(alpha = 0.32f)),
                start = Offset(cx - r, cy - r),
                end = Offset(cx + r, cy + r)
            ),
            radius = r + 1.dp.toPx(),
            center = Offset(cx, cy),
            style = Stroke(width = 0.7.dp.toPx())
        )

        if (concave) {
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(Color(0xFFDA2A32), Color(0xFFA8161E), Color(0xFF4E0A0E)),
                    center = Offset(cx + r * 0.22f, cy + r * 0.34f),
                    radius = r * 1.4f
                ),
                radius = r,
                center = Offset(cx, cy)
            )
            drawCircle(
                brush = Brush.linearGradient(
                    colors = listOf(Color.Black.copy(alpha = 0.85f), Color.Transparent, Color.White.copy(alpha = 0.28f)),
                    start = Offset(cx - r, cy - r),
                    end = Offset(cx + r, cy + r)
                ),
                radius = r,
                center = Offset(cx, cy),
                style = Stroke(width = 1.dp.toPx())
            )
        } else {
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(Color(0xFFFF767A), PlataMaterialColors.CrimsonAccent, Color(0xFF6E0C12)),
                    center = Offset(cx - r * 0.38f, cy - r * 0.40f),
                    radius = r * 1.35f
                ),
                radius = r,
                center = Offset(cx, cy)
            )
            drawCircle(
                color = Color.White.copy(alpha = 0.58f),
                radius = (r * 0.24f).coerceAtLeast(0.8.dp.toPx()),
                center = Offset(cx - r * 0.32f, cy - r * 0.32f)
            )
        }
    }
}

/**
 * Brushed metallic silver bezel collar encircling the active optical glass filter marble.
 */
@Composable
fun BrushedSilverFilterRing(
    diameter: Dp = 30.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(diameter)) {
        val strokeW = 2.6.dp.toPx()
        val r = (size.minDimension - strokeW) * 0.5f
        // Cast shadow rim
        drawCircle(
            color = Color.Black.copy(alpha = 0.75f),
            radius = r,
            center = Offset(center.x, center.y + 1.2.dp.toPx()),
            style = Stroke(width = strokeW)
        )
        // Brushed metallic ring
        drawCircle(
            brush = Brush.linearGradient(
                colors = listOf(Color(0xFFF0F0F2), Color(0xFFA8AAB0), Color(0xFF5C5E64), Color(0xFFBDC0C6)),
                start = Offset.Zero,
                end = Offset(size.width, size.height)
            ),
            radius = r,
            center = center,
            style = Stroke(width = strokeW)
        )
    }
}

/**
 * Precision vector self-timer icon (replaces emoji).
 */
@Composable
fun SelfTimerVectorIcon(
    tint: Color,
    size: Dp = 13.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val sw = 1.25.dp.toPx()
        val cx = this.size.width * 0.5f
        val cy = this.size.height * 0.56f
        val r = this.size.minDimension * 0.36f
        // Top mechanical plunger stem & cap
        drawLine(tint, Offset(cx - r * 0.42f, cy - r - 2.dp.toPx()), Offset(cx + r * 0.42f, cy - r - 2.dp.toPx()), sw, StrokeCap.Round)
        drawLine(tint, Offset(cx, cy - r - 2.dp.toPx()), Offset(cx, cy - r), sw, StrokeCap.Round)
        // Dial circle
        drawCircle(color = tint, radius = r, center = Offset(cx, cy), style = Stroke(width = sw))
        // Hand angled to 1:30
        drawLine(tint, Offset(cx, cy), Offset(cx + r * 0.52f, cy - r * 0.46f), sw, StrokeCap.Round)
    }
}

/**
 * Minimal precision vector silhouette of a classic German vertical silver-gelatin darkroom enlarger
 * (lamp house + lens stage + projected light cone + easel baseboard + vertical support rail).
 * Replaces alarm-siren beacon iconography cleanly.
 */
@Composable
fun DarkroomEnlargerVectorIcon(
    tint: Color = Color(0xFFFFC4BA),
    size: Dp = 17.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val w = this.size.width
        val h = this.size.height
        val cx = w * 0.5f

        // Enlarger lamp housing
        drawRoundRect(
            color = tint.copy(alpha = 0.95f),
            topLeft = Offset(cx - w * 0.24f, h * 0.08f),
            size = Size(w * 0.48f, h * 0.24f),
            cornerRadius = CornerRadius(2.dp.toPx(), 2.dp.toPx())
        )
        // Lens collar
        drawRoundRect(
            color = tint.copy(alpha = 0.85f),
            topLeft = Offset(cx - w * 0.14f, h * 0.35f),
            size = Size(w * 0.28f, h * 0.10f),
            cornerRadius = CornerRadius(1.dp.toPx(), 1.dp.toPx())
        )
        // Projected light cone onto baseboard
        val cone = Path().apply {
            moveTo(cx - w * 0.11f, h * 0.47f)
            lineTo(cx + w * 0.11f, h * 0.47f)
            lineTo(cx + w * 0.34f, h * 0.80f)
            lineTo(cx - w * 0.34f, h * 0.80f)
            close()
        }
        drawPath(
            path = cone,
            brush = Brush.verticalGradient(
                colors = listOf(tint.copy(alpha = 0.55f), tint.copy(alpha = 0.14f)),
                startY = h * 0.47f,
                endY = h * 0.80f
            )
        )
        // Easel baseboard
        drawRoundRect(
            color = tint.copy(alpha = 0.92f),
            topLeft = Offset(w * 0.10f, h * 0.82f),
            size = Size(w * 0.80f, h * 0.11f),
            cornerRadius = CornerRadius(1.2.dp.toPx(), 1.2.dp.toPx())
        )
        // Vertical support rail
        drawLine(
            color = tint.copy(alpha = 0.75f),
            start = Offset(w * 0.80f, h * 0.20f),
            end = Offset(w * 0.80f, h * 0.82f),
            strokeWidth = 1.4.dp.toPx()
        )
    }
}

/**
 * Precision vector German darkroom crimson safelight beacon icon (legacy alias kept for compile safety).
 */
@Composable
fun SafelightBeaconVectorIcon(
    tint: Color = Color(0xFFEC3834),
    size: Dp = 20.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val cx = this.size.width * 0.5f
        val baseY = this.size.height * 0.78f
        val domeR = this.size.width * 0.24f

        // Soft crimson safelight aura
        drawCircle(
            brush = Brush.radialGradient(
                colors = listOf(tint.copy(alpha = 0.55f), Color.Transparent),
                center = Offset(cx, this.size.height * 0.54f),
                radius = this.size.width * 0.62f
            ),
            radius = this.size.width * 0.62f,
            center = Offset(cx, this.size.height * 0.54f)
        )

        // Base plinth
        drawRoundRect(
            color = tint,
            topLeft = Offset(cx - domeR * 1.25f, baseY),
            size = Size(domeR * 2.5f, this.size.height * 0.13f),
            cornerRadius = CornerRadius(2.dp.toPx(), 2.dp.toPx())
        )

        // Safelight dome body
        val dome = Path().apply {
            moveTo(cx - domeR, baseY - 1.dp.toPx())
            lineTo(cx - domeR * 0.85f, baseY - domeR * 1.15f)
            cubicTo(
                cx - domeR * 0.85f, baseY - domeR * 2.05f,
                cx + domeR * 0.85f, baseY - domeR * 2.05f,
                cx + domeR * 0.85f, baseY - domeR * 1.15f
            )
            lineTo(cx + domeR, baseY - 1.dp.toPx())
            close()
        }
        drawPath(dome, color = tint)

        // 5 radial safelight emission rays
        val rayOriginY = baseY - domeR * 1.1f
        val innerR = domeR * 1.48f
        val outerR = domeR * 2.08f
        val anglesDeg = listOf(-160.0, -125.0, -90.0, -55.0, -20.0)
        anglesDeg.forEach { deg ->
            val rad = deg * PI / 180.0
            val sx = cx + (cos(rad) * innerR).toFloat()
            val sy = rayOriginY + (sin(rad) * innerR).toFloat()
            val ex = cx + (cos(rad) * outerR).toFloat()
            val ey = rayOriginY + (sin(rad) * outerR).toFloat()
            drawLine(tint, Offset(sx, sy), Offset(ex, ey), 1.4.dp.toPx(), StrokeCap.Round)
        }
    }
}

/**
 * Precision optical loupe crosshair icon (replaces ⌖ unicode symbol).
 */
@Composable
fun LoupeScopeVectorIcon(
    tint: Color,
    size: Dp = 11.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val sw = 1.1.dp.toPx()
        val cx = this.size.width * 0.5f
        val cy = this.size.height * 0.5f
        val r = this.size.minDimension * 0.34f
        drawCircle(color = tint, radius = r, center = Offset(cx, cy), style = Stroke(width = sw))
        drawLine(tint, Offset(cx, 0.5.dp.toPx()), Offset(cx, cy - r * 0.55f), sw, StrokeCap.Round)
        drawLine(tint, Offset(cx, cy + r * 0.55f), Offset(cx, this.size.height - 0.5.dp.toPx()), sw, StrokeCap.Round)
        drawLine(tint, Offset(0.5.dp.toPx(), cy), Offset(cx - r * 0.55f, cy), sw, StrokeCap.Round)
        drawLine(tint, Offset(cx + r * 0.55f, cy), Offset(this.size.width - 0.5.dp.toPx(), cy), sw, StrokeCap.Round)
    }
}

/**
 * Precision 4-square film catalog grid icon (for Film Drawer button).
 */
@Composable
fun FilmGridVectorIcon(
    tint: Color,
    size: Dp = 11.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val gap = 1.8.dp.toPx()
        val cell = (this.size.minDimension - gap) * 0.5f
        val cr = CornerRadius(1.2.dp.toPx(), 1.2.dp.toPx())
        for (r in 0..1) {
            for (c in 0..1) {
                drawRoundRect(
                    color = tint,
                    topLeft = Offset(c * (cell + gap), r * (cell + gap)),
                    size = Size(cell, cell),
                    cornerRadius = cr
                )
            }
        }
    }
}

/**
 * Precision chevron triangle for EV readout pointer.
 */
@Composable
fun MachinedPointerTriangle(
    tint: Color,
    size: Dp = 7.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val p = Path().apply {
            moveTo(0f, 0f)
            lineTo(this@Canvas.size.width, this@Canvas.size.height * 0.5f)
            lineTo(0f, this@Canvas.size.height)
            close()
        }
        drawPath(p, color = tint)
    }
}
