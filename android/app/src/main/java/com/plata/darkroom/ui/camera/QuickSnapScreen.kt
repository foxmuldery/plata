package com.plata.darkroom.ui.camera

import android.animation.ValueAnimator
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Paint
import android.graphics.Shader
import android.graphics.SurfaceTexture
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.gl.PlataGLRenderer
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.tr
import com.plata.darkroom.ui.components.PlataGLViewport
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.sin

internal data class QuickSnapLedger(
    val totalShutterCount: Long = 0,
    val unreviewedQuickSnapCount: Int = 0,
    val latestQuickSnapAtMs: Long = 0L
) {
    fun shutterCommitted(isQuickSnap: Boolean, capturedAtMs: Long = 0L): QuickSnapLedger = copy(
        totalShutterCount = if (totalShutterCount == Long.MAX_VALUE) totalShutterCount else totalShutterCount + 1,
        unreviewedQuickSnapCount = if (isQuickSnap) (unreviewedQuickSnapCount + 1).coerceAtMost(99) else unreviewedQuickSnapCount,
        latestQuickSnapAtMs = if (isQuickSnap) maxOf(latestQuickSnapAtMs, capturedAtMs) else latestQuickSnapAtMs
    )

    fun openReview(): QuickSnapLedger = copy(unreviewedQuickSnapCount = 0)
}

internal data class QuickSnapFocalState(val front: Boolean = false, val lastRearFocal: Int = 35) {
    val slotIndex: Int get() = if (front) 0 else rearStops.indexOf(lastRearFocal).coerceAtLeast(0) + 1

    fun selectSlot(index: Int): QuickSnapFocalState = if (index == 0) copy(front = true)
    else rearStops.getOrNull(index - 1)?.let { QuickSnapFocalState(false, it) } ?: this

    fun flip(): QuickSnapFocalState = copy(front = !front)

    companion object {
        val rearStops = listOf(24, 28, 35, 50)
        fun slotAt(fraction: Float): Int = if (fraction.isFinite()) (fraction * 5).toInt().coerceIn(0, 4) else 0
    }
}

internal data class QuickSnapCapDrag(val maxDistance: Float = 0f, val travel: Float = 0f) {
    val mayFire: Boolean get() = maxDistance < 10f
    val unscrewed: Boolean get() = !mayFire && travel >= 42f
    val toothCount: Int get() = if (mayFire) 0 else floor(travel.coerceAtMost(42f) / 10f).toInt()
    fun move(distance: Float, segment: Float): QuickSnapCapDrag =
        if (distance.isFinite() && segment.isFinite()) copy(
            maxDistance = maxOf(maxDistance, distance),
            travel = (travel + segment.coerceAtLeast(0f)).coerceAtMost(42f)
        ) else this
}

// 8-stop circular anisotropic lathe-brushed silver color stops (Deadline 1).
private val LatheSilverStops: Array<Pair<Float, Color>> = arrayOf(
    0.000f to Color(0xFFEEF1F6),
    0.143f to Color(0xFF9FA6B2),
    0.286f to Color(0xFFDCE1E9),
    0.429f to Color(0xFF7A818D),
    0.571f to Color(0xFFF2F4F8),
    0.714f to Color(0xFF98A0AC),
    0.857f to Color(0xFFD6DCE5),
    1.000f to Color(0xFFEEF1F6)
)

private val EnamelRed = Color(0xFFC8232C)
private val EngravedSilver = Color(0xFFD4D8DF)
private val OpticWhite = Color(0xFFEEF0F4)
private val MutedScale = Color(0xFF9CA2AE)

/** Cached 128×128 deterministic low-frequency anodized matte cold-forged grain tile. */
private object QuickSnapChassisGrain {
    val paint: Paint by lazy {
        val size = 128
        val raw = IntArray(size * size)
        var seed = 0x4167343719680047L
        for (i in raw.indices) {
            seed = seed * 6364136223846793005L + 1442695040888963407L
            val byteVal = ((seed ushr 56) and 0xFFL).toInt()
            raw[i] = 108 + (byteVal * 40) / 255
        }
        val pixels = IntArray(size * size)
        for (y in 0 until size) {
            val y1 = (y + 1) % size
            for (x in 0 until size) {
                val x1 = (x + 1) % size
                val g = (raw[y * size + x] + raw[y * size + x1] + raw[y1 * size + x] + raw[y1 * size + x1]) ushr 2
                // 3.5% subtle anodized matte sheen variation.
                pixels[y * size + x] = (0x0A shl 24) or (g shl 16) or (g shl 8) or g
            }
        }
        val bmp = Bitmap.createBitmap(pixels, size, size, Bitmap.Config.ARGB_8888)
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = BitmapShader(bmp, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT)
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun QuickSnapScreen(
    bitmap: Bitmap?,
    params: DarkroomParams,
    live: Boolean,
    hasCameraPermission: Boolean,
    focal: QuickSnapFocalState,
    ledger: QuickSnapLedger,
    capOn: Boolean,
    blackout: Boolean,
    serial: String,
    statusBanner: String?,
    roll: () -> Float,
    isPreciseLevel: () -> Boolean,
    exposureValue: () -> Float,
    onExit: () -> Unit,
    onSettings: () -> Unit,
    onReview: () -> Unit,
    onShutter: () -> Unit,
    onRotateTooth: () -> Unit,
    onToggleCap: () -> Unit,
    onSelectFocal: (QuickSnapFocalState) -> Unit,
    onPermission: () -> Unit,
    onSurfaceReady: (SurfaceTexture) -> Unit,
    onSurfaceDestroyed: (SurfaceTexture?) -> Unit,
    onRendererCreated: (PlataGLRenderer) -> Unit
) {
    BackHandler(onBack = onExit)
    val latestExit by rememberUpdatedState(onExit)
    val latestFlip by rememberUpdatedState { onSelectFocal(focal.flip()) }

    BoxWithConstraints(
        Modifier
            .fillMaxSize()
            .background(
                Brush.linearGradient(
                    0f to Color(0xFF16181C),
                    .45f to Color(0xFF111317),
                    1f to Color(0xFF0E0F12)
                )
            )
            .drawBehind {
                drawContext.canvas.nativeCanvas.drawRect(
                    0f, 0f, size.width, size.height, QuickSnapChassisGrain.paint
                )
            }
            .statusBarsPadding()
    ) {
        val landscape = maxWidth > maxHeight
        val narrow = maxWidth < 350.dp
        val sideMargin = if (narrow) 12.dp else 18.dp
        val contentWidth = (maxWidth - sideMargin * 2).coerceAtLeast(120.dp)
            .coerceAtMost(if (landscape) maxHeight * 1.16f else 460.dp)
        val shutterDiameter = when {
            landscape -> 66.dp
            narrow -> 74.dp
            else -> 78.dp
        }
        val railWidth = minOf(contentWidth, if (narrow) 216.dp else 224.dp)
        val railHeight = 46.dp
        val topOffset = if (landscape) 4.dp else 12.dp
        val shoulderHeight = 48.dp
        val shoulderToFinder = if (landscape) 4.dp else 14.dp
        val bottomCleanMargin = if (landscape) 10.dp else 40.dp

        val lowerDeckTarget = if (landscape) {
            shutterDiameter + railHeight + 14.dp
        } else {
            maxOf(shutterDiameter + railHeight + 70.dp, maxHeight * 0.34f)
        }
        val maxFinderHeight = (maxHeight - topOffset - shoulderHeight - shoulderToFinder - lowerDeckTarget - bottomCleanMargin)
            .coerceAtLeast(80.dp)
        val targetFinderHeight = if (landscape) maxFinderHeight else minOf(maxFinderHeight, maxHeight * 0.53f)
        val finderWidth = if (landscape) minOf(contentWidth, targetFinderHeight * 1.52f) else contentWidth
        val finderHeight = if (landscape) targetFinderHeight else minOf(targetFinderHeight, finderWidth * 1.06f)

        val remainingLower = (maxHeight - topOffset - shoulderHeight - shoulderToFinder - finderHeight - bottomCleanMargin)
            .coerceAtLeast(shutterDiameter + railHeight + 24.dp)
        val finderToShutterGap = if (landscape) 6.dp
        else ((remainingLower - shutterDiameter - railHeight - 28.dp) * 0.58f).coerceIn(24.dp, 46.dp)
        val shutterToRailGap = if (landscape) 6.dp
        else (remainingLower - finderToShutterGap - shutterDiameter - railHeight).coerceIn(26.dp, 32.dp)

        Column(
            Modifier.fillMaxSize(),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Spacer(Modifier.height(topOffset))

            // Top symmetrical shoulders strictly flush with viewfinder left & right edges (18dp margin).
            Row(
                Modifier
                    .width(finderWidth)
                    .height(shoulderHeight)
                    .pointerInput(Unit) {
                        awaitEachGesture {
                            val first = awaitFirstDown(requireUnconsumed = false)
                            var origin: Float? = null
                            while (true) {
                                val e = awaitPointerEvent()
                                val pressed = e.changes.filter { it.pressed }
                                if (pressed.size == 2) {
                                    val midpoint = pressed.map { it.position.y }.average().toFloat()
                                    val initial = origin ?: midpoint.also { origin = it }
                                    if (midpoint - initial >= 64.dp.toPx()) {
                                        e.changes.forEach { it.consume() }
                                        latestExit()
                                        break
                                    }
                                } else if (origin != null || pressed.none { it.id == first.id }) break
                            }
                        }
                    },
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    Modifier
                        .height(48.dp)
                        .combinedClickable(
                            onClickLabel = tr("返回专业相机"),
                            onLongClickLabel = tr("设置与诊断"),
                            role = Role.Button,
                            onClick = onExit,
                            onLongClick = onSettings
                        ),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Canvas(Modifier.size(5.5.dp)) {
                        val r = size.minDimension / 2f
                        drawCircle(Color.Black.copy(alpha = .85f), r)
                        drawCircle(
                            Brush.radialGradient(
                                listOf(Color(0xFFE0343E), EnamelRed, Color(0xFF780E14)),
                                center = center - Offset(r * .25f, r * .25f),
                                radius = r * 1.2f
                            ),
                            r - .5.dp.toPx()
                        )
                        drawCircle(
                            Brush.verticalGradient(listOf(Color.Black.copy(alpha = .9f), Color.White.copy(alpha = .14f))),
                            r - .3.dp.toPx(),
                            style = Stroke(.6.dp.toPx())
                        )
                    }
                    Text(
                        "Ag47",
                        color = EngravedSilver,
                        fontSize = 16.5.sp,
                        fontWeight = FontWeight.Medium,
                        letterSpacing = 0.3.sp
                    )
                }

                QuickSnapCounter(ledger.unreviewedQuickSnapCount, onReview)
            }

            Spacer(Modifier.height(shoulderToFinder))

            // Panel 01: 5-layer optical coated viewfinder window.
            Box(
                Modifier
                    .size(finderWidth, finderHeight)
                    .shadow(14.dp, RoundedCornerShape(24.dp), ambientColor = Color.Black, spotColor = Color.Black)
                    .clip(RoundedCornerShape(24.dp))
                    .pointerInput(Unit) { detectTapGestures(onDoubleTap = { latestFlip() }) }
            ) {
                PlataGLViewport(
                    bitmap = bitmap,
                    params = params,
                    useExternalCamera = live && hasCameraPermission,
                    modifier = Modifier.fillMaxSize(),
                    onSurfaceTextureReady = onSurfaceReady,
                    onSurfaceTextureDestroyed = onSurfaceDestroyed,
                    onRendererCreated = onRendererCreated
                )
                OpticalCoatedViewfinderOverlay(
                    serial = serial,
                    totalShutterCount = ledger.totalShutterCount,
                    roll = roll,
                    exposureValue = exposureValue,
                    isPreciseLevel = isPreciseLevel,
                    modifier = Modifier.fillMaxSize()
                )
                if (blackout) Box(Modifier.fillMaxSize().background(Color(0xFF0E0F12)))
                if (statusBanner != null && hasCameraPermission) {
                    Text(
                        statusBanner,
                        color = OpticWhite,
                        fontSize = 11.sp,
                        fontFamily = FontFamily.Monospace,
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .padding(bottom = 22.dp)
                            .background(Color(0xCC0E0F12), RoundedCornerShape(999.dp))
                            .padding(horizontal = 10.dp, vertical = 4.dp)
                    )
                }
                if (!hasCameraPermission) {
                    Text(
                        tr("点击授权相机实时黑白取景"),
                        color = EngravedSilver,
                        fontSize = 13.sp,
                        modifier = Modifier
                            .align(Alignment.Center)
                            .height(48.dp)
                            .clickable(role = Role.Button, onClick = onPermission)
                            .padding(10.dp)
                    )
                }
            }

            Spacer(Modifier.height(finderToShutterGap))

            // Panel 03: Dual-state CNC knurled shutter assembly.
            QuickSnapShutter(
                capOn = capOn,
                diameter = shutterDiameter,
                onShutter = onShutter,
                onRotateTooth = onRotateTooth,
                onToggleCap = onToggleCap
            )

            Spacer(Modifier.height(shutterToRailGap))

            // Panel 04: Plateless dark-milled 5-detent narrow groove + straddling brushed silver bead.
            QuickSnapFocalRail(
                focal = focal,
                onSelect = onSelectFocal,
                modifier = Modifier.width(railWidth).height(railHeight)
            )

            // Pure empty matte-black anodized bottom safe zone (>= 38-44dp, zero swipe-up drawers).
            Spacer(Modifier.height(bottomCleanMargin))
        }
    }
}

/** Panel 02: 20dp visual flush-recessed 4-layer circular magnifier mechanical frame counter (48dp hit target). */
@Composable
private fun QuickSnapCounter(count: Int, onReview: () -> Unit) {
    val label = tr("打开最新快拍")
    val stateText = "%02d".format(count.coerceIn(0, 99))
    val isSilent = count == 0
    val anim = ValueAnimator.areAnimatorsEnabled()

    Box(
        Modifier
            .size(48.dp)
            .semantics {
                contentDescription = label
                stateDescription = stateText
                role = Role.Button
            }
            .clickable(role = Role.Button, onClick = onReview),
        contentAlignment = Alignment.CenterEnd
    ) {
        Box(Modifier.size(21.dp), contentAlignment = Alignment.Center) {
            // Layer 1 & Layer 2a/2b: Milled chamfer + deep #08090B cavity + 4 top/bottom micro scale teeth.
            Canvas(Modifier.fillMaxSize()) {
                val r = size.minDimension / 2f
                drawCircle(Color(0xFF050608), r)
                drawCircle(
                    Brush.verticalGradient(
                        0f to Color(0xFF050608),
                        .45f to Color.Black.copy(alpha = .6f),
                        1f to OpticWhite.copy(alpha = .12f)
                    ),
                    r - .5.dp.toPx(),
                    style = Stroke(1.dp.toPx())
                )
                val wellR = r - 1.3.dp.toPx()
                val wellPath = Path().apply {
                    addOval(Rect(center.x - wellR, center.y - wellR, center.x + wellR, center.y + wellR))
                }
                drawPath(wellPath, Color(0xFF08090B))
                clipPath(wellPath) {
                    val tickOffsets = listOf(-3.6f, -1.2f, 1.2f, 3.6f)
                    val tickLen = 1.5.dp.toPx()
                    tickOffsets.forEach { dxDp ->
                        val x = center.x + dxDp.dp.toPx()
                        val topY = center.y - wellR + .6.dp.toPx()
                        val botY = center.y + wellR - .6.dp.toPx()
                        drawLine(OpticWhite.copy(alpha = .28f), Offset(x, topY), Offset(x, topY + tickLen), .6.dp.toPx(), StrokeCap.Round)
                        drawLine(OpticWhite.copy(alpha = .28f), Offset(x, botY), Offset(x, botY - tickLen), .6.dp.toPx(), StrokeCap.Round)
                    }
                }
                drawCircle(Color(0xFF383B42).copy(alpha = .65f), wellR, style = Stroke(.6.dp.toPx()))
            }

            // Layer 3: Monospaced engraved drum digits (00 = 38% silent dim gray; 01–99 = #EEF0F4 bright silver-white).
            AnimatedContent(
                targetState = count.coerceIn(0, 99),
                transitionSpec = {
                    val ms = if (anim) 90 else 0
                    (slideInVertically(tween(ms)) { if (targetState == 0) -it else it } togetherWith
                        slideOutVertically(tween(ms)) { if (targetState == 0) it else -it })
                        .using(SizeTransform(clip = true))
                },
                label = "quicksnap-odometer"
            ) { shown ->
                Text(
                    text = "%02d".format(shown),
                    color = if (isSilent) OpticWhite.copy(alpha = .38f) else OpticWhite,
                    fontSize = 8.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    fontFamily = FontFamily.Monospace,
                    style = TextStyle(fontFeatureSettings = "tnum")
                )
            }

            // Layer 2c & Layer 4: Top/bottom 25% drum curvature darkening + 35° top-left convex lens specular crescent.
            Canvas(Modifier.fillMaxSize()) {
                val wellR = size.minDimension / 2f - 1.3.dp.toPx()
                val wellRect = Rect(center.x - wellR, center.y - wellR, center.x + wellR, center.y + wellR)
                val wellPath = Path().apply { addOval(wellRect) }
                clipPath(wellPath) {
                    drawRect(
                        Brush.verticalGradient(
                            0.00f to Color.Black.copy(alpha = .72f),
                            0.25f to Color.Black.copy(alpha = .18f),
                            0.35f to Color.Transparent,
                            0.65f to Color.Transparent,
                            0.75f to Color.Black.copy(alpha = .18f),
                            1.00f to Color.Black.copy(alpha = .72f),
                            startY = wellRect.top,
                            endY = wellRect.bottom
                        )
                    )
                    val arcR = wellR * .88f
                    drawArc(
                        Brush.linearGradient(
                            listOf(Color.White.copy(alpha = .16f), Color.White.copy(alpha = .05f), Color.Transparent),
                            start = Offset(wellRect.left, wellRect.top),
                            end = Offset(wellRect.right * .85f, wellRect.center.y)
                        ),
                        startAngle = 198f,
                        sweepAngle = 94f,
                        useCenter = false,
                        topLeft = Offset(center.x - arcR, center.y - arcR),
                        size = Size(arcR * 2f, arcR * 2f),
                        style = Stroke(2.2.dp.toPx(), cap = StrokeCap.Round)
                    )
                    drawOval(
                        Brush.linearGradient(
                            listOf(Color.White.copy(alpha = .14f), Color.Transparent),
                            start = Offset(wellRect.left + wellR * .28f, wellRect.top + wellR * .20f),
                            end = Offset(wellRect.left + wellR * 1.16f, wellRect.top + wellR * .72f)
                        ),
                        topLeft = Offset(wellRect.left + wellR * .28f, wellRect.top + wellR * .20f),
                        size = Size(wellR * .88f, wellR * .52f)
                    )
                }
            }
        }
    }
}

/** Panel 03: Dual-state CNC knurled shutter button (installed concave dark-crimson cap vs bare M3 threaded plunger). */
@Composable
private fun QuickSnapShutter(
    capOn: Boolean,
    diameter: Dp,
    onShutter: () -> Unit,
    onRotateTooth: () -> Unit,
    onToggleCap: () -> Unit
) {
    var rotation by remember { mutableFloatStateOf(0f) }
    var pressed by remember { mutableStateOf(false) }
    val latestShutter by rememberUpdatedState(onShutter)
    val latestTooth by rememberUpdatedState(onRotateTooth)
    val latestToggle by rememberUpdatedState(onToggleCap)
    val shutterLabel = tr("快门")
    val capAction = tr(if (capOn) "卸下红帽" else "装上红帽")
    val scale by animateFloatAsState(if (pressed) 0.975f else 1f, tween(70), label = "shutter-press")

    Canvas(
        Modifier
            .size(diameter)
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .semantics {
                contentDescription = shutterLabel
                role = Role.Button
                onClick(label = shutterLabel) { latestShutter(); true }
                customActions = listOf(androidx.compose.ui.semantics.CustomAccessibilityAction(capAction) {
                    latestToggle(); true
                })
            }
            .pointerInput(Unit) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    pressed = true
                    var drag = QuickSnapCapDrag()
                    var previous = down.position
                    var toggled = false
                    var cancelled = false
                    while (true) {
                        val event = awaitPointerEvent()
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (!change.pressed) {
                            change.consume(); break
                        }
                        if (change.isConsumed) {
                            cancelled = true; break
                        }
                        val next = drag.move(
                            (change.position - down.position).getDistance() / density,
                            (change.position - previous).getDistance() / density
                        )
                        previous = change.position
                        if (!next.mayFire) {
                            pressed = false
                            rotation = (next.travel * 4.7f).coerceAtMost(200f)
                            if (next.toothCount > drag.toothCount) latestTooth()
                            if (next.unscrewed && !toggled) {
                                toggled = true; latestToggle()
                            }
                            change.consume()
                        }
                        drag = next
                    }
                    pressed = false
                    rotation = 0f
                    if (!cancelled && drag.mayFire) latestShutter()
                }
            }
    ) {
        val outerR = size.minDimension / 2f
        val scaleFactor = outerR / 39.dp.toPx()
        val toothDepth = 3.5.dp.toPx() * scaleFactor
        val toothInnerR = outerR - toothDepth
        val innerCollarR = toothInnerR - .6.dp.toPx() * scaleFactor
        val twistRad = rotation * PI / 180.0
        val lightAngle = -2.0943951 // 11 o'clock top-left studio light

        // Double deep contact drop shadow (0 10dp 22dp rgba(0,0,0,0.68) + 0 2dp 4dp rgba(0,0,0,0.85)).
        drawCircle(
            Brush.radialGradient(
                0f to Color.Black.copy(alpha = .68f),
                .68f to Color.Black.copy(alpha = .32f),
                1f to Color.Transparent,
                center = center + Offset(0f, 10.dp.toPx() * scaleFactor),
                radius = outerR * 1.38f
            ),
            radius = outerR * 1.38f,
            center = center + Offset(0f, 10.dp.toPx() * scaleFactor)
        )
        drawCircle(
            Color.Black.copy(alpha = .85f),
            radius = outerR * 1.03f,
            center = center + Offset(0f, 2.dp.toPx() * scaleFactor)
        )

        // Base metallic sleeve body beneath outer knurled teeth (silver-gray metallic base).
        drawCircle(
            Brush.linearGradient(
                listOf(Color(0xFF9EA4AE), Color(0xFF585E68), Color(0xFF2E323A)),
                start = center - Offset(outerR, outerR),
                end = center + Offset(outerR, outerR)
            ),
            outerR
        )

        // Deadline 1: 168 straight radial knurled micro-teeth (3.5dp deep, 0.6dp wide) × 11 o'clock light mask.
        val toothCount = 168
        val toothWidth = 0.62.dp.toPx()
        for (i in 0 until toothCount) {
            val angle = i * (2.0 * PI / toothCount)
            val cosA = cos(angle).toFloat()
            val sinA = sin(angle).toFloat()
            val directional = ((cos(angle - lightAngle) + 1.0) * 0.5).toFloat()
            val mix = if (i % 2 == 0) (0.48f + 0.52f * directional) else (0.14f + 0.34f * directional)
            val rC = ((58f + (244f - 58f) * mix) / 255f).coerceIn(0f, 1f)
            val gC = ((63f + (246f - 63f) * mix) / 255f).coerceIn(0f, 1f)
            val bC = ((72f + (250f - 72f) * mix) / 255f).coerceIn(0f, 1f)
            drawLine(
                Color(rC, gC, bC),
                Offset(center.x + cosA * toothInnerR, center.y + sinA * toothInnerR),
                Offset(center.x + cosA * outerR, center.y + sinA * outerR),
                toothWidth
            )
        }
        drawCircle(Color.Black.copy(alpha = .45f), toothInnerR, style = Stroke(.8.dp.toPx()))

        // Inner lathe-brushed silver collar: 8-stop circular anisotropic SweepGradient.
        rotate(-35f, center) {
            drawCircle(Brush.sweepGradient(*LatheSilverStops, center = center), innerCollarR)
        }
        drawCircle(
            Brush.radialGradient(
                0.46f to Color.Black.copy(alpha = .28f),
                0.66f to Color.Transparent,
                0.90f to Color.White.copy(alpha = .14f),
                1.00f to Color.Black.copy(alpha = .18f),
                center = center,
                radius = innerCollarR
            ),
            innerCollarR
        )
        for (step in 0 until 10) {
            val gr = innerCollarR * (0.58f + step * 0.04f)
            drawCircle(Color.Black.copy(alpha = if (step % 2 == 0) .055f else .025f), gr, style = Stroke(.35.dp.toPx()))
        }
        drawCircle(
            Brush.linearGradient(
                listOf(Color.White.copy(alpha = .55f), Color.Transparent, Color.Black.copy(alpha = .35f)),
                start = center - Offset(innerCollarR, innerCollarR),
                end = center + Offset(innerCollarR, innerCollarR)
            ),
            innerCollarR - .4.dp.toPx(),
            style = Stroke(.85.dp.toPx())
        )

        if (capOn) {
            // STATE A: Installed Concave Anodized Dark-Crimson Cap (34.5dp diameter).
            val capOuterR = outerR * (34.5f / 78f)
            val moatR = capOuterR + 1.8.dp.toPx() * scaleFactor
            drawCircle(Color(0xFF1C0608), moatR)
            drawCircle(Color.Black.copy(alpha = .75f), moatR, style = Stroke(1.1.dp.toPx()))

            // 120-tooth micro-knurling around crimson cap rim.
            val capTeeth = 120
            for (i in 0 until capTeeth) {
                val a = i * (2.0 * PI / capTeeth) + twistRad
                val dir = ((cos(a - lightAngle) + 1.0) * 0.5).toFloat()
                val bright = if (i % 2 == 0) (0.40f + 0.50f * dir) else (0.14f + 0.22f * dir)
                val cosA = cos(a).toFloat()
                val sinA = sin(a).toFloat()
                drawLine(
                    Color(
                        ((84f + 130f * bright) / 255f).coerceIn(0f, 1f),
                        ((10f + 24f * bright) / 255f).coerceIn(0f, 1f),
                        ((14f + 28f * bright) / 255f).coerceIn(0f, 1f)
                    ),
                    Offset(center.x + cosA * (capOuterR - 1.3.dp.toPx()), center.y + sinA * (capOuterR - 1.3.dp.toPx())),
                    Offset(center.x + cosA * (capOuterR + .5.dp.toPx()), center.y + sinA * (capOuterR + .5.dp.toPx())),
                    .42.dp.toPx()
                )
            }

            // Deadline 2: CONCAVE INVERTED BOWL LIGHTING!
            // Upper-inner bowl wall DARK (#680B10), lower-inner bowl floor BRIGHT diffuse reflection (#D12A32).
            val dishR = capOuterR - .9.dp.toPx()
            val phaseSin = sin(twistRad * 0.5).toFloat()
            val dishPath = Path().apply {
                addOval(Rect(center.x - dishR, center.y - dishR, center.x + dishR, center.y + dishR))
            }
            drawPath(
                dishPath,
                Brush.linearGradient(
                    0.00f to Color(0xFF5A080C),
                    0.28f to Color(0xFF820E14),
                    0.62f to Color(0xFFAE1820),
                    1.00f to Color(0xFFD62E36),
                    start = Offset(center.x - dishR * .22f + phaseSin * 3.dp.toPx(), center.y - dishR),
                    end = Offset(center.x + dishR * .22f - phaseSin * 3.dp.toPx(), center.y + dishR)
                )
            )
            clipPath(dishPath) {
                rotate(rotation - 35f, center) {
                    drawCircle(
                        Brush.sweepGradient(
                            0.00f to Color.White.copy(alpha = .05f),
                            0.25f to Color.Black.copy(alpha = .11f),
                            0.50f to Color.White.copy(alpha = .08f),
                            0.75f to Color.Black.copy(alpha = .09f),
                            1.00f to Color.White.copy(alpha = .05f),
                            center = center
                        ),
                        dishR
                    )
                }
                drawCircle(
                    Brush.verticalGradient(
                        listOf(Color.Black.copy(alpha = .55f), Color.Transparent, Color.White.copy(alpha = .18f)),
                        startY = center.y - dishR,
                        endY = center.y + dishR
                    ),
                    dishR - 1.dp.toPx(),
                    style = Stroke(2.2.dp.toPx())
                )
            }
            // 0.75dp anodized outer chamfer rim catchlight.
            drawCircle(
                Brush.linearGradient(
                    listOf(Color(0xBFF27C80), Color(0x52B81D24), Color(0xBF4E080C)),
                    start = center - Offset(dishR, dishR),
                    end = center + Offset(dishR, dishR)
                ),
                dishR,
                style = Stroke(.75.dp.toPx())
            )
        } else {
            // STATE B: Bare Domed Satin-Silver Plunger + 4-Layer Concentric M3 Cable-Release Bore (Panel 03 Right).
            val plungerR = 19.5.dp.toPx() * scaleFactor
            val gapR = plungerR + 1.6.dp.toPx() * scaleFactor
            drawCircle(Color(0xFF101216), gapR)

            // Layer 1: Gently domed satin-silver plunger with off-center (0.38, 0.32) radial highlight.
            drawCircle(
                Brush.radialGradient(
                    0.00f to Color(0xFFF2F4F8),
                    0.58f to Color(0xFFB4BCC6),
                    1.00f to Color(0xFF767D89),
                    center = Offset(center.x - plungerR * .24f, center.y - plungerR * .36f),
                    radius = plungerR * 1.28f
                ),
                plungerR
            )
            drawCircle(
                Brush.linearGradient(
                    listOf(Color.White.copy(alpha = .65f), Color.Black.copy(alpha = .35f)),
                    start = center - Offset(plungerR, plungerR),
                    end = center + Offset(plungerR, plungerR)
                ),
                plungerR - .4.dp.toPx(),
                style = Stroke(.7.dp.toPx())
            )

            // Layer 2: 15dp 45° tapered chamfer funnel (top dark #22262C, bottom bright #DFE4EC).
            val funnelR = 7.5.dp.toPx() * scaleFactor
            drawCircle(
                Brush.verticalGradient(
                    0.0f to Color(0xFF22262C),
                    0.5f to Color(0xFF6E7680),
                    1.0f to Color(0xFFDFE4EC),
                    startY = center.y - funnelR,
                    endY = center.y + funnelR
                ),
                funnelR
            )

            // Layer 3: 11dp deep black bore cavity (#07080A).
            val boreR = 5.5.dp.toPx() * scaleFactor
            val borePath = Path().apply {
                addOval(Rect(center.x - boreR, center.y - boreR, center.x + boreR, center.y + boreR))
            }
            drawPath(borePath, Color(0xFF07080A))

            // Layer 4: Clipped inside bore — 3 staggered off-center crescent silver-gray helical M3 thread arcs
            // (0.5dp #8E96A3) + 2.5dp #6E5332 dark antique-brass striker pin core glint.
            clipPath(borePath) {
                val threadColor = Color(0xFF8E96A3)
                for (tIdx in 0 until 3) {
                    val tr = boreR * (0.86f - tIdx * 0.19f)
                    val cx = center.x + (tIdx - 1f) * 0.45.dp.toPx() * scaleFactor
                    val cy = center.y + (0.35f + tIdx * 0.42f).dp.toPx() * scaleFactor
                    drawArc(
                        threadColor.copy(alpha = 0.82f - tIdx * 0.16f),
                        startAngle = 20f + rotation * 0.6f + tIdx * 14f,
                        sweepAngle = 148f,
                        useCenter = false,
                        topLeft = Offset(cx - tr, cy - tr),
                        size = Size(tr * 2f, tr * 2f),
                        style = Stroke(.55.dp.toPx(), cap = StrokeCap.Round)
                    )
                }
                val pinR = 1.25.dp.toPx() * scaleFactor
                drawCircle(
                    Brush.radialGradient(
                        listOf(Color(0xFF917248), Color(0xFF6E5332), Color(0xFF241A10)),
                        center = center - Offset(.3.dp.toPx(), .3.dp.toPx()),
                        radius = pinR * 1.15f
                    ),
                    pinR
                )
            }
        }
    }
}

/** Panel 04: Plateless dark-milled 5-detent narrow groove (7dp groove + 14.5dp straddling brushed silver bead). */
@Composable
private fun QuickSnapFocalRail(
    focal: QuickSnapFocalState,
    onSelect: (QuickSnapFocalState) -> Unit,
    modifier: Modifier = Modifier
) {
    val current by rememberUpdatedState(focal)
    val choose by rememberUpdatedState(onSelect)
    val springAllowed = ValueAnimator.areAnimatorsEnabled()
    val beadFraction by animateFloatAsState(
        (focal.slotIndex + .5f) / 5f,
        animationSpec = if (springAllowed) spring(dampingRatio = .62f, stiffness = 560f) else tween(0),
        label = "silver-bead"
    )

    Box(
        modifier.pointerInput(Unit) {
            fun select(x: Float) {
                choose(current.selectSlot(QuickSnapFocalState.slotAt(x / size.width.coerceAtLeast(1))))
            }
            detectDragGestures(onDragStart = { select(it.x) }) { c, _ ->
                select(c.position.x); c.consume()
            }
        }
    ) {
        val labelRowHeight = 15.dp
        val grooveTopY = 24.dp // 9dp gap below 15dp engraved label row.
        val grooveHeight = 7.dp
        val beadDiameter = 14.5.dp

        // Dark-milled narrow groove (7dp tall, R3.5) + 5 pure-black steel ball dimples + straddling 14.5dp lathe silver bead.
        Canvas(Modifier.fillMaxSize()) {
            val w = size.width
            val step = w / 5f
            val gTop = grooveTopY.toPx()
            val gH = grooveHeight.toPx()
            val gCenterY = gTop + gH / 2f
            val padX = 4.dp.toPx()
            val gRect = Rect(padX, gTop, (w - padX).coerceAtLeast(padX + 20f), gTop + gH)
            val corner = 3.5.dp.toPx()
            val groovePath = Path().apply { addRoundRect(RoundRect(gRect, CornerRadius(corner))) }

            // Bottom outer edge 0.6dp 13% white machined lip catchlight.
            drawLine(
                Color.White.copy(alpha = .13f),
                Offset(gRect.left + corner, gRect.bottom + .45.dp.toPx()),
                Offset(gRect.right - corner, gRect.bottom + .45.dp.toPx()),
                .6.dp.toPx(),
                StrokeCap.Round
            )

            // Base milled pocket (#060709) + strong upper-inner shadow (inset 0 2dp 3dp rgba(0,0,0,0.95)).
            drawPath(groovePath, Color(0xFF060709))
            clipPath(groovePath) {
                drawRect(
                    Brush.verticalGradient(
                        0.00f to Color.Black.copy(alpha = .95f),
                        0.42f to Color.Black.copy(alpha = .55f),
                        0.78f to Color.Transparent,
                        1.00f to Color.White.copy(alpha = .06f),
                        startY = gRect.top,
                        endY = gRect.bottom
                    )
                )
                // 5 pure-black steel ball detent dimples (3.8dp #030405 + crisp top-left specular pinpoint).
                val dimpleR = 1.9.dp.toPx()
                for (i in 0..4) {
                    val cx = (i + .5f) * step
                    drawCircle(
                        Brush.radialGradient(
                            listOf(Color(0xFF2C3036), Color(0xFF0C0E11), Color(0xFF030405)),
                            center = Offset(cx - .65.dp.toPx(), gCenterY - .65.dp.toPx()),
                            radius = dimpleR * 1.15f
                        ),
                        dimpleR,
                        Offset(cx, gCenterY)
                    )
                    drawCircle(
                        Color.White.copy(alpha = .45f),
                        .52.dp.toPx(),
                        Offset(cx - .65.dp.toPx(), gCenterY - .65.dp.toPx())
                    )
                }
            }

            // Engraved `|` separator between selfie & 24 + subtle `·` middle dots between 24 · 28 · 35 · 50.
            drawLine(
                MutedScale.copy(alpha = .55f),
                Offset(step, 2.dp.toPx()),
                Offset(step, 13.dp.toPx()),
                1.dp.toPx(),
                StrokeCap.Round
            )
            val midLabelY = labelRowHeight.toPx() * .5f
            for (idx in 2..4) {
                drawCircle(MutedScale.copy(alpha = .55f), .85.dp.toPx(), Offset(idx * step, midLabelY))
            }

            // Lathe-turned 14.5dp silver bead straddling above & below the 7dp narrow groove.
            val beadCenter = Offset(w * beadFraction, gCenterY)
            val beadR = beadDiameter.toPx() / 2f
            drawCircle(
                Brush.radialGradient(
                    0f to Color.Black.copy(alpha = .85f),
                    .65f to Color.Black.copy(alpha = .35f),
                    1f to Color.Transparent,
                    center = beadCenter + Offset(0f, 2.dp.toPx()),
                    radius = beadR * 1.45f
                ),
                radius = beadR * 1.45f,
                center = beadCenter + Offset(0f, 2.dp.toPx())
            )
            rotate(-35f, beadCenter) {
                drawCircle(Brush.sweepGradient(*LatheSilverStops, center = beadCenter), beadR, beadCenter)
            }
            drawCircle(
                Brush.radialGradient(
                    0.00f to Color.White.copy(alpha = .32f),
                    0.48f to Color.Transparent,
                    1.00f to Color.Black.copy(alpha = .38f),
                    center = beadCenter - Offset(beadR * .28f, beadR * .28f),
                    radius = beadR * 1.12f
                ),
                beadR,
                beadCenter
            )
            drawCircle(
                Brush.linearGradient(
                    listOf(Color.White.copy(alpha = .70f), Color.Black.copy(alpha = .45f)),
                    start = beadCenter - Offset(beadR, beadR),
                    end = beadCenter + Offset(beadR, beadR)
                ),
                beadR - .35.dp.toPx(),
                beadCenter,
                style = Stroke(.65.dp.toPx())
            )
        }

        // Engraved labels & 48dp accessible hit targets for all 5 slots.
        Row(Modifier.fillMaxSize()) {
            (0..4).forEach { index ->
                val isActive = focal.slotIndex == index
                val labelColor = if (isActive) OpticWhite else MutedScale
                val label = if (index == 0) tr("前置自拍") else "${QuickSnapFocalState.rearStops[index - 1]} mm"
                Box(
                    Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .semantics {
                            contentDescription = label
                            selected = isActive
                        }
                        .clickable(role = Role.RadioButton) { choose(current.selectSlot(index)) },
                    contentAlignment = Alignment.TopCenter
                ) {
                    if (index == 0) {
                        // Hand-drawn 1.2dp round-cap geometric selfie bust outline (height 11dp).
                        Canvas(Modifier.padding(top = 2.dp).size(14.dp, 11.dp)) {
                            val stroke = Stroke(1.2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                            val headR = size.height * .215f
                            drawCircle(labelColor, headR, Offset(size.width * .5f, headR + .7.dp.toPx()), style = stroke)
                            val shoulders = Path().apply {
                                val yBot = size.height - .8.dp.toPx()
                                val xL = size.width * .14f
                                val xR = size.width * .86f
                                moveTo(xL, yBot)
                                quadraticTo(xL + .4.dp.toPx(), size.height * .60f, size.width * .5f, size.height * .58f)
                                quadraticTo(xR - .4.dp.toPx(), size.height * .60f, xR, yBot)
                                close()
                            }
                            drawPath(shoulders, labelColor, style = stroke)
                        }
                    } else {
                        Text(
                            text = QuickSnapFocalState.rearStops[index - 1].toString(),
                            fontSize = 13.sp,
                            fontWeight = if (isActive) FontWeight.Normal else FontWeight.Light,
                            fontFamily = FontFamily.Monospace,
                            style = TextStyle(fontFeatureSettings = "tnum"),
                            color = labelColor,
                            modifier = Modifier.offset(y = (-1).dp)
                        )
                    }
                }
            }
        }
    }
}
