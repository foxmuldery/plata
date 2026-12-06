package com.plata.darkroom.ui.camera

import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.FlashAuto
import androidx.compose.material.icons.filled.FlashOff
import androidx.compose.material.icons.filled.FlashOn
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.gl.PlataGLRenderer
import com.plata.darkroom.model.CameraFlashMode
import com.plata.darkroom.model.CaptureSourceMode
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.FramelineFocal
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.SnapFocusMode
import com.plata.darkroom.ui.components.DiamondKnurledRoller
import com.plata.darkroom.ui.components.LatheTurnedShutterButton
import com.plata.darkroom.ui.components.OpticalGlassLensBead
import com.plata.darkroom.ui.components.PlataGLViewport
import com.plata.darkroom.ui.theme.PlataColors
import kotlinx.coroutines.delay
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun CameraScreen(
    recipes: List<FilmRecipe>,
    selectedRecipe: FilmRecipe,
    params: DarkroomParams,
    currentNegative: Bitmap?,
    negativeCount: Int,
    isLiveCameraActive: Boolean,
    hasCameraPermission: Boolean,
    flashMode: CameraFlashMode,
    framelineFocal: FramelineFocal,
    snapFocusMode: SnapFocusMode,
    captureSourceMode: CaptureSourceMode,
    isAeLocked: Boolean,
    evBias: Float,
    liveIso: Int,
    liveShutterLabel: String,
    shutterFlashCounter: Int,
    hasUpdateAvailable: Boolean,
    statusBanner: String?,
    audio: PlataAudioHaptics,
    onSelectRecipe: (FilmRecipe) -> Unit,
    onSelectFilter: (OpticalColorFilter) -> Unit,
    onCycleFormat: () -> Unit,
    onCycleFrameline: () -> Unit,
    onCycleSnapFocus: () -> Unit,
    onCycleCaptureSource: () -> Unit,
    onToggleAeLock: () -> Unit,
    onToggleZebra: () -> Unit,
    onCycleFlash: () -> Unit,
    onEvChange: (Float) -> Unit,
    onOpenFilmCatalog: () -> Unit,
    onOpenDiagnostics: () -> Unit,
    onRequestCameraPermission: () -> Unit,
    onShutterPressed: () -> Unit,
    onOriginalHoldChange: (Boolean) -> Unit,
    onOpenDarkroom: () -> Unit,
    onSurfaceTextureReady: (SurfaceTexture) -> Unit,
    onSurfaceTextureDestroyed: () -> Unit,
    onRendererCreated: (PlataGLRenderer) -> Unit,
    onGpuRendererDetected: (String) -> Unit
) {
    var showShutterCurtain by remember { mutableStateOf(false) }
    var isDrawerOpen by remember { mutableStateOf(false) }
    var evWheelOffset by remember { mutableFloatStateOf(0f) }
    var evLastDetent by remember { mutableIntStateOf(0) }

    // Asymmetric 58ms viewfinder blackout curtain (8ms snap black + 34ms hold + 24ms recovery)
    LaunchedEffect(shutterFlashCounter) {
        if (shutterFlashCounter > 0) {
            showShutterCurtain = true
            delay(42)
            showShutterCurtain = false
        }
    }

    val curtainAlpha by animateFloatAsState(
        targetValue = if (showShutterCurtain) 0.96f else 0f,
        animationSpec = tween(durationMillis = if (showShutterCurtain) 8 else 24),
        label = "shutterCurtain"
    )

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
    ) {
        // Pure pitch-black frameless top telemetry bar (48dp touch height)
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(48.dp)
                .padding(horizontal = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Text(
                    text = "ISO ${if (isLiveCameraActive) liveIso else selectedRecipe.iso}",
                    color = PlataColors.TextPrimary.copy(alpha = 0.88f),
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Medium,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1
                )
                Box(
                    modifier = Modifier
                        .height(48.dp)
                        .clickable {
                            audio.playSwitchSnap()
                            onToggleAeLock()
                        }
                        .padding(horizontal = 5.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = if (isAeLocked) "AE●" else "AE",
                        color = if (isAeLocked) Color(0xFFFFD60A) else PlataColors.TextMuted,
                        fontSize = 10.5.sp,
                        fontWeight = if (isAeLocked) FontWeight.Bold else FontWeight.Medium,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Row(
                    modifier = Modifier
                        .height(48.dp)
                        .clickable {
                            audio.playSwitchSnap()
                            onCycleFormat()
                        }
                        .padding(horizontal = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Text(
                        text = liveShutterLabel,
                        color = PlataColors.TextPrimary.copy(alpha = 0.90f),
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.Medium,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                    Text(text = "·", color = PlataColors.TextMuted)
                    Text(
                        text = params.aspectRatio.label,
                        color = PlataColors.TextSecondary,
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }

                Box(
                    modifier = Modifier
                        .height(48.dp)
                        .clickable {
                            audio.playFilterClick()
                            onCycleFrameline()
                        }
                        .padding(horizontal = 5.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = framelineFocal.shortLabel,
                        color = if (framelineFocal == FramelineFocal.MM28) PlataColors.TextMuted else Color.White,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                Box(
                    modifier = Modifier
                        .height(48.dp)
                        .clickable {
                            audio.playFilterClick()
                            onToggleZebra()
                        }
                        .padding(horizontal = 5.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = "Z",
                        color = if (params.showHighlightZebra) Color(0xFFFFD60A) else PlataColors.TextMuted,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }

                Row(
                    modifier = Modifier
                        .height(48.dp)
                        .clickable {
                            audio.playSwitchSnap()
                            onCycleFlash()
                        }
                        .padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    val icon = when (flashMode) {
                        CameraFlashMode.AUTO -> Icons.Filled.FlashAuto
                        CameraFlashMode.ON -> Icons.Filled.FlashOn
                        CameraFlashMode.OFF -> Icons.Filled.FlashOff
                    }
                    val tint = if (flashMode == CameraFlashMode.ON) PlataColors.MechanicalRedGlow else PlataColors.TextPrimary.copy(alpha = 0.84f)
                    Icon(icon, contentDescription = "闪光灯", tint = tint, modifier = Modifier.size(14.dp))
                    Text(
                        text = flashMode.code,
                        color = tint,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Medium,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }

                Box(
                    modifier = Modifier
                        .size(40.dp)
                        .clickable {
                            audio.playFilterClick()
                            onOpenDiagnostics()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Outlined.Info,
                        contentDescription = "诊断与联网更新",
                        tint = if (hasUpdateAvailable) Color.White else PlataColors.TextSecondary,
                        modifier = Modifier.size(15.dp)
                    )
                    if (hasUpdateAvailable) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.TopEnd)
                                .padding(top = 9.dp, end = 8.dp)
                                .size(6.dp)
                                .clip(CircleShape)
                                .background(PlataColors.MechanicalRedGlow)
                        )
                    }
                }
            }
        }

        // Massive edge-to-edge monochrome OpenGL ES 3.0 viewfinder
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f)
                .padding(horizontal = 8.dp, vertical = 2.dp),
            contentAlignment = Alignment.Center
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .aspectRatio(params.aspectRatio.ratio)
                    .clip(RoundedCornerShape(8.dp))
                    .background(PlataColors.ChassisRecessed)
                    .border(0.75.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(8.dp))
                    .pointerInput(Unit) {
                        detectTapGestures(
                            onPress = {
                                onOriginalHoldChange(true)
                                tryAwaitRelease()
                                onOriginalHoldChange(false)
                            }
                        )
                    }
            ) {
                PlataGLViewport(
                    bitmap = currentNegative,
                    params = params,
                    useExternalCamera = isLiveCameraActive && hasCameraPermission,
                    modifier = Modifier.fillMaxSize(),
                    onSurfaceTextureReady = onSurfaceTextureReady,
                    onSurfaceTextureDestroyed = onSurfaceTextureDestroyed,
                    onRendererCreated = onRendererCreated,
                    onGpuRendererDetected = onGpuRendererDetected
                )

                ViewfinderCornerMarks(modifier = Modifier.fillMaxSize())
                RangefinderBrightlineOverlay(
                    focal = framelineFocal,
                    modifier = Modifier.fillMaxSize()
                )

                if (!hasCameraPermission) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .padding(top = 12.dp)
                            .clip(RoundedCornerShape(16.dp))
                            .background(Color.Black.copy(alpha = 0.80f))
                            .border(0.8.dp, PlataColors.MechanicalRed, RoundedCornerShape(16.dp))
                            .clickable(onClick = onRequestCameraPermission)
                            .padding(horizontal = 14.dp, vertical = 7.dp)
                    ) {
                        Text(
                            text = "点击授权相机实时黑白取景",
                            color = Color.White,
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                }

                // Layer 2 Mechanical Optical Block Warning (ORTHO 100 x R25)
                if (params.triggersOpticalBlock()) {
                    Row(
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .padding(bottom = 14.dp)
                            .clip(RoundedCornerShape(8.dp))
                            .background(Color.Black.copy(alpha = 0.86f))
                            .border(1.dp, PlataColors.AmberWarn.copy(alpha = 0.65f), RoundedCornerShape(8.dp))
                            .clickable {
                                audio.playFilterClick()
                                onSelectFilter(OpticalColorFilter.Y2)
                            }
                            .padding(horizontal = 12.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(7.dp)
                    ) {
                        Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(PlataColors.AmberWarn))
                        Column {
                            Text(
                                text = "OPTICAL BLOCK · -6 EV",
                                color = Color(0xFFFAD17A),
                                fontSize = 9.5.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace
                            )
                            Text(
                                text = "正色乳剂不感红光 · 轻点切至 Y2",
                                color = Color.White.copy(alpha = 0.90f),
                                fontSize = 10.sp
                            )
                        }
                    }
                }

                val bannerText = if (params.showOriginal) "COLOR NEGATIVE" else statusBanner
                if (!bannerText.isNullOrEmpty()) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .padding(top = 14.dp)
                            .clip(RoundedCornerShape(16.dp))
                            .background(Color(0xD8141518))
                            .border(0.8.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(16.dp))
                            .padding(horizontal = 14.dp, vertical = 6.dp)
                    ) {
                        Text(
                            text = bannerText,
                            color = Color.White,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }

                if (curtainAlpha > 0.01f) {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(Color.Black.copy(alpha = curtainAlpha))
                    )
                }

                // Street-shooting thumb-zone bottom viewfinder HUD: Snap Focus (AF/1.5m/3m/∞) & RAW pipeline cycler
                Row(
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .fillMaxWidth()
                        .padding(horizontal = 22.dp, vertical = 18.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.Bottom
                ) {
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(16.dp))
                            .background(Color.Black.copy(alpha = 0.62f))
                            .border(
                                width = 0.8.dp,
                                color = if (snapFocusMode == SnapFocusMode.AF) Color.White.copy(alpha = 0.18f) else Color(0xAAFFD60A),
                                shape = RoundedCornerShape(16.dp)
                            )
                            .clickable {
                                audio.playSwitchSnap()
                                onCycleSnapFocus()
                            }
                            .padding(horizontal = 10.dp, vertical = 5.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = snapFocusMode.shortLabel,
                            color = if (snapFocusMode == SnapFocusMode.AF) PlataColors.TextPrimary.copy(alpha = 0.86f) else Color(0xFFFFD60A),
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                    }

                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(16.dp))
                            .background(Color.Black.copy(alpha = 0.62f))
                            .border(
                                width = 0.8.dp,
                                color = Color.White.copy(alpha = 0.18f),
                                shape = RoundedCornerShape(16.dp)
                            )
                            .clickable {
                                audio.playFilterClick()
                                onCycleCaptureSource()
                            }
                            .padding(horizontal = 10.dp, vertical = 5.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = captureSourceMode.shortBadge,
                            color = if (captureSourceMode == CaptureSourceMode.PROCESSED) PlataColors.TextMuted else PlataColors.BrushedSilver,
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                    }
                }
            }
        }

        // Collapsible 5-Marble Optical Glass Filter + Quick Film Drawer
        AnimatedVisibility(visible = isDrawerOpen) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(PlataColors.ChassisPanel)
                    .border(0.8.dp, PlataColors.EtchedLine)
                    .padding(horizontal = 16.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Box(modifier = Modifier.size(5.5.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                        Text(
                            text = "OPTICAL FILTER & EMULSION",
                            color = PlataColors.BrushedSilver,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(7.dp))
                            .background(Color(0xFF28181A))
                            .border(0.9.dp, PlataColors.MechanicalRed, RoundedCornerShape(7.dp))
                            .clickable {
                                audio.playFilterClick()
                                isDrawerOpen = false
                                onOpenFilmCatalog()
                            }
                            .padding(horizontal = 10.dp, vertical = 5.dp)
                    ) {
                        Text(text = "胶卷盒与对比图", color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                    }
                }

                // 5 glossy optical glass marbles in recessed aluminum trough
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(PlataColors.ChassisRecessed)
                        .border(0.8.dp, PlataColors.EtchedLine, RoundedCornerShape(14.dp))
                        .padding(horizontal = 8.dp, vertical = 7.dp),
                    horizontalArrangement = Arrangement.SpaceEvenly,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    OpticalColorFilter.entries.forEach { f ->
                        val active = params.colorFilter == f
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(8.dp))
                                .clickable {
                                    audio.playFilterClick()
                                    onSelectFilter(f)
                                }
                                .padding(vertical = 2.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(30.dp)
                                    .clip(CircleShape)
                                    .border(
                                        width = if (active) 2.dp else 0.dp,
                                        color = if (active) PlataColors.BrushedSilver else Color.Transparent,
                                        shape = CircleShape
                                    ),
                                contentAlignment = Alignment.Center
                            ) {
                                OpticalGlassLensBead(filter = f, diameter = 22.dp)
                            }
                            Text(
                                text = f.code,
                                color = if (active) Color.White else PlataColors.TextMuted,
                                fontSize = 10.sp,
                                fontWeight = if (active) FontWeight.Bold else FontWeight.Normal,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }
                }

                // Quick film emulsion strip
                LazyRow(horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                    items(recipes, key = { it.id }) { stock ->
                        val active = stock.id == selectedRecipe.id
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(7.dp))
                                .background(if (active) PlataColors.ChassisElevated else PlataColors.ChassisRecessed)
                                .border(
                                    width = if (active) 1.2.dp else 0.7.dp,
                                    color = if (active) Color.White.copy(alpha = 0.75f) else PlataColors.EtchedLine,
                                    shape = RoundedCornerShape(7.dp)
                                )
                                .clickable {
                                    audio.playFilmLoad()
                                    onSelectRecipe(stock)
                                }
                                .padding(horizontal = 11.dp, vertical = 8.dp)
                        ) {
                            Text(
                                text = stock.name,
                                color = if (active) Color.White else PlataColors.TextSecondary,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }
                }
            }
        }

        // Sculpted Matte-Black Anodized Aluminum Camera Deck
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(
                    Brush.verticalGradient(listOf(Color(0xFF1F2025), PlataColors.ChassisBlack))
                )
                .border(0.8.dp, Color.White.copy(alpha = 0.08f))
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // Row 1: Left Reversed Diamond-Knurled EV Thumbwheel | Right Film + Optical Glass Filter Capsule
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                // Reversed EV roller (roller on LEFT, readout on RIGHT -> left thumb never blocks readout)
                Row(
                    modifier = Modifier
                        .width(142.dp)
                        .height(50.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(PlataColors.ChassisRecessed)
                        .border(0.9.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(10.dp))
                        .pointerInput(evBias) {
                            detectTapGestures(
                                onDoubleTap = {
                                    audio.playVernierZero()
                                    onEvChange(0f)
                                }
                            )
                        }
                        .pointerInput(evBias) {
                            detectVerticalDragGestures { change, dragAmount ->
                                change.consume()
                                evWheelOffset += dragAmount
                                val next = (evBias - dragAmount / 120f).coerceIn(-2.0f, 2.0f)
                                val snapped = (next * 3f).roundToInt() / 3f
                                val tick = (snapped * 3f).roundToInt()
                                if (tick != evLastDetent) {
                                    evLastDetent = tick
                                    if (tick == 0) audio.playVernierZero() else audio.playDetentTick()
                                }
                                onEvChange(snapped)
                            }
                        }
                        .padding(4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    DiamondKnurledRoller(
                        scrollOffset = evWheelOffset,
                        modifier = Modifier
                            .width(24.dp)
                            .height(40.dp)
                            .clip(RoundedCornerShape(6.dp))
                            .border(0.7.dp, Color.White.copy(alpha = 0.28f), RoundedCornerShape(6.dp))
                    )
                    Column(
                        modifier = Modifier.weight(1f),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        Text(
                            text = "EV",
                            color = PlataColors.TextMuted,
                            fontSize = 9.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                        Text(
                            text = String.format(Locale.US, "%+.1f", evBias),
                            color = if (abs(evBias) > 0.05f) PlataColors.WarmGoldHighlight else Color.White,
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }

                // Collapsible Film + Optical Filter Capsule (Tap: toggle drawer, Long-Press: full Film Catalog!)
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .height(50.dp)
                        .clip(RoundedCornerShape(25.dp))
                        .background(PlataColors.ChassisRecessed)
                        .border(0.9.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(25.dp))
                        .combinedClickable(
                            onClick = {
                                audio.playFilterClick()
                                isDrawerOpen = !isDrawerOpen
                            },
                            onLongClick = {
                                audio.playFilmLoad()
                                isDrawerOpen = false
                                onOpenFilmCatalog()
                            }
                        )
                        .padding(horizontal = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(modifier = Modifier.weight(1f)) {
                        Text(
                            text = "${selectedRecipe.name} ${if (isDrawerOpen) "▾" else "▴"}",
                            color = Color.White,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                        Text(
                            text = "滤镜 ${params.colorFilter.code} · 长按换盒",
                            color = PlataColors.TextSecondary,
                            fontSize = 9.5.sp,
                            maxLines = 1
                        )
                    }
                    Box(
                        modifier = Modifier
                            .size(32.dp)
                            .clip(CircleShape)
                            .border(1.4.dp, PlataColors.BrushedSilver, CircleShape),
                        contentAlignment = Alignment.Center
                    ) {
                        OpticalGlassLensBead(filter = params.colorFilter, diameter = 24.dp)
                    }
                }
            }

            // Row 2: Golden Triangle — Crimson Safelight Darkroom | 88dp Lathe-Turned Silver Shutter | Negative Pocket
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                // Circular glowing crimson safelight Darkroom button
                Box(
                    modifier = Modifier
                        .size(56.dp)
                        .clip(CircleShape)
                        .background(PlataColors.ChassisRecessed)
                        .border(1.dp, PlataColors.MechanicalRed.copy(alpha = 0.55f), CircleShape)
                        .clickable {
                            audio.playSwitchSnap()
                            onOpenDarkroom()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Box(
                            modifier = Modifier
                                .size(9.dp)
                                .clip(CircleShape)
                                .background(PlataColors.MechanicalRedGlow)
                        )
                        Spacer(modifier = Modifier.height(3.dp))
                        Text(
                            text = "暗房",
                            color = PlataColors.MechanicalRedGlow,
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }
                }

                // Massive Lathe-Turned Brushed Silver Shutter with Concave Crimson Dimple
                LatheTurnedShutterButton(
                    onClick = {
                        isDrawerOpen = false
                        onShutterPressed()
                    }
                )

                // Recessed Square Negative Pocket
                Box(
                    modifier = Modifier
                        .size(56.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(PlataColors.ChassisRecessed)
                        .border(1.dp, PlataColors.BrushedSilverDark, RoundedCornerShape(10.dp))
                        .clickable {
                            audio.playFilterClick()
                            onOpenDarkroom()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    if (currentNegative != null && !currentNegative.isRecycled) {
                        Image(
                            bitmap = currentNegative.asImageBitmap(),
                            contentDescription = "进入暗房",
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize()
                        )
                    }
                    Box(
                        modifier = Modifier
                            .align(Alignment.BottomEnd)
                            .background(Color(0xCC101114))
                            .padding(horizontal = 4.dp, vertical = 1.dp)
                    ) {
                        Text(
                            text = "${negativeCount.coerceAtLeast(1)}",
                            color = PlataColors.BrushedSilver,
                            fontSize = 8.5.sp,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ViewfinderCornerMarks(modifier: Modifier = Modifier) {
    Canvas(modifier = modifier.padding(14.dp)) {
        val len = 14.dp.toPx()
        val stroke = 1.1.dp.toPx()
        val c = Color(0x88E4E4E8)
        drawLine(c, Offset(0f, 0f), Offset(len, 0f), stroke)
        drawLine(c, Offset(0f, 0f), Offset(0f, len), stroke)
        drawLine(c, Offset(size.width, 0f), Offset(size.width - len, 0f), stroke)
        drawLine(c, Offset(size.width, 0f), Offset(size.width, len), stroke)
        drawLine(c, Offset(0f, size.height), Offset(len, size.height), stroke)
        drawLine(c, Offset(0f, size.height), Offset(0f, size.height - len), stroke)
        drawLine(c, Offset(size.width, size.height), Offset(size.width - len, size.height), stroke)
        drawLine(c, Offset(size.width, size.height), Offset(size.width, size.height - len), stroke)
    }
}

@Composable
private fun RangefinderBrightlineOverlay(
    focal: FramelineFocal,
    modifier: Modifier = Modifier
) {
    if (focal == FramelineFocal.MM28) return
    Box(modifier = modifier) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val scale = focal.frameScale
            val insetX = size.width * (1f - scale) * 0.5f
            val insetY = size.height * (1f - scale) * 0.5f
            val left = insetX
            val right = size.width - insetX
            val top = insetY
            val bottom = size.height - insetY
            val seg = minOf(right - left, bottom - top) * 0.16f
            val glowStroke = 2.4.dp.toPx()
            val coreStroke = 1.0.dp.toPx()
            val glowColor = Color.White.copy(alpha = 0.22f)
            val coreColor = Color.White.copy(alpha = 0.78f)

            fun drawCorner(x: Float, y: Float, dx: Float, dy: Float) {
                drawLine(glowColor, Offset(x, y), Offset(x + dx, y), glowStroke)
                drawLine(glowColor, Offset(x, y), Offset(x, y + dy), glowStroke)
                drawLine(coreColor, Offset(x, y), Offset(x + dx, y), coreStroke)
                drawLine(coreColor, Offset(x, y), Offset(x, y + dy), coreStroke)
            }
            drawCorner(left, top, seg, seg)
            drawCorner(right, top, -seg, seg)
            drawCorner(left, bottom, seg, -seg)
            drawCorner(right, bottom, -seg, -seg)

            // Center rangefinder parallax reference crosshair (subtle)
            val cx = size.width * 0.5f
            val cy = size.height * 0.5f
            val tick = 5.dp.toPx()
            drawLine(Color.White.copy(alpha = 0.36f), Offset(cx - tick, cy), Offset(cx + tick, cy), 0.8.dp.toPx())
            drawLine(Color.White.copy(alpha = 0.36f), Offset(cx, cy - tick), Offset(cx, cy + tick), 0.8.dp.toPx())
        }
        Text(
            text = focal.code,
            color = Color.White.copy(alpha = 0.62f),
            fontSize = 9.5.sp,
            fontWeight = FontWeight.Medium,
            fontFamily = FontFamily.Monospace,
            modifier = Modifier
                .align(Alignment.BottomEnd)
                .padding(end = 16.dp, bottom = 14.dp)
        )
    }
}
