package com.plata.darkroom.ui.components

import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import android.opengl.GLSurfaceView
import android.os.Handler
import android.os.Looper
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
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
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.SensitometryMath
import com.plata.darkroom.ui.theme.PlataColors
import kotlin.math.abs
import kotlin.math.pow
import kotlin.math.roundToInt

@Composable
fun PlataGLViewport(
    bitmap: Bitmap?,
    params: DarkroomParams,
    useExternalCamera: Boolean,
    modifier: Modifier = Modifier,
    onSurfaceTextureReady: ((SurfaceTexture) -> Unit)? = null,
    onSurfaceTextureDestroyed: (() -> Unit)? = null,
    onRendererCreated: ((PlataGLRenderer) -> Unit)? = null,
    onGpuRendererDetected: ((String) -> Unit)? = null
) {
    val appContext = androidx.compose.ui.platform.LocalContext.current.applicationContext
    val mainHandler = remember { Handler(Looper.getMainLooper()) }
    val lifecycleOwner = LocalLifecycleOwner.current
    val renderer = remember {
        PlataGLRenderer(
            appContext = appContext,
            onSurfaceTextureReady = onSurfaceTextureReady?.let { cb ->
                { st -> mainHandler.post { cb(st) } }
            },
            onGpuRendererDetected = onGpuRendererDetected?.let { cb ->
                { name -> mainHandler.post { cb(name) } }
            }
        ).also { onRendererCreated?.invoke(it) }
    }
    var glViewRef by remember { mutableStateOf<GLSurfaceView?>(null) }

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
            onSurfaceTextureDestroyed?.invoke()
            glViewRef?.onPause()
            renderer.release()
        }
    }

    AndroidView(
        modifier = modifier,
        factory = { ctx ->
            GLSurfaceView(ctx).apply {
                setEGLContextClientVersion(3)
                setRenderer(renderer)
                renderMode = if (useExternalCamera) {
                    GLSurfaceView.RENDERMODE_CONTINUOUSLY
                } else {
                    GLSurfaceView.RENDERMODE_WHEN_DIRTY
                }
                glViewRef = this
            }
        },
        update = { view ->
            renderer.useExternalCamera = useExternalCamera
            renderer.updateParams(params)
            if (!useExternalCamera) {
                renderer.setBitmap(bitmap)
            }
            val desiredMode = if (useExternalCamera) {
                GLSurfaceView.RENDERMODE_CONTINUOUSLY
            } else {
                GLSurfaceView.RENDERMODE_WHEN_DIRTY
            }
            if (view.renderMode != desiredMode) {
                view.renderMode = desiredMode
            }
            if (desiredMode == GLSurfaceView.RENDERMODE_WHEN_DIRTY) {
                view.requestRender()
            }
        }
    )
}

@Composable
fun DiamondKnurledRoller(
    scrollOffset: Float = 0f,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier) {
        drawRect(
            brush = Brush.verticalGradient(
                listOf(Color(0xFF1F2024), Color(0xFF6B6E76), Color(0xFF32343B), Color(0xFF141518))
            )
        )
        val step = 6.dp.toPx()
        val shift = ((scrollOffset % step) + step) % step
        var x = -size.height + shift
        while (x < size.width + size.height) {
            drawLine(
                color = Color.White.copy(alpha = 0.30f),
                start = Offset(x, 0f),
                end = Offset(x + size.height, size.height),
                strokeWidth = 1.dp.toPx()
            )
            drawLine(
                color = Color.Black.copy(alpha = 0.58f),
                start = Offset(x + size.height, 0f),
                end = Offset(x, size.height),
                strokeWidth = 1.1.dp.toPx()
            )
            x += step
        }
    }
}

@Composable
fun OpticalGlassLensBead(
    filter: OpticalColorFilter,
    diameter: Dp = 20.dp
) {
    Box(
        modifier = Modifier
            .size(diameter)
            .clip(CircleShape)
            .background(
                Brush.radialGradient(
                    colors = listOf(
                        filter.glassTint.copy(alpha = 0.96f),
                        filter.glassTint.copy(alpha = 0.68f),
                        Color(0xFF0A0B0E)
                    )
                )
            )
            .border(1.dp, Color.White.copy(alpha = 0.38f), CircleShape)
    ) {
        Box(
            modifier = Modifier
                .align(Alignment.TopStart)
                .padding(top = diameter * 0.16f, start = diameter * 0.18f)
                .size(diameter * 0.28f)
                .clip(CircleShape)
                .background(Color.White.copy(alpha = 0.55f))
        )
    }
}

@Composable
fun LatheTurnedShutterButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .size(88.dp)
            .clip(CircleShape)
            .background(Color(0xFF070709))
            .border(1.5.dp, Color.White.copy(alpha = 0.18f), CircleShape)
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Canvas(modifier = Modifier.size(80.dp)) {
            val r = size.minDimension / 2f
            drawCircle(
                brush = Brush.linearGradient(
                    colors = listOf(Color(0xFFF0F0F2), Color(0xFF7B7D85), Color(0xFFDADCE0)),
                    start = Offset(0f, 0f),
                    end = Offset(size.width, size.height)
                ),
                radius = r
            )
            // Concentric lathe-turned micro grooves
            for (i in 1..6) {
                drawCircle(
                    color = Color.Black.copy(alpha = if (i % 2 == 0) 0.14f else 0.08f),
                    radius = r * (1f - i * 0.11f),
                    style = Stroke(width = 0.8.dp.toPx())
                )
            }
            // Inner recessed satin silver plunger
            drawCircle(
                brush = Brush.linearGradient(
                    colors = listOf(Color(0xFFCFD1D8), Color(0xFF8C8E96)),
                    start = Offset(0f, 0f),
                    end = Offset(size.width, size.height)
                ),
                radius = r * 0.66f
            )
            // Single concave German crimson pilot dimple (#C8232C)
            drawCircle(
                brush = Brush.radialGradient(
                    colors = listOf(PlataColors.MechanicalRedGlow, PlataColors.MechanicalRed, PlataColors.MechanicalRedDark),
                    center = Offset(center.x - r * 0.04f, center.y - r * 0.04f),
                    radius = r * 0.22f
                ),
                radius = r * 0.19f
            )
        }
    }
}

@Composable
fun EnlargerHeadAssembly(
    isExposing: Boolean,
    zoom: Float,
    onBackToCamera: () -> Unit,
    onPickFromGallery: () -> Unit
) {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(98.dp)
            .background(Color.Black)
    ) {
        // Volumetric projection light cone onto easel
        Canvas(
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .width(240.dp)
                .height(34.dp)
        ) {
            val cone = Path().apply {
                moveTo(size.width * 0.30f, 0f)
                lineTo(size.width * 0.70f, 0f)
                lineTo(size.width, size.height)
                lineTo(0f, size.height)
                close()
            }
            val alpha = if (isExposing) 0.62f else 0.22f
            drawPath(
                path = cone,
                brush = Brush.verticalGradient(
                    listOf(Color.White.copy(alpha = alpha), Color.Transparent)
                )
            )
        }

        // Sculpted Column Enlarger Head + 35mm Carrier + 6-Fold Bellows + Right Focus Rod + Glowing Halo Ring
        Box(
            modifier = Modifier.align(Alignment.TopCenter),
            contentAlignment = Alignment.TopCenter
        ) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Box(
                    modifier = Modifier
                        .width(108.dp)
                        .height(18.dp)
                        .clip(RoundedCornerShape(bottomStart = 3.dp, bottomEnd = 3.dp))
                        .background(
                            Brush.horizontalGradient(
                                listOf(Color(0xFF16171B), Color(0xFF3E4048), Color(0xFF1C1D22), Color(0xFF0E0F12))
                            )
                        )
                )
                Box(
                    modifier = Modifier
                        .width(114.dp)
                        .height(15.dp)
                        .clip(RoundedCornerShape(2.5.dp))
                        .background(
                            Brush.horizontalGradient(
                                listOf(Color(0xFF6B6D74), Color(0xFFE6E8EC), Color(0xFFB5B7BE), Color(0xFF4D4F56))
                            )
                        )
                        .border(0.6.dp, Color.White.copy(alpha = 0.35f), RoundedCornerShape(2.5.dp)),
                    contentAlignment = Alignment.CenterEnd
                ) {
                    Text(
                        text = "35mm · B&W",
                        color = Color(0xFF141518),
                        fontSize = 6.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        modifier = Modifier.padding(end = 6.dp)
                    )
                }
                // 6-fold tapered accordion bellows
                repeat(5) { idx ->
                    val w = (98 - idx * 3).dp
                    Box(
                        modifier = Modifier
                            .padding(top = 0.8.dp)
                            .width(w)
                            .height(4.5.dp)
                            .clip(RoundedCornerShape(1.dp))
                            .background(
                                Brush.horizontalGradient(
                                    listOf(Color(0xFF0F1013), Color(0xFF303239), Color(0xFF141519), Color(0xFF0B0C0E))
                                )
                            )
                    )
                }
                // Enlarger lens housing + iconic luminous halo aperture
                Box(
                    modifier = Modifier
                        .padding(top = 1.dp)
                        .width(96.dp)
                        .height(12.dp)
                        .clip(RoundedCornerShape(5.dp))
                        .background(Color(0xFF1B1C21))
                        .border(
                            width = if (isExposing) 2.2.dp else 1.5.dp,
                            color = Color(0xFFFCF8EE).copy(alpha = if (isExposing) 1f else 0.78f),
                            shape = RoundedCornerShape(5.dp)
                        )
                )
            }

            // Right-side vertical chrome focusing rod + dual diamond-knurled wheels
            Box(
                modifier = Modifier
                    .offset(x = 68.dp, y = 24.dp)
                    .width(20.dp)
                    .height(52.dp)
            ) {
                Box(
                    modifier = Modifier
                        .align(Alignment.CenterStart)
                        .offset(x = 2.dp)
                        .width(3.5.dp)
                        .height(48.dp)
                        .background(Brush.horizontalGradient(listOf(Color(0xFF55575E), Color(0xFFE2E4E8), Color(0xFF4A4C52))))
                )
                DiamondKnurledRoller(
                    scrollOffset = zoom * 24f,
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .width(14.dp)
                        .height(20.dp)
                        .clip(RoundedCornerShape(3.dp))
                        .border(0.6.dp, Color.White.copy(alpha = 0.30f), RoundedCornerShape(3.dp))
                )
                DiamondKnurledRoller(
                    scrollOffset = zoom * 38f,
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .width(12.dp)
                        .height(13.dp)
                        .clip(RoundedCornerShape(2.5.dp))
                        .border(0.6.dp, Color.White.copy(alpha = 0.28f), RoundedCornerShape(2.5.dp))
                )
            }
        }

        // Quiet frameless corner actions (48dp touch targets)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 12.dp, vertical = 4.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .height(48.dp)
                    .clickable(onClick = onBackToCamera)
                    .padding(horizontal = 6.dp),
                contentAlignment = Alignment.CenterStart
            ) {
                Text(
                    text = "‹ 相机",
                    color = PlataColors.TextPrimary.copy(alpha = 0.88f),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium
                )
            }
            Box(
                modifier = Modifier
                    .height(48.dp)
                    .clickable(onClick = onPickFromGallery)
                    .padding(horizontal = 6.dp),
                contentAlignment = Alignment.CenterEnd
            ) {
                Text(
                    text = "导入底片",
                    color = PlataColors.TextPrimary.copy(alpha = 0.88f),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Medium
                )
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
    modifier: Modifier = Modifier
) {
    var boxW by remember { mutableFloatStateOf(400f) }
    var innerW by remember { mutableFloatStateOf(360f) }
    var innerH by remember { mutableFloatStateOf(480f) }

    val latestParams by rememberUpdatedState(params)
    val latestBitmap by rememberUpdatedState(bitmap)
    val latestDbStart by rememberUpdatedState(onDbDragStart)
    val latestDbMove by rememberUpdatedState(onDbDragMove)
    val latestDbEnd by rememberUpdatedState(onDbDragEnd)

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

    Box(
        modifier = modifier
            .padding(horizontal = 10.dp, vertical = 2.dp)
            .aspectRatio(params.aspectRatio.ratio)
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
                    Modifier
                        .pointerInput(params.zoom, params.panX, params.panY) {
                            detectTransformGestures { _, pan, zoomChange, _ ->
                                val nextZoom = (params.zoom * zoomChange).coerceIn(1.0f, 3.0f)
                                val maxPan = ((nextZoom - 1.0f) / (2.0f * nextZoom)).coerceAtLeast(0f).coerceAtMost(0.45f)
                                val nextPanX = if (nextZoom > 1.01f) {
                                    (params.panX + (pan.x / boxW) / nextZoom).coerceIn(-maxPan, maxPan)
                                } else 0f
                                val nextPanY = if (nextZoom > 1.01f) {
                                    (params.panY + (pan.y / boxW) / nextZoom).coerceIn(-maxPan, maxPan)
                                } else 0f
                                onZoomPanChange(nextZoom, nextPanX, nextPanY)
                            }
                        }
                        .pointerInput(Unit) {
                            detectTapGestures(
                                onDoubleTap = { onResetZoomPan() },
                                onPress = {
                                    onOriginalHoldChange(true)
                                    tryAwaitRelease()
                                    onOriginalHoldChange(false)
                                }
                            )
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
                        text = "RAW ORIGINAL",
                        color = Color.White,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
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
                        text = "OPTICAL BLOCK · 轻点切 Y2",
                        color = Color(0xFFFAD17A),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }

        // Cross-lapped 4-blade brushed-steel easel with 8 slotted screws & millimeter ticks
        Canvas(modifier = Modifier.fillMaxSize()) {
            val w = size.width
            val h = size.height
            val bt = 14.dp.toPx()
            val ov = 7.dp.toPx()

            val hSteel = Brush.verticalGradient(
                listOf(Color(0xFFB8BAC0), Color(0xFFDDDFE4), Color(0xFF9C9EA5), Color(0xFF7D7F86))
            )
            val vSteel = Brush.horizontalGradient(
                listOf(Color(0xFFACAEB4), Color(0xFFD2D4DA), Color(0xFF8F9198), Color(0xFF74767D))
            )

            // Horizontal top & bottom protruding blades
            drawRoundRect(hSteel, Offset(0f, ov), Size(w, bt), CornerRadius(2f, 2f))
            drawRoundRect(hSteel, Offset(0f, h - ov - bt), Size(w, bt), CornerRadius(2f, 2f))

            // Vertical left & right overlapping blades
            drawRoundRect(vSteel, Offset(ov, 0f), Size(bt, h), CornerRadius(2f, 2f))
            drawRoundRect(vSteel, Offset(w - ov - bt, 0f), Size(bt, h), CornerRadius(2f, 2f))

            // Fine millimeter ticks along inner edges
            val tickStep = 5.dp.toPx()
            var x = ov + bt + tickStep
            var idx = 0
            while (x < w - ov - bt - 2f) {
                val len = if (idx % 5 == 0) 4.5.dp.toPx() else 2.2.dp.toPx()
                drawLine(Color.Black.copy(alpha = 0.55f), Offset(x, ov + bt - len), Offset(x, ov + bt), 0.7.dp.toPx())
                drawLine(Color.Black.copy(alpha = 0.55f), Offset(x, h - ov - bt), Offset(x, h - ov - bt + len), 0.7.dp.toPx())
                x += tickStep
                idx++
            }
            var y = ov + bt + tickStep
            idx = 0
            while (y < h - ov - bt - 2f) {
                val len = if (idx % 5 == 0) 4.5.dp.toPx() else 2.2.dp.toPx()
                drawLine(Color.Black.copy(alpha = 0.55f), Offset(ov + bt - len, y), Offset(ov + bt, y), 0.7.dp.toPx())
                drawLine(Color.Black.copy(alpha = 0.55f), Offset(w - ov - bt, y), Offset(w - ov - bt + len, y), 0.7.dp.toPx())
                y += tickStep
                idx++
            }

            // 8 slotted machined screws
            val screwR = 3.2.dp.toPx()
            val screws = listOf(
                Offset(ov + bt * 0.5f, ov + bt * 0.5f),
                Offset(w * 0.5f, ov + bt * 0.5f),
                Offset(w - ov - bt * 0.5f, ov + bt * 0.5f),
                Offset(ov + bt * 0.5f, h * 0.5f),
                Offset(w - ov - bt * 0.5f, h * 0.5f),
                Offset(ov + bt * 0.5f, h - ov - bt * 0.5f),
                Offset(w * 0.5f, h - ov - bt * 0.5f),
                Offset(w - ov - bt * 0.5f, h - ov - bt * 0.5f)
            )
            screws.forEach { pt ->
                drawCircle(Color(0xFF42444A), screwR + 0.8f, pt)
                drawCircle(Color(0xFFD6D8DE), screwR, pt)
                drawLine(
                    Color(0xFF141518),
                    Offset(pt.x - screwR * 0.7f, pt.y - screwR * 0.5f),
                    Offset(pt.x + screwR * 0.7f, pt.y + screwR * 0.5f),
                    1.1.dp.toPx()
                )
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

    Column(modifier = modifier.fillMaxWidth()) {
        Row(modifier = Modifier.fillMaxWidth()) {
            (-5..5).forEach { num ->
                val isNear = value.roundToInt() == num
                Text(
                    text = if (num > 0) "+$num" else "$num",
                    color = when {
                        num == 0 -> PlataColors.MechanicalRedGlow
                        isNear -> Color.White
                        else -> PlataColors.TextMuted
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
                    color = if (isZero) PlataColors.MechanicalRed else Color.White.copy(alpha = if (isMajor) 0.55f else 0.25f),
                    start = Offset(x, size.height - h),
                    end = Offset(x, size.height),
                    strokeWidth = if (isZero) 1.4.dp.toPx() else 0.8.dp.toPx()
                )
            }
        }

        val thumbW = 46.dp
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(44.dp)
                .onSizeChanged { trackWidthPx = it.width.toFloat().coerceAtLeast(1f) }
                .pointerInput(value) {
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
                        var next = (value + (dragAmount / usableW) * 10f).coerceIn(-5f, 5f)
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
            // Deeply milled channel
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(10.dp)
                    .clip(RoundedCornerShape(5.dp))
                    .background(PlataColors.ChassisRecessed)
                    .border(0.8.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(5.dp))
            )
            // Center crimson zero mark
            Box(
                modifier = Modifier
                    .align(Alignment.Center)
                    .width(2.dp)
                    .height(10.dp)
                    .background(PlataColors.MechanicalRed)
            )
            val norm = (value + 5f) / 10f
            val isZero = abs(value) < 0.05f
            val thumbOffsetPx = (norm * (trackWidthPx - 46.dp.value * 3f)).roundToInt()
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 2.dp)
            ) {
                // Position proportionally via Row weights for density-independent exact alignment
                val leftFrac = norm.coerceIn(0f, 1f)
                Row(modifier = Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    if (leftFrac > 0.001f) Spacer(modifier = Modifier.weight(leftFrac))
                    DiamondKnurledRoller(
                        scrollOffset = value * 12f,
                        modifier = Modifier
                            .width(thumbW)
                            .height(24.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .border(
                                width = 1.dp,
                                color = if (isZero) PlataColors.MechanicalRed else Color.White.copy(alpha = 0.65f),
                                shape = RoundedCornerShape(12.dp)
                            )
                    )
                    val rightFrac = (1f - leftFrac)
                    if (rightFrac > 0.001f) Spacer(modifier = Modifier.weight(rightFrac))
                }
            }
            @Suppress("UNUSED_VARIABLE")
            val _ignore = thumbOffsetPx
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
    Column(modifier = modifier, horizontalAlignment = Alignment.CenterHorizontally) {
        Text(
            text = selectedTone.code,
            color = PlataColors.TextPrimary,
            fontSize = 9.5.sp,
            fontWeight = FontWeight.Bold,
            fontFamily = FontFamily.Monospace,
            letterSpacing = 1.sp
        )
        Spacer(modifier = Modifier.height(4.dp))
        Box(
            modifier = Modifier
                .width(114.dp)
                .height(32.dp)
                .clip(RoundedCornerShape(16.dp))
                .background(PlataColors.ChassisRecessed)
                .border(0.9.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(16.dp))
        ) {
            Row(modifier = Modifier.fillMaxSize()) {
                PaperTone.entries.forEach { tone ->
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .clickable {
                                audio.playSwitchSnap()
                                onSelect(tone)
                            }
                    )
                }
            }
            val idx = PaperTone.entries.indexOf(selectedTone).coerceIn(0, 2)
            Box(
                modifier = Modifier
                    .align(Alignment.CenterStart)
                    .offset { IntOffset((3 + idx * 35).dp.roundToPx(), 0) }
                    .width(38.dp)
                    .height(26.dp)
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
            PaperTone.entries.forEach { tone ->
                Text(
                    text = tone.labelZh,
                    color = if (selectedTone == tone) PlataColors.BrushedSilver else PlataColors.TextMuted,
                    fontSize = 9.5.sp,
                    fontWeight = if (selectedTone == tone) FontWeight.Bold else FontWeight.Normal
                )
            }
        }
    }
}

@Composable
fun ExposeShutterButton(
    isExposing: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .size(66.dp)
            .clip(CircleShape)
            .background(Color(0xFF0A0A0D))
            .border(1.4.dp, Color.White.copy(alpha = 0.22f), CircleShape)
            .clickable(enabled = !isExposing, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Box(
            modifier = Modifier
                .size(60.dp)
                .clip(CircleShape)
                .background(
                    Brush.linearGradient(
                        listOf(Color(0xFFEEEEEE), Color(0xFF8A8C94), Color(0xFFCCCDD2))
                    )
                ),
            contentAlignment = Alignment.Center
        ) {
            Box(
                modifier = Modifier
                    .size(48.dp)
                    .clip(CircleShape)
                    .border(
                        width = if (isExposing) 4.dp else 3.dp,
                        color = PlataColors.MechanicalRedGlow,
                        shape = CircleShape
                    ),
                contentAlignment = Alignment.Center
            ) {
                Box(
                    modifier = Modifier
                        .size(41.dp)
                        .clip(CircleShape)
                        .background(
                            Brush.linearGradient(
                                listOf(Color(0xFFD6D8DE), Color(0xFF8F9199), Color(0xFFB8BAC2))
                            )
                        ),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = if (isExposing) "..." else "EXPOSE",
                        color = Color(0xFF141518),
                        fontSize = 8.5.sp,
                        fontWeight = FontWeight.ExtraBold,
                        fontFamily = FontFamily.Monospace
                    )
                }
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
 * Bespoke sculpted physical 35mm film carton box art for each PLATA emulsion.
 */
@Composable
fun FilmBoxArtCard(
    recipe: FilmRecipe,
    modifier: Modifier = Modifier
) {
    val (bgColors, accentColor, textColor, serialCode) = when (recipe.id) {
        "pan_50" -> Quad(listOf(Color(0xFFE4E2DC), Color(0xFFC8C5BC)), Color(0xFF2B2D32), Color(0xFF16171A), "P-050")
        "ortho_100" -> Quad(listOf(Color(0xFF253545), Color(0xFF16212C)), Color(0xFF7CA88A), Color(0xFFF2F0E8), "O-100")
        "street_400" -> Quad(listOf(Color(0xFF242529), Color(0xFF121316)), PlataColors.MechanicalRed, Color(0xFFF4F4F6), "S-400")
        "cine_250" -> Quad(listOf(Color(0xFF263332), Color(0xFF141D1D)), Color(0xFFD0C39E), Color(0xFFF2EFE6), "C-250")
        "noir_1600" -> Quad(listOf(Color(0xFF131317), Color(0xFF070709)), PlataColors.MechanicalRedGlow, Color(0xFFF6F6F8), "N-1600")
        "grit_3200" -> Quad(listOf(Color(0xFF333135), Color(0xFF1D1C20)), Color(0xFFE0B446), Color(0xFFF4F2EA), "G-3200")
        else -> Quad(listOf(Color(0xFF2B2226), Color(0xFF161215)), PlataColors.MechanicalRed, Color(0xFFF4EFE8), "LAB")
    }

    Box(
        modifier = modifier
            .width(106.dp)
            .height(66.dp)
            .clip(RoundedCornerShape(6.dp))
            .background(Brush.linearGradient(bgColors))
            .border(1.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(6.dp))
    ) {
        // Left spine accent bar
        Box(
            modifier = Modifier
                .align(Alignment.CenterStart)
                .width(5.dp)
                .fillMaxHeight()
                .background(accentColor)
        )
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(start = 10.dp, end = 7.dp, top = 5.dp, bottom = 5.dp),
            verticalArrangement = Arrangement.SpaceBetween
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text(
                    text = serialCode,
                    color = textColor.copy(alpha = 0.72f),
                    fontSize = 7.5.sp,
                    fontFamily = FontFamily.Monospace,
                    fontWeight = FontWeight.Bold
                )
                Text(
                    text = recipe.isoLabel.take(10),
                    color = textColor.copy(alpha = 0.65f),
                    fontSize = 7.sp,
                    fontFamily = FontFamily.Monospace
                )
            }
            Text(
                text = recipe.name,
                color = textColor,
                fontSize = 11.5.sp,
                fontWeight = FontWeight.ExtraBold,
                fontFamily = FontFamily.Monospace,
                maxLines = 1
            )
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text(
                    text = "135-36",
                    color = textColor.copy(alpha = 0.65f),
                    fontSize = 7.sp,
                    fontFamily = FontFamily.Monospace
                )
                Text(
                    text = "B&W",
                    color = textColor.copy(alpha = 0.72f),
                    fontSize = 7.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace
                )
            }
        }
    }
}

private data class Quad<A, B, C, D>(val first: A, val second: B, val third: C, val fourth: D)
