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
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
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
import com.plata.darkroom.gl.PrintExportResult
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintCropAspect
import com.plata.darkroom.model.PrintCropTransform
import com.plata.darkroom.model.PrintExportPreset
import com.plata.darkroom.model.PrintMatStyle
import com.plata.darkroom.model.tr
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

/**
 * Screen C — v2.8.0 Architectural Gallery Framing & Mounting Studio (Proposal C · 画廊自然光装裱室).
 * Unmistakably distinct from both the Camera Body and Darkroom Enlarger:
 * warm gallery plaster wall + smoked-walnut / espresso-linen framing workbench,
 * 7 museum-grade mounting styles, interactive crop/rotation/straighten + social media aspect guides,
 * collapsed low-frequency spec drawer, pure zero-recipe Film + 7-step Swatch plaque, and permanent 1-tap Share.
 */
@Composable
fun PrintRoomScreen(
    currentNegative: Bitmap?,
    params: DarkroomParams,
    exportPreset: PrintExportPreset,
    cropTransform: PrintCropTransform,
    dualCardExportEnabled: Boolean,
    showFilmInfo: Boolean,
    showTonalSwatches: Boolean,
    showBrandStamp: Boolean,
    artistNote: String,
    isExposing: Boolean,
    isPreparingShare: Boolean,
    exportResult: PrintExportResult?,
    statusBanner: String?,
    audio: PlataAudioHaptics,
    onSelectMatStyle: (PrintMatStyle) -> Unit,
    onCropTransformChange: (PrintCropTransform) -> Unit,
    onToggleFilmAndSwatches: () -> Unit,
    onToggleBrandStamp: () -> Unit,
    onArtistNoteChange: (String) -> Unit,
    onSelectExportPreset: (PrintExportPreset) -> Unit,
    onToggleDualCardExport: () -> Unit,
    onExposePrint: () -> Unit,
    onShareCurrentPrint: () -> Unit,
    onBackToDarkroom: () -> Unit,
    onBackToCamera: () -> Unit
) {
    BackHandler { onBackToCamera() }

    var activeTab by remember { mutableStateOf(PrintStudioTab.MOUNT) }
    var isSpecAccordionOpen by remember { mutableStateOf(false) }
    var showNoteEditor by remember { mutableStateOf(false) }
    var isAdjustingCrop by remember { mutableStateOf(false) }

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

    // Pre-oriented bitmap when rotated by 90° steps or horizontally flipped
    val displayNegative = remember(currentNegative, cropTransform.normalizedQuarterTurns, cropTransform.isFlippedHorizontal) {
        if (currentNegative == null) {
            null
        } else if (cropTransform.normalizedQuarterTurns == 0 && !cropTransform.isFlippedHorizontal) {
            currentNegative
        } else {
            PlataOffscreenExporter.applyQuarterRotationAndFlip(
                currentNegative,
                cropTransform.normalizedQuarterTurns,
                cropTransform.isFlippedHorizontal
            )
        }
    }
    DisposableEffect(displayNegative, currentNegative) {
        onDispose {
            if (displayNegative != null && displayNegative !== currentNegative && !displayNegative.isRecycled) {
                displayNegative.recycle()
            }
        }
    }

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

    val hasAnyPlaque = activeMat.supportsExhibitionPlaque &&
        (showFilmInfo || showTonalSwatches || showBrandStamp || artistNote.trim().isNotEmpty())
    val dateStamp = remember { SimpleDateFormat("yyyy.MM.dd", Locale.US).format(Date()) }
    val swatches = remember(params.paperTone) { ExhibitionPlaqueSpec.swatchColors(params.paperTone) }

    val cropSummaryReadout = run {
        val ratioLabel = if (cropTransform.aspect == PrintCropAspect.ORIGINAL) {
            params.aspectRatio.label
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
            else -> tr("展签关")
        }
        val dualPart = if (dualCardExportEnabled) " · ${tr("配方卡")}" else ""
        "$plaquePart · ${tr(exportPreset.labelZh)}$dualPart"
    }

    fun ensureMattedForPlaque() {
        audio.playFilterClick()
        if (!activeMat.supportsExhibitionPlaque) {
            onSelectMatStyle(PrintMatStyle.MUSEUM_MAT)
        }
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

            Spacer(modifier = Modifier.width(42.dp))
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
        val effZoom = cropTransform.cropZoom.coerceIn(1f, 3f)
        val rotScale = cropTransform.straightenAutoScale(resolvedRatio)
        val srcAspect = displayNegative?.let { it.width.toFloat() / it.height.coerceAtLeast(1).toFloat() } ?: resolvedRatio
        val canDragPhoto = (activeTab == PrintStudioTab.CROP || cropTransform.canPan(srcAspect, resolvedRatio))
        val (glPanX, glPanY) = cropTransform.previewShaderPan(srcAspect, resolvedRatio)
        val cleanRenderParams = params.copy(
            chemistryMode = com.plata.darkroom.model.DarkroomChemistryMode.STANDARD,
            showOriginal = false,
            showHighlightZebra = false,
            showZoneMap = false,
            showDodgeBurnMask = false,
            dodgeBurnPrimitives = emptyList(),
            zoom = effZoom,
            panX = glPanX,
            panY = glPanY
        )
        var boxW by remember { mutableFloatStateOf(200f) }
        var boxH by remember { mutableFloatStateOf(200f) }

        BoxWithConstraints(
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
                                    val candidate = cur.copy(
                                        cropZoom = nextZoom,
                                        cropPanX = cur.cropPanX + pan.x / boxW,
                                        cropPanY = cur.cropPanY + pan.y / boxH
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
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer {
                        scaleX = rotScale
                        scaleY = rotScale
                        rotationZ = cropTransform.straightenDegrees
                    }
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

    val previewStage: @Composable (Modifier) -> Unit = { stageMod ->
        Box(
            modifier = stageMod.background(
                Brush.verticalGradient(listOf(Color(0xFF282522), Color(0xFF1C1A18), Color(0xFF131211)))
            )
        ) {
            // Overhead museum spotlight conical warm wall-wash beam illuminating the wall-hung print
            Canvas(modifier = Modifier.fillMaxSize()) {
                val topCx = size.width * 0.5f
                val lampY = 22.dp.toPx()
                val cone = androidx.compose.ui.graphics.Path().apply {
                    moveTo(topCx - 16.dp.toPx(), lampY)
                    lineTo(topCx + 16.dp.toPx(), lampY)
                    lineTo(size.width * 0.94f, size.height * 0.92f)
                    lineTo(size.width * 0.06f, size.height * 0.92f)
                    close()
                }
                drawPath(
                    path = cone,
                    brush = Brush.verticalGradient(
                        0.00f to Color(0x3DFFF0D2),
                        0.38f to Color(0x1CF5E6CC),
                        0.74f to Color(0x08EBDEC8),
                        1.00f to Color.Transparent,
                        startY = lampY,
                        endY = size.height * 0.92f
                    )
                )
            }

            // Sculpted Overhead Museum Gallery Track Pendant Spotlight Lamp
            Column(
                modifier = Modifier.align(Alignment.TopCenter),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Box(
                    modifier = Modifier
                        .size(width = 5.5.dp, height = 9.dp)
                        .background(Brush.horizontalGradient(listOf(Color(0xFF28282C), Color(0xFF56565C), Color(0xFF1E1E22))))
                )
                Box(contentAlignment = Alignment.BottomCenter) {
                    Box(
                        modifier = Modifier
                            .size(width = 40.dp, height = 12.dp)
                            .clip(RoundedCornerShape(4.dp))
                            .background(Brush.horizontalGradient(listOf(Color(0xFF242428), Color(0xFF525258), Color(0xFF1E1E22))))
                            .border(0.7.dp, Color(0x6BD4B684), RoundedCornerShape(4.dp))
                    )
                    Box(
                        modifier = Modifier
                            .size(width = 28.dp, height = 3.2.dp)
                            .clip(RoundedCornerShape(50))
                            .background(Color(0xFFFFF4DA))
                    )
                }
            }

            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(start = 36.dp, end = 36.dp, top = 42.dp, bottom = 22.dp),
                contentAlignment = Alignment.Center
            ) {
            when (activeMat) {
                PrintMatStyle.FULL_BLEED -> {
                    val fitW = if (maxHeight > 0.dp && (maxWidth / maxHeight) > resolvedRatio) {
                        (maxHeight * resolvedRatio).coerceAtMost(maxWidth)
                    } else maxWidth
                    val fitH = if (maxHeight > 0.dp && (maxWidth / maxHeight) > resolvedRatio) {
                        maxHeight
                    } else (maxWidth / resolvedRatio).coerceAtMost(maxHeight)
                    Box(
                        modifier = Modifier
                            .size(width = fitW, height = fitH)
                            .shadow(20.dp, RoundedCornerShape(1.dp))
                            .background(Color.Black)
                    ) {
                        CroppedPhotoViewport(Modifier.fillMaxSize())
                    }
                }

                PrintMatStyle.FILM_STRIP -> {
                    val horizontalSprockets = resolvedRatio > 1.22f
                    val bandW = 22.dp
                    val availW = (maxWidth - if (horizontalSprockets) 12.dp else bandW * 2).coerceAtLeast(80.dp)
                    val availH = (maxHeight - if (horizontalSprockets) bandW * 2 else 12.dp).coerceAtLeast(80.dp)
                    val photoW = if ((availW / availH) > resolvedRatio) (availH * resolvedRatio).coerceAtMost(availW) else availW
                    val photoH = if ((availW / availH) > resolvedRatio) availH else (availW / resolvedRatio).coerceAtMost(availH)

                    if (horizontalSprockets) {
                        Column(
                            modifier = Modifier
                                .width(photoW + 12.dp)
                                .shadow(22.dp, RoundedCornerShape(1.dp))
                                .background(Color(0xFF0B0B0D))
                                .border(0.6.dp, Color.White.copy(alpha = 0.12f))
                                .padding(horizontal = 6.dp),
                            horizontalAlignment = Alignment.CenterHorizontally
                        ) {
                            SprocketRow(isTop = true, stockCode = params.baseRecipeName, stripWidth = photoW)
                            CroppedPhotoViewport(
                                Modifier
                                    .size(width = photoW, height = photoH)
                                    .border(0.6.dp, Color.White.copy(alpha = 0.10f))
                            )
                            SprocketRow(isTop = false, stockCode = params.baseRecipeName, stripWidth = photoW)
                        }
                    } else {
                        Row(
                            modifier = Modifier
                                .height(photoH + 12.dp)
                                .shadow(22.dp, RoundedCornerShape(1.dp))
                                .background(Color(0xFF0B0B0D))
                                .border(0.6.dp, Color.White.copy(alpha = 0.12f))
                                .padding(vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            SprocketCol(leading = true, stripHeight = photoH)
                            CroppedPhotoViewport(
                                Modifier
                                    .size(width = photoW, height = photoH)
                                    .border(0.6.dp, Color.White.copy(alpha = 0.10f))
                            )
                            SprocketCol(leading = false, stripHeight = photoH)
                        }
                    }
                }

                else -> {
                    val isInstant = (activeMat == PrintMatStyle.INSTANT_PLATE)
                    val isDouble = (activeMat == PrintMatStyle.DOUBLE_RULE)
                    val isObsidian = (activeMat == PrintMatStyle.OBSIDIAN_MAT)
                    val isFiled = (activeMat == PrintMatStyle.FILED_CARRIER)
                    val sidePad = if (isInstant) 7.5.dp else if (isDouble) 23.dp else 17.dp
                    val topPad = sidePad
                    val botPad = if (isInstant) (if (hasAnyPlaque) 30.dp else 56.dp) else (if (hasAnyPlaque) 14.dp else 26.dp)
                    val plaqueReserve = if (hasAnyPlaque) 60.dp else 0.dp
                    val availPhotoW = (maxWidth - sidePad * 2).coerceAtLeast(80.dp)
                    val availPhotoH = (maxHeight - topPad - botPad - plaqueReserve).coerceAtLeast(80.dp)
                    val photoW = if ((availPhotoW / availPhotoH) > resolvedRatio) (availPhotoH * resolvedRatio).coerceAtMost(availPhotoW) else availPhotoW
                    val photoH = if ((availPhotoW / availPhotoH) > resolvedRatio) availPhotoH else (availPhotoW / resolvedRatio).coerceAtMost(availPhotoH)

                    Column(
                        modifier = Modifier
                            .width(photoW + sidePad * 2)
                            .shadow(26.dp, RoundedCornerShape(1.dp))
                            .background(mountPaperColor)
                            .border(0.7.dp, if (isObsidian) Color.White.copy(alpha = 0.16f) else Color.White.copy(alpha = 0.42f))
                            .padding(start = sidePad, end = sidePad, top = topPad, bottom = botPad),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        Box(
                            modifier = Modifier
                                .size(width = photoW, height = photoH)
                                .background(
                                    if (isFiled) dmaxCarrierColor
                                    else if (isInstant) Color.Black.copy(alpha = 0.24f)
                                    else Color.Transparent
                                )
                                .padding(if (isFiled) 7.dp else if (isInstant) 1.5.dp else 0.dp)
                                .then(
                                    when (activeMat) {
                                        PrintMatStyle.MUSEUM_MAT -> Modifier.border(0.8.dp, Color.Black.copy(alpha = 0.32f))
                                        PrintMatStyle.OBSIDIAN_MAT -> Modifier
                                            .border(0.6.dp, Color.White.copy(alpha = 0.22f))
                                            .padding(3.5.dp)
                                            .border(0.7.dp, Color.White.copy(alpha = 0.36f))
                                        PrintMatStyle.DOUBLE_RULE -> Modifier
                                            .border(1.dp, Color.Black.copy(alpha = 0.44f))
                                            .padding(4.5.dp)
                                            .border(0.7.dp, Color.Black.copy(alpha = 0.46f))
                                        PrintMatStyle.INSTANT_PLATE -> Modifier.border(1.dp, Color.Black.copy(alpha = 0.30f))
                                        else -> Modifier
                                    }
                                )
                        ) {
                            CroppedPhotoViewport(Modifier.fillMaxSize())
                        }

                        if (hasAnyPlaque) {
                            val inkPrimary = if (isObsidian) Color(0xFFE8E4DD) else Color(0xFF1C1C1F)
                            val inkSecondary = if (isObsidian) Color(0xFF9E9A93) else Color(0xFF626268)
                            Spacer(modifier = Modifier.height(if (isInstant) 14.dp else if (isDouble) 12.dp else 9.dp))
                            if (!isInstant) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height(0.6.dp)
                                        .background(inkPrimary.copy(alpha = 0.14f))
                                )
                                Spacer(modifier = Modifier.height(5.5.dp))
                            }
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.Bottom
                            ) {
                                Column(
                                    modifier = Modifier.weight(1f).padding(end = 8.dp),
                                    verticalArrangement = Arrangement.spacedBy(3.dp)
                                ) {
                                    if (showFilmInfo) {
                                        val filterPart = if (params.colorFilter == OpticalColorFilter.OFF) "" else " · ${params.colorFilter.code}"
                                        Text(
                                            text = "${params.baseRecipeName}$filterPart · ${params.paperTone.code}",
                                            color = inkPrimary,
                                            fontSize = 8.2.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            fontFamily = FontFamily.Monospace,
                                            letterSpacing = 0.7.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }
                                    if (showFilmInfo || showTonalSwatches) {
                                        Row(
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                                        ) {
                                            if (showFilmInfo) {
                                                Text(
                                                    text = dateStamp,
                                                    color = inkSecondary,
                                                    fontSize = 6.8.sp,
                                                    fontFamily = FontFamily.Monospace,
                                                    maxLines = 1
                                                )
                                            }
                                            if (showTonalSwatches) {
                                                Row(horizontalArrangement = Arrangement.spacedBy(1.2.dp)) {
                                                    swatches.forEach { argb ->
                                                        Box(
                                                            modifier = Modifier
                                                                .size(width = 8.5.dp, height = 6.dp)
                                                                .background(Color(argb))
                                                                .border(0.4.dp, inkPrimary.copy(alpha = 0.18f))
                                                        )
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    val trimmedNote = artistNote.trim()
                                    if (trimmedNote.isNotEmpty()) {
                                        Text(
                                            text = "“$trimmedNote”",
                                            color = inkPrimary,
                                            fontSize = 9.2.sp,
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
                                        modifier = Modifier.offset(y = (-3.5).dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(4.5.dp)
                                    ) {
                                        Box(
                                            modifier = Modifier
                                                .size(6.dp)
                                                .clip(CircleShape)
                                                .background(PlataColors.MechanicalRed)
                                        )
                                        Text(
                                            text = "Ag47",
                                            color = inkPrimary,
                                            fontSize = 15.5.sp,
                                            fontWeight = FontWeight.Bold,
                                            fontFamily = FontFamily.SansSerif,
                                            letterSpacing = (-0.45).sp,
                                            maxLines = 1
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            val bannerText = statusBanner ?: exportResult?.let {
                "${tr("已冲印保存至相册")} · ${it.width}×${it.height}"
            }
            if (!bannerText.isNullOrBlank()) {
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
                        text = "✓ $bannerText",
                        color = warmIvory,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
            }
        }
    }

    val workbenchConsole: @Composable (Boolean) -> Unit = { compact ->
        val hPad = if (compact) 12.dp else 16.dp
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(Brush.verticalGradient(listOf(Color(0xFF1B1815), workbenchBg))),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (!compact) {
                Box(modifier = Modifier.fillMaxWidth().height(0.8.dp).background(warmHairline.copy(alpha = 0.15f)))
            }

            // Skeuomorphic Recessed Toggle Channel: [ ● 装帧版式 | 裁切旋转 ] + Brushed-Metal [ 暗房精修 ] Hero Key
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = hPad)
                    .padding(top = 2.dp),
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
                        .height(36.dp)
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
                            onBackToDarkroom()
                        }
                        .padding(horizontal = 13.dp),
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

            // High-Frequency Primary Workspace
            if (activeTab == PrintStudioTab.MOUNT) {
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
                                if (!style.supportsExhibitionPlaque) showNoteEditor = false
                            }
                        ) {
                            MiniatureFrameSpecimen(
                                style = style,
                                isSelected = isSel,
                                thumb = miniThumbImage,
                                bwFilter = bwFilter,
                                warmIvory = warmIvory
                            )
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
            } else {
                // Tab 2: Crop, 90° Rotation, Fine Straighten Vernier Ruler & Social Media Aspect Ratios
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = hPad),
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        CropKey(label = "↺ -90°", active = false, dimmed = false, well = workbenchWell, hairline = warmHairline, ivory = warmIvory, muted = engravedMuted, modifier = Modifier.weight(1f)) {
                            audio.playSwitchSnap()
                            onCropTransformChange(cropTransform.rotatedCounterClockwise())
                        }
                        CropKey(label = "↻ +90°", active = false, dimmed = false, well = workbenchWell, hairline = warmHairline, ivory = warmIvory, muted = engravedMuted, modifier = Modifier.weight(1f)) {
                            audio.playSwitchSnap()
                            onCropTransformChange(cropTransform.rotatedClockwise())
                        }
                        CropKey(label = "⇄ ${tr("镜像")}", active = cropTransform.isFlippedHorizontal, dimmed = false, well = workbenchWell, hairline = warmHairline, ivory = warmIvory, muted = engravedMuted, modifier = Modifier.weight(1f)) {
                            audio.playFilterClick()
                            onCropTransformChange(cropTransform.copy(isFlippedHorizontal = !cropTransform.isFlippedHorizontal))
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
                            modifier = Modifier.width(28.dp)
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
                            modifier = Modifier.width(40.dp)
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
            Column(modifier = Modifier.padding(horizontal = hPad), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(36.dp)
                        .sculptedKeyBackground(cornerRadius = 8.dp, isDepressed = isSpecAccordionOpen)
                        .clip(RoundedCornerShape(8.dp))
                        .clickable {
                            audio.playFilterClick()
                            isSpecAccordionOpen = !isSpecAccordionOpen
                            if (!isSpecAccordionOpen) showNoteEditor = false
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
                                    onValueChange = { if (it.length <= 42) onArtistNoteChange(it) },
                                    singleLine = true,
                                    textStyle = TextStyle(color = warmIvory, fontSize = 12.sp),
                                    cursorBrush = SolidColor(warmIvory),
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                            Text(
                                text = tr("完成"),
                                color = warmIvory,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                modifier = Modifier.clickable {
                                    audio.playFilterClick()
                                    showNoteEditor = false
                                }
                            )
                        }
                    }

                    // Paired Plaque Switches: [ 胶卷与色卡 ] [ Ag47 落款 ] [ 作者留言 ]
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        val filmSwatchOn = (showFilmInfo || showTonalSwatches) && activeMat.supportsExhibitionPlaque
                        SpecChip(tr("胶卷与色卡"), filmSwatchOn, workbenchWell, warmHairline, warmIvory, engravedMuted, Modifier.weight(1f)) {
                            ensureMattedForPlaque()
                            onToggleFilmAndSwatches()
                        }
                        SpecChip(tr("Ag47 落款"), showBrandStamp && activeMat.supportsExhibitionPlaque, workbenchWell, warmHairline, warmIvory, engravedMuted, Modifier.weight(1f)) {
                            ensureMattedForPlaque()
                            onToggleBrandStamp()
                        }
                        val hasNote = artistNote.trim().isNotEmpty()
                        SpecChip(tr("作者留言"), (showNoteEditor || hasNote) && activeMat.supportsExhibitionPlaque, workbenchWell, warmHairline, warmIvory, engravedMuted, Modifier.weight(1f)) {
                            ensureMattedForPlaque()
                            showNoteEditor = !showNoteEditor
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
                            Text(tr("附带暗房配方卡"), color = warmIvory.copy(alpha = 0.88f), fontSize = 11.sp, fontWeight = FontWeight.Medium)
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

            // Bottom Permanent Skeuomorphic Machined Action Bar: Left [Sculpted Gunmetal 分享] + Right [Recessed Crimson-Enamel 冲印保存 · EXPOSE]
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = hPad)
                    .padding(bottom = 12.dp),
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
                            .clickable(enabled = !isPreparingShare && !isExposing) {
                                audio.playFilterClick()
                                onShareCurrentPrint()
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
                            .clickable(enabled = !isExposing) { onExposePrint() },
                        contentAlignment = Alignment.Center
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            if (isExposing) {
                                CircularProgressIndicator(modifier = Modifier.size(15.dp), strokeWidth = 1.8.dp, color = Color.White)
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
                                text = if (isExposing) tr("正在冲印...") else "${tr("冲印保存")} · EXPOSE",
                                color = Color.White,
                                fontSize = 13.5.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace,
                                letterSpacing = 0.85.sp
                            )
                        }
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
            Row(modifier = Modifier.fillMaxSize()) {
                Column(modifier = Modifier.weight(1f).fillMaxHeight()) {
                    topBar()
                    previewStage(Modifier.fillMaxWidth().weight(1f))
                }
                Box(
                    modifier = Modifier
                        .width(376.dp)
                        .fillMaxHeight()
                        .background(workbenchBg)
                        .border(0.8.dp, warmHairline.copy(alpha = 0.14f))
                        .verticalScroll(rememberScrollState())
                ) {
                    workbenchConsole(true)
                }
            }
        } else {
            Column(modifier = Modifier.fillMaxSize()) {
                topBar()
                previewStage(Modifier.fillMaxWidth().weight(1f))
                workbenchConsole(false)
            }
        }
    }
}

@Composable
private fun SprocketCol(leading: Boolean, stripHeight: androidx.compose.ui.unit.Dp) {
    // Dynamic safe-inset integer-count centered 35mm sprocket holes: ZERO half-cut holes at any aspect ratio
    Canvas(
        modifier = Modifier
            .width(22.dp)
            .height(stripHeight)
    ) {
        val holeW = 9.5.dp.toPx()
        val holeH = 7.dp.toPx()
        val gap = 6.5.dp.toPx()
        val pitch = holeH + gap
        val safeInset = 5.dp.toPx()
        val usableH = (size.height - safeInset * 2f).coerceAtLeast(holeH)
        val count = maxOf(3, kotlin.math.floor(((usableH - holeH) / pitch).toDouble()).toInt() + 1)
        val spanH = (count - 1) * pitch + holeH
        val startY = (size.height - spanH) * 0.5f
        val x = (size.width - holeW) * 0.5f
        val r = 2.dp.toPx()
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
                style = androidx.compose.ui.graphics.drawscope.Stroke(width = 0.6.dp.toPx())
            )
        }
    }
}

@Composable
private fun SprocketRow(isTop: Boolean, stockCode: String, stripWidth: androidx.compose.ui.unit.Dp) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        if (!isTop) {
            Text(
                text = "13A      14      14A",
                color = Color(0xE0D6983E),
                fontSize = 5.5.sp,
                fontFamily = FontFamily.Monospace,
                letterSpacing = 0.8.sp
            )
        }
        // Dynamic safe-inset integer-count centered 35mm sprocket holes: ZERO half-cut holes at any width
        Canvas(
            modifier = Modifier
                .width(stripWidth)
                .height(16.dp)
        ) {
            val holeW = 8.dp.toPx()
            val holeH = 9.5.dp.toPx()
            val gap = 7.dp.toPx()
            val pitch = holeW + gap
            val safeInset = 5.dp.toPx()
            val usableW = (size.width - safeInset * 2f).coerceAtLeast(holeW)
            val count = maxOf(4, kotlin.math.floor(((usableW - holeW) / pitch).toDouble()).toInt() + 1)
            val spanW = (count - 1) * pitch + holeW
            val startX = (size.width - spanW) * 0.5f
            val y = (size.height - holeH) * 0.5f
            val r = 2.dp.toPx()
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
                    style = androidx.compose.ui.graphics.drawscope.Stroke(width = 0.6.dp.toPx())
                )
            }
        }
        if (isTop) {
            Text(
                text = "Ag47 $stockCode · 14A ▸",
                color = Color(0xE0D6983E),
                fontSize = 5.5.sp,
                fontFamily = FontFamily.Monospace,
                letterSpacing = 0.8.sp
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
    warmIvory: Color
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
                Column(
                    modifier = Modifier.fillMaxSize().shadow(4.dp).background(Color(0xFFF4F3EF)).padding(5.dp)
                ) {
                    MiniPhoto(Modifier.fillMaxWidth().height(38.dp))
                    Spacer(modifier = Modifier.weight(1f))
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
            .height(30.dp)
            .clip(RoundedCornerShape(6.dp))
            .background(if (active) Color(0xFF24201D) else well.copy(alpha = 0.78f))
            .border(0.7.dp, if (active) hairline.copy(alpha = 0.45f) else hairline.copy(alpha = 0.12f), RoundedCornerShape(6.dp))
            .clickable(enabled = !dimmed, onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Text(
            text = label,
            color = if (dimmed) muted.copy(alpha = 0.38f) else if (active) ivory else ivory.copy(alpha = 0.86f),
            fontSize = 10.sp,
            fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium,
            fontFamily = FontFamily.Monospace,
            maxLines = 1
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
            .height(30.dp)
            .clip(RoundedCornerShape(6.dp))
            .background(if (isOn) Color(0xFF24201D) else well.copy(alpha = 0.76f))
            .border(0.7.dp, if (isOn) hairline.copy(alpha = 0.45f) else hairline.copy(alpha = 0.11f), RoundedCornerShape(6.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 6.dp),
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
                detectTapGestures(onDoubleTap = {
                    audio.playSwitchSnap()
                    latestOnChange(0f)
                    latestOnFinished()
                })
            }
            .pointerInput(Unit) {
                detectHorizontalDragGestures(
                    onDragEnd = { latestOnFinished() },
                    onDragCancel = { latestOnFinished() }
                ) { change, dragAmount ->
                    change.consume()
                    val pxPerDeg = barWidthPx / 26f
                    var raw = (latestDeg - dragAmount / pxPerDeg).coerceIn(-15f, 15f)
                    if (abs(raw) < 0.45f) raw = 0f
                    val snapped = (raw * 10f).roundToInt() / 10f
                    latestOnChange(snapped)
                    val ti = snapped.roundToInt()
                    if (ti != lastTick) {
                        lastTick = ti
                        audio.playFilterClick()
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
