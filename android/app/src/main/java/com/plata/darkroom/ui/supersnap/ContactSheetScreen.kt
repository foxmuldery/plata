package com.plata.darkroom.ui.supersnap

import com.plata.darkroom.feedback.FeedbackOrigin
import com.plata.darkroom.feedback.LocalFeedback
import android.graphics.Bitmap
import android.util.LruCache
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.data.ContactSheetPosterRenderer
import com.plata.darkroom.data.SuperSnapRollStore
import com.plata.darkroom.model.ChinagraphMark
import com.plata.darkroom.model.LocalAppLanguage
import com.plata.darkroom.model.PlataL10n
import com.plata.darkroom.model.SuperSnapFrame
import com.plata.darkroom.model.SuperSnapRoll
import com.plata.darkroom.model.tr
import com.plata.darkroom.ui.components.PlataMaterialColors
import com.plata.darkroom.ui.components.sculptedKeyBackground
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.util.Locale

/** Per-sheet budget. Compose may still be drawing a bitmap after LRU eviction. */
private class SheetThumbnails : LruCache<String, Bitmap>(16 * 1024 * 1024) {
    val permits = Semaphore(2)
    override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
}

/**
 * 1:1 Android port of Elastic 15s Crimson Safelight Developing Ritual + Archival 35mm Red-Chinagraph Contact Sheet.
 */
@Composable
fun ContactSheetScreen(
    roll: SuperSnapRoll,
    rollStore: SuperSnapRollStore,
    runDevelopingRitual: Boolean,
    audio: PlataAudioHaptics,
    onUpdateMark: (String, ChinagraphMark) -> Unit,
    onSendFrameToDarkroom: (SuperSnapFrame, Bitmap) -> Unit,
    onPosterExported: () -> Unit = {},
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val currentLanguage = LocalAppLanguage.current
    val scope = rememberCoroutineScope()
    var isDeveloping by remember(roll.id) { mutableStateOf(runDevelopingRitual) }
    var remainingSecs by remember(roll.id) { mutableIntStateOf(if (runDevelopingRitual) 15 else 0) }
    val editLabel = tr("进入银盐暗房精修")
    val loupeEdge = with(androidx.compose.ui.platform.LocalDensity.current) { (264.dp.toPx() * 1.85f).toInt().coerceAtLeast(1) }
    val thumbnails = remember(roll.id) { SheetThumbnails() }
    var loupeFrame by remember(roll.id) { mutableStateOf<SuperSnapFrame?>(null) }
    var loupeBitmap by remember(roll.id) { mutableStateOf<Bitmap?>(null) }
    var openJob by remember(roll.id) { mutableStateOf<Job?>(null) }
    var isExporting by remember { mutableStateOf(false) }
    val feedback = LocalFeedback.current
    var toastText by remember { mutableStateOf<String?>(null) }

    BackHandler {
        if (loupeFrame != null) {
            loupeFrame = null
            loupeBitmap = null
        } else {
            openJob?.cancel()
            onDismiss()
        }
    }
    LaunchedEffect(roll.id, loupeFrame?.id, loupeEdge) {
        val frame = loupeFrame ?: return@LaunchedEffect
        val full = withContext(Dispatchers.IO) { rollStore.loadLoupeBitmap(frame, loupeEdge) }
        if (loupeFrame?.id != frame.id) return@LaunchedEffect
        if (full != null) {
            loupeBitmap = full
        } else if (loupeBitmap == null) {
            loupeFrame = null
            toastText = PlataL10n.tr("底片读取失败或文件超限", currentLanguage)
        }
    }

    val chinagraphRed = Color(0xFFD93025)
    val silverInk = Color(0xFFE0E0E0)

    LaunchedEffect(isDeveloping) {
        if (!isDeveloping) return@LaunchedEffect
        while (remainingSecs > 0 && isDeveloping) {
            delay(1000)
            remainingSecs -= 1
        }
        if (isDeveloping) {
            isDeveloping = false
            audio.playDarkroomDone()
        }
    }

    LaunchedEffect(toastText) {
        if (toastText != null) {
            delay(2200)
            toastText = null
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF09090B))
    ) {
        if (isDeveloping) {
            val infinite = rememberInfiniteTransition(label = "safelight")
            val glowAlpha by infinite.animateFloat(
                initialValue = 0.25f,
                targetValue = 0.56f,
                animationSpec = infiniteRepeatable(tween(1500), RepeatMode.Reverse),
                label = "safelightGlow"
            )
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .clickable {
                        isDeveloping = false
                        remainingSecs = 0
                        audio.playDarkroomDone()
                    },
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center
            ) {
                Box(modifier = Modifier.size(210.dp), contentAlignment = Alignment.Center) {
                    Canvas(modifier = Modifier.fillMaxSize()) {
                        drawCircle(
                            brush = Brush.radialGradient(listOf(chinagraphRed.copy(alpha = glowAlpha), Color.Transparent)),
                            radius = size.minDimension * 0.5f
                        )
                        drawCircle(
                            color = chinagraphRed.copy(alpha = 0.85f),
                            radius = 56.dp.toPx(),
                            style = Stroke(width = 1.6.dp.toPx())
                        )
                    }
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(
                            text = String.format(Locale.US, "%02d s", remainingSecs),
                            color = Color.White,
                            fontSize = 30.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                        Text(
                            text = "DEVELOPING",
                            color = chinagraphRed,
                            fontSize = 9.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 1.6.sp
                        )
                    }
                }
                Spacer(modifier = Modifier.height(16.dp))
                Text(tr("显影定影中 · 银盐接触印相表生成"), color = silverInk, fontSize = 13.5.sp, fontWeight = FontWeight.SemiBold)
                Spacer(modifier = Modifier.height(6.dp))
                Text(tr("轻点屏幕可随时快进直达印相表"), color = PlataMaterialColors.DimEngraving, fontSize = 11.sp)
            }
        } else {
            val picks = roll.frames.count { it.mark == ChinagraphMark.KEEPER || it.mark == ChinagraphMark.PRINT }
            Column(modifier = Modifier.fillMaxSize()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = tr("‹ 返回"),
                        color = silverInk,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier
                            .clickable {
                                openJob?.cancel()
                                audio.playFilterClick()
                                onDismiss()
                            }
                            .padding(vertical = 8.dp, horizontal = 4.dp)
                    )
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Text(
                            text = "CONTACT SHEET · 35MM",
                            color = Color.White,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 1.2.sp
                        )
                        Text(
                            text = "${roll.stockCode} · ${roll.frames.size} EXP · $picks PICKS",
                            color = PlataMaterialColors.DimEngraving,
                            fontSize = 9.5.sp,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                    Box(
                        modifier = Modifier
                            .height(34.dp)
                            .sculptedKeyBackground(cornerRadius = 7.dp, isCrimsonAccented = true)
                            .clip(RoundedCornerShape(7.dp))
                            .clickable(enabled = !isExporting) {
                                isExporting = true
                                audio.playDarkroomExpose()
                                scope.launch {
                                    val ok = try {
                                        withContext(Dispatchers.IO) {
                                            rollStore.sheetExport.export(roll) { page ->
                                                ensureActive()
                                                val poster = ContactSheetPosterRenderer.render(page, rollStore::loadThumbnail)
                                                    ?: return@export false
                                                try {
                                                    ensureActive()
                                                    ContactSheetPosterRenderer.savePosterToGallery(context, poster)
                                                } finally { poster.recycle() }
                                            }
                                        }
                                    } catch (e: kotlinx.coroutines.CancellationException) {
                                        throw e
                                    } catch (_: Exception) { false }
                                    finally { isExporting = false }
                                    if (ok) {
                                        audio.playDarkroomDone()
                                        toastText = PlataL10n.tr("1680px 红蜡笔接触印相表已存相册", currentLanguage)
                                        onPosterExported()
                                    } else {
                                        feedback.open(FeedbackOrigin.CONTACT, PlataL10n.tr("导出失败，请重试", currentLanguage))
                                    }
                                }
                            }
                            .padding(horizontal = 10.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = if (isExporting) tr("导出中") else tr("导出印相表"),
                            color = Color.White,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }

                Text(
                    text = tr("轻点画红圈 ◯ · 长按 8× 放大镜验焦 · 双击 ◎ 直入暗房精修"),
                    color = PlataMaterialColors.DimEngraving,
                    fontSize = 10.sp,
                    modifier = Modifier.align(Alignment.CenterHorizontally).padding(bottom = 8.dp)
                )

                // Top 35mm sprocket rail
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    repeat(18) {
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .height(7.dp)
                                .clip(RoundedCornerShape(1.5.dp))
                                .background(Color.White.copy(alpha = 0.14f))
                        )
                    }
                }

                LazyVerticalGrid(
                    columns = GridCells.Fixed(3),
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(horizontal = 12.dp, vertical = 6.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    items(roll.frames, key = { it.id }) { frame ->
                        var thumb by remember(frame.id) { mutableStateOf(thumbnails.get(frame.id)) }
                        LaunchedEffect(frame.id, thumbnails) {
                            if (thumb != null) return@LaunchedEffect
                            thumb = thumbnails.permits.withPermit {
                                thumbnails.get(frame.id) ?: withContext(Dispatchers.IO) {
                                    rollStore.loadThumbnail(frame)?.also { thumbnails.put(frame.id, it) }
                                }
                            }
                        }
                        val currentThumb by rememberUpdatedState(thumb)
                        fun toggleKeeper() {
                            audio.playDetentTick()
                            val next = if (frame.mark == ChinagraphMark.KEEPER) ChinagraphMark.NONE else ChinagraphMark.KEEPER
                            onUpdateMark(frame.id, next)
                        }
                        fun showLoupe() {
                            openJob?.cancel()
                            audio.playFilterClick()
                            loupeBitmap = currentThumb
                            loupeFrame = frame
                        }
                        fun openOriginal() {
                            audio.playFilmLoad()
                            openJob?.cancel()
                            openJob = scope.launch {
                                val full = withContext(Dispatchers.IO) { rollStore.loadFullBitmap(frame) }
                                if (full == null) {
                                    toastText = PlataL10n.tr("底片读取失败或文件超限", currentLanguage)
                                } else {
                                    onUpdateMark(frame.id, ChinagraphMark.PRINT)
                                    onSendFrameToDarkroom(frame, full)
                                }
                            }
                        }
                        Column(
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(Color(0xFF121316))
                                .padding(6.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text(
                                    text = "▸ ${frame.frameCode}",
                                    color = silverInk.copy(alpha = 0.80f),
                                    fontSize = 9.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace
                                )
                                Text(
                                    text = "✕",
                                    color = if (frame.mark == ChinagraphMark.REJECT) chinagraphRed else PlataMaterialColors.DimEngraving.copy(alpha = 0.70f),
                                    fontSize = 9.5.sp,
                                    fontWeight = FontWeight.Bold,
                                    modifier = Modifier
                                        .clickable {
                                            audio.playSwitchSnap()
                                            val next = if (frame.mark == ChinagraphMark.REJECT) ChinagraphMark.NONE else ChinagraphMark.REJECT
                                            onUpdateMark(frame.id, next)
                                        }
                                        .padding(horizontal = 4.dp)
                                )
                            }

                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(86.dp)
                                    .clip(RoundedCornerShape(3.dp))
                                    .background(Color(0xFF1E1F24))
                                    .border(0.7.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(3.dp))
                                    .semantics(mergeDescendants = true) {
                                        role = Role.Button
                                        selected = frame.mark == ChinagraphMark.KEEPER || frame.mark == ChinagraphMark.PRINT
                                        onClick { toggleKeeper(); true }
                                        onLongClick { showLoupe(); true }
                                        customActions = listOf(CustomAccessibilityAction(editLabel) { openOriginal(); true })
                                    }
                                    .pointerInput(frame.id, frame.mark) {
                                        detectTapGestures(
                                            onTap = { toggleKeeper() },
                                            onDoubleTap = { openOriginal() },
                                            onLongPress = { showLoupe() }
                                        )
                                    }
                            ) {
                                thumb?.let { preview ->
                                    Image(
                                        bitmap = preview.asImageBitmap(),
                                        contentDescription = frame.frameCode,
                                        contentScale = ContentScale.Crop,
                                        modifier = Modifier
                                            .fillMaxSize()
                                            .alpha(if (frame.mark == ChinagraphMark.REJECT) 0.36f else 1f)
                                    )
                                }
                                Canvas(modifier = Modifier.fillMaxSize()) {
                                    when (frame.mark) {
                                        ChinagraphMark.NONE -> Unit
                                        ChinagraphMark.KEEPER -> {
                                            drawOval(
                                                color = chinagraphRed,
                                                topLeft = Offset(4.dp.toPx(), 4.dp.toPx()),
                                                size = androidx.compose.ui.geometry.Size(size.width - 8.dp.toPx(), size.height - 8.dp.toPx()),
                                                style = Stroke(2.6.dp.toPx())
                                            )
                                        }
                                        ChinagraphMark.PRINT -> {
                                            drawOval(
                                                color = chinagraphRed,
                                                topLeft = Offset(3.dp.toPx(), 3.dp.toPx()),
                                                size = androidx.compose.ui.geometry.Size(size.width - 6.dp.toPx(), size.height - 6.dp.toPx()),
                                                style = Stroke(2.6.dp.toPx())
                                            )
                                            drawOval(
                                                color = chinagraphRed,
                                                topLeft = Offset(8.dp.toPx(), 8.dp.toPx()),
                                                size = androidx.compose.ui.geometry.Size(size.width - 16.dp.toPx(), size.height - 16.dp.toPx()),
                                                style = Stroke(1.6.dp.toPx())
                                            )
                                        }
                                        ChinagraphMark.REJECT -> {
                                            drawLine(chinagraphRed.copy(alpha = 0.85f), Offset(10.dp.toPx(), 10.dp.toPx()), Offset(size.width - 10.dp.toPx(), size.height - 10.dp.toPx()), 2.2.dp.toPx())
                                            drawLine(chinagraphRed.copy(alpha = 0.85f), Offset(size.width - 10.dp.toPx(), 10.dp.toPx()), Offset(10.dp.toPx(), size.height - 10.dp.toPx()), 2.2.dp.toPx())
                                        }
                                    }
                                }
                            }

                            Text(
                                text = "${frame.focusDistanceLabel} · ${frame.shutterLabel}",
                                color = if (frame.isBlurWarning) Color(0xFFF5A324) else PlataMaterialColors.DimEngraving,
                                fontSize = 8.2.sp,
                                fontFamily = FontFamily.Monospace,
                                maxLines = 1
                            )
                        }
                    }
                }
            }
        }

        // 8x Circular Optical Loupe Overlay (tap anywhere to dismiss)
        val lf = loupeFrame
        val lb = loupeBitmap
        if (lf != null && lb != null) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.78f))
                    .clickable(onClickLabel = tr("轻点关闭放大镜")) {
                        loupeFrame = null
                        loupeBitmap = null
                    },
                contentAlignment = Alignment.Center
            ) {
                Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    Image(
                        bitmap = lb.asImageBitmap(),
                        contentDescription = "8x Loupe",
                        contentScale = ContentScale.Crop,
                        modifier = Modifier
                            .size(264.dp)
                            .clip(CircleShape)
                            .graphicsLayer { scaleX = 1.85f; scaleY = 1.85f }
                            .border(4.dp, Color(0xFFD0D2D8), CircleShape)
                    )
                    Text(
                        text = "8× OPTICAL LOUPE · ${lf.frameCode} · ${lf.focusDistanceLabel} · ${lf.shutterLabel} · ISO ${lf.iso}",
                        color = Color.White,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                    Text(tr("轻点关闭放大镜"), color = PlataMaterialColors.DimEngraving, fontSize = 10.sp)
                }
            }
        }

        toastText?.let { msg ->
            Box(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = 56.dp)
                    .clip(RoundedCornerShape(16.dp))
                    .background(Color(0xDD141518))
                    .border(0.9.dp, chinagraphRed.copy(alpha = 0.75f), RoundedCornerShape(16.dp))
                    .padding(horizontal = 14.dp, vertical = 7.dp)
            ) {
                Text(msg, color = Color.White, fontSize = 11.5.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
            }
        }
    }
}
