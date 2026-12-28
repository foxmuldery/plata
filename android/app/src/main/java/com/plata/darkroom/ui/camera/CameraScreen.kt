package com.plata.darkroom.ui.camera

import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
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
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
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
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.activity.compose.BackHandler
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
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
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.composed
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.camera.CameraKeyRelease
import com.plata.darkroom.gl.PlataGLRenderer
import com.plata.darkroom.model.CameraFlashMode
import com.plata.darkroom.model.CaptureSourceMode
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.FramelineFocal
import com.plata.darkroom.model.OpticalApertureMode
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.SelfTimerMode
import com.plata.darkroom.model.SnapFocusMode
import com.plata.darkroom.model.AdaptiveFocalStop
import com.plata.darkroom.model.ShutterSpeedMode
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.components.AdaptiveLensBarrelFocalWheel
import com.plata.darkroom.ui.components.BrushedSilverAFMFSlider
import com.plata.darkroom.ui.components.BrushedSilverWaistbandKey
import com.plata.darkroom.ui.components.CameraSelfieFlipButton
import com.plata.darkroom.ui.components.CameraSelfieFlipIcon
import com.plata.darkroom.ui.components.CrimsonPilotDot
import com.plata.darkroom.ui.components.DiamondKnurledRoller
import com.plata.darkroom.ui.components.FullRotaryEVDial
import com.plata.darkroom.ui.components.FullRotaryShutterDial
import com.plata.darkroom.ui.components.HalfMoonEVDial
import com.plata.darkroom.ui.components.HalfMoonShutterDial
import com.plata.darkroom.ui.components.LatheTurnedShutterButton
import com.plata.darkroom.ui.components.MachinedSlottedScrew
import com.plata.darkroom.ui.components.OpticalFilterGlassStrip
import com.plata.darkroom.ui.components.OpticalGlassLensBead
import com.plata.darkroom.ui.components.Ag47ProMicroBadge
import com.plata.darkroom.ui.components.Ag47ProPreviewFloatingPill
import com.plata.darkroom.ui.components.PlataGLViewport
import com.plata.darkroom.ui.components.PlataMaterialColors
import com.plata.darkroom.ui.components.SelfTimerVectorIcon
import com.plata.darkroom.ui.components.SilverChromeTopPlateBackground
import com.plata.darkroom.ui.components.UnifiedPrintLabSwitch
import com.plata.darkroom.ui.components.VintageFilmMemoWindow
import com.plata.darkroom.ui.components.VulcaniteLeatheretteBackground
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
    iconRotationDeg: Float = 0f,
    horizonLevelEnabled: Boolean,
    horizonRollDegrees: () -> Float,
    onCameraMenuChange: (Boolean) -> Unit,
    horizonIsLevel: Boolean,
    horizonIsFlat: Boolean,
    framelineFocal: FramelineFocal,
    shutterSpeedMode: ShutterSpeedMode = ShutterSpeedMode.AUTO,
    adaptiveFocalStops: List<AdaptiveFocalStop> = listOf(
        AdaptiveFocalStop("classic_13", 13, 0.5f, "0.5×", true),
        AdaptiveFocalStop("classic_24", 24, 1.0f, "1×", true),
        AdaptiveFocalStop("classic_28", 28, 1.17f, "1.2×", false),
        AdaptiveFocalStop("classic_35", 35, 1.46f, "1.5×", false),
        AdaptiveFocalStop("classic_50", 50, 2.08f, "2.1×", false)
    ),
    activeFocalStop: AdaptiveFocalStop = AdaptiveFocalStop("classic_28", 28, 1.17f, "1.2×", false),
    opticalApertureMode: OpticalApertureMode = OpticalApertureMode.BALANCED,
    rollFrameCounter: Int = 14,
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
    isFrontCamera: Boolean = false,
    activeMemorySlotLabel: String = "M",
    cameraMemorySummaries: List<String> = listOf("STREET 400 · 35mm", "ORTHO 100 · 50mm", "NOIR 1600 · 28mm"),
    initialWaistbandOpen: Boolean = false,
    lockedPreviewLabel: String? = null,
    isMemorySlotUnlocked: (Int) -> Boolean = { true },
    onTapLockedPreview: () -> Unit = {},
    onSelectRecipe: (FilmRecipe) -> Unit,
    onSelectFilter: (OpticalColorFilter) -> Unit,
    onCycleFormat: () -> Unit,
    onSelectFormat: (com.plata.darkroom.model.EaselAspectRatio) -> Unit,
    onSelectFrameline: (FramelineFocal) -> Unit,
    onSelectShutterSpeedMode: (ShutterSpeedMode) -> Unit = {},
    onSelectAdaptiveFocalStop: (AdaptiveFocalStop) -> Unit = {},
    onSelectOpticalApertureMode: (OpticalApertureMode) -> Unit = {},
    onToggleCameraPosition: () -> Unit = {},
    onCycleCameraMemory: () -> Unit = {},
    onSaveCameraMemory: () -> Unit = {},
    onRecallCameraMemorySlot: (Int) -> Unit = {},
    onSaveCameraMemorySlot: (Int) -> Unit = {},
    onResetCameraMemoryFreeMode: () -> Unit = {},
    onTapFrameCounter: () -> Unit = {},
    onResetFrameCounter: () -> Unit = {},
    onCycleSnapFocus: () -> Unit,
    onCycleCaptureSource: () -> Unit,
    onToggleAeLock: () -> Unit,
    onToggleZebra: () -> Unit,
    onCycleFlash: () -> Unit,
    onCycleSelfTimer: () -> Unit,
    onEvChange: (Float) -> Unit,
    onOpenFilmCatalog: () -> Unit,
    onOpenFilterCatalog: () -> Unit = {},
    onOpenSuperSnap: () -> Unit,
    onOpenQuickSnap: () -> Unit,
    coatedFinderEnabled: Boolean,
    onToggleCoatedFinder: () -> Unit,
    coatedFinderSerial: String,
    coatedFinderShutterCount: Long,
    coatedFinderRoll: () -> Float,
    coatedFinderExposureValue: () -> Float,
    coatedFinderLevel: () -> Boolean,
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
    var showCameraModeSelector by remember { mutableStateOf(false) }
    var unwrappedIconRotation by remember { mutableFloatStateOf(iconRotationDeg) }
    LaunchedEffect(iconRotationDeg) {
        unwrappedIconRotation = com.plata.darkroom.model.shortestIconRotationTarget(unwrappedIconRotation, iconRotationDeg)
    }
    val animatedIconRotation by animateFloatAsState(
        targetValue = unwrappedIconRotation,
        animationSpec = tween(durationMillis = 220, easing = FastOutSlowInEasing),
        label = "portraitIconRotation"
    )
    @Composable
    fun FinderMenu() {
        DropdownMenu(expanded = showCameraModeSelector, onDismissRequest = { showCameraModeSelector = false }) {
            DropdownMenuItem(
                text = { Text(tr("快拍模式")) },
                onClick = { showCameraModeSelector = false; onOpenQuickSnap() }
            )
            DropdownMenuItem(
                text = { Text((if (coatedFinderEnabled) "✓  " else "") + tr("光学镀膜目镜")) },
                onClick = { onToggleCoatedFinder(); showCameraModeSelector = false }
            )
            DropdownMenuItem(
                text = { Text(tr("设置与诊断")) },
                onClick = { showCameraModeSelector = false; onOpenDiagnostics() }
            )
        }
    }

    var showShutterCurtain by remember { mutableStateOf(false) }
    var isDrawerOpen by remember { mutableStateOf(false) }
    var isEvVernierOpen by remember { mutableStateOf(initialWaistbandOpen) }
    var showMemoryConfigurator by remember { mutableStateOf(false) }
    val menuOpen = showMemoryConfigurator || showCameraModeSelector
    DisposableEffect(menuOpen) {
        onCameraMenuChange(menuOpen)
        onDispose { if (menuOpen) onCameraMenuChange(false) }
    }
    BackHandler(enabled = showMemoryConfigurator) { showMemoryConfigurator = false }
    var printQuickPulseActive by remember { mutableStateOf(false) }
    var evWheelOffset by remember { mutableFloatStateOf(0f) }
    var evLastDetent by remember { mutableIntStateOf(0f.toInt()) }
    var isHoldingOriginal by remember { mutableStateOf(false) }
    val latestOriginalHold by rememberUpdatedState(onOriginalHoldChange)
    val latestFocus by rememberUpdatedState(onTapFocusAndMeter)
    val latestResetFocus by rememberUpdatedState(onResetCenterFocus)
    fun endOriginalHold() {
        if (isHoldingOriginal) {
            isHoldingOriginal = false
            latestOriginalHold(false)
        }
    }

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
    val showFocusReticle by remember { derivedStateOf { focusReticleAlpha.value > 0.01f } }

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
        latestFocus(nx, ny)
        focusReticleNorm = Offset(nx, ny)
        focusReticleIsCenterReset = false
        focusReticleSeq += 1
    }

    fun triggerCenterFocusReset() {
        audio.playVernierZero()
        latestResetFocus()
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
        LaunchedEffect(isTrueLandscape) {
            focusReticleNorm = null
        }
        // Only true landscape or unfolded near-square foldable inner screens (w/h >= 0.72 & width >= 560dp) use two-column layout;
        // tall/high-DPI Fold cover screens (w/h ~ 0.45) strictly remain in full portrait mechanical camera chassis!
        val isUnfoldedSquareInner = maxWidth >= 560.dp && maxHeight > 0.dp && (maxWidth / maxHeight) >= 0.72f
        val isTwoColumn = isTrueLandscape || isUnfoldedSquareInner
        val leftPlateW = if (maxWidth < 620.dp) 76.dp else 82.dp
        val rightGripW = if (maxWidth < 620.dp) 216.dp else 226.dp
        val effectiveAspectRatio = params.aspectRatio.orientedForLandscape(isTrueLandscape)
        val hasActiveProOverride = flashMode == CameraFlashMode.ON ||
            selfTimerMode != SelfTimerMode.OFF ||
            snapFocusMode != SnapFocusMode.AF
        val activeOverrideSummary = buildList {
            if (flashMode == CameraFlashMode.ON) add("FLASH ON")
            if (selfTimerMode != SelfTimerMode.OFF) add("TIMER ${selfTimerMode.shortLabel}")
            if (snapFocusMode != SnapFocusMode.AF) add("MF")
        }.takeIf { it.isNotEmpty() }?.joinToString(" · ")

        val dualModeInstrumentBar: @Composable (androidx.compose.ui.unit.Dp) -> Unit = { barHeight ->
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(barHeight),
                contentAlignment = Alignment.Center
            ) {
                if (isEvVernierOpen) {
                    val isMF = snapFocusMode != SnapFocusMode.AF
                    val darkInk = Color(0xFF141518)
                    val defaultRatio = if (isTrueLandscape) {
                        com.plata.darkroom.model.EaselAspectRatio.RATIO_4_3
                    } else {
                        com.plata.darkroom.model.EaselAspectRatio.RATIO_3_4
                    }
                    Box(modifier = Modifier.fillMaxSize()) {
                        SilverChromeTopPlateBackground(modifier = Modifier.fillMaxSize())
                        Box(modifier = Modifier.fillMaxWidth().height(1.dp).background(Color.Black.copy(alpha = 0.85f)).align(Alignment.TopCenter))
                        Box(modifier = Modifier.fillMaxWidth().height(1.5.dp).background(Color.Black.copy(alpha = 0.95f)).align(Alignment.BottomCenter))
                        Row(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(horizontal = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(7.dp)
                        ) {
                            MachinedSlottedScrew(diameter = 8.5.dp, angleDegrees = -28f)

                            BrushedSilverWaistbandKey(
                                isActive = effectiveAspectRatio != defaultRatio,
                                showCrimsonDot = false,
                                width = 42.dp,
                                modifier = Modifier.clickable {
                                    audio.playSwitchSnap()
                                    onCycleFormat()
                                }
                            ) {
                                Text(
                                    text = effectiveAspectRatio.label,
                                    color = darkInk,
                                    fontSize = 11.5.sp,
                                    fontWeight = FontWeight.Black,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1,
                                    modifier = Modifier.graphicsLayer { rotationZ = animatedIconRotation }
                                )
                            }

                            BrushedSilverWaistbandKey(
                                isActive = flashMode != CameraFlashMode.OFF && !isFrontCamera,
                                showCrimsonDot = flashMode == CameraFlashMode.ON && !isFrontCamera,
                                width = 40.dp,
                                modifier = Modifier.clickable {
                                    if (!isFrontCamera) {
                                        audio.playSwitchSnap()
                                        onCycleFlash()
                                    }
                                }
                            ) {
                                val flashIcon = when {
                                    isFrontCamera -> Icons.Filled.FlashOff
                                    flashMode == CameraFlashMode.AUTO -> Icons.Filled.FlashAuto
                                    flashMode == CameraFlashMode.ON -> Icons.Filled.FlashOn
                                    else -> Icons.Filled.FlashOff
                                }
                                Icon(
                                    imageVector = flashIcon,
                                    contentDescription = tr("闪光灯"),
                                    tint = darkInk.copy(alpha = if (isFrontCamera) 0.30f else if (flashMode == CameraFlashMode.OFF) 0.52f else 0.96f),
                                    modifier = Modifier.size(16.dp).graphicsLayer { rotationZ = animatedIconRotation }
                                )
                            }

                            BrushedSilverWaistbandKey(
                                isActive = selfTimerMode != SelfTimerMode.OFF,
                                showCrimsonDot = selfTimerMode != SelfTimerMode.OFF,
                                width = 40.dp,
                                modifier = Modifier.clickable {
                                    audio.playSwitchSnap()
                                    onCycleSelfTimer()
                                }
                            ) {
                                if (selfTimerMode == SelfTimerMode.OFF) {
                                    Box(modifier = Modifier.graphicsLayer { rotationZ = animatedIconRotation }) {
                                        SelfTimerVectorIcon(tint = darkInk.copy(alpha = 0.64f), size = 15.dp)
                                    }
                                } else {
                                    Column(
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                        modifier = Modifier.graphicsLayer { rotationZ = animatedIconRotation }
                                    ) {
                                        SelfTimerVectorIcon(tint = darkInk, size = 11.dp)
                                        Text(
                                            text = selfTimerMode.shortLabel,
                                            color = darkInk,
                                            fontSize = 8.sp,
                                            fontWeight = FontWeight.Black,
                                            fontFamily = FontFamily.Monospace,
                                            lineHeight = 8.sp
                                        )
                                    }
                                }
                            }

                            Spacer(modifier = Modifier.weight(1f))

                            BrushedSilverAFMFSlider(
                                isManualFocus = isMF,
                                onToggle = {
                                    audio.playSwitchSnap()
                                    onCycleSnapFocus()
                                }
                            )

                            Spacer(modifier = Modifier.weight(1f))

                            val mInteraction = remember { MutableInteractionSource() }
                            val isMemoryActive = activeMemorySlotLabel != "M"
                            BrushedSilverWaistbandKey(
                                isActive = isMemoryActive,
                                showCrimsonDot = isMemoryActive,
                                width = 42.dp,
                                modifier = Modifier.cameraKey(
                                    interactionSource = mInteraction,
                                    onClick = {
                                        audio.playFilmLoad()
                                        onCycleCameraMemory()
                                    },
                                    onLongClick = {
                                        audio.playSwitchSnap()
                                        showMemoryConfigurator = true
                                    }
                                )
                            ) {
                                Text(
                                    text = activeMemorySlotLabel,
                                    color = darkInk.copy(alpha = if (isMemoryActive) 1.0f else 0.62f),
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Black,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1,
                                    modifier = Modifier.graphicsLayer { rotationZ = animatedIconRotation }
                                )
                            }

                            MachinedSlottedScrew(diameter = 8.5.dp, angleDegrees = 42f)
                        }
                    }
                } else {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .anodizedDeckBackground(topHairline = true)
                            .padding(horizontal = 16.dp, vertical = 5.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        AdaptiveLensBarrelFocalWheel(
                            stops = adaptiveFocalStops,
                            selectedStop = activeFocalStop,
                            audio = audio,
                            onSelectStop = { nextStop -> onSelectAdaptiveFocalStop(nextStop) },
                            modifier = Modifier.widthIn(max = 500.dp).fillMaxWidth()
                        )
                    }
                }
            }
        }

        if (isTwoColumn) {
            // v2.9.7 Dual-Grip Balanced Rangefinder Landscape Layout (Approved Proposal B)
            // Left Rail (82–94dp): ● Ag47 + Vertical Focal Stop Ladder + Large Left-Thumb [PRINT]
            // Center Stage: Titanium Top Plate [Optical Filter Strip | Selfie · Sliders · Info] + Full-Height Enlarged Viewfinder
            // Right Grip (198–236dp): Twin Circular Dials + Centered Hero Shutter + Full-Width 35mm Film Memo Window
            val darkEngraving = Color(0xFF141518)
            val isCompactLandscape = maxWidth < 760.dp
            val leftRailW = if (isCompactLandscape) 82.dp else 94.dp
            val gripW = (maxWidth * 0.27f).coerceIn(198.dp, 236.dp)
            val isCompactGrip = gripW < 220.dp
            val dialDiameter = if (isCompactGrip) 68.dp else 78.dp
            val shutterDiameter = if (isCompactGrip) 82.dp else 94.dp
            val printButtonSize = if (isCompactLandscape) 46.dp else 52.dp

            LandscapeCameraBody {
                // LEFT ERGONOMIC RAIL: Brand + Vertical CNC Focal Stop Ladder + Large [PRINT]
                Box(
                    modifier = Modifier
                        .width(leftRailW)
                        .fillMaxHeight()
                        .anodizedDeckBackground(topHairline = false)
                ) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.CenterEnd)
                            .width(0.8.dp)
                            .fillMaxHeight()
                            .background(Color.White.copy(alpha = 0.14f))
                    )
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(start = 6.dp, end = 6.dp, bottom = 16.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.SpaceBetween
                    ) {
                        Row(
                            modifier = Modifier
                                .height(48.dp)
                                .widthIn(min = 48.dp)
                                .cameraKey(
                                    onClickLabel = tr("设置与诊断"),
                                    onLongClickLabel = tr("快拍模式"),
                                    onClick = { audio.playFilterClick(); onOpenDiagnostics() },
                                    onLongClick = { showCameraModeSelector = true }
                                ),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.5.dp)
                        ) {
                            FinderMenu()
                            CrimsonPilotDot(size = 7.dp, glow = false, concave = true)
                            Text(
                                text = "Ag47",
                                color = PlataMaterialColors.EngravedLabel,
                                fontSize = 14.5.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.SansSerif,
                                letterSpacing = (-0.4).sp,
                                maxLines = 1
                            )
                        }

                        // Vertical CNC-Milled Focal Stop Ladder (Left-Thumb Selector)
                        Column(
                            modifier = Modifier
                                .clip(RoundedCornerShape(10.dp))
                                .background(Color.Black.copy(alpha = 0.55f))
                                .border(0.7.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(10.dp))
                                .padding(horizontal = 4.dp, vertical = 8.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(if (isCompactLandscape) 3.dp else 4.dp)
                        ) {
                            adaptiveFocalStops.forEach { stop ->
                                val isSelected = stop.id == activeFocalStop.id
                                Row(
                                    modifier = Modifier
                                        .size(
                                            width = if (isCompactLandscape) 58.dp else 68.dp,
                                            height = if (isCompactLandscape) 29.dp else 32.dp
                                        )
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(if (isSelected) Color.White.copy(alpha = 0.11f) else Color.Transparent)
                                        .border(
                                            width = 0.7.dp,
                                            color = if (isSelected) Color.White.copy(alpha = 0.24f) else Color.Transparent,
                                            shape = RoundedCornerShape(6.dp)
                                        )
                                        .clickable {
                                            audio.playFilterClick()
                                            onSelectAdaptiveFocalStop(stop)
                                        },
                                    horizontalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterHorizontally),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(if (isSelected) 5.5.dp else 3.5.dp)
                                            .clip(CircleShape)
                                            .background(
                                                when {
                                                    isSelected -> PlataMaterialColors.CrimsonAccent
                                                    stop.isNativeOptical -> PlataMaterialColors.CrimsonAccent.copy(alpha = 0.45f)
                                                    else -> Color.White.copy(alpha = 0.20f)
                                                }
                                            )
                                    )
                                    Text(
                                        text = if (isSelected) "${stop.shortLabel}mm" else stop.shortLabel,
                                        color = if (isSelected) Color.White else PlataMaterialColors.DimEngraving,
                                        fontSize = if (isSelected) 12.5.sp else 10.5.sp,
                                        fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium,
                                        fontFamily = FontFamily.Monospace,
                                        maxLines = 1
                                    )
                                }
                            }
                        }

                        UnifiedPrintLabSwitch(
                            currentNegative = currentNegative,
                            negativeCount = negativeCount,
                            pulseActive = printQuickPulseActive,
                            audio = audio,
                            onOpenPrintRoom = onOpenPrintRoom,
                            onOpenDarkroom = onOpenDarkroom,
                            outerSize = printButtonSize
                        )
                    }
                }

                // CENTER OPTICAL STAGE: Brushed Titanium Top Plate [Optical Filter Strip | Selfie · Sliders · Info] + Full-Height Viewfinder
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .background(Color.Black)
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(48.dp)
                    ) {
                        SilverChromeTopPlateBackground(modifier = Modifier.fillMaxSize())
                        Box(
                            modifier = Modifier
                                .align(Alignment.BottomCenter)
                                .fillMaxWidth()
                                .height(1.dp)
                                .background(Color.Black.copy(alpha = 0.85f))
                        )
                        Row(
                            modifier = Modifier
                                .fillMaxSize()
                                .padding(horizontal = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .padding(horizontal = 4.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                Box(
                                    modifier = Modifier
                                        .widthIn(max = 360.dp)
                                        .clip(RoundedCornerShape(7.dp))
                                        .border(0.8.dp, Color.Black.copy(alpha = 0.45f), RoundedCornerShape(7.dp))
                                ) {
                                    OpticalFilterGlassStrip(
                                        activeFilter = params.colorFilter,
                                        audio = audio,
                                        onSelectFilter = { nextFilter -> onSelectFilter(nextFilter) },
                                        modifier = Modifier.fillMaxWidth(),
                                        onOpenCatalog = onOpenFilterCatalog
                                    )
                                }
                            }

                            CameraPlateControls(
                                darkEngraving, audio, isEvVernierOpen, hasActiveProOverride, hasUpdateAvailable,
                                onOpenQuickSnap, onOpenSuperSnap, ::toggleEvVernier, onOpenDiagnostics,
                                isFrontCamera, onToggleCameraPosition
                            )
                        }
                    }

                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                    ) {
                        BoxWithConstraints(
                            modifier = Modifier
                                .fillMaxSize()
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
                        val finderShape = RoundedCornerShape(if (coatedFinderEnabled) 11.dp else 8.dp)
                        Box(
                            modifier = Modifier
                                .size(width = fitW, height = fitH)
                                .clip(finderShape)
                                .background(PlataColors.ChassisRecessed)
                                .then(
                                    if (!coatedFinderEnabled) {
                                        Modifier.border(0.8.dp, Color.White.copy(alpha = 0.16f), finderShape)
                                    } else Modifier
                                )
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
                                                latestOriginalHold(true)
                                            }
                                        },
                                        onPress = {
                                            try { tryAwaitRelease() } finally { endOriginalHold() }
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
                            if (coatedFinderEnabled) {
                                OpticalCoatedViewfinderOverlay(
                                    coatedFinderSerial, coatedFinderShutterCount, coatedFinderRoll,
                                    coatedFinderExposureValue, coatedFinderLevel, Modifier.fillMaxSize()
                                )
                            } else ViewfinderCornerMarks(modifier = Modifier.fillMaxSize())
                if (lockedPreviewLabel != null && hasCameraPermission) {
                    Ag47ProPreviewFloatingPill(
                        label = lockedPreviewLabel,
                        onTapUnlock = onTapLockedPreview,
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .padding(top = 10.dp)
                    )
                }
                            if (horizonLevelEnabled && !horizonIsFlat) {
                                OpticalHorizonReticleOverlay(
                                    rollDegrees = horizonRollDegrees,
                                    isLevel = horizonIsLevel,
                                    modifier = Modifier.align(Alignment.Center)
                                )
                            }
                            focusReticleNorm?.let { norm ->
                                if (showFocusReticle) {
                                    val isMf = snapFocusMode != SnapFocusMode.AF
                                    RangefinderFocusReticleOverlay(
                                        normPoint = norm,
                                        label = if (focusReticleIsCenterReset) {
                                            if (isMf) "MF · CENTER" else "AF · CENTER"
                                        } else if (isMf) {
                                            "MF · METER"
                                        } else if (isAeLocked) {
                                            "AF · AE-L"
                                        } else {
                                            "AF · SPOT"
                                        },
                                        isAeLocked = isAeLocked,
                                        isCenterReset = focusReticleIsCenterReset,
                                        scale = { focusReticleScale.value },
                                        alpha = { focusReticleAlpha.value },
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
                            if (params.triggersOpticalBlock()) {
                                Row(
                                    modifier = Modifier
                                        .align(Alignment.BottomCenter)
                                        .padding(bottom = 10.dp)
                                        .clip(RoundedCornerShape(8.dp))
                                        .background(Color.Black.copy(alpha = 0.86f))
                                        .border(1.dp, PlataColors.AmberWarn.copy(alpha = 0.65f), RoundedCornerShape(8.dp))
                                        .clickable {
                                            audio.playFilterClick()
                                            onSelectFilter(OpticalColorFilter.Y2)
                                        }
                                        .padding(horizontal = 10.dp, vertical = 5.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(PlataColors.AmberWarn))
                                    Text(
                                        text = tr("正色乳剂不感红光 · 轻点切至 Y2"),
                                        color = Color.White.copy(alpha = 0.92f),
                                        fontSize = 10.sp
                                    )
                                }
                            }
                            if (curtainAlpha > 0.01f) {
                                Box(modifier = Modifier.fillMaxSize().background(Color.Black.copy(alpha = curtainAlpha)))
                            }
                            val bannerText = if (params.showOriginal) "COLOR NEGATIVE" else statusBanner
                            if (!bannerText.isNullOrEmpty()) {
                                Box(
                                    modifier = Modifier
                                        .align(Alignment.TopCenter)
                                        .padding(top = 10.dp)
                                        .clip(RoundedCornerShape(16.dp))
                                        .background(Color(0xDD141518))
                                        .border(0.8.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(16.dp))
                                        .padding(horizontal = 12.dp, vertical = 5.dp)
                                ) {
                                    Text(bannerText, color = Color.White, fontSize = 10.5.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
                                }
                            } else if (activeOverrideSummary != null && !isEvVernierOpen && hasCameraPermission) {
                                Box(
                                    modifier = Modifier
                                        .align(Alignment.TopCenter)
                                        .padding(top = 8.dp)
                                        .clip(RoundedCornerShape(14.dp))
                                        .background(Color.Black.copy(alpha = 0.62f))
                                        .border(0.7.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(14.dp))
                                        .clickable { toggleEvVernier() }
                                        .padding(horizontal = 10.dp, vertical = 3.5.dp)
                                ) {
                                    Text(
                                        text = activeOverrideSummary,
                                        color = PlataColors.WarmGoldHighlight,
                                        fontSize = 9.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                            }
                        }
                        }
                        if (isEvVernierOpen) {
                            Box(
                                modifier = Modifier
                                    .align(Alignment.BottomCenter)
                                    .fillMaxWidth()
                                    .padding(bottom = 8.dp)
                            ) {
                                dualModeInstrumentBar(54.dp)
                            }
                        }
                    }
                }

                // RIGHT: Matte-Black Vulcanite Leatherette Grip Deck (Twin Circular Top-Deck Dials + Centered Hero Shutter + Full-Width 35mm Film Window)
                Box(
                    modifier = Modifier
                        .width(gripW)
                        .fillMaxHeight()
                ) {
                    VulcaniteLeatheretteBackground(
                        topSeam = false,
                        modifier = Modifier.fillMaxSize()
                    )
                    Box(
                        modifier = Modifier
                            .align(Alignment.CenterStart)
                            .width(0.8.dp)
                            .fillMaxHeight()
                            .background(Color.White.copy(alpha = 0.14f))
                    )
                    Column(
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(top = 14.dp, bottom = 16.dp, start = 10.dp, end = 14.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.SpaceBetween
                    ) {
                        // Top Row: Twin Complete Circular Knurled Camera Top-Deck Dials Side-by-Side (Shutter + EV)
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(if (isCompactGrip) 10.dp else 14.dp),
                            verticalAlignment = Alignment.Top
                        ) {
                            FullRotaryShutterDial(
                                activeMode = shutterSpeedMode,
                                audio = audio,
                                liveShutterLabel = liveShutterLabel,
                                diameter = dialDiameter,
                                onSelectMode = { nextShutter -> onSelectShutterSpeedMode(nextShutter) }
                            )
                            FullRotaryEVDial(
                                evBias = evBias,
                                audio = audio,
                                diameter = dialDiameter,
                                onEvChange = onEvChange
                            )
                        }

                        // Middle Hero Row: Centered Lathe-Turned Silver Shutter aligned on right grip's vertical axis
                        LatheTurnedShutterButton(
                            outerDiameter = shutterDiameter,
                            isCountdownActive = selfTimerRemaining > 0,
                            onClick = {
                                isDrawerOpen = false
                                isEvVernierOpen = false
                                onShutterPressed()
                            }
                        )

                        // Bottom Row: Full-Width Machined-Steel 35mm Film Memo Window (Tap: Film Cabinet; Swipe Left/Right: Quick Cycle Film)
                        val landscapeFilmInteraction = remember { MutableInteractionSource() }
                        val builtInFilmsLandscape = remember(recipes) { recipes.filter { !it.isCustom } }
                        VintageFilmMemoWindow(
                            stockCode = selectedRecipe.name,
                            iso = selectedRecipe.iso,
                            filter = params.colorFilter,
                            isDrawerOpen = false,
                            width = (gripW - 40.dp).coerceAtLeast(152.dp),
                            height = 46.dp,
                            onDarkVulcanite = true,
                            modifier = Modifier
                                .pointerInput(selectedRecipe.id, builtInFilmsLandscape) {
                                    var totalDragX = 0f
                                    detectHorizontalDragGestures(
                                        onDragStart = { totalDragX = 0f },
                                        onHorizontalDrag = { _, dragAmount -> totalDragX += dragAmount },
                                        onDragEnd = {
                                            if (kotlin.math.abs(totalDragX) > 48f && builtInFilmsLandscape.isNotEmpty()) {
                                                val idx = builtInFilmsLandscape.indexOfFirst { it.id == selectedRecipe.id }.coerceAtLeast(0)
                                                val step = if (totalDragX < 0f) 1 else -1
                                                val next = builtInFilmsLandscape[(idx + step + builtInFilmsLandscape.size) % builtInFilmsLandscape.size]
                                                audio.playFilmLoad()
                                                onSelectRecipe(next)
                                            }
                                        }
                                    )
                                }
                                .clickable(
                                    interactionSource = landscapeFilmInteraction,
                                    indication = null
                                ) {
                                    audio.playFilmLoad()
                                    isDrawerOpen = false
                                    isEvVernierOpen = false
                                    onOpenFilmCatalog()
                                }
                        )
                    }
                }
            }
        } else {
        PortraitCameraBody {
        // Brushed Titanium-Silver Top Plate: Left ● Ag47 | Center Shorter Recessed Film-Back Window | Right Clean Sliders + Info (zero duplicate shutter text!)
        val darkEngraving = Color(0xFF141518)
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(54.dp)
        ) {
            SilverChromeTopPlateBackground(modifier = Modifier.fillMaxSize())
            Row(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(
                    modifier = Modifier
                        .height(48.dp).widthIn(min = 48.dp)
                        .cameraKey(
                            onClickLabel = tr("设置与诊断"),
                            onLongClickLabel = tr("快拍模式"),
                            onClick = { audio.playFilterClick(); onOpenDiagnostics() },
                            onLongClick = { showCameraModeSelector = true }
                        ),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.5.dp)
                ) {
                    FinderMenu()
                    CrimsonPilotDot(size = 7.5.dp, glow = false, concave = true)
                    Text(
                        text = "Ag47",
                        color = darkEngraving,
                        fontSize = 15.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.SansSerif,
                        letterSpacing = (-0.4).sp,
                        maxLines = 1
                    )
                }

                Spacer(modifier = Modifier.weight(1f))

                // Right: Engraved utility trio ([QuickSnap Aperture] [Sliders] [Info] — 1:1 with iOS)
                CameraPlateControls(
                    darkEngraving, audio, isEvVernierOpen, hasActiveProOverride, hasUpdateAvailable,
                    onOpenQuickSnap, onOpenSuperSnap, ::toggleEvVernier, onOpenDiagnostics,
                    iconRotationDeg = animatedIconRotation
                )
            }
        }

        // v2.7.0 Variant 1: Ultra-slim 5-plate translucent optical glass filter carousel directly ABOVE viewfinder
        OpticalFilterGlassStrip(
            activeFilter = params.colorFilter,
            audio = audio,
            onSelectFilter = { nextFilter -> onSelectFilter(nextFilter) },
            onOpenCatalog = onOpenFilterCatalog
        )

        // Massive edge-to-edge monochrome OpenGL ES 3.0 viewfinder (strictly bounded inside BoxWithConstraints so
        // square unfolded foldables like Galaxy Z Fold NEVER overflow SurfaceView over the Top Bar or Bottom Deck!)
        BoxWithConstraints(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f)
                .padding(horizontal = 8.dp, vertical = 2.dp),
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
            val finderShape = RoundedCornerShape(if (coatedFinderEnabled) 11.dp else 8.dp)
            Box(
                modifier = Modifier
                    .size(width = fitW, height = fitH)
                    .clip(finderShape)
                    .background(PlataColors.ChassisRecessed)
                    .then(
                        if (!coatedFinderEnabled) {
                            Modifier.border(0.75.dp, Color.White.copy(alpha = 0.16f), finderShape)
                        } else Modifier
                    )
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
                                    latestOriginalHold(true)
                                }
                            },
                            onPress = {
                                try { tryAwaitRelease() } finally { endOriginalHold() }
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

                if (coatedFinderEnabled) {
                                OpticalCoatedViewfinderOverlay(
                                    coatedFinderSerial, coatedFinderShutterCount, coatedFinderRoll,
                                    coatedFinderExposureValue, coatedFinderLevel, Modifier.fillMaxSize()
                                )
                            } else ViewfinderCornerMarks(modifier = Modifier.fillMaxSize())
                if (lockedPreviewLabel != null && hasCameraPermission) {
                    Ag47ProPreviewFloatingPill(
                        label = lockedPreviewLabel,
                        onTapUnlock = onTapLockedPreview,
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .padding(top = 10.dp)
                    )
                }
                if (horizonLevelEnabled && !horizonIsFlat) {
                    OpticalHorizonReticleOverlay(
                        rollDegrees = horizonRollDegrees,
                        isLevel = horizonIsLevel,
                        modifier = Modifier.align(Alignment.Center)
                    )
                }
                focusReticleNorm?.let { norm ->
                    if (showFocusReticle) {
                        RangefinderFocusReticleOverlay(
                            normPoint = norm,
                            label = if (focusReticleIsCenterReset) "AF · CENTER" else if (isAeLocked) "AF · AE-L" else "AF · SPOT",
                            isAeLocked = isAeLocked,
                            isCenterReset = focusReticleIsCenterReset,
                            scale = { focusReticleScale.value },
                            alpha = { focusReticleAlpha.value },
                            modifier = Modifier.fillMaxSize()
                        )
                    }
                }
                if (selfTimerRemaining > 0) {
                    SelfTimerCountdownBadge(
                        remaining = selfTimerRemaining,
                        modifier = Modifier.align(Alignment.Center).graphicsLayer { rotationZ = animatedIconRotation }
                    )
                }

                // The permission prompt, update hint and status share the same
                // engraved position. Never draw one message over another.
                val bannerText = if (params.showOriginal) "COLOR NEGATIVE" else statusBanner
                if (!hasCameraPermission && bannerText.isNullOrEmpty()) {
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
                } else if (hasUpdateAvailable && bannerText.isNullOrEmpty()) {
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

                // Whisper-quiet active overrides micro-pill (100% hidden when at defaults -> pure unobstructed glass!)
                if (activeOverrideSummary != null && bannerText.isNullOrEmpty() && !isEvVernierOpen && hasCameraPermission) {
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .padding(top = 10.dp)
                            .clip(RoundedCornerShape(14.dp))
                            .background(Color.Black.copy(alpha = 0.62f))
                            .border(0.7.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(14.dp))
                            .clickable { toggleEvVernier() }
                            .padding(horizontal = 10.dp, vertical = 4.dp)
                    ) {
                        Text(
                            text = activeOverrideSummary,
                            color = PlataColors.WarmGoldHighlight,
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }
                // Viewfinder stays 100% unobstructed — secondary silver controls swap in-place in the lower focal slot!
            }
        }

        // v2.9.3 Mechanical Camera Deck (In-Place Dual-Mode Focal Barrel <-> Brushed Silver-Chrome 5-Instrument Waistband)
        Column(modifier = Modifier.fillMaxWidth()) {
            dualModeInstrumentBar(64.dp)

            // Lower Matte-Black Vulcanite Leatherette Body:
            // Left Shutter Dial | Center 96dp Concentric Shutter | Right EV Dial;
            // Bottom Row: Bottom-Left [PRINT] | Center Pure Matte Vulcanite Breathing Space | Bottom-Right [Selfie Flip]!
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(214.dp)
            ) {
                VulcaniteLeatheretteBackground(
                    topSeam = true,
                    modifier = Modifier.fillMaxSize()
                )

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .align(Alignment.TopCenter)
                        .padding(top = 4.dp),
                    contentAlignment = Alignment.TopCenter
                ) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(top = 2.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.Top
                    ) {
                        HalfMoonShutterDial(
                            activeMode = shutterSpeedMode,
                            audio = audio,
                            liveShutterLabel = liveShutterLabel,
                            onSelectMode = { nextShutter -> onSelectShutterSpeedMode(nextShutter) }
                        )
                        HalfMoonEVDial(
                            evBias = evBias,
                            audio = audio,
                            onEvChange = onEvChange
                        )
                    }

                    LatheTurnedShutterButton(
                        outerDiameter = 96.dp,
                        isCountdownActive = selfTimerRemaining > 0,
                        onClick = {
                            isDrawerOpen = false
                            isEvVernierOpen = false
                            onShutterPressed()
                        },
                        modifier = Modifier.padding(top = 22.dp)
                    )
                }

                // BOTTOM ROW: True-center BoxWithConstraints keeps 35mm Film-Back Memo Window on exact 0.0dp axis beneath Hero Shutter.
                // Uses real side-control budget (2 * (55dp side control + 12dp safe gap) = 134dp);
                // when available center width < 104dp (ultra-narrow viewport), cleanly reflows into 2 stacked rows.
                BoxWithConstraints(
                    modifier = Modifier
                        .fillMaxWidth()
                        .align(Alignment.BottomCenter)
                        .padding(horizontal = 20.dp, vertical = 12.dp)
                ) {
                    val bottomFilmInteraction = remember { MutableInteractionSource() }
                    val availableCenterWidth = maxWidth - 134.dp
                    val shouldStack = availableCenterWidth < 104.dp
                    val portraitMemoWidth = if (shouldStack) {
                        (maxWidth - 16.dp).coerceIn(104.dp, 148.dp)
                    } else {
                        availableCenterWidth.coerceAtMost(148.dp)
                    }

                    if (shouldStack) {
                        Column(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            val builtInFilmsStacked = remember(recipes) { recipes.filter { !it.isCustom } }
                            VintageFilmMemoWindow(
                                stockCode = selectedRecipe.name,
                                iso = selectedRecipe.iso,
                                filter = params.colorFilter,
                                isDrawerOpen = false,
                                width = portraitMemoWidth,
                                height = 44.dp,
                                onDarkVulcanite = true,
                                modifier = Modifier
                                    .pointerInput(selectedRecipe.id, builtInFilmsStacked) {
                                        var totalDragX = 0f
                                        detectHorizontalDragGestures(
                                            onDragStart = { totalDragX = 0f },
                                            onHorizontalDrag = { _, dragAmount -> totalDragX += dragAmount },
                                            onDragEnd = {
                                                if (kotlin.math.abs(totalDragX) > 48f && builtInFilmsStacked.isNotEmpty()) {
                                                    val idx = builtInFilmsStacked.indexOfFirst { it.id == selectedRecipe.id }.coerceAtLeast(0)
                                                    val step = if (totalDragX < 0f) 1 else -1
                                                    val next = builtInFilmsStacked[(idx + step + builtInFilmsStacked.size) % builtInFilmsStacked.size]
                                                    audio.playFilmLoad()
                                                    onSelectRecipe(next)
                                                }
                                            }
                                        )
                                    }
                                    .clickable(
                                        interactionSource = bottomFilmInteraction,
                                        indication = null
                                    ) {
                                        audio.playFilmLoad()
                                        isDrawerOpen = false
                                        isEvVernierOpen = false
                                        onOpenFilmCatalog()
                                    }
                            )
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                UnifiedPrintLabSwitch(
                                    currentNegative = currentNegative,
                                    negativeCount = negativeCount,
                                    pulseActive = printQuickPulseActive,
                                    audio = audio,
                                    onOpenPrintRoom = onOpenPrintRoom,
                                    onOpenDarkroom = onOpenDarkroom,
                                    modifier = Modifier.graphicsLayer { rotationZ = animatedIconRotation }
                                )
                                CameraSelfieFlipButton(
                                    isFrontCamera = isFrontCamera,
                                    audio = audio,
                                    onTap = onToggleCameraPosition,
                                    modifier = Modifier.graphicsLayer { rotationZ = animatedIconRotation }
                                )
                            }
                        }
                    } else {
                        UnifiedPrintLabSwitch(
                            currentNegative = currentNegative,
                            negativeCount = negativeCount,
                            pulseActive = printQuickPulseActive,
                            audio = audio,
                            onOpenPrintRoom = onOpenPrintRoom,
                            onOpenDarkroom = onOpenDarkroom,
                            modifier = Modifier.align(Alignment.CenterStart).graphicsLayer { rotationZ = animatedIconRotation }
                        )

                        val builtInFilmsPortrait = remember(recipes) { recipes.filter { !it.isCustom } }
                        VintageFilmMemoWindow(
                            stockCode = selectedRecipe.name,
                            iso = selectedRecipe.iso,
                            filter = params.colorFilter,
                            isDrawerOpen = false,
                            width = portraitMemoWidth,
                            height = 44.dp,
                            onDarkVulcanite = true,
                            modifier = Modifier
                                .align(Alignment.Center)
                                .pointerInput(selectedRecipe.id, builtInFilmsPortrait) {
                                    var totalDragX = 0f
                                    detectHorizontalDragGestures(
                                        onDragStart = { totalDragX = 0f },
                                        onHorizontalDrag = { _, dragAmount -> totalDragX += dragAmount },
                                        onDragEnd = {
                                            if (kotlin.math.abs(totalDragX) > 48f && builtInFilmsPortrait.isNotEmpty()) {
                                                val idx = builtInFilmsPortrait.indexOfFirst { it.id == selectedRecipe.id }.coerceAtLeast(0)
                                                val step = if (totalDragX < 0f) 1 else -1
                                                val next = builtInFilmsPortrait[(idx + step + builtInFilmsPortrait.size) % builtInFilmsPortrait.size]
                                                audio.playFilmLoad()
                                                onSelectRecipe(next)
                                            }
                                        }
                                    )
                                }
                                .clickable(
                                    interactionSource = bottomFilmInteraction,
                                    indication = null
                                ) {
                                    audio.playFilmLoad()
                                    isDrawerOpen = false
                                    isEvVernierOpen = false
                                    onOpenFilmCatalog()
                                }
                        )

                        CameraSelfieFlipButton(
                            isFrontCamera = isFrontCamera,
                            audio = audio,
                            onTap = onToggleCameraPosition,
                            modifier = Modifier.align(Alignment.CenterEnd).graphicsLayer { rotationZ = animatedIconRotation }
                        )
                    }
                }
            }
        }
        }
    }

    // Long-press Camera M1 / M2 / M3 Hardware Memory Configurator Overlay
    if (showMemoryConfigurator) {
        val headerInk = Color(0xFF141518)
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color.Black.copy(alpha = 0.72f))
                .clickable { showMemoryConfigurator = false },
            contentAlignment = Alignment.BottomCenter
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(topStart = 18.dp, topEnd = 18.dp))
                    .background(Color(0xFF141518))
                    .border(1.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(topStart = 18.dp, topEnd = 18.dp))
                    .clickable(enabled = false) {},
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                // Brushed Titanium Header Bar
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(48.dp)
                ) {
                    SilverChromeTopPlateBackground(modifier = Modifier.fillMaxSize())
                    Row(
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(horizontal = 14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        MachinedSlottedScrew(diameter = 9.dp, angleDegrees = -30f)
                        CrimsonPilotDot(size = 7.dp, glow = false)
                        Text(
                            text = "Ag47 · ${tr("机身记忆档")}",
                            color = headerInk,
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.SansSerif,
                            letterSpacing = (-0.35).sp
                        )
                        Spacer(modifier = Modifier.weight(1f))
                        Box(
                            modifier = Modifier
                                .size(28.dp)
                                .clip(CircleShape)
                                .background(Color.Black.copy(alpha = 0.12f))
                                .clickable { showMemoryConfigurator = false },
                            contentAlignment = Alignment.Center
                        ) {
                            Text("✕", color = headerInk, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                        }
                        MachinedSlottedScrew(diameter = 9.dp, angleDegrees = 42f)
                    }
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(1.4.dp)
                            .align(Alignment.BottomCenter)
                            .background(Color.Black.copy(alpha = 0.92f))
                    )
                }

                // 3 Configurable Camera Memory Slots (M1 / M2 / M3)
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 14.dp),
                    verticalArrangement = Arrangement.spacedBy(9.dp)
                ) {
                    (0..2).forEach { idx ->
                        val label = "M${idx + 1}"
                        val isActive = activeMemorySlotLabel == label
                        val slotLocked = !isMemorySlotUnlocked(idx + 1)
                        val summary = cameraMemorySummaries.getOrElse(idx) { "STREET 400 · 35mm" }
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .cncRecessedWell(cornerRadius = 11.dp)
                                .padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Column(
                                modifier = Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(3.dp)
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    if (isActive) {
                                        CrimsonPilotDot(size = 6.dp)
                                    }
                                    Text(
                                        text = label,
                                        color = if (slotLocked) Color.White.copy(alpha = 0.72f) else Color.White,
                                        fontSize = 13.sp,
                                        fontWeight = FontWeight.Black,
                                        fontFamily = FontFamily.Monospace
                                    )
                                    if (slotLocked) {
                                        Ag47ProMicroBadge(compact = true)
                                    }
                                }
                                Text(
                                    text = summary,
                                    color = PlataMaterialColors.DimEngraving,
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Medium,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1
                                )
                            }

                            Box(
                                modifier = Modifier
                                    .height(32.dp)
                                    .sculptedKeyBackground(
                                        cornerRadius = 7.dp,
                                        isDepressed = isActive,
                                        isCrimsonAccented = isActive
                                    )
                                    .clip(RoundedCornerShape(7.dp))
                                    .clickable {
                                        audio.playFilmLoad()
                                        onRecallCameraMemorySlot(idx)
                                        showMemoryConfigurator = false
                                    }
                                    .padding(horizontal = 11.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(tr("调用"), color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                            }

                            Box(
                                modifier = Modifier
                                    .height(32.dp)
                                    .sculptedKeyBackground(cornerRadius = 7.dp)
                                    .clip(RoundedCornerShape(7.dp))
                                    .clickable {
                                        audio.playSwitchSnap()
                                        onSaveCameraMemorySlot(idx)
                                    }
                                    .padding(horizontal = 9.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(tr("存入当前"), color = PlataMaterialColors.SatinSilverLight, fontSize = 10.5.sp, fontWeight = FontWeight.SemiBold)
                            }
                        }
                    }
                }

                // Bottom Reset to Free Mode (M)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(start = 14.dp, end = 14.dp, bottom = 18.dp)
                        .height(40.dp)
                        .sculptedKeyBackground(cornerRadius = 9.dp)
                        .clip(RoundedCornerShape(9.dp))
                        .clickable {
                            audio.playSwitchSnap()
                            onResetCameraMemoryFreeMode()
                            showMemoryConfigurator = false
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = tr("复位至自由模式 · M"),
                        color = if (activeMemorySlotLabel == "M") PlataMaterialColors.DimEngraving else Color.White,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }
    }
    }
}

// Keep the inlined layout work in separate Compose restart scopes. The original
// combined method exceeded ART's compilation limit even on a standard phone.
@Composable
private fun LandscapeCameraBody(content: @Composable RowScope.() -> Unit) {
    Row(modifier = Modifier.fillMaxSize(), content = content)
}

@Composable
private fun PortraitCameraBody(content: @Composable ColumnScope.() -> Unit) {
    Column(modifier = Modifier.fillMaxSize().background(Color.Black), content = content)
}

// When the UI thread is busy, DOWN and UP can arrive in the same frame, before
// the long-press timer runs. Observe the original timestamps without consuming
// events. Only combinedClickable can accept a gesture or trigger an action.
@OptIn(ExperimentalFoundationApi::class)
private fun Modifier.cameraKey(
    interactionSource: MutableInteractionSource? = null,
    role: Role? = null,
    onClickLabel: String? = null,
    onLongClickLabel: String? = null,
    onClick: () -> Unit,
    onLongClick: () -> Unit
): Modifier = composed {
    val release = remember { CameraKeyRelease() }
    val observed = Modifier.pointerInput(release) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            try {
                while (true) {
                    val change = awaitPointerEvent(PointerEventPass.Initial).changes.singleOrNull() ?: break
                    if (change.id != down.id || change.isConsumed) break
                    if (!change.pressed) {
                        release.record(down.uptimeMillis, change.uptimeMillis, viewConfiguration.longPressTimeoutMillis)
                        awaitPointerEvent(PointerEventPass.Final)
                        break
                    }
                }
            } finally {
                release.clear()
            }
        }
    }
    val click = { if (release.takeLong()) onLongClick() else onClick() }
    if (interactionSource == null) {
        observed.combinedClickable(
            role = role, onClickLabel = onClickLabel, onLongClickLabel = onLongClickLabel,
            onClick = click, onLongClick = onLongClick
        )
    } else {
        observed.combinedClickable(
            interactionSource = interactionSource, indication = null,
            role = role, onClickLabel = onClickLabel, onLongClickLabel = onLongClickLabel,
            onClick = click, onLongClick = onLongClick
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun CameraPlateControls(
    darkEngraving: Color,
    audio: PlataAudioHaptics,
    isEvVernierOpen: Boolean,
    hasActiveProOverride: Boolean,
    hasUpdateAvailable: Boolean,
    onOpenQuickSnap: () -> Unit,
    onOpenSuperSnap: () -> Unit,
    toggleEvVernier: () -> Unit,
    onOpenDiagnostics: () -> Unit,
    isFrontCamera: Boolean = false,
    switchCamera: (() -> Unit)? = null,
    iconRotationDeg: Float = 0f
) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(2.dp)
    ) {
        Box(
            modifier = Modifier
                .size(width = 44.dp, height = 48.dp)
                .clip(RoundedCornerShape(8.dp))
                .cameraKey(
                    role = Role.Button,
                    onClickLabel = tr("快拍模式"),
                    onLongClickLabel = tr("盲拍"),
                    onClick = { audio.playFilterClick(); onOpenQuickSnap() },
                    onLongClick = { audio.playSwitchSnap(); onOpenSuperSnap() }
                ),
            contentAlignment = Alignment.Center
        ) {
            Box(modifier = Modifier.graphicsLayer { rotationZ = iconRotationDeg }) {
                QuickSnapApertureIcon(
                    tint = darkEngraving,
                    size = 16.5.dp
                )
            }
        }

        if (switchCamera != null) {
            Box(
                modifier = Modifier
                    .size(width = 44.dp, height = 48.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(if (isFrontCamera) Color.Black.copy(alpha = 0.12f) else Color.Transparent)
                    .clickable(onClickLabel = if (isFrontCamera) tr("后置光学镜头") else tr("前置自拍镜头")) {
                        audio.playFilterClick()
                        switchCamera()
                    },
                contentAlignment = Alignment.Center
            ) {
                Box(modifier = Modifier.graphicsLayer { rotationZ = iconRotationDeg }) {
                    CameraSelfieFlipIcon(
                        tint = if (isFrontCamera) PlataMaterialColors.CrimsonAccent else darkEngraving,
                        size = 18.dp
                    )
                }
            }

        }

        Box(
            modifier = Modifier
                .size(width = 44.dp, height = 48.dp)
                .clip(RoundedCornerShape(8.dp))
                .background(if (isEvVernierOpen) Color.Black.copy(alpha = 0.12f) else Color.Transparent)
                .clickable(onClickLabel = tr("展开曝光补偿与高阶拍摄工具"), onClick = toggleEvVernier),
            contentAlignment = Alignment.Center
        ) {
            Box(modifier = Modifier.graphicsLayer { rotationZ = iconRotationDeg }) {
                ProToolsSlidersIcon(
                    tint = if (isEvVernierOpen || hasActiveProOverride) PlataMaterialColors.CrimsonAccent else darkEngraving,
                    size = 15.5.dp
                )
            }
            if (hasActiveProOverride && !isEvVernierOpen) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(top = 10.dp, end = 10.dp)
                        .size(5.5.dp)
                        .clip(CircleShape)
                        .background(PlataColors.MechanicalRedGlow)
                )
            }
        }

        Box(
            modifier = Modifier
                .size(width = 48.dp, height = 48.dp)
                .clickable {
                    audio.playFilterClick()
                    onOpenDiagnostics()
                },
            contentAlignment = Alignment.Center
        ) {
            Icon(
                Icons.Outlined.Info,
                contentDescription = if (switchCamera == null) tr("设置") else tr("设置与诊断"),
                tint = if (switchCamera == null && hasUpdateAvailable) PlataMaterialColors.CrimsonAccent else darkEngraving.copy(alpha = 0.88f),
                modifier = Modifier.size(if (switchCamera == null) 15.dp else 16.dp).graphicsLayer { rotationZ = iconRotationDeg }
            )
            if (hasUpdateAvailable) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(top = 10.dp, end = 10.dp)
                        .size(5.5.dp)
                        .clip(CircleShape)
                        .background(PlataColors.MechanicalRedGlow)
                )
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
private fun ProToolsSlidersIcon(tint: Color, size: androidx.compose.ui.unit.Dp) {
    Canvas(modifier = Modifier.size(size)) {
        val stroke = 1.4.dp.toPx()
        val r = 1.9.dp.toPx()
        val ys = listOf(this.size.height * 0.22f, this.size.height * 0.50f, this.size.height * 0.78f)
        val knobXs = listOf(this.size.width * 0.68f, this.size.width * 0.32f, this.size.width * 0.58f)
        for (i in 0..2) {
            val y = ys[i]
            val kx = knobXs[i]
            drawLine(tint, Offset(0f, y), Offset((kx - r - 1f).coerceAtLeast(0f), y), strokeWidth = stroke)
            drawLine(tint, Offset((kx + r + 1f).coerceAtMost(this.size.width), y), Offset(this.size.width, y), strokeWidth = stroke)
            drawCircle(tint, radius = r, center = Offset(kx, y))
        }
    }
}

@Composable
private fun RangefinderFocusReticleOverlay(
    normPoint: Offset,
    label: String,
    isAeLocked: Boolean,
    isCenterReset: Boolean,
    scale: () -> Float,
    alpha: () -> Float,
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
                    scaleX = scale()
                    scaleY = scaleX
                    this.alpha = alpha()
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
    rollDegrees: () -> Float,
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
                .graphicsLayer { rotationZ = if (isLevel) 0f else -rollDegrees() },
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

/** Minimal engraved 6-blade optical aperture icon matching iOS SF Symbol `camera.aperture` for QuickSnap shortcut. */
@Composable
private fun QuickSnapApertureIcon(
    tint: Color,
    size: Dp = 16.5.dp,
    modifier: Modifier = Modifier
) {
    Canvas(modifier = modifier.size(size)) {
        val strokeW = 1.45.dp.toPx()
        val cx = this.size.width * 0.5f
        val cy = this.size.height * 0.5f
        val outerR = (minOf(this.size.width, this.size.height) - strokeW) * 0.5f
        val innerR = outerR * 0.36f
        drawCircle(
            color = tint,
            radius = outerR,
            center = Offset(cx, cy),
            style = Stroke(width = strokeW)
        )
        for (i in 0 until 6) {
            val angle = Math.toRadians(i * 60.0 - 30.0)
            val endAngle = Math.toRadians(i * 60.0 + 36.0)
            val start = Offset(
                cx + (innerR * kotlin.math.cos(angle)).toFloat(),
                cy + (innerR * kotlin.math.sin(angle)).toFloat()
            )
            val end = Offset(
                cx + (outerR * kotlin.math.cos(endAngle)).toFloat(),
                cy + (outerR * kotlin.math.sin(endAngle)).toFloat()
            )
            drawLine(
                color = tint,
                start = start,
                end = end,
                strokeWidth = 1.2.dp.toPx(),
                cap = StrokeCap.Round
            )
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
