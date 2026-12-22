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
import androidx.compose.foundation.Image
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
import androidx.compose.foundation.layout.requiredSize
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
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import com.plata.darkroom.R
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
import androidx.compose.ui.unit.IntOffset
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

    /** A missing unread QuickSnap must never be acknowledged by displaying a newer standard shot. */
    fun reviewIndex(orderedCaptureTimes: List<Long>): Int? {
        if (orderedCaptureTimes.isEmpty()) return null
        if (latestQuickSnapAtMs <= 0L) return 0 // Older installations did not persist a timestamp.
        val index = orderedCaptureTimes.indexOf(latestQuickSnapAtMs)
        return when {
            index >= 0 -> index
            unreviewedQuickSnapCount > 0 -> null
            else -> 0
        }
    }
}

internal data class QuickSnapFocalState(val front: Boolean = false, val lastRearFocal: Int = 35) {
    fun slotIndex(wideMainMm: Int = DEFAULT_WIDE_MAIN_MM): Int {
        if (front) return 0
        val stops = rearStopsFor(wideMainMm)
        val idx = stops.indexOf(lastRearFocal)
        if (idx >= 0) return idx + 1
        if (lastRearFocal in 20..30) return 1
        return 2
    }

    val slotIndex: Int get() = slotIndex(wideMainMm = DEFAULT_WIDE_MAIN_MM)

    fun selectSlot(index: Int, wideMainMm: Int = DEFAULT_WIDE_MAIN_MM): QuickSnapFocalState = if (index == 0) copy(front = true)
    else rearStopsFor(wideMainMm).getOrNull(index - 1)?.let { QuickSnapFocalState(false, it) } ?: this

    fun flip(): QuickSnapFocalState = copy(front = !front)

    companion object {
        const val DEFAULT_WIDE_MAIN_MM = 24

        fun rearStopsFor(wideMainMm: Int = DEFAULT_WIDE_MAIN_MM): List<Int> {
            val wide = if (wideMainMm in 20..30) wideMainMm else DEFAULT_WIDE_MAIN_MM
            return listOf(wide, 35, 50, 75)
        }

        fun detectWideMainMm(rearStops: List<com.plata.darkroom.model.AdaptiveFocalStop>): Int {
            val wideOpticals = rearStops.filter { it.isNativeOptical && it.mm in 20..30 }
            wideOpticals.firstOrNull { it.lensTag.equals("1×", ignoreCase = true) || it.lensTag.equals("1x", ignoreCase = true) }
                ?.let { return it.mm }
            wideOpticals.minByOrNull { kotlin.math.abs(it.mm - 24) }
                ?.let { return it.mm }
            return DEFAULT_WIDE_MAIN_MM
        }

        fun slotAt(fraction: Float, slotCount: Int = 5): Int =
            if (fraction.isFinite()) (fraction * slotCount).toInt().coerceIn(0, slotCount - 1) else 0

        /**
         * Resolves the best rear lens/zoom stop for QuickSnap's universal 5-slot rail (`👤 | <wideMain> · 35 · 50 · 75`):
         * - Wide main stop (`wideMainMm` or legacy `20..30mm`): routes directly to the device's native 1× physical main lens.
         * - `35` / `50`: snaps to a physical optical lens within ±3mm (e.g. 52mm 2× → 50) when unique closest owner, else classic zoom.
         * - `75`: snaps to the closest physical optical telephoto in `56..85mm` (e.g. Fold 8 72mm 3×, S22U 70mm 3×),
         *   else exact 75mm crop zoom (never falls back to 50mm or 120mm).
         */
        fun resolveRearStop(
            targetMm: Int,
            rearStops: List<com.plata.darkroom.model.AdaptiveFocalStop>,
            wideMainMm: Int = detectWideMainMm(rearStops)
        ): com.plata.darkroom.model.AdaptiveFocalStop? {
            if (rearStops.isEmpty()) return null
            val wide = if (wideMainMm in 20..30) wideMainMm else DEFAULT_WIDE_MAIN_MM
            val available = rearStopsFor(wide)
            val effectiveTarget = if (targetMm in 20..30) wide else targetMm
            val opticals = rearStops.filter { it.isNativeOptical }
            val wideOptical = opticals.firstOrNull {
                it.mm == wide && (it.lensTag.equals("1×", ignoreCase = true) || it.lensTag.equals("1x", ignoreCase = true))
            } ?: opticals.firstOrNull { it.mm == wide }

            if (effectiveTarget == wide && wideOptical != null) {
                return wideOptical
            }

            if (effectiveTarget == 75) {
                val teleOptical = opticals
                    .filter { it.mm in 56..85 }
                    .minByOrNull { kotlin.math.abs(it.mm - 75) }
                if (teleOptical != null) return teleOptical
                val exactClassic = rearStops
                    .filter { kotlin.math.abs(it.mm - 75) <= 5 }
                    .minByOrNull { kotlin.math.abs(it.mm - 75) }
                if (exactClassic != null) return exactClassic
                val baseZoom = wideOptical?.zoomRatio ?: 1f
                val cropZoom = baseZoom * (75f / wide.coerceAtLeast(20).toFloat())
                return com.plata.darkroom.model.AdaptiveFocalStop(
                    id = "classic_75",
                    mm = 75,
                    zoomRatio = cropZoom,
                    lensTag = "75mm",
                    isNativeOptical = false
                )
            } else {
                val snapped = opticals
                    .filter { kotlin.math.abs(it.mm - effectiveTarget) <= 3 }
                    .filter { opt ->
                        val owner = available.minByOrNull { kotlin.math.abs(opt.mm - it) }
                        owner == effectiveTarget
                    }
                    .minByOrNull { kotlin.math.abs(it.mm - effectiveTarget) }
                if (snapped != null) return snapped
            }

            rearStops
                .filter { kotlin.math.abs(it.mm - effectiveTarget) <= 3 }
                .minWithOrNull(
                    compareBy<com.plata.darkroom.model.AdaptiveFocalStop> { kotlin.math.abs(it.mm - effectiveTarget) }
                        .thenBy { if (it.isNativeOptical) 0 else 1 }
                )?.let { return it }

            val baseZoom = wideOptical?.zoomRatio ?: 1f
            val cropZoom = baseZoom * (effectiveTarget.toFloat() / wide.coerceAtLeast(20).toFloat())
            return com.plata.darkroom.model.AdaptiveFocalStop(
                id = "classic_$effectiveTarget",
                mm = effectiveTarget,
                zoomRatio = cropZoom,
                lensTag = "${effectiveTarget}mm",
                isNativeOptical = false
            )
        }
    }
}

internal data class QuickSnapCapDrag(val maxDistance: Float = 0f, val travel: Float = 0f) {
    companion object {
        const val REQUIRED_TRAVEL = 260f
        const val THREAD_PITCH_DP = 11f
        const val FULL_ROTATION_DEG = 1008f
    }
    val mayFire: Boolean get() = maxDistance < 10f
    val unscrewed: Boolean get() = !mayFire && travel >= REQUIRED_TRAVEL
    val progress: Float get() = (travel / REQUIRED_TRAVEL).coerceIn(0f, 1f)
    val toothCount: Int get() = if (mayFire) 0 else floor(travel.coerceAtMost(REQUIRED_TRAVEL) / THREAD_PITCH_DP).toInt()
    fun move(distance: Float, segment: Float): QuickSnapCapDrag =
        if (distance.isFinite() && segment.isFinite()) copy(
            maxDistance = maxOf(maxDistance, distance),
            travel = (travel + segment.coerceAtLeast(0f)).coerceAtMost(REQUIRED_TRAVEL)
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
private val EngravedSilver = Color(0xFFD6D8DC)
private val OpticWhite = Color(0xFFEAECEF)
private val MutedScale = Color(0xFFA2A5AA)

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
    wideMainMm: Int = QuickSnapFocalState.DEFAULT_WIDE_MAIN_MM,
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

    // Full-bleed hardware immersion: hide system status bar & extend anodized chassis into display cutout inside QuickSnap,
    // cleanly restoring previous cutout mode and status bar on exit to Pro mode.
    DisposableEffect(view) {
        val window = generateSequence(view.context) { (it as? ContextWrapper)?.baseContext }
            .filterIsInstance<Activity>()
            .firstOrNull()?.window
        val prevCutoutMode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && window != null) {
            window.attributes.layoutInDisplayCutoutMode
        } else null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && window != null) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode = android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        val controller = window?.let { WindowCompat.getInsetsController(it, view) }
        controller?.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        controller?.hide(WindowInsetsCompat.Type.statusBars())
        onDispose {
            controller?.show(WindowInsetsCompat.Type.statusBars())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && window != null && prevCutoutMode != null) {
                window.attributes = window.attributes.apply {
                    layoutInDisplayCutoutMode = prevCutoutMode
                }
            }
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
                // Calibrated overhead studio softbox wash fallback (API 26-32); API 33+ renders full 2.5D PBR chassis shader below.
                Brush.linearGradient(
                    0.00f to Color(0xFF4B4B4D),
                    0.34f to Color(0xFF2F2F30),
                    0.68f to Color(0xFF1C1C1D),
                    1.00f to Color(0xFF131313)
                )
            )
    ) {
        val landscape = maxWidth > maxHeight
        val narrow = maxWidth < 350.dp
        val sideMargin = if (narrow) 12.dp else 18.dp
        val contentWidth = (maxWidth - sideMargin * 2).coerceAtLeast(120.dp)
            .coerceAtMost(if (landscape) maxHeight * 1.18f else 460.dp)
        val shutterDiameter = when {
            landscape -> 72.dp
            narrow -> 84.dp
            else -> 94.dp
        }
        val shutterCanvasSize = shutterDiameter * 1.56f
        val railWidth = minOf(
            contentWidth,
            if (narrow) 212.dp else 228.dp
        )
        val railHeight = 68.dp
        val topOffset = if (landscape) 4.dp else 18.dp
        val shoulderHeight = 44.dp
        val shoulderToFinder = if (landscape) 4.dp else 10.dp
        val bottomCleanMargin = if (landscape) 8.dp else 22.dp

        val statusTopDp = with(densityLocal) { statusBarTopPx.toDp() }
        val usableHeight = (maxHeight - statusTopDp).coerceAtLeast(320.dp)
        val lowerDeckTarget = if (landscape) {
            maxOf(shutterDiameter + railHeight + 16.dp, shutterCanvasSize + railHeight + 4.dp)
        } else {
            shutterDiameter + railHeight + 48.dp
        }
        val maxFinderHeight = (usableHeight - topOffset - shoulderHeight - shoulderToFinder - lowerDeckTarget - bottomCleanMargin)
            .coerceAtLeast(120.dp)
        val bezelAspect = if (landscape) 1.387967f else 0.690162f
        val finderHeight = minOf(maxFinderHeight, contentWidth / bezelAspect)
        val finderWidth = finderHeight * bezelAspect
        val shoulderWidth = maxOf(finderWidth, minOf(contentWidth, 320.dp))

        val remainingLower = (usableHeight - topOffset - shoulderHeight - shoulderToFinder - finderHeight - bottomCleanMargin)
            .coerceAtLeast(shutterDiameter + railHeight + 24.dp)
        val finderToShutterGap = if (landscape) 6.dp
        else ((remainingLower - shutterDiameter - railHeight) * 0.56f).coerceIn(18.dp, 36.dp)
        val shutterToRailGap = if (landscape) 6.dp
        else (remainingLower - finderToShutterGap - shutterDiameter - railHeight).coerceIn(16.dp, 30.dp)
        val extraShutterPadHalf = (shutterCanvasSize - shutterDiameter) * 0.5f

        // Full-bleed calibrated bead-blasted anodized brass studio chassis (Cycles bezel carries its own raytraced cast shadow!)
        Canvas(Modifier.fillMaxSize()) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && chassisShader != null) {
                val tiltX = (CoatedOpticsMath.tilt(roll()) * 0.45f).coerceIn(-1f, 1f)
                chassisShader.setFloatUniform("uSize", size.width, size.height)
                chassisShader.setFloatUniform("uFinderRect", 0f, 0f, 0f, 0f)
                chassisShader.setFloatUniform("uFinderRadius", 0f)
                chassisShader.setFloatUniform("uDensity", density)
                chassisShader.setFloatUniform("uTiltX", tiltX)
                drawRect(ShaderBrush(chassisShader))
            } else {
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
                    .width(shoulderWidth)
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
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Canvas(Modifier.size(9.5.dp)) {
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
                        fontSize = 23.5.sp,
                        fontWeight = FontWeight.Normal,
                        letterSpacing = 0.35.sp
                    )
                }

                QuickSnapCounter(ledger.unreviewedQuickSnapCount, roll, onReview)
            }

            Spacer(Modifier.height(shoulderToFinder))

            // Panel 01: Blender Cycles 3D protruding 3-step optical viewfinder housing (exact 2:3 portrait / 3:2 landscape) + live coated glass optics.
            val sideWallDp = finderWidth * (if (landscape) .0568f else .0798f)
            val topWallDp = finderHeight * (if (landscape) .0778f else .0558f)
            val botWallDp = finderHeight * (if (landscape) .1027f else .0734f)
            val innerW = (finderWidth - sideWallDp * 2f).coerceAtLeast(24.dp)
            val innerH = (finderHeight - topWallDp - botWallDp).coerceAtLeast(24.dp)
            val innerR = (minOf(finderWidth, finderHeight) * .0385f).coerceAtLeast(8.dp)
            val innerOffsetY = (topWallDp - botWallDp) * 0.5f

            Box(
                Modifier
                    .size(finderWidth, finderHeight)
                    .pointerInput(Unit) { detectTapGestures(onDoubleTap = { latestFlip() }) },
                contentAlignment = Alignment.Center
            ) {
                PlataGLViewport(
                    bitmap = bitmap,
                    params = params,
                    useExternalCamera = live && hasCameraPermission,
                    modifier = Modifier
                        .size(innerW, innerH)
                        .offset(y = innerOffsetY)
                        .clip(RoundedCornerShape(innerR)),
                    onSurfaceTextureReady = onSurfaceReady,
                    onSurfaceTextureDestroyed = onSurfaceDestroyed,
                    onRendererCreated = onRendererCreated
                )
                // Blender Cycles 3D raytraced 3-step housing (requiredSize bleeds real cast shadows seamlessly onto chassis!)
                Image(
                    painter = painterResource(if (landscape) R.drawable.qs_bezel_3d_land else R.drawable.qs_bezel_3d),
                    contentDescription = null,
                    contentScale = ContentScale.FillBounds,
                    modifier = Modifier.requiredSize(
                        finderWidth * (if (landscape) 1.1211f else 1.1745f),
                        finderHeight * (if (landscape) 1.1701f else 1.1189f)
                    )
                )
                OpticalCoatedViewfinderOverlay(
                    serial = serial,
                    totalShutterCount = ledger.totalShutterCount,
                    roll = roll,
                    exposureValue = exposureValue,
                    isPreciseLevel = isPreciseLevel,
                    modifier = Modifier.fillMaxSize(),
                    useCyclesHousing = true,
                    isLandscapeHousing = landscape
                )
                if (blackout) {
                    Box(
                        Modifier
                            .size(innerW, innerH)
                            .offset(y = innerOffsetY)
                            .clip(RoundedCornerShape(innerR))
                            .background(Color(0xFF0E0F12))
                    )
                }
                if (statusBanner != null && hasCameraPermission) {
                    Text(
                        statusBanner,
                        color = OpticWhite,
                        fontSize = 11.sp,
                        fontFamily = FontFamily.Monospace,
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .padding(bottom = 40.dp)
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

            // Panel 04: Blender Cycles 3D milled 5- or 6-detent groove + black steel bearings + sliding brushed silver sphere.
            QuickSnapFocalRail(
                focal = focal,
                wideMainMm = wideMainMm,
                roll = roll,
                onSelect = onSelectFocal,
                modifier = Modifier.width(railWidth).height(railHeight)
            )

            // Pure empty matte-black anodized bottom safe zone.
            Spacer(Modifier.height(bottomCleanMargin))
        }
    }
}

/** Panel 02: Blender Cycles 3D milled chamfered peephole housing + live odometer + sapphire glass dome. */
@Composable
private fun QuickSnapCounter(count: Int, roll: () -> Float, onReview: () -> Unit) {
    val label = tr("打开最新快拍")
    val stateText = "%02d".format(count.coerceIn(0, 99))
    val isSilent = count == 0
    val anim = ValueAnimator.areAnimatorsEnabled()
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
        Box(Modifier.size(44.dp), contentAlignment = Alignment.Center) {
            // Blender Cycles 3D chamfered dark-anodized circular housing + recessed drum well (56dp bleed for real shadow!)
            Image(
                painter = painterResource(R.drawable.qs_counter_housing_3d),
                contentDescription = null,
                contentScale = ContentScale.FillBounds,
                modifier = Modifier.requiredSize(56.dp)
            )

            // Crisp 7-tooth graduated top & bottom scale-wheel teeth inside aperture
            Canvas(Modifier.size(42.dp)) {
                val wellR = 13.7.dp.toPx()
                val wellPath = Path().apply {
                    addOval(Rect(center.x - wellR, center.y - wellR, center.x + wellR, center.y + wellR))
                }
                clipPath(wellPath) {
                    val tickSpecs = listOf(
                        -7.5f to 2.3f, -5.0f to 2.5f, -2.5f to 2.5f, 0f to 4.0f, 2.5f to 2.5f, 5.0f to 2.5f, 7.5f to 2.3f
                    )
                    tickSpecs.forEach { (dxDp, lenDp) ->
                        val x = center.x + dxDp.dp.toPx()
                        val topY = center.y - wellR + .3.dp.toPx()
                        val botY = center.y + wellR - .3.dp.toPx()
                        val len = lenDp.dp.toPx()
                        drawLine(OpticWhite.copy(alpha = .68f), Offset(x, topY), Offset(x, topY + len), .78.dp.toPx(), StrokeCap.Round)
                        drawLine(OpticWhite.copy(alpha = .68f), Offset(x, botY), Offset(x, botY - len), .78.dp.toPx(), StrokeCap.Round)
                    }
                }
            }

            // Tall condensed mechanical odometer drum numerals.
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
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Normal,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = (-0.4).sp,
                    style = TextStyle(fontFeatureSettings = "tnum"),
                    modifier = Modifier.graphicsLayer(scaleX = 0.88f, scaleY = 1.04f)
                )
            }

            // 3D convex sapphire glass dome reflections (AGSL PBR on API 33+, Canvas fallback < 33).
            Canvas(Modifier.size(42.dp)) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && glassShader != null) {
                    val tiltX = (CoatedOpticsMath.tilt(roll()) * 0.45f).coerceIn(-1f, 1f)
                    glassShader.setFloatUniform("uSize", size.width, size.height)
                    glassShader.setFloatUniform("uDensity", density)
                    glassShader.setFloatUniform("uTiltX", tiltX)
                    drawRect(ShaderBrush(glassShader))
                } else {
                    val wellR = 13.4.dp.toPx()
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
                                listOf(Color.White.copy(alpha = .42f), Color.White.copy(alpha = .12f), Color.Transparent),
                                start = Offset(glossLeft, glossTop),
                                end = Offset(glossLeft + glossW, glossTop + glossH)
                            ),
                            topLeft = Offset(glossLeft, glossTop),
                            size = Size(glossW, glossH)
                        )
                    }
                }
            }
        }
    }
}

/** Panel 03: Blender Cycles 3D dual-state CNC machined shutter (raised concave crimson cap height-step vs bare helical M3 bore). */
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
    var carriedTravel by remember { mutableFloatStateOf(0f) }
    var pressed by remember { mutableStateOf(false) }
    val latestShutter by rememberUpdatedState(onShutter)
    val latestTooth by rememberUpdatedState(onRotateTooth)
    val latestToggle by rememberUpdatedState(onToggleCap)
    val shutterLabel = tr("快门")
    val capAction = tr(if (capOn) "卸下红帽" else "装上红帽")
    val screwFrac = (carriedTravel / QuickSnapCapDrag.REQUIRED_TRAVEL).coerceIn(0f, 1f)
    val targetScale = when {
        carriedTravel > 0f -> if (capOn) (1f + 0.042f * screwFrac) else (1f + 0.032f * (1f - screwFrac))
        pressed -> 0.975f
        else -> 1f
    }
    val scale by animateFloatAsState(targetScale, tween(70), label = "shutter-press")

    Box(
        Modifier
            .size(canvasSize)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
                rotationZ = rotation
            }
            .semantics {
                contentDescription = shutterLabel
                role = Role.Button
                onClick(label = shutterLabel) { latestShutter(); true }
                customActions = listOf(androidx.compose.ui.semantics.CustomAccessibilityAction(capAction) {
                    latestToggle(); true
                })
            }
            .pointerInput(capOn) {
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    val touchRadius = diameter.toPx() * 0.56f
                    val c = Offset(size.width * 0.5f, size.height * 0.5f)
                    if ((down.position - c).getDistance() > touchRadius) return@awaitEachGesture
                    pressed = true
                    var drag = QuickSnapCapDrag(travel = carriedTravel)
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
                            carriedTravel = next.travel
                            rotation = next.progress * QuickSnapCapDrag.FULL_ROTATION_DEG * (if (capOn) -1f else 1f)
                            if (next.toothCount > drag.toothCount) latestTooth()
                            if (next.unscrewed && !toggled) {
                                toggled = true; latestToggle()
                            }
                            change.consume()
                        }
                        drag = next
                    }
                    pressed = false
                    if (!cancelled && drag.mayFire) {
                        carriedTravel = 0f
                        rotation = 0f
                        latestShutter()
                    } else if (toggled || drag.unscrewed) {
                        carriedTravel = 0f
                        rotation = 0f
                    }
                }
            },
        contentAlignment = Alignment.Center
    ) {
        Image(
            painter = painterResource(if (capOn) R.drawable.qs_shutter_state_a_3d else R.drawable.qs_shutter_state_b_3d),
            contentDescription = null,
            contentScale = ContentScale.FillBounds,
            modifier = Modifier.fillMaxSize()
        )
    }
}

/** Panel 04: Blender Cycles 3D milled 5-detent groove + 5 chrome steel bearings + spring-sliding brushed stainless sphere. */
@Composable
private fun QuickSnapFocalRail(
    focal: QuickSnapFocalState,
    wideMainMm: Int = QuickSnapFocalState.DEFAULT_WIDE_MAIN_MM,
    roll: () -> Float,
    onSelect: (QuickSnapFocalState) -> Unit,
    modifier: Modifier = Modifier
) {
    val current by rememberUpdatedState(focal)
    val wideMm by rememberUpdatedState(wideMainMm)
    val choose by rememberUpdatedState(onSelect)
    val rearStops = QuickSnapFocalState.rearStopsFor(wideMainMm)
    val slotCount = 5
    val activeSlot = focal.slotIndex(wideMainMm)
    val springAllowed = ValueAnimator.areAnimatorsEnabled()
    val beadFraction by animateFloatAsState(
        (activeSlot + .5f) / slotCount.toFloat(),
        animationSpec = if (springAllowed) spring(dampingRatio = .68f, stiffness = 520f) else tween(0),
        label = "silver-bead"
    )

    BoxWithConstraints(
        modifier.pointerInput(Unit) {
            fun select(x: Float) {
                choose(current.selectSlot(QuickSnapFocalState.slotAt(x / size.width.coerceAtLeast(1), 5), wideMm))
            }
            detectDragGestures(onDragStart = { select(it.x) }) { c, _ ->
                select(c.position.x); c.consume()
            }
        }
    ) {
        val labelRowHeight = 20.dp
        val grooveCenterY = labelRowHeight + 21.5.dp
        val grooveSlotSpan = 224f
        val grooveCanvasSpan = 248f
        val grooveImgW = maxWidth * (grooveCanvasSpan / grooveSlotSpan)
        val grooveImgH = grooveImgW * (52f / grooveCanvasSpan)
        val beadImgSize = maxWidth * (64f / grooveSlotSpan)

        // Blender Cycles 3D milled capsule groove + 5 glossy black-chrome steel bearings
        // Center horizontally via Box alignment (requiredSize overflows symmetrically; zero duplicate X offset!).
        Image(
            painter = painterResource(R.drawable.qs_focal_groove_3d),
            contentDescription = null,
            contentScale = ContentScale.FillBounds,
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = grooveCenterY - grooveImgH * 0.5f)
                .requiredSize(grooveImgW, grooveImgH)
        )

        // Engraved `|` separator + `·` middle dots
        Canvas(Modifier.fillMaxSize()) {
            val step = size.width / slotCount.toFloat()
            drawLine(
                MutedScale.copy(alpha = .62f),
                Offset(step, 2.5.dp.toPx()),
                Offset(step, labelRowHeight.toPx() - 2.5.dp.toPx()),
                1.15.dp.toPx(),
                StrokeCap.Round
            )
            val midLabelY = labelRowHeight.toPx() * .5f
            for (idx in 2 until slotCount) {
                drawCircle(MutedScale.copy(alpha = .62f), 1.dp.toPx(), Offset(idx * step, midLabelY))
            }
        }

        // Engraved labels & accessible hit targets for all 5 slots (`👤 | <wideMain> · 35 · 50 · 75`).
        Row(Modifier.fillMaxSize()) {
            (0 until slotCount).forEach { index ->
                val isActive = activeSlot == index
                val labelColor = if (isActive) OpticWhite else MutedScale
                val label = if (index == 0) tr("前置自拍") else "${rearStops[index - 1]} mm"
                Box(
                    Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .semantics {
                            contentDescription = label
                            selected = isActive
                        }
                        .clickable(role = Role.RadioButton) { choose(current.selectSlot(index, wideMainMm)) },
                    contentAlignment = Alignment.TopCenter
                ) {
                    if (index == 0) {
                        Canvas(Modifier.padding(top = 3.dp).size(16.dp, 13.5.dp)) {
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
                            text = rearStops[index - 1].toString(),
                            fontSize = 16.5.sp,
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

        // Blender Cycles 3D proud brushed stainless-steel sphere + raytraced shadow gliding with spring physics!
        Image(
            painter = painterResource(R.drawable.qs_focal_bead_3d),
            contentDescription = null,
            contentScale = ContentScale.FillBounds,
            modifier = Modifier
                .align(Alignment.TopStart)
                .offset {
                    IntOffset(
                        (maxWidth * beadFraction - beadImgSize * 0.5f).roundToPx(),
                        (grooveCenterY - beadImgSize * 0.5f).roundToPx()
                    )
                }
                .requiredSize(beadImgSize)
        )
    }
}
