package com.plata.darkroom.ui.camera

import android.animation.ValueAnimator
import android.graphics.Bitmap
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
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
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
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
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
    val totalShutterCount: Long = 0, val unreviewedQuickSnapCount: Int = 0, val latestQuickSnapAtMs: Long = 0L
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
        if (distance.isFinite() && segment.isFinite()) copy(maxDistance = maxOf(maxDistance, distance),
            travel = (travel + segment.coerceAtLeast(0f)).coerceAtMost(42f)) else this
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
    val bodyTone = Color(0xFF14161A)
    val metal = Color(0xFFD4D8DF)
    val latestExit by rememberUpdatedState(onExit)
    val latestFlip by rememberUpdatedState { onSelectFocal(focal.flip()) }
    BoxWithConstraints(Modifier.fillMaxSize().background(bodyTone)) {
        val short = maxHeight < 390.dp
        val reserved = if (short) 199.dp else 243.dp
        val aspect = params.aspectRatio.ratio
        val frameWidth = minOf((maxWidth * (if (aspect > 1f) .90f else .76f)).coerceAtLeast(1.dp),
            ((maxHeight - reserved) * aspect).coerceAtLeast(1.dp), 580.dp)
        val panelWidth = minOf(maxWidth, maxOf(frameWidth, 240.dp))
        Column(
            Modifier.align(Alignment.TopCenter).widthIn(max = panelWidth).fillMaxWidth().fillMaxHeight(),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Row(
                Modifier.width(minOf(panelWidth, maxOf(frameWidth, 96.dp))).height(48.dp).pointerInput(Unit) {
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
                    Modifier.height(48.dp).widthIn(min = 48.dp)
                        .combinedClickable(onClickLabel = tr("返回专业相机"), onLongClickLabel = tr("设置与诊断"),
                            role = Role.Button, onClick = onExit, onLongClick = onSettings),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Canvas(Modifier.size(3.5.dp)) { drawCircle(Color(0xFFC8232C)) }
                    Text("Ag47", color = metal, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                }
                QuickSnapCounter(ledger.unreviewedQuickSnapCount, onReview)
            }
            Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    val glassWidth = minOf(frameWidth, maxWidth, maxHeight * aspect)
                    Box(
                        Modifier.size(glassWidth, glassWidth / aspect)
                            .clip(RoundedCornerShape(24.dp))
                            .pointerInput(Unit) { detectTapGestures(onDoubleTap = { latestFlip() }) }
                    ) {
                        PlataGLViewport(
                            bitmap = bitmap, params = params, useExternalCamera = live && hasCameraPermission,
                            modifier = Modifier.fillMaxSize(), onSurfaceTextureReady = onSurfaceReady,
                            onSurfaceTextureDestroyed = onSurfaceDestroyed, onRendererCreated = onRendererCreated
                        )
                        OpticalCoatedViewfinderOverlay(
                            serial, ledger.totalShutterCount, roll, exposureValue, isPreciseLevel,
                            Modifier.fillMaxSize()
                        )
                        if (blackout) Box(Modifier.fillMaxSize().background(Color(0xFF0E0F12)))
                        if (statusBanner != null && hasCameraPermission) {
                            Text(statusBanner, color = metal, fontSize = 12.sp,
                                modifier = Modifier.align(Alignment.BottomCenter).padding(12.dp)
                                    .background(Color(0xCC14161A), RoundedCornerShape(6.dp))
                                    .padding(horizontal = 8.dp, vertical = 3.dp))
                        }
                        if (!hasCameraPermission) {
                            Text(
                                tr("点击授权相机实时黑白取景"), color = metal, fontSize = 13.sp,
                                modifier = Modifier.align(Alignment.Center).height(48.dp)
                                    .clickable(role = Role.Button, onClick = onPermission).padding(10.dp)
                            )
                        }
                    }
                }
            }
            Spacer(Modifier.height(if (short) 3.dp else 9.dp))
            QuickSnapShutter(capOn, if (short) 57 else 88, onShutter, onRotateTooth, onToggleCap)
            Spacer(Modifier.height(if (short) 3.dp else 10.dp))
            QuickSnapFocalRail(focal, onSelectFocal)
            Spacer(Modifier.height(34.dp))
        }
    }
}

@Composable
private fun QuickSnapCounter(count: Int, onReview: () -> Unit) {
    val digit = count.coerceIn(0, 99).toString().padStart(2, '0')
    Box(
        Modifier.size(48.dp).semantics { contentDescription = digit }
            .clickable(onClickLabel = tr("查看最新快拍"), role = Role.Button, onClick = onReview),
        contentAlignment = Alignment.CenterEnd
    ) {
        Box(Modifier.size(20.dp).clip(CircleShape), contentAlignment = Alignment.Center) {
            Canvas(Modifier.fillMaxSize()) {
                val r = size.minDimension / 2
                drawCircle(Brush.verticalGradient(listOf(Color(0xFF050609), Color(0xFF42474E))), r)
                drawCircle(Brush.radialGradient(listOf(Color(0xFF101114), Color.Black), center, r), r * .84f)
                drawArc(Color(0x7AC8D5DB), 205f, 96f, false,
                    Offset(r * .26f, r * .24f), Size(r * 1.49f, r * 1.49f), style = Stroke(.55.dp.toPx()))
                drawArc(Color(0x3A667077), 24f, 114f, false,
                    Offset(r * .18f, r * .18f), Size(r * 1.64f, r * 1.64f), style = Stroke(.45.dp.toPx()))
            }
            AnimatedContent(
                targetState = digit,
                transitionSpec = {
                    (slideInVertically(tween(90)) { it } togetherWith slideOutVertically(tween(90)) { -it })
                        .using(SizeTransform(clip = true))
                },
                label = "counter"
            ) { value ->
                Text(value, fontFamily = FontFamily.Monospace, fontSize = 8.5.sp,
                    fontWeight = FontWeight.Bold, color = Color(0xFFEFF0F2), maxLines = 1)
            }
        }
    }
}

@Composable
private fun QuickSnapShutter(
    capOn: Boolean, diameter: Int, onFire: () -> Unit, onTooth: () -> Unit, onToggle: () -> Unit
) {
    val fire by rememberUpdatedState(onFire)
    val tooth by rememberUpdatedState(onTooth)
    val toggle by rememberUpdatedState(onToggle)
    val shutterLabel = tr("快门")
    val capLabel = tr(if (capOn) "卸下红帽" else "装上红帽")
    var rotation by remember { mutableFloatStateOf(0f) }
    Canvas(
        Modifier.size(diameter.dp).semantics {
            role = Role.Button
            contentDescription = shutterLabel
            stateDescription = capLabel
            onClick { fire(); true }
            customActions = listOf(androidx.compose.ui.semantics.CustomAccessibilityAction(capLabel) { toggle(); true })
        }.pointerInput(Unit) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                down.consume()
                var gesture = QuickSnapCapDrag()
                var lastPosition = down.position
                rotation = 0f
                try {
                    while (true) {
                        val e = awaitPointerEvent()
                        val c = e.changes.firstOrNull { it.id == down.id } ?: break
                        if (c.isConsumed || e.changes.any { it.id != down.id && it.pressed }) break
                        val next = gesture.move(
                            (c.position - down.position).getDistance() / density,
                            (c.position - lastPosition).getDistance() / density
                        )
                        lastPosition = c.position
                        repeat((next.toothCount - gesture.toothCount).coerceAtLeast(0)) { tooth() }
                        if (!gesture.unscrewed && next.unscrewed) toggle()
                        gesture = next
                        rotation = if (next.mayFire) 0f else next.travel * 5f
                        c.consume()
                        if (!c.pressed) {
                            if (next.mayFire) fire()
                            break
                        }
                    }
                } finally { rotation = 0f }
            }
        }
    ) {
        val r = size.minDimension * .5f
        drawCircle(Color(0xFF090A0C), r)
        drawCircle(Brush.sweepGradient(listOf(Color(0xFF969BA0), Color(0xFFDDE2E8), Color(0xFF555A60),
            Color(0xFFBEC2C8), Color(0xFF696D72), Color(0xFF969BA0)), center), r * .94f)
        for (i in 0 until 60) {
            val a = i * 2.0 * PI / 60.0
            val v = Offset(cos(a).toFloat(), sin(a).toFloat())
            drawLine(if (i % 3 == 0) Color(0x8EEFEEF0) else Color(0x900A0B0D),
                center + v * (r * .82f), center + v * (r * .94f), .7.dp.toPx())
        }
        drawCircle(Brush.verticalGradient(listOf(Color(0xFF303236), Color(0xFFD3D7DB), Color(0xFF899096))),
            r * .77f)
        for (i in 0 until 8) drawCircle(Color(0x225E626A), r * (.30f + i * .054f), style = Stroke(.45.dp.toPx()))
        if (capOn) {
            val cap = r * .77f * .48f
            drawCircle(Color(0xFF44090C), cap + 1.dp.toPx())
            drawCircle(Brush.radialGradient(listOf(Color(0xFFB81D24), Color(0xFF8D151B), Color(0xFF4D0C11)),
                center = center + Offset(-cap * .15f, -cap * .22f), radius = cap * 1.24f), cap)
            drawArc(Color(0x62DE555C), 200f + rotation, 119f, false,
                center - Offset(cap * .83f, cap * .83f), Size(cap * 1.66f, cap * 1.66f), style = Stroke(.65.dp.toPx()))
        } else {
            val hole = r * .16f
            drawCircle(Brush.radialGradient(listOf(Color(0xFF08090B), Color(0xFF131518), Color(0xFF8A9199)), center, hole), hole)
            for (i in 0 until 4) drawArc(Color(0xA7BDC3CA), 208f + rotation + i * 8f, 126f, false,
                center - Offset(hole * (i + 2) / 6f, hole * (i + 2) / 6f),
                Size(hole * (i + 2) / 3f, hole * (i + 2) / 3f), style = Stroke(.5.dp.toPx()))
        }
    }
}

@Composable
private fun QuickSnapFocalRail(focal: QuickSnapFocalState, onSelect: (QuickSnapFocalState) -> Unit) {
    val current by rememberUpdatedState(focal)
    val choose by rememberUpdatedState(onSelect)
    val springAllowed = ValueAnimator.areAnimatorsEnabled()
    val bead by animateFloatAsState(
        (focal.slotIndex + .5f) / 5f,
        animationSpec = if (springAllowed) spring(dampingRatio = .62f, stiffness = 560f) else tween(0),
        label = "silver-bead"
    )
    Box(Modifier.fillMaxWidth().height(54.dp).pointerInput(Unit) {
        fun select(x: Float) { choose(current.selectSlot(QuickSnapFocalState.slotAt(x / size.width.coerceAtLeast(1)))) }
        detectDragGestures(onDragStart = { select(it.x) }) { c, _ -> select(c.position.x); c.consume() }
    }) {
        Canvas(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(26.dp)) {
            val y = size.height * .46f
            val groove = 14.dp.toPx()
            drawRoundRect(Brush.verticalGradient(listOf(Color(0xFF040506), Color(0xFF0A0B0C), Color(0xFF25282C))),
                Offset(size.width * .05f, y - groove / 2), Size(size.width * .90f, groove), CornerRadius(groove / 2))
            for (i in 0..4) {
                val p = Offset((i + .5f) / 5f * size.width, y)
                drawCircle(Color(0xFF030405), 5.dp.toPx(), p)
                drawArc(Color(0xFF272A2D), 0f, 180f, false, p - Offset(5.dp.toPx(), 5.dp.toPx()),
                    Size(10.dp.toPx(), 10.dp.toPx()), style = Stroke(.5.dp.toPx()))
            }
            val c = Offset(size.width * bead, y)
            drawCircle(Color(0xFF000000), 6.dp.toPx(), c + Offset(0f, 1.dp.toPx()))
            drawCircle(Brush.radialGradient(listOf(Color(0xFFEEF1F4), Color(0xFFB6BBC1), Color(0xFF5C6268)),
                c - Offset(1.dp.toPx(), 1.dp.toPx()), 6.dp.toPx()), 5.dp.toPx(), c)
        }
        Row(Modifier.fillMaxWidth().height(48.dp)) {
            (0..4).forEach { index ->
                val label = if (index == 0) tr("前置自拍") else "${QuickSnapFocalState.rearStops[index - 1]} mm"
                Box(
                    Modifier.weight(1f).fillMaxHeight().semantics {
                        contentDescription = label
                        selected = focal.slotIndex == index
                    }.clickable(role = Role.RadioButton) { choose(current.selectSlot(index)) },
                    contentAlignment = Alignment.TopCenter
                ) {
                    if (index == 0) {
                        Canvas(Modifier.padding(top = 4.dp).size(16.dp)) {
                            val p = Offset(size.width / 2, size.height * .36f)
                            drawCircle(Color(0xFFA6ABB1), size.width * .17f, p, style = Stroke(1.2.dp.toPx()))
                            drawArc(Color(0xFFA6ABB1), 195f, 150f, false, Offset(size.width * .14f, size.height * .53f),
                                Size(size.width * .72f, size.height * .55f), style = Stroke(1.2.dp.toPx()))
                        }
                    } else {
                        Text(QuickSnapFocalState.rearStops[index - 1].toString(), fontSize = 13.sp,
                            fontFamily = FontFamily.Monospace, color = Color(0xFFA6ABB1))
                    }
                }
            }
        }
        Canvas(Modifier.fillMaxSize()) {
            val x = size.width / 5f
            drawLine(Color(0xFF5B6067), Offset(x, 2.dp.toPx()), Offset(x, 16.dp.toPx()), 1.2.dp.toPx())
        }
    }
}
