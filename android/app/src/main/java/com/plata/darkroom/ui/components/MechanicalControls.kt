package com.plata.darkroom.ui.components

import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import android.opengl.GLSurfaceView
import android.os.Handler
import android.os.Looper
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import kotlinx.coroutines.launch
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.gl.PlataGLRenderer
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.EaselAspectRatio
import com.plata.darkroom.model.EaselPanBounds
import com.plata.darkroom.model.FramelineFocal
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.SensitometryMath
import com.plata.darkroom.model.tr
import com.plata.darkroom.ui.theme.PlataColors
import java.util.Locale
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

@Composable
fun PlataGLViewport(
    bitmap: Bitmap?,
    params: DarkroomParams,
    useExternalCamera: Boolean,
    modifier: Modifier = Modifier,
    onSurfaceTextureReady: ((SurfaceTexture) -> Unit)? = null,
    onSurfaceTextureDestroyed: ((SurfaceTexture?) -> Unit)? = null,
    onRendererCreated: ((PlataGLRenderer) -> Unit)? = null,
    onGpuRendererDetected: ((String) -> Unit)? = null
) {
    val appContext = androidx.compose.ui.platform.LocalContext.current.applicationContext
    val mainHandler = remember { Handler(Looper.getMainLooper()) }
    val lifecycleOwner = LocalLifecycleOwner.current
    var ownedSurfaceTexture by remember { mutableStateOf<SurfaceTexture?>(null) }
    var glViewRef by remember { mutableStateOf<GLSurfaceView?>(null) }
    val renderer = remember {
        PlataGLRenderer(
            appContext = appContext,
            onSurfaceTextureReady = onSurfaceTextureReady?.let { cb ->
                { st ->
                    mainHandler.post {
                        ownedSurfaceTexture = st
                        cb(st)
                    }
                }
            },
            onGpuRendererDetected = onGpuRendererDetected?.let { cb ->
                { name -> mainHandler.post { cb(name) } }
            },
            onFrameAvailable = {
                glViewRef?.requestRender()
            }
        ).also { onRendererCreated?.invoke(it) }
    }

    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_RESUME -> glViewRef?.onResume()
                Lifecycle.Event.ON_PAUSE -> glViewRef?.onPause()
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
            onSurfaceTextureDestroyed?.invoke(ownedSurfaceTexture)
            glViewRef?.onPause()
            renderer.release()
        }
    }

    AndroidView(
        modifier = modifier,
        factory = { ctx ->
            val screenDensity = ctx.resources.displayMetrics.density.coerceAtLeast(1f)
            val viewfinderScale = (2.0f / screenDensity).coerceIn(0.55f, 1.0f)
            GLSurfaceView(ctx).apply {
                setEGLContextClientVersion(3)
                preserveEGLContextOnPause = true
                setRenderer(renderer)
                // Event-driven rendering: live camera fires requestRender() per SurfaceTexture frame,
                // avoiding redundant GPU redraws on 120Hz panels when camera outputs 30/60fps (#886).
                renderMode = GLSurfaceView.RENDERMODE_WHEN_DIRTY
                addOnLayoutChangeListener { v, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom ->
                    val w = right - left
                    val h = bottom - top
                    val oldW = oldRight - oldLeft
                    val oldH = oldBottom - oldTop
                    if (w > 0 && h > 0 && (w != oldW || h != oldH)) {
                        if (renderer.useExternalCamera && viewfinderScale < 0.96f) {
                            val targetW = (w * viewfinderScale).roundToInt().coerceAtLeast(2)
                            val targetH = (h * viewfinderScale).roundToInt().coerceAtLeast(2)
                            (v as? GLSurfaceView)?.holder?.setFixedSize(targetW, targetH)
                        } else {
                            (v as? GLSurfaceView)?.holder?.setSizeFromLayout()
                        }
                    }
                }
                glViewRef = this
            }
        },
        update = { view ->
            val wasExternal = renderer.useExternalCamera
            renderer.useExternalCamera = useExternalCamera
            renderer.updateParams(params)
            if (!useExternalCamera) {
                renderer.setBitmap(bitmap)
            }
            if (wasExternal != useExternalCamera && view.width > 0 && view.height > 0) {
                val screenDensity = view.resources.displayMetrics.density.coerceAtLeast(1f)
                val viewfinderScale = (2.0f / screenDensity).coerceIn(0.55f, 1.0f)
                if (useExternalCamera && viewfinderScale < 0.96f) {
                    view.holder.setFixedSize(
                        (view.width * viewfinderScale).roundToInt().coerceAtLeast(2),
                        (view.height * viewfinderScale).roundToInt().coerceAtLeast(2)
                    )
                } else {
                    view.holder.setSizeFromLayout()
                }
            }
            view.requestRender()
        }
    )
}

/**
 * 1:1 iOS DiamondKnurledRoller: 4-layer cylindrical steel curvature + scrolling +45°/-45°
 * crosshatch grooves with specular highlight ridges + slot edge occlusion + horizon rolloff.
 */
@Composable
fun DiamondKnurledRoller(
    scrollOffset: Float = 0f,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier) {
        // 1. Cylindrical metallic curvature (dark horizon -> bright silver crown)
        drawRect(
            brush = Brush.verticalGradient(
                0.00f to Color(0xFF1F2024),
                0.16f to Color(0xFF70727A),
                0.34f to Color(0xFFDBDDE2),
                0.56f to Color(0xFFA8AAB2),
                0.82f to Color(0xFF565860),
                1.00f to Color(0xFF1A1B1E)
            )
        )

        // 2. Fine diamond crosshatch knurling lattice scrolling smoothly with thumb drag
        val pitch = 4.2.dp.toPx()
        val rawPhase = scrollOffset % pitch
        val shift = if (rawPhase < 0f) rawPhase + pitch else rawPhase
        val grooveW = 1.dp.toPx()
        val hiW = 0.65.dp.toPx()
        val hiOff = 1.dp.toPx()

        var y = -size.width + shift
        while (y < size.height + size.width) {
            drawLine(Color.Black.copy(alpha = 0.56f), Offset(0f, y), Offset(size.width, y + size.width), grooveW)
            drawLine(Color.White.copy(alpha = 0.28f), Offset(0f, y + hiOff), Offset(size.width, y + size.width + hiOff), hiW)
            drawLine(Color.Black.copy(alpha = 0.52f), Offset(size.width, y), Offset(0f, y + size.width), grooveW)
            drawLine(Color.White.copy(alpha = 0.22f), Offset(size.width, y + hiOff), Offset(0f, y + size.width + hiOff), hiW)
            y += pitch
        }

        // 3. Left/right milled slot shadow occlusion
        drawRect(
            brush = Brush.horizontalGradient(
                0.00f to Color.Black.copy(alpha = 0.60f),
                0.24f to Color.Transparent,
                0.48f to Color.White.copy(alpha = 0.14f),
                0.78f to Color.Transparent,
                1.00f to Color.Black.copy(alpha = 0.65f)
            )
        )

        // 4. Deep top/bottom cylinder horizon rolloff
        drawRect(
            brush = Brush.verticalGradient(
                0.00f to Color.Black.copy(alpha = 0.68f),
                0.22f to Color.Transparent,
                0.76f to Color.Transparent,
                1.00f to Color.Black.copy(alpha = 0.75f)
            )
        )
    }
}

/**
 * 1:1 iOS OpticalGlassLensBead: recessed seat shadow, base colored optical glass,
 * lower-rim internal refraction caustic glow, dark peripheral meniscus, -28° crescent sheen,
 * and beveled bezel rim.
 */
@Composable
fun OpticalGlassLensBead(
    filter: OpticalColorFilter,
    diameter: Dp = 22.dp
) {
    val isOff = filter == OpticalColorFilter.OFF
    Canvas(modifier = Modifier.size(diameter + 2.dp)) {
        val cx = size.width * 0.5f
        val cy = size.height * 0.5f
        val r = diameter.toPx() * 0.5f

        // 1. Deep recessed seat shadow
        drawCircle(color = Color.Black.copy(alpha = 0.85f), radius = r + 1.dp.toPx(), center = Offset(cx, cy))

        // 2. Base optical glass body
        drawCircle(color = filter.glassTint, radius = r, center = Offset(cx, cy))

        // 3. Internal glass refraction caustic glow at lower rim
        drawCircle(
            brush = Brush.radialGradient(
                colors = listOf(Color.White.copy(alpha = if (isOff) 0.14f else 0.42f), Color.Transparent),
                center = Offset(cx + r * 0.04f, cy + r * 0.60f),
                radius = r
            ),
            radius = r,
            center = Offset(cx, cy)
        )

        // 4. Dark peripheral meniscus shadow
        drawCircle(
            brush = Brush.radialGradient(
                0.00f to Color.Transparent,
                0.48f to Color.Transparent,
                1.00f to Color.Black.copy(alpha = 0.58f),
                center = Offset(cx, cy),
                radius = r * 1.04f
            ),
            radius = r,
            center = Offset(cx, cy)
        )

        // 5. Crisp curved overhead glass reflection crescent rotated -28°
        rotate(degrees = -28f, pivot = Offset(cx - r * 0.28f, cy - r * 0.44f)) {
            val ow = r * 1.00f
            val oh = r * 0.52f
            drawOval(
                brush = Brush.verticalGradient(
                    colors = listOf(Color.White.copy(alpha = if (isOff) 0.48f else 0.74f), Color.White.copy(alpha = 0.05f)),
                    startY = cy - r * 0.44f - oh * 0.5f,
                    endY = cy - r * 0.44f + oh * 0.5f
                ),
                topLeft = Offset(cx - r * 0.28f - ow * 0.5f, cy - r * 0.44f - oh * 0.5f),
                size = Size(ow, oh)
            )
        }

        // 6. Outer glass bezel rim
        drawCircle(
            brush = Brush.linearGradient(
                colors = listOf(Color.Black.copy(alpha = 0.75f), Color.White.copy(alpha = 0.26f)),
                start = Offset(cx - r, cy - r),
                end = Offset(cx + r, cy + r)
            ),
            radius = r,
            center = Offset(cx, cy),
            style = Stroke(width = 0.85.dp.toPx())
        )
    }
}

/**
 * 1:1 iOS LatheTurnedShutterAssembly: 5-layer classical German optical rangefinder shutter
 * with deeply milled socket, anisotropic brushed silver collar, clearance groove,
 * concave lathe-turned plunger with micro-grooves, recessed concave crimson enamel dimple,
 * and physical vertical plunge press animation.
 */
@Composable
fun LatheTurnedShutterButton(
    onClick: () -> Unit,
    outerDiameter: Dp = 90.dp,
    isCountdownActive: Boolean = false,
    modifier: Modifier = Modifier
) {
    val interactionSource = remember { MutableInteractionSource() }
    val shutterDesc = tr(if (isCountdownActive) "取消自拍倒计时" else "拍摄黑白照片")
    Box(
        modifier = modifier
            .size(outerDiameter + 6.dp)
            .machinedPressFeedback(interactionSource, pressedScale = 0.955f, pressTravelDp = 1.8.dp)
            .clip(CircleShape)
            .semantics {
                contentDescription = shutterDesc
                role = Role.Button
            }
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClickLabel = shutterDesc,
                role = Role.Button,
                onClick = onClick
            ),
        contentAlignment = Alignment.Center
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val cx = size.width * 0.5f
            val cy = size.height * 0.5f
            val c = Offset(cx, cy)
            val outerR = (outerDiameter.toPx() + 6.dp.toPx()) * 0.5f
            val collarR = outerDiameter.toPx() * 0.45f
            val grooveR = outerDiameter.toPx() * 0.36f
            val capR = outerDiameter.toPx() * 0.335f

            // 1. Deeply milled circular deck socket with chamfer rim
            drawCircle(color = Color(0xFF050507), radius = outerR, center = c)
            drawCircle(
                brush = Brush.linearGradient(
                    0.00f to Color.Black.copy(alpha = 0.95f),
                    0.48f to Color.Black.copy(alpha = 0.35f),
                    1.00f to Color.White.copy(alpha = 0.28f),
                    start = Offset.Zero,
                    end = Offset(size.width, size.height)
                ),
                radius = outerR - 0.9.dp.toPx(),
                center = c,
                style = Stroke(width = 1.8.dp.toPx())
            )

            // Drop shadow under outer collar
            drawCircle(color = Color.Black.copy(alpha = 0.72f), radius = collarR, center = Offset(cx, cy + 3.dp.toPx()))

            // 2. Sculpted outer brushed silver aluminum bezel collar (Variation 2 radial gear-knurled rim)
            drawCircle(
                brush = Brush.linearGradient(
                    0.00f to Color(0xFFEBECEE),
                    0.35f to Color(0xFFAEB0B6),
                    0.70f to Color(0xFF707278),
                    1.00f to Color(0xFF9EA0A6),
                    start = Offset(cx - collarR, cy - collarR),
                    end = Offset(cx + collarR, cy + collarR)
                ),
                radius = collarR,
                center = c
            )
            drawCircle(
                brush = Brush.sweepGradient(
                    colors = listOf(
                        Color.White.copy(alpha = 0.24f),
                        Color.Black.copy(alpha = 0.22f),
                        Color.White.copy(alpha = 0.30f),
                        Color.Black.copy(alpha = 0.28f),
                        Color.White.copy(alpha = 0.24f)
                    ),
                    center = c
                ),
                radius = collarR,
                center = c
            )
            // Precision radial gear-knurling around outer collar rim (matching twin half-moon dials)
            val knurlInnerR = collarR - 5.2.dp.toPx()
            val teeth = 64
            for (i in 0 until teeth) {
                val a = (i.toFloat() / teeth) * (2f * PI.toFloat())
                val p0 = Offset(cx + cos(a) * knurlInnerR, cy + sin(a) * knurlInnerR)
                val p1 = Offset(cx + cos(a) * collarR, cy + sin(a) * collarR)
                drawLine(Color.Black.copy(alpha = 0.46f), p0, p1, strokeWidth = 1.0.dp.toPx())
            }
            // Stepped concentric chamfer groove inside knurled rim
            drawCircle(color = Color.Black.copy(alpha = 0.55f), radius = knurlInnerR, center = c, style = Stroke(width = 1.2.dp.toPx()))
            drawCircle(
                brush = Brush.linearGradient(
                    0.00f to Color.White.copy(alpha = 0.85f),
                    0.45f to Color.White.copy(alpha = 0.15f),
                    1.00f to Color.Black.copy(alpha = 0.65f),
                    start = Offset(cx - collarR, cy - collarR),
                    end = Offset(cx + collarR, cy + collarR)
                ),
                radius = collarR - 0.6.dp.toPx(),
                center = c,
                style = Stroke(width = 1.2.dp.toPx())
            )

            // 3. Dark machined clearance groove separating outer collar from inner shutter plunger
            drawCircle(color = Color(0xFF121215), radius = grooveR, center = c)
            drawCircle(
                brush = Brush.linearGradient(
                    colors = listOf(Color.Black.copy(alpha = 0.95f), Color.White.copy(alpha = 0.35f)),
                    start = Offset(cx - grooveR, cy - grooveR),
                    end = Offset(cx + grooveR, cy + grooveR)
                ),
                radius = grooveR,
                center = c,
                style = Stroke(width = 1.dp.toPx())
            )

            // 4. Lathe-turned anisotropic brushed silver concave plunger cap
            drawCircle(color = Color.Black.copy(alpha = 0.55f), radius = capR, center = Offset(cx, cy + 1.5.dp.toPx()))
            drawCircle(
                brush = Brush.sweepGradient(
                    0.00f to Color(0xFF999BA0),
                    0.14f to Color(0xFFE0E2E6),
                    0.34f to Color(0xFF75777E),
                    0.56f to Color(0xFFE6E8EC),
                    0.78f to Color(0xFF808288),
                    1.00f to Color(0xFF999BA0),
                    center = c
                ),
                radius = capR,
                center = c
            )
            // Soft concave dish shading
            drawCircle(
                brush = Brush.radialGradient(
                    0.00f to Color.White.copy(alpha = 0.24f),
                    0.52f to Color.Transparent,
                    1.00f to Color.Black.copy(alpha = 0.24f),
                    center = Offset(cx + capR * 0.12f, cy + capR * 0.16f),
                    radius = capR * 1.05f
                ),
                radius = capR,
                center = c
            )
            // Ultra-fine concentric lathe turning hairlines
            var ringR = 10.dp.toPx()
            while (ringR < capR - 1.5.dp.toPx()) {
                drawCircle(color = Color.Black.copy(alpha = 0.08f), radius = ringR, center = c, style = Stroke(width = 0.5.dp.toPx()))
                ringR += 2.2.dp.toPx()
            }
            drawCircle(
                brush = Brush.linearGradient(
                    0.00f to Color.White.copy(alpha = 0.88f),
                    0.45f to Color.White.copy(alpha = 0.20f),
                    1.00f to Color.Black.copy(alpha = 0.55f),
                    start = Offset(cx - capR, cy - capR),
                    end = Offset(cx + capR, cy + capR)
                ),
                radius = capR - 0.5.dp.toPx(),
                center = c,
                style = Stroke(width = 1.1.dp.toPx())
            )
        }

        // 5. Recessed concave crimson enamel center dimple
        CrimsonPilotDot(size = outerDiameter * 0.135f, glow = false, concave = true)
    }
}

/**
 * 1:1 iOS columnEnlargerHeadSection: cylindrical lamp house, machined silver calibration ring,
 * stainless steel carrier with recessed "35mm · B&W" nameplate, 6-fold tapered accordion bellows
 * with top highlight seams, glowing oval aperture ring, volumetric light cone, and right-side
 * chrome focus rail + dual diamond-knurled focusing wheels on machined shafts.
 */
@Composable
fun EnlargerHeadAssembly(
    isExposing: Boolean,
    zoom: Float,
    onBackToCamera: () -> Unit,
    onPickFromGallery: () -> Unit,
    onOpenRecipeShareSheet: (() -> Unit)? = null
) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(112.dp)
            .background(Color(0xFF111111))
    ) {
        // Volumetric optical projection light cone falling softly onto the 4-blade easel
        Canvas(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .offset(y = 84.dp)
                .width(270.dp)
                .height(34.dp)
        ) {
            val cone = Path().apply {
                moveTo(size.width * 0.31f, 0f)
                lineTo(size.width * 0.69f, 0f)
                lineTo(size.width, size.height)
                lineTo(0f, size.height)
                close()
            }
            val flare = if (isExposing) 0.72f else 0.24f
            drawPath(
                path = cone,
                brush = Brush.verticalGradient(
                    0.00f to Color.White.copy(alpha = flare),
                    0.55f to Color.White.copy(alpha = flare * 0.32f),
                    1.00f to Color.Transparent
                )
            )
        }

        // Sculpted Column Enlarger Head + Carrier + 6-Fold Bellows + Glowing Halo Ring + Right Focus Rod
        Box(
            modifier = Modifier.align(Alignment.TopCenter),
            contentAlignment = Alignment.TopCenter
        ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                // Upper cylindrical matte-black lamp housing
                Box(
                    modifier = Modifier
                        .width(118.dp)
                        .height(20.dp)
                        .clip(RoundedCornerShape(bottomStart = 4.dp, bottomEnd = 4.dp))
                        .background(
                            Brush.horizontalGradient(
                                0.00f to Color(0xFF17171B),
                                0.30f to Color(0xFF3D3E45),
                                0.65f to Color(0xFF24252A),
                                1.00f to Color(0xFF0F1013)
                            )
                        )
                )

                // Thin machined silver calibration scale ring
                Box(
                    modifier = Modifier
                        .width(112.dp)
                        .height(4.5.dp)
                        .background(
                            Brush.horizontalGradient(
                                listOf(Color(0xFF42444A), Color(0xFFE0E2E6), Color(0xFF94969E), Color(0xFF383A40))
                            )
                        )
                )

                // Thick brushed stainless-steel negative carrier collar block with recessed engraved nameplate
                Box(
                    modifier = Modifier
                        .width(122.dp)
                        .height(15.dp)
                        .shadow(3.dp, RoundedCornerShape(3.dp))
                        .clip(RoundedCornerShape(3.dp))
                        .background(
                            Brush.horizontalGradient(
                                0.00f to Color(0xFF6B6D74),
                                0.25f to Color(0xFFE6E8EC),
                                0.58f to Color(0xFFB8BAC0),
                                1.00f to Color(0xFF52545A)
                            )
                        )
                        .border(0.7.dp, Color.White.copy(alpha = 0.35f), RoundedCornerShape(3.dp)),
                    contentAlignment = Alignment.CenterEnd
                ) {
                    Box(
                        modifier = Modifier
                            .padding(end = 7.dp)
                            .clip(RoundedCornerShape(1.5.dp))
                            .background(Color.Black.copy(alpha = 0.08f))
                            .border(0.5.dp, Color.Black.copy(alpha = 0.28f), RoundedCornerShape(1.5.dp))
                            .padding(horizontal = 4.dp, vertical = 1.dp)
                    ) {
                        Text(
                            text = "Ag47 · 35mm",
                            color = Color.Black.copy(alpha = 0.68f),
                            fontSize = 6.8.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.SansSerif,
                            letterSpacing = (-0.25).sp
                        )
                    }
                }

                // 6-fold sculpted matte-black tapered accordion bellows with top specular ridges
                repeat(6) { idx ->
                    val w = (106 - idx * 3).dp
                    Box(
                        modifier = Modifier
                            .padding(top = 0.8.dp)
                            .width(w)
                            .height(5.dp)
                            .clip(RoundedCornerShape(1.2.dp))
                            .background(
                                Brush.horizontalGradient(
                                    listOf(Color(0xFF0F1013), Color(0xFF33353C), Color(0xFF141519), Color(0xFF0A0B0D))
                                )
                            ),
                        contentAlignment = Alignment.TopCenter
                    ) {
                        Box(
                            modifier = Modifier
                                .padding(top = 0.6.dp)
                                .width(w - 4.dp)
                                .height(0.6.dp)
                                .background(Color.White.copy(alpha = 0.14f))
                        )
                    }
                }

                // Enlarging lens housing collar + iconic glowing warm-white oval aperture ring
                Box(
                    modifier = Modifier
                        .padding(top = 1.dp)
                        .width(108.dp)
                        .height(22.dp),
                    contentAlignment = Alignment.TopCenter
                ) {
                    Box(
                        modifier = Modifier
                            .width(108.dp)
                            .height(15.dp)
                            .clip(RoundedCornerShape(6.dp))
                            .background(
                                Brush.horizontalGradient(
                                    listOf(Color(0xFF141518), Color(0xFF383A42), Color(0xFF1A1B20))
                                )
                            )
                            .border(0.7.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(6.dp))
                    )
                    // Luminous warm-white oval aperture ring with glow
                    Canvas(
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .width(96.dp)
                            .height(14.dp)
                    ) {
                        val ringColor = Color(0xFFFCF8EE)
                        val strokeW = if (isExposing) 3.dp.toPx() else 2.2.dp.toPx()
                        drawRoundRect(
                            color = ringColor.copy(alpha = if (isExposing) 0.36f else 0.22f),
                            topLeft = Offset(2.dp.toPx(), 1.dp.toPx()),
                            size = Size(size.width - 4.dp.toPx(), size.height - 2.dp.toPx()),
                            cornerRadius = CornerRadius(size.height * 0.5f, size.height * 0.5f),
                            style = Stroke(width = strokeW * 2.4f)
                        )
                        drawRoundRect(
                            color = ringColor.copy(alpha = if (isExposing) 1.0f else 0.90f),
                            topLeft = Offset(3.dp.toPx(), 2.5.dp.toPx()),
                            size = Size(size.width - 6.dp.toPx(), size.height - 5.dp.toPx()),
                            cornerRadius = CornerRadius(size.height * 0.5f, size.height * 0.5f),
                            style = Stroke(width = strokeW)
                        )
                    }
                }
            }

            // Right-side machined vertical chrome focusing rail + upper & lower diamond-knurled wheels on shafts
            Box(
                modifier = Modifier
                    .offset(x = 76.dp, y = 26.dp)
                    .width(28.dp)
                    .height(68.dp)
            ) {
                // Vertical steel guide rod
                Box(
                    modifier = Modifier
                        .offset(x = 0.dp, y = 8.dp)
                        .width(4.dp)
                        .height(54.dp)
                        .background(Brush.horizontalGradient(listOf(Color(0xFF595B62), Color(0xFFE0E2E6), Color(0xFF52545A))))
                )
                // Upper coarse diamond-knurled focusing wheel
                Row(
                    modifier = Modifier.offset(x = 2.dp, y = 0.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(
                        modifier = Modifier
                            .width(8.dp)
                            .height(7.dp)
                            .background(Brush.verticalGradient(listOf(Color(0xFFD1D3D8), Color(0xFF4D4F56))))
                    )
                    DiamondKnurledRoller(
                        scrollOffset = zoom * 22f,
                        modifier = Modifier
                            .width(16.dp)
                            .height(22.dp)
                            .shadow(3.dp, RoundedCornerShape(3.dp))
                            .clip(RoundedCornerShape(3.dp))
                            .border(0.7.dp, Color.White.copy(alpha = 0.32f), RoundedCornerShape(3.dp))
                    )
                }
                // Lower fine diamond-knurled focusing wheel
                Row(
                    modifier = Modifier.offset(x = 2.dp, y = 50.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(
                        modifier = Modifier
                            .width(10.dp)
                            .height(5.dp)
                            .background(Brush.verticalGradient(listOf(Color(0xFFD1D3D8), Color(0xFF4D4F56))))
                    )
                    DiamondKnurledRoller(
                        scrollOffset = zoom * 36f,
                        modifier = Modifier
                            .width(13.dp)
                            .height(14.dp)
                            .shadow(2.dp, RoundedCornerShape(2.5.dp))
                            .clip(RoundedCornerShape(2.5.dp))
                            .border(0.6.dp, Color.White.copy(alpha = 0.30f), RoundedCornerShape(2.5.dp))
                    )
                }
            }
        }

        // Quiet frameless corner actions (48dp touch targets)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 14.dp, vertical = 2.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .height(44.dp)
                    .clickable(onClick = onBackToCamera)
                    .padding(horizontal = 6.dp),
                contentAlignment = Alignment.CenterStart
            ) {
                Text(
                    text = tr("‹ 相机"),
                    color = PlataMaterialColors.EngravedLabel.copy(alpha = 0.86f),
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.Medium
                )
            }
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                if (onOpenRecipeShareSheet != null) {
                    Box(
                        modifier = Modifier
                            .height(34.dp)
                            .clip(RoundedCornerShape(6.dp))
                            .background(Color(0xFF1D1F24))
                            .border(0.7.dp, Color.White.copy(alpha = 0.18f), RoundedCornerShape(6.dp))
                            .clickable(onClick = onOpenRecipeShareSheet)
                            .padding(horizontal = 8.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = tr("配方"),
                            color = PlataMaterialColors.SatinSilverLight,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }
                Box(
                    modifier = Modifier
                        .height(44.dp)
                        .clickable(onClick = onPickFromGallery)
                        .padding(horizontal = 6.dp),
                    contentAlignment = Alignment.CenterEnd
                ) {
                    Text(
                        text = tr("导入"),
                        color = PlataMaterialColors.EngravedLabel.copy(alpha = 0.86f),
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Medium
                    )
                }
            }
        }
    }
}

@Composable
fun SteelEaselFrame(
    bitmap: Bitmap?,
    params: DarkroomParams,
    onOriginalHoldChange: (Boolean) -> Unit,
    onZoomPanChange: (Float, Float, Float) -> Unit,
    onResetZoomPan: () -> Unit,
    onQuickFixOpticalBlock: () -> Unit,
    isDodgeBurnMode: Boolean = false,
    dbHudBadge: String? = null,
    dbHudDotColor: Color = PlataColors.MechanicalRedGlow,
    onDbDragStart: (Float, Float) -> Unit = { _, _ -> },
    onDbDragMove: (Float, Float) -> Unit = { _, _ -> },
    onDbDragEnd: () -> Unit = {},
    onSwipeNegative: (Int) -> Unit = {},
    modifier: Modifier = Modifier
) {
    var boxW by remember { mutableFloatStateOf(400f) }
    var innerW by remember { mutableFloatStateOf(360f) }
    var innerH by remember { mutableFloatStateOf(480f) }
    var isDraggingEasel by remember { mutableStateOf(false) }

    val latestParams by rememberUpdatedState(params)
    val latestBitmap by rememberUpdatedState(bitmap)
    val latestOnOriginalHold by rememberUpdatedState(onOriginalHoldChange)
    val latestOnZoomPan by rememberUpdatedState(onZoomPanChange)
    val latestOnResetZoomPan by rememberUpdatedState(onResetZoomPan)
    val latestDbStart by rememberUpdatedState(onDbDragStart)
    val latestDbMove by rememberUpdatedState(onDbDragMove)
    val latestDbEnd by rememberUpdatedState(onDbDragEnd)
    val latestOnSwipeNegative by rememberUpdatedState(onSwipeNegative)

    fun offsetToPhotoUV(pos: Offset): Pair<Float, Float> {
        val vw = innerW.coerceAtLeast(1f)
        val vh = innerH.coerceAtLeast(1f)
        val viewU = pos.x / vw
        val viewV = pos.y / vh
        val bmp = latestBitmap
        val imgW = (bmp?.width ?: vw.roundToInt()).toFloat().coerceAtLeast(1f)
        val imgH = (bmp?.height ?: vh.roundToInt()).toFloat().coerceAtLeast(1f)
        val imgAspect = (imgW / imgH).coerceAtLeast(0.001f)
        val viewAspect = (vw / vh).coerceAtLeast(0.001f)
        var cx = viewU - 0.5f
        var cy = viewV - 0.5f
        if (viewAspect > imgAspect) {
            cy *= imgAspect / viewAspect
        } else {
            cx *= viewAspect / imgAspect
        }
        val z = latestParams.zoom.coerceAtLeast(1f)
        cx = cx / z - latestParams.panX
        cy = cy / z - latestParams.panY
        return (cx + 0.5f).coerceIn(0f, 1f) to (cy + 0.5f).coerceIn(0f, 1f)
    }

    BoxWithConstraints(
        modifier = modifier
            .fillMaxSize()
            .padding(horizontal = 10.dp, vertical = 2.dp),
        contentAlignment = Alignment.Center
    ) {
        val targetRatio = params.aspectRatio.ratio.coerceAtLeast(0.4f)
        val fitW = if (maxHeight > 0.dp && (maxWidth / maxHeight) > targetRatio) {
            (maxHeight * targetRatio).coerceAtMost(maxWidth)
        } else {
            maxWidth
        }
        val fitH = if (maxHeight > 0.dp && (maxWidth / maxHeight) > targetRatio) {
            maxHeight
        } else {
            (maxWidth / targetRatio).coerceAtMost(maxHeight)
        }

    Box(
        modifier = Modifier
            .size(width = fitW, height = fitH)
            .onSizeChanged { boxW = it.width.toFloat().coerceAtLeast(120f) }
    ) {
        val bladePad = 21.dp
        val photoModifier = Modifier
            .fillMaxSize()
            .padding(bladePad)
            .onSizeChanged {
                innerW = it.width.toFloat().coerceAtLeast(1f)
                innerH = it.height.toFloat().coerceAtLeast(1f)
            }
            .then(
                if (isDodgeBurnMode) {
                    Modifier.pointerInput(Unit) {
                        detectDragGestures(
                            onDragStart = { startOffset ->
                                val (u, v) = offsetToPhotoUV(startOffset)
                                latestDbStart(u, v)
                            },
                            onDrag = { change, _ ->
                                change.consume()
                                val (u, v) = offsetToPhotoUV(change.position)
                                latestDbMove(u, v)
                            },
                            onDragEnd = { latestDbEnd() },
                            onDragCancel = { latestDbEnd() }
                        )
                    }
                } else {
                    Modifier.pointerInput(Unit) {
                        var lastTapUptimeMs = 0L
                        val touchSlop = viewConfiguration.touchSlop
                        awaitEachGesture {
                            val down = awaitFirstDown(requireUnconsumed = false)
                            val downPos = down.position
                            val downUptime = down.uptimeMillis
                            var enteredTransform = false
                            var enteredRawHold = false
                            var liftedQuickTap = false

                            // Phase 1: Disambiguate quick tap / 1-finger drag / 2-finger pinch vs 220ms RAW long-press
                            val phase1Result = withTimeoutOrNull(220L) {
                                while (true) {
                                    val event = awaitPointerEvent()
                                    val active = event.changes.filter { it.pressed }
                                    if (active.isEmpty()) {
                                        liftedQuickTap = true
                                        break
                                    }
                                    if (active.size >= 2) {
                                        enteredTransform = true
                                        break
                                    }
                                    val change = active.first()
                                    if ((change.position - downPos).getDistance() > touchSlop) {
                                        enteredTransform = true
                                        val p = latestParams
                                        val bmp = latestBitmap
                                        val vw = innerW.coerceAtLeast(1f)
                                        val vh = innerH.coerceAtLeast(1f)
                                        val imgAspect = if (bmp != null && bmp.height > 0) {
                                            bmp.width.toFloat() / bmp.height.toFloat()
                                        } else {
                                            vw / vh
                                        }
                                        val bounds = EaselPanBounds.compute(imgAspect, vw / vh, p.zoom)
                                        if (bounds.canPan) {
                                            isDraggingEasel = true
                                            val delta = change.position - downPos
                                            val (dpx, dpy) = bounds.dragDelta(delta.x, delta.y, vw, vh, p.zoom)
                                            val (nx, ny) = bounds.clamp(p.panX + dpx, p.panY + dpy)
                                            latestOnZoomPan(p.zoom, nx, ny)
                                            change.consume()
                                        }
                                        break
                                    }
                                }
                            }

                            if (phase1Result == null && !enteredTransform && !liftedQuickTap) {
                                // Held stationary >= 220ms -> RAW ORIGINAL comparison until release
                                enteredRawHold = true
                                latestOnOriginalHold(true)
                                try {
                                    while (true) {
                                        val event = awaitPointerEvent()
                                        if (event.changes.none { it.pressed }) break
                                    }
                                } finally {
                                    latestOnOriginalHold(false)
                                }
                            } else if (liftedQuickTap && !enteredTransform) {
                                if (downUptime - lastTapUptimeMs in 1L..320L) {
                                    lastTapUptimeMs = 0L
                                    val p = latestParams
                                    if (p.zoom > 1.05f || kotlin.math.abs(p.panX) > 0.002f || kotlin.math.abs(p.panY) > 0.002f) {
                                        latestOnResetZoomPan()
                                    } else {
                                        latestOnZoomPan(2.2f, 0f, 0f)
                                    }
                                } else {
                                    lastTapUptimeMs = downUptime
                                }
                            } else if (enteredTransform) {
                                // Phase 2: Continuous 1-finger reframing & 2-finger pinch-zoom with exact anisotropic bounds
                                // + horizontal negative swipe when non-panning (zoom == 1 & fitted aspect)
                                var maxPointers = 1
                                var didPanOrZoom = isDraggingEasel
                                var lastPointerPos = downPos
                                val swipeThresholdPx = 48.dp.toPx()
                                try {
                                    while (true) {
                                        val event = awaitPointerEvent()
                                        val active = event.changes.filter { it.pressed }
                                        if (active.isEmpty()) {
                                            event.changes.firstOrNull()?.let { lastPointerPos = it.position }
                                            break
                                        }
                                        if (active.size > maxPointers) maxPointers = active.size
                                        lastPointerPos = active.first().position
                                        val pan = event.calculatePan()
                                        val zoomChange = if (active.size >= 2) event.calculateZoom() else 1f
                                        val p = latestParams
                                        val bmp = latestBitmap
                                        val vw = innerW.coerceAtLeast(1f)
                                        val vh = innerH.coerceAtLeast(1f)
                                        val imgAspect = if (bmp != null && bmp.height > 0) {
                                            bmp.width.toFloat() / bmp.height.toFloat()
                                        } else {
                                            vw / vh
                                        }
                                        val nextZoom = (p.zoom * zoomChange).coerceIn(1.0f, 3.0f)
                                        val bounds = EaselPanBounds.compute(imgAspect, vw / vh, nextZoom)
                                        if (bounds.canPan || active.size >= 2) {
                                            if (!isDraggingEasel) isDraggingEasel = true
                                            didPanOrZoom = true
                                            val (dpx, dpy) = bounds.dragDelta(pan.x, pan.y, vw, vh, nextZoom)
                                            val (nx, ny) = bounds.clamp(p.panX + dpx, p.panY + dpy)
                                            if (nextZoom != p.zoom || nx != p.panX || ny != p.panY) {
                                                latestOnZoomPan(nextZoom, nx, ny)
                                            }
                                            active.forEach { it.consume() }
                                        }
                                    }
                                    if (!didPanOrZoom && maxPointers == 1) {
                                        val dx = lastPointerPos.x - downPos.x
                                        val dy = lastPointerPos.y - downPos.y
                                        if (kotlin.math.abs(dx) > swipeThresholdPx && kotlin.math.abs(dx) > kotlin.math.abs(dy) * 1.35f) {
                                            latestOnSwipeNegative(if (dx < 0f) 1 else -1)
                                        }
                                    }
                                } finally {
                                    isDraggingEasel = false
                                }
                            }
                            if (enteredRawHold) {
                                latestOnOriginalHold(false)
                            }
                        }
                    }
                }
            )

        Box(modifier = photoModifier) {
            PlataGLViewport(
                bitmap = bitmap,
                params = params,
                useExternalCamera = false,
                modifier = Modifier.fillMaxSize()
            )

            // Whisper-quiet rule-of-thirds reframing grid while actively dragging or pinching
            if (isDraggingEasel && !params.showOriginal) {
                Canvas(modifier = Modifier.fillMaxSize()) {
                    for (i in 1..2) {
                        val x = size.width * i / 3f
                        drawLine(Color.White.copy(alpha = 0.36f), Offset(x, 0f), Offset(x, size.height), 0.7.dp.toPx())
                        val y = size.height * i / 3f
                        drawLine(Color.White.copy(alpha = 0.36f), Offset(0f, y), Offset(size.width, y), 0.7.dp.toPx())
                    }
                }
            }

            // Tappable reset pill when magnified or reframed
            val isReframed = kotlin.math.abs(params.panX) > 0.008f || kotlin.math.abs(params.panY) > 0.008f
            if ((params.zoom > 1.05f || isReframed) && !params.showOriginal && !isDodgeBurnMode) {
                Row(
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(8.dp)
                        .clip(RoundedCornerShape(5.dp))
                        .background(Color.Black.copy(alpha = 0.78f))
                        .border(0.8.dp, PlataColors.MechanicalRed.copy(alpha = 0.65f), RoundedCornerShape(5.dp))
                        .clickable(onClick = onResetZoomPan)
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .size(5.dp)
                            .clip(CircleShape)
                            .background(PlataColors.MechanicalRed)
                    )
                    Text(
                        text = if (params.zoom > 1.05f) {
                            String.format(java.util.Locale.US, "1:1 · %.1f×", params.zoom)
                        } else {
                            tr("已构图 · 复位")
                        },
                        color = Color.White,
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }

            if (isDodgeBurnMode && !dbHudBadge.isNullOrEmpty()) {
                Row(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(8.dp)
                        .clip(RoundedCornerShape(4.dp))
                        .background(Color.Black.copy(alpha = 0.78f))
                        .border(0.7.dp, dbHudDotColor.copy(alpha = 0.6f), RoundedCornerShape(4.dp))
                        .padding(horizontal = 7.dp, vertical = 3.5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .size(5.dp)
                            .clip(CircleShape)
                            .background(dbHudDotColor)
                    )
                    Text(
                        text = dbHudBadge,
                        color = Color.White.copy(alpha = 0.94f),
                        fontSize = 9.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }

            if (params.paperBorder) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .border(7.dp, Color(0xFFF3F1EC))
                )
            }

            if (params.showOriginal) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(8.dp)
                        .clip(RoundedCornerShape(4.dp))
                        .background(Color.Black.copy(alpha = 0.82f))
                        .border(0.7.dp, Color.White.copy(alpha = 0.25f), RoundedCornerShape(4.dp))
                        .padding(horizontal = 8.dp, vertical = 4.dp)
                ) {
                    Text(
                        text = tr("彩色原底"),
                        color = Color.White,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold
                    )
                }
            } else if (params.triggersOpticalBlock()) {
                Row(
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .padding(bottom = 8.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(Color.Black.copy(alpha = 0.86f))
                        .border(1.dp, PlataColors.AmberWarn.copy(alpha = 0.65f), RoundedCornerShape(6.dp))
                        .clickable(onClick = onQuickFixOpticalBlock)
                        .padding(horizontal = 10.dp, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(PlataColors.AmberWarn))
                    Text(
                        text = tr("光路阻断 · 切Y2"),
                        color = Color(0xFFFAD17A),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold
                    )
                }
            }
        }

        // 1:1 iOS Cross-lapped 4-blade brushed-steel easel with cast overlap shadows, 8 3D radial slotted screws & millimeter ticks
        Canvas(modifier = Modifier.fillMaxSize()) {
            val w = size.width
            val h = size.height
            val bt = 15.dp.toPx()
            val ov = 8.dp.toPx()
            val cr = CornerRadius(1.5.dp.toPx(), 1.5.dp.toPx())

            val hSteelTop = Brush.verticalGradient(
                0.00f to Color(0xFFB8B8BC),
                0.25f to Color(0xFFDBDBE0),
                0.65f to Color(0xFF9E9EA4),
                1.00f to Color(0xFF808086),
                startY = ov,
                endY = ov + bt
            )
            val hSteelBot = Brush.verticalGradient(
                0.00f to Color(0xFFB8B8BC),
                0.25f to Color(0xFFDBDBE0),
                0.65f to Color(0xFF9E9EA4),
                1.00f to Color(0xFF808086),
                startY = h - ov - bt,
                endY = h - ov
            )
            val vSteelLeft = Brush.horizontalGradient(
                0.00f to Color(0xFFADADB2),
                0.30f to Color(0xFFD1D1D6),
                0.75f to Color(0xFF8F8F95),
                1.00f to Color(0xFF75757B),
                startX = ov,
                endX = ov + bt
            )
            val vSteelRight = Brush.horizontalGradient(
                0.00f to Color(0xFFADADB2),
                0.30f to Color(0xFFD1D1D6),
                0.75f to Color(0xFF8F8F95),
                1.00f to Color(0xFF75757B),
                startX = w - ov - bt,
                endX = w - ov
            )

            // 1. Horizontal top & bottom protruding steel blades
            drawRoundRect(hSteelTop, Offset(0f, ov), Size(w, bt), cr)
            drawRoundRect(Color.Black.copy(alpha = 0.65f), Offset(0f, ov), Size(w, bt), cr, style = Stroke(0.8.dp.toPx()))
            drawRoundRect(hSteelBot, Offset(0f, h - ov - bt), Size(w, bt), cr)
            drawRoundRect(Color.Black.copy(alpha = 0.65f), Offset(0f, h - ov - bt), Size(w, bt), cr, style = Stroke(0.8.dp.toPx()))

            // 2. Vertical left & right overlapping steel blades with crisp cast shadows
            val shOff = 1.5.dp.toPx()
            drawRoundRect(Color.Black.copy(alpha = 0.45f), Offset(ov + shOff, shOff), Size(bt, h), cr)
            drawRoundRect(vSteelLeft, Offset(ov, 0f), Size(bt, h), cr)
            drawRoundRect(Color.Black.copy(alpha = 0.65f), Offset(ov, 0f), Size(bt, h), cr, style = Stroke(0.8.dp.toPx()))

            drawRoundRect(Color.Black.copy(alpha = 0.45f), Offset(w - ov - bt + shOff, shOff), Size(bt, h), cr)
            drawRoundRect(vSteelRight, Offset(w - ov - bt, 0f), Size(bt, h), cr)
            drawRoundRect(Color.Black.copy(alpha = 0.65f), Offset(w - ov - bt, 0f), Size(bt, h), cr, style = Stroke(0.8.dp.toPx()))

            // 3. Engraved fine millimeter & 5mm ruler ticks along all 4 inner edges
            val innerL = ov + bt
            val innerR = w - ov - bt
            val innerT = ov + bt
            val innerB = h - ov - bt
            val tickStep = 3.6.dp.toPx()

            var x = innerL + 4.dp.toPx()
            var idx = 0
            while (x < innerR - 4.dp.toPx()) {
                val isFive = idx % 5 == 0
                val len = if (isFive) 6.5.dp.toPx() else 3.5.dp.toPx()
                val sw = if (isFive) 0.9.dp.toPx() else 0.65.dp.toPx()
                drawLine(Color.Black.copy(alpha = 0.60f), Offset(x, innerT), Offset(x, innerT - len), sw)
                drawLine(Color.Black.copy(alpha = 0.60f), Offset(x, innerB), Offset(x, innerB + len), sw)
                x += tickStep
                idx++
            }
            var y = innerT + 4.dp.toPx()
            idx = 0
            while (y < innerB - 4.dp.toPx()) {
                val isFive = idx % 5 == 0
                val len = if (isFive) 6.5.dp.toPx() else 3.5.dp.toPx()
                val sw = if (isFive) 0.9.dp.toPx() else 0.65.dp.toPx()
                drawLine(Color.Black.copy(alpha = 0.60f), Offset(innerL, y), Offset(innerL - len, y), sw)
                drawLine(Color.Black.copy(alpha = 0.60f), Offset(innerR, y), Offset(innerR + len, y), sw)
                y += tickStep
                idx++
            }

            // 4. Eight 3D radial-shaded recessed slotted steel screws at authentic rotated angles
            val screwR = 3.8.dp.toPx()
            val screws = listOf(
                Offset(ov + bt * 0.5f, ov + bt * 0.5f) to -35.0,
                Offset(w - ov - bt * 0.5f, ov + bt * 0.5f) to 42.0,
                Offset(ov + bt * 0.5f, h - ov - bt * 0.5f) to 25.0,
                Offset(w - ov - bt * 0.5f, h - ov - bt * 0.5f) to -50.0,
                Offset(w * 0.5f, ov + bt * 0.42f) to 15.0,
                Offset(w * 0.5f, h - ov - bt * 0.42f) to -20.0,
                Offset(ov + bt * 0.42f, h * 0.5f) to 68.0,
                Offset(w - ov - bt * 0.42f, h * 0.5f) to -62.0
            )
            screws.forEach { (pt, angleDeg) ->
                drawCircle(
                    brush = Brush.radialGradient(
                        colors = listOf(Color(0xFFE6E6EA), Color(0xFF808086), Color(0xFF404045)),
                        center = Offset(pt.x - 1.1.dp.toPx(), pt.y - 1.1.dp.toPx()),
                        radius = screwR * 1.25f
                    ),
                    radius = screwR,
                    center = pt
                )
                drawCircle(Color.Black.copy(alpha = 0.75f), screwR, pt, style = Stroke(0.8.dp.toPx()))
                val rad = angleDeg * PI / 180.0
                val dx = (cos(rad) * screwR * 0.72).toFloat()
                val dy = (sin(rad) * screwR * 0.72).toFloat()
                drawLine(
                    Color.Black.copy(alpha = 0.84f),
                    Offset(pt.x - dx, pt.y - dy),
                    Offset(pt.x + dx, pt.y + dy),
                    1.1.dp.toPx()
                )
            }
        }
    }
    }
}

@Composable
fun KnurledVernierSlider(
    value: Float,
    audio: PlataAudioHaptics,
    onValueChange: (Float) -> Unit,
    modifier: Modifier = Modifier
) {
    var trackWidthPx by remember { mutableFloatStateOf(300f) }
    var lastTickIndex by remember { mutableIntStateOf((value * 2f).roundToInt()) }
    var wasAtZero by remember { mutableStateOf(abs(value) < 0.05f) }
    val latestValue by rememberUpdatedState(value)

    Column(modifier = modifier.fillMaxWidth()) {
        Row(modifier = Modifier.fillMaxWidth()) {
            (-5..5).forEach { num ->
                val isNear = value.roundToInt() == num
                Text(
                    text = if (num > 0) "+$num" else "$num",
                    color = when {
                        num == 0 -> PlataMaterialColors.CrimsonReadout
                        isNear -> Color.White
                        else -> PlataMaterialColors.DimEngraving
                    },
                    fontSize = 10.sp,
                    fontWeight = if (isNear || num == 0) FontWeight.Bold else FontWeight.Normal,
                    fontFamily = FontFamily.Monospace,
                    modifier = Modifier.weight(1f),
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center
                )
            }
        }
        Spacer(modifier = Modifier.height(2.dp))
        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(7.dp)
        ) {
            val total = 50
            val pad = 14.dp.toPx()
            for (i in 0..total) {
                val x = pad + (i.toFloat() / total) * (size.width - pad * 2)
                val isZero = i == total / 2
                val isMajor = i % 5 == 0
                val h = when {
                    isZero -> size.height
                    isMajor -> size.height * 0.75f
                    else -> size.height * 0.42f
                }
                drawLine(
                    color = if (isZero) PlataMaterialColors.CrimsonAccent else Color.White.copy(alpha = if (isMajor) 0.55f else 0.25f),
                    start = Offset(x, size.height - h),
                    end = Offset(x, size.height),
                    strokeWidth = if (isZero) 1.3.dp.toPx() else if (isMajor) 0.9.dp.toPx() else 0.6.dp.toPx()
                )
            }
        }

        val thumbW = 48.dp
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(40.dp)
                .onSizeChanged { trackWidthPx = it.width.toFloat().coerceAtLeast(1f) }
                .pointerInput(Unit) {
                    detectTapGestures(
                        onDoubleTap = {
                            audio.playVernierZero()
                            onValueChange(0f)
                        }
                    )
                }
                .pointerInput(Unit) {
                    detectHorizontalDragGestures { change, dragAmount ->
                        change.consume()
                        val usableW = (trackWidthPx - thumbW.toPx()).coerceAtLeast(1f)
                        var next = (latestValue + (dragAmount / usableW) * 10f).coerceIn(-5f, 5f)
                        if (abs(next) <= 0.16f) {
                            next = 0f
                            if (!wasAtZero) {
                                wasAtZero = true
                                lastTickIndex = 0
                                audio.playVernierZero()
                            }
                        } else {
                            wasAtZero = false
                            val tick = (next * 2f).roundToInt()
                            if (tick != lastTickIndex) {
                                lastTickIndex = tick
                                audio.playDetentTick()
                            }
                        }
                        onValueChange((next * 10f).roundToInt() / 10f)
                    }
                },
            contentAlignment = Alignment.CenterStart
        ) {
            // Deeply milled horizontal black CNC channel
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(11.dp)
                    .cncRecessedWell(cornerRadius = 5.5.dp)
            )
            // Center crimson zero notch mark inside channel
            val isZero = abs(value) < 0.05f
            Box(
                modifier = Modifier
                    .align(Alignment.Center)
                    .width(if (isZero) 2.dp else 1.3.dp)
                    .height(11.dp)
                    .background(PlataMaterialColors.CrimsonAccent.copy(alpha = if (isZero) 1.0f else 0.72f))
            )

            // 1:1 iOS 3D Sculpted Curved Silver Thumb Cap with Diamond-Knurled Center Grip
            val norm = ((value + 5f) / 10f).coerceIn(0f, 1f)
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                if (norm > 0.001f) Spacer(modifier = Modifier.weight(norm))
                Row(
                    modifier = Modifier
                        .width(thumbW)
                        .height(24.dp)
                        .shadow(4.dp, RoundedCornerShape(12.dp))
                        .clip(RoundedCornerShape(12.dp))
                        .border(
                            width = 0.9.dp,
                            color = if (isZero) PlataMaterialColors.CrimsonAccent.copy(alpha = 0.85f) else Color.White.copy(alpha = 0.65f),
                            shape = RoundedCornerShape(12.dp)
                        ),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    // Left curved satin-silver shoulder
                    Box(
                        modifier = Modifier
                            .width(11.dp)
                            .fillMaxHeight()
                            .background(Brush.verticalGradient(listOf(Color(0xFFEBECEE), Color(0xFF94969E))))
                    )
                    // Center diamond-knurled machined steel grip
                    DiamondKnurledRoller(
                        scrollOffset = value * 12f,
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .border(0.6.dp, Color.Black.copy(alpha = 0.45f))
                    )
                    // Right curved satin-silver shoulder
                    Box(
                        modifier = Modifier
                            .width(11.dp)
                            .fillMaxHeight()
                            .background(Brush.verticalGradient(listOf(Color(0xFFE0E2E6), Color(0xFF85878F))))
                    )
                }
                val rightFrac = 1f - norm
                if (rightFrac > 0.001f) Spacer(modifier = Modifier.weight(rightFrac))
            }
        }
    }
}

@Composable
fun PaperToningSwitch(
    selectedTone: PaperTone,
    audio: PlataAudioHaptics,
    onSelect: (PaperTone) -> Unit,
    modifier: Modifier = Modifier
) {
    val tones = PaperTone.entries
    val idx = tones.indexOf(selectedTone).coerceIn(0, tones.lastIndex)
    val density = LocalDensity.current
    val viewConfig = LocalViewConfiguration.current
    val latestTone by rememberUpdatedState(selectedTone)
    val latestOnSelect by rememberUpdatedState(onSelect)

    val trackWidthDp = 114.dp
    val minThumbDp = 3.dp
    val stepDp = 35.dp
    val maxThumbDp = minThumbDp + stepDp * 2

    val restingOffset by animateDpAsState(
        targetValue = minThumbDp + stepDp * idx,
        animationSpec = spring(stiffness = Spring.StiffnessMediumLow, dampingRatio = Spring.DampingRatioNoBouncy),
        label = "toningThumbOffset"
    )
    var liveDragPx by remember { mutableStateOf<Float?>(null) }

    Column(modifier = modifier, horizontalAlignment = Alignment.CenterHorizontally) {
        Text(
            text = tr(selectedTone.labelZh),
            color = PlataMaterialColors.EngravedLabel,
            fontSize = 10.sp,
            fontWeight = FontWeight.Bold,
            letterSpacing = 1.2.sp
        )
        Spacer(modifier = Modifier.height(4.dp))
        Box(
            modifier = Modifier
                .width(trackWidthDp)
                .height(32.dp)
                .cncRecessedWell(cornerRadius = 16.dp)
                .pointerInput(density, viewConfig) {
                    val trackWpx = with(density) { trackWidthDp.toPx() }
                    val minPx = with(density) { minThumbDp.toPx() }
                    val stepPx = with(density) { stepDp.toPx() }
                    val maxPx = with(density) { maxThumbDp.toPx() }
                    val dragThresholdPx = (viewConfig.touchSlop * 0.35f).coerceAtLeast(6f)

                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        val downPos = down.position
                        val startIdx = tones.indexOf(latestTone).coerceIn(0, tones.lastIndex)
                        val startThumbPx = minPx + startIdx * stepPx
                        var dragged = false
                        var lastCommittedIdx = startIdx
                        var currentThumbPx = startThumbPx

                        while (true) {
                            val event = awaitPointerEvent()
                            val change = event.changes.firstOrNull { it.id == down.id } ?: break
                            if (!change.pressed) {
                                if (!dragged) {
                                    val tapZone = ((downPos.x / trackWpx) * tones.size.toFloat())
                                        .toInt()
                                        .coerceIn(0, tones.lastIndex)
                                    val target = tones[tapZone]
                                    if (target != latestTone) {
                                        audio.playSwitchSnap()
                                        latestOnSelect(target)
                                    }
                                } else {
                                    val finalIdx = ((currentThumbPx - minPx) / stepPx)
                                        .roundToInt()
                                        .coerceIn(0, tones.lastIndex)
                                    val target = tones[finalIdx]
                                    if (target != latestTone) {
                                        audio.playSwitchSnap()
                                        latestOnSelect(target)
                                    }
                                }
                                liveDragPx = null
                                break
                            }

                            val dx = change.position.x - downPos.x
                            if (!dragged && abs(dx) >= dragThresholdPx) {
                                dragged = true
                            }
                            if (dragged) {
                                change.consume()
                                val raw = startThumbPx + dx
                                currentThumbPx = when {
                                    raw < minPx -> minPx + (raw - minPx) * 0.25f
                                    raw > maxPx -> maxPx + (raw - maxPx) * 0.25f
                                    else -> raw
                                }
                                liveDragPx = currentThumbPx
                                val liveIdx = ((currentThumbPx - minPx) / stepPx)
                                    .roundToInt()
                                    .coerceIn(0, tones.lastIndex)
                                if (liveIdx != lastCommittedIdx) {
                                    lastCommittedIdx = liveIdx
                                    val target = tones[liveIdx]
                                    if (target != latestTone) {
                                        audio.playSwitchSnap()
                                        latestOnSelect(target)
                                    }
                                }
                            }
                        }
                    }
                }
        ) {
            // Subtle engraved detent index dots inside the recessed well
            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 20.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                repeat(tones.size) {
                    Box(
                        modifier = Modifier
                            .size(3.dp)
                            .clip(CircleShape)
                            .background(Color.White.copy(alpha = 0.18f))
                    )
                }
            }
            Box(
                modifier = Modifier
                    .align(Alignment.CenterStart)
                    .offset { IntOffset(liveDragPx?.roundToInt() ?: restingOffset.roundToPx(), 0) }
                    .width(38.dp)
                    .height(26.dp)
                    .shadow(4.dp, RoundedCornerShape(12.dp))
                    .clip(RoundedCornerShape(12.dp))
                    .background(
                        Brush.horizontalGradient(
                            listOf(Color(0xFF909299), Color(0xFFECEEF2), Color(0xFFB0B2B9), Color(0xFF6B6D74))
                        )
                    )
                    .border(0.8.dp, Color.White.copy(alpha = 0.55f), RoundedCornerShape(12.dp)),
                contentAlignment = Alignment.Center
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                    repeat(3) {
                        Box(
                            modifier = Modifier
                                .width(1.2.dp)
                                .height(13.dp)
                                .background(Color.Black.copy(alpha = 0.45f))
                        )
                    }
                }
            }
        }
        Spacer(modifier = Modifier.height(3.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            tones.forEach { tone ->
                Text(
                    text = tr(tone.labelZh),
                    color = if (selectedTone == tone) PlataMaterialColors.SatinSilverLight else PlataMaterialColors.DimEngraving,
                    fontSize = 9.5.sp,
                    fontWeight = if (selectedTone == tone) FontWeight.Bold else FontWeight.Normal,
                    modifier = Modifier.clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null
                    ) {
                        if (selectedTone != tone) {
                            audio.playSwitchSnap()
                            onSelect(tone)
                        }
                    }
                )
            }
        }
    }
}

/**
 * 1:1 iOS Sculpted Brushed-Silver Circular EXPOSE Plunger with Glowing Crimson Inner Ring.
 */
@Composable
fun ExposeShutterButton(
    isExposing: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    label: String = "EXPOSE",
    subLabel: String? = null
) {
    val interactionSource = remember { MutableInteractionSource() }
    Box(
        modifier = modifier
            .size(68.dp)
            .machinedPressFeedback(interactionSource, pressedScale = 0.955f, pressTravelDp = 1.6.dp)
            .clip(CircleShape)
            .clickable(
                enabled = !isExposing,
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick
            ),
        contentAlignment = Alignment.Center
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val c = center
            val socketR = size.minDimension * 0.5f
            val rimR = 31.dp.toPx()
            val redRingR = 25.dp.toPx()
            val capR = 21.5.dp.toPx()

            // 1. Deeply milled outer socket
            drawCircle(color = Color(0xFF0A0A0D), radius = socketR, center = c)
            drawCircle(
                brush = Brush.linearGradient(
                    colors = listOf(Color.Black.copy(alpha = 0.95f), Color.White.copy(alpha = 0.26f)),
                    start = Offset.Zero,
                    end = Offset(size.width, size.height)
                ),
                radius = socketR - 0.75.dp.toPx(),
                center = c,
                style = Stroke(width = 1.5.dp.toPx())
            )

            // 2. Outer brushed silver aluminum rim with cast shadow
            drawCircle(color = Color.Black.copy(alpha = 0.72f), radius = rimR, center = Offset(c.x, c.y + 2.5.dp.toPx()))
            drawCircle(
                brush = Brush.linearGradient(
                    colors = listOf(Color(0xFFF0F0F2), Color(0xFF8A8C94), Color(0xFFCCCDD2)),
                    start = Offset(c.x - rimR, c.y - rimR),
                    end = Offset(c.x + rimR, c.y + rimR)
                ),
                radius = rimR,
                center = c
            )

            // 3. Glowing crimson exposure indicator ring recessed inside silver bezel
            val redStroke = if (isExposing) 4.2.dp.toPx() else 3.2.dp.toPx()
            drawCircle(
                color = PlataMaterialColors.CrimsonAccent.copy(alpha = if (isExposing) 0.45f else 0.28f),
                radius = redRingR,
                center = c,
                style = Stroke(width = redStroke * 2.1f)
            )
            drawCircle(
                color = Color(0xFFEB242C),
                radius = redRingR,
                center = c,
                style = Stroke(width = redStroke)
            )

            // 4. Brushed satin silver center plunger cap
            drawCircle(
                brush = Brush.linearGradient(
                    colors = listOf(Color(0xFFD6D8DE), Color(0xFF8F9199), Color(0xFFB8BAC2)),
                    start = Offset(c.x - capR, c.y - capR),
                    end = Offset(c.x + capR, c.y + capR)
                ),
                radius = capR,
                center = c
            )
            drawCircle(Color.White.copy(alpha = 0.45f), capR, c, style = Stroke(0.8.dp.toPx()))
        }
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                text = if (isExposing) "..." else label,
                color = Color(0xFF1A1A1E),
                fontSize = if (subLabel != null) 11.5.sp else 8.5.sp,
                fontWeight = FontWeight.ExtraBold,
                lineHeight = 13.sp
            )
            if (!isExposing && !subLabel.isNullOrBlank()) {
                Text(
                    text = subLabel,
                    color = Color(0xFF1A1A1E).copy(alpha = 0.62f),
                    fontSize = 6.5.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = 0.5.sp,
                    lineHeight = 8.sp
                )
            }
        }
    }
}

/**
 * Deterministic 9-zone silver-gelatin sensitometric preview strip (Zone I -> Zone IX)
 * mirroring the exact Log-Richards H&D curve + 3-zone paper toning math.
 */
@Composable
fun TonalZoneStrip(
    params: DarkroomParams,
    modifier: Modifier = Modifier
) {
    val exposures = remember {
        (-4..4).map { ev -> (0.18 * 2.0.pow(ev.toDouble())).toFloat() }
    }
    Row(
        modifier = modifier
            .height(10.dp)
            .clip(RoundedCornerShape(3.dp))
            .background(Color.Black.copy(alpha = 0.65f))
            .border(0.6.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(3.dp))
            .padding(1.5.dp),
        horizontalArrangement = Arrangement.spacedBy(1.5.dp)
    ) {
        exposures.forEach { linL ->
            val yHD = SensitometryMath.evalHDCurve(linL, params)
            val (r, g, b) = SensitometryMath.applyPaperToning(yHD, params.paperTone)
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(1.5.dp))
                    .background(Color(r, g, b, 1f))
            )
        }
    }
}

/**
 * Classical Mechanical Camera Slide-Lever Switch (Leica M / Hasselblad Escutcheon + Crimson Enamel Index Dot).
 * - Deeply milled CNC rectangular metal track (zero modern rounded capsule).
 * - ON: brushed satin-silver 4-rib sliding lever pushed RIGHT, exposing a glossy crimson enamel dot in the left cavity.
 * - OFF: anodized gunmetal 4-rib sliding lever pushed LEFT, covering the red dot and revealing an engraved dim steel ring.
 */
@Composable
fun MechanicalCameraLeverSwitch(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier
) {
    val thumbOffsetX by animateDpAsState(
        targetValue = if (checked) 28.dp else 2.dp,
        animationSpec = spring(dampingRatio = 0.78f, stiffness = 620f),
        label = "cameraLeverSlide"
    )
    Box(
        modifier = modifier
            .size(width = 64.dp, height = 30.dp)
            .clip(RoundedCornerShape(5.dp))
            .background(
                Brush.verticalGradient(listOf(Color(0xFF282A30), Color(0xFF16181C)))
            )
            .border(
                width = 0.9.dp,
                brush = Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.22f), Color.Black.copy(alpha = 0.90f))),
                shape = RoundedCornerShape(5.dp)
            )
            .clickable { onCheckedChange(!checked) },
        contentAlignment = Alignment.Center
    ) {
        // Inner CNC rectangular slot
        Box(
            modifier = Modifier
                .size(width = 56.dp, height = 22.dp)
                .clip(RoundedCornerShape(3.5.dp))
                .background(Color(0xFF090A0C))
                .border(
                    width = 0.8.dp,
                    brush = Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.95f), Color.White.copy(alpha = 0.14f))),
                    shape = RoundedCornerShape(3.5.dp)
                ),
            contentAlignment = Alignment.CenterStart
        ) {
            // Left exposed German crimson enamel dot (ON) & Right hollow engraved ring (OFF)
            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 9.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(
                    modifier = Modifier
                        .size(6.5.dp)
                        .clip(CircleShape)
                        .background(if (checked) PlataMaterialColors.CrimsonAccent else Color.Transparent)
                ) {
                    if (checked) {
                        Box(
                            modifier = Modifier
                                .offset(x = 1.3.dp, y = 1.2.dp)
                                .size(2.dp)
                                .clip(CircleShape)
                                .background(Color.White.copy(alpha = 0.38f))
                        )
                    }
                }
                Box(
                    modifier = Modifier
                        .size(6.dp)
                        .border(
                            width = 1.dp,
                            color = if (!checked) Color.White.copy(alpha = 0.28f) else Color.Transparent,
                            shape = CircleShape
                        )
                )
            }

            // Machined brushed-silver 4-rib vertical grip sliding lever block
            Box(
                modifier = Modifier
                    .offset(x = thumbOffsetX)
                    .size(width = 26.dp, height = 18.dp)
                    .shadow(2.5.dp, RoundedCornerShape(3.dp))
                    .clip(RoundedCornerShape(3.dp))
                    .background(
                        Brush.verticalGradient(
                            if (checked) {
                                listOf(Color(0xFFE2E4E9), Color(0xFFB8BBC2), Color(0xFF8F939B))
                            } else {
                                listOf(Color(0xFF565A62), Color(0xFF3C3F46), Color(0xFF282A30))
                            }
                        )
                    )
                    .border(
                        width = 0.75.dp,
                        brush = Brush.verticalGradient(
                            listOf(Color.White.copy(alpha = if (checked) 0.65f else 0.22f), Color.Black.copy(alpha = 0.80f))
                        ),
                        shape = RoundedCornerShape(3.dp)
                    ),
                contentAlignment = Alignment.Center
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    repeat(4) {
                        Row {
                            Box(
                                modifier = Modifier
                                    .width(1.dp)
                                    .height(11.dp)
                                    .background(Color.Black.copy(alpha = if (checked) 0.42f else 0.58f))
                            )
                            Box(
                                modifier = Modifier
                                    .width(0.7.dp)
                                    .height(11.dp)
                                    .background(Color.White.copy(alpha = if (checked) 0.45f else 0.14f))
                            )
                        }
                    }
                }
            }
        }
    }
}

// MARK: - v2.5.0 Classical Mechanical Film Camera Components (Vulcanite, Memo Window, Lens Barrel, Twin Half-Moon Dials)

/** Subtle procedural matte-black vulcanite camera leatherette surface with organic micro-pebble grain. */
@Composable
fun VulcaniteLeatheretteBackground(
    topSeam: Boolean = true,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier.background(
            Brush.verticalGradient(
                listOf(Color(0xFF131417), Color(0xFF0D0E10), Color(0xFF090A0C))
            )
        )
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val step = 5.5.dp.toPx()
            val cols = (size.width / step).toInt() + 1
            val rows = (size.height / step).toInt() + 1
            for (r in 0 until rows) {
                val rowShift = if (r % 2 == 0) 0f else step * 0.5f
                for (c in 0 until cols) {
                    val hash = ((c * 73856093) xor (r * 19349663)) and 0xFF
                    val jx = ((hash and 0x0F) - 8) * 0.16f * density
                    val jy = (((hash shr 4) and 0x0F) - 8) * 0.16f * density
                    val px = c * step + rowShift + jx
                    val py = r * step + jy
                    val rad = (1.45f + (hash % 5) * 0.16f) * density
                    val hiAlpha = 0.022f + (hash % 7) * 0.004f
                    drawCircle(
                        color = Color.White.copy(alpha = hiAlpha),
                        radius = rad,
                        center = Offset(px, py)
                    )
                    drawCircle(
                        color = Color.Black.copy(alpha = 0.32f),
                        radius = rad,
                        center = Offset(px + 0.6f * density, py + 0.8f * density)
                    )
                }
            }
        }
        if (topSeam) {
            Column(modifier = Modifier.fillMaxWidth().align(Alignment.TopCenter)) {
                Box(modifier = Modifier.fillMaxWidth().height(1.dp).background(Color.Black.copy(alpha = 0.92f)))
                Box(modifier = Modifier.fillMaxWidth().height(0.6.dp).background(Color.White.copy(alpha = 0.14f)))
            }
        }
    }
}

/** Brushed satin titanium-silver anodized metal camera top plate (Refined Variation 2 heritage two-tone contrast). */
@Composable
fun SilverChromeTopPlateBackground(modifier: Modifier = Modifier) {
    Box(
        modifier = modifier.background(
            Brush.verticalGradient(
                0.00f to Color(0xFFDEE0E4),
                0.35f to Color(0xFFCCCFD4),
                0.72f to Color(0xFFB8BCC2),
                1.00f to Color(0xFFA4A8AF)
            )
        )
    ) {
        // Horizontal titanium sheen
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.horizontalGradient(
                        0.00f to Color.Black.copy(alpha = 0.14f),
                        0.24f to Color.White.copy(alpha = 0.16f),
                        0.52f to Color.White.copy(alpha = 0.06f),
                        0.78f to Color.White.copy(alpha = 0.14f),
                        1.00f to Color.Black.copy(alpha = 0.16f)
                    )
                )
        )
        // Ultra-fine horizontal brushed satin grain lines
        Canvas(modifier = Modifier.fillMaxSize()) {
            var y = 1.5.dp.toPx()
            var idx = 0
            val step = 1.8.dp.toPx()
            val h = 0.6.dp.toPx()
            while (y < size.height) {
                val alpha = if (idx % 3 == 0) 0.055f else 0.025f
                val col = if (idx % 2 == 0) Color.White.copy(alpha = alpha) else Color.Black.copy(alpha = alpha * 0.85f)
                drawRect(col, topLeft = Offset(0f, y), size = Size(size.width, h))
                y += step
                idx++
            }
        }
        // Top specular edge & bottom dark parting seam
        Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).align(Alignment.TopCenter).background(Color.White.copy(alpha = 0.55f)))
        Column(modifier = Modifier.fillMaxWidth().align(Alignment.BottomCenter)) {
            Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(Color.Black.copy(alpha = 0.35f)))
            Box(modifier = Modifier.fillMaxWidth().height(1.2.dp).background(Color.Black.copy(alpha = 0.95f)))
        }
    }
}

private data class FilmCanisterLivery(
    val body: Color,
    val accent: Color,
    val ink: Color,
    val subInk: Color,
    val isLightBody: Boolean
)

/**
 * Authentic 35mm film-camera clear-glass Film Canister Inspection Window (inset into brushed titanium-silver top plate).
 * Lets the photographer peer through thick recessed optical glass straight into the dark film chamber
 * at a 3D cylindrical 35mm metal film cartridge with stock-specific livery, crimped end-caps, DX foil squares,
 * crisp model typography, and angled mineral-glass specular reflections.
 */
@Composable
fun VintageFilmMemoWindow(
    stockCode: String,
    iso: Int,
    filter: OpticalColorFilter,
    isDrawerOpen: Boolean,
    modifier: Modifier = Modifier,
    width: Dp = 148.dp,
    height: Dp = 44.dp,
    onDarkVulcanite: Boolean = true
) {
    val livery = remember(stockCode) {
        val key = stockCode.uppercase(Locale.US)
        when {
            key.contains("SKY") -> FilmCanisterLivery(
                body = Color(0xFF16171B),
                accent = Color(0xFFC42028),
                ink = Color(0xFFF4F1E9),
                subInk = Color(0xFFDCBEB9),
                isLightBody = false
            )
            key.contains("PAN") -> FilmCanisterLivery(
                body = Color(0xFFD6DADF),
                accent = Color(0xFF22262C),
                ink = Color(0xFF121418),
                subInk = Color(0xFF42464E),
                isLightBody = true
            )
            key.contains("ORTHO") -> FilmCanisterLivery(
                body = Color(0xFFDAD2C1),
                accent = Color(0xFF3A3028),
                ink = Color(0xFF1C1713),
                subInk = Color(0xFF564A3E),
                isLightBody = true
            )
            key.contains("CINE") -> FilmCanisterLivery(
                body = Color(0xFF181A20),
                accent = Color(0xFFD49C34),
                ink = Color(0xFFF6F0E2),
                subInk = Color(0xFFDEBA70),
                isLightBody = false
            )
            key.contains("MONO") -> FilmCanisterLivery(
                body = Color(0xFF1C1E22),
                accent = Color(0xFFD6DAE0),
                ink = Color(0xFFF6F7FA),
                subInk = Color(0xFFB0B6C0),
                isLightBody = false
            )
            key.contains("HI-CON") -> FilmCanisterLivery(
                body = Color(0xFF0E0F12),
                accent = PlataMaterialColors.CrimsonAccent,
                ink = Color.White,
                subInk = Color(0xFFC4C8D0),
                isLightBody = false
            )
            key.contains("INSTANT") -> FilmCanisterLivery(
                body = Color(0xFFEAE2D2),
                accent = Color(0xFF8E7056),
                ink = Color(0xFF1C1814),
                subInk = Color(0xFF605244),
                isLightBody = true
            )
            key.contains("FROST") -> FilmCanisterLivery(
                body = Color(0xFFD4DAE2),
                accent = Color(0xFF4C7090),
                ink = Color(0xFF14181E),
                subInk = Color(0xFF46505C),
                isLightBody = true
            )
            key.contains("NOIR") -> FilmCanisterLivery(
                body = Color(0xFF121317),
                accent = Color(0xFFE2E4EA),
                ink = Color(0xFFF5F6F9),
                subInk = Color(0xFFAAAFB8),
                isLightBody = false
            )
            key.contains("GRIT") -> FilmCanisterLivery(
                body = Color(0xFF36383E),
                accent = PlataMaterialColors.CrimsonAccent,
                ink = Color.White,
                subInk = Color(0xFFD6D8DC),
                isLightBody = false
            )
            key.contains("INFRA") -> FilmCanisterLivery(
                body = Color(0xFF1C1418),
                accent = Color(0xFFB01C30),
                ink = Color(0xFFF6F4F6),
                subInk = Color(0xFFD6929E),
                isLightBody = false
            )
            key.contains("SELEN") -> FilmCanisterLivery(
                body = Color(0xFF2E2634),
                accent = Color(0xFFC4BACC),
                ink = Color(0xFFF4F0F8),
                subInk = Color(0xFFC4BACE),
                isLightBody = false
            )
            key.contains("BARYTA") -> FilmCanisterLivery(
                body = Color(0xFFE6DDCC),
                accent = Color(0xFF302822),
                ink = Color(0xFF1A1612),
                subInk = Color(0xFF584C42),
                isLightBody = true
            )
            key.contains("AIR") -> FilmCanisterLivery(
                body = Color(0xFFEAEDF1),
                accent = Color(0xFF788492),
                ink = Color(0xFF161A20),
                subInk = Color(0xFF4E5662),
                isLightBody = true
            )
            key.contains("STREET") -> FilmCanisterLivery(
                body = Color(0xFF222429),
                accent = Color(0xFFE4E0D6),
                ink = Color(0xFFF8F7F4),
                subInk = Color(0xFFBABEC4),
                isLightBody = false
            )
            else -> FilmCanisterLivery(
                body = Color(0xFFE8E2D4),
                accent = PlataMaterialColors.CrimsonAccent,
                ink = Color(0xFF16171A),
                subInk = Color(0xFF525458),
                isLightBody = true
            )
        }
    }

    val filterChipColor = when (filter) {
        OpticalColorFilter.OFF -> Color.Transparent
        OpticalColorFilter.Y2  -> Color(0xFFE6BD1F)
        OpticalColorFilter.O2  -> Color(0xFFEB751A)
        OpticalColorFilter.R25 -> PlataMaterialColors.CrimsonAccent
        OpticalColorFilter.G11 -> Color(0xFF33A34D)
        OpticalColorFilter.BM  -> Color(0xFFBDC4D1)
        OpticalColorFilter.ST  -> Color(0xFFE0EBFF)
    }

    // Authentic Wetzlar camera-back recessed 35mm film memo window with twin brushed-steel retaining brackets:
    // Inset into matte-black Vulcanite leatherette, showing curved 35mm cartridge flank + livery stripe + bold code + ISO · 36 + DX checkerboard.
    val isWideBackWindow = width >= 110.dp
    val stackedLines = remember(stockCode) {
        val parts = stockCode.trim().split(" ", limit = 2)
        if (parts.size == 2) parts[0] to parts[1] else stockCode to null
    }
    val cornerRadius = if (isWideBackWindow) 8.dp else 6.dp
    Box(
        modifier = modifier
            .size(width = width, height = height)
            .clip(RoundedCornerShape(cornerRadius))
            .background(Color(0xFF090A0C))
            .border(
                width = if (isDrawerOpen) 1.35.dp else if (onDarkVulcanite) 1.15.dp else 0.9.dp,
                brush = Brush.linearGradient(
                    if (onDarkVulcanite) {
                        listOf(
                            if (isDrawerOpen) PlataMaterialColors.CrimsonAccent.copy(alpha = 0.95f) else Color.White.copy(alpha = 0.38f),
                            Color(0xFF56585E),
                            Color.White.copy(alpha = 0.22f)
                        )
                    } else {
                        listOf(
                            if (isDrawerOpen) PlataMaterialColors.CrimsonAccent.copy(alpha = 0.92f) else Color.Black.copy(alpha = 0.78f),
                            Color.Black.copy(alpha = 0.40f),
                            Color.White.copy(alpha = 0.72f)
                        )
                    }
                ),
                shape = RoundedCornerShape(cornerRadius)
            )
    ) {
        // 2. Curved 35mm cartridge flank seated deep behind mineral glass
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(if (isWideBackWindow) 3.5.dp else 2.6.dp)
                .clip(RoundedCornerShape(if (isWideBackWindow) 5.dp else 4.dp))
                .background(livery.body)
        ) {
            Row(
                modifier = Modifier.fillMaxSize(),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(
                    modifier = Modifier
                        .width(if (isWideBackWindow) 9.dp else 5.dp)
                        .fillMaxHeight()
                        .background(livery.accent)
                )
                Box(
                    modifier = Modifier
                        .width(0.9.dp)
                        .fillMaxHeight()
                        .background(if (livery.isLightBody) Color.Black.copy(alpha = 0.24f) else Color.White.copy(alpha = 0.22f))
                )
                if (isWideBackWindow) {
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .padding(horizontal = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(
                            modifier = Modifier.weight(1f),
                            verticalArrangement = Arrangement.spacedBy(1.5.dp)
                        ) {
                            Text(
                                text = stockCode,
                                color = livery.ink,
                                fontSize = 11.8.sp,
                                fontWeight = FontWeight.Black,
                                fontFamily = FontFamily.Monospace,
                                letterSpacing = 0.35.sp,
                                lineHeight = 12.5.sp,
                                maxLines = 1,
                                softWrap = false
                            )
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(4.5.dp)
                                        .clip(CircleShape)
                                        .background(PlataMaterialColors.CrimsonAccent)
                                )
                                Text(
                                    text = "ISO $iso · 36",
                                    color = livery.subInk,
                                    fontSize = 7.8.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace,
                                    letterSpacing = 0.3.sp,
                                    lineHeight = 9.sp,
                                    maxLines = 1,
                                    softWrap = false
                                )
                            }
                        }

                        // Authentic 2x3 silver DX checkerboard micro-mark on right flank of 35mm cartridge
                        val dxStrong = if (livery.isLightBody) Color.Black.copy(alpha = 0.55f) else Color.White.copy(alpha = 0.65f)
                        val dxDim = if (livery.isLightBody) Color.Black.copy(alpha = 0.18f) else Color.White.copy(alpha = 0.16f)
                        Column(
                            verticalArrangement = Arrangement.spacedBy(1.5.dp),
                            modifier = Modifier.padding(end = 2.dp)
                        ) {
                            Row(horizontalArrangement = Arrangement.spacedBy(1.5.dp)) {
                                Box(Modifier.size(4.dp).background(dxStrong))
                                Box(Modifier.size(4.dp).background(dxDim))
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(1.5.dp)) {
                                Box(Modifier.size(4.dp).background(dxDim))
                                Box(Modifier.size(4.dp).background(dxStrong))
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(1.5.dp)) {
                                Box(Modifier.size(4.dp).background(dxStrong))
                                Box(Modifier.size(4.dp).background(dxStrong))
                            }
                        }
                    }
                } else {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .padding(horizontal = 3.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        Text(
                            text = stackedLines.first,
                            color = livery.ink,
                            fontSize = if (stackedLines.second == null) 9.2.sp else 8.4.sp,
                            fontWeight = FontWeight.Black,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 0.3.sp,
                            lineHeight = 9.5.sp,
                            maxLines = 1
                        )
                        stackedLines.second?.let { bot ->
                            Text(
                                text = bot,
                                color = livery.subInk,
                                fontSize = 8.6.sp,
                                fontWeight = FontWeight.ExtraBold,
                                fontFamily = FontFamily.Monospace,
                                letterSpacing = 0.45.sp,
                                lineHeight = 9.5.sp,
                                maxLines = 1
                            )
                        }
                    }
                }
            }

            // Deep 3D cylindrical barrel curvature shading
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            0.00f to Color.Black.copy(alpha = 0.64f),
                            0.16f to Color.Black.copy(alpha = 0.12f),
                            0.30f to Color.White.copy(alpha = if (livery.isLightBody) 0.34f else 0.22f),
                            0.52f to Color.Transparent,
                            0.78f to Color.Black.copy(alpha = 0.18f),
                            1.00f to Color.Black.copy(alpha = 0.72f)
                        )
                    )
            )

            // Deep flush inner drop shadow + diagonal mineral-glass glint
            Canvas(modifier = Modifier.fillMaxSize()) {
                drawRect(
                    brush = Brush.verticalGradient(
                        0.0f to Color.Black.copy(alpha = 0.72f),
                        0.20f to Color.Transparent,
                        0.84f to Color.Transparent,
                        1.0f to Color.Black.copy(alpha = 0.58f)
                    )
                )
                val streak = Path().apply {
                    moveTo(size.width * 0.14f, 0f)
                    lineTo(size.width * 0.34f, 0f)
                    lineTo(size.width * 0.18f, size.height)
                    lineTo(-size.width * 0.02f, size.height)
                    close()
                }
                drawPath(
                    path = streak,
                    brush = Brush.verticalGradient(
                        listOf(Color.White.copy(alpha = 0.24f), Color.White.copy(alpha = 0.02f))
                    )
                )
            }
        }

        // Authentic left/right machined steel film-memo retainer clips
        if (isWideBackWindow) {
            Box(
                modifier = Modifier
                    .align(Alignment.CenterStart)
                    .size(width = 2.6.dp, height = 18.dp)
                    .clip(RoundedCornerShape(1.2.dp))
                    .background(Brush.verticalGradient(listOf(Color(0xFFC7C9CE), Color(0xFF6B6E75), Color(0xFF9EA1A8))))
            )
            Box(
                modifier = Modifier
                    .align(Alignment.CenterEnd)
                    .size(width = 2.6.dp, height = 18.dp)
                    .clip(RoundedCornerShape(1.2.dp))
                    .background(Brush.verticalGradient(listOf(Color(0xFFC7C9CE), Color(0xFF6B6E75), Color(0xFF9EA1A8))))
            )
        }
    }
}

/**
 * Authentic Full-Circle Camera Top-Deck Knurled Rotary Shutter Speed Dial (for Landscape Twin-Dial Right Grip).
 * Sits shoulder-to-shoulder beside `FullRotaryEVDial` like the twin machined dials on a real rangefinder top deck!
 */
@Composable
fun FullRotaryShutterDial(
    activeMode: com.plata.darkroom.model.ShutterSpeedMode,
    audio: PlataAudioHaptics,
    onSelectMode: (com.plata.darkroom.model.ShutterSpeedMode) -> Unit,
    modifier: Modifier = Modifier,
    liveShutterLabel: String = "1/125s",
    diameter: Dp = 80.dp
) {
    val stops = com.plata.darkroom.model.ShutterSpeedMode.entries
    val targetIdx = stops.indexOf(activeMode).coerceAtLeast(0)
    val animIdx = remember { Animatable(targetIdx.toFloat()) }
    val scope = rememberCoroutineScope()
    var isDragging by remember { mutableStateOf(false) }
    var lastDetent by remember { mutableIntStateOf(targetIdx) }
    val latestOnSelect by rememberUpdatedState(onSelectMode)

    LaunchedEffect(targetIdx) {
        if (!isDragging) {
            lastDetent = targetIdx
            animIdx.animateTo(targetIdx.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f))
        }
    }

    val textPaint = remember {
        android.graphics.Paint().apply {
            isAntiAlias = true
            textAlign = android.graphics.Paint.Align.CENTER
            typeface = android.graphics.Typeface.MONOSPACE
        }
    }
    val readoutText = if (activeMode == com.plata.darkroom.model.ShutterSpeedMode.AUTO) liveShutterLabel else "${activeMode.code}s"

    Column(
        modifier = modifier,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        // Machined recessed live shutter readout window ABOVE dial (zero thumb occlusion while turning!)
        Box(
            modifier = Modifier
                .size(width = 56.dp, height = 18.dp)
                .clip(RoundedCornerShape(4.5.dp))
                .background(Color(0xFF0D0E10))
                .border(0.8.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(4.5.dp)),
            contentAlignment = Alignment.Center
        ) {
            Text(
                text = readoutText,
                color = Color(0xFFE0E2E6),
                fontSize = 8.6.sp,
                fontWeight = FontWeight.SemiBold,
                fontFamily = FontFamily.Monospace,
                maxLines = 1,
                softWrap = false
            )
        }

        Box(
            modifier = Modifier
                .size(diameter)
                .pointerInput(Unit) {
                    detectTapGestures { tap ->
                        val cur = animIdx.value.roundToInt().coerceIn(0, stops.lastIndex)
                        val next = if (tap.x < size.width * 0.5f) (cur - 1).coerceAtLeast(0) else (cur + 1).coerceAtMost(stops.lastIndex)
                        if (next != cur) {
                            lastDetent = next
                            audio.playSwitchSnap()
                            latestOnSelect(stops[next])
                        }
                        scope.launch { animIdx.animateTo(next.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                    }
                }
                .pointerInput(Unit) {
                    detectVerticalDragGestures(
                        onDragStart = { isDragging = true },
                        onDragEnd = {
                            isDragging = false
                            val nearest = animIdx.value.roundToInt().coerceIn(0, stops.lastIndex)
                            if (nearest != lastDetent) {
                                lastDetent = nearest
                                latestOnSelect(stops[nearest])
                            }
                            scope.launch { animIdx.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                        },
                        onDragCancel = {
                            isDragging = false
                            val nearest = animIdx.value.roundToInt().coerceIn(0, stops.lastIndex)
                            scope.launch { animIdx.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                        }
                    ) { change, dragAmount ->
                        change.consume()
                        val nextRaw = (animIdx.value - dragAmount / 26.dp.toPx()).coerceIn(-0.2f, stops.lastIndex + 0.2f)
                        scope.launch { animIdx.snapTo(nextRaw) }
                        val nearest = nextRaw.roundToInt().coerceIn(0, stops.lastIndex)
                        if (nearest != lastDetent) {
                            lastDetent = nearest
                            audio.playSwitchSnap()
                            latestOnSelect(stops[nearest])
                        }
                    }
                }
        ) {
            Canvas(modifier = Modifier.fillMaxSize()) {
                val center = Offset(size.width * 0.5f, size.height * 0.5f)
                val outerR = minOf(size.width, size.height) * 0.49f
                val gearR = outerR - 2.5.dp.toPx()
                val faceR = gearR - 5.5.dp.toPx()
                val continuous = animIdx.value

                drawCircle(Color(0xFF0A0B0D), radius = outerR, center = center)
                drawCircle(Color.White.copy(alpha = 0.22f), radius = outerR, center = center, style = Stroke(1.dp.toPx()))
                drawCircle(
                    brush = Brush.linearGradient(listOf(Color(0xFFDBDEE2), Color(0xFF80848B), Color(0xFF474A51), Color(0xFFB8BCC4))),
                    radius = gearR,
                    center = center
                )
                val toothCount = 44
                val rotRad = continuous * 0.62f
                for (i in 0 until toothCount) {
                    val a = (i.toDouble() / toothCount) * PI * 2.0 - rotRad
                    drawLine(
                        color = Color.Black.copy(alpha = 0.60f),
                        start = Offset(center.x + cos(a).toFloat() * faceR, center.y + sin(a).toFloat() * faceR),
                        end = Offset(center.x + cos(a).toFloat() * gearR, center.y + sin(a).toFloat() * gearR),
                        strokeWidth = 1.dp.toPx()
                    )
                }
                drawCircle(
                    brush = Brush.radialGradient(
                        listOf(Color(0xFF303238), Color(0xFF17181C), Color(0xFF0D0E11)),
                        center = Offset(center.x - faceR * 0.2f, center.y - faceR * 0.2f),
                        radius = faceR
                    ),
                    radius = faceR,
                    center = center
                )
                drawCircle(Color.White.copy(alpha = 0.22f), radius = faceR, center = center, style = Stroke(0.75.dp.toPx()))
                val capR = 9.dp.toPx()
                drawCircle(
                    brush = Brush.linearGradient(listOf(Color(0xFFB8BCC4), Color(0xFF4C4F56))),
                    radius = capR,
                    center = center
                )

                val labelR = faceR * 0.67f
                val stepAngle = 0.72
                stops.forEachIndexed { idx, stop ->
                    val delta = idx - continuous
                    val a = -PI / 2.0 + delta * stepAngle
                    val isActive = abs(delta) < 0.35f
                    val isAuto = stop == com.plata.darkroom.model.ShutterSpeedMode.AUTO
                    val x = center.x + cos(a).toFloat() * labelR
                    val y = center.y + sin(a).toFloat() * labelR
                    val shortTxt = if (isAuto) "A" else stop.code.replace("1/1000", "1K").replace("1/", "")
                    textPaint.textSize = (if (isAuto) 10.5.sp else if (isActive) 8.8.sp else 7.5.sp).toPx()
                    textPaint.isFakeBoldText = isActive || isAuto
                    textPaint.color = when {
                        isAuto -> android.graphics.Color.rgb(200, 35, 44)
                        isActive -> android.graphics.Color.WHITE
                        else -> android.graphics.Color.rgb(160, 162, 168)
                    }
                    drawContext.canvas.nativeCanvas.drawText(shortTxt, x, y + textPaint.textSize * 0.35f, textPaint)
                }

                // Fixed crimson 12 o'clock index triangle
                val tri = Path().apply {
                    moveTo(center.x, center.y - outerR + 1.dp.toPx())
                    lineTo(center.x - 3.2.dp.toPx(), center.y - outerR - 3.dp.toPx())
                    lineTo(center.x + 3.2.dp.toPx(), center.y - outerR - 3.dp.toPx())
                    close()
                }
                drawPath(tri, color = PlataMaterialColors.CrimsonAccent)
            }
        }
    }
}

/**
 * Authentic Full-Circle Camera Top-Deck Knurled Rotary EV Compensation Dial (+2 .. 0 .. -2 EV).
 * Twin counterpart of `FullRotaryShutterDial` for Landscape Right Grip!
 */
@Composable
fun FullRotaryEVDial(
    evBias: Float,
    audio: PlataAudioHaptics,
    onEvChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    diameter: Dp = 80.dp
) {
    val animEv = remember { Animatable(evBias) }
    val scope = rememberCoroutineScope()
    var isDragging by remember { mutableStateOf(false) }
    var lastEmitted by remember { mutableFloatStateOf(evBias) }
    val latestOnEvChange by rememberUpdatedState(onEvChange)

    LaunchedEffect(evBias) {
        if (!isDragging) {
            lastEmitted = evBias
            animEv.animateTo(evBias, spring(dampingRatio = 0.78f, stiffness = 480f))
        }
    }

    val textPaint = remember {
        android.graphics.Paint().apply {
            isAntiAlias = true
            textAlign = android.graphics.Paint.Align.CENTER
            typeface = android.graphics.Typeface.MONOSPACE
        }
    }
    val isOffset = abs(evBias) > 0.05f

    Column(
        modifier = modifier,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        // Machined recessed EV readout window ABOVE dial (zero thumb occlusion while turning!)
        Box(
            modifier = Modifier
                .size(width = 56.dp, height = 18.dp)
                .clip(RoundedCornerShape(4.5.dp))
                .background(Color(0xFF0D0E10))
                .border(
                    0.8.dp,
                    if (isOffset) PlataMaterialColors.CrimsonAccent.copy(alpha = 0.65f) else Color.White.copy(alpha = 0.22f),
                    RoundedCornerShape(4.5.dp)
                ),
            contentAlignment = Alignment.Center
        ) {
            Text(
                text = String.format(Locale.US, "%s%.1f EV", if (evBias > 0.05f) "+" else "", evBias),
                color = if (isOffset) PlataMaterialColors.CrimsonReadout else Color(0xFFE0E2E6),
                fontSize = 8.6.sp,
                fontWeight = FontWeight.SemiBold,
                fontFamily = FontFamily.Monospace,
                maxLines = 1,
                softWrap = false
            )
        }

        Box(
            modifier = Modifier
                .size(diameter)
                .pointerInput(Unit) {
                    detectTapGestures(
                        onDoubleTap = {
                            audio.playVernierZero()
                            lastEmitted = 0f
                            latestOnEvChange(0f)
                            scope.launch { animEv.animateTo(0f, spring(dampingRatio = 0.78f, stiffness = 480f)) }
                        },
                        onTap = { tap ->
                            val step = if (tap.x < size.width * 0.5f) -0.3f else 0.3f
                            val nextRaw = (evBias + step).coerceIn(-2f, 2f)
                            val rounded = (nextRaw * 10f).roundToInt() / 10f
                            val snapped = if (abs(rounded) < 0.06f) 0f else rounded
                            lastEmitted = snapped
                            if (snapped == 0f) audio.playVernierZero() else audio.playDetentTick()
                            latestOnEvChange(snapped)
                            scope.launch { animEv.animateTo(snapped, spring(dampingRatio = 0.78f, stiffness = 480f)) }
                        }
                    )
                }
                .pointerInput(Unit) {
                    detectVerticalDragGestures(
                        onDragStart = { isDragging = true },
                        onDragEnd = {
                            isDragging = false
                            scope.launch { animEv.animateTo(lastEmitted, spring(dampingRatio = 0.78f, stiffness = 480f)) }
                        },
                        onDragCancel = {
                            isDragging = false
                            scope.launch { animEv.animateTo(lastEmitted, spring(dampingRatio = 0.78f, stiffness = 480f)) }
                        }
                    ) { change, dragAmount ->
                        change.consume()
                        val raw = (animEv.value - dragAmount / 28.dp.toPx()).coerceIn(-2f, 2f)
                        scope.launch { animEv.snapTo(raw) }
                        val snapped = if (abs(raw) < 0.14f) {
                            0f
                        } else {
                            val third = (raw * 3f).roundToInt() / 3f
                            ((third * 10f).roundToInt() / 10f).coerceIn(-2f, 2f)
                        }
                        if (abs(snapped - lastEmitted) >= 0.05f) {
                            lastEmitted = snapped
                            if (snapped == 0f) audio.playVernierZero() else audio.playDetentTick()
                            latestOnEvChange(snapped)
                        }
                    }
                }
        ) {
            Canvas(modifier = Modifier.fillMaxSize()) {
                val center = Offset(size.width * 0.5f, size.height * 0.5f)
                val outerR = minOf(size.width, size.height) * 0.49f
                val gearR = outerR - 2.5.dp.toPx()
                val faceR = gearR - 5.5.dp.toPx()
                val continuous = animEv.value

                drawCircle(Color(0xFF0A0B0D), radius = outerR, center = center)
                drawCircle(Color.White.copy(alpha = 0.22f), radius = outerR, center = center, style = Stroke(1.dp.toPx()))
                drawCircle(
                    brush = Brush.linearGradient(listOf(Color(0xFFDBDEE2), Color(0xFF80848B), Color(0xFF474A51), Color(0xFFB8BCC4))),
                    radius = gearR,
                    center = center
                )
                val toothCount = 44
                val rotRad = continuous * 0.62f
                for (i in 0 until toothCount) {
                    val a = (i.toDouble() / toothCount) * PI * 2.0 - rotRad
                    drawLine(
                        color = Color.Black.copy(alpha = 0.60f),
                        start = Offset(center.x + cos(a).toFloat() * faceR, center.y + sin(a).toFloat() * faceR),
                        end = Offset(center.x + cos(a).toFloat() * gearR, center.y + sin(a).toFloat() * gearR),
                        strokeWidth = 1.dp.toPx()
                    )
                }
                drawCircle(
                    brush = Brush.radialGradient(
                        listOf(Color(0xFF303238), Color(0xFF17181C), Color(0xFF0D0E11)),
                        center = Offset(center.x - faceR * 0.2f, center.y - faceR * 0.2f),
                        radius = faceR
                    ),
                    radius = faceR,
                    center = center
                )
                drawCircle(Color.White.copy(alpha = 0.22f), radius = faceR, center = center, style = Stroke(0.75.dp.toPx()))
                val capR = 9.dp.toPx()
                drawCircle(
                    brush = Brush.linearGradient(listOf(Color(0xFFB8BCC4), Color(0xFF4C4F56))),
                    radius = capR,
                    center = center
                )

                val labelR = faceR * 0.67f
                val stepAngle = 0.72
                listOf(-2, -1, 0, 1, 2).forEach { stopVal ->
                    val delta = stopVal - continuous
                    val a = -PI / 2.0 + delta * stepAngle
                    val isActive = abs(delta) < 0.35f
                    val x = center.x + cos(a).toFloat() * labelR
                    val y = center.y + sin(a).toFloat() * labelR
                    val label = if (stopVal == 0) "0" else if (stopVal > 0) "+$stopVal" else "$stopVal"
                    textPaint.textSize = (if (stopVal == 0) 10.5.sp else if (isActive) 9.sp else 7.8.sp).toPx()
                    textPaint.isFakeBoldText = isActive || stopVal == 0
                    textPaint.color = when {
                        stopVal < 0 -> android.graphics.Color.rgb(200, 35, 44)
                        isActive -> android.graphics.Color.WHITE
                        else -> android.graphics.Color.rgb(164, 166, 172)
                    }
                    drawContext.canvas.nativeCanvas.drawText(label, x, y + textPaint.textSize * 0.35f, textPaint)
                }

                val tri = Path().apply {
                    moveTo(center.x, center.y - outerR + 1.dp.toPx())
                    lineTo(center.x - 3.2.dp.toPx(), center.y - outerR - 3.dp.toPx())
                    lineTo(center.x + 3.2.dp.toPx(), center.y - outerR - 3.dp.toPx())
                    close()
                }
                drawPath(tri, color = PlataMaterialColors.CrimsonAccent)
            }
        }
    }
}

/** Proposal 3: Central 96dp Knurled-Bezel Brushed-Silver Shutter with Coaxial 3-Stop Curved Mechanical Collar Lever (f/1.4 · P · f/11). */
@Composable
fun CoaxialApertureShutterAssembly(
    selectedMode: com.plata.darkroom.model.OpticalApertureMode,
    audio: PlataAudioHaptics,
    onSelectMode: (com.plata.darkroom.model.OpticalApertureMode) -> Unit,
    onShutterTap: () -> Unit,
    modifier: Modifier = Modifier
) {
    val modes = com.plata.darkroom.model.OpticalApertureMode.entries
    val targetIdx = modes.indexOf(selectedMode).coerceAtLeast(0)
    val animIdx = remember { Animatable(targetIdx.toFloat()) }
    val scope = rememberCoroutineScope()
    var isDragging by remember { mutableStateOf(false) }
    var lastDetent by remember { mutableIntStateOf(targetIdx) }
    val latestOnSelect by rememberUpdatedState(onSelectMode)

    LaunchedEffect(targetIdx) {
        if (!isDragging) {
            lastDetent = targetIdx
            animIdx.animateTo(targetIdx.toFloat(), spring(dampingRatio = 0.76f, stiffness = 520f))
        }
    }

    val textPaint = remember {
        android.graphics.Paint().apply {
            isAntiAlias = true
            textAlign = android.graphics.Paint.Align.CENTER
            typeface = android.graphics.Typeface.MONOSPACE
        }
    }

    val leverRotDeg = (1f - animIdx.value) * 38f

    Box(
        modifier = modifier.size(width = 164.dp, height = 140.dp),
        contentAlignment = Alignment.TopCenter
    ) {
        // 1. Recessed dark CNC curved arc track & engraved f/1.4 · P · f/11 markings hugging the lower shutter rim
        Canvas(modifier = Modifier.size(width = 164.dp, height = 138.dp)) {
            val center = Offset(size.width * 0.5f, 50.dp.toPx())
            val trackR = 55.5.dp.toPx()
            val arcRectTopLeft = Offset(center.x - trackR, center.y - trackR)
            val arcRectSize = Size(trackR * 2f, trackR * 2f)

            drawArc(
                color = Color.White.copy(alpha = 0.14f),
                startAngle = 44f,
                sweepAngle = 92f,
                useCenter = false,
                topLeft = arcRectTopLeft,
                size = arcRectSize,
                style = Stroke(width = 12.6.dp.toPx(), cap = StrokeCap.Round)
            )
            drawArc(
                color = Color(0xFF0C0D10),
                startAngle = 44f,
                sweepAngle = 92f,
                useCenter = false,
                topLeft = arcRectTopLeft,
                size = arcRectSize,
                style = Stroke(width = 10.6.dp.toPx(), cap = StrokeCap.Round)
            )

            // Three engraved detent pins inside the curved track
            val stops = listOf(
                Triple(0, 128.0, false),
                Triple(1, 90.0, true),
                Triple(2, 52.0, false)
            )
            stops.forEach { (idx, deg, isCenter) ->
                val rad = deg * PI / 180.0
                val pt = Offset(center.x + (cos(rad) * trackR).toFloat(), center.y + (sin(rad) * trackR).toFloat())
                val isSel = targetIdx == idx
                val dotR = (if (isCenter) 2.6.dp else 1.9.dp).toPx()
                val col = if (isCenter) {
                    PlataMaterialColors.CrimsonAccent.copy(alpha = if (isSel) 1f else 0.72f)
                } else {
                    Color.White.copy(alpha = if (isSel) 0.92f else 0.42f)
                }
                drawCircle(col, radius = dotR, center = pt)
            }

            // Crisp engraved mode labels flanking the coaxial arc
            drawIntoCanvas { canvas ->
                textPaint.textSize = 10.5.sp.toPx()

                textPaint.isFakeBoldText = selectedMode == com.plata.darkroom.model.OpticalApertureMode.SHALLOW
                textPaint.color = (if (selectedMode == com.plata.darkroom.model.OpticalApertureMode.SHALLOW) Color.White else Color(0xFFB8BCC4)).toArgb()
                val baseSide = center.y + 38.dp.toPx() - (textPaint.ascent() + textPaint.descent()) * 0.5f
                canvas.nativeCanvas.drawText("f/1.4", center.x - 58.dp.toPx(), baseSide, textPaint)

                textPaint.isFakeBoldText = selectedMode == com.plata.darkroom.model.OpticalApertureMode.BALANCED
                textPaint.color = (if (selectedMode == com.plata.darkroom.model.OpticalApertureMode.BALANCED) PlataMaterialColors.CrimsonReadout else Color(0xFFB4B8C0)).toArgb()
                val baseP = center.y + 68.5.dp.toPx() - (textPaint.ascent() + textPaint.descent()) * 0.5f
                canvas.nativeCanvas.drawText("P", center.x + 19.5.dp.toPx(), baseP, textPaint)

                textPaint.isFakeBoldText = selectedMode == com.plata.darkroom.model.OpticalApertureMode.DEEP
                textPaint.color = (if (selectedMode == com.plata.darkroom.model.OpticalApertureMode.DEEP) Color.White else Color(0xFFB8BCC4)).toArgb()
                canvas.nativeCanvas.drawText("f/11", center.x + 58.dp.toPx(), baseSide, textPaint)
            }
        }

        // 2. Sculpted Coaxial Brushed-Silver Finger Lever Tab pivoting cleanly around the shutter axis (center at y=50dp)
        Canvas(
            modifier = Modifier
                .size(width = 164.dp, height = 138.dp)
                .graphicsLayer {
                    rotationZ = leverRotDeg
                    transformOrigin = androidx.compose.ui.graphics.TransformOrigin(0.5f, 50f / 138f)
                }
        ) {
            val c = Offset(size.width * 0.5f, 50.dp.toPx())
            val tab = Path().apply {
                moveTo(c.x - 10.5.dp.toPx(), c.y + 42.dp.toPx())
                lineTo(c.x + 10.5.dp.toPx(), c.y + 42.dp.toPx())
                lineTo(c.x + 7.2.dp.toPx(), c.y + 68.dp.toPx())
                quadraticTo(c.x, c.y + 74.5.dp.toPx(), c.x - 7.2.dp.toPx(), c.y + 68.dp.toPx())
                close()
            }
            val shadowTab = Path().apply {
                moveTo(c.x - 10.5.dp.toPx(), c.y + 44.dp.toPx())
                lineTo(c.x + 10.5.dp.toPx(), c.y + 44.dp.toPx())
                lineTo(c.x + 7.5.dp.toPx(), c.y + 70.5.dp.toPx())
                quadraticTo(c.x, c.y + 77.dp.toPx(), c.x - 7.5.dp.toPx(), c.y + 70.5.dp.toPx())
                close()
            }
            drawPath(shadowTab, Color.Black.copy(alpha = 0.65f))
            drawPath(
                path = tab,
                brush = Brush.linearGradient(
                    colors = listOf(Color(0xFFE6E8EC), Color(0xFFA4A8B0), Color(0xFFD2D5DC), Color(0xFF70747C)),
                    start = Offset(c.x - 10.dp.toPx(), c.y + 42.dp.toPx()),
                    end = Offset(c.x + 10.dp.toPx(), c.y + 73.dp.toPx())
                )
            )
            drawPath(
                path = tab,
                brush = Brush.linearGradient(
                    colors = listOf(Color.White.copy(alpha = 0.85f), Color.Black.copy(alpha = 0.65f)),
                    start = Offset(c.x - 8.dp.toPx(), c.y + 44.dp.toPx()),
                    end = Offset(c.x + 8.dp.toPx(), c.y + 72.dp.toPx())
                ),
                style = Stroke(width = 0.85.dp.toPx())
            )

            // Recessed glossy crimson enamel jewel dot on lever paddle
            val dotR = 3.2.dp.toPx()
            val dotC = Offset(c.x, c.y + 57.5.dp.toPx())
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(Color(0xFFE63036), Color(0xFF8A0E14)),
                    center = Offset(dotC.x - 1.dp.toPx(), dotC.y - 1.dp.toPx()),
                    radius = dotR
                ),
                radius = dotR,
                center = dotC
            )
            drawCircle(Color.Black.copy(alpha = 0.65f), radius = dotR, center = dotC, style = Stroke(width = 0.7.dp.toPx()))
        }

        // 3. Dedicated lower coaxial lever touch surface (strictly separated from the 96dp inner shutter button!)
        Box(
            modifier = Modifier
                .offset(y = 94.dp)
                .size(width = 160.dp, height = 46.dp)
                .pointerInput(Unit) {
                    detectTapGestures { tap ->
                        val target = when {
                            tap.x < size.width * 0.34f -> 0
                            tap.x > size.width * 0.66f -> 2
                            else -> 1
                        }
                        if (target != lastDetent) {
                            lastDetent = target
                            audio.playSwitchSnap()
                            latestOnSelect(modes[target])
                        }
                        scope.launch {
                            animIdx.animateTo(target.toFloat(), spring(dampingRatio = 0.76f, stiffness = 520f))
                        }
                    }
                }
                .pointerInput(Unit) {
                    detectHorizontalDragGestures(
                        onDragStart = { isDragging = true },
                        onDragEnd = {
                            isDragging = false
                            val nearest = animIdx.value.roundToInt().coerceIn(0, modes.lastIndex)
                            if (nearest != lastDetent) {
                                lastDetent = nearest
                                latestOnSelect(modes[nearest])
                            }
                            scope.launch {
                                animIdx.animateTo(nearest.toFloat(), spring(dampingRatio = 0.76f, stiffness = 520f))
                            }
                        },
                        onDragCancel = {
                            isDragging = false
                            val nearest = animIdx.value.roundToInt().coerceIn(0, modes.lastIndex)
                            scope.launch {
                                animIdx.animateTo(nearest.toFloat(), spring(dampingRatio = 0.76f, stiffness = 520f))
                            }
                        }
                    ) { change, dragAmount ->
                        change.consume()
                        val nextRaw = (animIdx.value + dragAmount / 42.dp.toPx()).coerceIn(-0.12f, 2.12f)
                        scope.launch { animIdx.snapTo(nextRaw) }
                        val nearest = nextRaw.roundToInt().coerceIn(0, modes.lastIndex)
                        if (nearest != lastDetent) {
                            lastDetent = nearest
                            audio.playSwitchSnap()
                            latestOnSelect(modes[nearest])
                        }
                    }
                }
        )

        // 4. Pure Central 96dp Knurled-Bezel Brushed-Silver Concentric Shutter Button sitting proudly on top
        LatheTurnedShutterButton(
            outerDiameter = 96.dp,
            onClick = onShutterTap,
            modifier = Modifier.padding(top = 2.dp)
        )
    }
}

/** Classic compact German flush-inset curved-dial mechanical frame counter window (even numerals, odd dots, crimson milestones & top pointer). */
@Composable
fun FlushArcFrameCounter(
    frameCount: Int,
    onTap: () -> Unit,
    onLongPressReset: () -> Unit,
    modifier: Modifier = Modifier
) {
    val clamped = frameCount.coerceIn(0, 36)
    val animCount = remember { Animatable(clamped.toFloat()) }
    LaunchedEffect(clamped) {
        animCount.animateTo(clamped.toFloat(), spring(dampingRatio = 0.80f, stiffness = 420f))
    }

    val textPaint = remember {
        android.graphics.Paint().apply {
            isAntiAlias = true
            textAlign = android.graphics.Paint.Align.CENTER
            typeface = android.graphics.Typeface.MONOSPACE
        }
    }

    Box(
        modifier = modifier
            .size(width = 60.dp, height = 22.dp)
            .clip(RoundedCornerShape(11.dp))
            .background(Color(0xFF07080A))
            .border(
                width = 1.dp,
                brush = Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.95f), Color.White.copy(alpha = 0.28f))),
                shape = RoundedCornerShape(11.dp)
            )
            .pointerInput(Unit) {
                detectTapGestures(
                    onTap = { onTap() },
                    onLongPress = { onLongPressReset() }
                )
            }
    ) {
        val current = animCount.value
        Canvas(modifier = Modifier.fillMaxSize()) {
            val cx = size.width * 0.5f
            val cy = size.height * 0.56f
            val pxPerFrame = 11.2.dp.toPx()

            drawRect(
                brush = Brush.horizontalGradient(
                    listOf(Color.Black.copy(alpha = 0.65f), Color(0xFF24262A), Color.Black.copy(alpha = 0.75f))
                )
            )

            val centerIdx = current.roundToInt()
            drawIntoCanvas { canvas ->
                for (n in (centerIdx - 4)..(centerIdx + 4)) {
                    if (n < 0 || n > 36) continue
                    val delta = n - current
                    val x = cx + delta * pxPerFrame
                    if (x < -8.dp.toPx() || x > size.width + 8.dp.toPx()) continue
                    val normDist = (abs(delta) / 3f).coerceIn(0f, 1f)
                    val alpha = (1f - normDist * normDist * 0.80f).coerceIn(0f, 1f)
                    val yCurve = cy + (delta * delta) * 0.28.dp.toPx()
                    val isMilestone = (n == 12 || n == 24 || n == 36)

                    if (n % 2 == 0) {
                        textPaint.textSize = (if (abs(delta) < 0.45f) 10.sp else 8.4.sp).toPx()
                        textPaint.isFakeBoldText = true
                        textPaint.color = (if (isMilestone) PlataMaterialColors.CrimsonReadout else Color.White).copy(alpha = alpha).toArgb()
                        val baseline = yCurve - (textPaint.ascent() + textPaint.descent()) * 0.5f
                        canvas.nativeCanvas.drawText("$n", x, baseline, textPaint)
                    } else {
                        val dotR = (if (abs(delta) < 0.45f) 1.5.dp else 1.15.dp).toPx()
                        drawCircle(Color.White.copy(alpha = alpha * 0.85f), radius = dotR, center = Offset(x, yCurve))
                    }
                }
            }

            // Fixed crimson downward index triangle at top-center
            val tri = Path().apply {
                moveTo(cx, 4.5.dp.toPx())
                lineTo(cx - 3.dp.toPx(), 0.5.dp.toPx())
                lineTo(cx + 3.dp.toPx(), 0.5.dp.toPx())
                close()
            }
            drawPath(tri, PlataMaterialColors.CrimsonAccent)

            // Subtle domed magnifying glass specular reflection
            val glare = Path().apply {
                moveTo(size.width * 0.12f, 0f)
                lineTo(size.width * 0.34f, 0f)
                lineTo(size.width * 0.22f, size.height)
                lineTo(size.width * 0.04f, size.height)
                close()
            }
            drawPath(glare, Color.White.copy(alpha = 0.14f))
        }
    }
}

/** Variation 2 Two-Tone Dark-Chrome & Brushed-Silver Fluted Lens Barrel Focal Ring (28 · 35mm · 50). */
@Composable
fun LensBarrelFocalWheel(
    selectedFocal: FramelineFocal,
    audio: PlataAudioHaptics,
    onSelectFocal: (FramelineFocal) -> Unit,
    modifier: Modifier = Modifier
) {
    val focals = FramelineFocal.entries
    val targetIdx = focals.indexOf(selectedFocal).coerceAtLeast(0)
    val animPos = remember { Animatable(targetIdx.toFloat()) }
    val scope = rememberCoroutineScope()
    var isDragging by remember { mutableStateOf(false) }
    var lastDetentIdx by remember { mutableIntStateOf(targetIdx) }
    var barrelWidthPx by remember { mutableFloatStateOf(300f) }
    val latestOnSelect by rememberUpdatedState(onSelectFocal)

    LaunchedEffect(targetIdx) {
        if (!isDragging) {
            lastDetentIdx = targetIdx
            animPos.animateTo(targetIdx.toFloat(), spring(dampingRatio = 0.78f, stiffness = 520f))
        }
    }

    val textPaint = remember {
        android.graphics.Paint().apply {
            isAntiAlias = true
            textAlign = android.graphics.Paint.Align.CENTER
            typeface = android.graphics.Typeface.MONOSPACE
        }
    }

    // Recessed CNC housing containing the wide, sleek two-tone rotatable metal lens barrel
    Box(
        modifier = modifier
            .fillMaxWidth()
            .height(50.dp)
            .clip(RoundedCornerShape(10.5.dp))
            .background(Color(0xFF08090B))
            .border(
                width = 0.95.dp,
                brush = Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.22f), Color.White.copy(alpha = 0.08f), Color.White.copy(alpha = 0.28f))),
                shape = RoundedCornerShape(10.5.dp)
            )
            .padding(3.5.dp)
            .onSizeChanged { barrelWidthPx = it.width.toFloat().coerceAtLeast(1f) }
            .pointerInput(Unit) {
                detectTapGestures { tap ->
                    val w = barrelWidthPx.coerceAtLeast(1f)
                    val idx = when {
                        tap.x < w * 0.34f -> 0
                        tap.x > w * 0.66f -> 2
                        else -> 1
                    }
                    if (idx != lastDetentIdx) {
                        lastDetentIdx = idx
                        audio.playFilterClick()
                        latestOnSelect(focals[idx])
                    }
                    scope.launch {
                        animPos.animateTo(idx.toFloat(), spring(dampingRatio = 0.78f, stiffness = 520f))
                    }
                }
            }
            .pointerInput(Unit) {
                detectHorizontalDragGestures(
                    onDragStart = { isDragging = true },
                    onDragEnd = {
                        isDragging = false
                        val nearest = animPos.value.roundToInt().coerceIn(0, focals.lastIndex)
                        if (nearest != lastDetentIdx) {
                            lastDetentIdx = nearest
                            latestOnSelect(focals[nearest])
                        }
                        scope.launch {
                            animPos.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 520f))
                        }
                    },
                    onDragCancel = {
                        isDragging = false
                        val nearest = animPos.value.roundToInt().coerceIn(0, focals.lastIndex)
                        scope.launch {
                            animPos.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 520f))
                        }
                    }
                ) { change, dragAmount ->
                    change.consume()
                    val deltaStops = -dragAmount / (barrelWidthPx * 0.26f).coerceAtLeast(60f * density)
                    val nextRaw = (animPos.value + deltaStops).coerceIn(-0.15f, 2.15f)
                    scope.launch { animPos.snapTo(nextRaw) }
                    val nearest = nextRaw.roundToInt().coerceIn(0, focals.lastIndex)
                    if (nearest != lastDetentIdx) {
                        lastDetentIdx = nearest
                        audio.playFilterClick()
                        latestOnSelect(focals[nearest])
                    }
                }
            }
    ) {
        val continuousPos = animPos.value
        Canvas(
            modifier = Modifier
                .fillMaxSize()
                .clip(RoundedCornerShape(7.5.dp))
                .border(1.dp, Color.Black.copy(alpha = 0.90f), RoundedCornerShape(7.5.dp))
        ) {
            val cx = size.width * 0.5f
            val radius = size.width * 0.52f
            val knurlH = size.height * 0.41f
            val scaleH = size.height - knurlH

            // 1) Upper brushed-silver fine CNC fluted ribs (cosine cylindrical foreshortening)
            drawRect(Color(0xFF707379), topLeft = Offset.Zero, size = Size(size.width, knurlH))
            val ribCount = 58
            val phaseOffset = (continuousPos * 10f) % 1f
            for (i in -2..(ribCount + 2)) {
                val u = (i - phaseOffset) / ribCount.toFloat()
                val theta = ((u - 0.5f) * PI).toFloat()
                if (abs(theta) >= (PI * 0.49).toFloat()) continue
                val x = cx + sin(theta) * radius
                val nextTheta = (((u + 1f / ribCount) - 0.5f) * PI).toFloat()
                val ribW = (abs(sin(nextTheta) - sin(theta)) * radius).coerceAtLeast(1f)
                val cosShade = cos(theta).coerceAtLeast(0f)
                val light = 0.26f + 0.66f * cosShade.pow(0.72f)
                val hiGray = (light + 0.04f).coerceIn(0f, 0.93f)
                val loGray = (light * 0.66f).coerceIn(0.18f, 0.93f)
                drawRect(
                    color = Color(hiGray, hiGray, hiGray, 1f),
                    topLeft = Offset(x - ribW * 0.48f, 0f),
                    size = Size(ribW * 0.54f, knurlH)
                )
                drawRect(
                    color = Color(loGray, loGray, loGray, 1f),
                    topLeft = Offset(x + ribW * 0.06f, 0f),
                    size = Size(ribW * 0.46f, knurlH)
                )
            }
            // Subtle vertical metallic sheen over silver fluted ribs
            drawRect(
                brush = Brush.verticalGradient(
                    listOf(Color.Black.copy(alpha = 0.28f), Color.White.copy(alpha = 0.14f), Color.Black.copy(alpha = 0.32f)),
                    startY = 0f,
                    endY = knurlH
                ),
                topLeft = Offset.Zero,
                size = Size(size.width, knurlH)
            )

            // 2) Lower satin BLACK-CHROME engraved focal scale band (Variation 2 two-tone contrast!)
            drawRect(
                brush = Brush.horizontalGradient(
                    0.00f to Color(0xFF08090B),
                    0.18f to Color(0xFF212429),
                    0.50f to Color(0xFF3D414A),
                    0.82f to Color(0xFF212429),
                    1.00f to Color(0xFF08090B)
                ),
                topLeft = Offset(0f, knurlH),
                size = Size(size.width, scaleH)
            )
            drawRect(
                brush = Brush.verticalGradient(
                    listOf(Color.Black.copy(alpha = 0.55f), Color.White.copy(alpha = 0.08f), Color.Black.copy(alpha = 0.45f)),
                    startY = knurlH,
                    endY = size.height
                ),
                topLeft = Offset(0f, knurlH),
                size = Size(size.width, scaleH)
            )

            // Machined horizontal parting seam between silver knurling & black-chrome scale
            drawRect(Color.Black.copy(alpha = 0.95f), topLeft = Offset(0f, knurlH - 0.8.dp.toPx()), size = Size(size.width, 1.8.dp.toPx()))
            drawRect(Color.White.copy(alpha = 0.20f), topLeft = Offset(0f, knurlH + 1.0.dp.toPx()), size = Size(size.width, 0.55.dp.toPx()))

            // Fixed crimson downward triangle index pointer inside top-center of black-chrome scale
            val triTop = knurlH + 1.5.dp.toPx()
            val tri = Path().apply {
                moveTo(cx, triTop + 4.4.dp.toPx())
                lineTo(cx - 3.6.dp.toPx(), triTop)
                lineTo(cx + 3.6.dp.toPx(), triTop)
                close()
            }
            drawPath(tri, PlataMaterialColors.CrimsonAccent)

            // Laser-engraved crisp white/silver numerals along rotating black-chrome drum
            val radPerStop = 0.50f
            val stops = listOf(
                Triple(-1f, "24", false),
                Triple(0f, "28", true),
                Triple(1f, "35", true),
                Triple(2f, "50", true),
                Triple(3f, "75", false)
            )
            drawIntoCanvas { canvas ->
                for ((pos, lbl, isReal) in stops) {
                    val dTheta = (pos - continuousPos) * radPerStop
                    if (abs(dTheta) >= (PI * 0.44).toFloat()) continue
                    val x = cx + sin(dTheta) * radius
                    val cosA = cos(dTheta).coerceAtLeast(0f)
                    val isActive = isReal && abs(pos - continuousPos) < 0.35f
                    val str = if (isActive) "${lbl}mm" else lbl
                    val alpha = (cosA.pow(1.25f) * (if (isReal) (if (isActive) 0.98f else 0.68f) else 0.34f)).coerceIn(0f, 1f)
                    textPaint.textSize = (if (isActive) 13.0.sp else 11.2.sp).toPx()
                    textPaint.isFakeBoldText = isActive
                    textPaint.color = Color.White.copy(alpha = alpha).toArgb()
                    val baseline = knurlH + scaleH * 0.58f - (textPaint.ascent() + textPaint.descent()) * 0.5f
                    canvas.nativeCanvas.drawText(str, x, baseline, textPaint)
                }
            }

            // Cylindrical ambient shadow vignette at left & right pocket walls
            drawRect(
                brush = Brush.horizontalGradient(
                    0.0f to Color.Black.copy(alpha = 0.88f),
                    0.14f to Color.Black.copy(alpha = 0.24f),
                    0.34f to Color.Transparent,
                    0.66f to Color.Transparent,
                    0.86f to Color.Black.copy(alpha = 0.24f),
                    1.0f to Color.Black.copy(alpha = 0.88f)
                )
            )
        }
    }
}

/** Symmetrical Left-Edge Exposed Half-Moon Aspect Format Dial (Mirror Twin of Right EV Dial). */
@Composable
fun HalfMoonFormatDial(
    activeFormat: EaselAspectRatio,
    audio: PlataAudioHaptics,
    onSelectFormat: (EaselAspectRatio) -> Unit,
    modifier: Modifier = Modifier
) {
    val formats = remember {
        listOf(
            EaselAspectRatio.RATIO_16_9,
            EaselAspectRatio.RATIO_1_1,
            EaselAspectRatio.RATIO_3_4,
            EaselAspectRatio.RATIO_4_3,
            EaselAspectRatio.RATIO_3_2
        )
    }
    val targetIdx = formats.indexOf(activeFormat).coerceAtLeast(0)
    val animIdx = remember { Animatable(targetIdx.toFloat()) }
    val scope = rememberCoroutineScope()
    var isDragging by remember { mutableStateOf(false) }
    var lastDetent by remember { mutableIntStateOf(targetIdx) }
    val latestOnSelect by rememberUpdatedState(onSelectFormat)

    LaunchedEffect(targetIdx) {
        if (!isDragging) {
            lastDetent = targetIdx
            animIdx.animateTo(targetIdx.toFloat(), spring(dampingRatio = 0.78f, stiffness = 520f))
        }
    }

    val textPaint = remember {
        android.graphics.Paint().apply {
            isAntiAlias = true
            textAlign = android.graphics.Paint.Align.CENTER
            typeface = android.graphics.Typeface.MONOSPACE
        }
    }

    Box(
        modifier = modifier
            .size(width = 78.dp, height = 138.dp)
            .pointerInput(Unit) {
                detectTapGestures { tap ->
                    val next = if (tap.y < size.height * 0.5f) (lastDetent - 1).coerceAtLeast(0) else (lastDetent + 1).coerceAtMost(formats.lastIndex)
                    if (next != lastDetent) {
                        lastDetent = next
                        audio.playSwitchSnap()
                        latestOnSelect(formats[next])
                    }
                    scope.launch {
                        animIdx.animateTo(next.toFloat(), spring(dampingRatio = 0.78f, stiffness = 520f))
                    }
                }
            }
            .pointerInput(Unit) {
                detectVerticalDragGestures(
                    onDragStart = { isDragging = true },
                    onDragEnd = {
                        isDragging = false
                        val nearest = animIdx.value.roundToInt().coerceIn(0, formats.lastIndex)
                        if (nearest != lastDetent) {
                            lastDetent = nearest
                            latestOnSelect(formats[nearest])
                        }
                        scope.launch {
                            animIdx.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 520f))
                        }
                    },
                    onDragCancel = {
                        isDragging = false
                        val nearest = animIdx.value.roundToInt().coerceIn(0, formats.lastIndex)
                        scope.launch {
                            animIdx.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 520f))
                        }
                    }
                ) { change, dragAmount ->
                    change.consume()
                    val delta = -dragAmount / (28.dp.toPx())
                    val nextRaw = (animIdx.value + delta).coerceIn(-0.2f, formats.lastIndex + 0.2f)
                    scope.launch { animIdx.snapTo(nextRaw) }
                    val nearest = nextRaw.roundToInt().coerceIn(0, formats.lastIndex)
                    if (nearest != lastDetent) {
                        lastDetent = nearest
                        audio.playSwitchSnap()
                        latestOnSelect(formats[nearest])
                    }
                }
            }
    ) {
        val continuousIdx = animIdx.value
        Canvas(modifier = Modifier.fillMaxSize()) {
            val pivot = Offset(-size.width * 0.08f, size.height * 0.5f)
            val outerR = size.height * 0.49f
            val gearR = outerR - 4.dp.toPx()
            val faceR = gearR - 6.5.dp.toPx()

            // 1) Deep CNC dark-chrome semicircular housing cutout
            drawCircle(Color(0xFF0A0B0D), radius = outerR, center = pivot)
            drawCircle(
                brush = Brush.linearGradient(
                    listOf(Color.White.copy(alpha = 0.28f), Color.Black.copy(alpha = 0.90f)),
                    start = Offset(size.width, 0f),
                    end = Offset(0f, size.height)
                ),
                radius = outerR,
                center = pivot,
                style = Stroke(width = 1.4.dp.toPx())
            )

            // 2) Rotating brushed-silver gear-knurled outer rim
            drawCircle(
                brush = Brush.linearGradient(
                    listOf(Color(0xFFDBDDE2), Color(0xFF858990), Color(0xFF474A50), Color(0xFFB8BCC4)),
                    start = Offset.Zero,
                    end = Offset(size.width, size.height)
                ),
                radius = gearR,
                center = pivot
            )
            val toothCount = 56
            val rotRad = continuousIdx * 0.46f
            for (i in 0 until toothCount) {
                val a = (i.toFloat() / toothCount) * (2f * PI.toFloat()) + rotRad
                if (cos(a) <= -0.2f) continue
                val p0 = Offset(pivot.x + cos(a) * (faceR + 0.5.dp.toPx()), pivot.y + sin(a) * (faceR + 0.5.dp.toPx()))
                val p1 = Offset(pivot.x + cos(a) * gearR, pivot.y + sin(a) * gearR)
                drawLine(Color.Black.copy(alpha = 0.58f), p0, p1, strokeWidth = 1.15.dp.toPx())
            }

            // 3) Matte-black anodized inner dial face + Variation 2 brushed-silver machined axle hub cap
            drawCircle(
                brush = Brush.radialGradient(
                    listOf(Color(0xFF2B2D33), Color(0xFF141518)),
                    center = Offset(pivot.x + faceR * 0.35f, pivot.y - faceR * 0.2f),
                    radius = faceR
                ),
                radius = faceR,
                center = pivot
            )
            drawCircle(Color.White.copy(alpha = 0.18f), radius = faceR, center = pivot, style = Stroke(width = 0.75.dp.toPx()))

            // Brushed-silver center axle hub cap (peeking from left edge, signature Variation 2 detail)
            val hubR = faceR * 0.36f
            drawCircle(
                brush = Brush.linearGradient(
                    listOf(Color(0xFFE6E8EC), Color(0xFF9EA2AA), Color(0xFF6B6F76), Color(0xFFC8CCD2)),
                    start = Offset(pivot.x - hubR, pivot.y - hubR),
                    end = Offset(pivot.x + hubR, pivot.y + hubR)
                ),
                radius = hubR,
                center = pivot
            )
            drawCircle(Color.Black.copy(alpha = 0.75f), radius = hubR, center = pivot, style = Stroke(width = 1.0.dp.toPx()))
            drawCircle(Color.White.copy(alpha = 0.45f), radius = hubR - 1.2.dp.toPx(), center = pivot, style = Stroke(width = 0.6.dp.toPx()))

            // 4) Engraved aspect ratio markings along matte-black annular track
            val radPerItem = 0.47f
            val labelR = faceR * 0.69f
            drawIntoCanvas { canvas ->
                formats.forEachIndexed { i, fmt ->
                    val delta = i - continuousIdx
                    val angle = delta * radPerItem
                    if (abs(angle) >= 1.25f) return@forEachIndexed
                    val lx = pivot.x + cos(angle) * labelR
                    val ly = pivot.y + sin(angle) * labelR
                    val isActive = abs(delta) < 0.42f
                    val alpha = cos(angle * 1.05f).coerceIn(0.24f, 1f)
                    textPaint.textSize = (if (isActive) 11.8.sp else 9.8.sp).toPx()
                    textPaint.isFakeBoldText = isActive
                    textPaint.color = (if (isActive) Color.White else Color(0xFFC8CCD2).copy(alpha = alpha)).toArgb()
                    val baseline = ly - (textPaint.ascent() + textPaint.descent()) * 0.5f
                    canvas.nativeCanvas.drawText(fmt.label, lx, baseline, textPaint)
                }
            }

            // 5) Fixed 3 o'clock index tick on outer right rim
            drawLine(
                color = Color.White.copy(alpha = 0.95f),
                start = Offset(pivot.x + outerR + 2.0.dp.toPx(), pivot.y),
                end = Offset(pivot.x + outerR + 8.5.dp.toPx(), pivot.y),
                strokeWidth = 1.8.dp.toPx()
            )
        }
    }
}

/** Proposal D's signature Right-Edge Exposed Half-Moon Mechanical EV Exposure Dial (+2 .. -2 EV, 1/3-stop detents). */
@Composable
fun HalfMoonEVDial(
    evBias: Float,
    audio: PlataAudioHaptics,
    onEvChange: (Float) -> Unit,
    modifier: Modifier = Modifier
) {
    val isOffset = abs(evBias) > 0.05f
    val animEV = remember { Animatable(evBias) }
    val scope = rememberCoroutineScope()
    var isDragging by remember { mutableStateOf(false) }
    var lastEmittedEV by remember { mutableFloatStateOf(evBias) }
    val latestEv by rememberUpdatedState(evBias)
    val latestOnChange by rememberUpdatedState(onEvChange)

    LaunchedEffect(evBias) {
        if (!isDragging) {
            lastEmittedEV = evBias
            animEV.animateTo(evBias, spring(dampingRatio = 0.78f, stiffness = 520f))
        }
    }

    val textPaint = remember {
        android.graphics.Paint().apply {
            isAntiAlias = true
            textAlign = android.graphics.Paint.Align.CENTER
            typeface = android.graphics.Typeface.MONOSPACE
        }
    }

    Box(
        modifier = modifier.size(width = 78.dp, height = 138.dp),
        contentAlignment = Alignment.CenterStart
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .pointerInput(Unit) {
                    detectTapGestures(
                        onDoubleTap = {
                            lastEmittedEV = 0f
                            audio.playVernierZero()
                            latestOnChange(0f)
                            scope.launch { animEV.animateTo(0f, spring(dampingRatio = 0.78f, stiffness = 520f)) }
                        },
                        onTap = { tap ->
                            val step = if (tap.y < size.height * 0.5f) 0.3f else -0.3f
                            val nextRaw = (latestEv + step).coerceIn(-2.0f, 2.0f)
                            val rounded = (nextRaw * 10f).roundToInt() / 10f
                            val snapped = if (abs(rounded) < 0.06f) 0f else rounded
                            lastEmittedEV = snapped
                            if (snapped == 0f) audio.playVernierZero() else audio.playDetentTick()
                            latestOnChange(snapped)
                            scope.launch { animEV.animateTo(snapped, spring(dampingRatio = 0.78f, stiffness = 520f)) }
                        }
                    )
                }
                .pointerInput(Unit) {
                    detectVerticalDragGestures(
                        onDragStart = { isDragging = true },
                        onDragEnd = {
                            isDragging = false
                            scope.launch {
                                animEV.animateTo(lastEmittedEV, spring(dampingRatio = 0.78f, stiffness = 520f))
                            }
                        },
                        onDragCancel = {
                            isDragging = false
                            scope.launch {
                                animEV.animateTo(lastEmittedEV, spring(dampingRatio = 0.78f, stiffness = 520f))
                            }
                        }
                    ) { change, dragAmount ->
                        change.consume()
                        // Dragging down rolls +1/+2 down into 9 o'clock (+EV); dragging up rolls -1/-2 up into 9 o'clock (-EV)
                        val raw = (animEV.value + dragAmount / 36.dp.toPx()).coerceIn(-2.0f, 2.0f)
                        scope.launch { animEV.snapTo(raw) }
                        val snapped = if (abs(raw) < 0.14f) {
                            0f
                        } else {
                            (((raw * 3f).roundToInt() / 3f) * 10f).roundToInt() / 10f
                        }.coerceIn(-2.0f, 2.0f)
                        if (abs(snapped - lastEmittedEV) >= 0.05f) {
                            lastEmittedEV = snapped
                            if (snapped == 0f) audio.playVernierZero() else audio.playDetentTick()
                            latestOnChange(snapped)
                        }
                    }
                }
        ) {
            val continuousEV = animEV.value
            Canvas(modifier = Modifier.fillMaxSize()) {
                val pivot = Offset(size.width * 1.08f, size.height * 0.5f)
                val outerR = size.height * 0.49f
                val gearR = outerR - 4.dp.toPx()
                val faceR = gearR - 6.5.dp.toPx()

                // 1) Deep CNC dark-chrome semicircular housing cutout
                drawCircle(Color(0xFF0A0B0D), radius = outerR, center = pivot)
                drawCircle(
                    brush = Brush.linearGradient(
                        listOf(Color.White.copy(alpha = 0.28f), Color.Black.copy(alpha = 0.90f)),
                        start = Offset.Zero,
                        end = Offset(size.width, size.height)
                    ),
                    radius = outerR,
                    center = pivot,
                    style = Stroke(width = 1.4.dp.toPx())
                )

                // 2) Rotating brushed-silver gear-knurled outer rim
                drawCircle(
                    brush = Brush.linearGradient(
                        listOf(Color(0xFFDBDDE2), Color(0xFF858990), Color(0xFF474A50), Color(0xFFB8BCC4)),
                        start = Offset(size.width, 0f),
                        end = Offset(0f, size.height)
                    ),
                    radius = gearR,
                    center = pivot
                )
                val toothCount = 56
                val rotRad = continuousEV * 0.46f
                for (i in 0 until toothCount) {
                    val a = (i.toFloat() / toothCount) * (2f * PI.toFloat()) + rotRad
                    if (cos(a) >= 0.2f) continue
                    val p0 = Offset(pivot.x + cos(a) * (faceR + 0.5.dp.toPx()), pivot.y + sin(a) * (faceR + 0.5.dp.toPx()))
                    val p1 = Offset(pivot.x + cos(a) * gearR, pivot.y + sin(a) * gearR)
                    drawLine(Color.Black.copy(alpha = 0.58f), p0, p1, strokeWidth = 1.15.dp.toPx())
                }

                // 3) Matte-black anodized inner dial face + Variation 2 brushed-silver machined axle hub cap
                drawCircle(
                    brush = Brush.radialGradient(
                        listOf(Color(0xFF2B2D33), Color(0xFF141518)),
                        center = Offset(pivot.x - faceR * 0.35f, pivot.y - faceR * 0.2f),
                        radius = faceR
                    ),
                    radius = faceR,
                    center = pivot
                )
                drawCircle(Color.White.copy(alpha = 0.18f), radius = faceR, center = pivot, style = Stroke(width = 0.75.dp.toPx()))

                // Brushed-silver center axle hub cap (exact mirror of Left Format Dial hub cap)
                val hubR = faceR * 0.36f
                drawCircle(
                    brush = Brush.linearGradient(
                        listOf(Color(0xFFE6E8EC), Color(0xFF9EA2AA), Color(0xFF6B6F76), Color(0xFFC8CCD2)),
                        start = Offset(pivot.x - hubR, pivot.y - hubR),
                        end = Offset(pivot.x + hubR, pivot.y + hubR)
                    ),
                    radius = hubR,
                    center = pivot
                )
                drawCircle(Color.Black.copy(alpha = 0.75f), radius = hubR, center = pivot, style = Stroke(width = 1.0.dp.toPx()))
                drawCircle(Color.White.copy(alpha = 0.45f), radius = hubR - 1.2.dp.toPx(), center = pivot, style = Stroke(width = 0.6.dp.toPx()))

                // 4) Fine 1/3-EV radial ticks + engraved +2, +1, 0, -1, -2 stops (crimson negatives!)
                val radPerEV = 0.45f
                for (t in -6..6) {
                    val stopEV = t / 3f
                    val deltaEV = stopEV - continuousEV
                    val angle = PI.toFloat() + deltaEV * radPerEV
                    if (abs(deltaEV * radPerEV) >= 1.28f) continue
                    val isMajor = (t % 3 == 0)
                    val rIn = faceR * (if (isMajor) 0.85f else 0.90f)
                    val rOut = faceR * 0.98f
                    val col = if (stopEV < -0.05f) {
                        PlataMaterialColors.CrimsonReadout.copy(alpha = if (isMajor) 0.92f else 0.45f)
                    } else {
                        Color.White.copy(alpha = if (isMajor) 0.85f else 0.36f)
                    }
                    drawLine(
                        color = col,
                        start = Offset(pivot.x + cos(angle) * rIn, pivot.y + sin(angle) * rIn),
                        end = Offset(pivot.x + cos(angle) * rOut, pivot.y + sin(angle) * rOut),
                        strokeWidth = (if (isMajor) 1.25.dp else 0.7.dp).toPx()
                    )
                }

                val labelR = faceR * 0.67f
                drawIntoCanvas { canvas ->
                    for (stop in listOf(-2, -1, 0, 1, 2)) {
                        val deltaEV = stop - continuousEV
                        val angle = PI.toFloat() + deltaEV * radPerEV
                        if (abs(deltaEV * radPerEV) >= 1.25f) continue
                        val lx = pivot.x + cos(angle) * labelR
                        val ly = pivot.y + sin(angle) * labelR
                        val isActive = abs(deltaEV) < 0.35f
                        val alpha = cos(deltaEV * radPerEV * 1.05f).coerceIn(0.24f, 1f)
                        val str = if (stop > 0) "+$stop" else "$stop"
                        val fg = if (stop < 0) {
                            PlataMaterialColors.CrimsonReadout.copy(alpha = if (isActive) 1f else alpha)
                        } else {
                            if (isActive) Color.White else Color(0xFFD2D5DC).copy(alpha = alpha)
                        }
                        textPaint.textSize = (if (isActive) 12.2.sp else 10.2.sp).toPx()
                        textPaint.isFakeBoldText = isActive
                        textPaint.color = fg.toArgb()
                        val baseline = ly - (textPaint.ascent() + textPaint.descent()) * 0.5f
                        canvas.nativeCanvas.drawText(str, lx, baseline, textPaint)
                    }
                }

                // 5) Fixed 9 o'clock index tick on left outer rim (glows crimson when EV != 0)
                drawLine(
                    color = if (isOffset) PlataMaterialColors.CrimsonReadout else Color.White.copy(alpha = 0.95f),
                    start = Offset(pivot.x - outerR - 8.5.dp.toPx(), pivot.y),
                    end = Offset(pivot.x - outerR - 2.0.dp.toPx(), pivot.y),
                    strokeWidth = 1.8.dp.toPx()
                )
            }
        }

        // Symmetrical recessed sapphire-glass EV readout window at UPPER-LEFT shoulder (10:30, zero thumb occlusion!)
        Box(
            modifier = Modifier
                .align(Alignment.TopEnd)
                .offset(x = (-68).dp, y = 4.dp)
                .size(width = 48.dp, height = 19.dp)
                .clip(RoundedCornerShape(4.5.dp))
                .background(Brush.verticalGradient(listOf(Color(0xFF08090B), Color(0xFF141518), Color(0xFF0C0D10))))
                .border(
                    0.9.dp,
                    Brush.linearGradient(listOf(Color.White.copy(alpha = 0.32f), Color(0xFF474A51), Color.White.copy(alpha = 0.18f))),
                    RoundedCornerShape(4.5.dp)
                ),
            contentAlignment = Alignment.Center
        ) {
            Text(
                text = if (isOffset) String.format(Locale.US, "%+.1f EV", evBias) else "0.0 EV",
                color = if (isOffset) PlataMaterialColors.CrimsonReadout else Color(0xFFDCDEE2),
                fontSize = 8.6.sp,
                fontWeight = FontWeight.SemiBold,
                fontFamily = FontFamily.Monospace,
                maxLines = 1,
                softWrap = false
            )
        }
    }
}

/**
 * v2.8.1 Cylindrical Rotating Optical Filter Lens Barrel mounted strictly ABOVE the viewfinder.
 * Exact mirror twin of `AdaptiveLensBarrelFocalWheel` below: 58-flute brushed-silver cylindrical knurling
 * paired with a satin black-chrome engraved scale band where rolling any colored optical glass dot
 * (`UV · Y2 · O2 · R25 · G11`) to the CENTER fixed German crimson pointer engages that optical filter!
 */
@Composable
fun OpticalFilterGlassStrip(
    activeFilter: com.plata.darkroom.model.OpticalColorFilter,
    audio: PlataAudioHaptics,
    onSelectFilter: (com.plata.darkroom.model.OpticalColorFilter) -> Unit,
    modifier: Modifier = Modifier,
    onOpenCatalog: (() -> Unit)? = null
) {
    // Symmetrical 7-plate barrel with neutral UV dead-center (Left 3 + UV + Right 3):
    // Left (optical fx + portrait): ST · BM · G11  |  Center: UV  |  Right (warm contrast ladder): Y2 · O2 · R25
    val filters = listOf(
        com.plata.darkroom.model.OpticalColorFilter.ST,
        com.plata.darkroom.model.OpticalColorFilter.BM,
        com.plata.darkroom.model.OpticalColorFilter.G11,
        com.plata.darkroom.model.OpticalColorFilter.OFF,
        com.plata.darkroom.model.OpticalColorFilter.Y2,
        com.plata.darkroom.model.OpticalColorFilter.O2,
        com.plata.darkroom.model.OpticalColorFilter.R25
    )
    val targetIdx = filters.indexOf(activeFilter).coerceAtLeast(0)
    val animPos = remember { Animatable(targetIdx.toFloat()) }
    val scope = rememberCoroutineScope()
    var isCollapsed by remember { mutableStateOf(false) }
    var isDragging by remember { mutableStateOf(false) }
    var lastDetentIdx by remember { mutableIntStateOf(targetIdx) }
    val latestOnSelect by rememberUpdatedState(onSelectFilter)

    LaunchedEffect(targetIdx) {
        if (!isDragging) {
            lastDetentIdx = targetIdx
            animPos.animateTo(targetIdx.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f))
        }
    }

    data class FilterDotSpec(val core: Color, val rim: Color, val coating: Color, val code: String)
    fun dotSpec(f: com.plata.darkroom.model.OpticalColorFilter): FilterDotSpec = when (f) {
        com.plata.darkroom.model.OpticalColorFilter.OFF -> FilterDotSpec(
            Color(0xFFC7DEF5), Color(0xFF6B8FB8), Color(0x2E599EC7), "UV"
        )
        com.plata.darkroom.model.OpticalColorFilter.Y2 -> FilterDotSpec(
            Color(0xFFF5C742), Color(0xFF946B14), Color(0x38DBA82E), "Y2"
        )
        com.plata.darkroom.model.OpticalColorFilter.O2 -> FilterDotSpec(
            Color(0xFFF57A29), Color(0xFF8F380D), Color(0x3DEB7024), "O2"
        )
        com.plata.darkroom.model.OpticalColorFilter.R25 -> FilterDotSpec(
            Color(0xFFDB2B3B), Color(0xFF700F17), Color(0x3DCC2938), "R25"
        )
        com.plata.darkroom.model.OpticalColorFilter.G11 -> FilterDotSpec(
            Color(0xFF42B866), Color(0xFF1A5729), Color(0x38389957), "G11"
        )
        com.plata.darkroom.model.OpticalColorFilter.BM -> FilterDotSpec(
            Color(0xFFDBE0EB), Color(0xFF575E6B), Color(0x33C7D1E0), "BM"
        )
        com.plata.darkroom.model.OpticalColorFilter.ST -> FilterDotSpec(
            Color(0xFFF5FAFF), Color(0xFF708ABD), Color(0x3DC2D9FF), "ST"
        )
    }

    val activeSpec = dotSpec(activeFilter)
    val textPaint = remember {
        android.graphics.Paint().apply {
            isAntiAlias = true
            textAlign = android.graphics.Paint.Align.CENTER
            typeface = android.graphics.Typeface.MONOSPACE
        }
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .background(Color(0xFF0E0F11))
    ) {
        if (isCollapsed) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(48.dp),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    modifier = Modifier
                        .height(24.dp)
                        .clip(RoundedCornerShape(50))
                        .background(Brush.verticalGradient(listOf(Color(0xFF26282E), Color(0xFF121316), Color(0xFF1C1E22))))
                        .background(Brush.horizontalGradient(listOf(activeSpec.coating, Color.Transparent)))
                        .border(
                            0.85.dp,
                            Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.30f), Color.White.copy(alpha = 0.08f), Color.White.copy(alpha = 0.22f))),
                            RoundedCornerShape(50)
                        )
                        .clickable {
                            audio.playFilterClick()
                            isCollapsed = false
                        }
                        .padding(horizontal = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .size(7.5.dp)
                            .clip(CircleShape)
                            .background(Brush.radialGradient(listOf(activeSpec.core, activeSpec.rim)))
                            .border(0.7.dp, Color.White.copy(alpha = 0.52f), CircleShape)
                    )
                    Text(
                        text = activeSpec.code,
                        color = Color(0xFFEDEDEF),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        letterSpacing = 1.sp
                    )
                    Box(modifier = Modifier.width(0.7.dp).height(9.dp).background(Color.White.copy(alpha = 0.18f)))
                    Text(
                        text = "FILTER ▾",
                        color = Color(0xFF9498A0),
                        fontSize = 8.5.sp,
                        fontWeight = FontWeight.Medium,
                        fontFamily = FontFamily.Monospace,
                        letterSpacing = 1.sp
                    )
                }
                if (onOpenCatalog != null) {
                    Spacer(modifier = Modifier.width(6.dp))
                    Box(
                        modifier = Modifier
                            .height(24.dp)
                            .clip(RoundedCornerShape(50))
                            .background(Color(0xFF1A1B1E))
                            .border(0.7.dp, Color.White.copy(alpha = 0.20f), RoundedCornerShape(50))
                            .clickable {
                                audio.playFilterClick()
                                onOpenCatalog()
                            }
                            .padding(horizontal = 9.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = tr("对比"),
                            color = Color(0xFFD2D6DC),
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                }
            }
        } else {
            // v2.9.0: Full-width symmetrical dark-gunmetal UV optical filter barrel + right-edge optical catalog key
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp, vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)
            ) {
            Box(
                modifier = Modifier
                    .weight(1f)
                    .height(48.dp)
                    .clip(RoundedCornerShape(7.5.dp))
                    .background(Color(0xFF08090B))
                    .border(
                        width = 0.8.dp,
                        brush = Brush.verticalGradient(
                            listOf(Color.White.copy(alpha = 0.18f), Color.White.copy(alpha = 0.06f), Color.White.copy(alpha = 0.22f))
                        ),
                        shape = RoundedCornerShape(7.5.dp)
                    )
                    .padding(2.dp)
                    .clip(RoundedCornerShape(5.5.dp))
                    .border(0.9.dp, Color.Black.copy(alpha = 0.92f), RoundedCornerShape(5.5.dp))
                    .pointerInput(Unit) {
                        detectTapGestures { tap ->
                            val cur = animPos.value.roundToInt().coerceIn(0, filters.lastIndex)
                            when {
                                tap.x < size.width * 0.36f -> {
                                    val next = (cur - 1).coerceAtLeast(0)
                                    if (next != cur) {
                                        lastDetentIdx = next
                                        audio.playFilterClick()
                                        latestOnSelect(filters[next])
                                    }
                                    scope.launch { animPos.animateTo(next.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                                }
                                tap.x > size.width * 0.64f -> {
                                    val next = (cur + 1).coerceAtMost(filters.lastIndex)
                                    if (next != cur) {
                                        lastDetentIdx = next
                                        audio.playFilterClick()
                                        latestOnSelect(filters[next])
                                    }
                                    scope.launch { animPos.animateTo(next.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                                }
                                else -> {
                                    // Tap currently selected centered filter -> auto-collapse!
                                    audio.playFilterClick()
                                    isCollapsed = true
                                }
                            }
                        }
                    }
                    .pointerInput(Unit) {
                        detectHorizontalDragGestures(
                            onDragStart = { isDragging = true },
                            onDragEnd = {
                                isDragging = false
                                val nearest = animPos.value.roundToInt().coerceIn(0, filters.lastIndex)
                                if (nearest != lastDetentIdx) {
                                    lastDetentIdx = nearest
                                    latestOnSelect(filters[nearest])
                                }
                                scope.launch { animPos.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                            },
                            onDragCancel = {
                                isDragging = false
                                val nearest = animPos.value.roundToInt().coerceIn(0, filters.lastIndex)
                                scope.launch { animPos.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                            }
                        ) { change, dragAmount ->
                            change.consume()
                            val denom = (size.width * 0.22f).coerceAtLeast(54.dp.toPx())
                            val nextRaw = (animPos.value - dragAmount / denom).coerceIn(-0.15f, filters.lastIndex + 0.15f)
                            scope.launch { animPos.snapTo(nextRaw) }
                            val nearest = nextRaw.roundToInt().coerceIn(0, filters.lastIndex)
                            if (nearest != lastDetentIdx) {
                                lastDetentIdx = nearest
                                audio.playFilterClick()
                                latestOnSelect(filters[nearest])
                            }
                        }
                    }
            ) {
                Canvas(modifier = Modifier.fillMaxSize()) {
                    val pos = animPos.value
                    val cx = size.width * 0.5f
                    val radius = size.width * 0.52f
                    val scaleH = size.height * 0.68f
                    val knurlH = size.height - scaleH

                    drawRect(
                        brush = Brush.horizontalGradient(
                            0.00f to Color(0xFF08090B),
                            0.18f to Color(0xFF1A1C20),
                            0.50f to Color(0xFF2B2F36),
                            0.82f to Color(0xFF1A1C20),
                            1.00f to Color(0xFF08090B)
                        ),
                        topLeft = Offset.Zero, size = Size(size.width, scaleH)
                    )
                    drawRect(
                        brush = Brush.radialGradient(
                            colors = listOf(activeSpec.coating, Color.Transparent),
                            center = Offset(cx, scaleH * 0.5f),
                            radius = size.width * 0.34f
                        ),
                        topLeft = Offset.Zero, size = Size(size.width, scaleH)
                    )

                    val radPerStop = 0.335f
                    filters.forEachIndexed { idx, filter ->
                        val dTheta = (idx - pos) * radPerStop
                        if (abs(dTheta) >= PI.toFloat() * 0.46f) return@forEachIndexed
                        val x = cx + sin(dTheta) * radius
                        val cosA = cos(dTheta).coerceIn(0f, 1f)
                        val isActive = abs(idx - pos) < 0.35f
                        val st = dotSpec(filter)
                        val cy = scaleH * 0.46f

                        val dotR = (if (isActive) 2.9.dp else 2.2.dp).toPx()
                        val dotX = x - (if (isActive) 13.0.dp else 10.5.dp).toPx()
                        drawCircle(Color.Black.copy(alpha = 0.85f * cosA), radius = dotR + 0.6.dp.toPx(), center = Offset(dotX, cy))
                        drawCircle(
                            brush = Brush.radialGradient(
                                colors = listOf(st.core.copy(alpha = cosA), st.rim.copy(alpha = cosA * 0.95f)),
                                center = Offset(dotX - dotR * 0.25f, cy - dotR * 0.25f),
                                radius = dotR * 1.25f
                            ),
                            radius = dotR,
                            center = Offset(dotX, cy)
                        )
                        if (isActive) {
                            drawCircle(Color.White.copy(alpha = 0.50f), radius = dotR, center = Offset(dotX, cy), style = Stroke(0.6.dp.toPx()))
                        }
                    }

                    drawIntoCanvas { canvas ->
                        filters.forEachIndexed { idx, filter ->
                            val dTheta = (idx - pos) * radPerStop
                            if (abs(dTheta) >= PI.toFloat() * 0.46f) return@forEachIndexed
                            val x = cx + sin(dTheta) * radius
                            val cosA = cos(dTheta).coerceIn(0f, 1f)
                            val isActive = abs(idx - pos) < 0.35f
                            val st = dotSpec(filter)
                            val alpha = cosA.pow(0.95f) * (if (isActive) 0.98f else 0.72f)
                            textPaint.textSize = (if (isActive) 10.6.sp else 9.0.sp).toPx()
                            textPaint.isFakeBoldText = isActive
                            val labelX = x + 3.5.dp.toPx()
                            val baseline = scaleH * 0.46f - (textPaint.ascent() + textPaint.descent()) * 0.5f
                            textPaint.color = Color.White.copy(alpha = alpha).toArgb()
                            canvas.nativeCanvas.drawText(st.code, labelX, baseline, textPaint)
                        }
                    }

                    // Lower smoked black-titanium / dark-gunmetal 66-flute CNC micro-knurling
                    drawRect(Color(0xFF14161A), topLeft = Offset(0f, scaleH), size = Size(size.width, knurlH))
                    val ribCount = 66
                    val phaseFrac = (pos * 9f) % 1f
                    for (i in -2..(ribCount + 2)) {
                        val u = (i - phaseFrac) / ribCount
                        val theta = (u - 0.5f) * PI.toFloat()
                        if (abs(theta) >= PI.toFloat() * 0.49f) continue
                        val x = cx + sin(theta) * radius
                        val nextTheta = ((u + 1f / ribCount) - 0.5f) * PI.toFloat()
                        val ribW = abs(sin(nextTheta) - sin(theta)) * radius
                        val cosShade = cos(theta).coerceIn(0f, 1f)
                        val crown = 0.13f + 0.24f * cosShade.pow(0.85f)
                        val valley = 0.05f + 0.08f * cosShade.pow(0.90f)
                        drawRect(Color(crown * 0.96f, crown * 0.99f, (crown * 1.05f).coerceAtMost(1f), 1f), topLeft = Offset(x - ribW * 0.46f, scaleH), size = Size(ribW * 0.52f, knurlH))
                        drawRect(Color(valley * 0.95f, valley * 0.98f, (valley * 1.04f).coerceAtMost(1f), 1f), topLeft = Offset(x + ribW * 0.06f, scaleH), size = Size(ribW * 0.48f, knurlH))
                    }
                    drawRect(
                        brush = Brush.verticalGradient(
                            listOf(Color.Black.copy(alpha = 0.45f), Color.White.copy(alpha = 0.08f), Color.Black.copy(alpha = 0.42f)),
                            startY = scaleH, endY = size.height
                        ),
                        topLeft = Offset(0f, scaleH), size = Size(size.width, knurlH)
                    )

                    drawRect(Color.Black.copy(alpha = 0.95f), topLeft = Offset(0f, scaleH - 0.7.dp.toPx()), size = Size(size.width, 1.2.dp.toPx()))
                    val triBase = scaleH - 0.8.dp.toPx()
                    val tri = Path().apply {
                        moveTo(cx, triBase - 3.4.dp.toPx())
                        lineTo(cx - 3.0.dp.toPx(), triBase)
                        lineTo(cx + 3.0.dp.toPx(), triBase)
                        close()
                    }
                    drawPath(tri, PlataMaterialColors.CrimsonAccent)

                    drawRect(
                        brush = Brush.horizontalGradient(
                            0.00f to Color.Black.copy(alpha = 0.68f),
                            0.10f to Color.Black.copy(alpha = 0.14f),
                            0.24f to Color.Transparent,
                            0.76f to Color.Transparent,
                            0.90f to Color.Black.copy(alpha = 0.14f),
                            1.00f to Color.Black.copy(alpha = 0.68f)
                        )
                    )
                }
            }
            if (onOpenCatalog != null) {
                Box(
                    modifier = Modifier
                        .size(width = 36.dp, height = 44.dp)
                        .clip(RoundedCornerShape(7.5.dp))
                        .background(Color(0xFF141518))
                        .border(0.8.dp, Color.White.copy(alpha = 0.20f), RoundedCornerShape(7.5.dp))
                        .clickable {
                            audio.playFilterClick()
                            onOpenCatalog()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Canvas(modifier = Modifier.size(16.dp)) {
                        val r = size.minDimension * 0.30f
                        val stroke = Stroke(1.3.dp.toPx())
                        drawCircle(Color(0xFFD2D6DC), radius = r, center = Offset(size.width * 0.50f, size.height * 0.34f), style = stroke)
                        drawCircle(Color(0xFFD2D6DC), radius = r, center = Offset(size.width * 0.34f, size.height * 0.64f), style = stroke)
                        drawCircle(Color(0xFFD2D6DC), radius = r, center = Offset(size.width * 0.66f, size.height * 0.64f), style = stroke)
                    }
                }
            }
            }
        }
    }
}

/**
 * v2.7.0 Dynamic Multi-Camera 58-Flute Lens Barrel Focal Wheel (Classic & Native Dual-Mode).
 */
@Composable
fun AdaptiveLensBarrelFocalWheel(
    stops: List<com.plata.darkroom.model.AdaptiveFocalStop>,
    selectedStop: com.plata.darkroom.model.AdaptiveFocalStop,
    audio: PlataAudioHaptics,
    onSelectStop: (com.plata.darkroom.model.AdaptiveFocalStop) -> Unit,
    modifier: Modifier = Modifier
) {
    val safeStops = stops.ifEmpty { listOf(selectedStop) }
    val targetIdx = safeStops.indexOfFirst { it.id == selectedStop.id }
        .takeIf { it >= 0 }
        ?: safeStops.indices.minByOrNull { abs(safeStops[it].mm - selectedStop.mm) }
        ?: 0
    val animPos = remember { Animatable(targetIdx.toFloat()) }
    val scope = rememberCoroutineScope()
    var isDragging by remember { mutableStateOf(false) }
    var lastDetentIdx by remember { mutableIntStateOf(targetIdx) }
    val latestStops by rememberUpdatedState(safeStops)
    val latestOnSelect by rememberUpdatedState(onSelectStop)

    LaunchedEffect(targetIdx, safeStops.size) {
        if (!isDragging) {
            lastDetentIdx = targetIdx
            animPos.animateTo(targetIdx.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f))
        }
    }

    val textPaint = remember {
        android.graphics.Paint().apply {
            isAntiAlias = true
            textAlign = android.graphics.Paint.Align.CENTER
            typeface = android.graphics.Typeface.MONOSPACE
        }
    }

    Box(
        modifier = modifier
            .height(54.dp)
            .clip(RoundedCornerShape(10.5.dp))
            .background(Color(0xFF08090B))
            .border(
                width = 0.95.dp,
                brush = Brush.verticalGradient(
                    listOf(Color.White.copy(alpha = 0.22f), Color.White.copy(alpha = 0.08f), Color.White.copy(alpha = 0.28f))
                ),
                shape = RoundedCornerShape(10.5.dp)
            )
            .padding(3.5.dp)
            .clip(RoundedCornerShape(7.5.dp))
            .border(1.dp, Color.Black.copy(alpha = 0.90f), RoundedCornerShape(7.5.dp))
            .pointerInput(Unit) {
                detectTapGestures { tap ->
                    val list = latestStops
                    val cur = animPos.value.roundToInt().coerceIn(0, list.lastIndex)
                    val next = when {
                        tap.x < size.width * 0.36f -> (cur - 1).coerceAtLeast(0)
                        tap.x > size.width * 0.64f -> (cur + 1).coerceAtMost(list.lastIndex)
                        else -> cur
                    }
                    if (next != cur) {
                        lastDetentIdx = next
                        audio.playFilterClick()
                        latestOnSelect(list[next])
                    }
                    scope.launch { animPos.animateTo(next.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                }
            }
            .pointerInput(Unit) {
                detectHorizontalDragGestures(
                    onDragStart = { isDragging = true },
                    onDragEnd = {
                        isDragging = false
                        val list = latestStops
                        val nearest = animPos.value.roundToInt().coerceIn(0, list.lastIndex)
                        if (nearest != lastDetentIdx) {
                            lastDetentIdx = nearest
                            latestOnSelect(list[nearest])
                        }
                        scope.launch { animPos.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                    },
                    onDragCancel = {
                        isDragging = false
                        val list = latestStops
                        val nearest = animPos.value.roundToInt().coerceIn(0, list.lastIndex)
                        scope.launch { animPos.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                    }
                ) { change, dragAmount ->
                    change.consume()
                    val list = latestStops
                    val denom = (size.width * 0.22f).coerceAtLeast(54.dp.toPx())
                    val nextRaw = (animPos.value - dragAmount / denom).coerceIn(-0.15f, list.lastIndex + 0.15f)
                    scope.launch { animPos.snapTo(nextRaw) }
                    val nearest = nextRaw.roundToInt().coerceIn(0, list.lastIndex)
                    if (nearest != lastDetentIdx) {
                        lastDetentIdx = nearest
                        audio.playFilterClick()
                        latestOnSelect(list[nearest])
                    }
                }
            }
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val pos = animPos.value
            val cx = size.width * 0.5f
            val radius = size.width * 0.52f
            val knurlH = size.height * 0.41f
            val scaleH = size.height - knurlH

            // 1) Upper smoked black-titanium / dark-gunmetal 66-flute CNC micro-knurling
            drawRect(Color(0xFF14161A), topLeft = Offset.Zero, size = Size(size.width, knurlH))
            val ribCount = 66
            val phaseFrac = (pos * 9f) % 1f
            for (i in -2..(ribCount + 2)) {
                val u = (i - phaseFrac) / ribCount
                val theta = (u - 0.5f) * PI.toFloat()
                if (abs(theta) >= PI.toFloat() * 0.49f) continue
                val x = cx + sin(theta) * radius
                val nextTheta = ((u + 1f / ribCount) - 0.5f) * PI.toFloat()
                val ribW = abs(sin(nextTheta) - sin(theta)) * radius
                val cosShade = cos(theta).coerceIn(0f, 1f)
                val crown = 0.14f + 0.25f * cosShade.pow(0.84f)
                val valley = 0.05f + 0.08f * cosShade.pow(0.90f)
                drawRect(Color(crown * 0.96f, crown * 0.99f, (crown * 1.05f).coerceAtMost(1f), 1f), topLeft = Offset(x - ribW * 0.46f, 0f), size = Size(ribW * 0.52f, knurlH))
                drawRect(Color(valley * 0.95f, valley * 0.98f, (valley * 1.04f).coerceAtMost(1f), 1f), topLeft = Offset(x + ribW * 0.06f, 0f), size = Size(ribW * 0.48f, knurlH))
            }
            drawRect(
                brush = Brush.verticalGradient(
                    listOf(Color.Black.copy(alpha = 0.42f), Color.White.copy(alpha = 0.08f), Color.Black.copy(alpha = 0.44f)),
                    startY = 0f, endY = knurlH
                ),
                topLeft = Offset.Zero, size = Size(size.width, knurlH)
            )

            // 2) Lower satin black-chrome engraved scale band
            drawRect(
                brush = Brush.horizontalGradient(
                    0.00f to Color(0xFF08090B),
                    0.18f to Color(0xFF222429),
                    0.50f to Color(0xFF3C3F46),
                    0.82f to Color(0xFF222429),
                    1.00f to Color(0xFF08090B)
                ),
                topLeft = Offset(0f, knurlH), size = Size(size.width, scaleH)
            )
            drawRect(
                brush = Brush.verticalGradient(
                    listOf(Color.Black.copy(alpha = 0.55f), Color.White.copy(alpha = 0.08f), Color.Black.copy(alpha = 0.45f)),
                    startY = knurlH, endY = size.height
                ),
                topLeft = Offset(0f, knurlH), size = Size(size.width, scaleH)
            )

            drawRect(Color.Black.copy(alpha = 0.95f), topLeft = Offset(0f, knurlH - 0.8.dp.toPx()), size = Size(size.width, 1.8.dp.toPx()))
            drawRect(Color.White.copy(alpha = 0.20f), topLeft = Offset(0f, knurlH + 1.dp.toPx()), size = Size(size.width, 0.55.dp.toPx()))

            // Fixed crimson downward triangle index pointer
            val triTop = knurlH + 1.5.dp.toPx()
            val tri = Path().apply {
                moveTo(cx, triTop + 4.4.dp.toPx())
                lineTo(cx - 3.6.dp.toPx(), triTop)
                lineTo(cx + 3.6.dp.toPx(), triTop)
                close()
            }
            drawPath(tri, PlataMaterialColors.CrimsonAccent)

            val radPerStop = if (safeStops.size <= 3) 0.54f else 0.42f
            drawIntoCanvas { canvas ->
                safeStops.forEachIndexed { idx, stop ->
                    val dTheta = (idx - pos) * radPerStop
                    if (abs(dTheta) >= PI.toFloat() * 0.45f) return@forEachIndexed
                    val x = cx + sin(dTheta) * radius
                    val cosA = cos(dTheta).coerceIn(0f, 1f)
                    val isActive = abs(idx - pos) < 0.35f
                    val txt = if (isActive) stop.fullLabel else stop.shortLabel
                    val alpha = cosA.pow(1.25f) * (if (isActive) 0.98f else 0.66f)
                    textPaint.textSize = (if (isActive) 12.6.sp else 10.6.sp).toPx()
                    textPaint.isFakeBoldText = isActive
                    val baseline = knurlH + scaleH * 0.39f - (textPaint.ascent() + textPaint.descent()) * 0.5f
                    // Subtle recessed laser-engraved shadow directly above text
                    textPaint.color = Color.Black.copy(alpha = alpha * 0.85f).toArgb()
                    canvas.nativeCanvas.drawText(txt, x, baseline - 0.7.dp.toPx(), textPaint)
                    textPaint.color = Color.White.copy(alpha = alpha).toArgb()
                    canvas.nativeCanvas.drawText(txt, x, baseline, textPaint)
                }
            }

            drawRect(
                brush = Brush.horizontalGradient(
                    0.00f to Color.Black.copy(alpha = 0.88f),
                    0.14f to Color.Black.copy(alpha = 0.24f),
                    0.34f to Color.Transparent,
                    0.66f to Color.Transparent,
                    0.86f to Color.Black.copy(alpha = 0.24f),
                    1.00f to Color.Black.copy(alpha = 0.88f)
                )
            )

            // Dedicated German crimson enamel red dot strictly beneath NATIVE physical hardware lenses
            // Drawn vivid above cylindrical edge vignette so native stops (`13`, `24`, `72`) pop cleanly
            safeStops.forEachIndexed { idx, stop ->
                if (!stop.isNativeOptical) return@forEachIndexed
                val dTheta = (idx - pos) * radPerStop
                if (abs(dTheta) >= PI.toFloat() * 0.45f) return@forEachIndexed
                val x = cx + sin(dTheta) * radius
                val cosA = cos(dTheta).coerceIn(0f, 1f)
                val isActive = abs(idx - pos) < 0.35f
                val dotY = knurlH + scaleH * 0.80f
                val dotR = (if (isActive) 2.4.dp else 2.1.dp).toPx()
                drawCircle(Color.Black.copy(alpha = 0.88f * cosA), radius = dotR + 0.9.dp.toPx(), center = Offset(x, dotY))
                drawCircle(
                    Color(0xFFE02630).copy(alpha = cosA.coerceAtLeast(0.55f) * (if (isActive) 1f else 0.92f)),
                    radius = dotR,
                    center = Offset(x, dotY)
                )
            }
        }
    }
}

/**
 * v2.8.0 Left-Edge Exposed Half-Moon Physical Shutter Speed Priority (Tv) Dial
 * (`1/1000 · 1/250 · A · 1/15 · 1/4`) paired with a compact, delicate machined recessed real-time
 * shutter readout window right beside `A` (strictly proportioned so center 96dp shutter stays dead-center).
 */
@Composable
fun HalfMoonShutterDial(
    activeMode: com.plata.darkroom.model.ShutterSpeedMode,
    audio: PlataAudioHaptics,
    onSelectMode: (com.plata.darkroom.model.ShutterSpeedMode) -> Unit,
    modifier: Modifier = Modifier,
    liveShutterLabel: String = "1/125s"
) {
    val stops = com.plata.darkroom.model.ShutterSpeedMode.entries
    val targetIdx = stops.indexOf(activeMode).coerceAtLeast(0)
    val animIdx = remember { Animatable(targetIdx.toFloat()) }
    val scope = rememberCoroutineScope()
    var isDragging by remember { mutableStateOf(false) }
    var lastDetent by remember { mutableIntStateOf(targetIdx) }
    val latestOnSelect by rememberUpdatedState(onSelectMode)

    LaunchedEffect(targetIdx) {
        if (!isDragging) {
            lastDetent = targetIdx
            animIdx.animateTo(targetIdx.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f))
        }
    }

    val textPaint = remember {
        android.graphics.Paint().apply {
            isAntiAlias = true
            textAlign = android.graphics.Paint.Align.CENTER
            typeface = android.graphics.Typeface.MONOSPACE
        }
    }
    val readoutText = if (activeMode == com.plata.darkroom.model.ShutterSpeedMode.AUTO) {
        liveShutterLabel
    } else {
        "${activeMode.code}s"
    }

    Box(
        modifier = modifier.size(width = 78.dp, height = 138.dp)
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .pointerInput(Unit) {
                    detectTapGestures { tap ->
                        val cur = animIdx.value.roundToInt().coerceIn(0, stops.lastIndex)
                        val next = if (tap.y < size.height * 0.5f) (cur - 1).coerceAtLeast(0) else (cur + 1).coerceAtMost(stops.lastIndex)
                        if (next != cur) {
                            lastDetent = next
                            audio.playSwitchSnap()
                            latestOnSelect(stops[next])
                        }
                        scope.launch { animIdx.animateTo(next.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                    }
                }
                .pointerInput(Unit) {
                    detectVerticalDragGestures(
                        onDragStart = { isDragging = true },
                        onDragEnd = {
                            isDragging = false
                            val nearest = animIdx.value.roundToInt().coerceIn(0, stops.lastIndex)
                            if (nearest != lastDetent) {
                                lastDetent = nearest
                                latestOnSelect(stops[nearest])
                            }
                            scope.launch { animIdx.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                        },
                        onDragCancel = {
                            isDragging = false
                            val nearest = animIdx.value.roundToInt().coerceIn(0, stops.lastIndex)
                            scope.launch { animIdx.animateTo(nearest.toFloat(), spring(dampingRatio = 0.78f, stiffness = 480f)) }
                        }
                    ) { change, dragAmount ->
                        change.consume()
                        val nextRaw = (animIdx.value - dragAmount / 28.dp.toPx()).coerceIn(-0.2f, stops.lastIndex + 0.2f)
                        scope.launch { animIdx.snapTo(nextRaw) }
                        val nearest = nextRaw.roundToInt().coerceIn(0, stops.lastIndex)
                        if (nearest != lastDetent) {
                            lastDetent = nearest
                            audio.playSwitchSnap()
                            latestOnSelect(stops[nearest])
                        }
                    }
                }
        ) {
            Canvas(modifier = Modifier.fillMaxSize()) {
                val pivot = Offset(-size.width * 0.08f, size.height * 0.5f)
                val outerR = size.height * 0.49f
                val gearR = outerR - 4.dp.toPx()
                val faceR = gearR - 6.5.dp.toPx()
                val continuous = animIdx.value

                drawCircle(Color(0xFF0A0B0D), radius = outerR, center = pivot)
                drawCircle(
                    brush = Brush.linearGradient(
                        listOf(Color.White.copy(alpha = 0.28f), Color.Black.copy(alpha = 0.9f)),
                        start = Offset(size.width, 0f), end = Offset(0f, size.height)
                    ),
                    radius = outerR, center = pivot, style = Stroke(1.4.dp.toPx())
                )
                drawCircle(
                    brush = Brush.linearGradient(
                        listOf(Color(0xFFDBDEE4), Color(0xFF84878F), Color(0xFF474A51), Color(0xFFB8BBC2)),
                        start = Offset.Zero, end = Offset(size.width, size.height)
                    ),
                    radius = gearR, center = pivot
                )
                val teeth = 56
                val rotRad = continuous * 0.46f
                for (i in 0 until teeth) {
                    val a = (i.toFloat() / teeth) * 2f * PI.toFloat() + rotRad
                    if (cos(a) <= -0.2f) continue
                    val p0 = Offset(pivot.x + cos(a) * (faceR + 0.5.dp.toPx()), pivot.y + sin(a) * (faceR + 0.5.dp.toPx()))
                    val p1 = Offset(pivot.x + cos(a) * gearR, pivot.y + sin(a) * gearR)
                    drawLine(Color.Black.copy(alpha = 0.58f), p0, p1, 1.15.dp.toPx())
                }
                drawCircle(
                    brush = Brush.radialGradient(
                        listOf(Color(0xFF2B2D33), Color(0xFF141518)),
                        center = Offset(pivot.x + faceR * 0.35f, pivot.y - faceR * 0.2f),
                        radius = faceR
                    ),
                    radius = faceR, center = pivot
                )
                drawCircle(Color.White.copy(alpha = 0.18f), radius = faceR, center = pivot, style = Stroke(0.75.dp.toPx()))

                val hubR = faceR * 0.35f
                drawCircle(
                    brush = Brush.linearGradient(
                        listOf(Color(0xFFE6E8EC), Color(0xFF9EA2AA), Color(0xFF6B6E75), Color(0xFFC8CBD2)),
                        start = Offset(pivot.x - hubR, pivot.y - hubR),
                        end = Offset(pivot.x + hubR, pivot.y + hubR)
                    ),
                    radius = hubR, center = pivot
                )
                drawCircle(Color.Black.copy(alpha = 0.75f), radius = hubR, center = pivot, style = Stroke(1.dp.toPx()))

                val radPerItem = 0.48f
                val labelR = faceR * 0.69f
                drawIntoCanvas { canvas ->
                    stops.forEachIndexed { idx, stop ->
                        val delta = idx - continuous
                        val angle = delta * radPerItem
                        if (abs(angle) >= 1.28f) return@forEachIndexed
                        val lx = pivot.x + cos(angle) * labelR
                        val ly = pivot.y + sin(angle) * labelR
                        val isActive = abs(delta) < 0.42f
                        val isAuto = (stop == com.plata.darkroom.model.ShutterSpeedMode.AUTO)
                        val alpha = cos(angle * 1.04f).coerceIn(0.26f, 1f)
                        val fg = if (isAuto) {
                            PlataMaterialColors.CrimsonReadout.copy(alpha = if (isActive) 1f else alpha * 0.85f)
                        } else {
                            if (isActive) Color.White else Color(0xFFC8CBD2).copy(alpha = alpha)
                        }
                        textPaint.textSize = (if (isAuto) (if (isActive) 14.sp else 12.sp) else (if (isActive) 11.2.sp else 9.4.sp)).toPx()
                        textPaint.isFakeBoldText = isActive || isAuto
                        textPaint.color = fg.toArgb()
                        val baseline = ly - (textPaint.ascent() + textPaint.descent()) * 0.5f
                        canvas.nativeCanvas.drawText(stop.code, lx, baseline, textPaint)
                    }
                }

                drawLine(
                    color = if (activeMode == com.plata.darkroom.model.ShutterSpeedMode.AUTO) Color.White.copy(alpha = 0.95f) else PlataMaterialColors.CrimsonAccent,
                    start = Offset(pivot.x + outerR + 1.5.dp.toPx(), pivot.y),
                    end = Offset(pivot.x + outerR + 7.5.dp.toPx(), pivot.y),
                    strokeWidth = 1.8.dp.toPx()
                )
            }
        }

        // Compact recessed machined live shutter readout window at UPPER-RIGHT shoulder (1:30, zero thumb occlusion!)
        // Exact mirror twin of HalfMoonEVDial's upper-left EV window.
        Box(
            modifier = Modifier
                .align(Alignment.TopStart)
                .offset(x = 68.dp, y = 4.dp)
                .size(width = 48.dp, height = 19.dp)
                .clip(RoundedCornerShape(4.5.dp))
                .background(Brush.verticalGradient(listOf(Color(0xFF08090B), Color(0xFF141518), Color(0xFF0C0D10))))
                .border(
                    0.9.dp,
                    Brush.linearGradient(listOf(Color.White.copy(alpha = 0.32f), Color(0xFF474A51), Color.White.copy(alpha = 0.18f))),
                    RoundedCornerShape(4.5.dp)
                ),
            contentAlignment = Alignment.Center
        ) {
            Text(
                text = readoutText,
                color = Color(0xFFE0E2E6),
                fontSize = 8.6.sp,
                fontWeight = FontWeight.SemiBold,
                fontFamily = FontFamily.Monospace,
                maxLines = 1,
                softWrap = false
            )
        }
    }
}

/**
 * Asymmetrical Bottom-Left Pure Single `54×54dp` B&W Negative Thumbnail Pocket (Zero Mistap):
 * Tap -> Print & Share Room (preview photo first, then 1-tap into Darkroom);
 * Long-Press -> Pro shortcut straight to Silver-Gelatin Darkroom.
 */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
fun UnifiedPrintLabSwitch(
    currentNegative: Bitmap?,
    negativeCount: Int,
    pulseActive: Boolean,
    audio: PlataAudioHaptics,
    onOpenPrintRoom: () -> Unit,
    onOpenDarkroom: () -> Unit,
    modifier: Modifier = Modifier,
    outerSize: Dp = 55.dp
) {
    val bwFilter = remember { ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(0f) }) }
    val interaction = remember { MutableInteractionSource() }
    val printSwitchDesc = tr("轻点进入出片分享台，长按直达银盐暗房")
    val openPrintLabel = tr("进入出片分享台")
    val openDarkroomLabel = tr("进入银盐暗房")
    val outerCorner = if (outerSize < 48.dp) 8.5.dp else 10.dp
    val innerCorner = if (outerSize < 48.dp) 6.dp else 7.dp

    Box(
        modifier = modifier
            .size(outerSize)
            .machinedPressFeedback(interaction, pressedScale = 0.95f, pressTravelDp = 1.dp)
            .shadow(if (pulseActive) 6.dp else 3.dp, RoundedCornerShape(outerCorner))
            .cncRecessedWell(
                cornerRadius = outerCorner,
                strokeColor = if (pulseActive) PlataMaterialColors.CrimsonAccent.copy(alpha = 0.92f) else Color.White.copy(alpha = 0.16f)
            )
            .semantics(mergeDescendants = true) {
                contentDescription = printSwitchDesc
                role = Role.Button
            }
            .combinedClickable(
                interactionSource = interaction,
                indication = null,
                role = Role.Button,
                onClickLabel = openPrintLabel,
                onLongClickLabel = openDarkroomLabel,
                onClick = {
                    audio.playFilterClick()
                    onOpenPrintRoom()
                },
                onLongClick = {
                    audio.playSwitchSnap()
                    onOpenDarkroom()
                }
            )
            .padding(3.5.dp),
        contentAlignment = Alignment.Center
    ) {
        if (currentNegative != null && !currentNegative.isRecycled) {
            Image(
                bitmap = currentNegative.asImageBitmap(),
                contentDescription = null,
                contentScale = ContentScale.Crop,
                colorFilter = bwFilter,
                modifier = Modifier
                    .fillMaxSize()
                    .clip(RoundedCornerShape(innerCorner))
            )
        } else {
            Text(
                text = "${negativeCount.coerceAtLeast(1)}",
                color = PlataMaterialColors.DimEngraving,
                fontSize = 11.sp,
                fontFamily = FontFamily.Monospace
            )
        }
        Box(
            modifier = Modifier
                .clip(RoundedCornerShape(3.5.dp))
                .background(if (pulseActive) PlataMaterialColors.CrimsonAccent else Color.Black.copy(alpha = 0.68f))
                .border(0.6.dp, Color.White.copy(alpha = if (pulseActive) 0.55f else 0.24f), RoundedCornerShape(3.5.dp))
                .padding(horizontal = 5.dp, vertical = 1.5.dp)
        ) {
            Text(
                text = "PRINT",
                color = Color.White,
                fontSize = 7.6.sp,
                fontWeight = FontWeight.Bold,
                fontFamily = FontFamily.Monospace,
                letterSpacing = 0.7.sp,
                maxLines = 1
            )
        }
    }
}

// MARK: - v2.9.0 Brushed Silver-Chrome Waistband, Selfie Flip Button & Knurled Hardware Toggle Switches

@Composable
fun MachinedSlottedScrew(
    diameter: Dp = 9.dp,
    angleDegrees: Float = -32f,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(diameter)) {
        val r = size.minDimension * 0.5f
        drawCircle(
            brush = Brush.linearGradient(listOf(Color(0xFF6B6D73), Color(0xFFD6D8DC), Color(0xFF84878E))),
            radius = r
        )
        drawCircle(color = Color.Black.copy(alpha = 0.65f), radius = r, style = Stroke(0.7.dp.toPx()))
        val rad = angleDegrees * PI.toFloat() / 180f
        val half = r * 0.68f
        val dx = cos(rad) * half
        val dy = sin(rad) * half
        drawLine(
            color = Color.Black.copy(alpha = 0.75f),
            start = Offset(center.x - dx, center.y - dy),
            end = Offset(center.x + dx, center.y + dy),
            strokeWidth = 1.0.dp.toPx()
        )
    }
}

@Composable
fun BrushedSilverWaistbandKey(
    isActive: Boolean,
    showCrimsonDot: Boolean = false,
    width: Dp = 42.dp,
    modifier: Modifier = Modifier,
    content: @Composable BoxScope.() -> Unit
) {
    Box(
        modifier = modifier
            .size(width = width, height = 38.dp)
            .shadow(1.5.dp, RoundedCornerShape(7.5.dp))
            .clip(RoundedCornerShape(7.5.dp))
            .background(Color(0xFF282A2E))
            .border(0.6.dp, Color.White.copy(alpha = 0.45f), RoundedCornerShape(7.5.dp))
            .padding(2.dp)
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .clip(RoundedCornerShape(6.dp))
                .background(
                    Brush.linearGradient(
                        if (isActive) listOf(Color(0xFFB3B6BC), Color(0xFFD6D8DC), Color(0xFFC2C5CA))
                        else listOf(Color(0xFFE6E8EC), Color(0xFFC7CACE), Color(0xFFB5B8BE))
                    )
                )
                .border(
                    0.85.dp,
                    Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.85f), Color.Black.copy(alpha = 0.42f))),
                    RoundedCornerShape(6.dp)
                ),
            contentAlignment = Alignment.Center,
            content = content
        )
        if (showCrimsonDot) {
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(top = 3.5.dp, end = 3.5.dp)
                    .size(4.5.dp)
                    .clip(CircleShape)
                    .background(PlataMaterialColors.CrimsonAccent)
            )
        }
    }
}

@Composable
fun BrushedSilverAFMFSlider(
    isManualFocus: Boolean,
    onToggle: () -> Unit,
    modifier: Modifier = Modifier
) {
    val darkInk = Color(0xFF141518)
    Column(
        modifier = modifier.clickable(onClick = onToggle),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(2.5.dp)
    ) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                Box(
                    modifier = Modifier
                        .size(4.5.dp)
                        .clip(CircleShape)
                        .background(if (!isManualFocus) PlataMaterialColors.CrimsonAccent else Color.Black.copy(alpha = 0.20f))
                )
                Text("AF", color = if (!isManualFocus) darkInk else darkInk.copy(alpha = 0.45f), fontSize = 8.5.sp, fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace)
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                Text("MF", color = if (isManualFocus) darkInk else darkInk.copy(alpha = 0.45f), fontSize = 8.5.sp, fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace)
                Box(
                    modifier = Modifier
                        .size(4.5.dp)
                        .clip(CircleShape)
                        .background(if (isManualFocus) PlataMaterialColors.CrimsonAccent else Color.Black.copy(alpha = 0.20f))
                )
            }
        }
        Box(
            modifier = Modifier
                .size(width = 66.dp, height = 19.dp)
                .clip(RoundedCornerShape(50))
                .background(Brush.verticalGradient(listOf(Color(0xFF3D3F44), Color(0xFF6B6E75), Color(0xFF8F9299))))
                .border(0.85.dp, Color.Black.copy(alpha = 0.55f), RoundedCornerShape(50))
                .padding(1.8.dp),
            contentAlignment = if (isManualFocus) Alignment.CenterEnd else Alignment.CenterStart
        ) {
            Box(
                modifier = Modifier
                    .size(width = 28.dp, height = 15.dp)
                    .shadow(1.5.dp, RoundedCornerShape(50))
                    .clip(RoundedCornerShape(50))
                    .background(Brush.verticalGradient(listOf(Color(0xFFEBECEF), Color(0xFFB8BBC0), Color(0xFF94979E))))
                    .border(0.65.dp, Color.Black.copy(alpha = 0.45f), RoundedCornerShape(50)),
                contentAlignment = Alignment.Center
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                    repeat(4) {
                        Box(modifier = Modifier.size(width = 0.8.dp, height = 9.dp).background(Color.Black.copy(alpha = 0.32f)))
                    }
                }
            }
        }
    }
}

@Composable
fun CameraSelfieFlipIcon(
    tint: Color,
    size: Dp = 19.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val sw = 1.45.dp.toPx()
        val w = this.size.width
        val h = this.size.height
        val bodyTop = h * 0.28f
        val bodyH = h * 0.58f
        val bodyRect = androidx.compose.ui.geometry.Rect(w * 0.08f, bodyTop, w * 0.92f, bodyTop + bodyH)
        drawRoundRect(
            color = tint,
            topLeft = Offset(bodyRect.left, bodyRect.top),
            size = Size(bodyRect.width, bodyRect.height),
            cornerRadius = CornerRadius(2.8.dp.toPx(), 2.8.dp.toPx()),
            style = Stroke(sw)
        )
        val hump = Path().apply {
            moveTo(w * 0.30f, bodyTop)
            lineTo(w * 0.37f, h * 0.14f)
            lineTo(w * 0.63f, h * 0.14f)
            lineTo(w * 0.70f, bodyTop)
        }
        drawPath(hump, color = tint, style = Stroke(sw, join = androidx.compose.ui.graphics.StrokeJoin.Round, cap = StrokeCap.Round))
        val cx = w * 0.50f
        val cy = bodyTop + bodyH * 0.52f
        val r = bodyH * 0.27f
        drawArc(
            color = tint,
            startAngle = -155f,
            sweepAngle = 125f,
            useCenter = false,
            topLeft = Offset(cx - r, cy - r),
            size = Size(r * 2f, r * 2f),
            style = Stroke(1.3.dp.toPx(), cap = StrokeCap.Round)
        )
        drawArc(
            color = tint,
            startAngle = 25f,
            sweepAngle = 125f,
            useCenter = false,
            topLeft = Offset(cx - r, cy - r),
            size = Size(r * 2f, r * 2f),
            style = Stroke(1.3.dp.toPx(), cap = StrokeCap.Round)
        )
    }
}

@Composable
fun CameraSelfieFlipButton(
    isFrontCamera: Boolean,
    audio: PlataAudioHaptics,
    onTap: () -> Unit,
    modifier: Modifier = Modifier
) {
    val interaction = remember { MutableInteractionSource() }
    Box(
        modifier = modifier
            .size(52.dp)
            .machinedPressFeedback(interaction, pressedScale = 0.93f, pressTravelDp = 0.8.dp)
            .shadow(3.5.dp, CircleShape)
            .clip(CircleShape)
            .background(Brush.linearGradient(listOf(Color(0xFF0D0E10), Color(0xFF282A2F))))
            .border(
                width = if (isFrontCamera) 1.2.dp else 0.85.dp,
                color = if (isFrontCamera) PlataMaterialColors.CrimsonAccent.copy(alpha = 0.85f) else Color.White.copy(alpha = 0.18f),
                shape = CircleShape
            )
            .clickable(interactionSource = interaction, indication = null) {
                audio.playSwitchSnap()
                onTap()
            },
        contentAlignment = Alignment.Center
    ) {
        Box(
            modifier = Modifier
                .size(41.dp)
                .clip(CircleShape)
                .background(
                    Brush.sweepGradient(
                        listOf(Color(0xFF383A40), Color(0xFF5C5F66), Color(0xFF2E3035), Color(0xFF575A61), Color(0xFF33353B), Color(0xFF5C5F66), Color(0xFF383A40))
                    )
                )
                .border(
                    0.9.dp,
                    Brush.linearGradient(listOf(Color.White.copy(alpha = 0.42f), Color.Black.copy(alpha = 0.82f))),
                    CircleShape
                ),
            contentAlignment = Alignment.Center
        ) {
            Canvas(modifier = Modifier.size(21.dp)) {
                val tint = if (isFrontCamera) PlataMaterialColors.CrimsonReadout else Color(0xFFE6E8EC)
                val sw = 1.45.dp.toPx()
                val w = size.width
                val h = size.height
                // Crisp machined camera body outline
                val bodyTop = h * 0.28f
                val bodyH = h * 0.58f
                val bodyRect = androidx.compose.ui.geometry.Rect(w * 0.08f, bodyTop, w * 0.92f, bodyTop + bodyH)
                drawRoundRect(
                    color = tint,
                    topLeft = Offset(bodyRect.left, bodyRect.top),
                    size = Size(bodyRect.width, bodyRect.height),
                    cornerRadius = CornerRadius(2.8.dp.toPx(), 2.8.dp.toPx()),
                    style = Stroke(sw)
                )
                // Top viewfinder prism hump
                val hump = Path().apply {
                    moveTo(w * 0.30f, bodyTop)
                    lineTo(w * 0.37f, h * 0.14f)
                    lineTo(w * 0.63f, h * 0.14f)
                    lineTo(w * 0.70f, bodyTop)
                }
                drawPath(hump, color = tint, style = Stroke(sw, join = androidx.compose.ui.graphics.StrokeJoin.Round, cap = StrokeCap.Round))
                // Dual counter-rotating flip arrows inside lens circle
                val cx = w * 0.50f
                val cy = bodyTop + bodyH * 0.52f
                val r = bodyH * 0.27f
                drawArc(
                    color = tint,
                    startAngle = -155f,
                    sweepAngle = 125f,
                    useCenter = false,
                    topLeft = Offset(cx - r, cy - r),
                    size = Size(r * 2f, r * 2f),
                    style = Stroke(1.3.dp.toPx(), cap = StrokeCap.Round)
                )
                drawArc(
                    color = tint,
                    startAngle = 25f,
                    sweepAngle = 125f,
                    useCenter = false,
                    topLeft = Offset(cx - r, cy - r),
                    size = Size(r * 2f, r * 2f),
                    style = Stroke(1.3.dp.toPx(), cap = StrokeCap.Round)
                )
            }
        }
    }
}

@Composable
fun MachinedKnurledToggleSwitch(
    isOn: Boolean,
    onToggle: (Boolean) -> Unit,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .size(width = 52.dp, height = 27.dp)
            .clip(RoundedCornerShape(50))
            .background(Brush.verticalGradient(listOf(Color(0xFF0F1012), Color(0xFF24262A), Color(0xFF1A1C20))))
            .border(
                0.9.dp,
                Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.92f), Color.White.copy(alpha = 0.24f))),
                RoundedCornerShape(50)
            )
            .clickable { onToggle(!isOn) }
            .padding(horizontal = 2.5.dp),
        contentAlignment = Alignment.Center
    ) {
        Box(
            modifier = Modifier
                .align(Alignment.CenterStart)
                .padding(start = 6.dp)
                .size(6.5.dp)
                .clip(CircleShape)
                .background(if (isOn) PlataMaterialColors.CrimsonAccent else Color(0xFF3D3F44))
        )
        Box(
            modifier = Modifier
                .align(if (isOn) Alignment.CenterEnd else Alignment.CenterStart)
                .size(22.dp)
                .shadow(2.dp, CircleShape)
                .clip(CircleShape)
                .background(Brush.linearGradient(listOf(Color(0xFFEBECEF), Color(0xFFAEB1B8), Color(0xFF7A7D85))))
                .border(0.9.dp, Brush.linearGradient(listOf(Color.White.copy(alpha = 0.85f), Color.Black.copy(alpha = 0.65f))), CircleShape)
        ) {
            Canvas(modifier = Modifier.fillMaxSize().padding(2.5.dp)) {
                val step = 3.2.dp.toPx()
                var x = -size.height
                while (x < size.width + size.height) {
                    drawLine(Color.Black.copy(alpha = 0.24f), Offset(x, 0f), Offset(x + size.height, size.height), 0.55.dp.toPx())
                    drawLine(Color.Black.copy(alpha = 0.24f), Offset(x + size.height, 0f), Offset(x, size.height), 0.55.dp.toPx())
                    x += step
                }
            }
        }
    }
}
