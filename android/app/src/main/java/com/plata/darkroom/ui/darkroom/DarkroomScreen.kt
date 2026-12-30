package com.plata.darkroom.ui.darkroom

import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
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
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import kotlin.math.roundToInt
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.gl.PlataOffscreenExporter
import com.plata.darkroom.gl.PrintExportResult
import com.plata.darkroom.model.BuiltInFilms
import com.plata.darkroom.model.DarkroomMemorySlot
import com.plata.darkroom.model.DarkroomParameter
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.DodgeBurnAction
import com.plata.darkroom.model.DodgeBurnPrimitive
import com.plata.darkroom.model.DodgeBurnTool
import com.plata.darkroom.model.EaselAspectRatio
import com.plata.darkroom.model.FilmRecipe
import kotlin.math.hypot
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintExportPreset
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.components.Ag47ProMicroBadge
import com.plata.darkroom.ui.components.AndroidStudioTopLightOverlay
import com.plata.darkroom.ui.components.CrimsonPilotDot
import com.plata.darkroom.ui.components.EnlargerHeadAssembly
import com.plata.darkroom.ui.components.ExposeShutterButton
import com.plata.darkroom.ui.components.KnurledVernierSlider
import com.plata.darkroom.ui.components.MachinedSlottedScrew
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
    onOpenFilterCatalog: () -> Unit = {},
    onSelectQuickRecipe: ((FilmRecipe) -> Unit)? = null,
    onResetToPureNegative: () -> Unit = {},
    onCycleColorFilter: () -> Unit,
    onQuickFixOpticalBlock: () -> Unit,
    onMemorySlotTap: (Int) -> Unit,
    onMemorySlotOverwrite: (Int) -> Unit,
    onMemorySlotClear: (Int) -> Unit = {},
    onCycleRecipeSlot: () -> Unit = {},
    onResetRecipeFreeMode: () -> Unit = {},
    onZoomPanChange: (Float, Float, Float) -> Unit,
    onResetZoomPan: () -> Unit,
    onPickFromGallery: () -> Unit,
    onOriginalHoldChange: (Boolean) -> Unit,
    onDodgeBurnChange: (List<DodgeBurnPrimitive>, Boolean) -> Unit,
    onSaveCustomRecipe: (String) -> Unit,
    onOpenPrintRoom: () -> Unit,
    onExposePrint: () -> Unit = {},
    onDismissExportResult: () -> Unit = {},
    onShareExportResult: (PrintExportResult) -> Unit = {},
    stockDisplayName: String = params.baseRecipeName,
    recipes: List<FilmRecipe> = emptyList(),
    activeNegativeIndex: Int = 0,
    negativeCount: Int = 0,
    onStepNegative: (Int) -> Unit = {},
    hasProAccess: Boolean = false,
    activeToningCardId: String? = null,
    pinnedToningCardSlots: Map<Int, String> = emptyMap(),
    onApplyToningCard: (FilmRecipe) -> Unit = {},
    onToggleQuickPinToningCard: (String, Int?) -> Unit = { _, _ -> },
    onPinToningCardToSlot: (String, Int) -> Unit = { _, _ -> },
    onRenameCustomRecipe: (String, String) -> Unit = { _, _ -> },
    onDeleteCustomRecipe: (String) -> Unit = {},
    onResetDarkroomSliders: () -> Unit = {},
    onOpenRecipeImportSheet: () -> Unit = {},
    onRequireCustomRecipePro: () -> Unit = {}
) {
    @Composable
    fun resolvedStockTitle(recipeId: String, fallbackName: String): String {
        val matched = recipes.firstOrNull { it.id == recipeId }
            ?: BuiltInFilms.findByIdIncludingLegacy(recipeId)
        return matched?.let { tr(it.displayNameZh) } ?: fallbackName
    }

    var showSaveRecipeDialog by remember { mutableStateOf(false) }
    var showRecipeSlotsConfigurator by remember { mutableStateOf(false) }
    var showInlineSaveToningCard by remember { mutableStateOf(false) }
    var assigningQuickSlot by remember { mutableStateOf<Int?>(null) }
    var renamingToningCardId by remember { mutableStateOf<String?>(null) }
    var renameToningInput by remember { mutableStateOf("") }
    var draggingToningCard by remember { mutableStateOf<FilmRecipe?>(null) }
    var dragToningRoot by remember { mutableStateOf(Offset.Zero) }
    var hoveredQuickSlot by remember { mutableStateOf<Int?>(null) }
    var sheetRootOrigin by remember { mutableStateOf(Offset.Zero) }
    val quickSlotBounds = remember { mutableStateMapOf<Int, Rect>() }
    var recipeNameInput by remember { mutableStateOf("") }
    var inspectingMemorySlot by remember { mutableStateOf<Int?>(null) }
    BackHandler {
        when {
            showRecipeSlotsConfigurator && renamingToningCardId != null -> renamingToningCardId = null
            showRecipeSlotsConfigurator && showInlineSaveToningCard -> showInlineSaveToningCard = false
            showRecipeSlotsConfigurator -> showRecipeSlotsConfigurator = false
            inspectingMemorySlot != null -> inspectingMemorySlot = null
            else -> onBackToCamera()
        }
    }
    val physicalFilms = remember(recipes) { recipes.filter { !it.isCustom } }
    val darkroomToningCards = remember(recipes) { recipes.filter { it.isCustom } }
    fun pinnedCardForSlot(slot: Int): FilmRecipe? {
        val id = pinnedToningCardSlots[slot] ?: return null
        return darkroomToningCards.firstOrNull { it.id == id }
    }
    fun pinnedSlotForCard(cardId: String): Int? =
        (1..3).firstOrNull { pinnedToningCardSlots[it] == cardId }

    // APCA zero-hue #111111 neutral darkroom surround prevents simultaneous-contrast perception drift
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF111111))
    ) {
        val isTwoColumn = maxWidth > maxHeight || (maxWidth >= 560.dp && maxHeight > 0.dp && (maxWidth / maxHeight) >= 0.72f)
        val showTallEnlargerHead = maxHeight >= 560.dp
        val twoColumnConsoleW = (maxWidth * 0.45f).coerceIn(268.dp, 390.dp)
        val isCompactPortrait = !isTwoColumn && maxHeight < 710.dp
        val isTallPortrait = !isTwoColumn && maxHeight >= 795.dp
        val adaptiveEnlargerH = when {
            isCompactPortrait -> 46.dp
            isTallPortrait -> 58.dp
            else -> 52.dp
        }
        val adaptiveEnlargerScale = when {
            isCompactPortrait -> 0.44f
            isTallPortrait -> 0.56f
            else -> 0.50f
        }
        val adaptiveBladeThickness = if (isCompactPortrait) 8.dp else if (isTallPortrait) 9.5.dp else 9.dp
        val adaptiveOverhang = if (isCompactPortrait) 4.dp else if (isTallPortrait) 5.dp else 4.5.dp
        val adaptiveAspectHeight = if (isCompactPortrait) 28.dp else if (isTallPortrait) 30.dp else 29.dp
        val adaptiveDeckSpacing = if (isCompactPortrait) 6.dp else 7.dp
        val adaptiveFilmRowHeight = if (isCompactPortrait) 34.dp else if (isTallPortrait) 38.dp else 36.dp
        val adaptiveDialKeyHeight = if (isCompactPortrait) 40.dp else if (isTallPortrait) 44.dp else 42.dp
        val noFontPadStyle = androidx.compose.ui.text.TextStyle(
            platformStyle = androidx.compose.ui.text.PlatformTextStyle(includeFontPadding = false)
        )
        val hasAnyPinnedToningCard = (1..3).any { pinnedCardForSlot(it) != null }

        val easelAndStrip: @Composable (Modifier) -> Unit = { stageMod ->
            Column(modifier = stageMod) {
                // Central Cross-Lapped 4-Blade Brushed-Steel Easel (pinch-zoom, pan, double-tap 1:1 grain, long-press RAW)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f),
                    contentAlignment = Alignment.Center
                ) {
            SteelEaselFrame(
                bitmap = currentNegative,
                params = params.copy(showZoneMap = false, dodgeBurnPrimitives = emptyList(), showDodgeBurnMask = false),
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
                onSwipeNegative = onStepNegative,
                bladeThickness = adaptiveBladeThickness,
                overhang = adaptiveOverhang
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

            // 3. Pure Centered Easel Format Strip + compact negative stepper pill when batch > 1
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 12.dp, vertical = 2.dp),
                horizontalArrangement = Arrangement.spacedBy(if (negativeCount > 1) 6.dp else 14.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically
            ) {
                EaselAspectRatio.entries.forEach { ratio ->
                    val isOn = params.aspectRatio == ratio
                    Box(
                        modifier = Modifier
                            .heightIn(min = adaptiveAspectHeight)
                            .clip(RoundedCornerShape(6.dp))
                            .background(if (isOn) Color.White.copy(alpha = 0.08f) else Color.Transparent)
                            .clickable {
                                audio.playSwitchSnap()
                                onSelectAspectRatio(ratio)
                            }
                            .padding(horizontal = if (negativeCount > 1) 8.dp else 10.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = ratio.label,
                            color = if (isOn) Color.White else PlataColors.TextMuted,
                            fontSize = 11.sp,
                            fontWeight = if (isOn) FontWeight.Bold else FontWeight.Normal,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                    }
                }
                if (negativeCount > 1) {
                    val clampedIdx = activeNegativeIndex.coerceIn(0, (negativeCount - 1).coerceAtLeast(0))
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(50))
                            .background(Color.White.copy(alpha = 0.06f))
                            .border(0.6.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(50))
                            .padding(horizontal = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(width = 24.dp, height = 28.dp)
                                .clickable { onStepNegative(-1) },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = "‹",
                                color = if (clampedIdx > 0) PlataMaterialColors.SatinSilverLight else PlataMaterialColors.DimEngraving.copy(alpha = 0.35f),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Bold
                            )
                        }
                        Text(
                            text = "${clampedIdx + 1}/$negativeCount",
                            color = PlataMaterialColors.EngravedLabel,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                        Box(
                            modifier = Modifier
                                .size(width = 24.dp, height = 28.dp)
                                .clickable { onStepNegative(1) },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = "›",
                                color = if (clampedIdx < negativeCount - 1) PlataMaterialColors.SatinSilverLight else PlataMaterialColors.DimEngraving.copy(alpha = 0.35f),
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Bold
                            )
                        }
                    }
                }
            }
        }
        }

        val controlBench: @Composable (Boolean) -> Unit = { compact ->
        // 4. 1:1 iOS Sculpted Clock-Free Anodized Aluminum Darkroom Bench (ergonomically centered on wide foldables)
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .anodizedDeckBackground(topHairline = !compact),
            contentAlignment = Alignment.Center
        ) {
        Column(
            modifier = Modifier
                .then(if (compact) Modifier.fillMaxWidth() else Modifier.widthIn(max = 560.dp).fillMaxWidth())
                .padding(horizontal = if (compact) 11.dp else 14.dp, vertical = if (compact) 8.dp else 6.dp),
            verticalArrangement = Arrangement.spacedBy(if (compact) 9.dp else adaptiveDeckSpacing)
        ) {
            // Row 0: Unified Master Silver Preset Selector (Tap = Inline Quick Strip, Long-Press = Full Cabinet) + Optical Filter Bead Cycler
            var showInlineFilmStrip by remember { mutableStateOf(false) }
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(if (compact) 6.dp else 8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                val stockInteraction = remember { MutableInteractionSource() }
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .heightIn(min = adaptiveFilmRowHeight)
                        .machinedPressFeedback(stockInteraction, pressedScale = 0.96f, pressTravelDp = 0.8.dp)
                        .sculptedKeyBackground(cornerRadius = 9.dp, isDepressed = showInlineFilmStrip)
                        .clip(RoundedCornerShape(9.dp))
                        .combinedClickable(
                            interactionSource = stockInteraction,
                            indication = null,
                            onClick = {
                                audio.playFilterClick()
                                if (recipes.isNotEmpty() && onSelectQuickRecipe != null) {
                                    showInlineFilmStrip = !showInlineFilmStrip
                                } else {
                                    onOpenFilmCatalog()
                                }
                            },
                            onLongClick = {
                                audio.playFilterClick()
                                onOpenFilmCatalog()
                            }
                        )
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp),
                        modifier = Modifier.weight(1f)
                    ) {
                        Text(
                            text = stockDisplayName,
                            color = Color.White,
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1
                        )
                        if (stockDisplayName != params.baseRecipeName) {
                            Text(
                                text = "· ${params.baseRecipeName}",
                                color = PlataMaterialColors.DimEngraving,
                                fontSize = 9.5.sp,
                                fontFamily = FontFamily.Monospace,
                                maxLines = 1
                            )
                        }
                    }
                    Text(
                        text = if (showInlineFilmStrip) "▲" else "▼",
                        color = if (showInlineFilmStrip) Color.White else PlataMaterialColors.DimEngraving,
                        fontSize = 9.sp
                    )
                }

                // Optical Contrast Filter Glass Bead Cycler
                val filterInteraction = remember { MutableInteractionSource() }
                Row(
                    modifier = Modifier
                        .heightIn(min = adaptiveFilmRowHeight)
                        .machinedPressFeedback(filterInteraction, pressedScale = 0.96f, pressTravelDp = 0.8.dp)
                        .sculptedKeyBackground(cornerRadius = 9.dp)
                        .clip(RoundedCornerShape(9.dp))
                        .combinedClickable(
                            interactionSource = filterInteraction,
                            indication = null,
                            onClick = {
                                audio.playFilterClick()
                                onCycleColorFilter()
                            },
                            onLongClick = {
                                audio.playFilterClick()
                                onOpenFilterCatalog()
                            }
                        )
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    OpticalGlassLensBead(filter = params.colorFilter, diameter = 13.dp)
                    Text(
                        text = tr(params.colorFilter.labelZh),
                        color = if (params.colorFilter == OpticalColorFilter.OFF) PlataMaterialColors.SatinSilverLight else Color.White,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1
                    )
                }
            }

            // Row 0.5 (#870): Inline Quick Film Emulsion Strip (strictly the 8 physical silver-gelatin films — zero toning cards)
            if (showInlineFilmStrip && physicalFilms.isNotEmpty() && onSelectQuickRecipe != null) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    physicalFilms.forEach { stock ->
                        val isCurrent = stock.id == params.baseRecipeId
                        Row(
                            modifier = Modifier
                                .heightIn(min = 28.dp)
                                .sculptedKeyBackground(
                                    cornerRadius = 7.dp,
                                    isDepressed = isCurrent,
                                    accentBorderColor = if (isCurrent) Color.White.copy(alpha = 0.65f) else null
                                )
                                .clip(RoundedCornerShape(7.dp))
                                .clickable {
                                    audio.playDetentTick()
                                    onSelectQuickRecipe(stock)
                                }
                                .padding(horizontal = 9.dp, vertical = 3.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.5.dp)
                        ) {
                            if (isCurrent) {
                                CrimsonPilotDot(size = 4.5.dp, glow = false)
                            }
                            Text(
                                text = stock.name,
                                color = if (isCurrent) Color.White else PlataColors.BrushedSilver,
                                fontSize = 9.8.sp,
                                fontWeight = if (isCurrent) FontWeight.Black else FontWeight.SemiBold,
                                fontFamily = FontFamily.Monospace,
                                maxLines = 1
                            )
                        }
                    }

                    // Jump straight into full Proposal D Cabinet pre-loaded with this Darkroom photo
                    Box(
                        modifier = Modifier
                            .heightIn(min = 28.dp)
                            .clip(RoundedCornerShape(7.dp))
                            .background(PlataColors.MechanicalRed.copy(alpha = 0.88f))
                            .border(0.7.dp, Color.White.copy(alpha = 0.28f), RoundedCornerShape(7.dp))
                            .clickable {
                                audio.playFilterClick()
                                onOpenFilmCatalog()
                            }
                            .padding(horizontal = 10.dp, vertical = 3.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = "${tr("完整柜台")} ›",
                            color = Color.White,
                            fontSize = 9.8.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1
                        )
                    }
                }
            }

            // Row 0.75: Darkroom Quick Toning Cards Strip (auto-hidden when all 3 slots are empty to maximize preview height; bottom R key stays 1-tap accessible)
            if (hasAnyPinnedToningCard) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                (1..3).forEach { slot ->
                    val pinned = pinnedCardForSlot(slot)
                    val isActive = pinned != null && activeToningCardId == pinned.id
                    val dotColor = when (pinned?.paperTone) {
                        PaperTone.SILVER -> Color(0xFFD9D9D9)
                        PaperTone.SELENIUM -> Color(0xFFA6C2F5)
                        PaperTone.WARM -> Color(0xFFEBC78F)
                        null -> PlataMaterialColors.DimEngraving.copy(alpha = 0.45f)
                    }
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .height(28.dp)
                            .sculptedKeyBackground(
                                cornerRadius = 7.5.dp,
                                isDepressed = isActive,
                                isCrimsonAccented = isActive,
                                accentBorderColor = if (isActive) PlataColors.MechanicalRed.copy(alpha = 0.85f) else null
                            )
                            .clip(RoundedCornerShape(7.5.dp))
                            .combinedClickable(
                                onClick = {
                                    if (pinned != null) {
                                        if (activeToningCardId == pinned.id) {
                                            audio.playSwitchSnap()
                                            onResetDarkroomSliders()
                                        } else {
                                            audio.playFilmLoad()
                                            onApplyToningCard(pinned)
                                        }
                                    } else {
                                        audio.playFilterClick()
                                        assigningQuickSlot = slot
                                        showInlineSaveToningCard = darkroomToningCards.isEmpty() && hasProAccess
                                        if (showInlineSaveToningCard) {
                                            recipeNameInput = "${params.baseRecipeName} LAB"
                                        }
                                        showRecipeSlotsConfigurator = true
                                    }
                                },
                                onLongClick = {
                                    audio.playSwitchSnap()
                                    assigningQuickSlot = slot
                                    showInlineSaveToningCard = false
                                    showRecipeSlotsConfigurator = true
                                }
                            )
                            .padding(horizontal = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.5.dp)
                    ) {
                        if (isActive) {
                            CrimsonPilotDot(size = 5.dp, glow = false)
                        } else if (pinned != null) {
                            Box(
                                modifier = Modifier
                                    .size(4.5.dp)
                                    .clip(CircleShape)
                                    .background(dotColor)
                            )
                        }
                        Text(
                            text = "R$slot",
                            color = if (isActive) Color.White else if (pinned != null) PlataMaterialColors.SatinSilverLight else PlataMaterialColors.DimEngraving,
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.Black,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                        Text(
                            text = pinned?.displayNameZh ?: tr("空位"),
                            color = if (isActive) Color.White else if (pinned != null) PlataMaterialColors.SatinSilverLight.copy(alpha = 0.86f) else PlataMaterialColors.DimEngraving.copy(alpha = 0.72f),
                            fontSize = 9.2.sp,
                            fontWeight = if (isActive) FontWeight.Bold else FontWeight.Medium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f)
                        )
                    }
                }
            }
            }

            // Row 1: Full-Width 1x4 Milled Mechanical Selector Keys (HIGHLIGHTS / SHADOWS / GRADE / GRAIN)
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(modifier = Modifier.fillMaxWidth()) {
                    DarkroomParameter.entries.forEach { key ->
                        val isSel = selectedParameter == key
                        Text(
                            text = tr(key.headerZh),
                            color = if (isSel) Color.White else PlataColors.TextMuted,
                            fontSize = 9.sp,
                            fontWeight = if (isSel) FontWeight.SemiBold else FontWeight.Normal,
                            modifier = Modifier.weight(1f),
                            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                            maxLines = 1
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
                                .heightIn(min = adaptiveDialKeyHeight)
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
                                },
                            contentAlignment = Alignment.Center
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
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = 3.dp, vertical = 4.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically)
                            ) {
                                Text(
                                    text = tr(key.labelZh),
                                    color = if (isSel) Color.White else PlataMaterialColors.DimEngraving,
                                    fontSize = 10.5.sp,
                                    lineHeight = 13.sp,
                                    fontWeight = if (isSel) FontWeight.SemiBold else FontWeight.Normal,
                                    maxLines = 1,
                                    softWrap = false,
                                    style = noFontPadStyle
                                )
                                Text(
                                    text = String.format(Locale.US, "%+.1f", valNum),
                                    color = if (isSel) PlataColors.WarmGoldHighlight else PlataMaterialColors.SatinSilverMid,
                                    fontSize = 10.sp,
                                    lineHeight = 12.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1,
                                    softWrap = false,
                                    style = noFontPadStyle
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

            // Row 3: 3-Way Sliding Silver Toning Switch | Centered Sculpted R (R1/R2/R3) Recipe Key | Crimson-Ringed PRINT Room Trigger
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

                // Sculpted Darkroom Toning Card Index Box Key (single tap or long press opens 2-column Toning Card Box)
                val isCardActive = activeToningCardId != null || activeMemorySlot != null
                val cardCount = darkroomToningCards.size
                val recipeKeyInteraction = remember { MutableInteractionSource() }
                Box(
                    modifier = Modifier
                        .cncRecessedWell(cornerRadius = 12.dp)
                        .padding(3.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .widthIn(min = 56.dp, max = 72.dp)
                            .heightIn(min = 46.dp)
                            .sculptedKeyBackground(
                                cornerRadius = 10.dp,
                                isDepressed = isCardActive,
                                isCrimsonAccented = isCardActive
                            )
                            .clip(RoundedCornerShape(10.dp))
                            .combinedClickable(
                                interactionSource = recipeKeyInteraction,
                                indication = null,
                                onClick = {
                                    audio.playSwitchSnap()
                                    showInlineSaveToningCard = false
                                    showRecipeSlotsConfigurator = true
                                },
                                onLongClick = {
                                    audio.playSwitchSnap()
                                    showInlineSaveToningCard = false
                                    showRecipeSlotsConfigurator = true
                                }
                            )
                            .padding(horizontal = 6.dp, vertical = 4.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Column(
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(1.dp)
                        ) {
                            Text(
                                text = "R",
                                color = if (isCardActive) Color.White else PlataMaterialColors.SatinSilverLight.copy(alpha = 0.84f),
                                fontSize = 13.5.sp,
                                fontWeight = FontWeight.Black,
                                fontFamily = FontFamily.Monospace,
                                lineHeight = 14.sp,
                                maxLines = 1,
                                softWrap = false
                            )
                            Text(
                                text = tr("调色卡"),
                                color = if (isCardActive) PlataMaterialColors.SatinSilverLight else PlataMaterialColors.DimEngraving,
                                fontSize = 8.5.sp,
                                fontWeight = FontWeight.SemiBold,
                                letterSpacing = 0.3.sp,
                                lineHeight = 10.sp,
                                maxLines = 1,
                                softWrap = false,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        if (isCardActive) {
                            Box(
                                modifier = Modifier
                                    .align(Alignment.TopEnd)
                                    .padding(top = 5.dp, end = 5.dp)
                            ) {
                                CrimsonPilotDot(size = 5.5.dp)
                            }
                        } else if (cardCount > 0) {
                            Box(
                                modifier = Modifier
                                    .align(Alignment.TopEnd)
                                    .padding(top = 3.5.dp, end = 3.5.dp)
                                    .clip(RoundedCornerShape(99.dp))
                                    .background(Color.White.copy(alpha = 0.10f))
                                    .padding(horizontal = 3.5.dp, vertical = 1.dp)
                            ) {
                                Text(
                                    text = "$cardCount",
                                    color = PlataMaterialColors.SatinSilverLight.copy(alpha = 0.85f),
                                    fontSize = 7.5.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace
                                )
                            }
                        }
                    }
                }

                ExposeShutterButton(
                    isExposing = false,
                    label = tr("出片"),
                    subLabel = "PRINT",
                    onClick = {
                        audio.playSwitchSnap()
                        onOpenPrintRoom()
                    }
                )
            }
        }
        }
        }

        if (isTwoColumn) {
            // Bespoke Left-Right Silver-Gelatin Darkroom Workbench (Left Huge Easel | Right Anodized Aluminum Bench)
            Row(modifier = Modifier.fillMaxSize()) {
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                ) {
                    if (showTallEnlargerHead) {
                        // Unfolded foldable portrait has abundant vertical space for the iconic Focomat Enlarger Head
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
                            },
                            onOpenRecipeShareSheet = {
                                audio.playFilterClick()
                                onOpenRecipeShareSheet()
                            }
                        )
                    } else {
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
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                                ) {
                                    CrimsonPilotDot(size = 5.5.dp, glow = false, concave = true)
                                    Text(
                                        text = "Ag47",
                                        color = PlataColors.TextPrimary,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Bold,
                                        fontFamily = FontFamily.SansSerif,
                                        letterSpacing = (-0.4).sp
                                    )
                                    Text(
                                        text = "· 35mm",
                                        color = PlataColors.BrushedSilverMid,
                                        fontSize = 8.5.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                            }
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                Text(
                                    text = tr("配方"),
                                    color = PlataColors.BrushedSilver,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    modifier = Modifier.clickable {
                                        audio.playFilterClick()
                                        onOpenRecipeShareSheet()
                                    }
                                )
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
                        }
                    }

                    easelAndStrip(Modifier.fillMaxWidth().weight(1f))
                }

                Box(
                    modifier = Modifier
                        .width(twoColumnConsoleW)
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
            Box(modifier = Modifier.fillMaxSize()) {
                // Optical enlarger lamp sits strictly BEHIND the top bar, photograph, and console
                AndroidStudioTopLightOverlay(
                    isGallerySpotlight = false,
                    paperTone = params.paperTone
                )
                Column(modifier = Modifier.fillMaxSize()) {
                    // 1. Quiet single-row transparent top bar (replaces bulky hanging enlarger head)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(42.dp)
                            .padding(horizontal = 16.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = tr("‹ 相机"),
                            color = Color(0xFFEAE5DC).copy(alpha = 0.90f),
                            fontSize = 12.5.sp,
                            fontWeight = FontWeight.Medium,
                            modifier = Modifier.clickable {
                                audio.playFilterClick()
                                onBackToCamera()
                            }
                        )
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(14.dp)
                        ) {
                            Text(
                                text = tr("配方"),
                                color = Color(0xFFEAE5DC).copy(alpha = 0.85f),
                                fontSize = 11.5.sp,
                                fontWeight = FontWeight.Medium,
                                modifier = Modifier.clickable {
                                    audio.playFilterClick()
                                    onOpenRecipeShareSheet()
                                }
                            )
                            Text(
                                text = "+ ${tr("导入")}",
                                color = Color(0xFFEAE5DC).copy(alpha = 0.90f),
                                fontSize = 12.5.sp,
                                fontWeight = FontWeight.Medium,
                                modifier = Modifier.clickable {
                                    audio.playFilterClick()
                                    onPickFromGallery()
                                }
                            )
                        }
                    }
                    easelAndStrip(Modifier.fillMaxWidth().weight(1f))
                    controlBench(false)
                }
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
                            text = trf("暗房配方 · R%@", slotIdx),
                            color = Color.White,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold,
                            letterSpacing = 0.8.sp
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
                                text = "${resolvedStockTitle(saved.recipeId, saved.recipeName)} · ${tr(saved.params.colorFilter.labelZh)}",
                                color = Color.White,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Bold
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
                                .widthIn(min = 78.dp)
                                .heightIn(min = 40.dp)
                                .sculptedKeyBackground(cornerRadius = 9.dp)
                                .clip(RoundedCornerShape(9.dp))
                                .clickable {
                                    onMemorySlotClear(slotIdx)
                                    inspectingMemorySlot = null
                                }
                                .padding(horizontal = 10.dp, vertical = 4.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = tr("清空"),
                                color = PlataMaterialColors.DimEngraving,
                                fontSize = 12.sp,
                                maxLines = 1,
                                softWrap = false
                            )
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
                            text = "$stockDisplayName · ${tr(params.colorFilter.labelZh)} · ${tr(params.paperTone.labelZh)}",
                            color = Color.White,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Bold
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

    if (showRecipeSlotsConfigurator) {
        val cardRows = remember(darkroomToningCards) { darkroomToningCards.chunked(2) }
        val pinCard by rememberUpdatedState(onPinToningCardToSlot)
        DisposableEffect(Unit) {
            onDispose {
                draggingToningCard = null
                hoveredQuickSlot = null
                assigningQuickSlot = null
                renamingToningCardId = null
                quickSlotBounds.clear()
            }
        }
        Box(
            modifier = Modifier
                .fillMaxSize()
                .onGloballyPositioned { coords ->
                    sheetRootOrigin = coords.boundsInRoot().topLeft
                }
                .background(Color.Black.copy(alpha = 0.78f))
                .clickable { showRecipeSlotsConfigurator = false },
            contentAlignment = Alignment.BottomCenter
        ) {
            ToningCardPanel {
                // Anodized Darkroom Header Bar with slotted screws + Save Current Toning CTA
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(52.dp)
                        .anodizedDeckBackground(topHairline = false)
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(7.dp)
                ) {
                    MachinedSlottedScrew(diameter = 9.dp, angleDegrees = -28f)
                    CrimsonPilotDot(size = 6.5.dp, glow = activeToningCardId != null)
                    Text(
                        text = "Ag47 · ${tr("暗房调色卡")}",
                        color = Color.White,
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.SansSerif,
                        letterSpacing = (-0.3).sp,
                        maxLines = 1
                    )
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(99.dp))
                            .background(Color.White.copy(alpha = 0.09f))
                            .padding(horizontal = 6.5.dp, vertical = 2.dp)
                    ) {
                        Text(
                            text = trf("%d 张", darkroomToningCards.size),
                            color = PlataMaterialColors.SatinSilverLight,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                    Spacer(modifier = Modifier.weight(1f))
                    Row(
                        modifier = Modifier
                            .height(29.dp)
                            .clip(RoundedCornerShape(7.dp))
                            .background(if (hasProAccess) PlataColors.MechanicalRed else Color(0xFF2E2F34))
                            .border(0.7.dp, Color.White.copy(alpha = 0.20f), RoundedCornerShape(7.dp))
                            .clickable {
                                audio.playFilterClick()
                                if (hasProAccess) {
                                    renamingToningCardId = null
                                    if (!showInlineSaveToningCard) {
                                        recipeNameInput = "${params.baseRecipeName} LAB"
                                    }
                                    showInlineSaveToningCard = !showInlineSaveToningCard
                                } else {
                                    showRecipeSlotsConfigurator = false
                                    onRequireCustomRecipePro()
                                }
                            }
                            .padding(horizontal = 9.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Text(
                            text = "+ ${tr("存当前调色")}",
                            color = Color.White,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1
                        )
                        if (!hasProAccess) {
                            Ag47ProMicroBadge(compact = true)
                        }
                    }
                    Box(
                        modifier = Modifier
                            .size(28.dp)
                            .clip(CircleShape)
                            .background(Color.White.copy(alpha = 0.08f))
                            .clickable { showRecipeSlotsConfigurator = false },
                        contentAlignment = Alignment.Center
                    ) {
                        Text("✕", color = PlataMaterialColors.SatinSilverLight, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                    }
                    MachinedSlottedScrew(diameter = 9.dp, angleDegrees = 40f)
                }

                // Inline Save Current Toning Card tray
                if (showInlineSaveToningCard) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(Color(0xFF16171B))
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        OutlinedTextField(
                            value = recipeNameInput,
                            onValueChange = { if (it.length <= 16) recipeNameInput = it },
                            singleLine = true,
                            placeholder = { Text(tr("输入调色卡名称..."), color = PlataMaterialColors.DimEngraving, fontSize = 12.sp) },
                            colors = OutlinedTextFieldDefaults.colors(
                                focusedBorderColor = PlataColors.BrushedSilver,
                                unfocusedBorderColor = PlataColors.EtchedLine,
                                focusedTextColor = Color.White,
                                unfocusedTextColor = Color.White
                            ),
                            modifier = Modifier.weight(1f)
                        )
                        Box(
                            modifier = Modifier
                                .height(42.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(PlataColors.MechanicalRed)
                                .clickable {
                                    audio.playFilmLoad()
                                    onSaveCustomRecipe(recipeNameInput)
                                    showInlineSaveToningCard = false
                                }
                                .padding(horizontal = 14.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(tr("存入"), color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                        }
                    }
                }

                // Inline Rename Bar for any existing toning card
                val targetRenameId = renamingToningCardId
                if (targetRenameId != null) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .background(Color(0xFF16171B))
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        OutlinedTextField(
                            value = renameToningInput,
                            onValueChange = { if (it.length <= 18 || it.length < renameToningInput.length) renameToningInput = it },
                            singleLine = true,
                            placeholder = { Text(tr("输入新名称..."), color = PlataMaterialColors.DimEngraving, fontSize = 12.sp) },
                            colors = OutlinedTextFieldDefaults.colors(
                                focusedBorderColor = PlataColors.BrushedSilver,
                                unfocusedBorderColor = PlataColors.EtchedLine,
                                focusedTextColor = Color.White,
                                unfocusedTextColor = Color.White
                            ),
                            modifier = Modifier.weight(1f)
                        )
                        Box(
                            modifier = Modifier
                                .height(42.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(PlataColors.MechanicalRed)
                                .clickable {
                                    audio.playDetentTick()
                                    onRenameCustomRecipe(targetRenameId, renameToningInput)
                                    renamingToningCardId = null
                                }
                                .padding(horizontal = 12.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(tr("改名"), color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                        }
                        Box(
                            modifier = Modifier
                                .size(30.dp)
                                .clip(CircleShape)
                                .background(Color.White.copy(alpha = 0.08f))
                                .clickable { renamingToningCardId = null },
                            contentAlignment = Alignment.Center
                        ) {
                            Text("✕", color = PlataMaterialColors.SatinSilverLight, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                        }
                    }
                }

                // Pinned Quick Slots Bar (R1 / R2 / R3 — drag any card onto these 3 drop windows, OR tap to assign)
                ToningSlotBar {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = tr("暗房快捷位"),
                            color = PlataMaterialColors.SatinSilverLight,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold
                        )
                        val hintText = when {
                            hoveredQuickSlot != null -> trf("· 松手即放入快捷位 R%d", hoveredQuickSlot!!)
                            draggingToningCard != null -> tr("· 拖入上方 R1–R3 任意窗口松手")
                            assigningQuickSlot != null -> trf("· 点下方卡片指定到 R%d", assigningQuickSlot!!)
                            else -> tr("· 长按卡片拖入 R1–R3 窗口，或点槽位替换")
                        }
                        Text(
                            text = hintText,
                            color = when {
                                hoveredQuickSlot != null || assigningQuickSlot != null -> PlataColors.MechanicalRedGlow
                                draggingToningCard != null -> Color(0xFFE2C894)
                                else -> PlataMaterialColors.DimEngraving
                            },
                            fontSize = 10.sp,
                            fontWeight = if (hoveredQuickSlot != null || assigningQuickSlot != null) FontWeight.SemiBold else FontWeight.Normal,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(7.dp)
                    ) {
                        (1..3).forEach { slot ->
                            val pinned = pinnedCardForSlot(slot)
                            val isAssigning = assigningQuickSlot == slot
                            val isHovered = hoveredQuickSlot == slot
                            val isDragReady = draggingToningCard != null
                            Row(
                                modifier = Modifier
                                    .weight(1f)
                                    .height(34.dp)
                                    .onGloballyPositioned { coords ->
                                        quickSlotBounds[slot] = coords.boundsInRoot()
                                    }
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(
                                        when {
                                            isHovered -> PlataColors.MechanicalRed.copy(alpha = 0.42f)
                                            isAssigning -> PlataColors.MechanicalRed.copy(alpha = 0.24f)
                                            else -> Color(0xFF1D1E22)
                                        }
                                    )
                                    .border(
                                        width = if (isHovered || isAssigning) 1.35.dp else if (isDragReady) 1.0.dp else 0.7.dp,
                                        color = when {
                                            isHovered || isAssigning -> PlataColors.MechanicalRed
                                            isDragReady -> Color(0xFFE2C894).copy(alpha = 0.55f)
                                            else -> Color.White.copy(alpha = if (pinned != null) 0.14f else 0.07f)
                                        },
                                        shape = RoundedCornerShape(8.dp)
                                    )
                                    .clickable {
                                        audio.playDetentTick()
                                        assigningQuickSlot = if (isAssigning) null else slot
                                    }
                                    .padding(horizontal = 8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                if (isAssigning || isHovered) {
                                    CrimsonPilotDot(size = 5.dp, glow = isHovered)
                                }
                                Text(
                                    text = "R$slot",
                                    color = if (isAssigning || isHovered) Color.White else PlataColors.MechanicalRedGlow,
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Black,
                                    fontFamily = FontFamily.Monospace
                                )
                                Text(
                                    text = pinned?.displayNameZh ?: tr("空位"),
                                    color = if (pinned != null) Color.White else PlataMaterialColors.DimEngraving,
                                    fontSize = 9.5.sp,
                                    fontWeight = if (pinned != null) FontWeight.SemiBold else FontWeight.Normal,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier.weight(1f)
                                )
                            }
                        }
                    }
                }
                Spacer(modifier = Modifier.height(6.dp))

                // 2-Column Tactile Darkroom Toning Index Cards Grid
                if (darkroomToningCards.isEmpty()) {
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .padding(horizontal = 32.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.Center
                    ) {
                        Box(
                            modifier = Modifier
                                .width(148.dp)
                                .height(84.dp)
                                .clip(RoundedCornerShape(12.dp))
                                .background(Color(0xFF1A1B1F))
                                .border(0.8.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(12.dp))
                                .padding(12.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                TonalZoneStrip(params = params, modifier = Modifier.fillMaxWidth())
                                Text(
                                    text = "Ag47 · TONING INDEX",
                                    color = PlataMaterialColors.DimEngraving,
                                    fontSize = 8.5.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace
                                )
                            }
                        }
                        Spacer(modifier = Modifier.height(12.dp))
                        Text(tr("暂无已存暗房调色卡"), color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                        Spacer(modifier = Modifier.height(6.dp))
                        Text(
                            text = tr("在暗房调好参数后点右上角「+ 存当前调色」即可收藏，或扫码导入好友分享卡"),
                            color = PlataMaterialColors.DimEngraving,
                            fontSize = 11.5.sp,
                            textAlign = TextAlign.Center
                        )
                    }
                } else {
                    LazyColumn(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .padding(horizontal = 14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        items(cardRows, key = { it.first().id }) { pair ->
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(10.dp)
                            ) {
                                pair.forEach { card ->
                                    val isActive = activeToningCardId == card.id
                                    val isDraggingThis = draggingToningCard?.id == card.id
                                    val pinnedSlotNum = pinnedSlotForCard(card.id)
                                    val isAssignMode = assigningQuickSlot != null
                                    val cardParams = remember(card) { DarkroomParams.fromRecipe(card, activeFilter = card.defaultFilter) }
                                    var cardOriginRoot by remember(card.id) { mutableStateOf(Offset.Zero) }
                                    var localDragRoot by remember(card.id) { mutableStateOf(Offset.Zero) }
                                    val (toneBg, toneFg, toneBorder) = when (card.paperTone) {
                                        PaperTone.SILVER -> Triple(Color.White.copy(alpha = 0.08f), Color(0xFFDBDBDB), Color.White.copy(alpha = 0.16f))
                                        PaperTone.SELENIUM -> Triple(Color(0x387A8FB8), Color(0xFFCCDCFA), Color(0x6B94ABDB))
                                        PaperTone.WARM -> Triple(Color(0x38C7A370), Color(0xFFF5DEB2), Color(0x6BDBA880))
                                    }
                                    val inferredId = com.plata.darkroom.data.PlataRecipePayload.inferBaseStockId(cardParams)
                                    val baseCode = BuiltInFilms.ALL.firstOrNull { it.id == inferredId }?.name ?: "ISO ${card.iso}"
                                    val filterTag = if (card.defaultFilter == OpticalColorFilter.OFF) "UV" else card.defaultFilter.code
                                    val readout = String.format(
                                        Locale.US,
                                        "H%+.1f S%+.1f G%+.1f GR%+.1f",
                                        card.highlights,
                                        card.shadows,
                                        card.grade,
                                        card.grain
                                    )

                                    Column(
                                        modifier = Modifier
                                            .weight(1f)
                                            .onGloballyPositioned { coords ->
                                                cardOriginRoot = coords.boundsInRoot().topLeft
                                            }
                                            .alpha(if (isDraggingThis) 0.30f else 1f)
                                            .clip(RoundedCornerShape(11.dp))
                                            .background(
                                                Brush.verticalGradient(
                                                    listOf(
                                                        Color(if (isActive) 0xFF25262B else 0xFF1D1E22),
                                                        Color(if (isActive) 0xFF1B1C20 else 0xFF16171A)
                                                    )
                                                )
                                            )
                                            .border(
                                                width = if (isActive) 1.15.dp else 0.7.dp,
                                                color = if (isActive) PlataColors.MechanicalRed.copy(alpha = 0.85f) else Color.White.copy(alpha = if (isAssignMode) 0.24f else 0.11f),
                                                shape = RoundedCornerShape(11.dp)
                                            )
                                            .pointerInput(card) {
                                                detectDragGesturesAfterLongPress(
                                                    onDragStart = { localOffset ->
                                                        val rootPos = cardOriginRoot + localOffset
                                                        localDragRoot = rootPos
                                                        audio.playSwitchSnap()
                                                        draggingToningCard = card
                                                        dragToningRoot = rootPos
                                                        hoveredQuickSlot = (1..3).firstOrNull { slot ->
                                                            quickSlotBounds[slot]?.inflate(24f)?.contains(rootPos) == true
                                                        }
                                                    },
                                                    onDrag = { change, dragAmount ->
                                                        change.consume()
                                                        localDragRoot += dragAmount
                                                        dragToningRoot = localDragRoot
                                                        val hit = (1..3).firstOrNull { slot ->
                                                            quickSlotBounds[slot]?.inflate(24f)?.contains(localDragRoot) == true
                                                        }
                                                        if (hit != hoveredQuickSlot) {
                                                            hoveredQuickSlot = hit
                                                            if (hit != null) audio.playDetentTick()
                                                        }
                                                    },
                                                    onDragEnd = {
                                                        val dropped = draggingToningCard
                                                        val slot = hoveredQuickSlot
                                                        draggingToningCard = null
                                                        hoveredQuickSlot = null
                                                        if (dropped != null && slot != null) {
                                                            audio.playFilmLoad()
                                                            pinCard(dropped.id, slot)
                                                            assigningQuickSlot = null
                                                        }
                                                    },
                                                    onDragCancel = {
                                                        draggingToningCard = null
                                                        hoveredQuickSlot = null
                                                    }
                                                )
                                            }
                                            .clickable {
                                                val targetSlot = assigningQuickSlot
                                                if (targetSlot != null) {
                                                    audio.playDetentTick()
                                                    onPinToningCardToSlot(card.id, targetSlot)
                                                    assigningQuickSlot = null
                                                } else {
                                                    audio.playFilmLoad()
                                                    onApplyToningCard(card)
                                                    showRecipeSlotsConfigurator = false
                                                }
                                            }
                                            .padding(10.dp),
                                        verticalArrangement = Arrangement.spacedBy(8.dp)
                                    ) {
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                                        ) {
                                            if (isActive) {
                                                CrimsonPilotDot(size = 5.5.dp)
                                            }
                                            Text(
                                                text = card.displayNameZh,
                                                color = Color.White,
                                                fontSize = 11.2.sp,
                                                fontWeight = FontWeight.Bold,
                                                fontFamily = FontFamily.Monospace,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis,
                                                modifier = Modifier.weight(1f)
                                            )
                                            if (pinnedSlotNum != null) {
                                                Box(
                                                    modifier = Modifier
                                                        .heightIn(min = 19.dp)
                                                        .clip(RoundedCornerShape(99.dp))
                                                        .background(PlataColors.MechanicalRed.copy(alpha = 0.88f))
                                                        .border(0.6.dp, Color.White.copy(alpha = 0.24f), RoundedCornerShape(99.dp))
                                                        .clickable {
                                                            audio.playDetentTick()
                                                            onToggleQuickPinToningCard(card.id, pinnedSlotNum)
                                                        }
                                                        .padding(horizontal = 5.5.dp, vertical = 2.dp),
                                                    contentAlignment = Alignment.Center
                                                ) {
                                                    Text(
                                                        text = "R$pinnedSlotNum",
                                                        color = Color.White,
                                                        fontSize = 8.5.sp,
                                                        fontWeight = FontWeight.Bold,
                                                        fontFamily = FontFamily.Monospace
                                                    )
                                                }
                                            }
                                            Box(
                                                modifier = Modifier
                                                    .size(19.dp)
                                                    .clip(CircleShape)
                                                    .background(Color.White.copy(alpha = 0.06f))
                                                    .clickable {
                                                        audio.playDetentTick()
                                                        showInlineSaveToningCard = false
                                                        renamingToningCardId = card.id
                                                        renameToningInput = card.displayNameZh
                                                    },
                                                contentAlignment = Alignment.Center
                                            ) {
                                                Text("✎", color = PlataMaterialColors.SatinSilverLight.copy(alpha = 0.80f), fontSize = 9.sp)
                                            }
                                            Box(
                                                modifier = Modifier
                                                    .size(19.dp)
                                                    .clip(CircleShape)
                                                    .background(Color.White.copy(alpha = 0.06f))
                                                    .clickable {
                                                        audio.playFilterClick()
                                                        if (renamingToningCardId == card.id) renamingToningCardId = null
                                                        onDeleteCustomRecipe(card.id)
                                                    },
                                                contentAlignment = Alignment.Center
                                            ) {
                                                Text("✕", color = PlataMaterialColors.DimEngraving, fontSize = 8.2.sp, fontWeight = FontWeight.Bold)
                                            }
                                        }

                                        TonalZoneStrip(params = cardParams, modifier = Modifier.fillMaxWidth().height(12.dp))

                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.SpaceBetween
                                        ) {
                                            Box(
                                                modifier = Modifier
                                                    .clip(RoundedCornerShape(99.dp))
                                                    .background(toneBg)
                                                    .border(0.6.dp, toneBorder, RoundedCornerShape(99.dp))
                                                    .padding(horizontal = 6.dp, vertical = 2.dp)
                                            ) {
                                                Text(
                                                    text = tr(card.paperTone.labelZh),
                                                    color = toneFg,
                                                    fontSize = 9.sp,
                                                    fontWeight = FontWeight.Bold,
                                                    maxLines = 1
                                                )
                                            }
                                            Text(
                                                text = "$baseCode · $filterTag",
                                                color = PlataMaterialColors.DimEngraving,
                                                fontSize = 8.5.sp,
                                                fontFamily = FontFamily.Monospace,
                                                maxLines = 1,
                                                overflow = TextOverflow.Ellipsis
                                            )
                                        }

                                        Text(
                                            text = readout,
                                            color = if (isActive) PlataMaterialColors.SatinSilverLight else PlataMaterialColors.DimEngraving,
                                            fontSize = 8.5.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            fontFamily = FontFamily.Monospace,
                                            maxLines = 1
                                        )
                                    }
                                }
                                if (pair.size == 1) {
                                    Spacer(modifier = Modifier.weight(1f))
                                }
                            }
                        }
                        item { Spacer(modifier = Modifier.height(10.dp)) }
                    }
                }

                // Bottom Pinned Utility Bar: Reset | Scan Import (FREE) | Share Card (Ag+)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .anodizedDeckBackground(topHairline = true)
                        .padding(horizontal = 14.dp, vertical = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .height(40.dp)
                            .sculptedKeyBackground(cornerRadius = 9.dp)
                            .clip(RoundedCornerShape(9.dp))
                            .clickable {
                                audio.playSwitchSnap()
                                onResetDarkroomSliders()
                                showRecipeSlotsConfigurator = false
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(tr("复位参数"), color = PlataMaterialColors.SatinSilverLight, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                    }

                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .height(40.dp)
                            .sculptedKeyBackground(cornerRadius = 9.dp)
                            .clip(RoundedCornerShape(9.dp))
                            .clickable {
                                audio.playFilterClick()
                                showRecipeSlotsConfigurator = false
                                onOpenRecipeImportSheet()
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Text(tr("扫码导入"), color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                    }

                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .height(40.dp)
                            .sculptedKeyBackground(cornerRadius = 9.dp)
                            .clip(RoundedCornerShape(9.dp))
                            .clickable {
                                audio.playFilterClick()
                                showRecipeSlotsConfigurator = false
                                onOpenRecipeShareSheet()
                            }
                            .padding(horizontal = 6.dp),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(tr("分享卡"), color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
                        if (!hasProAccess) {
                            Spacer(modifier = Modifier.width(4.dp))
                            Ag47ProMicroBadge(compact = true)
                        }
                    }
                }
            }

            // Floating Ghost Card while dragging into R1 / R2 / R3 drop windows
            val dragged = draggingToningCard
            if (dragged != null) {
                val draggedParams = remember(dragged) { DarkroomParams.fromRecipe(dragged, activeFilter = dragged.defaultFilter) }
                Column(
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .offset {
                            val position = dragToningRoot - sheetRootOrigin
                            IntOffset((position.x - 78.dp.toPx()).roundToInt(), (position.y - 54.dp.toPx()).roundToInt())
                        }
                        .zIndex(99f)
                        .width(156.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(Color(0xF226272B))
                        .border(
                            width = 1.2.dp,
                            color = if (hoveredQuickSlot != null) PlataColors.MechanicalRed else Color.White.copy(alpha = 0.34f),
                            shape = RoundedCornerShape(10.dp)
                        )
                        .padding(horizontal = 10.dp, vertical = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                        CrimsonPilotDot(size = 5.5.dp, glow = hoveredQuickSlot != null)
                        Text(
                            text = dragged.displayNameZh,
                            color = Color.White,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    TonalZoneStrip(params = draggedParams, modifier = Modifier.fillMaxWidth())
                }
            }
        }
    }

    if (showSaveRecipeDialog) {
        AlertDialog(
            onDismissRequest = { showSaveRecipeDialog = false },
            containerColor = PlataColors.ChassisPanel,
            title = { Text(tr("存入暗房调色卡"), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(
                        text = tr("仅存暗房 · 一键复用反差、颗粒与相纸调色，不混入胶卷柜台"),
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
                    Text(tr("存入暗房调色卡"), color = PlataColors.MechanicalRedGlow, fontWeight = FontWeight.Bold)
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
                    Text(tr("高清成片已写入系统相册（Pictures/Ag47）。"), color = PlataColors.TextPrimary, fontSize = 13.sp)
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

@Composable
private fun ToningCardPanel(content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .fillMaxHeight(0.86f)
            .clip(RoundedCornerShape(topStart = 18.dp, topEnd = 18.dp))
            .background(Color(0xFF111111))
            .border(1.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(topStart = 18.dp, topEnd = 18.dp))
            .clickable(enabled = false) {},
        content = content
    )
}

@Composable
private fun ToningSlotBar(content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(Color(0xFF141518))
            .padding(horizontal = 14.dp, vertical = 9.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
        content = content
    )
}
