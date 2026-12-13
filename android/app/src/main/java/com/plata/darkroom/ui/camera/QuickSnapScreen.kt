package com.plata.darkroom.ui.camera

import android.animation.ValueAnimator
import android.app.Activity
import android.content.ContextWrapper
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Paint
import android.graphics.RuntimeShader
import android.graphics.Shader
import android.graphics.SurfaceTexture
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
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
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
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
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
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

// 8-stop circular anisotropic lathe-brushed silver palette.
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
private val EngravedSilver = Color(0xFFDADCE0)
private val OpticWhite = Color(0xFFEEF0F2)
private val MutedScale = Color(0xFFB0B3B8)

/** Cached 256×256 fine bead-blasted cold-forged anodized monochrome grain tile. */
private object QuickSnapChassisGrain {
    val paint: Paint by lazy {
        val size = 256
        val pixels = IntArray(size * size)
        var seed = 0x4167343719680047L
        for (i in pixels.indices) {
            seed = seed * 6364136223846793005L + 1442695040888963407L
            val r1 = ((seed ushr 56) and 0xFFL).toInt()
            seed = seed * 6364136223846793005L + 1442695040888963407L
            val r2 = ((seed ushr 56) and 0xFFL).toInt()
            val g = 64 + ((r1 + r2) ushr 2)
            // Tactile bead-blasted anodized micro-grain visible at 1x (zero leather, zero plastic flatness).
            pixels[i] = (0x16 shl 24) or (g shl 16) or (g shl 8) or g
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
    val view = LocalView.current

    // Full-bleed hardware immersion: hide system status bar inside QuickSnap, cleanly restore on exit to Pro mode.
    DisposableEffect(view) {
        val window = generateSequence(view.context) { (it as? ContextWrapper)?.baseContext }
            .filterIsInstance<Activity>()
            .firstOrNull()?.window
        val controller = window?.let { WindowCompat.getInsetsController(it, view) }
        controller?.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller?.hide(WindowInsetsCompat.Type.statusBars())
        onDispose {
            controller?.show(WindowInsetsCompat.Type.statusBars())
        }
    }

    val chassisShader = remember {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            RuntimeShader(QuickSnapHardwareShaders.CHASSIS_AGSL)
        } else null
    }
    val densityLocal = LocalDensity.current
    val statusBarTopPx = WindowInsets.statusBars.getTop(densityLocal).toFloat()

    BoxWithConstraints(
        Modifier
            .fillMaxSize()
            .background(
                // Fallback anodized matte black gradient (API 26-32); API 33+ renders full 2.5D PBR chassis shader below.
                Brush.linearGradient(
                    0.00f to Color(0xFF343436),
                    0.34f to Color(0xFF202022),
                    0.68f to Color(0xFF161617),
                    1.00f to Color(0xFF0F0F10)
                )
            )
    ) {
        val landscape = maxWidth > maxHeight
        val narrow = maxWidth < 350.dp
        val sideMargin = if (narrow) 12.dp else 18.dp
        val contentWidth = (maxWidth - sideMargin * 2).coerceAtLeast(120.dp)
            .coerceAtMost(if (landscape) maxHeight * 1.18f else 460.dp)
        val shutterDiameter = when {
            landscape -> 74.dp
            narrow -> 88.dp
            else -> 100.dp
        }
        val shutterCanvasSize = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) shutterDiameter * 1.32f else shutterDiameter
        val railWidth = minOf(contentWidth, if (narrow) 224.dp else 250.dp)
        val railHeight = 62.dp
        val topOffset = if (landscape) 4.dp else 10.dp
        val shoulderHeight = 48.dp
        val shoulderToFinder = if (landscape) 4.dp else 18.dp
        val bottomCleanMargin = if (landscape) 10.dp else 40.dp

        val statusTopDp = with(densityLocal) { statusBarTopPx.toDp() }
        val usableHeight = (maxHeight - statusTopDp).coerceAtLeast(320.dp)
        val lowerDeckTarget = if (landscape) {
            shutterDiameter + railHeight + 16.dp
        } else {
            maxOf(shutterDiameter + railHeight + 84.dp, usableHeight * 0.36f)
        }
        val maxFinderHeight = (usableHeight - topOffset - shoulderHeight - shoulderToFinder - lowerDeckTarget - bottomCleanMargin)
            .coerceAtLeast(84.dp)
        val finderWidth = if (landscape) minOf(contentWidth, maxFinderHeight * 1.48f) else contentWidth
        val finderHeight = if (landscape) maxFinderHeight else minOf(maxFinderHeight, finderWidth * 0.94f)

        val remainingLower = (usableHeight - topOffset - shoulderHeight - shoulderToFinder - finderHeight - bottomCleanMargin)
            .coerceAtLeast(shutterDiameter + railHeight + 28.dp)
        val finderToShutterGap = if (landscape) 6.dp
        else ((remainingLower - shutterDiameter - railHeight - 32.dp) * 0.56f).coerceIn(26.dp, 52.dp)
        val shutterToRailGap = if (landscape) 6.dp
        else (remainingLower - finderToShutterGap - shutterDiameter - railHeight).coerceIn(26.dp, 38.dp)
        val extraShutterPadHalf = (shutterCanvasSize - shutterDiameter) * 0.5f

        // Full-bleed PBR bead-blasted anodized brass chassis + analytical directional 3D cast shadow beneath viewfinder!
        Canvas(Modifier.fillMaxSize()) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && chassisShader != null) {
                val fwPx = finderWidth.toPx()
                val fhPx = finderHeight.toPx()
                val fMinX = (size.width - fwPx) * 0.5f
                val fMinY = statusBarTopPx + (topOffset + shoulderHeight + shoulderToFinder).toPx()
                val fRad = minOf(32.dp.toPx(), minOf(fwPx, fhPx) * .115f)
                val tiltX = (CoatedOpticsMath.tilt(roll()) * 0.45f).coerceIn(-1f, 1f)
                chassisShader.setFloatUniform("uSize", size.width, size.height)
                chassisShader.setFloatUniform("uFinderRect", fMinX, fMinY, fwPx, fhPx)
                chassisShader.setFloatUniform("uFinderRadius", fRad)
                chassisShader.setFloatUniform("uDensity", density)
                chassisShader.setFloatUniform("uTiltX", tiltX)
                drawRect(ShaderBrush(chassisShader))
            } else {
                drawRect(
                    Brush.radialGradient(
                        0.0f to Color.White.copy(alpha = .06f),
                        1.0f to Color.Transparent,
                        center = Offset(size.width * .14f, size.height * .08f),
                        radius = 360.dp.toPx()
                    )
                )
                drawContext.canvas.nativeCanvas.drawRect(
                    0f, 0f, size.width, size.height, QuickSnapChassisGrain.paint
                )
            }
        }

        Column(
            Modifier.fillMaxSize().statusBarsPadding(),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Spacer(Modifier.height(topOffset))

            // Top symmetrical shoulders strictly flush with viewfinder left & right edges.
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
                    horizontalArrangement = Arrangement.spacedBy(9.dp)
                ) {
                    Canvas(Modifier.size(8.5.dp)) {
                        val r = size.minDimension / 2f
                        drawCircle(Color.Black.copy(alpha = .92f), r)
                        drawCircle(
                            Brush.verticalGradient(listOf(Color.Black.copy(alpha = .95f), Color.White.copy(alpha = .20f))),
                            r - .35.dp.toPx(),
                            style = Stroke(.7.dp.toPx())
                        )
                        val dotR = r - 1.dp.toPx()
                        drawCircle(
                            Brush.radialGradient(
                                0.00f to Color(0xFFEC4850),
                                0.48f to EnamelRed,
                                1.00f to Color(0xFF700C12),
                                center = Offset(center.x - dotR * .28f, center.y - dotR * .34f),
                                radius = dotR * 1.44f
                            ),
                            dotR
                        )
                        drawOval(
                            Color.White.copy(alpha = .45f),
                            topLeft = Offset(center.x - dotR * .52f, center.y - dotR * .64f),
                            size = Size(1.6.dp.toPx(), 1.2.dp.toPx())
                        )
                    }
                    Text(
                        "Ag47",
                        color = EngravedSilver,
                        fontSize = 22.5.sp,
                        fontWeight = FontWeight.Normal,
                        letterSpacing = 0.4.sp
                    )
                }

                QuickSnapCounter(ledger.unreviewedQuickSnapCount, roll, onReview)
            }

            Spacer(Modifier.height(shoulderToFinder))

            // Panel 01: 5-layer sculptural 3-step coated optical viewfinder housing.
            val finderShadowModifier = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) Modifier
            else Modifier.shadow(18.dp, RoundedCornerShape(32.dp), ambientColor = Color.Black, spotColor = Color.Black)
            Box(
                Modifier
                    .size(finderWidth, finderHeight)
                    .then(finderShadowModifier)
                    .clip(RoundedCornerShape(32.dp))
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
                            .padding(bottom = 30.dp)
                            .background(Color(0xCC0E0F12), RoundedCornerShape(999.dp))
                            .padding(horizontal = 10.dp, vertical = 5.dp)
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

            Spacer(Modifier.height((finderToShutterGap - extraShutterPadHalf).coerceAtLeast(0.dp)))

            // Panel 03: Real-time 2.5D PBR CNC machined dual-state shutter assembly (API 33+ AGSL, Canvas fallback <33).
            QuickSnapShutter(
                capOn = capOn,
                diameter = shutterDiameter,
                canvasSize = shutterCanvasSize,
                roll = roll,
                onShutter = onShutter,
                onRotateTooth = onRotateTooth,
                onToggleCap = onToggleCap
            )

            Spacer(Modifier.height((shutterToRailGap - extraShutterPadHalf).coerceAtLeast(0.dp)))

            // Panel 04: Real-time 2.5D PBR milled 5-detent groove + black steel bearings + sliding brushed silver sphere.
            QuickSnapFocalRail(
                focal = focal,
                roll = roll,
                onSelect = onSelectFocal,
                modifier = Modifier.width(railWidth).height(railHeight)
            )

            // Pure empty matte-black anodized bottom safe zone.
            Spacer(Modifier.height(bottomCleanMargin))
        }
    }
}

/** Panel 02: 42dp outer sculpted chamfer housing a 27.6dp sapphire magnifying peephole mechanical frame counter. */
@Composable
private fun QuickSnapCounter(count: Int, roll: () -> Float, onReview: () -> Unit) {
    val label = tr("打开最新快拍")
    val stateText = "%02d".format(count.coerceIn(0, 99))
    val isSilent = count == 0
    val anim = ValueAnimator.areAnimatorsEnabled()
    val counterShader = remember {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) RuntimeShader(QuickSnapHardwareShaders.COUNTER_AGSL) else null
    }
    val glassShader = remember {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) RuntimeShader(QuickSnapHardwareShaders.COUNTER_GLASS_AGSL) else null
    }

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
        Box(
            Modifier
                .size(if (counterShader != null) 42.dp else 38.dp)
                .then(
                    if (counterShader != null) Modifier
                    else Modifier.shadow(5.dp, RoundedCornerShape(19.dp), ambientColor = Color.Black, spotColor = Color.Black)
                ),
            contentAlignment = Alignment.Center
        ) {
            Canvas(Modifier.fillMaxSize()) {
                val r = size.minDimension / 2f
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && counterShader != null) {
                    val tiltX = (CoatedOpticsMath.tilt(roll()) * 0.45f).coerceIn(-1f, 1f)
                    counterShader.setFloatUniform("uSize", size.width, size.height)
                    counterShader.setFloatUniform("uDensity", density)
                    counterShader.setFloatUniform("uTiltX", tiltX)
                    drawRect(ShaderBrush(counterShader))

                    val wellR = 13.8f * (r / 21.dp.toPx()) * density
                    val wellPath = Path().apply {
                        addOval(Rect(center.x - wellR, center.y - wellR, center.x + wellR, center.y + wellR))
                    }
                    clipPath(wellPath) {
                        val tickSpecs = listOf(-6.6f to 2.8f, -3.3f to 2.8f, 0f to 4.0f, 3.3f to 2.8f, 6.6f to 2.8f)
                        tickSpecs.forEach { (dxDp, lenDp) ->
                            val x = center.x + dxDp.dp.toPx()
                            val topY = center.y - wellR + .4.dp.toPx()
                            val botY = center.y + wellR - .4.dp.toPx()
                            val len = lenDp.dp.toPx()
                            drawLine(OpticWhite.copy(alpha = .62f), Offset(x, topY), Offset(x, topY + len), .9.dp.toPx(), StrokeCap.Round)
                            drawLine(OpticWhite.copy(alpha = .62f), Offset(x, botY), Offset(x, botY - len), .9.dp.toPx(), StrokeCap.Round)
                        }
                    }
                } else {
                    drawCircle(Color.Black.copy(alpha = .92f), r)
                    val bezelR = r - 1.3.dp.toPx()
                    drawCircle(
                        Brush.linearGradient(
                            0.00f to Color(0xFF4E5054),
                            0.44f to Color(0xFF1C1D1F),
                            0.76f to Color(0xFF0D0D0E),
                            1.00f to Color(0xFF3E4044),
                            start = Offset(center.x - bezelR, center.y - bezelR),
                            end = Offset(center.x + bezelR, center.y + bezelR)
                        ),
                        bezelR
                    )
                    drawCircle(
                        Brush.linearGradient(
                            listOf(Color.White.copy(alpha = .34f), Color.Transparent, Color.White.copy(alpha = .22f)),
                            start = Offset(center.x - bezelR, center.y - bezelR),
                            end = Offset(center.x + bezelR, center.y + bezelR)
                        ),
                        bezelR - .55.dp.toPx(),
                        style = Stroke(.95.dp.toPx())
                    )
                    val innerRimR = r - 4.8.dp.toPx()
                    drawCircle(Color(0xFF050607), innerRimR)
                    drawCircle(
                        Brush.linearGradient(
                            listOf(Color.Black.copy(alpha = .95f), Color.Transparent, Color.White.copy(alpha = .36f)),
                            start = Offset(center.x - innerRimR, center.y - innerRimR),
                            end = Offset(center.x + innerRimR, center.y + innerRimR)
                        ),
                        innerRimR - .45.dp.toPx(),
                        style = Stroke(1.05.dp.toPx())
                    )
                    val wellR = r - 5.7.dp.toPx()
                    val wellPath = Path().apply {
                        addOval(Rect(center.x - wellR, center.y - wellR, center.x + wellR, center.y + wellR))
                    }
                    drawPath(wellPath, Color(0xFF09090A))
                    clipPath(wellPath) {
                        val tickSpecs = listOf(-6.4f to 2.6f, -3.2f to 2.6f, 0f to 3.8f, 3.2f to 2.6f, 6.4f to 2.6f)
                        tickSpecs.forEach { (dxDp, lenDp) ->
                            val x = center.x + dxDp.dp.toPx()
                            val topY = center.y - wellR + .4.dp.toPx()
                            val botY = center.y + wellR - .4.dp.toPx()
                            val len = lenDp.dp.toPx()
                            drawLine(OpticWhite.copy(alpha = .56f), Offset(x, topY), Offset(x, topY + len), .85.dp.toPx(), StrokeCap.Round)
                            drawLine(OpticWhite.copy(alpha = .56f), Offset(x, botY), Offset(x, botY - len), .85.dp.toPx(), StrokeCap.Round)
                        }
                    }
                }
            }

            // Engraved drum numerals.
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
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Medium,
                    fontFamily = FontFamily.Monospace,
                    style = TextStyle(fontFeatureSettings = "tnum")
                )
            }

            // 3D convex sapphire glass dome reflections (AGSL PBR on API 33+, Canvas fallback < 33).
            Canvas(Modifier.fillMaxSize()) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && glassShader != null) {
                    val tiltX = (CoatedOpticsMath.tilt(roll()) * 0.45f).coerceIn(-1f, 1f)
                    glassShader.setFloatUniform("uSize", size.width, size.height)
                    glassShader.setFloatUniform("uDensity", density)
                    glassShader.setFloatUniform("uTiltX", tiltX)
                    drawRect(ShaderBrush(glassShader))
                } else {
                    val wellR = size.minDimension / 2f - 5.7.dp.toPx()
                    val wellRect = Rect(center.x - wellR, center.y - wellR, center.x + wellR, center.y + wellR)
                    val wellPath = Path().apply { addOval(wellRect) }
                    clipPath(wellPath) {
                        drawRect(
                            Brush.verticalGradient(
                                0.00f to Color.Black.copy(alpha = .72f),
                                0.25f to Color.Black.copy(alpha = .20f),
                                0.36f to Color.Transparent,
                                0.64f to Color.Transparent,
                                0.75f to Color.Black.copy(alpha = .20f),
                                1.00f to Color.Black.copy(alpha = .72f),
                                startY = wellRect.top,
                                endY = wellRect.bottom
                            )
                        )
                        val glossLeft = wellRect.left + wellRect.width * .06f
                        val glossTop = wellRect.top + wellRect.height * .05f
                        val glossW = wellRect.width * .62f
                        val glossH = wellRect.height * .38f
                        drawOval(
                            Brush.linearGradient(
                                listOf(Color.White.copy(alpha = .36f), Color.White.copy(alpha = .11f), Color.Transparent),
                                start = Offset(glossLeft, glossTop),
                                end = Offset(glossLeft + glossW, glossTop + glossH)
                            ),
                            topLeft = Offset(glossLeft, glossTop),
                            size = Size(glossW, glossH)
                        )
                        val arcR = wellR * .88f
                        drawArc(
                            Brush.linearGradient(
                                listOf(Color.White.copy(alpha = .34f), Color.Transparent),
                                start = Offset(wellRect.left, wellRect.top),
                                end = Offset(wellRect.right, wellRect.center.y)
                            ),
                            startAngle = 194f,
                            sweepAngle = 90f,
                            useCenter = false,
                            topLeft = Offset(center.x - arcR, center.y - arcR),
                            size = Size(arcR * 2f, arcR * 2f),
                            style = Stroke(2.8.dp.toPx(), cap = StrokeCap.Round)
                        )
                        drawArc(
                            Color.White.copy(alpha = .24f),
                            startAngle = 20f,
                            sweepAngle = 60f,
                            useCenter = false,
                            topLeft = Offset(center.x - arcR, center.y - arcR),
                            size = Size(arcR * 2f, arcR * 2f),
                            style = Stroke(1.6.dp.toPx(), cap = StrokeCap.Round)
                        )
                    }
                }
            }
        }
    }
}

/** Panel 03: Real-time 2.5D PBR CNC machined shutter (API 33+ AGSL, Canvas fallback < 33). */
@Composable
private fun QuickSnapShutter(
    capOn: Boolean,
    diameter: Dp,
    canvasSize: Dp,
    roll: () -> Float,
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
    val shutterShader = remember {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) RuntimeShader(QuickSnapHardwareShaders.SHUTTER_AGSL) else null
    }

    Canvas(
        Modifier
            .size(canvasSize)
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
                    val touchRadius = diameter.toPx() * 0.56f
                    val c = Offset(size.width * 0.5f, size.height * 0.5f)
                    if ((down.position - c).getDistance() > touchRadius) return@awaitEachGesture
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
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && shutterShader != null) {
            val tiltX = (CoatedOpticsMath.tilt(roll()) * 0.45f).coerceIn(-1f, 1f)
            shutterShader.setFloatUniform("uSize", size.width, size.height)
            shutterShader.setFloatUniform("uDensity", density)
            shutterShader.setFloatUniform("uCapOn", if (capOn) 1f else 0f)
            shutterShader.setFloatUniform("uTwistRad", (rotation * PI / 180.0).toFloat())
            shutterShader.setFloatUniform("uTiltX", tiltX)
            drawRect(ShaderBrush(shutterShader))
            return@Canvas
        }
        val outerR = size.minDimension / 2f
        val scaleFactor = outerR / 49.dp.toPx()
        val twistRad = rotation * PI / 180.0
        val lightAngle = -2.0943951 // 11 o'clock top-left studio light

        // Heavy directional 3D contact drop shadow onto anodized chassis.
        drawCircle(
            Brush.radialGradient(
                0.00f to Color.Black.copy(alpha = .76f),
                0.65f to Color.Black.copy(alpha = .34f),
                1.00f to Color.Transparent,
                center = center + Offset(2.dp.toPx() * scaleFactor, 11.dp.toPx() * scaleFactor),
                radius = outerR * 1.42f
            ),
            radius = outerR * 1.42f,
            center = center + Offset(2.dp.toPx() * scaleFactor, 11.dp.toPx() * scaleFactor)
        )
        drawCircle(
            Color.Black.copy(alpha = .92f),
            radius = outerR * 1.03f,
            center = center + Offset(.5.dp.toPx() * scaleFactor, 2.5.dp.toPx() * scaleFactor)
        )

        // 1. 78-ridge tight machined pyramid CNC knurled outer sleeve.
        val knurlCount = 78
        val ridgeTipR = outerR
        val ridgeValleyR = outerR - 2.6.dp.toPx() * scaleFactor
        val knurlOutline = Path().apply {
            for (i in 0 until knurlCount * 2) {
                val a = (i.toDouble() / (knurlCount * 2)) * (PI * 2.0)
                val r = if (i % 2 == 0) ridgeTipR else (ridgeTipR - 1.05.dp.toPx() * scaleFactor)
                val x = center.x + cos(a).toFloat() * r
                val y = center.y + sin(a).toFloat() * r
                if (i == 0) moveTo(x, y) else lineTo(x, y)
            }
            close()
        }
        drawPath(
            knurlOutline,
            Brush.linearGradient(
                0.00f to Color(0xFFEAECEF),
                0.36f to Color(0xFFA2A6AD),
                0.72f to Color(0xFF5E6269),
                1.00f to Color(0xFF34363A),
                start = Offset(center.x - outerR * .7f, center.y - outerR * .8f),
                end = Offset(center.x + outerR * .7f, center.y + outerR * .8f)
            )
        )
        for (i in 0 until knurlCount) {
            val aCenter = (i.toDouble() / knurlCount) * (PI * 2.0)
            val aHalf = (PI / knurlCount) * 0.45
            val dir = ((cos(aCenter - lightAngle) + 1.0) * 0.5).toFloat()

            val aLit = aCenter - aHalf * 0.45
            val litVal = ((124f + 128f * dir) / 255f).coerceIn(0f, 1f)
            drawLine(
                Color(litVal, litVal, (litVal * 1.01f).coerceAtMost(1f)),
                Offset(center.x + cos(aLit).toFloat() * ridgeValleyR, center.y + sin(aLit).toFloat() * ridgeValleyR),
                Offset(center.x + cos(aLit).toFloat() * (ridgeTipR - .15.dp.toPx() * scaleFactor), center.y + sin(aLit).toFloat() * (ridgeTipR - .15.dp.toPx() * scaleFactor)),
                1.15.dp.toPx() * scaleFactor
            )

            val aDark = aCenter + aHalf
            val darkVal = ((24f + 44f * dir) / 255f).coerceIn(0f, 1f)
            drawLine(
                Color(darkVal, darkVal, (darkVal * 1.04f).coerceAtMost(1f)),
                Offset(center.x + cos(aDark).toFloat() * ridgeValleyR, center.y + sin(aDark).toFloat() * ridgeValleyR),
                Offset(center.x + cos(aDark).toFloat() * (ridgeTipR - .85.dp.toPx() * scaleFactor), center.y + sin(aDark).toFloat() * (ridgeTipR - .85.dp.toPx() * scaleFactor)),
                .95.dp.toPx() * scaleFactor
            )
        }

        // 2. Sculpted sloped lathe-brushed silver collar.
        val collarOuterR = ridgeValleyR + .3.dp.toPx() * scaleFactor
        rotate(-40f, center) {
            drawCircle(Brush.sweepGradient(*LatheSilverStops, center = center), collarOuterR)
        }
        drawCircle(
            Brush.linearGradient(
                0.00f to Color.White.copy(alpha = .28f),
                0.42f to Color.Transparent,
                1.00f to Color.Black.copy(alpha = .36f),
                start = center - Offset(collarOuterR, collarOuterR),
                end = center + Offset(collarOuterR, collarOuterR)
            ),
            collarOuterR
        )
        drawCircle(
            Brush.radialGradient(
                0.62f to Color.Black.copy(alpha = .46f),
                0.78f to Color.Black.copy(alpha = .10f),
                0.91f to Color.White.copy(alpha = .18f),
                1.00f to Color.Black.copy(alpha = .28f),
                center = center,
                radius = collarOuterR
            ),
            collarOuterR
        )
        for (step in 0 until 11) {
            val gr = collarOuterR * (0.68f + step * 0.029f)
            drawCircle(Color.Black.copy(alpha = if (step % 2 == 0) .065f else .03f), gr, style = Stroke(.35.dp.toPx()))
        }
        drawCircle(
            Brush.linearGradient(
                listOf(Color.White.copy(alpha = .75f), Color.Transparent, Color.Black.copy(alpha = .42f)),
                start = center - Offset(collarOuterR, collarOuterR),
                end = center + Offset(collarOuterR, collarOuterR)
            ),
            collarOuterR - .5.dp.toPx(),
            style = Stroke(1.dp.toPx() * scaleFactor)
        )

        if (capOn) {
            // STATE A: Installed Sculptural Concave Dark-Crimson Anodized Cap (~58% of shutter diameter).
            val capOuterR = outerR * 0.58f
            val socketR = capOuterR + 3.2.dp.toPx() * scaleFactor
            drawCircle(
                Brush.radialGradient(
                    0.78f to Color(0xFF0E0506),
                    0.92f to Color(0xFF2C0E10),
                    1.00f to Color(0xFF121316),
                    center = center,
                    radius = socketR
                ),
                socketR
            )
            drawCircle(
                Brush.linearGradient(
                    listOf(Color.Black.copy(alpha = .75f), Color.Transparent, Color.White.copy(alpha = .48f)),
                    start = center - Offset(socketR, socketR),
                    end = center + Offset(socketR, socketR)
                ),
                socketR - .4.dp.toPx(),
                style = Stroke(1.dp.toPx() * scaleFactor)
            )

            // 120-tooth micro-knurled anodized crimson outer skirt.
            val capTeeth = 120
            for (i in 0 until capTeeth) {
                val a = i * (2.0 * PI / capTeeth) + twistRad
                val dir = ((cos(a - lightAngle) + 1.0) * 0.5).toFloat()
                val b = if (i % 2 == 0) (0.42f + 0.48f * dir) else (0.12f + 0.18f * dir)
                val cosA = cos(a).toFloat()
                val sinA = sin(a).toFloat()
                drawLine(
                    Color(
                        ((74f + 138f * b) / 255f).coerceIn(0f, 1f),
                        ((8f + 24f * b) / 255f).coerceIn(0f, 1f),
                        ((12f + 28f * b) / 255f).coerceIn(0f, 1f)
                    ),
                    Offset(center.x + cosA * (capOuterR - 1.5.dp.toPx() * scaleFactor), center.y + sinA * (capOuterR - 1.5.dp.toPx() * scaleFactor)),
                    Offset(center.x + cosA * (capOuterR + .6.dp.toPx() * scaleFactor), center.y + sinA * (capOuterR + .6.dp.toPx() * scaleFactor)),
                    .48.dp.toPx() * scaleFactor
                )
            }

            // 3D raised anodized outer rim bezel of the crimson cap.
            drawCircle(
                Brush.linearGradient(
                    0.00f to Color(0xFFE8444A),
                    0.45f to Color(0xFFAE1A20),
                    1.00f to Color(0xFF4C080C),
                    start = center - Offset(capOuterR, capOuterR),
                    end = center + Offset(capOuterR, capOuterR)
                ),
                capOuterR
            )

            // DEEP CONCAVE INVERTED BOWL DISH: upper-left wall dark (#400609), lower-right 4:45 floor velvety crimson (#E84442).
            val dishR = capOuterR - 2.2.dp.toPx() * scaleFactor
            val phaseSin = sin(twistRad * 0.5).toFloat()
            val dishPath = Path().apply {
                addOval(Rect(center.x - dishR, center.y - dishR, center.x + dishR, center.y + dishR))
            }
            drawPath(
                dishPath,
                Brush.radialGradient(
                    0.00f to Color(0xFFE84442),
                    0.36f to Color(0xFFC02226),
                    0.72f to Color(0xFF7A0E12),
                    1.00f to Color(0xFF400609),
                    center = Offset(
                        center.x + dishR * .44f - phaseSin * 4.dp.toPx() * scaleFactor,
                        center.y + dishR * .46f
                    ),
                    radius = dishR * 1.62f
                )
            )
            clipPath(dishPath) {
                drawPath(
                    dishPath,
                    Brush.linearGradient(
                        0.00f to Color.Black.copy(alpha = .62f),
                        0.34f to Color.Black.copy(alpha = .24f),
                        0.62f to Color.Transparent,
                        1.00f to Color(0xFFFF857A).copy(alpha = .18f),
                        start = center - Offset(dishR, dishR),
                        end = center + Offset(dishR, dishR)
                    )
                )
                rotate(rotation - 32f, center) {
                    drawCircle(
                        Brush.sweepGradient(
                            0.00f to Color.White.copy(alpha = .05f),
                            0.25f to Color.Black.copy(alpha = .12f),
                            0.50f to Color.White.copy(alpha = .08f),
                            0.75f to Color.Black.copy(alpha = .09f),
                            1.00f to Color.White.copy(alpha = .05f),
                            center = center
                        ),
                        dishR
                    )
                }
                for (ringIdx in 1..14) {
                    val rr = dishR * (ringIdx / 14.5f)
                    drawCircle(
                        if (ringIdx % 2 == 0) Color.White.copy(alpha = .035f) else Color.Black.copy(alpha = .055f),
                        rr,
                        style = Stroke(.4.dp.toPx())
                    )
                }
                drawCircle(
                    Brush.linearGradient(
                        0.00f to Color.Black.copy(alpha = .68f),
                        0.50f to Color.Transparent,
                        1.00f to Color(0xFFFFA69E).copy(alpha = .28f),
                        start = center - Offset(dishR, dishR),
                        end = center + Offset(dishR, dishR)
                    ),
                    dishR - .8.dp.toPx(),
                    style = Stroke(3.dp.toPx() * scaleFactor)
                )
            }
            // Razor-thin anodized outer lip gleam.
            drawCircle(
                Brush.linearGradient(
                    listOf(Color(0xBFFA9498), Color.Transparent, Color(0xB23A0508)),
                    start = center - Offset(capOuterR, capOuterR),
                    end = center + Offset(capOuterR, capOuterR)
                ),
                capOuterR - .4.dp.toPx(),
                style = Stroke(.75.dp.toPx())
            )
        } else {
            // STATE B: Wide 63.5% Bare Domed Satin-Silver Plunger + 4-Layer Concentric M3 Cable-Release Bore.
            val plungerR = outerR * 0.635f
            val gapR = plungerR + 2.1.dp.toPx() * scaleFactor
            drawCircle(Color(0xFF0E0F11), gapR)
            drawCircle(
                Brush.linearGradient(
                    listOf(Color.Black.copy(alpha = .88f), Color.White.copy(alpha = .42f)),
                    start = center - Offset(gapR, gapR),
                    end = center + Offset(gapR, gapR)
                ),
                gapR - .4.dp.toPx(),
                style = Stroke(.9.dp.toPx() * scaleFactor)
            )

            // Layer 1: Gently domed satin-silver plunger with off-center (0.36, 0.30) radial highlight.
            drawCircle(
                Brush.radialGradient(
                    0.00f to Color(0xFFF4F5F7),
                    0.44f to Color(0xFFCED1D6),
                    0.76f to Color(0xFFA8ACB2),
                    1.00f to Color(0xFF6C7076),
                    center = Offset(center.x - plungerR * .28f, center.y - plungerR * .40f),
                    radius = plungerR * 1.38f
                ),
                plungerR
            )
            for (ringIdx in 4..13) {
                val rr = plungerR * (ringIdx / 14f)
                drawCircle(Color.Black.copy(alpha = if (ringIdx % 2 == 0) .045f else .02f), rr, style = Stroke(.35.dp.toPx()))
            }
            drawCircle(
                Brush.linearGradient(
                    listOf(Color.White.copy(alpha = .80f), Color.Transparent, Color.Black.copy(alpha = .42f)),
                    start = center - Offset(plungerR, plungerR),
                    end = center + Offset(plungerR, plungerR)
                ),
                plungerR - .5.dp.toPx(),
                style = Stroke(.9.dp.toPx() * scaleFactor)
            )

            // Layer 2: Wide 45° tapered chamfer funnel (~24dp at 98dp shutter).
            val funnelR = 12.2.dp.toPx() * scaleFactor
            drawCircle(
                Brush.linearGradient(
                    0.00f to Color(0xFF1C1E22),
                    0.48f to Color(0xFF707378),
                    1.00f to Color(0xFFE8EBF0),
                    start = center - Offset(funnelR, funnelR),
                    end = center + Offset(funnelR, funnelR)
                ),
                funnelR
            )

            // Layer 3: Deep black M3 bore cavity (~15.6dp).
            val boreR = 7.8.dp.toPx() * scaleFactor
            val borePath = Path().apply {
                addOval(Rect(center.x - boreR, center.y - boreR, center.x + boreR, center.y + boreR))
            }
            drawPath(borePath, Color(0xFF070708))

            // Layer 4: Clipped inside bore — 5 staggered concentric helical M3 machined steel thread ridges + striker floor pin.
            clipPath(borePath) {
                val threadColor = Color(0xFFB2B6BC)
                for (tIdx in 0 until 5) {
                    val tr = boreR * (0.92f - tIdx * 0.145f)
                    val cx = center.x + (tIdx - 1.5f) * 0.36.dp.toPx() * scaleFactor
                    val cy = center.y + (0.25f + tIdx * 0.36f).dp.toPx() * scaleFactor
                    drawArc(
                        threadColor.copy(alpha = 0.88f - tIdx * 0.14f),
                        startAngle = 8f + rotation * 0.6f + tIdx * 10f,
                        sweepAngle = 164f,
                        useCenter = false,
                        topLeft = Offset(cx - tr, cy - tr),
                        size = Size(tr * 2f, tr * 2f),
                        style = Stroke(.78.dp.toPx() * scaleFactor, cap = StrokeCap.Round)
                    )
                }
                val pinR = 1.6.dp.toPx() * scaleFactor
                drawCircle(
                    Brush.radialGradient(
                        listOf(Color(0xFF847A6A), Color(0xFF423E38), Color(0xFF141416)),
                        center = center - Offset(.3.dp.toPx(), .3.dp.toPx()),
                        radius = pinR * 1.15f
                    ),
                    pinR
                )
            }
        }
    }
}

/** Panel 04: Real-time 2.5D PBR milled 5-detent groove + chrome bearings + sliding brushed stainless sphere (API 33+ AGSL, Canvas fallback < 33). */
@Composable
private fun QuickSnapFocalRail(
    focal: QuickSnapFocalState,
    roll: () -> Float,
    onSelect: (QuickSnapFocalState) -> Unit,
    modifier: Modifier = Modifier
) {
    val current by rememberUpdatedState(focal)
    val choose by rememberUpdatedState(onSelect)
    val springAllowed = ValueAnimator.areAnimatorsEnabled()
    val beadFraction by animateFloatAsState(
        (focal.slotIndex + .5f) / 5f,
        animationSpec = if (springAllowed) spring(dampingRatio = .68f, stiffness = 520f) else tween(0),
        label = "silver-bead"
    )
    val railShader = remember {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) RuntimeShader(QuickSnapHardwareShaders.FOCAL_RAIL_AGSL) else null
    }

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
        val labelRowHeight = 21.dp
        val grooveTopY = 30.dp // 9dp gap below 21dp engraved label row.
        val grooveHeight = 16.dp
        val beadDiameter = 19.5.dp

        Canvas(Modifier.fillMaxSize()) {
            val w = size.width
            val step = w / 5f
            val gTop = grooveTopY.toPx()
            val gH = grooveHeight.toPx()
            val gCenterY = gTop + gH / 2f

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && railShader != null) {
                val tiltX = (CoatedOpticsMath.tilt(roll()) * 0.45f).coerceIn(-1f, 1f)
                railShader.setFloatUniform("uSize", size.width, size.height)
                railShader.setFloatUniform("uDensity", density)
                railShader.setFloatUniform("uGrooveCenterY", gCenterY)
                railShader.setFloatUniform("uGrooveHeight", gH)
                railShader.setFloatUniform("uActiveX", w * beadFraction)
                railShader.setFloatUniform("uTiltX", tiltX)
                drawRect(ShaderBrush(railShader))
                // Engraved `|` separator + `·` middle dots
                drawLine(
                    MutedScale.copy(alpha = .62f),
                    Offset(step, 2.5.dp.toPx()),
                    Offset(step, labelRowHeight.toPx() - 2.5.dp.toPx()),
                    1.15.dp.toPx(),
                    StrokeCap.Round
                )
                val midLabelY = labelRowHeight.toPx() * .5f
                for (idx in 2..4) {
                    drawCircle(MutedScale.copy(alpha = .62f), 1.dp.toPx(), Offset(idx * step, midLabelY))
                }
                return@Canvas
            }
            val padX = 3.dp.toPx()
            val gRect = Rect(padX, gTop, (w - padX).coerceAtLeast(padX + 24f), gTop + gH)
            val corner = gH / 2f
            val groovePath = Path().apply { addRoundRect(RoundRect(gRect, CornerRadius(corner))) }

            // Outer milled chamfer lip: dark top edge -> luminous 28% satin-silver bottom rim catchlight.
            val lipRect = Rect(gRect.left - .5.dp.toPx(), gRect.top - .5.dp.toPx(), gRect.right + .5.dp.toPx(), gRect.bottom + .5.dp.toPx())
            val lipPath = Path().apply { addRoundRect(RoundRect(lipRect, CornerRadius(corner + .5.dp.toPx()))) }
            drawPath(
                lipPath,
                Brush.verticalGradient(
                    0.00f to Color.Black.copy(alpha = .92f),
                    0.45f to Color.Transparent,
                    1.00f to Color.White.copy(alpha = .28f),
                    startY = lipRect.top,
                    endY = lipRect.bottom
                ),
                style = Stroke(1.15.dp.toPx())
            )

            // Deep milled CNC pocket (#060607) + downward top-wall cast shadow + subtle lower cavity bounce.
            drawPath(groovePath, Color(0xFF060607))
            clipPath(groovePath) {
                drawRect(
                    Brush.verticalGradient(
                        0.00f to Color.Black.copy(alpha = .96f),
                        0.34f to Color.Black.copy(alpha = .68f),
                        0.78f to Color(0xFF161719).copy(alpha = .55f),
                        1.00f to Color(0xFF34363A).copy(alpha = .50f),
                        startY = gRect.top,
                        endY = gRect.bottom
                    )
                )
                // 5 glossy 3D black-chrome steel bearing balls seated in recessed detent sockets (zero red dots!).
                val ballR = 5.dp.toPx()
                for (i in 0..4) {
                    val cx = (i + .5f) * step
                    val socketR = ballR + 1.3.dp.toPx()
                    drawCircle(Color.Black.copy(alpha = .94f), socketR, Offset(cx, gCenterY + .5.dp.toPx()))
                    drawCircle(
                        Brush.radialGradient(
                            0.00f to Color(0xFF84888E),
                            0.36f to Color(0xFF2A2C30),
                            0.78f to Color(0xFF08090A),
                            1.00f to Color(0xFF303236),
                            center = Offset(cx - ballR * .34f, gCenterY - ballR * .34f),
                            radius = ballR * 1.25f
                        ),
                        ballR,
                        Offset(cx, gCenterY)
                    )
                    drawOval(
                        Color.White.copy(alpha = .78f),
                        topLeft = Offset(cx - ballR * .50f, gCenterY - ballR * .52f),
                        size = Size(2.5.dp.toPx(), 2.dp.toPx())
                    )
                }
            }

            // Engraved `|` separator between selfie & 24 + subtle `·` middle dots between 24 · 28 · 35 · 50.
            drawLine(
                MutedScale.copy(alpha = .62f),
                Offset(step, 2.5.dp.toPx()),
                Offset(step, labelRowHeight.toPx() - 2.5.dp.toPx()),
                1.15.dp.toPx(),
                StrokeCap.Round
            )
            val midLabelY = labelRowHeight.toPx() * .5f
            for (idx in 2..4) {
                drawCircle(MutedScale.copy(alpha = .62f), 1.dp.toPx(), Offset(idx * step, midLabelY))
            }

            // Lathe-turned 19dp brushed stainless-steel sphere straddling proud above & below the dark-milled groove.
            val beadCenter = Offset(w * beadFraction, gCenterY)
            val beadR = beadDiameter.toPx() / 2f
            drawCircle(
                Brush.radialGradient(
                    0.00f to Color.Black.copy(alpha = .88f),
                    0.62f to Color.Black.copy(alpha = .38f),
                    1.00f to Color.Transparent,
                    center = beadCenter + Offset(1.dp.toPx(), 3.dp.toPx()),
                    radius = beadR * 1.50f
                ),
                radius = beadR * 1.50f,
                center = beadCenter + Offset(1.dp.toPx(), 3.dp.toPx())
            )
            rotate(-38f, beadCenter) {
                drawCircle(Brush.sweepGradient(*LatheSilverStops, center = beadCenter), beadR, beadCenter)
            }
            drawCircle(
                Brush.radialGradient(
                    0.00f to Color.White.copy(alpha = .55f),
                    0.36f to Color.White.copy(alpha = .12f),
                    0.58f to Color.Transparent,
                    1.00f to Color.Black.copy(alpha = .58f),
                    center = beadCenter - Offset(beadR * .32f, beadR * .32f),
                    radius = beadR * 1.18f
                ),
                beadR,
                beadCenter
            )
            for (idx in 1..4) {
                val rr = beadR * (idx / 4.6f)
                drawCircle(Color.Black.copy(alpha = .06f), rr, beadCenter, style = Stroke(.35.dp.toPx()))
            }
            drawCircle(
                Brush.linearGradient(
                    listOf(Color.White.copy(alpha = .75f), Color.Transparent, Color.Black.copy(alpha = .55f)),
                    start = beadCenter - Offset(beadR, beadR),
                    end = beadCenter + Offset(beadR, beadR)
                ),
                beadR - .4.dp.toPx(),
                beadCenter,
                style = Stroke(.7.dp.toPx())
            )
        }

        // Engraved labels & accessible hit targets for all 5 slots.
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
                        // Hand-drawn 1.35dp round-cap geometric selfie bust outline.
                        Canvas(Modifier.padding(top = 3.dp).size(17.dp, 14.dp)) {
                            val stroke = Stroke(1.35.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
                            val headR = size.height * .215f
                            drawCircle(labelColor, headR, Offset(size.width * .5f, headR + .8.dp.toPx()), style = stroke)
                            val shoulders = Path().apply {
                                val yBot = size.height - .9.dp.toPx()
                                val xL = size.width * .12f
                                val xR = size.width * .88f
                                moveTo(xL, yBot)
                                quadraticTo(xL + .5.dp.toPx(), size.height * .58f, size.width * .5f, size.height * .56f)
                                quadraticTo(xR - .5.dp.toPx(), size.height * .58f, xR, yBot)
                                close()
                            }
                            drawPath(shoulders, labelColor, style = stroke)
                        }
                    } else {
                        Text(
                            text = QuickSnapFocalState.rearStops[index - 1].toString(),
                            fontSize = 17.sp,
                            fontWeight = if (isActive) FontWeight.Normal else FontWeight.Light,
                            fontFamily = FontFamily.SansSerif,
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
