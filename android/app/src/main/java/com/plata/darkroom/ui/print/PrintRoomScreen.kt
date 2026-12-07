package com.plata.darkroom.ui.print

import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.gl.ExhibitionPlaqueSpec
import com.plata.darkroom.gl.PrintExportResult
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintExportPreset
import com.plata.darkroom.model.PrintMatStyle
import com.plata.darkroom.model.tr
import com.plata.darkroom.ui.components.PlataGLViewport
import com.plata.darkroom.ui.components.PlataMaterialColors
import com.plata.darkroom.ui.components.anodizedDeckBackground
import com.plata.darkroom.ui.components.cncRecessedWell
import com.plata.darkroom.ui.components.sculptedKeyBackground
import com.plata.darkroom.ui.theme.PlataColors
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs

/**
 * Screen C — Contemporary Art Gallery Print & Exhibition Finishing Room (出片台).
 * Dedicated 3rd main screen for archival paper mounting, modular gallery exhibition plaque
 * (Film Specs / 7-Step Silver-Gelatin Swatch Bar / AG47 Colophon / Artist Exhibition Note),
 * output resolution, dual recipe card export, and final EXPOSE & Share.
 */
@Composable
fun PrintRoomScreen(
    currentNegative: Bitmap?,
    params: DarkroomParams,
    exportPreset: PrintExportPreset,
    dualCardExportEnabled: Boolean,
    showFilmInfo: Boolean,
    showTonalSwatches: Boolean,
    showBrandStamp: Boolean,
    artistNote: String,
    isExposing: Boolean,
    exportResult: PrintExportResult?,
    statusBanner: String?,
    audio: PlataAudioHaptics,
    onSelectMatStyle: (PrintMatStyle) -> Unit,
    onToggleFilmInfo: () -> Unit,
    onToggleTonalSwatches: () -> Unit,
    onToggleBrandStamp: () -> Unit,
    onArtistNoteChange: (String) -> Unit,
    onSelectExportPreset: (PrintExportPreset) -> Unit,
    onToggleDualCardExport: () -> Unit,
    onExposePrint: () -> Unit,
    onShareExportResult: (PrintExportResult) -> Unit,
    onBackToDarkroom: () -> Unit,
    onBackToCamera: () -> Unit
) {
    BackHandler { onBackToDarkroom() }

    var showNoteEditor by remember { mutableStateOf(false) }

    val activeMat = params.effectiveMatStyle
    val paperColor = when (params.paperTone) {
        PaperTone.SILVER -> Color(0xFFF2F2F4)
        PaperTone.SELENIUM -> Color(0xFFF2F0EF)
        PaperTone.WARM -> Color(0xFFF5F1EC)
    }
    val dmaxCarrierColor = when (params.paperTone) {
        PaperTone.SILVER -> Color(0xFF0C0C0D)
        PaperTone.SELENIUM -> Color(0xFF0D0B0F)
        PaperTone.WARM -> Color(0xFF100D0A)
    }
    val hasAnyPlaque = showFilmInfo || showTonalSwatches || showBrandStamp || artistNote.trim().isNotEmpty()
    val dateStamp = remember { SimpleDateFormat("yyyy.MM.dd", Locale.US).format(Date()) }
    val paramsReadout = remember(params.highlights, params.shadows, params.grade, params.grain, dateStamp) {
        val parts = buildList {
            if (abs(params.highlights) > 0.05f) add(String.format(Locale.US, "HI %+.1f", params.highlights))
            if (abs(params.shadows) > 0.05f) add(String.format(Locale.US, "SH %+.1f", params.shadows))
            if (abs(params.grade) > 0.05f) add(String.format(Locale.US, "GR %+.1f", params.grade))
            if (abs(params.grain) > 0.05f) add(String.format(Locale.US, "GN %+.1f", params.grain))
        }
        if (parts.isEmpty()) dateStamp else "${parts.joinToString(" ")}  ·  $dateStamp"
    }
    val swatches = remember(params.paperTone) { ExhibitionPlaqueSpec.swatchColors(params.paperTone) }

    fun ensureMattedForPlaque() {
        audio.playFilterClick()
        if (activeMat == PrintMatStyle.FULL_BLEED) {
            onSelectMatStyle(PrintMatStyle.MUSEUM_MAT)
        }
    }

    val topBar: @Composable () -> Unit = {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(44.dp)
                .padding(horizontal = 16.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Box(
                modifier = Modifier
                    .height(40.dp)
                    .clickable {
                        audio.playFilterClick()
                        onBackToDarkroom()
                    },
                contentAlignment = Alignment.CenterStart
            ) {
                Text(
                    text = tr("‹ 暗房"),
                    color = PlataColors.TextPrimary.copy(alpha = 0.9f),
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
                    text = "PRINT · ${tr("出片台")}",
                    color = PlataColors.TextPrimary,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = 1.2.sp
                )
            }

            Box(
                modifier = Modifier
                    .height(40.dp)
                    .clickable {
                        audio.playFilterClick()
                        onBackToCamera()
                    },
                contentAlignment = Alignment.CenterEnd
            ) {
                Text(
                    text = tr("相机"),
                    color = PlataColors.TextMuted,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium
                )
            }
        }
    }

    val previewStage: @Composable (Modifier) -> Unit = { stageMod ->
        BoxWithConstraints(
            modifier = stageMod
                .background(
                    Brush.radialGradient(
                        colors = listOf(Color(0xFF1A1C20), Color(0xFF0E0F12))
                    )
                )
                .padding(horizontal = 18.dp, vertical = 12.dp),
            contentAlignment = Alignment.Center
        ) {
            val cleanRenderParams = params.copy(
                showOriginal = false,
                showHighlightZebra = false,
                showZoneMap = false,
                showDodgeBurnMask = false,
                dodgeBurnPrimitives = emptyList()
            )
            val targetRatio = params.aspectRatio.ratio.coerceAtLeast(0.4f)

            if (activeMat == PrintMatStyle.FULL_BLEED) {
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
                        .shadow(16.dp, RoundedCornerShape(1.dp))
                        .background(Color.Black)
                ) {
                    PlataGLViewport(
                        bitmap = currentNegative,
                        params = cleanRenderParams,
                        useExternalCamera = false,
                        modifier = Modifier.fillMaxSize()
                    )
                }
            } else {
                // Archival Museum Cotton Paper Mat + Live Contemporary Art Exhibition Plaque (strictly bounded on foldables)
                val plaqueReserveH = if (hasAnyPlaque) 72.dp else 38.dp
                val availPhotoW = (maxWidth - 32.dp).coerceAtLeast(80.dp)
                val availPhotoH = (maxHeight - plaqueReserveH).coerceAtLeast(80.dp)
                val photoW = if ((availPhotoW / availPhotoH) > targetRatio) {
                    (availPhotoH * targetRatio).coerceAtMost(availPhotoW)
                } else {
                    availPhotoW
                }
                val photoH = if ((availPhotoW / availPhotoH) > targetRatio) {
                    availPhotoH
                } else {
                    (availPhotoW / targetRatio).coerceAtMost(availPhotoH)
                }

                Column(
                    modifier = Modifier
                        .width(photoW + 32.dp)
                        .shadow(20.dp, RoundedCornerShape(1.dp))
                        .background(paperColor)
                        .border(0.5.dp, Color.White.copy(alpha = 0.28f))
                        .padding(
                            start = 16.dp,
                            end = 16.dp,
                            top = 16.dp,
                            bottom = if (hasAnyPlaque) 14.dp else 22.dp
                        ),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Box(
                        modifier = Modifier
                            .size(width = photoW, height = photoH)
                            .background(if (activeMat == PrintMatStyle.FILED_CARRIER) dmaxCarrierColor else Color.Transparent)
                            .padding(if (activeMat == PrintMatStyle.FILED_CARRIER) 4.dp else 0.dp)
                            .then(
                                if (activeMat == PrintMatStyle.MUSEUM_MAT) {
                                    Modifier.border(0.7.dp, Color.Black.copy(alpha = 0.30f))
                                } else {
                                    Modifier
                                }
                            )
                    ) {
                        PlataGLViewport(
                            bitmap = currentNegative,
                            params = cleanRenderParams,
                            useExternalCamera = false,
                            modifier = Modifier.fillMaxSize()
                        )
                    }

                    if (hasAnyPlaque) {
                        val inkPrimary = Color(0xFF1C1C1F)
                        val inkSecondary = Color(0xFF626268)
                        Spacer(modifier = Modifier.height(9.dp))
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(0.6.dp)
                                .background(inkPrimary.copy(alpha = 0.14f))
                        )
                        Spacer(modifier = Modifier.height(6.dp))
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.Top
                        ) {
                            Column(
                                modifier = Modifier.weight(1f).padding(end = 8.dp),
                                verticalArrangement = Arrangement.spacedBy(2.dp)
                            ) {
                                if (showFilmInfo) {
                                    val filterPart = if (params.colorFilter == OpticalColorFilter.OFF) "" else " · ${params.colorFilter.code}"
                                    Text(
                                        text = "${params.baseRecipeName}$filterPart · ${params.paperTone.code}",
                                        color = inkPrimary,
                                        fontSize = 8.5.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        fontFamily = FontFamily.Monospace,
                                        letterSpacing = 0.7.sp,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                    Text(
                                        text = paramsReadout,
                                        color = inkSecondary,
                                        fontSize = 6.5.sp,
                                        fontFamily = FontFamily.Monospace,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                                val trimmedNote = artistNote.trim()
                                if (trimmedNote.isNotEmpty()) {
                                    Text(
                                        text = "“$trimmedNote”",
                                        color = inkPrimary,
                                        fontSize = 9.5.sp,
                                        fontFamily = FontFamily.Serif,
                                        fontStyle = FontStyle.Italic,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            }

                            Column(
                                horizontalAlignment = Alignment.End,
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                if (showTonalSwatches) {
                                    Row(horizontalArrangement = Arrangement.spacedBy(1.5.dp)) {
                                        swatches.forEach { argb ->
                                            Box(
                                                modifier = Modifier
                                                    .size(width = 9.5.dp, height = 6.5.dp)
                                                    .background(Color(argb))
                                                    .border(0.4.dp, inkPrimary.copy(alpha = 0.16f))
                                            )
                                        }
                                    }
                                }
                                if (showBrandStamp) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(3.5.dp)
                                    ) {
                                        Box(
                                            modifier = Modifier
                                                .size(4.dp)
                                                .clip(CircleShape)
                                                .background(PlataColors.MechanicalRed)
                                        )
                                        Text(
                                            text = "AG47 · SILVER GELATIN",
                                            color = inkPrimary,
                                            fontSize = 6.5.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            fontFamily = FontFamily.Monospace,
                                            letterSpacing = 0.8.sp,
                                            maxLines = 1
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Saved confirmation banner
            val bannerText = statusBanner ?: exportResult?.let {
                "${tr("已冲印保存至相册")} · ${it.width}×${it.height}"
            }
            if (!bannerText.isNullOrBlank()) {
                Row(
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .clip(RoundedCornerShape(16.dp))
                        .background(Color(0xE6141518))
                        .border(0.9.dp, PlataColors.WarmGoldHighlight.copy(alpha = 0.65f), RoundedCornerShape(16.dp))
                        .padding(horizontal = 14.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Text(
                        text = "✓ $bannerText",
                        color = PlataColors.WarmGoldHighlight,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }
    }

    val finishingConsole: @Composable (Boolean) -> Unit = { compact ->
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .anodizedDeckBackground(topHairline = !compact)
                .padding(horizontal = if (compact) 12.dp else 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (showNoteEditor) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(40.dp)
                        .cncRecessedWell(cornerRadius = 9.dp)
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Box(modifier = Modifier.weight(1f)) {
                        if (artistNote.isEmpty()) {
                            Text(
                                text = tr("输入作品标题或作者留言..."),
                                color = PlataColors.TextMuted,
                                fontSize = 12.sp
                            )
                        }
                        BasicTextField(
                            value = artistNote,
                            onValueChange = { if (it.length <= 42) onArtistNoteChange(it) },
                            singleLine = true,
                            textStyle = TextStyle(color = Color.White, fontSize = 12.5.sp),
                            cursorBrush = SolidColor(PlataColors.WarmGoldHighlight),
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                    Text(
                        text = tr("完成"),
                        color = PlataColors.WarmGoldHighlight,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.clickable {
                            audio.playFilterClick()
                            showNoteEditor = false
                        }
                    )
                }
            }

            // Row 1: Mounting Style (Single-Select Recessed CNC Segmented Track)
            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "MOUNTING · ${tr("装裱方式")}",
                        color = PlataColors.TextMuted,
                        fontSize = 9.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        letterSpacing = 1.sp
                    )
                    Text(
                        text = tr("单选"),
                        color = PlataColors.TextMuted.copy(alpha = 0.78f),
                        fontSize = 8.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .cncRecessedWell(cornerRadius = 11.dp)
                        .padding(4.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    listOf(
                        PrintMatStyle.FULL_BLEED to tr("满幅无边"),
                        PrintMatStyle.MUSEUM_MAT to tr("博物馆卡纸"),
                        PrintMatStyle.FILED_CARRIER to tr("手工锉边")
                    ).forEach { (style, label) ->
                        val sel = activeMat == style
                        Row(
                            modifier = Modifier
                                .weight(1f)
                                .height(34.dp)
                                .sculptedKeyBackground(
                                    cornerRadius = 7.dp,
                                    isDepressed = sel,
                                    accentBorderColor = if (sel) PlataColors.WarmGoldHighlight.copy(alpha = 0.85f) else null
                                )
                                .clip(RoundedCornerShape(7.dp))
                                .clickable {
                                    audio.playSwitchSnap()
                                    onSelectMatStyle(style)
                                    if (style == PrintMatStyle.FULL_BLEED) showNoteEditor = false
                                }
                                .padding(horizontal = 4.dp),
                            horizontalArrangement = Arrangement.spacedBy(5.dp, Alignment.CenterHorizontally),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(4.5.dp)
                                    .clip(CircleShape)
                                    .background(if (sel) PlataColors.MechanicalRed else PlataColors.BrushedSilverDark.copy(alpha = 0.30f))
                            )
                            Text(
                                text = label,
                                color = if (sel) PlataColors.WarmGoldHighlight else PlataColors.TextMuted,
                                fontSize = 11.sp,
                                fontWeight = if (sel) FontWeight.Bold else FontWeight.Medium,
                                maxLines = 1
                            )
                        }
                    }
                }
            }

            // Row 2: Contemporary Art Gallery Plaque Modular Toggles (Multi-Select Square Checkboxes)
            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "EXHIBITION PLAQUE · ${tr("画展展签")}",
                        color = PlataColors.TextMuted,
                        fontSize = 9.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        letterSpacing = 1.sp
                    )
                    Text(
                        text = tr("可多选"),
                        color = PlataColors.WarmGoldHighlight.copy(alpha = 0.78f),
                        fontSize = 8.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    PlaqueTogglePill(
                        label = tr("胶卷信息"),
                        isOn = showFilmInfo && activeMat != PrintMatStyle.FULL_BLEED,
                        modifier = Modifier.weight(1f)
                    ) {
                        ensureMattedForPlaque()
                        onToggleFilmInfo()
                    }
                    PlaqueTogglePill(
                        label = tr("灰阶色卡"),
                        isOn = showTonalSwatches && activeMat != PrintMatStyle.FULL_BLEED,
                        modifier = Modifier.weight(1f)
                    ) {
                        ensureMattedForPlaque()
                        onToggleTonalSwatches()
                    }
                    PlaqueTogglePill(
                        label = tr("AG47 落款"),
                        isOn = showBrandStamp && activeMat != PrintMatStyle.FULL_BLEED,
                        modifier = Modifier.weight(1f)
                    ) {
                        ensureMattedForPlaque()
                        onToggleBrandStamp()
                    }
                    PlaqueTogglePill(
                        label = tr("作者留言"),
                        isOn = (showNoteEditor || artistNote.trim().isNotEmpty()) && activeMat != PrintMatStyle.FULL_BLEED,
                        modifier = Modifier.weight(1f)
                    ) {
                        ensureMattedForPlaque()
                        showNoteEditor = !showNoteEditor
                    }
                }
            }

            // Row 3: Output Resolution (Single-Select Recessed CNC Segmented Track)
            Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = "OUTPUT · ${tr("输出分辨率")}",
                        color = PlataColors.TextMuted,
                        fontSize = 9.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        letterSpacing = 1.sp
                    )
                    Text(
                        text = tr("单选"),
                        color = PlataColors.TextMuted.copy(alpha = 0.78f),
                        fontSize = 8.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                }
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .cncRecessedWell(cornerRadius = 11.dp)
                        .padding(4.dp),
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    PrintExportPreset.entries.forEach { preset ->
                        val sel = exportPreset == preset
                        Row(
                            modifier = Modifier
                                .weight(1f)
                                .height(32.dp)
                                .sculptedKeyBackground(
                                    cornerRadius = 7.dp,
                                    isDepressed = sel,
                                    accentBorderColor = if (sel) PlataColors.WarmGoldHighlight.copy(alpha = 0.82f) else null
                                )
                                .clip(RoundedCornerShape(7.dp))
                                .clickable {
                                    audio.playSwitchSnap()
                                    onSelectExportPreset(preset)
                                }
                                .padding(horizontal = 4.dp),
                            horizontalArrangement = Arrangement.spacedBy(4.5.dp, Alignment.CenterHorizontally),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(4.5.dp)
                                    .clip(CircleShape)
                                    .background(if (sel) PlataColors.MechanicalRed else PlataColors.BrushedSilverDark.copy(alpha = 0.30f))
                            )
                            Text(
                                text = tr(preset.labelZh),
                                color = if (sel) PlataColors.WarmGoldHighlight else PlataColors.TextMuted,
                                fontSize = 10.sp,
                                fontWeight = if (sel) FontWeight.Bold else FontWeight.Medium,
                                fontFamily = FontFamily.Monospace,
                                maxLines = 1
                            )
                        }
                    }
                }
            }

            // Row 4: Independent Binary Switch — Dual Darkroom Recipe Card (Classical Mechanical Lever)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .cncRecessedWell(cornerRadius = 10.dp)
                    .padding(horizontal = 12.dp, vertical = 7.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f).padding(end = 8.dp)) {
                    Text(
                        text = tr("附带暗房配方卡"),
                        color = if (dualCardExportEnabled) Color.White else PlataColors.TextPrimary.copy(alpha = 0.88f),
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1
                    )
                    Text(
                        text = tr("同步存一张暗房配方分享卡"),
                        color = PlataColors.TextMuted,
                        fontSize = 9.5.sp,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                com.plata.darkroom.ui.components.MechanicalCameraLeverSwitch(
                    checked = dualCardExportEnabled,
                    onCheckedChange = {
                        audio.playSwitchSnap()
                        onToggleDualCardExport()
                    }
                )
            }

            // Row 4: Primary Crimson EXPOSE & SAVE + Share Print (when exported)
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                if (exportResult != null) {
                    Box(
                        modifier = Modifier
                            .height(50.dp)
                            .sculptedKeyBackground(cornerRadius = 12.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .clickable {
                                audio.playFilterClick()
                                onShareExportResult(exportResult)
                            }
                            .padding(horizontal = 16.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = tr("分享成片"),
                            color = PlataColors.BrushedSilver,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1
                        )
                    }
                }

                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(50.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(
                            Brush.verticalGradient(
                                listOf(PlataColors.MechanicalRed, Color(0xFFA31B22))
                            )
                        )
                        .border(0.9.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(12.dp))
                        .clickable(enabled = !isExposing) {
                            onExposePrint()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(9.dp)
                    ) {
                        if (isExposing) {
                            CircularProgressIndicator(
                                modifier = Modifier.size(16.dp),
                                color = Color.White,
                                strokeWidth = 2.dp
                            )
                        } else {
                            Box(
                                modifier = Modifier
                                    .size(7.dp)
                                    .clip(CircleShape)
                                    .background(Color.White)
                            )
                        }
                        Text(
                            text = if (isExposing) tr("正在冲印...") else "${tr("冲印保存")} · EXPOSE",
                            color = Color.White,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 0.8.sp,
                            maxLines = 1
                        )
                    }
                }
            }
        }
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0E0F12))
    ) {
        val isTwoColumn = maxWidth > maxHeight || (maxWidth >= 560.dp && maxHeight > 0.dp && (maxWidth / maxHeight) >= 0.72f)
        val consoleW = (maxWidth * 0.45f).coerceIn(268.dp, 372.dp)
        if (isTwoColumn) {
            Row(modifier = Modifier.fillMaxSize()) {
                Column(modifier = Modifier.weight(1f).fillMaxHeight()) {
                    topBar()
                    previewStage(Modifier.fillMaxWidth().weight(1f))
                }
                Box(
                    modifier = Modifier
                        .width(consoleW)
                        .fillMaxHeight()
                        .background(Brush.verticalGradient(listOf(Color(0xFF1F2025), PlataColors.ChassisBlack)))
                        .border(0.8.dp, Color.White.copy(alpha = 0.12f))
                        .verticalScroll(rememberScrollState()),
                    contentAlignment = Alignment.Center
                ) {
                    finishingConsole(true)
                }
            }
        } else {
            Column(modifier = Modifier.fillMaxSize()) {
                topBar()
                previewStage(Modifier.fillMaxWidth().weight(1f))
                finishingConsole(false)
            }
        }
    }
}

@Composable
private fun PlaqueTogglePill(
    label: String,
    isOn: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    Row(
        modifier = modifier
            .height(34.dp)
            .sculptedKeyBackground(
                cornerRadius = 8.dp,
                isDepressed = isOn,
                accentBorderColor = if (isOn) PlataColors.WarmGoldHighlight.copy(alpha = 0.55f) else Color.White.copy(alpha = 0.08f)
            )
            .clip(RoundedCornerShape(8.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 4.dp),
        horizontalArrangement = Arrangement.spacedBy(4.5.dp, Alignment.CenterHorizontally),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(
            modifier = Modifier
                .size(11.dp)
                .clip(RoundedCornerShape(2.5.dp))
                .background(if (isOn) PlataColors.WarmGoldHighlight else Color.Black.copy(alpha = 0.45f))
                .border(
                    width = 0.9.dp,
                    color = if (isOn) PlataColors.WarmGoldHighlight else PlataColors.BrushedSilverDark.copy(alpha = 0.75f),
                    shape = RoundedCornerShape(2.5.dp)
                ),
            contentAlignment = Alignment.Center
        ) {
            if (isOn) {
                Text(
                    text = "✓",
                    color = Color(0xFF101114),
                    fontSize = 8.sp,
                    fontWeight = FontWeight.Black,
                    lineHeight = 8.sp
                )
            }
        }
        Text(
            text = label,
            color = if (isOn) Color.White else PlataMaterialColors.DimEngraving,
            fontSize = 10.sp,
            fontWeight = if (isOn) FontWeight.SemiBold else FontWeight.Normal,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
    }
}
