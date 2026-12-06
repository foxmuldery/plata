package com.plata.darkroom.ui.camera

import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.layout.widthIn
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
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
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
import com.plata.darkroom.model.SelfTimerMode
import com.plata.darkroom.model.SnapFocusMode
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.components.BrushedSilverFilterRing
import com.plata.darkroom.ui.components.CrimsonPilotDot
import com.plata.darkroom.ui.components.DiamondKnurledRoller
import com.plata.darkroom.ui.components.FilmGridVectorIcon
import com.plata.darkroom.ui.components.LatheTurnedShutterButton
import com.plata.darkroom.ui.components.MachinedPointerTriangle
import com.plata.darkroom.ui.components.OpticalGlassLensBead
import com.plata.darkroom.ui.components.PlataGLViewport
import com.plata.darkroom.ui.components.PlataMaterialColors
import com.plata.darkroom.ui.components.SafelightBeaconVectorIcon
import com.plata.darkroom.ui.components.SelfTimerVectorIcon
import com.plata.darkroom.ui.components.anodizedDeckBackground
import com.plata.darkroom.ui.components.cncRecessedWell
import com.plata.darkroom.ui.components.machinedPressFeedback
import com.plata.darkroom.ui.components.sculptedKeyBackground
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
    selfTimerMode: SelfTimerMode,
    selfTimerRemaining: Int,
    horizonLevelEnabled: Boolean,
    horizonRollDegrees: Float,
    horizonIsLevel: Boolean,
    horizonIsFlat: Boolean,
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
    onSelectFrameline: (FramelineFocal) -> Unit,
    onCycleSnapFocus: () -> Unit,
    onCycleCaptureSource: () -> Unit,
    onToggleAeLock: () -> Unit,
    onToggleZebra: () -> Unit,
    onCycleFlash: () -> Unit,
    onCycleSelfTimer: () -> Unit,
    onEvChange: (Float) -> Unit,
    onOpenFilmCatalog: () -> Unit,
    onOpenSuperSnap: () -> Unit,
    onOpenDiagnostics: () -> Unit,
    onRequestCameraPermission: () -> Unit,
    onShutterPressed: () -> Unit,
    onOriginalHoldChange: (Boolean) -> Unit,
    onTapFocusAndMeter: (Float, Float) -> Unit = { _, _ -> },
    onResetCenterFocus: () -> Unit = {},
    onOpenDarkroom: () -> Unit,
    onOpenPrintRoom: () -> Unit = onOpenDarkroom,
    onSurfaceTextureReady: (SurfaceTexture) -> Unit,
    onSurfaceTextureDestroyed: (SurfaceTexture?) -> Unit,
    onRendererCreated: (PlataGLRenderer) -> Unit,
    onGpuRendererDetected: (String) -> Unit
) {
    var showShutterCurtain by remember { mutableStateOf(false) }
    var isDrawerOpen by remember { mutableStateOf(false) }
    var isEvVernierOpen by remember { mutableStateOf(false) }
    var printQuickPulseActive by remember { mutableStateOf(false) }
    var evWheelOffset by remember { mutableFloatStateOf(0f) }
    var evLastDetent by remember { mutableIntStateOf(0f.toInt()) }
    var isHoldingOriginal by remember { mutableStateOf(false) }

    fun stepEv(delta: Float) {
        val raw = (evBias + delta).coerceIn(-2.0f, 2.0f)
        val quantized = (raw * 10f).roundToInt() / 10f
        val snapped = if (abs(quantized) < 0.15f) 0f else quantized
        if (snapped == 0f) audio.playVernierZero() else audio.playDetentTick()
        onEvChange(snapped)
    }

    fun toggleEvVernier() {
        audio.playFilterClick()
        if (!isEvVernierOpen) isDrawerOpen = false
        isEvVernierOpen = !isEvVernierOpen
    }

    // Tap-to-Focus & Spot Exposure Metering rangefinder reticle state
    var focusReticleNorm by remember { mutableStateOf<Offset?>(null) }
    var focusReticleIsCenterReset by remember { mutableStateOf(false) }
    var focusReticleSeq by remember { mutableIntStateOf(0) }
    val focusReticleScale = remember { Animatable(1.0f) }
    val focusReticleAlpha = remember { Animatable(0.0f) }

    LaunchedEffect(focusReticleSeq) {
        if (focusReticleSeq > 0) {
            focusReticleScale.snapTo(if (focusReticleIsCenterReset) 1.24f else 1.34f)
            focusReticleAlpha.snapTo(1.0f)
            focusReticleScale.animateTo(
                targetValue = 1.0f,
                animationSpec = spring(dampingRatio = 0.80f, stiffness = 480f)
            )
            delay(if (focusReticleIsCenterReset) 1250L else 1650L)
            focusReticleAlpha.animateTo(0.0f, animationSpec = tween(durationMillis = 320))
        }
    }

    fun triggerSpotFocus(nx: Float, ny: Float) {
        audio.playDetentTick()
        onTapFocusAndMeter(nx, ny)
        focusReticleNorm = Offset(nx, ny)
        focusReticleIsCenterReset = false
        focusReticleSeq += 1
    }

    fun triggerCenterFocusReset() {
        audio.playVernierZero()
        onResetCenterFocus()
        focusReticleNorm = Offset(0.5f, 0.5f)
        focusReticleIsCenterReset = true
        focusReticleSeq += 1
    }

    // Asymmetric 58ms viewfinder blackout curtain + 4s subtle crimson glow on 1-tap PRINT thumbnail
    LaunchedEffect(shutterFlashCounter) {
        if (shutterFlashCounter > 0) {
            showShutterCurtain = true
            printQuickPulseActive = true
            delay(42)
            showShutterCurtain = false
            delay(4000)
            printQuickPulseActive = false
        }
    }

    val curtainAlpha by animateFloatAsState(
        targetValue = if (showShutterCurtain) 0.96f else 0f,
        animationSpec = tween(durationMillis = if (showShutterCurtain) 8 else 24),
        label = "shutterCurtain"
    )

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
    ) {
        val isTrueLandscape = maxWidth > maxHeight
        // Unfolded foldables (Galaxy Z Fold inner screen >= 520dp) & landscape use bespoke left-right instrument layout
        val isTwoColumn = isTrueLandscape || maxWidth >= 520.dp
        val leftRailW = if (maxWidth < 620.dp) 54.dp else 64.dp
        val rightDeckW = if (maxWidth < 620.dp) 198.dp else 222.dp
        val effectiveAspectRatio = if (isTrueLandscape && params.aspectRatio == com.plata.darkroom.model.EaselAspectRatio.RATIO_3_4) {
            com.plata.darkroom.model.EaselAspectRatio.RATIO_4_3
        } else {
            params.aspectRatio
        }

        if (isTwoColumn) {
            // Bespoke Left-Right Rangefinder Camera Layout (Left Optical Rail | Center Huge Viewfinder | Right Thumb-Grip Deck)
            Row(modifier = Modifier.fillMaxSize()) {
                // Left Vertical Telemetry & Optical Rail
                Column(
                    modifier = Modifier
                        .width(leftRailW)
                        .fillMaxHeight()
                        .background(Color.Black)
                        .border(0.6.dp, Color.White.copy(alpha = 0.08f))
                        .padding(vertical = 10.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    // Brand crimson dot + Info/Settings trigger (explicit OTA/Diagnostics entry on unfolded Fold)
                    Box(
                        modifier = Modifier
                            .size(34.dp)
                            .clip(CircleShape)
                            .background(Color.White.copy(alpha = 0.05f))
                            .border(0.75.dp, Color.White.copy(alpha = 0.14f), CircleShape)
                            .clickable {
                                audio.playFilterClick()
                                onOpenDiagnostics()
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            imageVector = Icons.Outlined.Info,
                            contentDescription = tr("设置与诊断"),
                            tint = PlataColors.TextPrimary.copy(alpha = 0.85f),
                            modifier = Modifier.size(16.dp)
                        )
                        if (hasUpdateAvailable) {
                            Box(
                                modifier = Modifier
                                    .align(Alignment.TopEnd)
                                    .padding(6.dp)
                                    .size(5.5.dp)
                                    .clip(CircleShape)
                                    .background(PlataColors.MechanicalRedGlow)
                            )
                        }
                    }

                    Column(
                        modifier = Modifier
                            .clickable {
                                audio.playFilterClick()
                                onOpenDiagnostics()
                            }
                            .padding(vertical = 2.dp),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        Text("ISO", color = PlataColors.TextMuted, fontSize = 8.5.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
                        Text("$liveIso", color = PlataColors.TextPrimary, fontSize = 11.5.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                    }
                    Text(liveShutterLabel, color = PlataColors.TextSecondary, fontSize = 10.sp, fontFamily = FontFamily.Monospace, maxLines = 1)
                    // Explicit Super-Snap Optical Dark-Field Console Toggle (App compliance)
                    Row(
                        modifier = Modifier
                            .size(width = 48.dp, height = 28.dp)
                            .clip(RoundedCornerShape(6.dp))
                            .background(Color.White.copy(alpha = 0.05f))
                            .border(0.75.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(6.dp))
                            .clickable {
                                audio.playSwitchSnap()
                                onOpenSuperSnap()
                            },
                        horizontalArrangement = Arrangement.spacedBy(3.dp, Alignment.CenterHorizontally),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Box(
                            modifier = Modifier
                                .size(5.dp)
                                .clip(CircleShape)
                                .background(Color(0xFFD93025))
                        )
                        Text("SNAP", color = PlataColors.TextPrimary, fontSize = 8.5.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                    }
                    Spacer(modifier = Modifier.weight(1f))

                    // AE Lock
                    Box(
                        modifier = Modifier
                            .size(width = 44.dp, height = 38.dp)
                            .clip(RoundedCornerShape(7.dp))
                            .background(if (isAeLocked) Color(0x24FFD60A) else Color.White.copy(alpha = 0.04f))
                            .border(0.8.dp, if (isAeLocked) Color(0x99FFD60A) else Color.White.copy(alpha = 0.08f), RoundedCornerShape(7.dp))
                            .clickable {
                                audio.playSwitchSnap()
                                onToggleAeLock()
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = if (isAeLocked) "AE·L" else "AE",
                            color = if (isAeLocked) Color(0xFFFFD60A) else PlataColors.TextMuted,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }

                    // Self-Timer Cycler (OFF / 3s / 10s / 30s) — Precision Vector Icon
                    Row(
                        modifier = Modifier
                            .size(width = 44.dp, height = 34.dp)
                            .clip(RoundedCornerShape(7.dp))
                            .background(Color.White.copy(alpha = 0.04f))
                            .border(
                                0.8.dp,
                                if (selfTimerMode == SelfTimerMode.OFF) Color.White.copy(alpha = 0.08f) else PlataColors.WarmGoldHighlight.copy(alpha = 0.55f),
                                RoundedCornerShape(7.dp)
                            )
                            .clickable {
                                audio.playSwitchSnap()
                                onCycleSelfTimer()
                            },
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        val timerTint = if (selfTimerMode == SelfTimerMode.OFF) PlataColors.TextMuted else PlataColors.WarmGoldHighlight
                        SelfTimerVectorIcon(tint = timerTint, size = 12.dp)
                        if (selfTimerMode != SelfTimerMode.OFF) {
                            Spacer(modifier = Modifier.width(2.dp))
                            Text(
                                text = selfTimerMode.shortLabel,
                                color = timerTint,
                                fontSize = 8.5.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }

                    // Zebra / Zone Map Overlay
                    Box(
                        modifier = Modifier
                            .size(width = 44.dp, height = 38.dp)
                            .clip(RoundedCornerShape(7.dp))
                            .background(Color.White.copy(alpha = 0.04f))
                            .border(0.8.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(7.dp))
                            .clickable {
                                audio.playFilterClick()
                                onToggleZebra()
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = when {
                                params.showZoneMap -> "Z·M"
                                params.showHighlightZebra -> "ZEB"
                                else -> "ZEB"
                            },
                            color = when {
                                params.showZoneMap -> Color(0xFFFFD60A)
                                params.showHighlightZebra -> PlataColors.MechanicalRedGlow
                                else -> PlataColors.TextMuted
                            },
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }

                    // Flash Cycler
                    Column(
                        modifier = Modifier
                            .size(width = 44.dp, height = 40.dp)
                            .clip(RoundedCornerShape(7.dp))
                            .background(Color.White.copy(alpha = 0.04f))
                            .border(0.8.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(7.dp))
                            .clickable {
                                audio.playSwitchSnap()
                                onCycleFlash()
                            },
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        val icon = when (flashMode) {
                            CameraFlashMode.AUTO -> Icons.Filled.FlashAuto
                            CameraFlashMode.ON -> Icons.Filled.FlashOn
                            CameraFlashMode.OFF -> Icons.Filled.FlashOff
                        }
                        val tint = if (flashMode == CameraFlashMode.ON) PlataColors.MechanicalRedGlow else PlataColors.TextPrimary.copy(alpha = 0.85f)
                        Icon(icon, contentDescription = tr("闪光灯"), tint = tint, modifier = Modifier.size(13.dp))
                        Text(flashMode.code, color = tint, fontSize = 8.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                    }
                }

                // Center Massive Horizontal Monochrome Rangefinder Viewfinder (strictly bounded for square foldables)
                BoxWithConstraints(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .padding(horizontal = 8.dp, vertical = 6.dp),
                    contentAlignment = Alignment.Center
                ) {
                    val targetRatio = effectiveAspectRatio.ratio.coerceAtLeast(0.4f)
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
                            .clip(RoundedCornerShape(8.dp))
                            .background(PlataColors.ChassisRecessed)
                            .border(0.75.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(8.dp))
                            .pointerInput(isDrawerOpen, isEvVernierOpen) {
                                detectTapGestures(
                                    onTap = { tapOffset ->
                                        if (isDrawerOpen || isEvVernierOpen) {
                                            isDrawerOpen = false
                                            isEvVernierOpen = false
                                        } else {
                                            val nx = (tapOffset.x / size.width.coerceAtLeast(1)).coerceIn(0.04f, 0.96f)
                                            val ny = (tapOffset.y / size.height.coerceAtLeast(1)).coerceIn(0.04f, 0.96f)
                                            triggerSpotFocus(nx, ny)
                                        }
                                    },
                                    onDoubleTap = {
                                        if (isDrawerOpen || isEvVernierOpen) {
                                            isDrawerOpen = false
                                            isEvVernierOpen = false
                                        } else {
                                            triggerCenterFocusReset()
                                        }
                                    },
                                    onLongPress = {
                                        if (!isDrawerOpen) {
                                            isHoldingOriginal = true
                                            onOriginalHoldChange(true)
                                        }
                                    },
                                    onPress = {
                                        tryAwaitRelease()
                                        if (isHoldingOriginal) {
                                            isHoldingOriginal = false
                                            onOriginalHoldChange(false)
                                        }
                                    }
                                )
                            }
                    ) {
                        PlataGLViewport(
                            bitmap = currentNegative,
                            params = params.copy(aspectRatio = effectiveAspectRatio),
                            useExternalCamera = isLiveCameraActive && hasCameraPermission,
                            modifier = Modifier.fillMaxSize(),
                            onSurfaceTextureReady = onSurfaceTextureReady,
                            onSurfaceTextureDestroyed = onSurfaceTextureDestroyed,
                            onRendererCreated = onRendererCreated,
                            onGpuRendererDetected = onGpuRendererDetected
                        )
                        ViewfinderCornerMarks(modifier = Modifier.fillMaxSize())
                        RangefinderBrightlineOverlay(focal = framelineFocal, modifier = Modifier.fillMaxSize())
                        if (horizonLevelEnabled && !horizonIsFlat) {
                            OpticalHorizonReticleOverlay(
                                rollDegrees = horizonRollDegrees,
                                isLevel = horizonIsLevel,
                                modifier = Modifier.align(Alignment.Center)
                            )
                        }
                        focusReticleNorm?.let { norm ->
                            if (focusReticleAlpha.value > 0.01f) {
                                RangefinderFocusReticleOverlay(
                                    normPoint = norm,
                                    label = if (focusReticleIsCenterReset) "AF · CENTER" else if (isAeLocked) "AF · AE-L" else "AF · SPOT",
                                    isAeLocked = isAeLocked,
                                    isCenterReset = focusReticleIsCenterReset,
                                    scale = focusReticleScale.value,
                                    alpha = focusReticleAlpha.value,
                                    modifier = Modifier.fillMaxSize()
                                )
                            }
                        }
                        if (selfTimerRemaining > 0) {
                            SelfTimerCountdownBadge(
                                remaining = selfTimerRemaining,
                                modifier = Modifier.align(Alignment.Center)
                            )
                        }

                        // Bottom-left Snap Focus pill ONLY (RAW pipeline moved to Settings + Guide)
                        Row(
                            modifier = Modifier
                                .align(Alignment.BottomCenter)
                                .fillMaxWidth()
                                .padding(horizontal = 22.dp, vertical = 16.dp),
                            horizontalArrangement = Arrangement.Start
                        ) {
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(14.dp))
                                    .background(Color.Black.copy(alpha = 0.65f))
                                    .border(0.8.dp, if (snapFocusMode == SnapFocusMode.AF) Color.White.copy(alpha = 0.18f) else Color(0xAAFFD60A), RoundedCornerShape(14.dp))
                                    .clickable {
                                        audio.playSwitchSnap()
                                        onCycleSnapFocus()
                                    }
                                    .padding(horizontal = 9.dp, vertical = 4.dp)
                            ) {
                                Text(snapFocusMode.shortLabel, color = if (snapFocusMode == SnapFocusMode.AF) Color.White else Color(0xFFFFD60A), fontSize = 10.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                            }
                        }

                        if (curtainAlpha > 0.01f) {
                            Box(modifier = Modifier.fillMaxSize().background(Color.Black.copy(alpha = curtainAlpha)))
                        }
                    }

                    if (!statusBanner.isNullOrEmpty()) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.TopCenter)
                                .padding(top = 10.dp)
                                .clip(RoundedCornerShape(16.dp))
                                .background(Color(0xDD141518))
                                .border(0.8.dp, PlataColors.MechanicalRed.copy(alpha = 0.75f), RoundedCornerShape(16.dp))
                                .padding(horizontal = 12.dp, vertical = 5.dp)
                        ) {
                            Text(statusBanner, color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
                        }
                    }

                    // Floating Film & Optical Filter Drawer or Horizontal EV Vernier inside center viewfinder
                    if (isEvVernierOpen) {
                        HorizontalEvVernierDrawer(
                            evBias = evBias,
                            audio = audio,
                            onEvChange = onEvChange,
                            modifier = Modifier
                                .align(Alignment.BottomCenter)
                                .widthIn(max = 460.dp)
                                .fillMaxWidth()
                                .padding(horizontal = 10.dp, vertical = 6.dp)
                        )
                    } else if (isDrawerOpen) {
                        Column(
                            modifier = Modifier
                                .align(Alignment.BottomCenter)
                                .padding(horizontal = 10.dp, vertical = 6.dp)
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(14.dp))
                                .background(Color(0xF016171C))
                                .border(0.9.dp, Color.White.copy(alpha = 0.18f), RoundedCornerShape(14.dp))
                                .padding(10.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text("FILTER & EMULSION", color = PlataColors.BrushedSilver, fontSize = 9.5.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(Color(0xFF28181A))
                                        .border(0.8.dp, PlataColors.MechanicalRed, RoundedCornerShape(6.dp))
                                        .clickable {
                                            audio.playFilterClick()
                                            isDrawerOpen = false
                                            onOpenFilmCatalog()
                                        }
                                        .padding(horizontal = 8.dp, vertical = 4.dp)
                                ) {
                                    Text(tr("胶卷盒与对比图"), color = Color.White, fontSize = 10.sp, fontWeight = FontWeight.SemiBold)
                                }
                            }
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceEvenly
                            ) {
                                OpticalColorFilter.entries.forEach { f ->
                                    val active = params.colorFilter == f
                                    Column(
                                        modifier = Modifier
                                            .clickable {
                                                audio.playFilterClick()
                                                onSelectFilter(f)
                                            }
                                            .padding(horizontal = 4.dp),
                                        horizontalAlignment = Alignment.CenterHorizontally
                                    ) {
                                        Box(
                                            modifier = Modifier
                                                .size(28.dp)
                                                .clip(CircleShape)
                                                .border(if (active) 2.dp else 0.dp, if (active) PlataColors.BrushedSilver else Color.Transparent, CircleShape),
                                            contentAlignment = Alignment.Center
                                        ) {
                                            OpticalGlassLensBead(filter = f, diameter = 20.dp)
                                        }
                                        Text(f.code, color = if (active) Color.White else PlataColors.TextMuted, fontSize = 9.sp, fontFamily = FontFamily.Monospace)
                                    }
                                }
                            }
                            LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                items(recipes, key = { it.id }) { stock ->
                                    val active = stock.id == selectedRecipe.id
                                    Box(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(6.dp))
                                            .background(if (active) PlataColors.ChassisElevated else PlataColors.ChassisRecessed)
                                            .border(0.8.dp, if (active) Color.White.copy(alpha = 0.7f) else PlataColors.EtchedLine, RoundedCornerShape(6.dp))
                                            .clickable {
                                                audio.playFilmLoad()
                                                onSelectRecipe(stock)
                                            }
                                            .padding(horizontal = 9.dp, vertical = 6.dp)
                                    ) {
                                        Text(stock.name, color = if (active) Color.White else PlataColors.TextSecondary, fontSize = 10.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                                    }
                                }
                            }
                        }
                    }
                }

                // Right Sculpted Anodized Aluminum Thumb-Grip Control Deck
                Column(
                    modifier = Modifier
                        .width(rightDeckW)
                        .fillMaxHeight()
                        .background(Brush.verticalGradient(listOf(Color(0xFF1F2025), PlataColors.ChassisBlack)))
                        .border(0.8.dp, Color.White.copy(alpha = 0.12f))
                        .padding(start = 10.dp, end = 6.dp, top = 12.dp, bottom = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    // Top: 28 / 35 / 50mm CNC Focal Block
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(42.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(PlataColors.ChassisRecessed)
                            .border(0.8.dp, PlataColors.EtchedLine, RoundedCornerShape(10.dp))
                            .padding(3.dp),
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        FramelineFocal.entries.forEach { focal ->
                            val isSel = framelineFocal == focal
                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .fillMaxHeight()
                                    .clip(RoundedCornerShape(7.dp))
                                    .background(if (isSel) Color(0xFF141519) else PlataColors.ChassisElevated)
                                    .border(if (isSel) 1.dp else 0.6.dp, if (isSel) Color.White.copy(alpha = 0.7f) else Color.White.copy(alpha = 0.12f), RoundedCornerShape(7.dp))
                                    .clickable {
                                        audio.playSwitchSnap()
                                        onSelectFrameline(focal)
                                    },
                                contentAlignment = Alignment.Center
                            ) {
                                Text(
                                    text = focal.code,
                                    color = if (isSel) Color.White else PlataColors.TextMuted,
                                    fontSize = 10.5.sp,
                                    fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium,
                                    fontFamily = FontFamily.Monospace
                                )
                            }
                        }
                    }

                    // Row 2: Compact Aspect Format + EV Roller
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .height(42.dp)
                                .clip(RoundedCornerShape(9.dp))
                                .background(PlataColors.ChassisRecessed)
                                .border(0.8.dp, PlataColors.EtchedLine, RoundedCornerShape(9.dp))
                                .clickable {
                                    audio.playSwitchSnap()
                                    onCycleFormat()
                                },
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center
                        ) {
                            Text(effectiveAspectRatio.label, color = Color.White, fontSize = 11.5.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                            Text(tr("画幅"), color = PlataColors.TextMuted, fontSize = 8.5.sp)
                        }
                        // Precision Stepped EV Control ([ - ] | EV +0.0 | [ + ])
                        val isEvOff2 = abs(evBias) > 0.05f
                        Row(
                            modifier = Modifier
                                .weight(1.18f)
                                .height(42.dp)
                                .cncRecessedWell(
                                    cornerRadius = 9.dp,
                                    strokeColor = if (isEvVernierOpen) PlataMaterialColors.SatinSilverLight.copy(alpha = 0.55f) else if (isEvOff2) PlataMaterialColors.CrimsonAccent.copy(alpha = 0.55f) else Color.White.copy(alpha = 0.08f)
                                )
                                .padding(3.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(2.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .width(24.dp)
                                    .fillMaxHeight()
                                    .sculptedKeyBackground(cornerRadius = 6.dp)
                                    .clip(RoundedCornerShape(6.dp))
                                    .clickable { stepEv(-0.3f) },
                                contentAlignment = Alignment.Center
                            ) {
                                Text("−", color = if (evBias <= -1.95f) PlataMaterialColors.DimEngraving.copy(alpha = 0.4f) else Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                            }
                            Column(
                                modifier = Modifier
                                    .weight(1f)
                                    .fillMaxHeight()
                                    .pointerInput(evBias, isEvVernierOpen) {
                                        detectTapGestures(
                                            onDoubleTap = {
                                                audio.playVernierZero()
                                                onEvChange(0f)
                                            },
                                            onTap = { toggleEvVernier() }
                                        )
                                    },
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.Center
                            ) {
                                Text("EV", color = if (isEvVernierOpen) PlataMaterialColors.CrimsonReadout else PlataColors.TextMuted, fontSize = 7.5.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                                Text(
                                    text = String.format(Locale.US, "%+.1f", evBias),
                                    color = if (isEvOff2) PlataColors.MechanicalRedGlow else Color.White,
                                    fontSize = 10.5.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1
                                )
                            }
                            Box(
                                modifier = Modifier
                                    .width(24.dp)
                                    .fillMaxHeight()
                                    .sculptedKeyBackground(cornerRadius = 6.dp)
                                    .clip(RoundedCornerShape(6.dp))
                                    .clickable { stepEv(0.3f) },
                                contentAlignment = Alignment.Center
                            ) {
                                Text("+", color = if (evBias >= 1.95f) PlataMaterialColors.DimEngraving.copy(alpha = 0.4f) else Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                            }
                        }
                    }

                    // Row 3: Film + Optical Filter Capsule
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(50.dp)
                            .clip(RoundedCornerShape(25.dp))
                            .background(PlataColors.ChassisRecessed)
                            .border(0.9.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(25.dp))
                            .combinedClickable(
                                onClick = {
                                    audio.playFilterClick()
                                    if (!isDrawerOpen) isEvVernierOpen = false
                                    isDrawerOpen = !isDrawerOpen
                                },
                                onLongClick = {
                                    audio.playFilmLoad()
                                    isDrawerOpen = false
                                    isEvVernierOpen = false
                                    onOpenFilmCatalog()
                                }
                            )
                            .padding(horizontal = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = "${selectedRecipe.name} ${if (isDrawerOpen) "▾" else "▴"}",
                                color = Color.White,
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace,
                                maxLines = 1
                            )
                            Text(trf("滤镜 %@", params.colorFilter.code), color = PlataColors.TextMuted, fontSize = 9.5.sp, fontFamily = FontFamily.Monospace)
                        }
                        OpticalGlassLensBead(filter = params.colorFilter, diameter = 24.dp)
                    }

                    // On tall unfolded foldable portrait (>= 560dp height), turn the middle of the right deck into an
                    // always-visible Leica-style Optical Filter Rack + 10-Emulsion Quick Matrix (zero wasted space!)
                    if (this@BoxWithConstraints.maxHeight >= 560.dp) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(top = 2.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            // 5 Glossy Optical Glass Marbles inline
                            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text(
                                        text = "OPTICAL FILTER",
                                        color = PlataColors.TextMuted,
                                        fontSize = 8.5.sp,
                                        fontWeight = FontWeight.Bold,
                                        fontFamily = FontFamily.Monospace,
                                        letterSpacing = 0.8.sp
                                    )
                                    Text(
                                        text = tr("胶卷盒 ↗"),
                                        color = PlataColors.MechanicalRedGlow,
                                        fontSize = 9.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        modifier = Modifier.clickable {
                                            audio.playFilterClick()
                                            isDrawerOpen = false
                                            onOpenFilmCatalog()
                                        }
                                    )
                                }
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .cncRecessedWell(cornerRadius = 18.dp)
                                        .padding(horizontal = 4.dp, vertical = 4.dp),
                                    horizontalArrangement = Arrangement.SpaceEvenly,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    OpticalColorFilter.entries.forEach { f ->
                                        val active = params.colorFilter == f
                                        Column(
                                            modifier = Modifier
                                                .weight(1f)
                                                .clickable {
                                                    audio.playFilterClick()
                                                    onSelectFilter(f)
                                                },
                                            horizontalAlignment = Alignment.CenterHorizontally,
                                            verticalArrangement = Arrangement.spacedBy(2.dp)
                                        ) {
                                            Box(
                                                modifier = Modifier.size(26.dp),
                                                contentAlignment = Alignment.Center
                                            ) {
                                                if (active) {
                                                    BrushedSilverFilterRing(diameter = 25.dp)
                                                }
                                                OpticalGlassLensBead(filter = f, diameter = 18.dp)
                                            }
                                            Text(
                                                text = f.code,
                                                color = if (active) Color.White else PlataMaterialColors.DimEngraving,
                                                fontSize = 7.5.sp,
                                                fontWeight = if (active) FontWeight.Bold else FontWeight.Normal,
                                                fontFamily = FontFamily.Monospace,
                                                maxLines = 1
                                            )
                                        }
                                    }
                                }
                            }

                            // 2-Column Sculpted Quick Emulsion Matrix (first 10 stocks directly reachable in 1 tap!)
                            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                                Text(
                                    text = "EMULSION PRESETS",
                                    color = PlataColors.TextMuted,
                                    fontSize = 8.5.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace,
                                    letterSpacing = 0.8.sp
                                )
                                val quickStocks = recipes.take(10)
                                quickStocks.chunked(2).forEach { pair ->
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                                    ) {
                                        pair.forEach { stock ->
                                            val active = stock.id == selectedRecipe.id
                                            Column(
                                                modifier = Modifier
                                                    .weight(1f)
                                                    .height(36.dp)
                                                    .sculptedKeyBackground(cornerRadius = 7.dp, isDepressed = active)
                                                    .clip(RoundedCornerShape(7.dp))
                                                    .clickable {
                                                        audio.playFilmLoad()
                                                        onSelectRecipe(stock)
                                                    }
                                                    .padding(horizontal = 7.dp),
                                                verticalArrangement = Arrangement.Center
                                            ) {
                                                Row(
                                                    verticalAlignment = Alignment.CenterVertically,
                                                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                                                ) {
                                                    Text(
                                                        text = stock.name,
                                                        color = if (active) Color.White else PlataMaterialColors.EngravedLabel,
                                                        fontSize = 9.sp,
                                                        fontWeight = FontWeight.Bold,
                                                        fontFamily = FontFamily.Monospace,
                                                        maxLines = 1
                                                    )
                                                    if (active) {
                                                        CrimsonPilotDot(size = 4.dp, glow = false)
                                                    }
                                                }
                                                Text(
                                                    text = if (stock.isCustom) tr("暗房配方") else tr(stock.displayNameZh),
                                                    color = PlataMaterialColors.DimEngraving,
                                                    fontSize = 8.sp,
                                                    maxLines = 1
                                                )
                                            }
                                        }
                                        if (pair.size == 1) {
                                            Spacer(modifier = Modifier.weight(1f))
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Spacer(modifier = Modifier.weight(1f))

                    // Row 4: Left Vertical Column (Gallery + Darkroom) | Right Massive 100dp Silver Shutter pushed to thumb edge
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(start = 2.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(
                            verticalArrangement = Arrangement.spacedBy(12.dp),
                            horizontalAlignment = Alignment.CenterHorizontally
                        ) {
                            val bwColorFilter = remember { ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(0f) }) }
                            Box(
                                modifier = Modifier
                                    .size(52.dp)
                                    .cncRecessedWell(
                                        cornerRadius = 9.dp,
                                        strokeColor = if (printQuickPulseActive) PlataMaterialColors.CrimsonAccent.copy(alpha = 0.90f) else Color.White.copy(alpha = 0.10f)
                                    )
                                    .clickable {
                                        audio.playFilterClick()
                                        onOpenPrintRoom()
                                    }
                                    .padding(3.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                if (currentNegative != null && !currentNegative.isRecycled) {
                                    Image(
                                        bitmap = currentNegative.asImageBitmap(),
                                        contentDescription = tr("一键进入出片台装裱与分享"),
                                        contentScale = ContentScale.Crop,
                                        colorFilter = bwColorFilter,
                                        modifier = Modifier.fillMaxSize().clip(RoundedCornerShape(6.dp))
                                    )
                                } else {
                                    Text("$negativeCount", color = PlataColors.TextMuted, fontSize = 11.sp, fontFamily = FontFamily.Monospace)
                                }
                                Box(
                                    modifier = Modifier
                                        .align(Alignment.BottomCenter)
                                        .padding(bottom = 1.dp)
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(if (printQuickPulseActive) PlataMaterialColors.CrimsonAccent else Color.Black.copy(alpha = 0.80f))
                                        .border(0.5.dp, Color.White.copy(alpha = if (printQuickPulseActive) 0.45f else 0.22f), RoundedCornerShape(6.dp))
                                        .padding(horizontal = 4.dp, vertical = 0.5.dp)
                                ) {
                                    Text(
                                        text = "PRINT",
                                        color = Color.White,
                                        fontSize = 6.5.sp,
                                        fontWeight = FontWeight.Bold,
                                        fontFamily = FontFamily.Monospace,
                                        letterSpacing = 0.5.sp,
                                        maxLines = 1
                                    )
                                }
                            }

                            Box(
                                modifier = Modifier
                                    .size(52.dp)
                                    .clip(CircleShape)
                                    .background(Color(0xFF0A0A0D))
                                    .border(
                                        1.2.dp,
                                        Brush.linearGradient(listOf(Color.Black.copy(alpha = 0.95f), Color.White.copy(alpha = 0.26f))),
                                        CircleShape
                                    )
                                    .clickable {
                                        audio.playFilterClick()
                                        onOpenDarkroom()
                                    },
                                contentAlignment = Alignment.Center
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(44.dp)
                                        .clip(CircleShape)
                                        .background(
                                            Brush.radialGradient(
                                                colors = listOf(Color(0xFF35373D), Color(0xFF1C1D22), Color(0xFF0F1013))
                                            )
                                        )
                                        .border(0.9.dp, Color.White.copy(alpha = 0.18f), CircleShape),
                                    contentAlignment = Alignment.Center
                                ) {
                                    SafelightBeaconVectorIcon(size = 18.dp)
                                }
                            }
                        }

                        Box(
                            modifier = Modifier.size(102.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            LatheTurnedShutterButton(
                                onClick = onShutterPressed,
                                modifier = Modifier.graphicsLayer(scaleX = 1.14f, scaleY = 1.14f)
                            )
                        }
                    }
                }
            }
        } else {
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
                horizontalArrangement = Arrangement.spacedBy(4.5.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(5.dp)
                        .clip(CircleShape)
                        .background(PlataColors.MechanicalRed)
                )
                Text(
                    text = "AG47",
                    color = Color.White,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = 1.2.sp,
                    maxLines = 1
                )
                Text(
                    text = "· ${if (isLiveCameraActive) liveIso else selectedRecipe.iso}",
                    color = PlataColors.TextMuted,
                    fontSize = 10.5.sp,
                    fontWeight = FontWeight.Medium,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1
                )
                // Explicit Super-Snap Dark-Field Console toggle (Zero hidden features)
                Row(
                    modifier = Modifier
                        .height(26.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(Color.White.copy(alpha = 0.06f))
                        .border(0.75.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(6.dp))
                        .clickable {
                            audio.playSwitchSnap()
                            onOpenSuperSnap()
                        }
                        .padding(horizontal = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .size(5.dp)
                            .clip(CircleShape)
                            .background(Color(0xFFD93025))
                    )
                    Text(
                        text = "SNAP",
                        color = PlataColors.TextPrimary.copy(alpha = 0.92f),
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }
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
                        text = if (isAeLocked) "AE·L" else "AE",
                        color = if (isAeLocked) Color(0xFFFFD60A) else PlataColors.TextMuted,
                        fontSize = 10.sp,
                        fontWeight = if (isAeLocked) FontWeight.Bold else FontWeight.Medium,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }
                Row(
                    modifier = Modifier
                        .height(48.dp)
                        .clickable {
                            audio.playSwitchSnap()
                            onCycleSelfTimer()
                        }
                        .padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    val timerTint = if (selfTimerMode == SelfTimerMode.OFF) PlataColors.TextMuted else PlataColors.WarmGoldHighlight
                    SelfTimerVectorIcon(tint = timerTint, size = 12.dp)
                    if (selfTimerMode != SelfTimerMode.OFF) {
                        Text(
                            text = selfTimerMode.shortLabel,
                            color = timerTint,
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                    }
                }
            }

            // Center: pure live shutter speed telemetry (Focal & Format moved to lower CNC deck)
            Text(
                text = liveShutterLabel,
                color = PlataColors.TextPrimary.copy(alpha = 0.90f),
                fontSize = 12.sp,
                fontWeight = FontWeight.Medium,
                fontFamily = FontFamily.Monospace,
                maxLines = 1
            )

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
                            text = when {
                                params.showZoneMap -> "Z·M"
                                params.showHighlightZebra -> "Z"
                                else -> "Z"
                            },
                            color = when {
                                params.showZoneMap -> Color(0xFFFFD60A)
                                params.showHighlightZebra -> PlataColors.MechanicalRedGlow
                                else -> PlataColors.TextMuted
                            },
                            fontSize = 10.5.sp,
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
                    Icon(icon, contentDescription = tr("闪光灯"), tint = tint, modifier = Modifier.size(14.dp))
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
                        contentDescription = tr("诊断与联网更新"),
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

        // Massive edge-to-edge monochrome OpenGL ES 3.0 viewfinder (strictly bounded inside BoxWithConstraints so
        // square unfolded foldables like Galaxy Z Fold NEVER overflow SurfaceView over the Top Bar or Bottom Deck!)
        BoxWithConstraints(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f)
                .padding(horizontal = 8.dp, vertical = 2.dp),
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
                    .clip(RoundedCornerShape(8.dp))
                    .background(PlataColors.ChassisRecessed)
                    .border(0.75.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(8.dp))
                    .pointerInput(isDrawerOpen, isEvVernierOpen) {
                        detectTapGestures(
                            onTap = { tapOffset ->
                                if (isDrawerOpen || isEvVernierOpen) {
                                    isDrawerOpen = false
                                    isEvVernierOpen = false
                                } else {
                                    val nx = (tapOffset.x / size.width.coerceAtLeast(1)).coerceIn(0.04f, 0.96f)
                                    val ny = (tapOffset.y / size.height.coerceAtLeast(1)).coerceIn(0.04f, 0.96f)
                                    triggerSpotFocus(nx, ny)
                                }
                            },
                            onDoubleTap = {
                                if (isDrawerOpen || isEvVernierOpen) {
                                    isDrawerOpen = false
                                    isEvVernierOpen = false
                                } else {
                                    triggerCenterFocusReset()
                                }
                            },
                            onLongPress = {
                                if (!isDrawerOpen) {
                                    isHoldingOriginal = true
                                    onOriginalHoldChange(true)
                                }
                            },
                            onPress = {
                                tryAwaitRelease()
                                if (isHoldingOriginal) {
                                    isHoldingOriginal = false
                                    onOriginalHoldChange(false)
                                }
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
                if (horizonLevelEnabled && !horizonIsFlat) {
                    OpticalHorizonReticleOverlay(
                        rollDegrees = horizonRollDegrees,
                        isLevel = horizonIsLevel,
                        modifier = Modifier.align(Alignment.Center)
                    )
                }
                focusReticleNorm?.let { norm ->
                    if (focusReticleAlpha.value > 0.01f) {
                        RangefinderFocusReticleOverlay(
                            normPoint = norm,
                            label = if (focusReticleIsCenterReset) "AF · CENTER" else if (isAeLocked) "AF · AE-L" else "AF · SPOT",
                            isAeLocked = isAeLocked,
                            isCenterReset = focusReticleIsCenterReset,
                            scale = focusReticleScale.value,
                            alpha = focusReticleAlpha.value,
                            modifier = Modifier.fillMaxSize()
                        )
                    }
                }
                if (selfTimerRemaining > 0) {
                    SelfTimerCountdownBadge(
                        remaining = selfTimerRemaining,
                        modifier = Modifier.align(Alignment.Center)
                    )
                }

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
                            text = tr("点击授权相机实时黑白取景"),
                            color = Color.White,
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                } else if (hasUpdateAvailable && statusBanner.isNullOrEmpty()) {
                    Row(
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .padding(top = 12.dp)
                            .clip(RoundedCornerShape(16.dp))
                            .background(Color(0xE0141518))
                            .border(0.9.dp, PlataMaterialColors.CrimsonAccent.copy(alpha = 0.85f), RoundedCornerShape(16.dp))
                            .clickable {
                                audio.playFilterClick()
                                onOpenDiagnostics()
                            }
                            .padding(horizontal = 12.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        CrimsonPilotDot(size = 5.5.dp, glow = true)
                        Text(
                            text = tr("发现新版 OTA · 点此一键在线升级"),
                            color = Color.White,
                            fontSize = 11.sp,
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
                                text = tr("正色乳剂不感红光 · 轻点切至 Y2"),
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

                // Street-shooting thumb-zone bottom viewfinder HUD: Snap Focus (AF/1.5m/3m/∞) ONLY (RAW moved to Settings + Guide)
                Row(
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .fillMaxWidth()
                        .padding(horizontal = 22.dp, vertical = 18.dp),
                    horizontalArrangement = Arrangement.Start,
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
                }
            }

            // Expandable Full-Width Horizontal Knurled EV Vernier Ruler (-2.0 .. +2.0 EV)
            androidx.compose.animation.AnimatedVisibility(
                visible = isEvVernierOpen,
                enter = slideInVertically(
                    animationSpec = spring(dampingRatio = 0.86f, stiffness = 440f),
                    initialOffsetY = { it / 4 }
                ) + fadeIn(animationSpec = tween(durationMillis = 150)),
                exit = slideOutVertically(
                    animationSpec = tween(durationMillis = 140),
                    targetOffsetY = { it / 6 }
                ) + fadeOut(animationSpec = tween(durationMillis = 120)),
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .widthIn(max = 520.dp)
                    .fillMaxWidth()
                    .padding(horizontal = 6.dp, vertical = 6.dp)
            ) {
                HorizontalEvVernierDrawer(
                    evBias = evBias,
                    audio = audio,
                    onEvChange = onEvChange,
                    modifier = Modifier.fillMaxWidth()
                )
            }

            // 1:1 iOS Floating Sculpted Anodized Aluminum Collapsible Drawer anchored over the full viewfinder stage
            // (hoisted outside the aspect-fitted SurfaceView Box so it NEVER clips on square foldables!)
            androidx.compose.animation.AnimatedVisibility(
                visible = isDrawerOpen,
                enter = slideInVertically(
                    animationSpec = spring(dampingRatio = 0.86f, stiffness = 440f),
                    initialOffsetY = { it / 4 }
                ) + fadeIn(animationSpec = tween(durationMillis = 150)),
                exit = slideOutVertically(
                    animationSpec = tween(durationMillis = 140),
                    targetOffsetY = { it / 6 }
                ) + fadeOut(animationSpec = tween(durationMillis = 120)),
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .widthIn(max = 520.dp)
                    .fillMaxWidth()
                    .padding(horizontal = 6.dp, vertical = 6.dp)
            ) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .shadow(18.dp, RoundedCornerShape(16.dp))
                            .clip(RoundedCornerShape(16.dp))
                            .anodizedDeckBackground(topHairline = true)
                            .border(
                                width = 1.dp,
                                brush = Brush.linearGradient(
                                    listOf(Color.White.copy(alpha = 0.28f), Color.White.copy(alpha = 0.06f), Color.Black.copy(alpha = 0.85f))
                                ),
                                shape = RoundedCornerShape(16.dp)
                            )
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                CrimsonPilotDot(size = 5.5.dp, glow = false)
                                Text(
                                    text = "OPTICAL FILTER & EMULSION",
                                    color = PlataMaterialColors.SatinSilverLight,
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace,
                                    letterSpacing = 1.sp
                                )
                            }
                            Row(
                                modifier = Modifier
                                    .height(30.dp)
                                    .sculptedKeyBackground(cornerRadius = 7.dp, isCrimsonAccented = true)
                                    .clip(RoundedCornerShape(7.dp))
                                    .clickable {
                                        audio.playFilterClick()
                                        isDrawerOpen = false
                                        onOpenFilmCatalog()
                                    }
                                    .padding(horizontal = 10.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                FilmGridVectorIcon(tint = Color.White, size = 10.5.dp)
                                Text(text = tr("胶卷盒与对比图"), color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }

                        // 5 glossy optical glass marbles in deeply milled CNC capsule trough (codes engraved above)
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 8.dp)
                            ) {
                                OpticalColorFilter.entries.forEach { f ->
                                    val active = params.colorFilter == f
                                    Text(
                                        text = f.code,
                                        color = if (active) Color.White else PlataMaterialColors.DimEngraving,
                                        fontSize = 10.5.sp,
                                        fontWeight = if (active) FontWeight.Bold else FontWeight.Normal,
                                        fontFamily = FontFamily.Monospace,
                                        modifier = Modifier.weight(1f),
                                        textAlign = androidx.compose.ui.text.style.TextAlign.Center
                                    )
                                }
                            }

                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .cncRecessedWell(cornerRadius = 23.dp)
                                    .padding(horizontal = 8.dp, vertical = 4.dp),
                                horizontalArrangement = Arrangement.SpaceEvenly,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                OpticalColorFilter.entries.forEach { f ->
                                    val active = params.colorFilter == f
                                    Box(
                                        modifier = Modifier
                                            .weight(1f)
                                            .height(38.dp)
                                            .clickable {
                                                audio.playFilterClick()
                                                onSelectFilter(f)
                                            },
                                        contentAlignment = Alignment.Center
                                    ) {
                                        if (active) {
                                            BrushedSilverFilterRing(diameter = 32.dp)
                                        }
                                        OpticalGlassLensBead(filter = f, diameter = 24.dp)
                                    }
                                }
                            }
                        }

                        // Quick dual-line sculpted CNC film emulsion chips (crisp displayNameZh, zero truncation)
                        LazyRow(horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                            items(recipes, key = { it.id }) { stock ->
                                val active = stock.id == selectedRecipe.id
                                Column(
                                    modifier = Modifier
                                        .width(102.dp)
                                        .height(46.dp)
                                        .sculptedKeyBackground(cornerRadius = 8.dp, isDepressed = active)
                                        .clip(RoundedCornerShape(8.dp))
                                        .clickable {
                                            audio.playFilmLoad()
                                            onSelectRecipe(stock)
                                        }
                                        .padding(horizontal = 10.dp),
                                    verticalArrangement = Arrangement.Center
                                ) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                                    ) {
                                        Text(
                                            text = stock.name,
                                            color = if (active) Color.White else PlataMaterialColors.EngravedLabel,
                                            fontSize = 11.sp,
                                            fontWeight = FontWeight.Bold,
                                            fontFamily = FontFamily.Monospace,
                                            maxLines = 1
                                        )
                                        if (active) {
                                            CrimsonPilotDot(size = 4.5.dp, glow = false)
                                        }
                                    }
                                    Text(
                                        text = if (stock.isCustom) tr("暗房配方") else tr(stock.displayNameZh),
                                        color = PlataMaterialColors.DimEngraving,
                                        fontSize = 10.sp,
                                        maxLines = 1
                                    )
                                }
                            }
                        }
                    }
                }
        }

        // 1:1 iOS Sculpted Matte-Black Anodized Aluminum Camera Deck (ergonomically centered on wide foldables)
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .anodizedDeckBackground(topHairline = true),
            contentAlignment = Alignment.Center
        ) {
        Column(
            modifier = Modifier
                .widthIn(max = 540.dp)
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            // Row 0: Thumb-zone Machined Tactile Strip — 28/35/50mm CNC Focal Block | Aspect Format Key
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                // 3-position CNC Milled Focal Length Selector (28 / 35 / 50mm)
                Row(
                    modifier = Modifier
                        .weight(1.22f)
                        .height(44.dp)
                        .cncRecessedWell(cornerRadius = 10.dp)
                        .padding(3.5.dp),
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    FramelineFocal.entries.forEach { focal ->
                        val active = framelineFocal == focal
                        val focalInteraction = remember { MutableInteractionSource() }
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxSize()
                                .machinedPressFeedback(focalInteraction, pressedScale = 0.96f, pressTravelDp = 0.6.dp)
                                .sculptedKeyBackground(cornerRadius = 7.dp, isDepressed = active)
                                .clip(RoundedCornerShape(7.dp))
                                .clickable(interactionSource = focalInteraction, indication = null) {
                                    if (framelineFocal != focal) {
                                        audio.playFilterClick()
                                        onSelectFrameline(focal)
                                    }
                                },
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center
                        ) {
                            Row(verticalAlignment = Alignment.Bottom) {
                                Text(
                                    text = focal.shortLabel,
                                    color = if (active) Color.White else PlataMaterialColors.DimEngraving,
                                    fontSize = 12.sp,
                                    fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1
                                )
                                Text(
                                    text = "mm",
                                    color = if (active) PlataMaterialColors.SatinSilverMid else PlataMaterialColors.DimEngraving.copy(alpha = 0.75f),
                                    fontSize = 7.5.sp,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1
                                )
                            }
                            Spacer(modifier = Modifier.height(2.5.dp))
                            Box(
                                modifier = Modifier
                                    .width(if (active) 14.dp else 6.dp)
                                    .height(2.dp)
                                    .clip(RoundedCornerShape(1.dp))
                                    .background(
                                        when {
                                            active && focal == FramelineFocal.MM28 -> PlataMaterialColors.SatinSilverLight
                                            active -> Color(0xFFFFD60A)
                                            else -> Color.White.copy(alpha = 0.12f)
                                        }
                                    )
                            )
                        }
                    }
                }

                // Machined Aspect Format Rocker Key (3:4 / 4:3 / 3:2 / 1:1 / 16:9) with aspect icon & 5 step pips
                val ratio = params.aspectRatio.ratio
                val iconW = if (ratio >= 1f) 14.dp else (13f * ratio).coerceAtLeast(9f).dp
                val iconH = if (ratio >= 1f) (14f / ratio).coerceAtLeast(8f).dp else 13.dp
                val fmtInteraction = remember { MutableInteractionSource() }
                Box(
                    modifier = Modifier
                        .weight(0.78f)
                        .height(44.dp)
                        .machinedPressFeedback(fmtInteraction, pressedScale = 0.96f, pressTravelDp = 0.8.dp)
                        .cncRecessedWell(cornerRadius = 10.dp)
                        .padding(3.5.dp)
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxSize()
                            .sculptedKeyBackground(cornerRadius = 7.dp)
                            .clip(RoundedCornerShape(7.dp))
                            .clickable(interactionSource = fmtInteraction, indication = null) {
                                audio.playSwitchSnap()
                                onCycleFormat()
                            }
                            .padding(horizontal = 9.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(7.dp)
                    ) {
                        Box(
                            modifier = Modifier.size(16.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Box(
                                modifier = Modifier
                                    .width(iconW)
                                    .height(iconH)
                                    .border(1.15.dp, PlataMaterialColors.SatinSilverLight.copy(alpha = 0.90f), RoundedCornerShape(2.dp))
                            )
                        }
                        Column(verticalArrangement = Arrangement.spacedBy(2.5.dp)) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Text(
                                    text = params.aspectRatio.label,
                                    color = Color.White,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1
                                )
                                Text(
                                    text = tr("画幅"),
                                    color = PlataMaterialColors.DimEngraving,
                                    fontSize = 9.sp,
                                    maxLines = 1
                                )
                            }
                            Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                                com.plata.darkroom.model.EaselAspectRatio.entries.forEach { fmt ->
                                    val isOn = fmt == params.aspectRatio
                                    Box(
                                        modifier = Modifier
                                            .width(if (isOn) 10.dp else 4.dp)
                                            .height(2.dp)
                                            .clip(RoundedCornerShape(1.dp))
                                            .background(if (isOn) PlataMaterialColors.CrimsonReadout else Color.White.copy(alpha = 0.18f))
                                    )
                                }
                            }
                        }
                    }
                }
            }

            // Row 1: 1:1 iOS Left Reversed 3D Diamond-Knurled EV Control (with pointer + milled window + 5-stop scale) | Right Film + Optical Glass Filter Capsule
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                // Precision Stepped EV Control ([ - ] | EV +0.0 Window | [ + ]) + Tap center for Full-Width Horizontal Vernier
                val isEvOffset = abs(evBias) > 0.05f
                val minusInteraction = remember { MutableInteractionSource() }
                val plusInteraction = remember { MutableInteractionSource() }
                Row(
                    modifier = Modifier
                        .width(152.dp)
                        .height(56.dp)
                        .cncRecessedWell(
                            cornerRadius = 10.dp,
                            strokeColor = if (isEvVernierOpen) PlataMaterialColors.SatinSilverLight.copy(alpha = 0.55f) else if (isEvOffset) PlataMaterialColors.CrimsonAccent.copy(alpha = 0.55f) else Color.White.copy(alpha = 0.08f)
                        )
                        .padding(4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(3.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .width(34.dp)
                            .fillMaxHeight()
                            .machinedPressFeedback(minusInteraction, pressedScale = 0.93f, pressTravelDp = 0.8.dp)
                            .sculptedKeyBackground(cornerRadius = 7.dp)
                            .clip(RoundedCornerShape(7.dp))
                            .clickable(interactionSource = minusInteraction, indication = null) { stepEv(-0.3f) },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = "−",
                            color = if (evBias <= -1.95f) PlataMaterialColors.DimEngraving.copy(alpha = 0.38f) else PlataMaterialColors.SatinSilverLight,
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }

                    // Center deeply milled EV numeric readout window (Tap -> horizontal vernier; Double-tap -> 0.0 EV)
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .clip(RoundedCornerShape(6.dp))
                            .background(Color(0xFF17181B))
                            .border(
                                0.9.dp,
                                Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.95f), Color.White.copy(alpha = 0.18f))),
                                RoundedCornerShape(6.dp)
                            )
                            .pointerInput(evBias, isEvVernierOpen) {
                                detectTapGestures(
                                    onDoubleTap = {
                                        audio.playVernierZero()
                                        onEvChange(0f)
                                    },
                                    onTap = { toggleEvVernier() }
                                )
                            }
                            .padding(vertical = 3.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.SpaceEvenly
                    ) {
                        Text(
                            text = if (isEvVernierOpen) "EV ▾" else "EV ▴",
                            color = if (isEvVernierOpen) PlataMaterialColors.CrimsonReadout else PlataMaterialColors.DimEngraving,
                            fontSize = 8.sp,
                            lineHeight = 9.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 0.8.sp
                        )
                        Text(
                            text = String.format(Locale.US, "%+.1f", evBias),
                            color = if (isEvOffset) PlataMaterialColors.CrimsonReadout else PlataMaterialColors.EngravedLabel,
                            fontSize = 13.sp,
                            lineHeight = 14.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(3.5.dp),
                            verticalAlignment = Alignment.Bottom
                        ) {
                            (-2..2).forEach { stop ->
                                val active = evBias.roundToInt() == stop
                                Box(
                                    modifier = Modifier
                                        .width(if (stop == 0) 2.dp else 1.2.dp)
                                        .height(if (stop == 0) 5.dp else 3.2.dp)
                                        .clip(RoundedCornerShape(0.6.dp))
                                        .background(
                                            when {
                                                stop == 0 -> PlataMaterialColors.CrimsonAccent
                                                active -> PlataMaterialColors.SatinSilverLight
                                                else -> Color.White.copy(alpha = 0.24f)
                                            }
                                        )
                                )
                            }
                        }
                    }

                    Box(
                        modifier = Modifier
                            .width(34.dp)
                            .fillMaxHeight()
                            .machinedPressFeedback(plusInteraction, pressedScale = 0.93f, pressTravelDp = 0.8.dp)
                            .sculptedKeyBackground(cornerRadius = 7.dp)
                            .clip(RoundedCornerShape(7.dp))
                            .clickable(interactionSource = plusInteraction, indication = null) { stepEv(0.3f) },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = "+",
                            color = if (evBias >= 1.95f) PlataMaterialColors.DimEngraving.copy(alpha = 0.38f) else PlataMaterialColors.SatinSilverLight,
                            fontSize = 16.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }

                // 1:1 iOS Right Collapsible Sculpted Film + Optical Filter Recessed Capsule
                val capsuleInteraction = remember { MutableInteractionSource() }
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .height(56.dp)
                        .machinedPressFeedback(capsuleInteraction, pressedScale = 0.97f, pressTravelDp = 0.8.dp)
                        .cncRecessedWell(
                            cornerRadius = 28.dp,
                            strokeColor = if (isDrawerOpen) PlataMaterialColors.SatinSilverLight.copy(alpha = 0.55f) else Color.White.copy(alpha = 0.08f)
                        )
                        .clip(RoundedCornerShape(28.dp))
                        .combinedClickable(
                            interactionSource = capsuleInteraction,
                            indication = null,
                            onClick = {
                                audio.playFilterClick()
                                if (!isDrawerOpen) isEvVernierOpen = false
                                isDrawerOpen = !isDrawerOpen
                            },
                            onLongClick = {
                                audio.playFilmLoad()
                                isDrawerOpen = false
                                isEvVernierOpen = false
                                onOpenFilmCatalog()
                            }
                        )
                        .padding(horizontal = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Column(
                        modifier = Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        Text(
                            text = "${selectedRecipe.name} ${if (isDrawerOpen) "▾" else "▴"}",
                            color = PlataMaterialColors.EngravedLabel,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                        Text(
                            text = trf("滤镜 %@", params.colorFilter.code),
                            color = PlataMaterialColors.DimEngraving,
                            fontSize = 10.sp,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                    }
                    Box(contentAlignment = Alignment.Center) {
                        BrushedSilverFilterRing(diameter = 30.dp)
                        OpticalGlassLensBead(filter = params.colorFilter, diameter = 23.dp)
                    }
                }
            }

            // Row 2: 1:1 iOS Swapped Golden Triangle — LEFT: Deeply Milled Monochrome Pocket | CENTER: 90dp Lathe-Turned Shutter | RIGHT: Domed Crimson Safelight Darkroom
            val bwFilter = remember { ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(0f) }) }
            val pocketInteraction = remember { MutableInteractionSource() }
            val darkroomInteraction = remember { MutableInteractionSource() }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                // LEFT: Deeply milled square recessed thumbnail pocket -> 1-Tap Direct Jump to Print Room (出片台)
                Box(
                    modifier = Modifier
                        .size(56.dp)
                        .machinedPressFeedback(pocketInteraction, pressedScale = 0.95f, pressTravelDp = 1.dp)
                        .shadow(if (printQuickPulseActive) 6.dp else 3.dp, RoundedCornerShape(10.dp))
                        .cncRecessedWell(
                            cornerRadius = 10.dp,
                            strokeColor = if (printQuickPulseActive) PlataMaterialColors.CrimsonAccent.copy(alpha = 0.90f) else Color.White.copy(alpha = 0.10f)
                        )
                        .clickable(interactionSource = pocketInteraction, indication = null) {
                            audio.playFilterClick()
                            onOpenPrintRoom()
                        }
                        .padding(3.5.dp),
                    contentAlignment = Alignment.Center
                ) {
                    if (currentNegative != null && !currentNegative.isRecycled) {
                        Image(
                            bitmap = currentNegative.asImageBitmap(),
                            contentDescription = tr("一键进入出片台装裱与分享"),
                            contentScale = ContentScale.Crop,
                            colorFilter = bwFilter,
                            modifier = Modifier
                                .fillMaxSize()
                                .clip(RoundedCornerShape(6.5.dp))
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
                            .align(Alignment.BottomCenter)
                            .padding(bottom = 1.dp)
                            .clip(RoundedCornerShape(6.dp))
                            .background(if (printQuickPulseActive) PlataMaterialColors.CrimsonAccent else Color.Black.copy(alpha = 0.80f))
                            .border(0.5.dp, Color.White.copy(alpha = if (printQuickPulseActive) 0.45f else 0.22f), RoundedCornerShape(6.dp))
                            .padding(horizontal = 5.dp, vertical = 1.dp)
                    ) {
                        Text(
                            text = "PRINT",
                            color = Color.White,
                            fontSize = 6.8.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 0.5.sp,
                            maxLines = 1
                        )
                    }
                }

                // CENTER: Massive 90dp Concentric Lathe-Turned Brushed Silver Shutter with Concave Crimson Dimple
                LatheTurnedShutterButton(
                    outerDiameter = 90.dp,
                    onClick = {
                        isDrawerOpen = false
                        isEvVernierOpen = false
                        onShutterPressed()
                    }
                )

                // RIGHT: 1:1 iOS Pure Circular Sculpted Crimson Safelight Darkroom Entry Button
                Box(
                    modifier = Modifier
                        .size(58.dp)
                        .machinedPressFeedback(darkroomInteraction, pressedScale = 0.94f, pressTravelDp = 1.5.dp)
                        .clip(CircleShape)
                        .background(Color(0xFF0A0A0D))
                        .border(
                            1.4.dp,
                            Brush.linearGradient(listOf(Color.Black.copy(alpha = 0.95f), Color.White.copy(alpha = 0.26f))),
                            CircleShape
                        )
                        .clickable(interactionSource = darkroomInteraction, indication = null) {
                            audio.playSwitchSnap()
                            onOpenDarkroom()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    // Domed matte-black machined cap
                    Box(
                        modifier = Modifier
                            .size(50.dp)
                            .shadow(3.dp, CircleShape)
                            .clip(CircleShape)
                            .background(
                                Brush.radialGradient(
                                    colors = listOf(Color(0xFF36383E), Color(0xFF1C1D22), Color(0xFF0F1013)),
                                    center = Offset(19f, 15f),
                                    radius = 75f
                                )
                            )
                            .border(
                                0.9.dp,
                                Brush.linearGradient(listOf(Color.White.copy(alpha = 0.22f), Color.Black.copy(alpha = 0.75f))),
                                CircleShape
                            ),
                        contentAlignment = Alignment.Center
                    ) {
                        SafelightBeaconVectorIcon(size = 21.dp)
                    }
                }
            }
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

@Composable
private fun HorizontalEvVernierDrawer(
    evBias: Float,
    audio: PlataAudioHaptics,
    onEvChange: (Float) -> Unit,
    modifier: Modifier = Modifier
) {
    val isOffset = abs(evBias) > 0.05f
    var trackWidthPx by remember { mutableFloatStateOf(300f) }
    val latestEv by androidx.compose.runtime.rememberUpdatedState(evBias)

    Column(
        modifier = modifier
            .shadow(18.dp, RoundedCornerShape(16.dp))
            .clip(RoundedCornerShape(16.dp))
            .anodizedDeckBackground(topHairline = true)
            .border(
                width = 1.dp,
                brush = Brush.linearGradient(
                    listOf(Color.White.copy(alpha = 0.28f), Color.White.copy(alpha = 0.06f), Color.Black.copy(alpha = 0.85f))
                ),
                shape = RoundedCornerShape(16.dp)
            )
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                CrimsonPilotDot(size = 5.5.dp, glow = isOffset)
                Text(
                    text = "EXPOSURE COMPENSATION · EV",
                    color = PlataMaterialColors.SatinSilverLight,
                    fontSize = 9.5.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = 0.9.sp
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    text = String.format(Locale.US, "%+.1f EV", evBias),
                    color = if (isOffset) PlataMaterialColors.CrimsonReadout else Color.White,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace
                )
                Box(
                    modifier = Modifier
                        .height(24.dp)
                        .sculptedKeyBackground(cornerRadius = 6.dp, isCrimsonAccented = isOffset)
                        .clip(RoundedCornerShape(6.dp))
                        .clickable {
                            audio.playVernierZero()
                            onEvChange(0f)
                        }
                        .padding(horizontal = 8.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = "0.0",
                        color = if (isOffset) Color.White else PlataMaterialColors.DimEngraving,
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }

        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 8.dp)
            ) {
                listOf("-2", "-1", "0", "+1", "+2").forEach { lbl ->
                    val isZero = lbl == "0"
                    Text(
                        text = lbl,
                        color = if (isZero) PlataMaterialColors.CrimsonReadout else PlataMaterialColors.DimEngraving,
                        fontSize = 10.sp,
                        fontWeight = if (isZero) FontWeight.Bold else FontWeight.Medium,
                        fontFamily = FontFamily.Monospace,
                        modifier = Modifier.weight(1f),
                        textAlign = androidx.compose.ui.text.style.TextAlign.Center
                    )
                }
            }

            val thumbW = 44.dp
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(40.dp)
                    .onSizeChanged { trackWidthPx = it.width.toFloat().coerceAtLeast(1f) }
                    .pointerInput(Unit) {
                        detectTapGestures(
                            onDoubleTap = {
                                audio.playVernierZero()
                                onEvChange(0f)
                            },
                            onTap = { tap ->
                                val thumbPx = thumbW.toPx()
                                val usable = (trackWidthPx - thumbPx).coerceAtLeast(1f)
                                val raw = (((tap.x - thumbPx * 0.5f) / usable).coerceIn(0f, 1f)) * 4f - 2f
                                val snapped = if (abs(raw) < 0.14f) 0f else (((raw * 3f).roundToInt() / 3f) * 10f).roundToInt() / 10f
                                if (snapped == 0f) audio.playVernierZero() else audio.playDetentTick()
                                onEvChange(snapped.coerceIn(-2.0f, 2.0f))
                            }
                        )
                    }
                    .pointerInput(Unit) {
                        detectHorizontalDragGestures { change, dragAmount ->
                            change.consume()
                            val usable = (trackWidthPx - thumbW.toPx()).coerceAtLeast(1f)
                            val nextRaw = (latestEv + (dragAmount / usable) * 4f).coerceIn(-2.0f, 2.0f)
                            val snapped = if (abs(nextRaw) < 0.14f) {
                                0f
                            } else {
                                (((nextRaw * 3f).roundToInt() / 3f) * 10f).roundToInt() / 10f
                            }
                            if (abs(snapped - latestEv) >= 0.05f) {
                                if (snapped == 0f) audio.playVernierZero() else audio.playDetentTick()
                                onEvChange(snapped.coerceIn(-2.0f, 2.0f))
                            }
                        }
                    },
                contentAlignment = Alignment.CenterStart
            ) {
                Canvas(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(11.dp)
                        .align(Alignment.TopCenter)
                ) {
                    val thumbPx = thumbW.toPx()
                    val usable = (size.width - thumbPx).coerceAtLeast(1f)
                    for (i in 0..12) {
                        val x = thumbPx * 0.5f + (i / 12f) * usable
                        val isMajor = i % 3 == 0
                        val isZero = i == 6
                        val h = if (isZero) 11.dp.toPx() else if (isMajor) 8.dp.toPx() else 5.dp.toPx()
                        drawLine(
                            color = if (isZero) PlataMaterialColors.CrimsonAccent else Color.White.copy(alpha = if (isMajor) 0.55f else 0.24f),
                            start = Offset(x, 0f),
                            end = Offset(x, h),
                            strokeWidth = if (isZero) 1.5.dp.toPx() else if (isMajor) 1.dp.toPx() else 0.7.dp.toPx()
                        )
                    }
                }

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(10.dp)
                        .offset(y = 6.dp)
                        .cncRecessedWell(cornerRadius = 5.dp)
                )
                Box(
                    modifier = Modifier
                        .align(Alignment.Center)
                        .offset(y = 6.dp)
                        .width(2.dp)
                        .height(10.dp)
                        .background(PlataMaterialColors.CrimsonAccent)
                )

                val frac = ((evBias + 2.0f) / 4.0f).coerceIn(0f, 1f)
                val thumbPx = with(androidx.compose.ui.platform.LocalDensity.current) { thumbW.toPx() }
                val usable = (trackWidthPx - thumbPx).coerceAtLeast(1f)
                val offX = (frac * usable).roundToInt()

                Box(
                    modifier = Modifier
                        .offset { IntOffset(offX, 6.dp.roundToPx()) }
                        .size(width = thumbW, height = 26.dp)
                        .shadow(4.dp, RoundedCornerShape(6.dp))
                        .clip(RoundedCornerShape(6.dp))
                        .border(
                            1.dp,
                            Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.60f), Color.Black.copy(alpha = 0.85f))),
                            RoundedCornerShape(6.dp)
                        ),
                    contentAlignment = Alignment.Center
                ) {
                    DiamondKnurledRoller(
                        scrollOffset = offX * 0.8f,
                        modifier = Modifier.fillMaxSize()
                    )
                    Box(
                        modifier = Modifier
                            .width(1.8.dp)
                            .height(14.dp)
                            .background(if (!isOffset) PlataMaterialColors.CrimsonAccent else Color.White)
                    )
                }
            }
        }
    }
}

@Composable
private fun RangefinderFocusReticleOverlay(
    normPoint: Offset,
    label: String,
    isAeLocked: Boolean,
    isCenterReset: Boolean,
    scale: Float,
    alpha: Float,
    modifier: Modifier = Modifier
) {
    val accent = if (isAeLocked) Color(0xFFFFD60A) else Color(0xFFF0F0F2)
    BoxWithConstraints(modifier = modifier) {
        val pxW = constraints.maxWidth.toFloat().coerceAtLeast(1f)
        val pxH = constraints.maxHeight.toFloat().coerceAtLeast(1f)
        val reticleW = 86.dp
        val reticleH = 74.dp
        val halfW = with(androidx.compose.ui.platform.LocalDensity.current) { (reticleW / 2).toPx() }
        val halfH = with(androidx.compose.ui.platform.LocalDensity.current) { (28.dp).toPx() }
        val offX = (normPoint.x * pxW - halfW).roundToInt()
        val offY = (normPoint.y * pxH - halfH).roundToInt()

        Column(
            modifier = Modifier
                .offset { IntOffset(offX, offY) }
                .width(reticleW)
                .graphicsLayer {
                    scaleX = scale
                    scaleY = scale
                    this.alpha = alpha
                },
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(5.dp)
        ) {
            Box(
                modifier = Modifier.size(56.dp),
                contentAlignment = Alignment.Center
            ) {
                Canvas(modifier = Modifier.fillMaxSize()) {
                    val s = size.width
                    val arm = 11.dp.toPx()
                    val stroke = 1.2.dp.toPx()
                    val shadowStroke = 2.6.dp.toPx()
                    val tick = 4.dp.toPx()
                    val mid = s * 0.5f
                    val shadowCol = Color.Black.copy(alpha = 0.65f)
                    val col = accent.copy(alpha = 0.94f)
                    fun drawBracket(c: Color, sw: Float) {
                        drawLine(c, Offset(0f, arm), Offset(0f, 0f), sw)
                        drawLine(c, Offset(0f, 0f), Offset(arm, 0f), sw)
                        drawLine(c, Offset(s - arm, 0f), Offset(s, 0f), sw)
                        drawLine(c, Offset(s, 0f), Offset(s, arm), sw)
                        drawLine(c, Offset(0f, s - arm), Offset(0f, s), sw)
                        drawLine(c, Offset(0f, s), Offset(arm, s), sw)
                        drawLine(c, Offset(s - arm, s), Offset(s, s), sw)
                        drawLine(c, Offset(s, s), Offset(s, s - arm), sw)
                        drawLine(c, Offset(mid, 0f), Offset(mid, tick), sw)
                        drawLine(c, Offset(mid, s - tick), Offset(mid, s), sw)
                        drawLine(c, Offset(0f, mid), Offset(tick, mid), sw)
                        drawLine(c, Offset(s - tick, mid), Offset(s, mid), sw)
                    }
                    // Dark optical halo ensures crisp legibility over Zone IX white clouds & highlights
                    drawBracket(shadowCol, shadowStroke)
                    drawBracket(col, stroke)
                }
                Box(
                    modifier = Modifier
                        .size(3.5.dp)
                        .clip(CircleShape)
                        .background(if (isCenterReset) accent else PlataColors.MechanicalRed)
                )
            }
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(10.dp))
                    .background(Color.Black.copy(alpha = 0.68f))
                    .border(0.6.dp, accent.copy(alpha = 0.28f), RoundedCornerShape(10.dp))
                    .padding(horizontal = 6.dp, vertical = 2.dp)
            ) {
                Text(
                    text = label,
                    color = accent,
                    fontSize = 8.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = 0.6.sp,
                    maxLines = 1
                )
            }
        }
    }
}

@Composable
private fun OpticalHorizonReticleOverlay(
    rollDegrees: Float,
    isLevel: Boolean,
    modifier: Modifier = Modifier
) {
    Box(modifier = modifier.size(width = 96.dp, height = 36.dp), contentAlignment = Alignment.Center) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val cx = size.width * 0.5f
            val cy = size.height * 0.5f
            val refAlpha = if (isLevel) 0.85f else 0.42f
            drawLine(Color.White.copy(alpha = refAlpha), Offset(cx - 38.dp.toPx(), cy), Offset(cx - 24.dp.toPx(), cy), 1.dp.toPx())
            drawLine(Color.White.copy(alpha = refAlpha), Offset(cx + 24.dp.toPx(), cy), Offset(cx + 38.dp.toPx(), cy), 1.dp.toPx())
        }
        Box(
            modifier = Modifier
                .graphicsLayer { rotationZ = if (isLevel) 0f else -rollDegrees },
            contentAlignment = Alignment.Center
        ) {
            Box(
                modifier = Modifier
                    .width(34.dp)
                    .height(if (isLevel) 1.6.dp else 1.1.dp)
                    .background(if (isLevel) PlataColors.WarmGoldHighlight else Color.White.copy(alpha = 0.78f))
            )
            if (isLevel) {
                Box(
                    modifier = Modifier
                        .size(5.5.dp)
                        .graphicsLayer { rotationZ = 45f }
                        .background(PlataColors.WarmGoldHighlight)
                )
            }
        }
    }
}

@Composable
private fun SelfTimerCountdownBadge(
    remaining: Int,
    modifier: Modifier = Modifier
) {
    Box(
        modifier = modifier
            .size(92.dp)
            .clip(CircleShape)
            .background(Color.Black.copy(alpha = 0.64f))
            .border(2.dp, PlataColors.MechanicalRed, CircleShape),
        contentAlignment = Alignment.Center
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Text(
                text = "$remaining",
                color = Color.White,
                fontSize = 36.sp,
                fontWeight = FontWeight.Bold,
                fontFamily = FontFamily.Monospace
            )
            Text(
                text = "TAP TO CANCEL",
                color = PlataColors.BrushedSilverMid,
                fontSize = 7.5.sp,
                fontWeight = FontWeight.Bold,
                fontFamily = FontFamily.Monospace
            )
        }
    }
}
