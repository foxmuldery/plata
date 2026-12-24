package com.plata.darkroom.ui.supersnap

import android.content.Context
import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.zIndex
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.gl.PlataGLRenderer
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.LocalAppLanguage
import com.plata.darkroom.model.PlataL10n
import com.plata.darkroom.model.SuperSnapExposurePolicy
import com.plata.darkroom.model.SuperSnapFocusStop
import com.plata.darkroom.model.SuperSnapRoll
import com.plata.darkroom.model.ThinLensDOFSolver
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.components.PlataGLViewport
import kotlinx.coroutines.delay
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

/**
 * 1:1 Android port of Report #7 Dual-State Optical Dark-Field Console ("Super-Snap").
 * - Pure OLED #000000 dark-field instrument deck (APL < 4%) with 60s +/-2px pixel-shift anti-burn-in.
 * - Explicit compliance architecture: keeps Android status-bar green privacy indicator visible,
 *   permanent brushed-silver [× EXIT] button, SUPER-SNAP · 24MM nameplate, and 6dp signal-red (#D93025)
 *   ACTIVE tally lamp pulsing 120ms on every shot.
 * - Middle instrument deck: 1px precision horizon level + 6-stop focus vernier (default 2.5m + live DOF)
 *   + metering telemetry + hold-150ms Peek-to-Frame 38%-width B&W rangefinder preview window.
 * - Bottom 38% full-width ambidextrous blind touch shutter plate (Touch-Down instant release + horizontal focus swipe)
 *   + passive Sensor.TYPE_PROXIMITY (<3cm) pocket guard.
 */
@Composable
fun SuperSnapScreen(
    selectedRecipe: FilmRecipe,
    params: DarkroomParams,
    activeRoll: SuperSnapRoll,
    latestDevelopedRoll: SuperSnapRoll?,
    currentNegative: Bitmap?,
    isLiveCameraActive: Boolean,
    hasCameraPermission: Boolean,
    liveIso: Int,
    liveShutterLabel: String,
    evBias: Float,
    horizonRollDegrees: () -> Float,
    horizonIsLevel: Boolean,
    resumed: Boolean,
    onHardwareShutterChange: ((() -> Unit)?) -> Unit,
    audio: PlataAudioHaptics,
    onFocusStopChanged: (SuperSnapFocusStop) -> Unit,
    onCycleRollFormat: () -> Unit,
    onBlindShutterTriggered: (SuperSnapFocusStop, Boolean) -> Boolean,
    onRewindAndDevelop: () -> Unit,
    onOpenLatestContactSheet: (SuperSnapRoll) -> Unit,
    onExit: () -> Unit,
    onSurfaceTextureReady: (SurfaceTexture) -> Unit,
    onSurfaceTextureDestroyed: (SurfaceTexture?) -> Unit,
    onRendererCreated: (PlataGLRenderer) -> Unit
) {
    BackHandler { onExit() }

    val context = LocalContext.current
    val currentLanguage = LocalAppLanguage.current
    var focusStop by remember { mutableStateOf(SuperSnapFocusStop.DEFAULT) }
    var isPeeking by remember { mutableStateOf(false) }
    var tallyPulse by remember { mutableStateOf(false) }
    var isStandbyDimmed by remember { mutableStateOf(false) }
    var isPocketLocked by remember { mutableStateOf(false) }
    var pixelShiftX by remember { mutableIntStateOf(0) }
    var pixelShiftY by remember { mutableIntStateOf(0) }
    var lastActivityMs by remember { mutableLongStateOf(android.os.SystemClock.elapsedRealtime()) }
    var transientBanner by remember { mutableStateOf<String?>(null) }
    var pulseCounter by remember { mutableIntStateOf(0) }
    var wasLevel by remember { mutableStateOf(horizonIsLevel) }

    val signalRed = Color(0xFFD93025)
    val instrumentSilver = Color(0xFFE0E0E0)
    val mutedScale = Color(0xFF8E9299)
    val shutterPlateBg = Color(0xFF0D0E10)
    val silverHairline = Color(0xFF2C2F33)

    val dof = remember(focusStop) { ThinLensDOFSolver.compute(focusStop.distanceMeters) }
    val shutterTier = remember(liveShutterLabel) { SuperSnapExposurePolicy.tierForShutterLabel(liveShutterLabel) }

    // Apply default 2.5m zone focus on entry
    LaunchedEffect(Unit) {
        onFocusStopChanged(focusStop)
    }

    // Level lock blind haptic tick
    LaunchedEffect(horizonIsLevel) {
        if (horizonIsLevel && !wasLevel) {
            audio.playSuperSnapLevelLock()
        }
        wasLevel = horizonIsLevel
    }

    // 120ms tally lamp pulse on every capture
    LaunchedEffect(pulseCounter) {
        if (pulseCounter > 0) {
            tallyPulse = true
            delay(120)
            tallyPulse = false
        }
    }

    // Clear transient status banner
    LaunchedEffect(transientBanner) {
        if (transientBanner != null) {
            delay(1800)
            transientBanner = null
        }
    }

    // 60s +/-2px OLED anti-burn-in pixel shift + 45s idle dimmer
    LaunchedEffect(Unit) {
        val offsets = listOf(-2, -1, 0, 1, 2)
        while (true) {
            delay(15_000)
            val idle = android.os.SystemClock.elapsedRealtime() - lastActivityMs
            if (idle >= 45_000) isStandbyDimmed = true
            pixelShiftX = offsets.random()
            pixelShiftY = offsets.random()
        }
    }

    // Passive Android Proximity Sensor pocket guard (<3cm locks touch shutter, auto-releases)
    DisposableEffect(context, resumed) {
        val sm = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
        val prox = sm?.getDefaultSensor(Sensor.TYPE_PROXIMITY)
        var listening = resumed
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                if (!listening) return
                val cm = event.values.firstOrNull() ?: return
                val maxR = prox?.maximumRange ?: 5f
                isPocketLocked = cm < 3f && cm < maxR
            }
            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
        }
        if (resumed && sm != null && prox != null) {
            sm.registerListener(listener, prox, SensorManager.SENSOR_DELAY_NORMAL)
        }
        onDispose {
            listening = false
            sm?.unregisterListener(listener)
        }
    }

    fun registerActivity() {
        lastActivityMs = android.os.SystemClock.elapsedRealtime()
        if (isStandbyDimmed) isStandbyDimmed = false
    }

    fun selectStop(next: SuperSnapFocusStop) {
        registerActivity()
        if (next == focusStop) return
        focusStop = next
        onFocusStopChanged(next)
        audio.playSuperSnapFocusStep(next)
        val nextDof = ThinLensDOFSolver.compute(next.distanceMeters)
        transientBanner = PlataL10n.trf("估焦 %@ · DOF %@", currentLanguage, next.label, nextDof.formattedStandard)
    }

    fun fireShutter() {
        registerActivity()
        if (!resumed || isPocketLocked) return
        if (!onBlindShutterTriggered(focusStop, shutterTier.isBlurRisk)) return
        pulseCounter += 1
        audio.playSuperSnapFrontCurtain()
    }

    // Both inputs use the live focus stop, pocket lock and tally lamp.
    val shutterLabel = tr("盲拍")
    val latestShutter by rememberUpdatedState<() -> Unit> { fireShutter() }
    DisposableEffect(Unit) {
        onHardwareShutterChange { latestShutter() }
        onDispose { onHardwareShutterChange(null) }
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
    ) {
        val shutterH = (maxHeight * 0.38f).coerceAtLeast(240.dp)
        val peekW = (maxWidth * 0.42f).coerceAtLeast(160.dp)

        Column(
            modifier = Modifier
                .fillMaxSize()
                .offset { IntOffset(pixelShiftX, pixelShiftY) }
                .alpha(if (isStandbyDimmed) 0.25f else 1f)
        ) {
            // 1. TOP COMPLIANCE & MECHANICAL TELEMETRY PLATE
            Column(modifier = Modifier.fillMaxWidth()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(52.dp)
                        .padding(horizontal = 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Box(
                        modifier = Modifier
                            .height(40.dp)
                            .clip(RoundedCornerShape(6.dp))
                            .border(1.dp, silverHairline, RoundedCornerShape(6.dp))
                            .clickable {
                                audio.playFilterClick()
                                onExit()
                            }
                            .padding(horizontal = 10.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = "× EXIT",
                            color = instrumentSilver,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 1.sp
                        )
                    }

                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(
                            text = "SUPER-SNAP · 24MM",
                            color = instrumentSilver,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 1.4.sp
                        )
                        Text(
                            text = selectedRecipe.name,
                            color = mutedScale,
                            fontSize = 8.5.sp,
                            fontFamily = FontFamily.Monospace
                        )
                    }

                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(7.dp)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(9.dp)
                                    .border(0.9.dp, instrumentSilver.copy(alpha = 0.45f), CircleShape),
                                contentAlignment = Alignment.Center
                            ) {
                                Box(
                                    modifier = Modifier
                                        .size(if (tallyPulse) 7.dp else 5.5.dp)
                                        .clip(CircleShape)
                                        .background(signalRed)
                                )
                            }
                            Text(
                                text = "ACTIVE",
                                color = signalRed,
                                fontSize = 8.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace,
                                letterSpacing = 0.8.sp
                            )
                        }

                        Text(
                            text = activeRoll.counterLabel,
                            color = instrumentSilver,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }
                Box(modifier = Modifier.fillMaxWidth().height(1.dp).background(silverHairline))
            }

            // 2. MIDDLE OPTICAL DARK-FIELD INSTRUMENT & PEEK-TO-FRAME DECK
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .weight(1f)
                    .pointerInput(Unit) {
                        detectTapGestures(
                            onPress = {
                                registerActivity()
                                isPeeking = true
                                try { tryAwaitRelease() } finally { isPeeking = false }
                            }
                        )
                    },
                contentAlignment = Alignment.Center
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 18.dp)
                        .alpha(if (isPeeking) 0.14f else 1f),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(20.dp)
                ) {
                    // 1px Precision Electronic Horizon Level
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        Box(modifier = Modifier.width(120.dp).height(18.dp), contentAlignment = Alignment.Center) {
                            Canvas(modifier = Modifier.fillMaxSize()) {
                                val cy = size.height * 0.5f
                                val cx = size.width * 0.5f
                                drawLine(mutedScale.copy(alpha = 0.45f), Offset(cx - 54.dp.toPx(), cy), Offset(cx - 28.dp.toPx(), cy), 1.dp.toPx())
                                drawLine(mutedScale.copy(alpha = 0.45f), Offset(cx + 28.dp.toPx(), cy), Offset(cx + 54.dp.toPx(), cy), 1.dp.toPx())
                            }
                            Box(
                                modifier = Modifier
                                    .graphicsLayer { rotationZ = if (horizonIsLevel) 0f else -horizonRollDegrees() }
                                    .width(44.dp)
                                    .height(if (horizonIsLevel) 1.8.dp else 1.dp)
                                    .background(if (horizonIsLevel) instrumentSilver else mutedScale.copy(alpha = 0.78f))
                            )
                            if (horizonIsLevel) {
                                Box(
                                    modifier = Modifier
                                        .size(5.dp)
                                        .graphicsLayer { rotationZ = 45f }
                                        .background(signalRed)
                                )
                            }
                        }
                        HorizonReadout(horizonIsLevel, horizonRollDegrees, instrumentSilver, mutedScale)
                    }

                    // 6-Stop Mechanical Zone-Focus Vernier Ruler + Red Index Hairline + Live DOF
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(modifier = Modifier.fillMaxWidth()) {
                            SuperSnapFocusStop.entries.forEach { stop ->
                                val active = stop == focusStop
                                Column(
                                    modifier = Modifier
                                        .weight(1f)
                                        .heightIn(min = 44.dp)
                                        .clickable { selectStop(stop) }
                                        .padding(vertical = 2.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.Center
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .width(if (active) 1.8.dp else 0.8.dp)
                                            .height(if (active) 14.dp else 7.dp)
                                            .background(if (active) signalRed else mutedScale.copy(alpha = 0.30f))
                                    )
                                    Spacer(modifier = Modifier.height(5.dp))
                                    Text(
                                        text = stop.label,
                                        color = if (active) instrumentSilver else mutedScale,
                                        fontSize = if (active) 13.sp else 10.5.sp,
                                        fontWeight = if (active) FontWeight.Bold else FontWeight.Medium,
                                        fontFamily = FontFamily.Monospace,
                                        maxLines = 1,
                                        softWrap = false
                                    )
                                }
                            }
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(
                                text = "DOF ${dof.formattedStandard}",
                                color = instrumentSilver.copy(alpha = 0.92f),
                                fontSize = 10.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                fontFamily = FontFamily.Monospace
                            )
                            Text("·", color = mutedScale, fontSize = 10.5.sp)
                            Text(
                                text = "4K ${dof.formattedStrict4K}",
                                color = mutedScale,
                                fontSize = 10.sp,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }

                    // Metering Row + Roll Format & Elastic Rewind
                    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Text(
                                text = liveShutterLabel,
                                color = if (shutterTier.isBlurRisk) Color(0xFFF5A324) else instrumentSilver,
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                fontFamily = FontFamily.Monospace
                            )
                            Text("·", color = mutedScale, fontSize = 11.5.sp)
                            Text("ISO $liveIso", color = instrumentSilver, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
                            Text("·", color = mutedScale, fontSize = 11.5.sp)
                            Text(String.format(Locale.US, "%+.1f EV", evBias), color = mutedScale, fontSize = 11.5.sp, fontFamily = FontFamily.Monospace)
                        }

                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Box(
                                modifier = Modifier
                                    .height(34.dp)
                                    .clip(RoundedCornerShape(6.dp))
                                    .border(0.9.dp, silverHairline, RoundedCornerShape(6.dp))
                                    .clickable {
                                        registerActivity()
                                        audio.playSwitchSnap()
                                        onCycleRollFormat()
                                    }
                                    .padding(horizontal = 10.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(tr(activeRoll.format.shortLabel), color = instrumentSilver, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
                            }

                            if (activeRoll.frames.isNotEmpty()) {
                                Row(
                                    modifier = Modifier
                                        .height(34.dp)
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(shutterPlateBg)
                                        .border(0.9.dp, signalRed.copy(alpha = 0.7f), RoundedCornerShape(6.dp))
                                        .clickable {
                                            registerActivity()
                                            onRewindAndDevelop()
                                        }
                                        .padding(horizontal = 11.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                                ) {
                                    Box(modifier = Modifier.size(5.dp).clip(CircleShape).background(signalRed))
                                    Text(trf("收卷显影 (%@)", activeRoll.frames.size), color = instrumentSilver, fontSize = 10.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                                }
                            } else if (latestDevelopedRoll != null) {
                                Box(
                                    modifier = Modifier
                                        .height(34.dp)
                                        .clip(RoundedCornerShape(6.dp))
                                        .border(0.9.dp, silverHairline, RoundedCornerShape(6.dp))
                                        .clickable {
                                            audio.playFilterClick()
                                            onOpenLatestContactSheet(latestDevelopedRoll)
                                        }
                                        .padding(horizontal = 10.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(trf("最近印相表 (%@)", latestDevelopedRoll.frames.size), color = mutedScale, fontSize = 10.sp, fontFamily = FontFamily.Monospace)
                                }
                            }
                        }
                    }
                }

                // Keep the same Camera2 target while the finder is hidden. Disposing
                // the viewport on release used to stop the entire capture session.
                val finderModifier = if (isPeeking) Modifier else
                    Modifier.zIndex(-1f).alpha(0f).clearAndSetSemantics { }
                Box(modifier = finderModifier) {
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .width(peekW)
                                .height(peekW * 1.333f)
                                .clip(RoundedCornerShape(4.dp))
                                .border(1.dp, instrumentSilver.copy(alpha = 0.65f), RoundedCornerShape(4.dp))
                        ) {
                            PlataGLViewport(
                                bitmap = currentNegative,
                                params = params,
                                previewVisible = isPeeking,
                                useExternalCamera = isLiveCameraActive && hasCameraPermission,
                                modifier = Modifier.fillMaxSize().alpha(0.84f),
                                onSurfaceTextureReady = onSurfaceTextureReady,
                                onSurfaceTextureDestroyed = onSurfaceTextureDestroyed,
                                onRendererCreated = onRendererCreated
                            )
                        }
                        Text(
                            text = tr("PEEK · 松手即灭"),
                            color = mutedScale,
                            fontSize = 9.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 1.2.sp
                        )
                    }
                }

                transientBanner?.let { msg ->
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .padding(top = 10.dp)
                            .clip(RoundedCornerShape(16.dp))
                            .background(shutterPlateBg)
                            .border(0.9.dp, silverHairline, RoundedCornerShape(16.dp))
                            .padding(horizontal = 12.dp, vertical = 5.dp)
                    ) {
                        Text(msg, color = instrumentSilver, fontSize = 10.5.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
                    }
                }
            }

            // 3. BOTTOM 38% FULL-WIDTH AMBIDEXTROUS BLIND TOUCH SHUTTER PLATE
            var dragXAccum by remember { mutableFloatStateOf(0f) }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(shutterH)
                    .padding(horizontal = 10.dp, vertical = 6.dp)
                    .clip(RoundedCornerShape(16.dp))
                    .background(shutterPlateBg)
                    .border(1.dp, if (isPocketLocked) Color(0x77F5A324) else silverHairline, RoundedCornerShape(16.dp))
                    .semantics {
                        role = Role.Button
                        contentDescription = shutterLabel
                        if (isPocketLocked || !resumed) disabled()
                        onClick {
                            if (isPocketLocked || !resumed) false else {
                                latestShutter()
                                true
                            }
                        }
                    }
                    .pointerInput(focusStop, isPocketLocked, resumed) {
                        detectTapGestures(
                            onPress = {
                                if (!isPocketLocked) {
                                    latestShutter()
                                }
                                tryAwaitRelease()
                            }
                        )
                    }
                    .pointerInput(focusStop) {
                        detectDragGestures(
                            onDragStart = { dragXAccum = 0f },
                            onDrag = { change, dragAmount ->
                                change.consume()
                                dragXAccum += dragAmount.x
                                val stepPx = 48.dp.toPx()
                                if (abs(dragXAccum) >= stepPx) {
                                    val delta = (dragXAccum / stepPx).toInt()
                                    dragXAccum -= delta * stepPx
                                    val all = SuperSnapFocusStop.entries
                                    val cur = all.indexOf(focusStop)
                                    val nextIdx = (cur + delta).coerceIn(0, all.lastIndex)
                                    if (nextIdx != cur) selectStop(all[nextIdx])
                                }
                            }
                        )
                    },
                contentAlignment = Alignment.Center
            ) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    if (isPocketLocked) {
                        Text(
                            text = tr("POCKET GUARD · 近距遮挡已防误触"),
                            color = Color(0xFFF5A324),
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 1.sp
                        )
                    } else {
                        Box(
                            modifier = Modifier
                                .width(44.dp)
                                .height(3.dp)
                                .clip(RoundedCornerShape(1.5.dp))
                                .background(if (tallyPulse) signalRed else silverHairline)
                        )
                        Text(
                            text = "TOUCH-DOWN SHUTTER",
                            color = instrumentSilver.copy(alpha = 0.72f),
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 2.sp
                        )
                        Text(
                            text = tr("触即击发 · 左右横滑盲切估焦 · 长按上方瞥视"),
                            color = mutedScale.copy(alpha = 0.82f),
                            fontSize = 9.5.sp
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun HorizonReadout(level: Boolean, degrees: () -> Float, silver: Color, muted: Color) {
    Text(
        text = if (level) "LEVEL LOCK · 0.0°" else String.format(Locale.US, "ROLL %+.1f°", degrees()),
        color = if (level) silver else muted,
        fontSize = 8.5.sp,
        fontFamily = FontFamily.Monospace,
        letterSpacing = 1.sp
    )
}
