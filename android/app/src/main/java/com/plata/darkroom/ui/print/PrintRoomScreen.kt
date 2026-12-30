package com.plata.darkroom.ui.print

import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AddPhotoAlternate
import androidx.compose.material.icons.outlined.AspectRatio
import androidx.compose.material.icons.outlined.CropRotate
import androidx.compose.material.icons.outlined.DeleteOutline
import androidx.compose.material.icons.outlined.LocalOffer
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material.icons.outlined.StarOutline
import androidx.compose.material.icons.outlined.Tune
import androidx.compose.material.icons.rounded.Star
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import com.plata.darkroom.ui.components.AndroidStudioTopLightOverlay
import com.plata.darkroom.ui.components.PrintRoomDockedDrawer
import com.plata.darkroom.ui.components.PrintRoomMinimalDockButton
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.gl.ExhibitionPlaqueSpec
import com.plata.darkroom.gl.PlataOffscreenExporter
import com.plata.darkroom.gl.OrientedPrintSource
import com.plata.darkroom.gl.PrintExportResult
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintCropAspect
import com.plata.darkroom.model.PrintCropTransform
import com.plata.darkroom.model.PrintExportPreset
import com.plata.darkroom.model.PrintMatStyle
import com.plata.darkroom.model.tr
import com.plata.darkroom.ui.components.Ag47ProMicroBadge
import com.plata.darkroom.ui.components.PlataGLViewport
import com.plata.darkroom.ui.components.cncRecessedWell
import com.plata.darkroom.ui.components.sculptedKeyBackground
import com.plata.darkroom.ui.theme.PlataColors
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.roundToInt

private enum class PrintStudioTab { MOUNT, CROP }

@Composable
private fun PrintOutputSettings(padding: androidx.compose.ui.unit.Dp, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = Modifier.padding(horizontal = padding),
        verticalArrangement = Arrangement.spacedBy(8.dp),
        content = content
    )
}

/**
 * Screen C — v2.8.0 Architectural Gallery Framing & Mounting Studio (Proposal C · 画廊自然光装裱室).
 * Unmistakably distinct from both the Camera Body and Darkroom Enlarger:
 * warm gallery plaster wall + smoked-walnut / espresso-linen framing workbench,
 * 7 museum-grade mounting styles, interactive crop/rotation/straighten + social media aspect guides,
 * collapsed low-frequency spec drawer, pure zero-recipe Film + 7-step Swatch plaque, and permanent 1-tap Share.
 */
internal enum class PrintBannerTone { INFO, SUCCESS, ERROR }

@Composable
internal fun PrintRoomScreen(
    currentNegative: Bitmap?,
    params: DarkroomParams,
    exportPreset: PrintExportPreset,
    cropTransform: PrintCropTransform,
    dualCardExportEnabled: Boolean,
    showFilmInfo: Boolean,
    showTonalSwatches: Boolean,
    showBrandStamp: Boolean,
    hasProAccess: Boolean = true,
    isMatStyleUnlocked: (PrintMatStyle) -> Boolean = { true },
    isPrintLocked: Boolean = false,
    lockedExportButtonLabel: String? = null,
    lockedEmulsionSummary: String? = null,
    onSwitchToFreeEmulsion: (() -> Unit)? = null,
    artistNote: String,
    showArtistNote: Boolean = artistNote.trim().isNotEmpty(),
    isExposing: Boolean,
    isPreparingShare: Boolean,
    exportResult: PrintExportResult?,
    statusBanner: String?,
    statusBannerTone: PrintBannerTone = PrintBannerTone.INFO,
    audio: PlataAudioHaptics,
    onSelectMatStyle: (PrintMatStyle) -> Unit,
    onCropTransformChange: (PrintCropTransform) -> Unit,
    onToggleFilmAndSwatches: (Boolean) -> Unit,
    onToggleBrandStamp: () -> Unit,
    onToggleArtistNote: (Boolean) -> Boolean = { true },
    onArtistNoteChange: (String) -> Unit,
    onSelectExportPreset: (PrintExportPreset) -> Unit,
    onToggleDualCardExport: () -> Unit,
    onExposePrint: (OrientedPrintSource<Bitmap>?) -> Unit,
    onShareCurrentPrint: (OrientedPrintSource<Bitmap>?) -> Unit,
    onBackToDarkroom: () -> Unit,
    onBackToCamera: () -> Unit,
    activeNegativeIndex: Int = 0,
    negativeCount: Int = 0,
    isCurrentNegativeStarred: Boolean = false,
    canToggleStarNegative: Boolean = false,
    canDeleteNegative: Boolean = false,
    preferBackToDarkroom: Boolean = false,
    onStepNegative: (Int) -> Unit = {},
    onToggleStarNegative: () -> Unit = {},
    onDeleteCurrentNegative: (String) -> Unit = {},
    onPickFromGallery: () -> Unit = {},
    currentNegativeIdentity: String? = null,
    isBusyLoadingNegative: Boolean = false
) {
    var activeTab by remember { mutableStateOf(PrintStudioTab.MOUNT) }
    var dockedDrawer by remember { mutableStateOf<PrintRoomDockedDrawer?>(null) }
    var pendingDeleteIdentity by remember { mutableStateOf<String?>(null) }
    var pendingDeleteWasStarred by remember { mutableStateOf(false) }
    var isSpecAccordionOpen by remember { mutableStateOf(false) }
    var showNoteEditor by remember { mutableStateOf(false) }
    var isAdjustingCrop by remember { mutableStateOf(false) }
    val latestArtistNote by rememberUpdatedState(artistNote)
    val latestOnToggleArtistNote by rememberUpdatedState(onToggleArtistNote)
    fun closeNoteEditorIfOpen() {
        if (!showNoteEditor) return
        showNoteEditor = false
        if (latestArtistNote.trim().isEmpty()) {
            latestOnToggleArtistNote(false)
        }
    }
    LaunchedEffect(currentNegativeIdentity, isBusyLoadingNegative) {
        closeNoteEditorIfOpen()
        if (pendingDeleteIdentity != null &&
            (pendingDeleteIdentity != currentNegativeIdentity || isBusyLoadingNegative)
        ) {
            pendingDeleteIdentity = null
        }
    }
    DisposableEffect(Unit) {
        onDispose {
            if (latestArtistNote.trim().isEmpty()) {
                latestOnToggleArtistNote(false)
            }
        }
    }
    fun applyTransformWithClampedPan(next: PrintCropTransform) {
        val nextRatio = next.resolvedRatio(params.aspectRatio).coerceIn(0.45f, 2.2f)
        val baseAspect = currentNegative?.let { it.width.toFloat() / it.height.coerceAtLeast(1).toFloat() } ?: nextRatio
        val orientedAspect = if (next.normalizedQuarterTurns % 2 == 1) (1f / baseAspect.coerceAtLeast(0.01f)) else baseAspect
        val (cx, cy) = next.clampedPan(orientedAspect, nextRatio)
        onCropTransformChange(next.copy(cropPanX = cx, cropPanY = cy))
    }
    BackHandler {
        when {
            showNoteEditor -> closeNoteEditorIfOpen()
            isSpecAccordionOpen -> isSpecAccordionOpen = false
            preferBackToDarkroom -> onBackToDarkroom()
            else -> onBackToCamera()
        }
    }

    // Gallery Studio Palette (Warm European Gallery Plaster Wall + Smoked Walnut / Espresso-Linen Workbench)
    val galleryWallTop = Color(0xFF312E2A)
    val galleryWallMid = Color(0xFF201E1C)
    val galleryWallEdge = Color(0xFF151412)
    val workbenchBg = Color(0xFF161412)
    val workbenchWell = Color(0xFF0F0E0D)
    val warmIvory = Color(0xFFEAE4DA)
    val engravedMuted = Color(0xFF9A938A)
    val warmHairline = Color(0xFFE8DECE)

    val activeMat = params.effectiveMatStyle
    val resolvedRatio = cropTransform.resolvedRatio(params.aspectRatio).coerceIn(0.45f, 2.2f)

    val generation = currentNegative?.generationId
    val displaySource = remember(
        currentNegative, generation, cropTransform.normalizedQuarterTurns, cropTransform.isFlippedHorizontal
    ) {
        if (currentNegative != null && generation != null &&
            (cropTransform.normalizedQuarterTurns != 0 || cropTransform.isFlippedHorizontal)
        ) {
            OrientedPrintSource(
                currentNegative, generation, cropTransform, PlataOffscreenExporter::applyQuarterRotationAndFlip
            )
        } else null
    }
    val displayNegative = displaySource?.image ?: currentNegative

    val miniThumbBmp = remember(displayNegative) {
        displayNegative?.let { src ->
            if (src.isRecycled) return@let null
            val scale = 110f / minOf(src.width, src.height).coerceAtLeast(1)
            val tw = (src.width * scale).roundToInt().coerceAtLeast(32)
            val th = (src.height * scale).roundToInt().coerceAtLeast(32)
            runCatching { Bitmap.createScaledBitmap(src, tw, th, true) }.getOrNull()
        }
    }
    val miniThumbImage = remember(miniThumbBmp) { miniThumbBmp?.asImageBitmap() }
    val bwFilter = remember { ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(0f) }) }

    val mountPaperColor = when (activeMat) {
        PrintMatStyle.OBSIDIAN_MAT -> Color(0xFF121214)
        PrintMatStyle.DOUBLE_RULE -> Color(0xFFF5F2EB)
        PrintMatStyle.INSTANT_PLATE -> Color(0xFFF4F3EF)
        else -> when (params.paperTone) {
            PaperTone.SILVER -> Color(0xFFF2F2F4)
            PaperTone.SELENIUM -> Color(0xFFF2F0EF)
            PaperTone.WARM -> Color(0xFFF5F1EC)
        }
    }
    val dmaxCarrierColor = when (params.paperTone) {
        PaperTone.SILVER -> Color(0xFF0C0C0D)
        PaperTone.SELENIUM -> Color(0xFF0D0B0F)
        PaperTone.WARM -> Color(0xFF100D0A)
    }

    val displayedArtistNote = if (showArtistNote) artistNote else ""
    val hasAnyPlaque = activeMat.supportsExhibitionPlaque &&
        (showFilmInfo || showTonalSwatches || showBrandStamp || displayedArtistNote.trim().isNotEmpty())
    val dateStamp = remember { SimpleDateFormat("yyyy.MM.dd", Locale.US).format(Date()) }
    val swatches = remember(params.paperTone, params.baseRecipeName) {
        ExhibitionPlaqueSpec.swatchColors(params.paperTone, params.baseRecipeName)
    }

    val effectiveAspectLabel = run {
        if (cropTransform.aspect != PrintCropAspect.ORIGINAL) {
            cropTransform.aspect.code
        } else {
            val base = params.aspectRatio.label
            if (cropTransform.normalizedQuarterTurns % 2 == 1) {
                val parts = base.split(":")
                if (parts.size == 2) "${parts[1]}:${parts[0]}" else base
            } else {
                base
            }
        }
    }

    val cropSummaryReadout = run {
        val ratioLabel = if (cropTransform.aspect == PrintCropAspect.ORIGINAL) {
            effectiveAspectLabel
        } else {
            "${cropTransform.aspect.code} ${tr(cropTransform.aspect.socialHint)}"
        }
        val degStr = if (abs(cropTransform.straightenDegrees) < 0.05f) {
            "0°"
        } else {
            String.format(Locale.US, "%+.1f°", cropTransform.straightenDegrees)
        }
        val rotPart = if (cropTransform.normalizedQuarterTurns > 0) " · ${cropTransform.normalizedQuarterTurns * 90}°" else ""
        "$ratioLabel · $degStr$rotPart"
    }

    val specSummary = run {
        val plaquePart = when {
            !activeMat.supportsExhibitionPlaque -> tr("无展签")
            showFilmInfo || showTonalSwatches -> tr("胶卷色卡")
            showBrandStamp -> "Ag47"
            displayedArtistNote.trim().isNotEmpty() -> tr("个人署名")
            else -> tr("展签关")
        }
        val dualPart = if (dualCardExportEnabled) " · ${tr("配方卡")}" else ""
        "$plaquePart · ${tr(exportPreset.labelZh)}$dualPart"
    }

    fun ensureMattedForPlaque(): Boolean {
        val wasMatted = activeMat.supportsExhibitionPlaque
        audio.playFilterClick()
        if (!wasMatted) {
            onSelectMatStyle(PrintMatStyle.MUSEUM_MAT)
        }
        return wasMatted
    }

    val latestCrop by rememberUpdatedState(cropTransform)
    val latestOnCrop by rememberUpdatedState(onCropTransformChange)

    val topBar: @Composable () -> Unit = {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(42.dp)
                .background(galleryWallTop.copy(alpha = 0.55f))
                .padding(horizontal = 16.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .height(38.dp)
                    .clickable {
                        audio.playFilterClick()
                        closeNoteEditorIfOpen()
                        onBackToCamera()
                    },
                contentAlignment = Alignment.CenterStart
            ) {
                Text(
                    text = tr("‹ 相机"),
                    color = warmIvory.copy(alpha = 0.88f),
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.Medium
                )
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(5.5.dp)
                        .clip(CircleShape)
                        .background(PlataColors.MechanicalRed)
                )
                Text(
                    text = "Ag47 · ${tr("装裱室")}",
                    color = warmIvory,
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.SansSerif,
                    letterSpacing = (-0.35).sp
                )
            }

            Box(
                modifier = Modifier
                    .height(38.dp)
                    .clickable {
                        audio.playFilterClick()
                        onPickFromGallery()
                    },
                contentAlignment = Alignment.CenterEnd
            ) {
                Text(
                    text = "+ ${tr("导入")}",
                    color = warmIvory.copy(alpha = 0.90f),
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.Medium
                )
            }
        }
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(0.6.dp)
                .background(warmHairline.copy(alpha = 0.08f))
        )
    }

    @Composable
    fun CroppedPhotoViewport(modifier: Modifier) {
        val effScale = cropTransform.effectiveScale(resolvedRatio)
        val srcAspect = displayNegative?.let { it.width.toFloat() / it.height.coerceAtLeast(1).toFloat() } ?: resolvedRatio
        val canDragPhoto = (activeTab == PrintStudioTab.CROP)
        val (glPanX, glPanY) = cropTransform.previewShaderPan(srcAspect, resolvedRatio)
        val cleanRenderParams = params.copy(
            chemistryMode = com.plata.darkroom.model.DarkroomChemistryMode.STANDARD,
            showOriginal = false,
            showHighlightZebra = false,
            showZoneMap = false,
            showDodgeBurnMask = false,
            dodgeBurnPrimitives = emptyList(),
            zoom = effScale,
            panX = glPanX,
            panY = glPanY,
            straightenDegrees = cropTransform.straightenDegrees
        )
        var boxW by remember { mutableFloatStateOf(200f) }
        var boxH by remember { mutableFloatStateOf(200f) }

        Box(
            modifier = modifier
                .clipToBounds()
                .onSizeChanged {
                    boxW = it.width.toFloat().coerceAtLeast(1f)
                    boxH = it.height.toFloat().coerceAtLeast(1f)
                }
                .pointerInput(activeTab, canDragPhoto, resolvedRatio, srcAspect) {
                    if (!canDragPhoto) return@pointerInput
                    val touchSlop = viewConfiguration.touchSlop
                    awaitEachGesture {
                        try {
                            awaitFirstDown(requireUnconsumed = false)
                            var pastTouchSlop = false
                            var zoomAccum = 1f
                            var panAccum = Offset.Zero
                            while (true) {
                                val event = awaitPointerEvent()
                                val pressed = event.changes.any { it.pressed }
                                if (!pressed) break
                                val zoomChange = event.calculateZoom()
                                val pan = event.calculatePan()
                                if (!pastTouchSlop) {
                                    zoomAccum *= zoomChange
                                    panAccum += pan
                                    val zoomMotion = kotlin.math.abs(1f - zoomAccum) * 100f
                                    if (panAccum.getDistance() > touchSlop || (activeTab == PrintStudioTab.CROP && zoomMotion > touchSlop)) {
                                        pastTouchSlop = true
                                        isAdjustingCrop = true
                                    }
                                }
                                if (pastTouchSlop && (pan != Offset.Zero || (activeTab == PrintStudioTab.CROP && kotlin.math.abs(zoomChange - 1f) > 0.001f))) {
                                    val cur = latestCrop
                                    val nextZoom = if (activeTab == PrintStudioTab.CROP) {
                                        (cur.cropZoom * zoomChange).coerceIn(1f, 3f)
                                    } else {
                                        cur.cropZoom
                                    }
                                    val (curClampedX, curClampedY) = cur.clampedPan(srcAspect, resolvedRatio)
                                    val candidate = cur.copy(
                                        cropZoom = nextZoom,
                                        cropPanX = curClampedX + pan.x / boxW,
                                        cropPanY = curClampedY + pan.y / boxH
                                    )
                                    val (clampedX, clampedY) = candidate.clampedPan(srcAspect, resolvedRatio)
                                    latestOnCrop(candidate.copy(cropPanX = clampedX, cropPanY = clampedY))
                                    event.changes.forEach { if (it.pressed) it.consume() }
                                }
                            }
                        } finally {
                            isAdjustingCrop = false
                        }
                    }
                },
            contentAlignment = Alignment.Center
        ) {
            PlataGLViewport(
                bitmap = displayNegative,
                params = cleanRenderParams,
                useExternalCamera = false,
                modifier = Modifier.fillMaxSize()
            )
            if (isAdjustingCrop || (activeTab == PrintStudioTab.CROP && abs(cropTransform.straightenDegrees) > 0.05f)) {
                Canvas(modifier = Modifier.fillMaxSize()) {
                    for (i in 1..2) {
                        val x = size.width * i / 3f
                        drawLine(Color.White.copy(alpha = 0.34f), Offset(x, 0f), Offset(x, size.height), 0.7.dp.toPx())
                        val y = size.height * i / 3f
                        drawLine(Color.White.copy(alpha = 0.34f), Offset(0f, y), Offset(size.width, y), 0.7.dp.toPx())
                    }
                }
            }
        }
    }

    val latestOnStepNegative by rememberUpdatedState(onStepNegative)

    val previewStage: @Composable (Modifier, Boolean) -> Unit = { stageMod, showHangingLamp ->
        val showStepper = negativeCount > 1
        val showBottomPill = showStepper || canToggleStarNegative || canDeleteNegative
        Box(
            modifier = stageMod
                .background(
                    if (showHangingLamp) {
                        Brush.verticalGradient(listOf(Color(0xFF282522), Color(0xFF1C1A18), Color(0xFF131211)))
                    } else {
                        Brush.verticalGradient(listOf(Color.Transparent, Color(0xFF141210)))
                    }
                )
                .pointerInput(activeTab, negativeCount) {
                    if (negativeCount <= 1 || activeTab != PrintStudioTab.MOUNT) return@pointerInput
                    var accumDx = 0f
                    var accumDy = 0f
                    val swipeThreshold = 48.dp.toPx()
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        accumDx = 0f
                        accumDy = 0f
                        var pointerId = down.id
                        var lastPos = down.position
                        while (true) {
                            val event = awaitPointerEvent()
                            val active = event.changes.filter { it.pressed }
                            if (active.isEmpty()) break
                            if (active.size > 1) {
                                accumDx = 0f
                                break
                            }
                            val ch = active.firstOrNull { it.id == pointerId } ?: active.first()
                            pointerId = ch.id
                            val d = ch.position - lastPos
                            lastPos = ch.position
                            accumDx += d.x
                            accumDy += d.y
                        }
                        if (abs(accumDx) > swipeThreshold && abs(accumDx) > abs(accumDy) * 1.35f) {
                            latestOnStepNegative(if (accumDx < 0f) 1 else -1)
                        }
                    }
                }
        ) {
            if (showHangingLamp) {
            // Soft-feathered Multi-Layer Architectural Museum Wall-Wash Beam (landscape only; portrait uses top optical wash!)
            Canvas(modifier = Modifier.fillMaxSize()) {
                val topCx = size.width * 0.5f
                val lampY = 34.dp.toPx()
                // 3 nested ultra-soft feathered cones simulate optical volumetric diffusion smoothly
                listOf(
                    Triple(1.00f, 0.95f, 0.07f),
                    Triple(0.84f, 0.88f, 0.09f),
                    Triple(0.68f, 0.76f, 0.11f)
                ).forEach { (spreadFrac, depthFrac, peakAlpha) ->
                    val halfBottom = size.width * 0.5f * spreadFrac
                    val cone = androidx.compose.ui.graphics.Path().apply {
                        moveTo(topCx - 16.dp.toPx(), lampY)
                        lineTo(topCx + 16.dp.toPx(), lampY)
                        lineTo(topCx + halfBottom, size.height * depthFrac)
                        lineTo(topCx - halfBottom, size.height * depthFrac)
                        close()
                    }
                    drawPath(
                        path = cone,
                        brush = Brush.verticalGradient(
                            0.00f to Color(0xFFFFF0D0).copy(alpha = peakAlpha),
                            0.40f to Color(0xFFF8E6C6).copy(alpha = peakAlpha * 0.44f),
                            0.76f to Color(0xFFECDCC0).copy(alpha = peakAlpha * 0.12f),
                            1.00f to Color.Transparent,
                            startY = lampY,
                            endY = size.height * depthFrac
                        )
                    )
                }
                drawCircle(
                    brush = Brush.radialGradient(
                        0.0f to Color(0x3BFFF3D6),
                        0.40f to Color(0x18F8E8C8),
                        1.0f to Color.Transparent,
                        center = Offset(topCx, size.height * 0.13f),
                        radius = maxOf(size.width, size.height) * 0.62f
                    ),
                    radius = maxOf(size.width, size.height) * 0.62f,
                    center = Offset(topCx, size.height * 0.13f)
                )
            }

            // Sculpted German Architectural Museum Track Spotlight (Track Rail + Power Adapter + Gimbal Yoke + 5-Fin CNC Heat-Sink Barrel + Fresnel Lens)
            Canvas(
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .size(width = 152.dp, height = 44.dp)
            ) {
                val cx = size.width * 0.5f

                // 1. Ceiling anodized aluminum track rail with recessed busbar hairline
                val railW = 132.dp.toPx()
                val railH = 5.5.dp.toPx()
                val railLeft = cx - railW * 0.5f
                drawRoundRect(
                    brush = Brush.horizontalGradient(
                        0.00f to Color(0xFF242426),
                        0.28f to Color(0xFF47474B),
                        0.72f to Color(0xFF29292C),
                        1.00f to Color(0xFF151517),
                        startX = railLeft,
                        endX = railLeft + railW
                    ),
                    topLeft = Offset(railLeft, 0f),
                    size = Size(railW, railH),
                    cornerRadius = CornerRadius(1.dp.toPx(), 1.dp.toPx())
                )
                drawRect(
                    color = Color.Black.copy(alpha = 0.75f),
                    topLeft = Offset(cx - railW * 0.46f, 3.4.dp.toPx()),
                    size = Size(railW * 0.92f, 1.4.dp.toPx())
                )
                drawLine(
                    color = Color(0x52D6B884),
                    start = Offset(cx - railW * 0.44f, 4.1.dp.toPx()),
                    end = Offset(cx + railW * 0.44f, 4.1.dp.toPx()),
                    strokeWidth = 0.5.dp.toPx()
                )

                // 2. Cylindrical track power adapter block
                val adapterW = 24.dp.toPx()
                val adapterH = 6.8.dp.toPx()
                val adapterLeft = cx - adapterW * 0.5f
                val adapterTop = 3.8.dp.toPx()
                drawRoundRect(
                    brush = Brush.horizontalGradient(
                        0.00f to Color(0xFF1C1C1F),
                        0.32f to Color(0xFF4C4C52),
                        0.68f to Color(0xFF29292D),
                        1.00f to Color(0xFF121214),
                        startX = adapterLeft,
                        endX = adapterLeft + adapterW
                    ),
                    topLeft = Offset(adapterLeft, adapterTop),
                    size = Size(adapterW, adapterH),
                    cornerRadius = CornerRadius(1.8.dp.toPx(), 1.8.dp.toPx())
                )
                drawRoundRect(
                    color = Color.White.copy(alpha = 0.14f),
                    topLeft = Offset(adapterLeft, adapterTop),
                    size = Size(adapterW, adapterH),
                    cornerRadius = CornerRadius(1.8.dp.toPx(), 1.8.dp.toPx()),
                    style = Stroke(0.5.dp.toPx())
                )

                // 3. Machined pivot stem + U-shaped gimbal yoke
                val stemW = 4.8.dp.toPx()
                drawRect(
                    brush = Brush.horizontalGradient(
                        listOf(Color(0xFF333338), Color(0xFF8F8F96), Color(0xFF2E2E33)),
                        startX = cx - stemW * 0.5f,
                        endX = cx + stemW * 0.5f
                    ),
                    topLeft = Offset(cx - stemW * 0.5f, 10.2.dp.toPx()),
                    size = Size(stemW, 4.6.dp.toPx())
                )
                val yokeHalf = 24.5.dp.toPx()
                val yokePath = androidx.compose.ui.graphics.Path().apply {
                    moveTo(cx - yokeHalf, 24.5.dp.toPx())
                    lineTo(cx - yokeHalf, 15.2.dp.toPx())
                    quadraticTo(cx - yokeHalf, 13.0.dp.toPx(), cx - yokeHalf + 4.5.dp.toPx(), 13.0.dp.toPx())
                    lineTo(cx + yokeHalf - 4.5.dp.toPx(), 13.0.dp.toPx())
                    quadraticTo(cx + yokeHalf, 13.0.dp.toPx(), cx + yokeHalf, 15.2.dp.toPx())
                    lineTo(cx + yokeHalf, 24.5.dp.toPx())
                }
                drawPath(yokePath, Color(0xFF57575D), style = Stroke(2.3.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
                drawPath(yokePath, Color.White.copy(alpha = 0.24f), style = Stroke(0.65.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))

                // 4. Sculpted cylindrical anodized aluminum spotlight barrel + 5 CNC heat-sink ribs
                val barrelW = 42.dp.toPx()
                val barrelH = 19.5.dp.toPx()
                val barrelLeft = cx - barrelW * 0.5f
                val barrelTop = 15.0.dp.toPx()
                val barrelCr = CornerRadius(4.2.dp.toPx(), 4.2.dp.toPx())
                // Ambient drop shadow under barrel
                drawRoundRect(
                    color = Color.Black.copy(alpha = 0.55f),
                    topLeft = Offset(barrelLeft, barrelTop + 2.5.dp.toPx()),
                    size = Size(barrelW, barrelH),
                    cornerRadius = barrelCr
                )
                drawRoundRect(
                    brush = Brush.horizontalGradient(
                        0.00f to Color(0xFF171719),
                        0.28f to Color(0xFF4D4D53),
                        0.54f to Color(0xFF313136),
                        0.80f to Color(0xFF1C1C20),
                        1.00f to Color(0xFF101012),
                        startX = barrelLeft,
                        endX = barrelLeft + barrelW
                    ),
                    topLeft = Offset(barrelLeft, barrelTop),
                    size = Size(barrelW, barrelH),
                    cornerRadius = barrelCr
                )
                for (i in 0 until 5) {
                    val fy = barrelTop + (2.6f + i * 2.25f).dp.toPx()
                    drawLine(
                        color = Color.Black.copy(alpha = 0.74f),
                        start = Offset(barrelLeft + 1.2.dp.toPx(), fy),
                        end = Offset(barrelLeft + barrelW - 1.2.dp.toPx(), fy),
                        strokeWidth = 0.95.dp.toPx()
                    )
                    drawLine(
                        color = Color.White.copy(alpha = 0.18f),
                        start = Offset(barrelLeft + 2.2.dp.toPx(), fy + 0.85.dp.toPx()),
                        end = Offset(barrelLeft + barrelW - 2.2.dp.toPx(), fy + 0.85.dp.toPx()),
                        strokeWidth = 0.55.dp.toPx()
                    )
                }
                // Champagne-brass optical snoot collar ring
                val collarY = barrelTop + barrelH - 3.6.dp.toPx()
                drawLine(
                    brush = Brush.horizontalGradient(
                        listOf(Color(0xB8987E56), Color(0xEBE8CC96), Color(0xAD927850)),
                        startX = barrelLeft,
                        endX = barrelLeft + barrelW
                    ),
                    start = Offset(barrelLeft + 0.8.dp.toPx(), collarY),
                    end = Offset(barrelLeft + barrelW - 0.8.dp.toPx(), collarY),
                    strokeWidth = 1.15.dp.toPx()
                )
                drawRoundRect(
                    color = Color.White.copy(alpha = 0.16f),
                    topLeft = Offset(barrelLeft, barrelTop),
                    size = Size(barrelW, barrelH),
                    cornerRadius = barrelCr,
                    style = Stroke(0.65.dp.toPx())
                )

                // Twin slotted steel pivot tension screws
                listOf(-1f, 1f).forEach { side ->
                    val sx = cx + side * yokeHalf
                    val sy = 24.4.dp.toPx()
                    val r = 2.4.dp.toPx()
                    drawCircle(
                        brush = Brush.radialGradient(
                            listOf(Color(0xFFDBDBDF), Color(0xFF6B6B71), Color(0xFF2E2E32)),
                            center = Offset(sx - 0.6.dp.toPx(), sy - 0.6.dp.toPx()),
                            radius = r * 1.2f
                        ),
                        radius = r,
                        center = Offset(sx, sy)
                    )
                    drawCircle(Color.Black.copy(alpha = 0.75f), r, Offset(sx, sy), style = Stroke(0.5.dp.toPx()))
                    drawLine(
                        Color.Black.copy(alpha = 0.85f),
                        Offset(sx - 1.3.dp.toPx(), sy - 0.5.dp.toPx()),
                        Offset(sx + 1.3.dp.toPx(), sy + 0.5.dp.toPx()),
                        strokeWidth = 0.65.dp.toPx()
                    )
                }

                // 5. Recessed warm-tungsten Fresnel lens mouth + incandescent halo
                val lensW = 31.dp.toPx()
                val lensH = 4.0.dp.toPx()
                val lensTop = barrelTop + barrelH - 1.6.dp.toPx()
                drawOval(
                    brush = Brush.radialGradient(
                        listOf(Color(0xBBFFE8B0), Color(0x44FFD88A), Color.Transparent),
                        center = Offset(cx, lensTop + 3.dp.toPx()),
                        radius = 22.dp.toPx()
                    ),
                    topLeft = Offset(cx - 22.dp.toPx(), lensTop - 3.dp.toPx()),
                    size = Size(44.dp.toPx(), 13.dp.toPx())
                )
                drawOval(
                    brush = Brush.horizontalGradient(
                        0.0f to Color(0xFFF2D49E),
                        0.5f to Color(0xFFFFF9E8),
                        1.0f to Color(0xFFF2D49E),
                        startX = cx - lensW * 0.5f,
                        endX = cx + lensW * 0.5f
                    ),
                    topLeft = Offset(cx - lensW * 0.5f, lensTop),
                    size = Size(lensW, lensH)
                )
                drawOval(
                    color = Color.White.copy(alpha = 0.75f),
                    topLeft = Offset(cx - lensW * 0.5f + 3.5.dp.toPx(), lensTop + 0.7.dp.toPx()),
                    size = Size(lensW - 7.dp.toPx(), lensH - 1.4.dp.toPx()),
                    style = Stroke(0.55.dp.toPx())
                )
            }
            }

            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(
                        start = 28.dp,
                        end = 28.dp,
                        top = if (showHangingLamp) 38.dp else 16.dp,
                        bottom = if (showBottomPill) 34.dp else 14.dp
                    ),
                contentAlignment = Alignment.Center
            ) {
            val safeRatio = resolvedRatio.coerceIn(0.35f, 3.2f)
            val uW = if (safeRatio >= 1f) safeRatio else 1f
            val uH = if (safeRatio >= 1f) 1f else (1f / safeRatio)

            when (activeMat) {
                PrintMatStyle.FULL_BLEED -> {
                    val shortEdge = minOf(maxWidth.value / uW, maxHeight.value / uH).coerceAtLeast(40f)
                    Box(
                        modifier = Modifier
                            .size(width = (uW * shortEdge).dp, height = (uH * shortEdge).dp)
                            .shadow(20.dp, RoundedCornerShape(1.dp))
                            .background(Color.Black)
                    ) {
                        CroppedPhotoViewport(Modifier.fillMaxSize())
                    }
                }

                PrintMatStyle.FILM_STRIP -> {
                    val horizontalSprockets = safeRatio > 1.22f
                    val bandFrac = 0.145f
                    val endPadFrac = 0.035f
                    val cardUnitW = if (horizontalSprockets) (uW + endPadFrac * 2f) else (uW + bandFrac * 2f)
                    val cardUnitH = if (horizontalSprockets) (uH + bandFrac * 2f) else (uH + endPadFrac * 2f)
                    val shortEdge = minOf(maxWidth.value / cardUnitW, maxHeight.value / cardUnitH).coerceAtLeast(40f)
                    val photoW = (uW * shortEdge).dp
                    val photoH = (uH * shortEdge).dp
                    val bandSize = (bandFrac * shortEdge).dp
                    val endPad = (endPadFrac * shortEdge).dp

                    if (horizontalSprockets) {
                        Column(
                            modifier = Modifier
                                .width((cardUnitW * shortEdge).dp)
                                .height((cardUnitH * shortEdge).dp)
                                .shadow(22.dp, RoundedCornerShape(1.dp))
                                .background(Color(0xFF0B0B0D))
                                .border(0.6.dp, Color.White.copy(alpha = 0.12f))
                                .padding(horizontal = endPad),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center
                        ) {
                            SprocketRow(isTop = true, stockCode = params.baseRecipeName, stripWidth = photoW, bandHeight = bandSize)
                            CroppedPhotoViewport(
                                Modifier
                                    .size(width = photoW, height = photoH)
                                    .border(0.6.dp, Color.White.copy(alpha = 0.10f))
                            )
                            SprocketRow(isTop = false, stockCode = params.baseRecipeName, stripWidth = photoW, bandHeight = bandSize)
                        }
                    } else {
                        Row(
                            modifier = Modifier
                                .width((cardUnitW * shortEdge).dp)
                                .height((cardUnitH * shortEdge).dp)
                                .shadow(22.dp, RoundedCornerShape(1.dp))
                                .background(Color(0xFF0B0B0D))
                                .border(0.6.dp, Color.White.copy(alpha = 0.12f))
                                .padding(vertical = endPad),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.Center
                        ) {
                            SprocketCol(leading = true, stockCode = params.baseRecipeName, stripHeight = photoH, bandWidth = bandSize)
                            CroppedPhotoViewport(
                                Modifier
                                    .size(width = photoW, height = photoH)
                                    .border(0.6.dp, Color.White.copy(alpha = 0.10f))
                            )
                            SprocketCol(leading = false, stockCode = params.baseRecipeName, stripHeight = photoH, bandWidth = bandSize)
                        }
                    }
                }

                PrintMatStyle.INSTANT_PLATE -> {
                    // Orientation-aware Instant Plate ("半张白底"):
                    // Portrait photo (ratio < 0.96) -> generous ~42% white signature panel on RIGHT;
                    // Landscape / square photo (ratio >= 0.96) -> generous ~42% white signature panel on BOTTOM.
                    val isPortraitInstant = safeRatio < 0.96f
                    val thinFrac = 0.055f
                    val panelFrac = if (isPortraitInstant) (uW * 0.78f) else (uH * if (safeRatio < 1.06f) 0.68f else 0.78f)
                    val cardUnitW = if (isPortraitInstant) (uW + thinFrac + panelFrac) else (uW + thinFrac * 2f)
                    val cardUnitH = if (isPortraitInstant) (uH + thinFrac * 2f) else (uH + thinFrac + panelFrac)
                    val shortEdge = minOf(maxWidth.value / cardUnitW, maxHeight.value / cardUnitH).coerceAtLeast(40f)
                    val photoW = (uW * shortEdge).dp
                    val photoH = (uH * shortEdge).dp
                    val thinPad = (thinFrac * shortEdge).dp
                    val panelPx = (panelFrac * shortEdge).dp
                    val cardW = (cardUnitW * shortEdge).dp
                    val cardH = (cardUnitH * shortEdge).dp
                    val s = (shortEdge / 220f).coerceIn(0.36f, 1.35f)
                    val pocketPad = (shortEdge * 0.006f).coerceAtLeast(0.8f).dp
                    val inkPrimary = Color(0xFF1C1C1F)
                    val inkSecondary = Color(0xFF626268)

                    @Composable
                    fun RecessedInstantPhoto() {
                        Box(
                            modifier = Modifier
                                .size(width = photoW, height = photoH)
                                .background(Color.Black.copy(alpha = 0.24f))
                                .padding(pocketPad)
                                .border((1f * s).coerceAtLeast(0.6f).dp, Color.Black.copy(alpha = 0.30f))
                        ) {
                            CroppedPhotoViewport(Modifier.fillMaxSize())
                        }
                    }

                    if (isPortraitInstant) {
                        Row(
                            modifier = Modifier
                                .size(width = cardW, height = cardH)
                                .shadow(26.dp, RoundedCornerShape(1.dp))
                                .background(mountPaperColor)
                                .border(0.7.dp, Color.White.copy(alpha = 0.42f))
                                .padding(start = thinPad, top = thinPad, bottom = thinPad),
                            verticalAlignment = Alignment.Top
                        ) {
                            RecessedInstantPhoto()
                            if (hasAnyPlaque) {
                                val inset = (15f * s).coerceAtLeast(6f).dp
                                Column(
                                    modifier = Modifier
                                        .size(width = panelPx, height = photoH)
                                        .padding(start = inset, end = inset, top = (10f * s).coerceAtLeast(4f).dp, bottom = (4f * s).coerceAtLeast(2f).dp),
                                    verticalArrangement = Arrangement.SpaceBetween,
                                    horizontalAlignment = Alignment.End
                                ) {
                                    Column(
                                        modifier = Modifier.fillMaxWidth(),
                                        verticalArrangement = Arrangement.spacedBy((3f * s).dp),
                                        horizontalAlignment = Alignment.End
                                    ) {
                                        if (showFilmInfo) {
                                            Text(
                                                text = params.baseRecipeName,
                                                color = inkPrimary,
                                                fontSize = (8.2f * s).coerceAtLeast(4.6f).sp,
                                                fontWeight = FontWeight.SemiBold,
                                                fontFamily = FontFamily.Monospace,
                                                letterSpacing = (0.65f * s).sp,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis
                                            )
                                            val filterPart = if (params.colorFilter == OpticalColorFilter.OFF) "" else "${params.colorFilter.code} · "
                                            Text(
                                                text = "$filterPart${params.paperTone.code}",
                                                color = inkSecondary,
                                                fontSize = (6.8f * s).coerceAtLeast(4.0f).sp,
                                                fontWeight = FontWeight.Medium,
                                                fontFamily = FontFamily.Monospace,
                                                letterSpacing = (0.55f * s).sp,
                                                maxLines = 1
                                            )
                                            Text(
                                                text = dateStamp,
                                                color = inkSecondary,
                                                fontSize = (6.2f * s).coerceAtLeast(3.8f).sp,
                                                fontFamily = FontFamily.Monospace,
                                                maxLines = 1
                                            )
                                        }
                                        if (showTonalSwatches) {
                                            Row(
                                                modifier = Modifier.padding(top = (2f * s).dp),
                                                horizontalArrangement = Arrangement.spacedBy((1.1f * s).coerceAtLeast(0.6f).dp)
                                            ) {
                                                swatches.forEach { argb ->
                                                    Box(
                                                        modifier = Modifier
                                                            .size(width = (7.4f * s).dp, height = (5.2f * s).dp)
                                                            .background(Color(argb))
                                                            .border((0.4f * s).coerceAtLeast(0.3f).dp, inkPrimary.copy(alpha = 0.18f))
                                                    )
                                                }
                                            }
                                        }
                                    }
                                    val trimmedNote = displayedArtistNote.trim()
                                    if (trimmedNote.isNotEmpty()) {
                                        Text(
                                            text = "“$trimmedNote”",
                                            color = inkPrimary,
                                            fontSize = (9.2f * s).coerceAtLeast(5.2f).sp,
                                            fontFamily = FontFamily.Serif,
                                            fontStyle = FontStyle.Italic,
                                            textAlign = androidx.compose.ui.text.style.TextAlign.End,
                                            maxLines = 3,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.fillMaxWidth()
                                        )
                                    }
                                    if (showBrandStamp) {
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            horizontalArrangement = Arrangement.End,
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            Row(
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy((3.8f * s).dp)
                                            ) {
                                                Box(
                                                    modifier = Modifier
                                                        .size((5.6f * s).dp)
                                                        .clip(CircleShape)
                                                        .background(PlataColors.MechanicalRed)
                                                )
                                                Text(
                                                    text = "Ag47",
                                                    color = inkPrimary,
                                                    fontSize = (14.6f * s).coerceAtLeast(7.4f).sp,
                                                    fontWeight = FontWeight.Bold,
                                                    fontFamily = FontFamily.SansSerif,
                                                    letterSpacing = (-0.4f * s).sp,
                                                    maxLines = 1
                                                )
                                            }
                                        }
                                    }
                                }
                            } else {
                                Spacer(modifier = Modifier.size(width = panelPx, height = photoH))
                            }
                        }
                    } else {
                        Column(
                            modifier = Modifier
                                .size(width = cardW, height = cardH)
                                .shadow(26.dp, RoundedCornerShape(1.dp))
                                .background(mountPaperColor)
                                .border(0.7.dp, Color.White.copy(alpha = 0.42f))
                                .padding(start = thinPad, end = thinPad, top = thinPad),
                            horizontalAlignment = Alignment.CenterHorizontally
                        ) {
                            RecessedInstantPhoto()
                            if (hasAnyPlaque) {
                                Column(
                                    modifier = Modifier
                                        .size(width = photoW, height = panelPx)
                                        .padding(bottom = (14f * s).coerceAtLeast(6f).dp),
                                    verticalArrangement = Arrangement.Bottom
                                ) {
                                    val trimmedNote = displayedArtistNote.trim()
                                    if (trimmedNote.isNotEmpty()) {
                                        Text(
                                            text = "“$trimmedNote”",
                                            color = inkPrimary,
                                            fontSize = (10f * s).coerceAtLeast(5.4f).sp,
                                            fontFamily = FontFamily.Serif,
                                            fontStyle = FontStyle.Italic,
                                            maxLines = 2,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.padding(bottom = (10f * s).dp)
                                        )
                                    }
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.Bottom
                                    ) {
                                        Column(
                                            modifier = Modifier.weight(1f).padding(end = (6f * s).dp),
                                            verticalArrangement = Arrangement.spacedBy((2.6f * s).dp)
                                        ) {
                                            if (showFilmInfo) {
                                                val filterPart = if (params.colorFilter == OpticalColorFilter.OFF) "" else " · ${params.colorFilter.code}"
                                                Text(
                                                    text = "${params.baseRecipeName}$filterPart · ${params.paperTone.code}",
                                                    color = inkPrimary,
                                                    fontSize = (7.8f * s).coerceAtLeast(4.4f).sp,
                                                    fontWeight = FontWeight.SemiBold,
                                                    fontFamily = FontFamily.Monospace,
                                                    letterSpacing = (0.6f * s).sp,
                                                    maxLines = 1,
                                                    overflow = TextOverflow.Ellipsis
                                                )
                                            }
                                            if (showFilmInfo || showTonalSwatches) {
                                                Row(
                                                    verticalAlignment = Alignment.CenterVertically,
                                                    horizontalArrangement = Arrangement.spacedBy((5f * s).dp)
                                                ) {
                                                    if (showFilmInfo) {
                                                        Text(
                                                            text = dateStamp,
                                                            color = inkSecondary,
                                                            fontSize = (6.2f * s).coerceAtLeast(3.8f).sp,
                                                            fontFamily = FontFamily.Monospace,
                                                            maxLines = 1
                                                        )
                                                    }
                                                    if (showTonalSwatches) {
                                                        Row(horizontalArrangement = Arrangement.spacedBy((1.1f * s).coerceAtLeast(0.6f).dp)) {
                                                            swatches.forEach { argb ->
                                                                Box(
                                                                    modifier = Modifier
                                                                        .size(width = (7.6f * s).dp, height = (5.4f * s).dp)
                                                                        .background(Color(argb))
                                                                        .border((0.4f * s).coerceAtLeast(0.3f).dp, inkPrimary.copy(alpha = 0.18f))
                                                                )
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        if (showBrandStamp) {
                                            Row(
                                                modifier = Modifier.offset(y = (-1.5f * s).dp),
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy((3.8f * s).dp)
                                            ) {
                                                Box(
                                                    modifier = Modifier
                                                        .size((5.6f * s).dp)
                                                        .clip(CircleShape)
                                                        .background(PlataColors.MechanicalRed)
                                                )
                                                Text(
                                                    text = "Ag47",
                                                    color = inkPrimary,
                                                    fontSize = (14.6f * s).coerceAtLeast(7.4f).sp,
                                                    fontWeight = FontWeight.Bold,
                                                    fontFamily = FontFamily.SansSerif,
                                                    letterSpacing = (-0.4f * s).sp,
                                                    maxLines = 1
                                                )
                                            }
                                        }
                                    }
                                }
                            } else {
                                Spacer(modifier = Modifier.size(width = photoW, height = panelPx))
                            }
                        }
                    }
                }

                else -> {
                    // Strict 1:1 rigid-body proportions matching offscreen exporter; opening spec drawer scales uniformly with zero warping.
                    val isDouble = (activeMat == PrintMatStyle.DOUBLE_RULE)
                    val isObsidian = (activeMat == PrintMatStyle.OBSIDIAN_MAT)
                    val isFiled = (activeMat == PrintMatStyle.FILED_CARRIER)
                    val isSquareish = abs(safeRatio - 1f) < 0.08f
                    val hasNote = displayedArtistNote.trim().isNotEmpty()

                    val sideFrac = when (activeMat) {
                        PrintMatStyle.DOUBLE_RULE -> 0.185f
                        PrintMatStyle.OBSIDIAN_MAT -> if (isSquareish) 0.15f else 0.135f
                        else -> if (isSquareish) 0.15f else 0.13f
                    }
                    val topFrac = sideFrac
                    val bottomFrac = when (activeMat) {
                        PrintMatStyle.DOUBLE_RULE -> {
                            val baseB = topFrac * 1.34f
                            if (hasAnyPlaque) maxOf(baseB, if (hasNote) 0.27f else 0.235f) else baseB
                        }
                        PrintMatStyle.OBSIDIAN_MAT -> {
                            val baseB = topFrac * 1.36f
                            if (hasAnyPlaque) maxOf(baseB, if (hasNote) 0.245f else 0.205f) else baseB
                        }
                        else -> {
                            val mult = if (safeRatio >= 1.45f || isSquareish) 1.38f else 1.35f
                            val baseB = topFrac * mult
                            if (hasAnyPlaque) maxOf(baseB, if (hasNote) 0.245f else 0.205f) else baseB
                        }
                    }

                    val cardUnitW = uW + sideFrac * 2f
                    val cardUnitH = uH + topFrac + bottomFrac
                    val shortEdge = minOf(maxWidth.value / cardUnitW, maxHeight.value / cardUnitH).coerceAtLeast(40f)
                    val photoW = (uW * shortEdge).dp
                    val photoH = (uH * shortEdge).dp
                    val sidePad = (sideFrac * shortEdge).dp
                    val topPad = (topFrac * shortEdge).dp
                    val bottomPad = (bottomFrac * shortEdge).dp
                    val cardW = (cardUnitW * shortEdge).dp
                    val cardH = (cardUnitH * shortEdge).dp
                    val s = (shortEdge / 220f).coerceIn(0.38f, 1.35f)
                    val carrierPad = if (isFiled) (shortEdge * 0.032f).coerceAtLeast(2f).dp else 0.dp

                    Column(
                        modifier = Modifier
                            .size(width = cardW, height = cardH)
                            .shadow(26.dp, RoundedCornerShape(1.dp))
                            .background(mountPaperColor)
                            .border(0.7.dp, if (isObsidian) Color.White.copy(alpha = 0.16f) else Color.White.copy(alpha = 0.42f))
                            .padding(start = sidePad, end = sidePad, top = topPad),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        Box(
                            modifier = Modifier
                                .size(width = photoW, height = photoH)
                                .background(if (isFiled) dmaxCarrierColor else Color.Transparent)
                                .padding(carrierPad)
                                .then(
                                    when (activeMat) {
                                        PrintMatStyle.MUSEUM_MAT -> Modifier.border((0.8f * s).coerceAtLeast(0.5f).dp, Color.Black.copy(alpha = 0.32f))
                                        PrintMatStyle.OBSIDIAN_MAT -> Modifier
                                            .border((0.6f * s).coerceAtLeast(0.45f).dp, Color.White.copy(alpha = 0.22f))
                                            .padding((3.5f * s).coerceAtLeast(1.4f).dp)
                                            .border((0.7f * s).coerceAtLeast(0.5f).dp, Color.White.copy(alpha = 0.36f))
                                        PrintMatStyle.DOUBLE_RULE -> Modifier
                                            .border((1f * s).coerceAtLeast(0.6f).dp, Color.Black.copy(alpha = 0.44f))
                                            .padding((4.5f * s).coerceAtLeast(1.8f).dp)
                                            .border((0.7f * s).coerceAtLeast(0.5f).dp, Color.Black.copy(alpha = 0.46f))
                                        else -> Modifier
                                    }
                                )
                        ) {
                            CroppedPhotoViewport(Modifier.fillMaxSize())
                        }

                        if (hasAnyPlaque) {
                            val inkPrimary = if (isObsidian) Color(0xFFE8E4DD) else Color(0xFF1C1C1F)
                            val inkSecondary = if (isObsidian) Color(0xFF9E9A93) else Color(0xFF626268)
                            Column(
                                modifier = Modifier
                                    .width(photoW)
                                    .height(bottomPad),
                                verticalArrangement = Arrangement.Center
                            ) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height((0.6f * s).coerceAtLeast(0.45f).dp)
                                        .background(inkPrimary.copy(alpha = 0.14f))
                                )
                                Spacer(modifier = Modifier.height((4.5f * s).dp))
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.Bottom
                                ) {
                                    Column(
                                        modifier = Modifier.weight(1f).padding(end = (6f * s).dp),
                                        verticalArrangement = Arrangement.spacedBy((2.4f * s).dp)
                                    ) {
                                        if (showFilmInfo) {
                                            val filterPart = if (params.colorFilter == OpticalColorFilter.OFF) "" else " · ${params.colorFilter.code}"
                                            Text(
                                                text = "${params.baseRecipeName}$filterPart · ${params.paperTone.code}",
                                                color = inkPrimary,
                                                fontSize = (7.6f * s).coerceAtLeast(4.2f).sp,
                                                fontWeight = FontWeight.SemiBold,
                                                fontFamily = FontFamily.Monospace,
                                                letterSpacing = (0.6f * s).sp,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis
                                            )
                                        }
                                        if (showFilmInfo || showTonalSwatches) {
                                            Row(
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy((5f * s).dp)
                                            ) {
                                                if (showFilmInfo) {
                                                    Text(
                                                        text = dateStamp,
                                                        color = inkSecondary,
                                                        fontSize = (6.2f * s).coerceAtLeast(3.8f).sp,
                                                        fontFamily = FontFamily.Monospace,
                                                        maxLines = 1
                                                    )
                                                }
                                                if (showTonalSwatches) {
                                                    Row(horizontalArrangement = Arrangement.spacedBy((1.1f * s).coerceAtLeast(0.6f).dp)) {
                                                        swatches.forEach { argb ->
                                                            Box(
                                                                modifier = Modifier
                                                                    .size(width = (7.6f * s).dp, height = (5.4f * s).dp)
                                                                    .background(Color(argb))
                                                                    .border((0.4f * s).coerceAtLeast(0.3f).dp, inkPrimary.copy(alpha = 0.18f))
                                                            )
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        val trimmedNote = displayedArtistNote.trim()
                                        if (trimmedNote.isNotEmpty()) {
                                            Text(
                                                text = "“$trimmedNote”",
                                                color = inkPrimary,
                                                fontSize = (8.6f * s).coerceAtLeast(4.8f).sp,
                                                fontFamily = FontFamily.Serif,
                                                fontStyle = FontStyle.Italic,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis
                                            )
                                        }
                                    }

                                    // Bottom-right Ag47 signature: tight Swiss-German geometric sans logotype, flush-bottom aligned!
                                    if (showBrandStamp) {
                                        Row(
                                            modifier = Modifier.offset(y = (-1.5f * s).dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy((3.8f * s).dp)
                                        ) {
                                            Box(
                                                modifier = Modifier
                                                    .size((5.4f * s).dp)
                                                    .clip(CircleShape)
                                                    .background(PlataColors.MechanicalRed)
                                            )
                                            Text(
                                                text = "Ag47",
                                                color = inkPrimary,
                                                fontSize = (14.2f * s).coerceAtLeast(7.2f).sp,
                                                fontWeight = FontWeight.Bold,
                                                fontFamily = FontFamily.SansSerif,
                                                letterSpacing = (-0.4f * s).sp,
                                                maxLines = 1
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            val bannerText = statusBanner
            if (!bannerText.isNullOrBlank()) {
                val (prefix, prefixColor) = when (statusBannerTone) {
                    PrintBannerTone.SUCCESS -> "✓ " to Color(0xFFF5E8C4)
                    PrintBannerTone.ERROR -> "! " to PlataColors.MechanicalRed
                    PrintBannerTone.INFO -> "• " to warmIvory.copy(alpha = 0.68f)
                }
                Row(
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .clip(RoundedCornerShape(16.dp))
                        .background(workbenchWell.copy(alpha = 0.94f))
                        .border(0.8.dp, warmHairline.copy(alpha = 0.32f), RoundedCornerShape(16.dp))
                        .padding(horizontal = 14.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = prefix,
                        color = prefixColor,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                    Text(
                        text = bannerText,
                        color = warmIvory,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
            }

            // Subtle crop/straighten readout chip when in CROP tab or modified
            if (activeTab == PrintStudioTab.CROP ||
                cropTransform.aspect != PrintCropAspect.ORIGINAL ||
                abs(cropTransform.straightenDegrees) >= 0.05f ||
                cropTransform.normalizedQuarterTurns > 0
            ) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(top = 8.dp, end = 12.dp)
                        .clip(RoundedCornerShape(50))
                        .background(workbenchWell.copy(alpha = 0.76f))
                        .border(0.6.dp, warmHairline.copy(alpha = 0.18f), RoundedCornerShape(50))
                        .padding(horizontal = 9.dp, vertical = 4.dp)
                ) {
                    Text(
                        text = cropSummaryReadout,
                        color = warmIvory.copy(alpha = 0.76f),
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Medium,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }

            // Architectural Negative Batch Stepper Pill (☆ | ‹ 1 / N › | 🗑)
            // Star sits left of the index and trash sits right of the index to prevent accidental deletion.
            if (showBottomPill) {
                val clampedIdx = activeNegativeIndex.coerceIn(0, (negativeCount - 1).coerceAtLeast(0))
                val starGold = Color(0xFFE8C97E)
                Row(
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .padding(bottom = 6.dp)
                        .clip(RoundedCornerShape(50))
                        .background(workbenchWell.copy(alpha = 0.84f))
                        .border(0.7.dp, warmHairline.copy(alpha = 0.22f), RoundedCornerShape(50))
                        .padding(horizontal = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    if (canToggleStarNegative) {
                        Box(
                            modifier = Modifier
                                .size(width = 28.dp, height = 26.dp)
                                .clickable(enabled = !isExposing && !isPreparingShare) {
                                    onToggleStarNegative()
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = if (isCurrentNegativeStarred) Icons.Rounded.Star else Icons.Outlined.StarOutline,
                                contentDescription = tr(if (isCurrentNegativeStarred) "取消星标" else "标记星标"),
                                tint = if (isCurrentNegativeStarred) starGold else warmIvory.copy(alpha = 0.68f),
                                modifier = Modifier.size(14.dp)
                            )
                        }
                        Box(
                            modifier = Modifier
                                .width(0.6.dp)
                                .height(12.dp)
                                .background(warmHairline.copy(alpha = 0.22f))
                        )
                    }
                    if (showStepper) {
                        Box(
                            modifier = Modifier
                                .size(width = 24.dp, height = 26.dp)
                                .clickable { onStepNegative(-1) },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = "‹",
                                color = if (clampedIdx > 0) warmIvory else engravedMuted.copy(alpha = 0.32f),
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                        Text(
                            text = "${clampedIdx + 1} / $negativeCount",
                            color = warmIvory.copy(alpha = 0.88f),
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace
                        )
                        Box(
                            modifier = Modifier
                                .size(width = 24.dp, height = 26.dp)
                                .clickable { onStepNegative(1) },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = "›",
                                color = if (clampedIdx < negativeCount - 1) warmIvory else engravedMuted.copy(alpha = 0.32f),
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    } else {
                        Text(
                            text = "1 / 1",
                            color = warmIvory.copy(alpha = 0.88f),
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace,
                            modifier = Modifier.padding(horizontal = 6.dp)
                        )
                    }
                    if (canDeleteNegative) {
                        Box(
                            modifier = Modifier
                                .width(0.6.dp)
                                .height(12.dp)
                                .background(warmHairline.copy(alpha = 0.22f))
                        )
                        Box(
                            modifier = Modifier
                                .size(width = 28.dp, height = 26.dp)
                                .clickable(enabled = !isExposing && !isPreparingShare && !isBusyLoadingNegative && currentNegativeIdentity != null) {
                                    audio.playDetentTick()
                                    pendingDeleteWasStarred = isCurrentNegativeStarred
                                    pendingDeleteIdentity = currentNegativeIdentity
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                imageVector = Icons.Outlined.DeleteOutline,
                                contentDescription = tr("从底片库移除"),
                                tint = warmIvory.copy(alpha = 0.74f),
                                modifier = Modifier.size(13.5.dp)
                            )
                        }
                    }
                }
            }
            val targetToDelete = pendingDeleteIdentity
            if (targetToDelete != null) {
                AlertDialog(
                    onDismissRequest = { pendingDeleteIdentity = null },
                    containerColor = Color(0xFF1C1A18),
                    titleContentColor = warmIvory,
                    textContentColor = engravedMuted,
                    title = {
                        Text(
                            text = tr("移除当前底片？"),
                            fontSize = 15.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                    },
                    text = {
                        Text(
                            text = tr(
                                if (pendingDeleteWasStarred) "该底片已加星标，移除后仅从 Ag47 底片库移除，不会删除系统相册中的原图。"
                                else "仅从 Ag47 底片库移除，不会删除系统相册中的原图。"
                            ),
                            fontSize = 12.5.sp,
                            lineHeight = 18.sp
                        )
                    },
                    dismissButton = {
                        TextButton(onClick = { pendingDeleteIdentity = null }) {
                            Text(tr("取消"), color = engravedMuted)
                        }
                    },
                    confirmButton = {
                        TextButton(
                            onClick = {
                                pendingDeleteIdentity = null
                                if (targetToDelete == currentNegativeIdentity && !isBusyLoadingNegative) {
                                    onDeleteCurrentNegative(targetToDelete)
                                }
                            }
                        ) {
                            Text(tr("移除"), color = Color(0xFFD94A4A), fontWeight = FontWeight.SemiBold)
                        }
                    }
                )
            }
        }
    }

    val workbenchHeaderBar: @Composable (androidx.compose.ui.unit.Dp, Boolean) -> Unit = { hPad, isLandscapeBar ->
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = hPad)
                .padding(top = if (isLandscapeBar) 0.dp else 2.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Row(
                modifier = Modifier
                    .cncRecessedWell(cornerRadius = 9.dp)
                    .padding(3.dp),
                horizontalArrangement = Arrangement.spacedBy(3.dp)
            ) {
                listOf(
                    PrintStudioTab.MOUNT to tr("装帧版式"),
                    PrintStudioTab.CROP to tr("裁切旋转")
                ).forEach { (tab, title) ->
                    val isSel = (activeTab == tab)
                    Row(
                        modifier = Modifier
                            .height(30.dp)
                            .then(
                                if (isSel) Modifier.sculptedKeyBackground(cornerRadius = 6.5.dp)
                                else Modifier
                            )
                            .clip(RoundedCornerShape(6.5.dp))
                            .clickable {
                                if (activeTab != tab) {
                                    audio.playFilterClick()
                                    closeNoteEditorIfOpen()
                                    activeTab = tab
                                }
                            }
                            .padding(horizontal = 11.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(5.dp)
                                .clip(CircleShape)
                                .background(if (isSel) PlataColors.MechanicalRed else Color.White.copy(alpha = 0.14f))
                        )
                        Text(
                            text = title,
                            color = if (isSel) warmIvory else engravedMuted,
                            fontSize = 12.sp,
                            fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium,
                            letterSpacing = 0.35.sp
                        )
                    }
                }
            }

            // Prominent High-Contrast Brushed-Silver Machined Darkroom Enlarger Hero Button
            Row(
                modifier = Modifier
                    .height(if (isLandscapeBar) 34.dp else 36.dp)
                    .shadow(5.dp, RoundedCornerShape(8.dp))
                    .clip(RoundedCornerShape(8.dp))
                    .background(
                        Brush.verticalGradient(
                            listOf(Color(0xFFEAECEF), Color(0xFFCDD1D7), Color(0xFFB3B8C0))
                        )
                    )
                    .border(
                        width = 1.dp,
                        brush = Brush.verticalGradient(
                            listOf(Color.White.copy(alpha = 0.90f), Color(0xFF565A62))
                        ),
                        shape = RoundedCornerShape(8.dp)
                    )
                    .clickable {
                        audio.playSwitchSnap()
                        closeNoteEditorIfOpen()
                        onBackToDarkroom()
                    }
                    .padding(horizontal = if (isLandscapeBar) 11.dp else 13.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                Box(
                    modifier = Modifier
                        .size(5.5.dp)
                        .clip(CircleShape)
                        .background(PlataColors.MechanicalRed)
                )
                Text(
                    text = tr("暗房精修"),
                    color = Color(0xFF141518),
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold,
                    letterSpacing = 0.35.sp,
                    maxLines = 1
                )
                Text(
                    text = "›",
                    color = Color(0xFF282A30),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold
                )
            }
        }
    }

    val workbenchCenterBody: @Composable (androidx.compose.ui.unit.Dp, Boolean) -> Unit = { hPad, useLandscapeGrid ->
        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            // High-Frequency Primary Workspace
            if (activeTab == PrintStudioTab.MOUNT) {
                if (useLandscapeGrid) {
                    val allStyles = PrintMatStyle.entries
                    val row1 = allStyles.take(4)
                    val row2 = allStyles.drop(4)
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(horizontal = hPad)
                            .cncRecessedWell(cornerRadius = 12.dp)
                            .padding(horizontal = 8.dp, vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Row(modifier = Modifier.fillMaxWidth()) {
                            row1.forEach { style ->
                                val isSel = (activeMat == style)
                                Column(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clickable {
                                            audio.playSwitchSnap()
                                            onSelectMatStyle(style)
                                            closeNoteEditorIfOpen()
                                        },
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(5.dp)
                                ) {
                                    MiniatureFrameSpecimen(style = style, isSelected = isSel, thumb = miniThumbImage, bwFilter = bwFilter, warmIvory = warmIvory, isPortraitPhoto = resolvedRatio < 0.96f)
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                                        if (isSel) {
                                            Box(modifier = Modifier.size(3.5.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                                        }
                                        Text(
                                            text = tr(style.shortZh),
                                            color = if (isSel) warmIvory else engravedMuted,
                                            fontSize = 9.5.sp,
                                            fontWeight = if (isSel) FontWeight.SemiBold else FontWeight.Normal,
                                            maxLines = 1
                                        )
                                    }
                                }
                            }
                        }
                        Row(modifier = Modifier.fillMaxWidth()) {
                            row2.forEach { style ->
                                val isSel = (activeMat == style)
                                Column(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clickable {
                                            audio.playSwitchSnap()
                                            onSelectMatStyle(style)
                                            closeNoteEditorIfOpen()
                                        },
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(5.dp)
                                ) {
                                    MiniatureFrameSpecimen(style = style, isSelected = isSel, thumb = miniThumbImage, bwFilter = bwFilter, warmIvory = warmIvory, isPortraitPhoto = resolvedRatio < 0.96f)
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                                        if (isSel) {
                                            Box(modifier = Modifier.size(3.5.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                                        }
                                        Text(
                                            text = tr(style.shortZh),
                                            color = if (isSel) warmIvory else engravedMuted,
                                            fontSize = 9.5.sp,
                                            fontWeight = if (isSel) FontWeight.SemiBold else FontWeight.Normal,
                                            maxLines = 1
                                        )
                                    }
                                }
                            }
                            // 8th balanced archival specification plate cell
                            Column(
                                modifier = Modifier
                                    .weight(1f)
                                    .clickable {
                                        audio.playFilterClick()
                                        isSpecAccordionOpen = !isSpecAccordionOpen
                                        if (!isSpecAccordionOpen) closeNoteEditorIfOpen()
                                    },
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                Column(
                                    modifier = Modifier
                                        .size(width = 58.dp, height = 66.dp)
                                        .clip(RoundedCornerShape(4.dp))
                                        .background(workbenchWell.copy(alpha = 0.92f))
                                        .border(0.7.dp, warmHairline.copy(alpha = if (isSpecAccordionOpen) 0.36f else 0.16f), RoundedCornerShape(4.dp))
                                        .padding(horizontal = 4.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.Center
                                ) {
                                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                                        Box(modifier = Modifier.size(4.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                                        Text("Ag47", color = warmIvory.copy(alpha = 0.90f), fontSize = 8.5.sp, fontWeight = FontWeight.Bold)
                                    }
                                    Spacer(modifier = Modifier.height(4.dp))
                                    Box(modifier = Modifier.width(34.dp).height(0.6.dp).background(warmHairline.copy(alpha = 0.16f)))
                                    Spacer(modifier = Modifier.height(4.dp))
                                    Text(
                                        text = params.baseRecipeName,
                                        color = warmIvory.copy(alpha = 0.82f),
                                        fontSize = 7.sp,
                                        fontWeight = FontWeight.Bold,
                                        fontFamily = FontFamily.Monospace,
                                        maxLines = 1
                                    )
                                    Text(
                                        text = "${tr(params.paperTone.labelZh)} · $effectiveAspectLabel",
                                        color = engravedMuted,
                                        fontSize = 6.8.sp,
                                        maxLines = 1
                                    )
                                }
                                Text(
                                    text = tr("规格签"),
                                    color = if (isSpecAccordionOpen) warmIvory else engravedMuted,
                                    fontSize = 9.5.sp,
                                    fontWeight = if (isSpecAccordionOpen) FontWeight.SemiBold else FontWeight.Normal,
                                    maxLines = 1
                                )
                            }
                        }
                    }
                } else {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState())
                            .padding(horizontal = hPad, vertical = 2.dp),
                        horizontalArrangement = Arrangement.spacedBy(11.dp)
                    ) {
                        PrintMatStyle.entries.forEach { style ->
                            val isSel = (activeMat == style)
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(5.dp),
                                modifier = Modifier.clickable {
                                    audio.playSwitchSnap()
                                    onSelectMatStyle(style)
                                    closeNoteEditorIfOpen()
                                }
                            ) {
                                Box {
                                    MiniatureFrameSpecimen(
                                        style = style,
                                        isSelected = isSel,
                                        thumb = miniThumbImage,
                                        bwFilter = bwFilter,
                                        warmIvory = warmIvory,
                                        isPortraitPhoto = resolvedRatio < 0.96f
                                    )
                                    if (!isMatStyleUnlocked(style)) {
                                        Ag47ProMicroBadge(
                                            compact = true,
                                            modifier = Modifier
                                                .align(Alignment.TopEnd)
                                                .padding(2.dp)
                                        )
                                    }
                                }
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(3.dp)
                                ) {
                                    if (isSel) {
                                        Box(
                                            modifier = Modifier
                                                .size(3.5.dp)
                                                .clip(CircleShape)
                                                .background(PlataColors.MechanicalRed)
                                        )
                                    }
                                    Text(
                                        text = tr(style.shortZh),
                                        color = if (isSel) warmIvory else engravedMuted,
                                        fontSize = 9.8.sp,
                                        fontWeight = if (isSel) FontWeight.SemiBold else FontWeight.Normal,
                                        maxLines = 1
                                    )
                                }
                            }
                        }
                    }
                }
            } else {
                // Tab 2: Crop, 90° Rotation, Fine Straighten Vernier Ruler & Social Media Aspect Ratios
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = hPad),
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        CropKey(label = "↺ -90°", active = false, dimmed = false, well = workbenchWell, hairline = warmHairline, ivory = warmIvory, muted = engravedMuted, modifier = Modifier.weight(1f)) {
                            audio.playSwitchSnap()
                            applyTransformWithClampedPan(cropTransform.rotatedCounterClockwise())
                        }
                        CropKey(label = "↻ +90°", active = false, dimmed = false, well = workbenchWell, hairline = warmHairline, ivory = warmIvory, muted = engravedMuted, modifier = Modifier.weight(1f)) {
                            audio.playSwitchSnap()
                            applyTransformWithClampedPan(cropTransform.rotatedClockwise())
                        }
                        CropKey(label = "⇄ ${tr("镜像")}", active = cropTransform.isFlippedHorizontal, dimmed = false, well = workbenchWell, hairline = warmHairline, ivory = warmIvory, muted = engravedMuted, modifier = Modifier.weight(1f)) {
                            audio.playFilterClick()
                            applyTransformWithClampedPan(cropTransform.copy(isFlippedHorizontal = !cropTransform.isFlippedHorizontal))
                        }
                        CropKey(label = tr("复原"), active = false, dimmed = cropTransform.isIdentity, well = workbenchWell, hairline = warmHairline, ivory = warmIvory, muted = engravedMuted, modifier = Modifier.weight(1f)) {
                            if (!cropTransform.isIdentity) {
                                audio.playSwitchSnap()
                                onCropTransformChange(PrintCropTransform())
                            }
                        }
                    }

                    // Precision Engraved Straighten Vernier Ruler (-15° .. 0° .. +15°)
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = hPad),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text(
                            text = tr("水平"),
                            color = engravedMuted,
                            fontSize = 9.5.sp,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1,
                            softWrap = false,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.widthIn(min = 28.dp, max = 64.dp)
                        )
                        StraightenVernierBar(
                            degrees = cropTransform.straightenDegrees,
                            audio = audio,
                            warmIvory = warmIvory,
                            onChange = { nextDeg ->
                                isAdjustingCrop = true
                                val srcAspectNow = displayNegative?.let { it.width.toFloat() / it.height.coerceAtLeast(1).toFloat() } ?: resolvedRatio
                                val candidate = cropTransform.copy(straightenDegrees = nextDeg)
                                val (cx, cy) = candidate.clampedPan(srcAspectNow, resolvedRatio)
                                onCropTransformChange(candidate.copy(cropPanX = cx, cropPanY = cy))
                            },
                            onFinished = { isAdjustingCrop = false },
                            modifier = Modifier.weight(1f)
                        )
                        Text(
                            text = if (abs(cropTransform.straightenDegrees) < 0.05f) "0.0°" else String.format(Locale.US, "%+.1f°", cropTransform.straightenDegrees),
                            color = if (abs(cropTransform.straightenDegrees) < 0.05f) engravedMuted else warmIvory,
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1,
                            softWrap = false,
                            modifier = Modifier.widthIn(min = 40.dp)
                        )
                    }

                    // Social-guided Aspect Ratio chips
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .horizontalScroll(rememberScrollState())
                            .padding(horizontal = hPad),
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        PrintCropAspect.entries.forEach { asp ->
                            val isSel = (cropTransform.aspect == asp)
                            Column(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(6.dp))
                                    .background(if (isSel) Color(0xFF24201D) else workbenchWell.copy(alpha = 0.78f))
                                    .border(
                                        if (isSel) 0.9.dp else 0.6.dp,
                                        if (isSel) warmHairline.copy(alpha = 0.50f) else warmHairline.copy(alpha = 0.12f),
                                        RoundedCornerShape(6.dp)
                                    )
                                    .clickable {
                                        audio.playFilterClick()
                                        onCropTransformChange(cropTransform.copy(aspect = asp, cropPanX = 0f, cropPanY = 0f))
                                    }
                                    .padding(horizontal = 10.dp, vertical = 5.dp),
                                horizontalAlignment = Alignment.CenterHorizontally
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(3.dp)
                                ) {
                                    if (isSel) {
                                        Box(
                                            modifier = Modifier
                                                .size(3.5.dp)
                                                .clip(CircleShape)
                                                .background(PlataColors.MechanicalRed)
                                        )
                                    }
                                    Text(
                                        text = if (asp == PrintCropAspect.ORIGINAL) tr(asp.code) else asp.code,
                                        color = if (isSel) warmIvory else engravedMuted,
                                        fontSize = 10.5.sp,
                                        fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                                Text(
                                    text = tr(asp.socialHint),
                                    color = if (isSel) warmIvory.copy(alpha = 0.76f) else engravedMuted.copy(alpha = 0.68f),
                                    fontSize = 8.sp
                                )
                            }
                        }
                    }
                }
            }

            // Low-Frequency Collapsible Accordion Row (Collapsed by Default: 展签与输出规格)
            PrintOutputSettings(hPad) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(36.dp)
                        .sculptedKeyBackground(cornerRadius = 8.dp, isDepressed = isSpecAccordionOpen)
                        .clip(RoundedCornerShape(8.dp))
                        .clickable {
                            audio.playFilterClick()
                            isSpecAccordionOpen = !isSpecAccordionOpen
                            if (!isSpecAccordionOpen) closeNoteEditorIfOpen()
                        }
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(
                        text = tr("展签与输出规格"),
                        color = warmIvory.copy(alpha = 0.86f),
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium,
                        letterSpacing = 0.5.sp
                    )
                    Text(
                        text = "$specSummary  ${if (isSpecAccordionOpen) "▴" else "▾"}",
                        color = engravedMuted,
                        fontSize = 10.sp,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                if (isSpecAccordionOpen) {
                    if (showNoteEditor) {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(36.dp)
                                .clip(RoundedCornerShape(6.dp))
                                .background(workbenchWell)
                                .border(0.7.dp, warmHairline.copy(alpha = 0.22f), RoundedCornerShape(6.dp))
                                .padding(horizontal = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Box(modifier = Modifier.weight(1f)) {
                                if (artistNote.isEmpty()) {
                                    Text(tr("输入作品标题或作者留言..."), color = engravedMuted, fontSize = 12.sp)
                                }
                                BasicTextField(
                                    value = artistNote,
                                    onValueChange = { if (it.length <= 42 || it.length < artistNote.length) onArtistNoteChange(it) },
                                    singleLine = true,
                                    textStyle = TextStyle(color = warmIvory, fontSize = 12.sp),
                                    cursorBrush = SolidColor(warmIvory),
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                            if (artistNote.isNotEmpty()) {
                                Text(
                                    text = "✕",
                                    color = engravedMuted,
                                    fontSize = 11.5.sp,
                                    modifier = Modifier
                                        .clickable {
                                            audio.playFilterClick()
                                            onArtistNoteChange("")
                                            onToggleArtistNote(false)
                                            showNoteEditor = false
                                        }
                                        .padding(horizontal = 4.dp)
                                )
                            }
                            Text(
                                text = tr("完成"),
                                color = warmIvory,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                modifier = Modifier.clickable {
                                    audio.playFilterClick()
                                    closeNoteEditorIfOpen()
                                }
                            )
                        }
                    }

                    // Paired Plaque Switches: [ 胶卷与色卡 ] [ Ag47 落款 ] [ 作者留言 ]
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        val filmSwatchOn = (showFilmInfo || showTonalSwatches) && activeMat.supportsExhibitionPlaque
                        SpecChip(tr("胶卷与色卡"), filmSwatchOn, workbenchWell, warmHairline, warmIvory, engravedMuted, Modifier.weight(1f)) {
                            val wasMatted = ensureMattedForPlaque()
                            val targetOn = if (wasMatted) !(showFilmInfo && showTonalSwatches) else true
                            onToggleFilmAndSwatches(targetOn)
                        }
                        Box(modifier = Modifier.weight(1f)) {
                            SpecChip(tr("Ag47 落款"), showBrandStamp && activeMat.supportsExhibitionPlaque, workbenchWell, warmHairline, warmIvory, engravedMuted, Modifier.fillMaxWidth()) {
                                val wasMatted = ensureMattedForPlaque()
                                val targetOn = if (wasMatted) !showBrandStamp else true
                                if (showBrandStamp != targetOn) onToggleBrandStamp()
                            }
                            if (!hasProAccess) {
                                Ag47ProMicroBadge(
                                    compact = true,
                                    modifier = Modifier
                                        .align(Alignment.TopEnd)
                                        .padding(top = 1.dp, end = 2.dp)
                                )
                            }
                        }
                        Box(modifier = Modifier.weight(1f)) {
                            SpecChip(tr("个人署名"), showArtistNote && activeMat.supportsExhibitionPlaque, workbenchWell, warmHairline, warmIvory, engravedMuted, Modifier.fillMaxWidth()) {
                                val wasMatted = ensureMattedForPlaque()
                                if (!wasMatted || !showArtistNote) {
                                    if (onToggleArtistNote(true)) {
                                        showNoteEditor = true
                                    }
                                } else if (artistNote.trim().isEmpty()) {
                                    if (onToggleArtistNote(true)) {
                                        showNoteEditor = true
                                    }
                                } else {
                                    onToggleArtistNote(false)
                                    showNoteEditor = false
                                }
                            }
                            if (!hasProAccess) {
                                Ag47ProMicroBadge(
                                    compact = true,
                                    modifier = Modifier
                                        .align(Alignment.TopEnd)
                                        .padding(top = 1.dp, end = 2.dp)
                                )
                            }
                        }
                    }

                    // Output Resolution Presets
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        PrintExportPreset.entries.forEach { preset ->
                            SpecChip(tr(preset.labelZh), exportPreset == preset, workbenchWell, warmHairline, warmIvory, engravedMuted, Modifier.weight(1f)) {
                                audio.playSwitchSnap()
                                onSelectExportPreset(preset)
                            }
                        }
                    }

                    // Dual Darkroom Recipe Card toggle
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(6.dp))
                            .background(workbenchWell.copy(alpha = 0.68f))
                            .border(0.6.dp, warmHairline.copy(alpha = 0.11f), RoundedCornerShape(6.dp))
                            .clickable {
                                audio.playSwitchSnap()
                                onToggleDualCardExport()
                            }
                            .padding(horizontal = 10.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                Text(tr("附带暗房配方卡"), color = warmIvory.copy(alpha = 0.88f), fontSize = 11.sp, fontWeight = FontWeight.Medium)
                                if (!hasProAccess) {
                                    Ag47ProMicroBadge(compact = true, showLock = true)
                                }
                            }
                            Text(tr("同步存一张暗房配方分享卡"), color = engravedMuted, fontSize = 9.sp, fontFamily = FontFamily.Monospace)
                        }
                        Text(
                            text = if (dualCardExportEnabled) "ON" else "OFF",
                            color = if (dualCardExportEnabled) PlataColors.MechanicalRed else engravedMuted,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }
            }
        }
    }

    val workbenchActionDock: @Composable (androidx.compose.ui.unit.Dp, Boolean) -> Unit = { hPad, compact ->
            if (lockedEmulsionSummary != null && onSwitchToFreeEmulsion != null) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = hPad)
                        .padding(bottom = 6.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .background(Color.White.copy(alpha = 0.05f))
                        .border(0.7.dp, Color(0xFFE2C894).copy(alpha = 0.28f), RoundedCornerShape(8.dp))
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(7.dp)
                ) {
                    Ag47ProMicroBadge(compact = true)
                    Text(
                        text = com.plata.darkroom.model.trf("当前底片含 Ag+ 效果（%@）", lockedEmulsionSummary),
                        color = Color(0xFFD2D2D6),
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(Color.White.copy(alpha = 0.14f))
                            .border(0.6.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(50))
                            .clickable {
                                audio.playFilmLoad()
                                onSwitchToFreeEmulsion()
                            }
                            .padding(horizontal = 9.dp, vertical = 4.dp)
                    ) {
                        Text(
                            text = tr("切回免费卷"),
                            color = Color.White,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }
                }
            }

            // Bottom Permanent Skeuomorphic Machined Action Bar: Left [Sculpted Gunmetal 分享] + Right [Recessed Crimson-Enamel 冲印保存 · EXPOSE]
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = hPad)
                    .padding(bottom = if (compact) 10.dp else 12.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Box(
                    modifier = Modifier
                        .width(if (compact) 106.dp else 116.dp)
                        .cncRecessedWell(cornerRadius = 11.dp)
                        .padding(2.5.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(46.dp)
                            .sculptedKeyBackground(cornerRadius = 9.dp)
                            .clip(RoundedCornerShape(9.dp))
                            .clickable(enabled = !isPreparingShare && !isExposing && !isBusyLoadingNegative) {
                                onShareCurrentPrint(displaySource)
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        if (isPreparingShare) {
                            CircularProgressIndicator(modifier = Modifier.size(16.dp), strokeWidth = 1.8.dp, color = warmIvory)
                        } else {
                            Text(
                                text = "↑ ${tr("分享")}",
                                color = warmIvory,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold,
                                letterSpacing = 0.5.sp
                            )
                        }
                    }
                }

                Box(
                    modifier = Modifier
                        .weight(1f)
                        .cncRecessedWell(cornerRadius = 11.dp)
                        .padding(2.5.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(46.dp)
                            .shadow(6.dp, RoundedCornerShape(9.dp))
                            .clip(RoundedCornerShape(9.dp))
                            .background(
                                Brush.verticalGradient(
                                    0.00f to Color(0xFFDE2C34),
                                    0.45f to Color(0xFFC01C26),
                                    1.00f to Color(0xFF92121A)
                                )
                            )
                            .border(
                                1.dp,
                                Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.45f), Color.Black.copy(alpha = 0.55f))),
                                RoundedCornerShape(9.dp)
                            )
                            .clickable(enabled = !isExposing && !isBusyLoadingNegative) { onExposePrint(displaySource) },
                        contentAlignment = Alignment.Center
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            if (isExposing) {
                                CircularProgressIndicator(modifier = Modifier.size(15.dp), strokeWidth = 1.8.dp, color = Color.White)
                            } else if (isPrintLocked) {
                                Ag47ProMicroBadge(compact = true, showLock = true)
                            } else {
                                Box(
                                    modifier = Modifier
                                        .size(7.5.dp)
                                        .clip(CircleShape)
                                        .background(Color.White)
                                        .border(0.6.dp, Color.Black.copy(alpha = 0.35f), CircleShape)
                                )
                            }
                            Text(
                                text = if (isExposing) tr("正在冲印...")
                                else if (isPrintLocked) (lockedExportButtonLabel ?: tr("解锁 Ag47+ 并导出"))
                                else tr("冲印保存"),
                                color = Color.White,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace,
                                letterSpacing = 0.6.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                }
            }
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(galleryWallEdge)
    ) {
        val isLandscape = maxWidth > maxHeight
        if (isLandscape) {
            val consoleW = (maxWidth * 0.44f).coerceIn(356.dp, 404.dp)
            Row(modifier = Modifier.fillMaxSize()) {
                Column(modifier = Modifier.weight(1f).fillMaxHeight()) {
                    topBar()
                    previewStage(Modifier.fillMaxWidth().weight(1f), true)
                }
                // 3-Zone Architectural Landscape Framing Console (Pinned Top Bar | Vertically Balanced 4×2 Grid | Pinned Bottom EXPOSE Dock)
                Column(
                    modifier = Modifier
                        .width(consoleW)
                        .fillMaxHeight()
                        .background(Brush.verticalGradient(listOf(Color(0xFF191714), workbenchBg)))
                        .border(0.8.dp, warmHairline.copy(alpha = 0.14f))
                ) {
                    // Zone 1: Fixed Top Control Bar (42.dp matching left gallery topBar)
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(42.dp)
                            .background(galleryWallTop.copy(alpha = 0.32f)),
                        contentAlignment = Alignment.Center
                    ) {
                        workbenchHeaderBar(14.dp, true)
                    }
                    Box(modifier = Modifier.fillMaxWidth().height(0.6.dp).background(warmHairline.copy(alpha = 0.09f)))

                    // Zone 2: Vertically Balanced Center Workspace (scrolls smoothly if spec drawer opens)
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .weight(1f)
                            .verticalScroll(rememberScrollState())
                            .padding(vertical = 10.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        workbenchCenterBody(14.dp, true)
                    }

                    // Zone 3: Fixed Bottom Ergonomic Action Dock
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(Brush.verticalGradient(listOf(Color(0xFF191614), workbenchWell)))
                    ) {
                        Box(modifier = Modifier.fillMaxWidth().height(0.6.dp).background(warmHairline.copy(alpha = 0.11f)))
                        Spacer(modifier = Modifier.height(10.dp))
                        workbenchActionDock(14.dp, true)
                    }
                }
            }
        } else {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(listOf(Color(0xFF1E1B18), Color(0xFF161412), workbenchBg))
                    )
            ) {
                Column(modifier = Modifier.fillMaxSize()) {
                    // Proposal B Ultra-Minimal Gallery Top Bar (`‹ 相机` | `装帧室` | import icon + paper-ivory `保存`)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(44.dp)
                            .padding(horizontal = 16.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = tr("‹ 相机"),
                            color = warmIvory.copy(alpha = 0.88f),
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier
                                .clickable {
                                    audio.playFilterClick()
                                    closeNoteEditorIfOpen()
                                    onBackToCamera()
                                }
                                .padding(vertical = 8.dp)
                        )
                        Text(
                            text = tr("装帧室"),
                            color = warmIvory,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Medium,
                            letterSpacing = 1.2.sp
                        )
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Icon(
                                imageVector = Icons.Outlined.AddPhotoAlternate,
                                contentDescription = tr("导入"),
                                tint = warmIvory.copy(alpha = 0.78f),
                                modifier = Modifier
                                    .size(22.dp)
                                    .clickable {
                                        audio.playFilterClick()
                                        onPickFromGallery()
                                    }
                            )
                            Row(
                                modifier = Modifier
                                    .height(30.dp)
                                    .shadow(4.dp, RoundedCornerShape(50))
                                    .clip(RoundedCornerShape(50))
                                    .background(warmIvory)
                                    .clickable(enabled = !isExposing && !isPreparingShare && !isBusyLoadingNegative) {
                                        onExposePrint(displaySource)
                                    }
                                    .padding(horizontal = 14.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                if (isExposing) {
                                    CircularProgressIndicator(
                                        modifier = Modifier.size(12.dp),
                                        strokeWidth = 1.5.dp,
                                        color = Color(0xFF1A1816)
                                    )
                                } else if (isPrintLocked) {
                                    Icon(
                                        imageVector = Icons.Outlined.Lock,
                                        contentDescription = null,
                                        tint = Color(0xFF1A1816),
                                        modifier = Modifier.size(11.dp)
                                    )
                                }
                                Text(
                                    text = if (isExposing) tr("生成中") else tr("保存"),
                                    color = Color(0xFF1A1816),
                                    fontSize = 12.5.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    maxLines = 1
                                )
                            }
                        }
                    }

                    previewStage(Modifier.fillMaxWidth().weight(1f), false)

                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(
                                Brush.verticalGradient(listOf(Color(0xE6171412), workbenchBg))
                            ),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        if (lockedEmulsionSummary != null && onSwitchToFreeEmulsion != null) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 16.dp)
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(Color.White.copy(alpha = 0.04f))
                                    .padding(horizontal = 10.dp, vertical = 5.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                Icon(
                                    imageVector = Icons.Outlined.Lock,
                                    contentDescription = null,
                                    tint = Color(0xFFD6C094),
                                    modifier = Modifier.size(11.dp)
                                )
                                Text(
                                    text = com.plata.darkroom.model.trf("当前底片含 Ag+ 效果（%@）", lockedEmulsionSummary),
                                    color = Color(0xFFCCCCCC),
                                    fontSize = 10.5.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                                Text(
                                    text = tr("切回免费卷"),
                                    color = warmIvory,
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(50))
                                        .background(Color.White.copy(alpha = 0.10f))
                                        .clickable {
                                            audio.playFilmLoad()
                                            onSwitchToFreeEmulsion()
                                        }
                                        .padding(horizontal = 8.dp, vertical = 3.dp)
                                )
                            }
                        }

                        if (dockedDrawer == null) {
                            // Badge-free calm horizontal specimen strip with ivory underline & smooth right fade
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)
                                    .drawWithContent {
                                        drawContent()
                                        drawRect(
                                            brush = Brush.horizontalGradient(
                                                0.0f to Color.Black,
                                                0.90f to Color.Black,
                                                1.0f to Color.Transparent
                                            ),
                                            blendMode = BlendMode.DstIn
                                        )
                                    }
                                    .horizontalScroll(rememberScrollState())
                                    .padding(horizontal = 16.dp, vertical = 4.dp),
                                horizontalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                PrintMatStyle.entries.forEach { style ->
                                    val isSel = (activeMat == style)
                                    val unlocked = isMatStyleUnlocked(style)
                                    Column(
                                        horizontalAlignment = Alignment.CenterHorizontally,
                                        verticalArrangement = Arrangement.spacedBy(5.dp),
                                        modifier = Modifier.clickable {
                                            audio.playSwitchSnap()
                                            onSelectMatStyle(style)
                                            closeNoteEditorIfOpen()
                                        }
                                    ) {
                                        Box(modifier = Modifier.alpha(if (unlocked || isSel) 1f else 0.80f)) {
                                            MiniatureFrameSpecimen(
                                                style = style,
                                                isSelected = isSel,
                                                thumb = miniThumbImage,
                                                bwFilter = bwFilter,
                                                warmIvory = warmIvory,
                                                isPortraitPhoto = resolvedRatio < 0.96f
                                            )
                                        }
                                        Column(
                                            horizontalAlignment = Alignment.CenterHorizontally,
                                            verticalArrangement = Arrangement.spacedBy(2.5.dp)
                                        ) {
                                            Row(
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy(3.dp)
                                            ) {
                                                if (!unlocked) {
                                                    Icon(
                                                        imageVector = Icons.Outlined.Lock,
                                                        contentDescription = null,
                                                        tint = Color(0xFFD6C094).copy(alpha = 0.85f),
                                                        modifier = Modifier.size(8.dp)
                                                    )
                                                }
                                                Text(
                                                    text = tr(style.shortZh),
                                                    color = if (isSel) warmIvory else engravedMuted,
                                                    fontSize = 9.8.sp,
                                                    fontWeight = if (isSel) FontWeight.SemiBold else FontWeight.Normal,
                                                    maxLines = 1
                                                )
                                            }
                                            Box(
                                                modifier = Modifier
                                                    .width(22.dp)
                                                    .height(1.4.dp)
                                                    .background(if (isSel) warmIvory else Color.Transparent)
                                            )
                                        }
                                    }
                                }
                                Spacer(modifier = Modifier.width(6.dp))
                            }
                        } else {
                            // Reuse existing Crop / Plaque+Spec workbench inside a quiet scrollable drawer
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .heightIn(max = 220.dp)
                                    .verticalScroll(rememberScrollState())
                                    .padding(top = 4.dp)
                            ) {
                                workbenchCenterBody(16.dp, false)
                            }
                        }

                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(0.6.dp)
                                .background(warmHairline.copy(alpha = 0.10f))
                        )

                        // Borderless 5-icon tool dock (`暗房 / 裁切 / 展签 / 规格 / 分享`)
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 8.dp)
                                .padding(bottom = 6.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            PrintRoomMinimalDockButton(
                                icon = Icons.Outlined.Tune,
                                label = tr("暗房"),
                                modifier = Modifier.weight(1f)
                            ) {
                                audio.playSwitchSnap()
                                closeNoteEditorIfOpen()
                                dockedDrawer = null
                                onBackToDarkroom()
                            }
                            PrintRoomMinimalDockButton(
                                icon = Icons.Outlined.CropRotate,
                                label = tr("裁切"),
                                isActive = dockedDrawer == PrintRoomDockedDrawer.CROP,
                                modifier = Modifier.weight(1f)
                            ) {
                                audio.playFilterClick()
                                val next = if (dockedDrawer == PrintRoomDockedDrawer.CROP) null else PrintRoomDockedDrawer.CROP
                                dockedDrawer = next
                                activeTab = if (next == PrintRoomDockedDrawer.CROP) PrintStudioTab.CROP else PrintStudioTab.MOUNT
                                isSpecAccordionOpen = false
                                closeNoteEditorIfOpen()
                            }
                            PrintRoomMinimalDockButton(
                                icon = Icons.Outlined.LocalOffer,
                                label = tr("展签"),
                                isActive = dockedDrawer == PrintRoomDockedDrawer.PLAQUE,
                                modifier = Modifier.weight(1f)
                            ) {
                                audio.playFilterClick()
                                val next = if (dockedDrawer == PrintRoomDockedDrawer.PLAQUE) null else PrintRoomDockedDrawer.PLAQUE
                                dockedDrawer = next
                                activeTab = PrintStudioTab.MOUNT
                                isSpecAccordionOpen = (next != null)
                                if (next == null) closeNoteEditorIfOpen()
                            }
                            PrintRoomMinimalDockButton(
                                icon = Icons.Outlined.AspectRatio,
                                label = tr("规格"),
                                isActive = dockedDrawer == PrintRoomDockedDrawer.SPEC,
                                modifier = Modifier.weight(1f)
                            ) {
                                audio.playFilterClick()
                                val next = if (dockedDrawer == PrintRoomDockedDrawer.SPEC) null else PrintRoomDockedDrawer.SPEC
                                dockedDrawer = next
                                activeTab = PrintStudioTab.MOUNT
                                isSpecAccordionOpen = (next != null)
                                closeNoteEditorIfOpen()
                            }
                            PrintRoomMinimalDockButton(
                                icon = Icons.Outlined.Share,
                                label = if (isPreparingShare) tr("生成中") else tr("分享"),
                                isLoading = isPreparingShare,
                                enabled = !isPreparingShare && !isExposing && !isBusyLoadingNegative,
                                modifier = Modifier.weight(1f)
                            ) {
                                onShareCurrentPrint(displaySource)
                            }
                        }
                    }
                }
                AndroidStudioTopLightOverlay(isGallerySpotlight = true)
            }
        }
    }
}

@Composable
private fun SprocketCol(
    leading: Boolean,
    stockCode: String,
    stripHeight: androidx.compose.ui.unit.Dp,
    bandWidth: androidx.compose.ui.unit.Dp = 22.dp
) {
    val s = (bandWidth.value / 22f).coerceIn(0.42f, 1.4f)
    // Dynamic safe-inset integer-count centered 35mm sprocket holes: ZERO half-cut holes at any aspect ratio
    Canvas(
        modifier = Modifier
            .width(bandWidth)
            .height(stripHeight)
    ) {
        val holeW = (9.5f * s).dp.toPx()
        val holeH = (7f * s).dp.toPx()
        val gap = (6.5f * s).dp.toPx()
        val pitch = holeH + gap
        val safeInset = (5f * s).dp.toPx()
        val usableH = (size.height - safeInset * 2f).coerceAtLeast(holeH)
        val count = maxOf(3, kotlin.math.floor(((usableH - holeH) / pitch).toDouble()).toInt() + 1)
        val spanH = (count - 1) * pitch + holeH
        val startY = (size.height - spanH) * 0.5f
        val cx = if (leading) size.width * 0.42f else size.width * 0.58f
        val x = cx - holeW * 0.5f
        val r = (2f * s).dp.toPx()
        for (i in 0 until count) {
            val y = startY + i * pitch
            drawRoundRect(
                color = Color(0xFF242427),
                topLeft = Offset(x, y),
                size = androidx.compose.ui.geometry.Size(holeW, holeH),
                cornerRadius = androidx.compose.ui.geometry.CornerRadius(r, r)
            )
            drawRoundRect(
                color = Color.White.copy(alpha = 0.18f),
                topLeft = Offset(x, y),
                size = androidx.compose.ui.geometry.Size(holeW, holeH),
                cornerRadius = androidx.compose.ui.geometry.CornerRadius(r, r),
                style = androidx.compose.ui.graphics.drawscope.Stroke(width = (0.6f * s).coerceAtLeast(0.4f).dp.toPx())
            )
        }
        val label = if (leading) "Ag47 $stockCode · 14A ▸" else "13A      14      14A"
        val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            color = android.graphics.Color.argb(224, 214, 152, 62)
            typeface = android.graphics.Typeface.create(android.graphics.Typeface.MONOSPACE, android.graphics.Typeface.BOLD)
            letterSpacing = 0.08f
            textAlign = android.graphics.Paint.Align.CENTER
            textSize = (4.8f * s).coerceAtLeast(3.2f).sp.toPx()
        }
        val measured = paint.measureText(label)
        if (measured > usableH && measured > 0f) {
            paint.textSize *= (usableH / measured)
        }
        val native = drawContext.canvas.nativeCanvas
        native.save()
        if (leading) {
            native.translate(size.width - paint.textSize * 0.35f, size.height * 0.5f)
            native.rotate(-90f)
        } else {
            native.translate(paint.textSize * 1.05f, size.height * 0.5f)
            native.rotate(90f)
        }
        native.drawText(label, 0f, 0f, paint)
        native.restore()
    }
}

@Composable
private fun SprocketRow(
    isTop: Boolean,
    stockCode: String,
    stripWidth: androidx.compose.ui.unit.Dp,
    bandHeight: androidx.compose.ui.unit.Dp = 22.dp
) {
    val s = (bandHeight.value / 22f).coerceIn(0.42f, 1.4f)
    Column(
        modifier = Modifier.height(bandHeight),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        if (!isTop) {
            Text(
                text = "13A      14      14A",
                color = Color(0xE0D6983E),
                fontSize = (5.2f * s).coerceAtLeast(3.5f).sp,
                fontFamily = FontFamily.Monospace,
                letterSpacing = (0.7f * s).sp,
                maxLines = 1
            )
        }
        // Dynamic safe-inset integer-count centered 35mm sprocket holes: ZERO half-cut holes at any width
        Canvas(
            modifier = Modifier
                .width(stripWidth)
                .weight(1f)
        ) {
            val holeW = (8f * s).dp.toPx()
            val holeH = (9.5f * s).dp.toPx().coerceAtMost(size.height * 0.82f)
            val gap = (7f * s).dp.toPx()
            val pitch = holeW + gap
            val safeInset = (5f * s).dp.toPx()
            val usableW = (size.width - safeInset * 2f).coerceAtLeast(holeW)
            val count = maxOf(4, kotlin.math.floor(((usableW - holeW) / pitch).toDouble()).toInt() + 1)
            val spanW = (count - 1) * pitch + holeW
            val startX = (size.width - spanW) * 0.5f
            val y = (size.height - holeH) * 0.5f
            val r = (2f * s).dp.toPx()
            for (i in 0 until count) {
                val x = startX + i * pitch
                drawRoundRect(
                    color = Color(0xFF242427),
                    topLeft = Offset(x, y),
                    size = androidx.compose.ui.geometry.Size(holeW, holeH),
                    cornerRadius = androidx.compose.ui.geometry.CornerRadius(r, r)
                )
                drawRoundRect(
                    color = Color.White.copy(alpha = 0.18f),
                    topLeft = Offset(x, y),
                    size = androidx.compose.ui.geometry.Size(holeW, holeH),
                    cornerRadius = androidx.compose.ui.geometry.CornerRadius(r, r),
                    style = androidx.compose.ui.graphics.drawscope.Stroke(width = (0.6f * s).coerceAtLeast(0.4f).dp.toPx())
                )
            }
        }
        if (isTop) {
            Text(
                text = "Ag47 $stockCode · 14A ▸",
                color = Color(0xE0D6983E),
                fontSize = (5.2f * s).coerceAtLeast(3.5f).sp,
                fontFamily = FontFamily.Monospace,
                letterSpacing = (0.7f * s).sp,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun MiniatureFrameSpecimen(
    style: PrintMatStyle,
    isSelected: Boolean,
    thumb: androidx.compose.ui.graphics.ImageBitmap?,
    bwFilter: ColorFilter,
    warmIvory: Color,
    isPortraitPhoto: Boolean = true
) {
    @Composable
    fun MiniPhoto(modifier: Modifier) {
        if (thumb != null) {
            Image(
                bitmap = thumb,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                colorFilter = bwFilter,
                modifier = modifier
            )
        } else {
            Box(modifier = modifier.background(Color(0xFF3A3A3E)))
        }
    }

    Box(
        modifier = Modifier
            .size(width = 60.dp, height = 68.dp)
            .then(
                if (isSelected) Modifier.border(1.2.dp, warmIvory.copy(alpha = 0.90f), RoundedCornerShape(4.dp)).padding(2.5.dp)
                else Modifier.padding(2.5.dp)
            ),
        contentAlignment = Alignment.Center
    ) {
        when (style) {
            PrintMatStyle.FULL_BLEED -> {
                MiniPhoto(Modifier.fillMaxSize().shadow(4.dp))
            }
            PrintMatStyle.MUSEUM_MAT -> {
                Column(
                    modifier = Modifier.fillMaxSize().shadow(4.dp).background(Color(0xFFF3F1ED)).padding(6.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    MiniPhoto(Modifier.fillMaxWidth().weight(1f).border(0.4.dp, Color.Black.copy(alpha = 0.25f)))
                    Spacer(modifier = Modifier.height(3.dp))
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Box(modifier = Modifier.size(width = 14.dp, height = 1.5.dp).background(Color.Black.copy(alpha = 0.35f)))
                        Box(modifier = Modifier.size(2.2.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                    }
                }
            }
            PrintMatStyle.FILED_CARRIER -> {
                Box(modifier = Modifier.fillMaxSize().shadow(4.dp).background(Color(0xFFF2F0EC)).padding(6.dp)) {
                    Box(modifier = Modifier.fillMaxWidth().height(42.dp).background(Color(0xFF0E0E10)).padding(2.dp)) {
                        MiniPhoto(Modifier.fillMaxSize())
                    }
                }
            }
            PrintMatStyle.FILM_STRIP -> {
                Row(
                    modifier = Modifier
                        .fillMaxSize()
                        .shadow(4.dp)
                        .background(Color(0xFF0B0B0D))
                        .border(0.4.dp, Color(0x73D6983E))
                        .padding(horizontal = 3.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        repeat(5) { Box(Modifier.size(width = 4.dp, height = 5.dp).clip(RoundedCornerShape(1.dp)).background(Color(0xFF47474C))) }
                    }
                    MiniPhoto(Modifier.weight(1f).fillMaxHeight())
                    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        repeat(5) { Box(Modifier.size(width = 4.dp, height = 5.dp).clip(RoundedCornerShape(1.dp)).background(Color(0xFF47474C))) }
                    }
                }
            }
            PrintMatStyle.OBSIDIAN_MAT -> {
                Column(
                    modifier = Modifier
                        .fillMaxSize()
                        .shadow(4.dp)
                        .background(Color(0xFF131315))
                        .border(0.5.dp, Color.White.copy(alpha = 0.16f))
                        .padding(7.dp),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    MiniPhoto(Modifier.fillMaxWidth().weight(1f).border(0.5.dp, Color.White.copy(alpha = 0.35f)))
                    Spacer(modifier = Modifier.height(3.dp))
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                        Box(modifier = Modifier.size(width = 12.dp, height = 1.4.dp).background(Color.White.copy(alpha = 0.42f)))
                        Box(modifier = Modifier.size(2.2.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                    }
                }
            }
            PrintMatStyle.DOUBLE_RULE -> {
                Box(
                    modifier = Modifier.fillMaxSize().shadow(4.dp).background(Color(0xFFF5F1EA)).padding(7.dp),
                    contentAlignment = Alignment.TopCenter
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(42.dp)
                            .border(0.6.dp, Color.Black.copy(alpha = 0.35f))
                            .padding(2.5.dp)
                            .border(0.5.dp, Color.Black.copy(alpha = 0.42f))
                    ) {
                        MiniPhoto(Modifier.fillMaxSize())
                    }
                }
            }
            PrintMatStyle.INSTANT_PLATE -> {
                if (isPortraitPhoto) {
                    Row(
                        modifier = Modifier.fillMaxSize().shadow(4.dp).background(Color(0xFFF4F3EF)).padding(4.dp)
                    ) {
                        MiniPhoto(Modifier.fillMaxHeight().width(28.dp))
                        Spacer(modifier = Modifier.weight(1f))
                    }
                } else {
                    Column(
                        modifier = Modifier.fillMaxSize().shadow(4.dp).background(Color(0xFFF4F3EF)).padding(4.dp)
                    ) {
                        MiniPhoto(Modifier.fillMaxWidth().height(32.dp))
                        Spacer(modifier = Modifier.weight(1f))
                    }
                }
            }
        }
    }
}

@Composable
private fun CropKey(
    label: String,
    active: Boolean,
    dimmed: Boolean,
    well: Color,
    hairline: Color,
    ivory: Color,
    muted: Color,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Box(
        modifier = modifier
            .heightIn(min = 30.dp)
            .clip(RoundedCornerShape(6.dp))
            .background(if (active) Color(0xFF24201D) else well.copy(alpha = 0.78f))
            .border(0.7.dp, if (active) hairline.copy(alpha = 0.45f) else hairline.copy(alpha = 0.12f), RoundedCornerShape(6.dp))
            .clickable(enabled = !dimmed, onClick = onClick)
            .padding(horizontal = 6.dp, vertical = 3.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = label,
            color = if (dimmed) muted.copy(alpha = 0.38f) else if (active) ivory else ivory.copy(alpha = 0.86f),
            fontSize = 10.sp,
            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
            fontFamily = FontFamily.Monospace,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun SpecChip(
    label: String,
    isOn: Boolean,
    well: Color,
    hairline: Color,
    ivory: Color,
    muted: Color,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Row(
        modifier = modifier
            .heightIn(min = 30.dp)
            .clip(RoundedCornerShape(6.dp))
            .background(if (isOn) Color(0xFF24201D) else well.copy(alpha = 0.76f))
            .border(0.7.dp, if (isOn) hairline.copy(alpha = 0.45f) else hairline.copy(alpha = 0.11f), RoundedCornerShape(6.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 6.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center
    ) {
        Box(
            modifier = Modifier
                .size(4.5.dp)
                .clip(CircleShape)
                .background(if (isOn) PlataColors.MechanicalRed else muted.copy(alpha = 0.34f))
        )
        Spacer(modifier = Modifier.width(4.5.dp))
        Text(
            text = label,
            color = if (isOn) ivory else muted,
            fontSize = 10.sp,
            fontWeight = if (isOn) FontWeight.SemiBold else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
private fun StraightenVernierBar(
    degrees: Float,
    audio: PlataAudioHaptics,
    warmIvory: Color,
    onChange: (Float) -> Unit,
    onFinished: () -> Unit,
    modifier: Modifier = Modifier
) {
    val latestDeg by rememberUpdatedState(degrees)
    val latestOnChange by rememberUpdatedState(onChange)
    val latestOnFinished by rememberUpdatedState(onFinished)
    val viewConfig = androidx.compose.ui.platform.LocalViewConfiguration.current
    var lastTick by remember { mutableIntStateOf(degrees.roundToInt()) }
    var barWidthPx by remember { mutableFloatStateOf(240f) }

    Box(
        modifier = modifier
            .height(24.dp)
            .clip(RoundedCornerShape(5.dp))
            .background(Color(0xFF0F0E0D))
            .border(0.6.dp, warmIvory.copy(alpha = 0.12f), RoundedCornerShape(5.dp))
            .onSizeChanged { barWidthPx = it.width.toFloat().coerceAtLeast(100f) }
            .pointerInput(Unit) {
                var lastTapUpMs = 0L
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    down.consume()
                    val pointerId = down.id
                    val slop = viewConfig.touchSlop
                    var prevX = down.position.x
                    var totalAbsDx = 0f
                    var moved = false
                    var rawDeg = latestDeg.coerceIn(-15f, 15f)
                    var lastEmitted = latestDeg
                    lastTick = lastEmitted.roundToInt()
                    var upMs = down.uptimeMillis

                    try {
                        while (true) {
                            val event = awaitPointerEvent()
                            val change = event.changes.firstOrNull { it.id == pointerId }
                                ?: event.changes.firstOrNull()
                                ?: break
                            if (!change.pressed) {
                                upMs = change.uptimeMillis
                                change.consume()
                                break
                            }
                            val dx = change.position.x - prevX
                            prevX = change.position.x
                            totalAbsDx += abs(dx)
                            change.consume()
                            if (!moved && totalAbsDx > slop * 0.35f) moved = true
                            if (moved && dx != 0f) {
                                rawDeg = com.plata.darkroom.ui.components.VernierDragMath.accumulateRaw(
                                    raw = rawDeg,
                                    deltaPx = -dx,
                                    usableSpanPx = barWidthPx,
                                    valueRange = 26f,
                                    minVal = -15f,
                                    maxVal = 15f
                                )
                                val snapped = com.plata.darkroom.ui.components.VernierDragMath.quantizeWithZeroSnap(
                                    raw = rawDeg,
                                    minVal = -15f,
                                    maxVal = 15f,
                                    zeroSnapBand = 0.40f,
                                    stepsPerUnit = 10f
                                )
                                if (snapped != lastEmitted) {
                                    lastEmitted = snapped
                                    latestOnChange(snapped)
                                    val ti = snapped.roundToInt()
                                    if (ti != lastTick) {
                                        lastTick = ti
                                        audio.playFilterClick()
                                    }
                                }
                            }
                        }
                    } finally {
                        if (moved) latestOnFinished()
                    }

                    if (!moved && totalAbsDx <= slop) {
                        val isDoubleTap = (upMs - lastTapUpMs) in 1L..viewConfig.doubleTapTimeoutMillis
                        if (isDoubleTap) {
                            lastTapUpMs = 0L
                            lastTick = 0
                            audio.playSwitchSnap()
                            latestOnChange(0f)
                            latestOnFinished()
                        } else {
                            lastTapUpMs = upMs
                        }
                    }
                }
            }
    ) {
        Canvas(modifier = Modifier.fillMaxSize()) {
            val center = size.width * 0.5f
            val pxPerDeg = size.width / 26f
            for (deg in -15..15) {
                val x = center + (deg - degrees) * pxPerDeg
                if (x < 4f || x > size.width - 4f) continue
                val isZero = (deg == 0)
                val isMajor = (deg % 5 == 0)
                val tickH = (if (isZero) 13.dp else if (isMajor) 9.dp else 5.dp).toPx()
                val alpha = (1f - abs(x - center) / (size.width * 0.54f)).coerceIn(0.18f, 1f)
                val col = if (isZero) PlataColors.MechanicalRed.copy(alpha = alpha) else warmIvory.copy(alpha = alpha * (if (isMajor) 0.65f else 0.34f))
                drawLine(col, Offset(x, (size.height - tickH) * 0.5f), Offset(x, (size.height + tickH) * 0.5f), (if (isZero) 1.4.dp else 0.85.dp).toPx())
            }
            drawLine(
                color = if (abs(degrees) < 0.05f) warmIvory.copy(alpha = 0.85f) else PlataColors.MechanicalRed,
                start = Offset(center, 1.dp.toPx()),
                end = Offset(center, size.height - 1.dp.toPx()),
                strokeWidth = 1.5.dp.toPx()
            )
        }
    }
}
