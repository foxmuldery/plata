package com.plata.darkroom.ui.darkroom

import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.gl.PlataOffscreenExporter
import com.plata.darkroom.gl.PrintExportResult
import com.plata.darkroom.model.DarkroomMemorySlot
import com.plata.darkroom.model.DarkroomParameter
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.DodgeBurnAction
import com.plata.darkroom.model.DodgeBurnPrimitive
import com.plata.darkroom.model.DodgeBurnTool
import com.plata.darkroom.model.EaselAspectRatio
import kotlin.math.hypot
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintExportPreset
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.components.CrimsonPilotDot
import com.plata.darkroom.ui.components.EnlargerHeadAssembly
import com.plata.darkroom.ui.components.ExposeShutterButton
import com.plata.darkroom.ui.components.KnurledVernierSlider
import com.plata.darkroom.ui.components.LoupeScopeVectorIcon
import com.plata.darkroom.ui.components.OpticalGlassLensBead
import com.plata.darkroom.ui.components.PaperToningSwitch
import com.plata.darkroom.ui.components.PlataMaterialColors
import com.plata.darkroom.ui.components.SteelEaselFrame
import com.plata.darkroom.ui.components.TonalZoneStrip
import com.plata.darkroom.ui.components.anodizedDeckBackground
import com.plata.darkroom.ui.components.cncRecessedWell
import com.plata.darkroom.ui.components.machinedPressFeedback
import com.plata.darkroom.ui.components.sculptedKeyBackground
import com.plata.darkroom.ui.theme.PlataColors
import java.util.Locale
import kotlin.math.abs

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun DarkroomScreen(
    currentNegative: Bitmap?,
    params: DarkroomParams,
    selectedParameter: DarkroomParameter,
    exportPreset: PrintExportPreset,
    dualCardExportEnabled: Boolean,
    memorySlots: Map<Int, DarkroomMemorySlot>,
    activeMemorySlot: Int?,
    isExposing: Boolean,
    exportResult: PrintExportResult?,
    statusBanner: String?,
    audio: PlataAudioHaptics,
    onBackToCamera: () -> Unit,
    onSelectParameter: (DarkroomParameter) -> Unit,
    onParameterValueChange: (Float) -> Unit,
    onSelectPaperTone: (PaperTone) -> Unit,
    onSelectAspectRatio: (EaselAspectRatio) -> Unit,
    onTogglePaperBorder: () -> Unit,
    onToggleZoneMap: () -> Unit,
    onCycleChemistryMode: () -> Unit,
    onCycleExportPreset: () -> Unit,
    onToggleDualCardExport: () -> Unit,
    onOpenRecipeShareSheet: () -> Unit,
    onOpenFilmCatalog: () -> Unit,
    onCycleColorFilter: () -> Unit,
    onQuickFixOpticalBlock: () -> Unit,
    onMemorySlotTap: (Int) -> Unit,
    onMemorySlotOverwrite: (Int) -> Unit,
    onMemorySlotClear: (Int) -> Unit = {},
    onZoomPanChange: (Float, Float, Float) -> Unit,
    onResetZoomPan: () -> Unit,
    onPickFromGallery: () -> Unit,
    onOriginalHoldChange: (Boolean) -> Unit,
    onDodgeBurnChange: (List<DodgeBurnPrimitive>, Boolean) -> Unit,
    onSaveCustomRecipe: (String) -> Unit,
    onExposePrint: () -> Unit,
    onDismissExportResult: () -> Unit,
    onShareExportResult: (PrintExportResult) -> Unit
) {
    BackHandler { onBackToCamera() }

    var showSaveRecipeDialog by remember { mutableStateOf(false) }
    var recipeNameInput by remember { mutableStateOf("") }
    var inspectingMemorySlot by remember { mutableStateOf<Int?>(null) }

    // v1.4.5 Physical Linear Local Dodge & Burn Workbench state
    var isDodgeBurnActive by remember { mutableStateOf(false) }
    var dbAction by remember { mutableStateOf(DodgeBurnAction.BURN) }
    var dbTool by remember { mutableStateOf(DodgeBurnTool.WAND) }
    var dbEdgeLock by remember { mutableStateOf(true) }
    var dbSixthStops by remember { mutableIntStateOf(4) }
    var dbWandSizeIdx by remember { mutableIntStateOf(1) }
    var pinDBMask by remember { mutableStateOf(false) }
    var isPaintingDB by remember { mutableStateOf(false) }
    var nextStrokeGroupId by remember { mutableIntStateOf(1) }
    var nextPrimId by remember { mutableLongStateOf(1L) }
    var activeStrokeGroupId by remember { mutableIntStateOf(0) }
    var activeStrokeSeedLuma by remember { mutableStateOf(0f) }
    var activeDragPrimId by remember { mutableStateOf<Long?>(null) }
    var lastWandU by remember { mutableStateOf(-1f) }
    var lastWandV by remember { mutableStateOf(-1f) }

    val dbWandRadius = when (dbWandSizeIdx) {
        0 -> 0.08f
        2 -> 0.24f
        else -> 0.14f
    }
    val dbWandSizeLabel = when (dbWandSizeIdx) {
        0 -> tr("小笔")
        2 -> tr("大笔")
        else -> tr("中笔")
    }
    val dbEffectiveDeltaEV = dbAction.evSign * (dbSixthStops / 6f)
    val dbStrokeGroups = params.dodgeBurnPrimitives.map { it.strokeGroupId }.toSet().size
    val dodgeBlue = Color(0xFF47A8F5)
    val burnRed = PlataColors.MechanicalRedGlow
    val amberGold = Color(0xFFFFD60A)

    fun pushPrimitive(list: List<DodgeBurnPrimitive>, p: DodgeBurnPrimitive): List<DodgeBurnPrimitive> {
        val mut = list.toMutableList()
        if (mut.size >= 32) mut.removeAt(0)
        mut.add(p)
        return mut
    }

    // APCA zero-hue #111111 neutral darkroom surround prevents simultaneous-contrast perception drift
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF111111))
    ) {
        val isLandscape = maxWidth > maxHeight
        val landscapeConsoleW = (maxWidth * 0.485f).coerceIn(356.dp, 400.dp)

        val easelAndStrip: @Composable (Modifier) -> Unit = { stageMod ->
            Column(modifier = stageMod) {
                // Central Cross-Lapped 4-Blade Brushed-Steel Easel (pinch-zoom, pan, double-tap reset, long-press RAW, single-finger D&B)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f),
                    contentAlignment = Alignment.Center
                ) {
            SteelEaselFrame(
                bitmap = currentNegative,
                params = params,
                onOriginalHoldChange = onOriginalHoldChange,
                onZoomPanChange = onZoomPanChange,
                onResetZoomPan = {
                    audio.playFilterClick()
                    onResetZoomPan()
                },
                onQuickFixOpticalBlock = {
                    audio.playFilterClick()
                    onQuickFixOpticalBlock()
                },
                isDodgeBurnMode = isDodgeBurnActive,
                dbHudBadge = "${tr(dbAction.labelZh)} ${if (dbAction == DodgeBurnAction.BURN) "-" else "+"}$dbSixthStops/6 · ${tr(dbTool.labelZh)}",
                dbHudDotColor = if (dbAction == DodgeBurnAction.BURN) burnRed else dodgeBlue,
                onDbDragStart = { u, v ->
                    isPaintingDB = true
                    activeStrokeGroupId = nextStrokeGroupId++
                    activeStrokeSeedLuma = PlataOffscreenExporter.sampleSeedLogLuma(currentNegative, u, v)
                    audio.playDetentTick()
                    val pid = nextPrimId++
                    val prim = when (dbTool) {
                        DodgeBurnTool.WAND -> {
                            lastWandU = u
                            lastWandV = v
                            activeDragPrimId = null
                            DodgeBurnPrimitive(pid, activeStrokeGroupId, u, v, u, v, dbWandRadius, dbEffectiveDeltaEV, activeStrokeSeedLuma, DodgeBurnTool.WAND, dbEdgeLock)
                        }
                        DodgeBurnTool.LINEAR_GRAD -> {
                            activeDragPrimId = pid
                            DodgeBurnPrimitive(pid, activeStrokeGroupId, u, v, u, (v + 0.04f).coerceAtMost(1f), 0.14f, dbEffectiveDeltaEV, activeStrokeSeedLuma, DodgeBurnTool.LINEAR_GRAD, dbEdgeLock)
                        }
                        DodgeBurnTool.RADIAL_CARD -> {
                            activeDragPrimId = pid
                            DodgeBurnPrimitive(pid, activeStrokeGroupId, u, v, u, v, 0.12f, dbEffectiveDeltaEV, activeStrokeSeedLuma, DodgeBurnTool.RADIAL_CARD, dbEdgeLock)
                        }
                    }
                    onDodgeBurnChange(pushPrimitive(params.dodgeBurnPrimitives, prim), true)
                },
                onDbDragMove = { u, v ->
                    if (!isPaintingDB) return@SteelEaselFrame
                    when (dbTool) {
                        DodgeBurnTool.WAND -> {
                            val dist = hypot((u - lastWandU).toDouble(), (v - lastWandV).toDouble()).toFloat()
                            val minStep = (dbWandRadius * 0.45f).coerceAtLeast(0.035f)
                            if (dist >= minStep) {
                                val seg = DodgeBurnPrimitive(
                                    nextPrimId++, activeStrokeGroupId, lastWandU, lastWandV, u, v,
                                    dbWandRadius, dbEffectiveDeltaEV, activeStrokeSeedLuma, DodgeBurnTool.WAND, dbEdgeLock
                                )
                                lastWandU = u
                                lastWandV = v
                                onDodgeBurnChange(pushPrimitive(params.dodgeBurnPrimitives, seg), true)
                            }
                        }
                        DodgeBurnTool.LINEAR_GRAD -> {
                            val id = activeDragPrimId ?: return@SteelEaselFrame
                            val updated = params.dodgeBurnPrimitives.map { p ->
                                if (p.id == id) p.copy(p1x = u, p1y = v) else p
                            }
                            onDodgeBurnChange(updated, true)
                        }
                        DodgeBurnTool.RADIAL_CARD -> {
                            val id = activeDragPrimId ?: return@SteelEaselFrame
                            val updated = params.dodgeBurnPrimitives.map { p ->
                                if (p.id == id) {
                                    val r = hypot((u - p.p0x).toDouble(), (v - p.p0y).toDouble()).toFloat().coerceIn(0.05f, 0.78f)
                                    p.copy(p1x = u, p1y = v, radius = r)
                                } else p
                            }
                            onDodgeBurnChange(updated, true)
                        }
                    }
                },
                onDbDragEnd = {
                    if (isPaintingDB) {
                        isPaintingDB = false
                        activeDragPrimId = null
                        audio.playFilterClick()
                        onDodgeBurnChange(params.dodgeBurnPrimitives, pinDBMask && params.dodgeBurnPrimitives.isNotEmpty())
                    }
                }
            )

            if (!statusBanner.isNullOrEmpty()) {
                Box(
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .padding(top = 6.dp)
                        .clip(RoundedCornerShape(16.dp))
                        .background(Color(0xDD141518))
                        .border(0.9.dp, PlataColors.MechanicalRed.copy(alpha = 0.8f), RoundedCornerShape(16.dp))
                        .padding(horizontal = 14.dp, vertical = 6.dp)
                ) {
                    Text(
                        text = statusBanner,
                        color = Color.White,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }

            // 3. Quiet Easel Format, 1:1 Optical Grain Loupe & Border Strip
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 2.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                EaselAspectRatio.entries.forEach { ratio ->
                    val isOn = params.aspectRatio == ratio
                    Box(
                        modifier = Modifier
                            .height(36.dp)
                            .clickable {
                                audio.playSwitchSnap()
                                onSelectAspectRatio(ratio)
                            }
                            .padding(horizontal = 4.5.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = ratio.label,
                            color = if (isOn) Color.White else PlataColors.TextMuted,
                            fontSize = 10.5.sp,
                            fontWeight = if (isOn) FontWeight.Bold else FontWeight.Normal,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                    }
                }
                Spacer(modifier = Modifier.weight(1f))
                val hasDb = params.dodgeBurnPrimitives.isNotEmpty()
                val dbLit = isDodgeBurnActive || hasDb
                Row(
                    modifier = Modifier
                        .height(36.dp)
                        .clickable {
                            audio.playSwitchSnap()
                            isDodgeBurnActive = !isDodgeBurnActive
                            if (!isDodgeBurnActive) {
                                isPaintingDB = false
                                pinDBMask = false
                                onDodgeBurnChange(params.dodgeBurnPrimitives, false)
                            }
                        }
                        .padding(horizontal = 4.5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(3.dp)
                ) {
                    if (dbLit) {
                        Box(
                            modifier = Modifier
                                .size(4.5.dp)
                                .clip(CircleShape)
                                .background(if (isDodgeBurnActive) PlataColors.MechanicalRedGlow else amberGold)
                        )
                    }
                    Text(
                        text = tr("加减"),
                        color = when {
                            isDodgeBurnActive -> PlataColors.MechanicalRedGlow
                            hasDb -> amberGold
                            else -> PlataColors.TextMuted
                        },
                        fontSize = 10.sp,
                        fontWeight = if (dbLit) FontWeight.Bold else FontWeight.Medium,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1,
                        softWrap = false
                    )
                }
                val loupeActive = params.zoom > 1.05f
                Row(
                    modifier = Modifier
                        .height(36.dp)
                        .clickable {
                            audio.playFilterClick()
                            if (loupeActive) {
                                onResetZoomPan()
                            } else {
                                onZoomPanChange(2.2f, 0f, 0f)
                            }
                        }
                        .padding(horizontal = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(3.dp)
                ) {
                    val loupeTint = if (loupeActive) PlataMaterialColors.CrimsonAccent else PlataMaterialColors.DimEngraving
                    LoupeScopeVectorIcon(tint = loupeTint, size = 10.5.dp)
                    Text(
                        text = "1:1",
                        color = loupeTint,
                        fontSize = 10.5.sp,
                        fontWeight = if (loupeActive) FontWeight.Bold else FontWeight.Medium,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1,
                        softWrap = false
                    )
                }
                Box(
                    modifier = Modifier
                        .height(36.dp)
                        .clickable {
                            audio.playFilterClick()
                            onToggleZoneMap()
                        }
                        .padding(horizontal = 4.5.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = "Z",
                        color = if (params.showZoneMap) Color(0xFFFFD60A) else PlataColors.TextMuted,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1,
                        softWrap = false
                    )
                }
                Box(
                    modifier = Modifier
                        .height(36.dp)
                        .clickable {
                            audio.playSwitchSnap()
                            onToggleDualCardExport()
                        }
                        .padding(horizontal = 4.5.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = if (dualCardExportEnabled) tr("双图●") else tr("双图"),
                        color = if (dualCardExportEnabled) PlataColors.WarmGoldHighlight else PlataColors.TextMuted,
                        fontSize = 10.sp,
                        fontWeight = if (dualCardExportEnabled) FontWeight.Bold else FontWeight.Medium,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1,
                        softWrap = false
                    )
                }
                Box(
                    modifier = Modifier
                        .height(36.dp)
                        .clickable {
                            audio.playSwitchSnap()
                            onTogglePaperBorder()
                        }
                        .padding(horizontal = 4.5.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = tr(params.effectiveMatStyle.shortZh),
                        color = if (params.effectiveMatStyle != com.plata.darkroom.model.PrintMatStyle.FULL_BLEED) PlataColors.MechanicalRedGlow else PlataColors.TextMuted,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1,
                        softWrap = false
                    )
                }
                Box(
                    modifier = Modifier
                        .height(36.dp)
                        .clickable {
                            audio.playFilterClick()
                            onCycleExportPreset()
                        }
                        .padding(horizontal = 5.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = if (exportPreset == PrintExportPreset.SOCIAL_1440) "1440" else tr(exportPreset.labelZh),
                        color = if (exportPreset == PrintExportPreset.ARCHIVE_FULL) PlataColors.TextMuted else Color(0xFFFFD60A),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1,
                        softWrap = false
                    )
                }
            }
        }
        }

        val controlBench: @Composable (Boolean) -> Unit = { compact ->
        // 4. 1:1 iOS Sculpted Clock-Free Anodized Aluminum Darkroom Bench
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .anodizedDeckBackground(topHairline = !compact)
                .padding(horizontal = if (compact) 11.dp else 14.dp, vertical = 10.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            // Row 0: Film Stock Cartridge Slot + Optical Filter Bead Cycler + Chemistry Mode + 3 Custom Memory Presets (M1/M2/M3)
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(if (compact) 5.dp else 6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                val stockInteraction = remember { MutableInteractionSource() }
                Row(
                    modifier = Modifier
                        .height(36.dp)
                        .machinedPressFeedback(stockInteraction, pressedScale = 0.96f, pressTravelDp = 0.8.dp)
                        .sculptedKeyBackground(cornerRadius = 8.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .clickable(interactionSource = stockInteraction, indication = null) {
                            audio.playFilterClick()
                            onOpenFilmCatalog()
                        }
                        .padding(horizontal = 9.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    Text(
                        text = params.baseRecipeName,
                        color = Color.White,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                    Text(text = "⇅", color = PlataMaterialColors.DimEngraving, fontSize = 9.5.sp)
                }

                // Optical Contrast Filter Glass Bead Cycler
                val filterInteraction = remember { MutableInteractionSource() }
                Row(
                    modifier = Modifier
                        .height(36.dp)
                        .machinedPressFeedback(filterInteraction, pressedScale = 0.96f, pressTravelDp = 0.8.dp)
                        .sculptedKeyBackground(cornerRadius = 8.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .clickable(interactionSource = filterInteraction, indication = null) {
                            audio.playFilterClick()
                            onCycleColorFilter()
                        }
                        .padding(horizontal = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    OpticalGlassLensBead(filter = params.colorFilter, diameter = 13.dp)
                    Text(
                        text = params.colorFilter.code,
                        color = if (params.colorFilter == OpticalColorFilter.OFF) PlataMaterialColors.SatinSilverLight else Color.White,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }

                // Darkroom Chemistry Mode Cycler (STD / 2-BATH / 2-TRAY / SPLIT)
                val chemActive = params.chemistryMode != com.plata.darkroom.model.DarkroomChemistryMode.STANDARD
                val chemInteraction = remember { MutableInteractionSource() }
                Box(
                    modifier = Modifier
                        .height(36.dp)
                        .machinedPressFeedback(chemInteraction, pressedScale = 0.96f, pressTravelDp = 0.8.dp)
                        .sculptedKeyBackground(
                            cornerRadius = 8.dp,
                            isDepressed = chemActive,
                            accentBorderColor = if (chemActive) Color(0xFFFFD60A).copy(alpha = 0.85f) else null
                        )
                        .clip(RoundedCornerShape(8.dp))
                        .clickable(interactionSource = chemInteraction, indication = null) {
                            audio.playSwitchSnap()
                            onCycleChemistryMode()
                        }
                        .padding(horizontal = 8.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = tr(params.chemistryMode.shortZh),
                        color = if (!chemActive) PlataMaterialColors.SatinSilverLight else Color(0xFFFFD60A),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }

                Spacer(modifier = Modifier.weight(1f))

                // 3 Hardware Persisted Custom Memory Presets (M1 / M2 / M3) inside CNC Recessed Well
                Row(
                    modifier = Modifier
                        .cncRecessedWell(cornerRadius = 10.dp)
                        .padding(3.5.dp),
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    (1..3).forEach { slotIdx ->
                        val saved = memorySlots[slotIdx]
                        val selected = activeMemorySlot == slotIdx && saved != null
                        Row(
                            modifier = Modifier
                                .width(if (compact) 34.dp else 38.dp)
                                .height(31.dp)
                                .sculptedKeyBackground(
                                    cornerRadius = 7.dp,
                                    isDepressed = selected,
                                    accentBorderColor = if (selected) PlataColors.WarmGoldHighlight.copy(alpha = 0.90f) else null
                                )
                                .clip(RoundedCornerShape(7.dp))
                                .clickable {
                                    audio.playFilterClick()
                                    inspectingMemorySlot = slotIdx
                                },
                            horizontalArrangement = Arrangement.Center,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(4.5.dp)
                                    .clip(CircleShape)
                                    .background(
                                        when {
                                            selected -> PlataMaterialColors.CrimsonAccent
                                            saved != null -> PlataMaterialColors.CrimsonAccent.copy(alpha = 0.65f)
                                            else -> Color.White.copy(alpha = 0.14f)
                                        }
                                    )
                            )
                            Spacer(modifier = Modifier.width(3.dp))
                            Text(
                                text = "M$slotIdx",
                                color = when {
                                    selected -> PlataColors.WarmGoldHighlight
                                    saved != null -> Color.White
                                    else -> PlataMaterialColors.DimEngraving
                                },
                                fontSize = 10.sp,
                                fontWeight = if (saved != null) FontWeight.Bold else FontWeight.Medium,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }
                }
            }

            if (isDodgeBurnActive) {
                // v1.4.5 Dedicated CNC Dodge & Burn Studio Bench (zero vertical easel shrinkage!)
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 2.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = tr("DODGE & BURN · 物理线性加减光"),
                            color = PlataColors.BrushedSilver,
                            fontSize = 8.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                        Text(
                            text = if (dbStrokeGroups > 0) trf("已叠加 %@ 笔 (%@/32)", dbStrokeGroups, params.dodgeBurnPrimitives.size) else tr("单指在相纸上涂抹或拖拽"),
                            color = if (dbStrokeGroups > 0) amberGold else PlataColors.TextMuted,
                            fontSize = 8.5.sp,
                            fontFamily = FontFamily.Monospace
                        )
                    }

                    // Row A: Polarity + 3 Tools + Edge-Lock
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(11.dp))
                            .background(PlataColors.ChassisRecessed)
                            .border(0.8.dp, PlataColors.EtchedLine, RoundedCornerShape(11.dp))
                            .padding(4.dp),
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        DodgeBurnAction.entries.forEach { act ->
                            val sel = dbAction == act
                            val tint = if (act == DodgeBurnAction.BURN) burnRed else dodgeBlue
                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .height(40.dp)
                                    .clip(RoundedCornerShape(7.dp))
                                    .background(if (sel) tint.copy(alpha = 0.24f) else Color(0xFF202227))
                                    .border(if (sel) 1.3.dp else 0.7.dp, if (sel) tint.copy(alpha = 0.9f) else Color.White.copy(alpha = 0.1f), RoundedCornerShape(7.dp))
                                    .clickable {
                                        audio.playFilterClick()
                                        dbAction = act
                                    },
                                contentAlignment = Alignment.Center
                            ) {
                                Text(tr(act.labelZh), color = if (sel) Color.White else PlataColors.TextMuted, fontSize = 10.sp, fontWeight = if (sel) FontWeight.Bold else FontWeight.Medium, maxLines = 1)
                            }
                        }
                        DodgeBurnTool.entries.forEach { tool ->
                            val sel = dbTool == tool
                            Box(
                                modifier = Modifier
                                    .weight(1.1f)
                                    .height(40.dp)
                                    .clip(RoundedCornerShape(7.dp))
                                    .background(if (sel) Color(0xFF141519) else Color(0xFF22242A))
                                    .border(if (sel) 1.2.dp else 0.7.dp, if (sel) PlataColors.WarmGoldHighlight.copy(alpha = 0.9f) else Color.White.copy(alpha = 0.1f), RoundedCornerShape(7.dp))
                                    .clickable {
                                        audio.playFilterClick()
                                        dbTool = tool
                                    },
                                contentAlignment = Alignment.Center
                            ) {
                                Text(tr(tool.labelZh), color = if (sel) PlataColors.WarmGoldHighlight else PlataColors.TextMuted, fontSize = 9.5.sp, fontWeight = if (sel) FontWeight.Bold else FontWeight.Normal, maxLines = 1)
                            }
                        }
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .height(40.dp)
                                .clip(RoundedCornerShape(7.dp))
                                .background(if (dbEdgeLock) amberGold.copy(alpha = 0.16f) else Color(0xFF202227))
                                .border(if (dbEdgeLock) 1.1.dp else 0.7.dp, if (dbEdgeLock) amberGold.copy(alpha = 0.78f) else Color.White.copy(alpha = 0.1f), RoundedCornerShape(7.dp))
                                .clickable {
                                    audio.playSwitchSnap()
                                    dbEdgeLock = !dbEdgeLock
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(tr("锁边"), color = if (dbEdgeLock) amberGold else PlataColors.TextMuted, fontSize = 10.sp, fontWeight = if (dbEdgeLock) FontWeight.Bold else FontWeight.Normal, maxLines = 1)
                        }
                    }

                    // Row B: 1/6 EV F-Stop Stepper + Size + Mask + Undo + Clear + Done
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Row(
                            modifier = Modifier
                                .height(36.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(PlataColors.ChassisElevated)
                                .border(0.8.dp, Color.White.copy(alpha = 0.15f), RoundedCornerShape(8.dp)),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Box(
                                modifier = Modifier
                                    .width(26.dp)
                                    .height(36.dp)
                                    .clickable(enabled = dbSixthStops > 1) {
                                        dbSixthStops -= 1
                                        audio.playDetentTick()
                                    },
                                contentAlignment = Alignment.Center
                            ) {
                                Text("−", color = if (dbSixthStops > 1) Color.White else PlataColors.TextMuted, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                            }
                            Text(
                                text = "${if (dbAction == DodgeBurnAction.BURN) "-" else "+"}$dbSixthStops/6",
                                color = if (dbAction == DodgeBurnAction.BURN) burnRed else dodgeBlue,
                                fontSize = 10.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace,
                                maxLines = 1
                            )
                            Box(
                                modifier = Modifier
                                    .width(26.dp)
                                    .height(36.dp)
                                    .clickable(enabled = dbSixthStops < 12) {
                                        dbSixthStops += 1
                                        audio.playDetentTick()
                                    },
                                contentAlignment = Alignment.Center
                            ) {
                                Text("+", color = if (dbSixthStops < 12) Color.White else PlataColors.TextMuted, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                            }
                        }

                        Box(
                            modifier = Modifier
                                .height(36.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(PlataColors.ChassisElevated)
                                .border(0.8.dp, Color.White.copy(alpha = 0.15f), RoundedCornerShape(8.dp))
                                .clickable(enabled = dbTool == DodgeBurnTool.WAND) {
                                    audio.playFilterClick()
                                    dbWandSizeIdx = (dbWandSizeIdx + 1) % 3
                                }
                                .padding(horizontal = 7.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(if (dbTool == DodgeBurnTool.WAND) dbWandSizeLabel else tr("拖拽"), color = if (dbTool == DodgeBurnTool.WAND) Color.White else PlataColors.TextMuted, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                        }

                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .height(36.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(if (pinDBMask) Color(0xFF14151A) else PlataColors.ChassisElevated)
                                .border(0.9.dp, if (pinDBMask) burnRed else Color.White.copy(alpha = 0.15f), RoundedCornerShape(8.dp))
                                .clickable {
                                    audio.playFilterClick()
                                    pinDBMask = !pinDBMask
                                    onDodgeBurnChange(params.dodgeBurnPrimitives, pinDBMask && params.dodgeBurnPrimitives.isNotEmpty())
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(tr("遮罩"), color = if (pinDBMask) burnRed else PlataColors.BrushedSilver, fontSize = 10.sp, fontWeight = if (pinDBMask) FontWeight.Bold else FontWeight.Medium, maxLines = 1)
                        }

                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .height(36.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(PlataColors.ChassisElevated)
                                .border(0.8.dp, Color.White.copy(alpha = 0.15f), RoundedCornerShape(8.dp))
                                .clickable(enabled = params.dodgeBurnPrimitives.isNotEmpty()) {
                                    val lastGrp = params.dodgeBurnPrimitives.lastOrNull()?.strokeGroupId ?: return@clickable
                                    audio.playFilterClick()
                                    val next = params.dodgeBurnPrimitives.filter { it.strokeGroupId != lastGrp }
                                    onDodgeBurnChange(next, pinDBMask && next.isNotEmpty())
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(tr("撤销"), color = if (params.dodgeBurnPrimitives.isNotEmpty()) Color.White else PlataColors.TextMuted.copy(alpha = 0.45f), fontSize = 10.sp, maxLines = 1)
                        }

                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .height(36.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(PlataColors.ChassisElevated)
                                .border(0.8.dp, Color.White.copy(alpha = 0.15f), RoundedCornerShape(8.dp))
                                .clickable(enabled = params.dodgeBurnPrimitives.isNotEmpty()) {
                                    audio.playSwitchSnap()
                                    onDodgeBurnChange(emptyList(), false)
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(tr("清空"), color = if (params.dodgeBurnPrimitives.isNotEmpty()) PlataColors.BrushedSilver else PlataColors.TextMuted.copy(alpha = 0.45f), fontSize = 10.sp, maxLines = 1)
                        }

                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .height(36.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(Color(0xFF281214))
                                .border(1.dp, PlataColors.MechanicalRed.copy(alpha = 0.85f), RoundedCornerShape(8.dp))
                                .clickable {
                                    audio.playSwitchSnap()
                                    isDodgeBurnActive = false
                                    isPaintingDB = false
                                    pinDBMask = false
                                    onDodgeBurnChange(params.dodgeBurnPrimitives, false)
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(tr("完成"), color = Color.White, fontSize = 10.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                        }
                    }
                }
            } else {
                // Row 1: Full-Width 1x4 Milled Mechanical Selector Keys (HIGHLIGHTS / SHADOWS / GRADE / GRAIN)
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(modifier = Modifier.fillMaxWidth()) {
                        DarkroomParameter.entries.forEach { key ->
                            val isSel = selectedParameter == key
                            Text(
                                text = key.code,
                                color = if (isSel) Color.White else PlataColors.TextMuted,
                                fontSize = 8.5.sp,
                                fontWeight = if (isSel) FontWeight.Bold else FontWeight.Normal,
                                fontFamily = FontFamily.Monospace,
                                modifier = Modifier.weight(1f),
                                textAlign = androidx.compose.ui.text.style.TextAlign.Center
                            )
                        }
                    }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .cncRecessedWell(cornerRadius = 11.dp)
                            .padding(4.dp),
                        horizontalArrangement = Arrangement.spacedBy(7.dp)
                    ) {
                        DarkroomParameter.entries.forEach { key ->
                            val isSel = selectedParameter == key
                            val valNum = params.valueOf(key)
                            val isModified = abs(valNum) > 0.05f
                            Box(
                                modifier = Modifier
                                    .weight(1f)
                                    .height(45.dp)
                                    .offset(y = if (isSel) 0.8.dp else 0.dp)
                                    .sculptedKeyBackground(
                                        cornerRadius = 8.dp,
                                        isDepressed = isSel,
                                        accentBorderColor = if (isSel) PlataColors.WarmGoldHighlight.copy(alpha = 0.92f) else null
                                    )
                                    .clip(RoundedCornerShape(8.dp))
                                    .clickable {
                                        audio.playFilterClick()
                                        onSelectParameter(key)
                                    }
                            ) {
                                if (isModified) {
                                    Box(
                                        modifier = Modifier
                                            .align(Alignment.TopEnd)
                                            .padding(top = 5.dp, end = 6.dp)
                                            .size(5.dp)
                                            .clip(CircleShape)
                                            .background(Color(0xFFFFD60A))
                                    )
                                }
                                Column(
                                    modifier = Modifier.fillMaxSize(),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.Center
                                ) {
                                    Text(
                                        text = tr(key.labelZh),
                                        color = if (isSel) Color.White else PlataMaterialColors.DimEngraving,
                                        fontSize = 10.5.sp,
                                        fontWeight = if (isSel) FontWeight.SemiBold else FontWeight.Normal
                                    )
                                    Text(
                                        text = String.format(Locale.US, "%+.1f", valNum),
                                        color = if (isSel) PlataColors.WarmGoldHighlight else PlataMaterialColors.SatinSilverMid,
                                        fontSize = 10.sp,
                                        fontWeight = FontWeight.Bold,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                            }
                        }
                    }
                }

                // Row 2: Full-Width Engraved Diamond-Knurled Vernier (-5 .. +5)
                KnurledVernierSlider(
                    value = params.valueOf(selectedParameter),
                    audio = audio,
                    onValueChange = onParameterValueChange
                )
            }

            // Row 3: 3-Way Sliding Silver Toning Switch | Nested CNC RECIPE Pill | Crimson-Ringed Silver EXPOSE
            val recipeInteraction = remember { MutableInteractionSource() }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                PaperToningSwitch(
                    selectedTone = params.paperTone,
                    audio = audio,
                    onSelect = onSelectPaperTone
                )

                Box(
                    modifier = Modifier
                        .machinedPressFeedback(recipeInteraction, pressedScale = 0.96f, pressTravelDp = 1.dp)
                        .cncRecessedWell(cornerRadius = 24.dp)
                        .padding(3.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .width(82.dp)
                            .height(42.dp)
                            .sculptedKeyBackground(cornerRadius = 21.dp)
                            .clip(RoundedCornerShape(21.dp))
                            .clickable(interactionSource = recipeInteraction, indication = null) {
                                audio.playFilterClick()
                                onOpenRecipeShareSheet()
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Text(
                                text = "RECIPE",
                                color = PlataMaterialColors.SatinSilverLight,
                                fontSize = 9.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                fontFamily = FontFamily.Monospace,
                                letterSpacing = 0.6.sp
                            )
                            Text(
                                text = tr("配方卡"),
                                color = PlataMaterialColors.SatinSilverLight,
                                fontSize = 9.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }
                }

                ExposeShutterButton(
                    isExposing = isExposing,
                    onClick = onExposePrint
                )
            }
        }
        }

        if (isLandscape) {
            // Bespoke Landscape Silver-Gelatin Darkroom Workbench (Left Huge Easel | Right Anodized Aluminum Bench)
            Row(modifier = Modifier.fillMaxSize()) {
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                ) {
                    // Compact Landscape Enlarger Halo Header
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(36.dp)
                            .padding(horizontal = 14.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = tr("‹ 相机"),
                            color = PlataColors.TextPrimary.copy(alpha = 0.88f),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.clickable {
                                audio.playFilterClick()
                                onBackToCamera()
                            }
                        )
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Box(
                                modifier = Modifier
                                    .width(46.dp)
                                    .height(7.dp)
                                    .clip(RoundedCornerShape(4.dp))
                                    .border(if (isExposing) 2.2.dp else 1.5.dp, Color(0xFFFCF8EE), RoundedCornerShape(4.dp))
                            )
                            Text(
                                text = "35mm · B&W",
                                color = PlataColors.BrushedSilverMid,
                                fontSize = 8.5.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                        Text(
                            text = tr("导入"),
                            color = PlataColors.TextPrimary.copy(alpha = 0.88f),
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.clickable {
                                audio.playFilterClick()
                                onPickFromGallery()
                            }
                        )
                    }

                    easelAndStrip(Modifier.fillMaxWidth().weight(1f))
                }

                Box(
                    modifier = Modifier
                        .width(landscapeConsoleW)
                        .fillMaxHeight()
                        .background(Brush.verticalGradient(listOf(Color(0xFF1F2025), PlataColors.ChassisBlack)))
                        .border(0.8.dp, Color.White.copy(alpha = 0.12f))
                        .verticalScroll(rememberScrollState()),
                    contentAlignment = Alignment.Center
                ) {
                    controlBench(true)
                }
            }
        } else {
            Column(modifier = Modifier.fillMaxSize()) {
                // 1. Top Sculpted Column Enlarger Head (with right-side dual focus knobs + glowing halo lens)
                EnlargerHeadAssembly(
                    isExposing = isExposing,
                    zoom = params.zoom,
                    onBackToCamera = {
                        audio.playFilterClick()
                        onBackToCamera()
                    },
                    onPickFromGallery = {
                        audio.playFilterClick()
                        onPickFromGallery()
                    }
                )
                easelAndStrip(Modifier.fillMaxWidth().weight(1f))
                controlBench(false)
            }
        }
    }

    inspectingMemorySlot?.let { slotIdx ->
        val saved = memorySlots[slotIdx]
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color.Black.copy(alpha = 0.72f))
                .clickable { inspectingMemorySlot = null },
            contentAlignment = Alignment.Center
        ) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 24.dp)
                    .clip(RoundedCornerShape(16.dp))
                    .anodizedDeckBackground(topHairline = true)
                    .border(1.dp, Color.White.copy(alpha = 0.18f), RoundedCornerShape(16.dp))
                    .clickable(enabled = false) {}
                    .padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        CrimsonPilotDot(size = 6.dp, glow = saved != null)
                        Text(
                            text = "MEMORY · M$slotIdx",
                            color = Color.White,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 1.2.sp
                        )
                    }
                    Text(
                        text = if (saved != null) tr("已存预设") else tr("空槽"),
                        color = if (saved != null) PlataColors.WarmGoldHighlight else PlataMaterialColors.DimEngraving,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                }

                if (saved != null) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .cncRecessedWell(cornerRadius = 9.dp)
                            .padding(11.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Text(
                                text = "${saved.recipeName} · ${trf("滤镜 %@", saved.params.colorFilter.code)}",
                                color = Color.White,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace
                            )
                            Text(
                                text = tr(saved.params.paperTone.labelZh),
                                color = PlataMaterialColors.SatinSilverMid,
                                fontSize = 10.5.sp
                            )
                        }
                        Text(
                            text = trf(
                                "高光 %+.1f · 低光 %+.1f · 反差 %+.1f · 颗粒 %+.1f",
                                saved.params.highlights,
                                saved.params.shadows,
                                saved.params.grade,
                                saved.params.grain
                            ),
                            color = PlataMaterialColors.DimEngraving,
                            fontSize = 10.5.sp,
                            fontFamily = FontFamily.Monospace
                        )
                        TonalZoneStrip(params = saved.params, modifier = Modifier.fillMaxWidth())
                    }

                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(44.dp)
                            .sculptedKeyBackground(cornerRadius = 9.dp, isCrimsonAccented = true)
                            .clip(RoundedCornerShape(9.dp))
                            .clickable {
                                onMemorySlotTap(slotIdx)
                                inspectingMemorySlot = null
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(trf("套用 M%@ 预设参数", slotIdx), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    }

                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .height(40.dp)
                                .sculptedKeyBackground(cornerRadius = 9.dp)
                                .clip(RoundedCornerShape(9.dp))
                                .clickable {
                                    onMemorySlotOverwrite(slotIdx)
                                    inspectingMemorySlot = null
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(tr("用当前参数覆盖"), color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                        }
                        Box(
                            modifier = Modifier
                                .width(78.dp)
                                .height(40.dp)
                                .sculptedKeyBackground(cornerRadius = 9.dp)
                                .clip(RoundedCornerShape(9.dp))
                                .clickable {
                                    onMemorySlotClear(slotIdx)
                                    inspectingMemorySlot = null
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(tr("清空"), color = PlataMaterialColors.DimEngraving, fontSize = 12.sp)
                        }
                    }
                } else {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .cncRecessedWell(cornerRadius = 9.dp)
                            .padding(11.dp),
                        verticalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        Text(trf("当前暗房参数将存入 M%@：", slotIdx), color = PlataMaterialColors.DimEngraving, fontSize = 11.sp)
                        Text(
                            text = "${params.baseRecipeName} · ${trf("滤镜 %@", params.colorFilter.code)} · ${tr(params.paperTone.labelZh)}",
                            color = Color.White,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                        Text(
                            text = trf(
                                "高光 %+.1f · 低光 %+.1f · 反差 %+.1f · 颗粒 %+.1f",
                                params.highlights,
                                params.shadows,
                                params.grade,
                                params.grain
                            ),
                            color = PlataMaterialColors.SatinSilverMid,
                            fontSize = 10.5.sp,
                            fontFamily = FontFamily.Monospace
                        )
                    }

                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(44.dp)
                            .sculptedKeyBackground(cornerRadius = 9.dp, isCrimsonAccented = true)
                            .clip(RoundedCornerShape(9.dp))
                            .clickable {
                                onMemorySlotOverwrite(slotIdx)
                                inspectingMemorySlot = null
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(trf("存入当前参数到 M%@", slotIdx), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    }
                }
            }
        }
    }

    if (showSaveRecipeDialog) {
        AlertDialog(
            onDismissRequest = { showSaveRecipeDialog = false },
            containerColor = PlataColors.ChassisPanel,
            title = { Text(tr("保存为默认胶卷配方"), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        text = tr("保存后将直接出现在主相机胶卷抽屉与胶卷清单中，出门即可一键快拍。"),
                        color = PlataColors.TextSecondary,
                        fontSize = 12.sp
                    )
                    OutlinedTextField(
                        value = recipeNameInput,
                        onValueChange = { if (it.length <= 16) recipeNameInput = it },
                        singleLine = true,
                        label = { Text(tr("配方名称"), fontSize = 11.sp) },
                        colors = OutlinedTextFieldDefaults.colors(
                            focusedBorderColor = PlataColors.BrushedSilver,
                            unfocusedBorderColor = PlataColors.EtchedLine,
                            focusedTextColor = Color.White,
                            unfocusedTextColor = Color.White
                        )
                    )
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showSaveRecipeDialog = false
                        audio.playFilmLoad()
                        onSaveCustomRecipe(recipeNameInput)
                    }
                ) {
                    Text(tr("保存并同步至相机"), color = PlataColors.MechanicalRedGlow, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { showSaveRecipeDialog = false }) {
                    Text(tr("取消"), color = PlataColors.TextSecondary)
                }
            }
        )
    }

    if (exportResult != null) {
        AlertDialog(
            onDismissRequest = onDismissExportResult,
            containerColor = PlataColors.ChassisPanel,
            title = { Text(tr("银盐冲印完成"), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(tr("高清成片已写入系统相册（Pictures/PLATA）。"), color = PlataColors.TextPrimary, fontSize = 13.sp)
                    Text(
                        text = "${exportResult.fileName} · ${exportResult.width}×${exportResult.height}",
                        color = PlataColors.TextSecondary,
                        fontSize = 11.sp,
                        fontFamily = FontFamily.Monospace
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = { onShareExportResult(exportResult) }) {
                    Text(tr("分享成片"), color = PlataColors.MechanicalRedGlow, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = onDismissExportResult) {
                    Text(tr("返回暗房"), color = PlataColors.BrushedSilver)
                }
            }
        )
    }
}
