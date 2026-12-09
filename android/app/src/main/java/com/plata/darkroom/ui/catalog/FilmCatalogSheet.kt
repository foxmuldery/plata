package com.plata.darkroom.ui.catalog

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import com.plata.darkroom.R
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.components.CrimsonPilotDot
import com.plata.darkroom.ui.components.FilmBoxArtCard
import com.plata.darkroom.ui.components.FilmBoxThumbnailCache
import com.plata.darkroom.ui.components.MachinedSlottedScrew
import com.plata.darkroom.ui.components.PlataGLViewport
import com.plata.darkroom.ui.components.TonalZoneStrip
import com.plata.darkroom.ui.components.anodizedDeckBackground
import com.plata.darkroom.ui.components.sculptedKeyBackground
import com.plata.darkroom.ui.components.studioBoxDrawableFor
import com.plata.darkroom.ui.theme.PlataColors
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.roundToInt

private enum class CabinetFilter(val labelKey: String) {
    ALL("全部"),
    FINE("低感细粒"),
    STREET("经典街拍"),
    HIGH_ISO("暗光电影"),
    CUSTOM("我的配方");

    fun matches(recipe: FilmRecipe): Boolean = when (this) {
        ALL -> true
        FINE -> !recipe.isCustom && recipe.iso <= 125
        STREET -> !recipe.isCustom && recipe.iso in 126..400
        HIGH_ISO -> !recipe.isCustom && recipe.iso > 400
        CUSTOM -> recipe.isCustom
    }
}

private enum class CabinetSort(val labelKey: String) {
    DEFAULT("默认"),
    ISO_ASC("ISO ↑"),
    ISO_DESC("ISO ↓"),
    GRAIN_DESC("颗粒 ↓");

    fun next(): CabinetSort {
        val all = entries
        return all[(ordinal + 1) % all.size]
    }
}

private enum class CatalogSceneMode(val labelZh: String) {
    DAYLIGHT("日景"),
    NIGHT("夜景"),
    MY_SHOT("底片")
}

private enum class CatalogBaselineMode(val labelZh: String) {
    NEUTRAL("中性灰"),
    BARE_LENS("无滤镜"),
    COLOR_RAW("彩色原图");

    fun next(): CatalogBaselineMode {
        val all = entries
        return all[(ordinal + 1) % all.size]
    }
}

private class HorizontalSplitShape(private val fraction: Float) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val w = (size.width * fraction.coerceIn(0f, 1f))
        return Outline.Rectangle(Rect(0f, 0f, w, size.height))
    }
}

/**
 * Ag47 v2.9.0 Skeuomorphic 35mm Smoked-Walnut & Gunmetal Film Cabinet.
 * - Top museum recessed live OpenGL A/B comparison lightbox (Portrait + Scenery master photo)
 * - Slim gunmetal cabinet lip filter & sort utility rail
 * - 4 film boxes per smoked-walnut shelf row with warm museum spotlights & riveted steel nameplates
 * - Async pre-decoded box thumbnail cache for silky 60fps scrolling
 * - Drag-to-Load onto the bottom magnetic crimson load bay
 * - Tap any box to inspect full Film Datasheet Card with right-side crimson Load button
 */
@Composable
fun FilmCatalogSheet(
    recipes: List<FilmRecipe>,
    currentLoadedRecipe: FilmRecipe,
    activeFilter: OpticalColorFilter,
    samplePhoto: Bitmap?,
    userLatestPhoto: Bitmap?,
    maxAutoGain: Float,
    audio: PlataAudioHaptics,
    defaultToUserPhoto: Boolean = false,
    onSelectRecipe: (FilmRecipe) -> Unit,
    onSelectFilter: ((OpticalColorFilter) -> Unit)? = null,
    onOpenFilterCatalog: (() -> Unit)? = null,
    onDeleteCustomRecipe: (String) -> Unit,
    onOpenRecipeImport: () -> Unit,
    onDismiss: () -> Unit
) {
    BackHandler { onDismiss() }

    val appContext = LocalContext.current.applicationContext
    val density = LocalDensity.current

    val nightSamplePhoto = remember(appContext) {
        runCatching {
            val opts = BitmapFactory.Options().apply { inSampleSize = 1 }
            BitmapFactory.decodeResource(appContext.resources, R.drawable.sample_night_reference, opts)
        }.getOrNull() ?: samplePhoto
    }

    // Pre-warm all box art thumbnails on background IO thread for 60fps shelf scrolling
    LaunchedEffect(recipes) {
        withContext(Dispatchers.IO) {
            recipes.forEach { r ->
                FilmBoxThumbnailCache.decodeSync(appContext, studioBoxDrawableFor(r), 220)
            }
        }
    }

    var candidateId by remember { mutableStateOf(currentLoadedRecipe.id) }
    var candidateFilter by remember { mutableStateOf(activeFilter) }
    var mountedFilter by remember { mutableStateOf(activeFilter) }
    var didUserOverrideFilter by remember { mutableStateOf(false) }
    var inspectedRecipeId by remember { mutableStateOf<String?>(null) }
    var activeCategory by remember { mutableStateOf(CabinetFilter.ALL) }
    var activeSort by remember { mutableStateOf(CabinetSort.DEFAULT) }
    var isDatasheetMode by remember { mutableStateOf(false) }
    var sceneMode by remember {
        mutableStateOf(
            when {
                defaultToUserPhoto && userLatestPhoto != null -> CatalogSceneMode.MY_SHOT
                activeFilter.prefersNightSample -> CatalogSceneMode.NIGHT
                else -> CatalogSceneMode.DAYLIGHT
            }
        )
    }
    var baselineMode by remember { mutableStateOf(CatalogBaselineMode.NEUTRAL) }
    var splitRatio by remember { mutableFloatStateOf(0.50f) }
    var didHitCenter by remember { mutableStateOf(true) }
    var stageWidthPx by remember { mutableFloatStateOf(600f) }

    // Drag-to-Load state (in root window coordinates)
    var draggingRecipe by remember { mutableStateOf<FilmRecipe?>(null) }
    var dragFingerRoot by remember { mutableStateOf(Offset.Zero) }
    var dropBayBounds by remember { mutableStateOf(Rect.Zero) }
    var isHoveringDropBay by remember { mutableStateOf(false) }

    val filteredRecipes = remember(recipes, activeCategory, activeSort) {
        val base = recipes.filter { activeCategory.matches(it) }
        when (activeSort) {
            CabinetSort.DEFAULT -> base
            CabinetSort.ISO_ASC -> base.sortedBy { it.iso }
            CabinetSort.ISO_DESC -> base.sortedByDescending { it.iso }
            CabinetSort.GRAIN_DESC -> base.sortedByDescending { it.grainStrength }
        }
    }
    val shelfRows = remember(filteredRecipes) { filteredRecipes.chunked(4) }

    val candidate = recipes.firstOrNull { it.id == candidateId } ?: currentLoadedRecipe
    val inspectedRecipe = inspectedRecipeId?.let { id -> recipes.firstOrNull { it.id == id } }
    val availableScenes = if (userLatestPhoto != null) {
        listOf(CatalogSceneMode.DAYLIGHT, CatalogSceneMode.NIGHT, CatalogSceneMode.MY_SHOT)
    } else {
        listOf(CatalogSceneMode.DAYLIGHT, CatalogSceneMode.NIGHT)
    }
    val previewBmp = when (sceneMode) {
        CatalogSceneMode.DAYLIGHT -> samplePhoto
        CatalogSceneMode.NIGHT -> nightSamplePhoto ?: samplePhoto
        CatalogSceneMode.MY_SHOT -> userLatestPhoto ?: samplePhoto
    }

    val leftParams = DarkroomParams.fromRecipe(
        recipe = candidate,
        activeFilter = candidateFilter,
        grainSeed = 23.7f,
        maxAutoGain = maxAutoGain
    )
    val rightParams = when (baselineMode) {
        CatalogBaselineMode.NEUTRAL -> DarkroomParams.NEUTRAL_DIGITAL_REFERENCE.copy(maxAutoGain = maxAutoGain)
        CatalogBaselineMode.BARE_LENS -> DarkroomParams.fromRecipe(
            recipe = candidate,
            activeFilter = OpticalColorFilter.OFF,
            grainSeed = 23.7f,
            maxAutoGain = maxAutoGain
        )
        CatalogBaselineMode.COLOR_RAW -> leftParams.copy(showOriginal = true)
    }

    val selectCandidateFilter: (OpticalColorFilter) -> Unit = { chosen ->
        audio.playFilterClick()
        candidateFilter = chosen
        didUserOverrideFilter = true
        if (sceneMode != CatalogSceneMode.MY_SHOT) {
            if (chosen.prefersNightSample && sceneMode == CatalogSceneMode.DAYLIGHT) {
                sceneMode = CatalogSceneMode.NIGHT
            } else if (!chosen.prefersNightSample && chosen != OpticalColorFilter.OFF && sceneMode == CatalogSceneMode.NIGHT) {
                sceneMode = CatalogSceneMode.DAYLIGHT
            }
        }
    }

    val comparisonStage: @Composable (Modifier) -> Unit = { stageMod ->
        Row(
            modifier = stageMod,
            horizontalArrangement = Arrangement.spacedBy(5.dp)
        ) {
            // Left Identical Vertical Portrait: Selected Film Emulsion (Zero Wipe Required!)
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(8.dp))
                    .background(Color.Black)
                    .border(0.9.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(8.dp))
            ) {
                PlataGLViewport(
                    bitmap = previewBmp,
                    params = leftParams,
                    useExternalCamera = false,
                    modifier = Modifier.fillMaxSize()
                )
                Row(
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .padding(7.dp)
                        .clip(RoundedCornerShape(5.dp))
                        .background(Color.Black.copy(alpha = 0.76f))
                        .border(0.7.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(5.dp))
                        .padding(horizontal = 7.dp, vertical = 3.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.5.dp)
                ) {
                    Box(modifier = Modifier.size(5.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                    Text(
                        text = if (candidateFilter == OpticalColorFilter.OFF) candidate.name else "${candidate.name} · ${candidateFilter.code}",
                        color = Color.White,
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }
            }

            // Right Identical Vertical Portrait: Neutral / Bare Lens / Original Color Reference
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(8.dp))
                    .background(Color.Black)
                    .border(0.8.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(8.dp))
            ) {
                PlataGLViewport(
                    bitmap = previewBmp,
                    params = rightParams,
                    useExternalCamera = false,
                    modifier = Modifier.fillMaxSize()
                )
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(7.dp)
                        .clip(RoundedCornerShape(5.dp))
                        .background(Color.Black.copy(alpha = 0.76f))
                        .border(0.7.dp, Color.White.copy(alpha = 0.20f), RoundedCornerShape(5.dp))
                        .clickable {
                            audio.playSwitchSnap()
                            baselineMode = baselineMode.next()
                        }
                        .padding(horizontal = 7.dp, vertical = 3.dp)
                ) {
                    Text(
                        text = tr(baselineMode.labelZh),
                        color = PlataColors.BrushedSilver,
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                }

                Box(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(7.dp)
                        .clip(RoundedCornerShape(5.dp))
                        .background(Color.Black.copy(alpha = 0.76f))
                        .border(0.7.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(5.dp))
                        .clickable {
                            audio.playSwitchSnap()
                            val idx = availableScenes.indexOf(sceneMode).coerceAtLeast(0)
                            sceneMode = availableScenes[(idx + 1) % availableScenes.size]
                        }
                        .padding(horizontal = 6.dp, vertical = 3.dp)
                ) {
                    Text(
                        text = "${tr(sceneMode.labelZh)} ⇄",
                        color = PlataColors.BrushedSilver,
                        fontSize = 8.8.sp
                    )
                }
            }
        }
    }

    val cabinetUtilityRail: @Composable () -> Unit = {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(
                    Brush.verticalGradient(
                        listOf(Color(0xFF202227), Color(0xFF15161A))
                    )
                )
                .border(0.6.dp, Color.White.copy(alpha = 0.08f))
                .padding(horizontal = 12.dp, vertical = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                CabinetFilter.entries.forEach { cat ->
                    val isSel = activeCategory == cat
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .background(if (isSel) Color(0xFF2D3037) else Color(0xFF101114))
                            .border(
                                width = if (isSel) 0.9.dp else 0.6.dp,
                                color = if (isSel) PlataColors.BrushedSilver.copy(alpha = 0.55f) else Color.White.copy(alpha = 0.10f),
                                shape = RoundedCornerShape(6.dp)
                            )
                            .clickable {
                                audio.playFilterClick()
                                activeCategory = cat
                            }
                            .padding(horizontal = 8.dp, vertical = 5.dp)
                    ) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            if (isSel) {
                                Box(
                                    modifier = Modifier
                                        .size(4.dp)
                                        .clip(CircleShape)
                                        .background(PlataColors.MechanicalRed)
                                )
                            }
                            Text(
                                text = tr(cat.labelKey),
                                color = if (isSel) Color.White else PlataColors.TextSecondary,
                                fontSize = 10.sp,
                                fontWeight = if (isSel) FontWeight.SemiBold else FontWeight.Normal,
                                maxLines = 1
                            )
                        }
                    }
                }
            }

            // Compact Sort Cycle Chip
            Box(
                modifier = Modifier
                    .clip(RoundedCornerShape(6.dp))
                    .background(Color(0xFF1C1E23))
                    .border(0.8.dp, Color.White.copy(alpha = 0.18f), RoundedCornerShape(6.dp))
                    .clickable {
                        audio.playSwitchSnap()
                        activeSort = activeSort.next()
                    }
                    .padding(horizontal = 7.dp, vertical = 5.dp)
            ) {
                Text(
                    text = "⇅ ${tr(activeSort.labelKey)}",
                    color = PlataColors.BrushedSilver,
                    fontSize = 9.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1
                )
            }

            // Display Mode Switch: Cabinet (柜台) vs Rich Datasheet List (数据)
            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(6.dp))
                    .background(Color(0xFF0E0F12))
                    .border(0.7.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(6.dp))
                    .padding(2.dp)
            ) {
                listOf(false to tr("柜台"), true to tr("数据")).forEach { (isData, lbl) ->
                    val on = (isDatasheetMode == isData)
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(4.5.dp))
                            .background(if (on) Color(0xFF2E3138) else Color.Transparent)
                            .clickable {
                                if (isDatasheetMode != isData) {
                                    audio.playSwitchSnap()
                                    isDatasheetMode = isData
                                }
                            }
                            .padding(horizontal = 7.dp, vertical = 3.5.dp)
                    ) {
                        Text(
                            text = lbl,
                            color = if (on) Color.White else PlataColors.TextMuted,
                            fontSize = 9.5.sp,
                            fontWeight = if (on) FontWeight.Bold else FontWeight.Normal,
                            maxLines = 1
                        )
                    }
                }
            }
        }
    }

    val cabinetShelves: @Composable (Modifier) -> Unit = { listMod ->
        // Smoked-Walnut Cabinet Mode (4 boxes/shelf) OR Rich Datasheet List Mode
        Box(
            modifier = listMod
                .background(
                    if (isDatasheetMode) {
                        Brush.verticalGradient(listOf(Color(0xFF141518), Color(0xFF0F1013)))
                    } else {
                        Brush.verticalGradient(listOf(Color(0xFF171311), Color(0xFF110E0C), Color(0xFF0C0A09)))
                    }
                )
        ) {
            if (filteredRecipes.isEmpty()) {
                Box(
                    modifier = Modifier.fillMaxSize(),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = tr("暂无符合筛选条件的胶卷"),
                        color = PlataColors.TextMuted,
                        fontSize = 12.sp
                    )
                }
            } else if (isDatasheetMode) {
                LazyColumn(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    userScrollEnabled = (draggingRecipe == null),
                    verticalArrangement = Arrangement.spacedBy(9.dp)
                ) {
                    itemsIndexed(
                        items = filteredRecipes,
                        key = { _, r -> "data_${r.id}" }
                    ) { _, stock ->
                        val isSel = stock.id == candidate.id
                        val isLoaded = stock.id == currentLoadedRecipe.id
                        val previewParams = remember(stock) { DarkroomParams.fromRecipe(stock) }
                        var rowOriginRoot by remember(stock.id) { mutableStateOf(Offset.Zero) }
                        var rowDragRoot by remember(stock.id) { mutableStateOf(Offset.Zero) }
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .onGloballyPositioned { coords ->
                                    val b = coords.boundsInRoot()
                                    rowOriginRoot = Offset(b.left, b.top)
                                }
                                .alpha(if (draggingRecipe?.id == stock.id) 0.28f else 1f)
                                .sculptedKeyBackground(
                                    cornerRadius = 10.dp,
                                    isDepressed = isSel,
                                    accentBorderColor = if (isSel) Color.White.copy(alpha = 0.72f) else null
                                )
                                .clip(RoundedCornerShape(10.dp))
                                .pointerInput(stock.id) {
                                    detectTapGestures(onTap = {
                                        audio.playDetentTick()
                                        candidateId = stock.id
                                    })
                                }
                                .pointerInput(stock.id) {
                                    detectDragGesturesAfterLongPress(
                                        onDragStart = { localOffset ->
                                            val rootPos = rowOriginRoot + localOffset
                                            rowDragRoot = rootPos
                                            audio.playSwitchSnap()
                                            candidateId = stock.id
                                            draggingRecipe = stock
                                            dragFingerRoot = rootPos
                                            isHoveringDropBay = dropBayBounds.contains(rootPos)
                                        },
                                        onDrag = { change, dragAmount ->
                                            change.consume()
                                            rowDragRoot += dragAmount
                                            dragFingerRoot = rowDragRoot
                                            val inside = dropBayBounds.contains(rowDragRoot)
                                            if (inside != isHoveringDropBay) {
                                                isHoveringDropBay = inside
                                                if (inside) audio.playDetentTick()
                                            }
                                        },
                                        onDragEnd = {
                                            val dragged = draggingRecipe
                                            val shouldLoad = isHoveringDropBay && dragged != null
                                            draggingRecipe = null
                                            isHoveringDropBay = false
                                            if (shouldLoad && dragged != null) {
                                                audio.playFilmLoad()
                                                onSelectRecipe(dragged)
                                                if (didUserOverrideFilter || candidateFilter != activeFilter) {
                                                    onSelectFilter?.invoke(candidateFilter)
                                                }
                                                onDismiss()
                                            }
                                        },
                                        onDragCancel = {
                                            draggingRecipe = null
                                            isHoveringDropBay = false
                                        }
                                    )
                                }
                                .padding(9.dp),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            FilmBoxArtCard(
                                recipe = stock,
                                compact = true,
                                fillContainer = true,
                                modifier = Modifier.size(width = 92.dp, height = 70.dp)
                            )
                            Column(
                                modifier = Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(4.dp)
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Row(
                                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Text(
                                            text = stock.name,
                                            color = Color.White,
                                            fontSize = 12.5.sp,
                                            fontWeight = FontWeight.Bold,
                                            fontFamily = FontFamily.Monospace
                                        )
                                        Text(
                                            text = stock.isoLabel,
                                            color = PlataColors.TextMuted,
                                            fontSize = 9.5.sp,
                                            fontFamily = FontFamily.Monospace
                                        )
                                    }
                                    if (isLoaded) {
                                        Text(
                                            text = tr("• 已装入"),
                                            color = PlataColors.MechanicalRedGlow,
                                            fontSize = 9.5.sp,
                                            fontWeight = FontWeight.Bold
                                        )
                                    } else {
                                        Text(
                                            text = tr(stock.paperTone.labelZh),
                                            color = PlataColors.BrushedSilverMid,
                                            fontSize = 9.5.sp
                                        )
                                    }
                                }
                                Text(
                                    text = "${tr(stock.displayNameZh)} · ${tr(stock.subtitle)}",
                                    color = PlataColors.TextSecondary,
                                    fontSize = 10.5.sp,
                                    lineHeight = 14.sp,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis
                                )
                                TonalZoneStrip(params = previewParams, modifier = Modifier.fillMaxWidth())
                            }
                        }
                    }
                }
            } else {
                LazyColumn(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                    userScrollEnabled = (draggingRecipe == null),
                    verticalArrangement = Arrangement.spacedBy(9.dp)
                ) {
                    item(key = "standing_filter_disc_shelf") {
                        StandingOpticalFilterShelfRow(
                            candidateFilter = candidateFilter,
                            mountedFilter = mountedFilter,
                            canMountFilter = (onSelectFilter != null),
                            onSelectFilter = selectCandidateFilter,
                            onMountFilter = {
                                audio.playSwitchSnap()
                                mountedFilter = candidateFilter
                                onSelectFilter?.invoke(candidateFilter)
                            },
                            onOpenSpecs = onOpenFilterCatalog
                        )
                    }
                    itemsIndexed(
                        items = shelfRows,
                        key = { idx, row -> "shelf_${idx}_${row.joinToString("_") { it.id }}" }
                    ) { _, rowRecipes ->
                        SmokedWalnutShelfRow(
                            rowRecipes = rowRecipes,
                            candidateId = candidate.id,
                            loadedId = currentLoadedRecipe.id,
                            draggingId = draggingRecipe?.id,
                            onTapRecipe = { stock ->
                                audio.playDetentTick()
                                candidateId = stock.id
                                inspectedRecipeId = stock.id
                                if (!didUserOverrideFilter && stock.defaultFilter != OpticalColorFilter.OFF) {
                                    candidateFilter = stock.defaultFilter
                                }
                            },
                            onStartDrag = { stock, rootPos ->
                                audio.playSwitchSnap()
                                candidateId = stock.id
                                draggingRecipe = stock
                                dragFingerRoot = rootPos
                                isHoveringDropBay = dropBayBounds.contains(rootPos)
                            },
                            onMoveDrag = { rootPos ->
                                dragFingerRoot = rootPos
                                val inside = dropBayBounds.contains(rootPos)
                                if (inside != isHoveringDropBay) {
                                    isHoveringDropBay = inside
                                    if (inside) audio.playDetentTick()
                                }
                            },
                            onEndDrag = {
                                val dragged = draggingRecipe
                                val shouldLoad = isHoveringDropBay && dragged != null
                                draggingRecipe = null
                                isHoveringDropBay = false
                                if (shouldLoad && dragged != null) {
                                    audio.playFilmLoad()
                                    onSelectRecipe(dragged)
                                    if (didUserOverrideFilter || candidateFilter != activeFilter) {
                                        onSelectFilter?.invoke(candidateFilter)
                                    }
                                    onDismiss()
                                }
                            }
                        )
                    }
                }
            }
        }
    }

    val datasheetDetailCard: @Composable (FilmRecipe) -> Unit = { stock ->
        val previewParams = remember(stock) { DarkroomParams.fromRecipe(stock) }
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(
                    Brush.verticalGradient(listOf(Color(0xFF1F2126), Color(0xFF16171B)))
                )
                .border(0.8.dp, Color.White.copy(alpha = 0.14f))
                .padding(horizontal = 12.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    if (stock.id == currentLoadedRecipe.id) {
                        CrimsonPilotDot(size = 5.5.dp, glow = true)
                    }
                    Text(
                        text = stock.name,
                        color = Color.White,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                    Text(
                        text = stock.isoLabel,
                        color = PlataColors.WarmGoldHighlight,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                    Text(
                        text = tr(stock.paperTone.labelZh),
                        color = PlataColors.TextMuted,
                        fontSize = 9.5.sp,
                        maxLines = 1
                    )
                    if (stock.isCustom) {
                        Text(
                            text = tr("删除"),
                            color = PlataColors.MechanicalRedGlow,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier
                                .padding(start = 4.dp)
                                .clickable {
                                    audio.playFilterClick()
                                    onDeleteCustomRecipe(stock.id)
                                    inspectedRecipeId = null
                                }
                        )
                    }
                }
                Text(
                    text = "${tr(stock.displayNameZh)} · ${tr(stock.subtitle)}",
                    color = PlataColors.TextSecondary,
                    fontSize = 10.5.sp,
                    lineHeight = 14.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                TonalZoneStrip(params = previewParams, modifier = Modifier.fillMaxWidth())
            }

            // Clean close icon on the right (NO redundant tap-to-load button — drag any roll into the 35mm chamber below!)
            Box(
                modifier = Modifier
                    .size(24.dp)
                    .clip(CircleShape)
                    .background(Color.White.copy(alpha = 0.08f))
                    .clickable {
                        audio.playFilterClick()
                        inspectedRecipeId = null
                    },
                contentAlignment = Alignment.Center
            ) {
                Text("✕", color = PlataColors.TextMuted, fontSize = 10.sp, fontWeight = FontWeight.Bold)
            }
        }
    }

    var chamberHintPulse by remember { mutableStateOf(false) }

    val bottomActionBar: @Composable () -> Unit = {
        val activeDropTarget = draggingRecipe != null
        val bayHighlighted = isHoveringDropBay && activeDropTarget
        val targetStock = draggingRecipe ?: candidate
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .onGloballyPositioned { coords ->
                    val b = coords.boundsInRoot()
                    dropBayBounds = Rect(b.left - 24f, b.top - 52f, b.right + 24f, b.bottom + 52f)
                }
                .background(Color(0xFF121316))
                .border(0.8.dp, Color.White.copy(alpha = 0.14f))
                .padding(horizontal = 12.dp, vertical = 8.dp),
            contentAlignment = Alignment.Center
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                MachinedSlottedScrew(diameter = 8.5.dp, angleDegrees = -28f)

                // Full uncropped photorealistic opened 35mm German camera back film chamber
                Box(
                    modifier = Modifier
                        .height(118.dp)
                        .aspectRatio(1200f / 575f)
                        .shadow(if (bayHighlighted) 14.dp else 6.dp, RoundedCornerShape(9.dp))
                        .clip(RoundedCornerShape(9.dp))
                        .border(
                            width = if (bayHighlighted) 2.dp else 1.dp,
                            color = if (bayHighlighted) PlataColors.MechanicalRed
                            else if (activeDropTarget || chamberHintPulse) PlataColors.MechanicalRed.copy(alpha = 0.78f)
                            else Color.White.copy(alpha = 0.22f),
                            shape = RoundedCornerShape(9.dp)
                        )
                        .clickable {
                            audio.playDetentTick()
                            chamberHintPulse = true
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Image(
                        painter = painterResource(id = R.drawable.film_chamber_35mm),
                        contentDescription = tr("35mm 片仓"),
                        contentScale = ContentScale.Fit,
                        modifier = Modifier.fillMaxSize()
                    )

                    // Left cylindrical cassette well highlight when dragging a film roll
                    if (activeDropTarget || bayHighlighted) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.CenterStart)
                                .padding(start = 7.dp, top = 8.dp, bottom = 8.dp)
                                .width(64.dp)
                                .fillMaxHeight()
                                .clip(RoundedCornerShape(6.dp))
                                .background(
                                    PlataColors.MechanicalRed.copy(alpha = if (bayHighlighted) 0.42f else 0.20f)
                                )
                                .border(
                                    width = if (bayHighlighted) 1.8.dp else 1.1.dp,
                                    color = if (bayHighlighted) Color.White.copy(alpha = 0.90f) else PlataColors.MechanicalRed,
                                    shape = RoundedCornerShape(6.dp)
                                )
                        )
                    }

                    // Minimal engraved shutter-gate status micro-pill (leaves rewind fork, rails, sprocket & spool 100% unobstructed!)
                    Row(
                        modifier = Modifier
                            .offset(x = (-10).dp, y = 2.dp)
                            .clip(RoundedCornerShape(50))
                            .background(
                                if (bayHighlighted) PlataColors.MechanicalRed.copy(alpha = 0.92f)
                                else Color.Black.copy(alpha = 0.74f)
                            )
                            .border(
                                0.7.dp,
                                if (bayHighlighted) Color.White.copy(alpha = 0.85f) else Color.White.copy(alpha = 0.20f),
                                RoundedCornerShape(50)
                            )
                            .padding(horizontal = 9.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        CrimsonPilotDot(
                            size = if (bayHighlighted) 7.dp else 5.dp,
                            glow = bayHighlighted || activeDropTarget
                        )
                        Text(
                            text = if (bayHighlighted) trf("松手咔嗒上膛 · %@", targetStock.name)
                            else if (chamberHintPulse) tr("长按胶卷盒拖入此处上膛")
                            else if (activeDropTarget) trf("拖入 35mm 片仓 · %@", targetStock.name)
                            else tr("长按拖入上膛"),
                            color = if (bayHighlighted || chamberHintPulse) Color.White else Color(0xFFE0E0E4),
                            fontSize = if (bayHighlighted) 10.sp else 9.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1
                        )
                    }
                }

                MachinedSlottedScrew(diameter = 8.5.dp, angleDegrees = 38f)
            }
        }
    }

    Box(modifier = Modifier.fillMaxSize()) {
        BoxWithConstraints(
            modifier = Modifier
                .fillMaxSize()
                .background(Color(0xFF131110))
        ) {
            // Only split into Left-Right two columns in true wide Landscape (width > height * 1.05).
            // Unfolded tall-portrait foldables (e.g. Z Fold portrait ~0.65-0.85) stay vertical so the dual A/B
            // comparison never gets squished into narrow portrait slivers that crop faces!
            val isTwoColumn = maxWidth > maxHeight * 1.05f
            val portraitStageHeight = (maxHeight * 0.255f).coerceIn(196.dp, 268.dp)

            Column(modifier = Modifier.fillMaxSize()) {
                // Brushed Gunmetal Cabinet Header Plate
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(
                            Brush.verticalGradient(listOf(Color(0xFF282A30), Color(0xFF1B1C20)))
                        )
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(7.dp)
                    ) {
                        MachinedSlottedScrew(diameter = 9.dp)
                        CrimsonPilotDot(size = 6.dp, glow = true)
                        Text(
                            text = "Ag47 · ${tr("胶卷与滤镜")}",
                            color = Color.White,
                            fontSize = 13.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.SansSerif,
                            letterSpacing = (-0.35).sp
                        )
                    }

                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(7.dp)
                    ) {
                        // Minimal Display Mode Switch tucked cleanly into top header: [ 柜台 | 数据 ]
                        Row(
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(Color(0xFF0E0F12))
                                .border(0.7.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(6.dp))
                                .padding(2.dp)
                        ) {
                            listOf(false to tr("柜台"), true to tr("数据")).forEach { (isData, lbl) ->
                                val on = (isDatasheetMode == isData)
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(4.5.dp))
                                        .background(if (on) Color(0xFF2E3138) else Color.Transparent)
                                        .clickable {
                                            if (isDatasheetMode != isData) {
                                                audio.playSwitchSnap()
                                                isDatasheetMode = isData
                                            }
                                        }
                                        .padding(horizontal = 7.5.dp, vertical = 4.dp)
                                ) {
                                    Text(
                                        text = lbl,
                                        color = if (on) Color.White else PlataColors.TextMuted,
                                        fontSize = 9.8.sp,
                                        fontWeight = if (on) FontWeight.Bold else FontWeight.Medium,
                                        maxLines = 1
                                    )
                                }
                            }
                        }

                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(7.dp))
                                .background(Color(0xFF1B1D22))
                                .border(0.8.dp, PlataColors.WarmGoldHighlight.copy(alpha = 0.48f), RoundedCornerShape(7.dp))
                                .clickable {
                                    audio.playFilterClick()
                                    onOpenRecipeImport()
                                }
                                .padding(horizontal = 8.dp, vertical = 5.5.dp)
                        ) {
                            Text(
                                text = tr("导入"),
                                color = PlataColors.WarmGoldHighlight,
                                fontSize = 9.8.sp,
                                fontWeight = FontWeight.Bold
                            )
                        }
                        Box(
                            modifier = Modifier
                                .size(28.dp)
                                .sculptedKeyBackground(cornerRadius = 7.dp)
                                .clip(RoundedCornerShape(7.dp))
                                .clickable {
                                    audio.playFilterClick()
                                    onDismiss()
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Text("✕", color = PlataColors.BrushedSilver, fontSize = 11.5.sp, fontWeight = FontWeight.Bold)
                        }
                    }
                }

                if (isTwoColumn) {
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxWidth()
                            .padding(horizontal = 12.dp, vertical = 8.dp),
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        // Left Stage: 100% dedicated full-height side-by-side A/B comparison (uncropped natural portrait proportions)
                        comparisonStage(
                            Modifier
                                .weight(0.46f)
                                .fillMaxHeight()
                        )
                        // Right Stage: Balanced Smoked-Walnut Cabinet (Shelves + Spec Card + Recessed 35mm Film Chamber directly below)
                        Column(
                            modifier = Modifier
                                .weight(0.54f)
                                .fillMaxHeight(),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Column(
                                modifier = Modifier
                                    .weight(1f)
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(10.dp))
                                    .border(0.8.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(10.dp))
                            ) {
                                cabinetShelves(Modifier.weight(1f).fillMaxWidth())
                            }
                            if (!isDatasheetMode && inspectedRecipe != null) {
                                Box(modifier = Modifier.clip(RoundedCornerShape(9.dp))) {
                                    datasheetDetailCard(inspectedRecipe)
                                }
                            }
                            Box(modifier = Modifier.clip(RoundedCornerShape(10.dp))) {
                                bottomActionBar()
                            }
                        }
                    }
                } else {
                    // Scale comparison stage gracefully on tall unfolded foldables / tablets while staying compact on phones
                    comparisonStage(
                        Modifier
                            .fillMaxWidth()
                            .height(portraitStageHeight)
                            .padding(horizontal = 12.dp, vertical = 6.dp)
                    )
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(0.7.dp)
                            .background(Color.White.copy(alpha = 0.10f))
                    )
                    cabinetShelves(Modifier.weight(1f).fillMaxWidth())
                    if (!isDatasheetMode && inspectedRecipe != null) {
                        datasheetDetailCard(inspectedRecipe)
                    }
                    bottomActionBar()
                }
            }
        }

        // Floating Drag-to-Load 3D Box Ghost overlay
        val activeGhost = draggingRecipe
        if (activeGhost != null) {
            val ghostW = 86.dp
            val ghostH = 66.dp
            val halfW = with(density) { (ghostW / 2).roundToPx() }
            val halfH = with(density) { (ghostH / 2).roundToPx() }
            Box(
                modifier = Modifier
                    .zIndex(50f)
                    .offset {
                        IntOffset(
                            (dragFingerRoot.x - halfW).roundToInt(),
                            (dragFingerRoot.y - halfH - 28).roundToInt()
                        )
                    }
                    .graphicsLayer {
                        scaleX = if (isHoveringDropBay) 1.12f else 1.04f
                        scaleY = if (isHoveringDropBay) 1.12f else 1.04f
                        rotationZ = if (isHoveringDropBay) 0f else -4f
                    }
            ) {
                FilmBoxArtCard(
                    recipe = activeGhost,
                    compact = true,
                    fillContainer = true,
                    modifier = Modifier
                        .size(width = ghostW, height = ghostH)
                        .border(
                            width = 1.4.dp,
                            color = if (isHoveringDropBay) PlataColors.MechanicalRed else Color.White.copy(alpha = 0.72f),
                            shape = RoundedCornerShape(7.dp)
                        )
                )
            }
        }
    }
}

@Composable
private fun SmokedWalnutShelfRow(
    rowRecipes: List<FilmRecipe>,
    candidateId: String,
    loadedId: String,
    draggingId: String?,
    onTapRecipe: (FilmRecipe) -> Unit,
    onStartDrag: (FilmRecipe, Offset) -> Unit,
    onMoveDrag: (Offset) -> Unit,
    onEndDrag: () -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .background(
                Brush.verticalGradient(
                    listOf(Color(0xFF1D1714), Color(0xFF14100E))
                )
            )
            .border(0.6.dp, Color(0x30C8A986), RoundedCornerShape(8.dp))
    ) {
        // Warm recessed museum under-shelf spotlight bar
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(10.dp)
                .background(
                    Brush.verticalGradient(
                        listOf(Color(0x28FFE4B8), Color.Transparent)
                    )
                )
        )

        // 4 Film Boxes seated cleanly on the shelf
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 7.dp)
                .padding(top = 2.dp, bottom = 5.dp),
            horizontalArrangement = Arrangement.spacedBy(7.dp),
            verticalAlignment = Alignment.Bottom
        ) {
            for (slot in 0 until 4) {
                val stock = rowRecipes.getOrNull(slot)
                if (stock != null) {
                    val isSelected = stock.id == candidateId
                    val isLoaded = stock.id == loadedId
                    val isDragging = stock.id == draggingId
                    var cellOriginRoot by remember(stock.id) { mutableStateOf(Offset.Zero) }
                    var latestDragRoot by remember(stock.id) { mutableStateOf(Offset.Zero) }

                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .onGloballyPositioned { coords ->
                                val b = coords.boundsInRoot()
                                cellOriginRoot = Offset(b.left, b.top)
                            }
                            .pointerInput(stock.id) {
                                detectTapGestures(onTap = { onTapRecipe(stock) })
                            }
                            .pointerInput(stock.id) {
                                detectDragGesturesAfterLongPress(
                                    onDragStart = { localOffset ->
                                        val rootPos = cellOriginRoot + localOffset
                                        latestDragRoot = rootPos
                                        onStartDrag(stock, rootPos)
                                    },
                                    onDrag = { change, dragAmount ->
                                        change.consume()
                                        latestDragRoot += dragAmount
                                        onMoveDrag(latestDragRoot)
                                    },
                                    onDragEnd = { onEndDrag() },
                                    onDragCancel = { onEndDrag() }
                                )
                            },
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .aspectRatio(1.24f)
                                .alpha(if (isDragging) 0.28f else 1f)
                                .then(
                                    if (isSelected) {
                                        Modifier.border(1.3.dp, Color.White.copy(alpha = 0.85f), RoundedCornerShape(7.dp))
                                    } else {
                                        Modifier
                                    }
                                )
                        ) {
                            FilmBoxArtCard(
                                recipe = stock,
                                compact = true,
                                fillContainer = true,
                                modifier = Modifier.fillMaxSize()
                            )
                            if (isLoaded) {
                                Box(
                                    modifier = Modifier
                                        .align(Alignment.TopEnd)
                                        .padding(4.dp)
                                        .size(6.dp)
                                        .clip(CircleShape)
                                        .background(PlataColors.MechanicalRed)
                                        .border(0.6.dp, Color.White.copy(alpha = 0.8f), CircleShape)
                                )
                            }
                        }

                        // Soft shelf contact shadow
                        Box(
                            modifier = Modifier
                                .fillMaxWidth(0.84f)
                                .height(3.dp)
                                .background(
                                    Brush.horizontalGradient(
                                        listOf(Color.Transparent, Color.Black.copy(alpha = 0.72f), Color.Transparent)
                                    )
                                )
                        )
                    }
                } else {
                    Spacer(modifier = Modifier.weight(1f))
                }
            }
        }

        // Physical Smoked-Walnut Shelf Ledge with subtle bevel highlight + Riveted Brushed-Steel Nameplates ONLY
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(
                    Brush.verticalGradient(
                        listOf(Color(0xFF423125), Color(0xFF2B2018), Color(0xFF1B140F))
                    )
                )
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(1.dp)
                    .background(Color(0x45EED0AE))
            )
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 7.dp, vertical = 5.dp),
                horizontalArrangement = Arrangement.spacedBy(7.dp)
            ) {
                for (slot in 0 until 4) {
                    val stock = rowRecipes.getOrNull(slot)
                    if (stock != null) {
                        val isSelected = stock.id == candidateId
                        Row(
                            modifier = Modifier
                                .weight(1f)
                                .height(19.dp)
                                .clip(RoundedCornerShape(3.dp))
                                .background(
                                    Brush.verticalGradient(
                                        if (isSelected) listOf(Color(0xFF4B4F57), Color(0xFF2D3036))
                                        else listOf(Color(0xFF2E3036), Color(0xFF1D1F23))
                                    )
                                )
                                .border(
                                    width = if (isSelected) 0.8.dp else 0.5.dp,
                                    color = if (isSelected) Color.White.copy(alpha = 0.65f) else Color.White.copy(alpha = 0.16f),
                                    shape = RoundedCornerShape(3.dp)
                                )
                                .clickable { onTapRecipe(stock) }
                                .padding(horizontal = 3.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(2.5.dp)
                                    .clip(CircleShape)
                                    .background(Color(0xFF7B7F88))
                            )
                            Text(
                                text = stock.name,
                                color = if (isSelected) Color.White else PlataColors.BrushedSilver,
                                fontSize = 7.8.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                textAlign = TextAlign.Center,
                                modifier = Modifier.weight(1f).padding(horizontal = 2.dp)
                            )
                            Box(
                                modifier = Modifier
                                    .size(2.5.dp)
                                    .clip(CircleShape)
                                    .background(Color(0xFF7B7F88))
                            )
                        }
                    } else {
                        Spacer(modifier = Modifier.weight(1f))
                    }
                }
            }
        }
    }
}

/**
 * Proposal D (Android 1:1): Standing 3/4 CNC Optical Glass Filter Disc Shelf
 * matching the smoked-walnut + brushed-steel cabinet perspective directly above the film shelves.
 */
@Composable
private fun StandingOpticalFilterShelfRow(
    candidateFilter: OpticalColorFilter,
    mountedFilter: OpticalColorFilter,
    canMountFilter: Boolean,
    onSelectFilter: (OpticalColorFilter) -> Unit,
    onMountFilter: () -> Unit,
    onOpenSpecs: (() -> Unit)?
) {
    val filters = OpticalColorFilter.entries
    val filterChanged = candidateFilter != mountedFilter

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .background(
                Brush.verticalGradient(listOf(Color(0xFF1D1714), Color(0xFF14100E)))
            )
            .border(0.6.dp, Color(0x30C8A986), RoundedCornerShape(8.dp))
    ) {
        // Warm backlit walnut backdrop + receding titanium deck + 7 ultra-thin translucent 3/4 CNC filter discs
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(72.dp),
            contentAlignment = Alignment.BottomCenter
        ) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            listOf(Color(0x9E5C422E), Color(0x613A2A1E), Color(0x3D000000))
                        )
                    )
            )
            Canvas(modifier = Modifier.fillMaxSize()) {
                val step = 11.dp.toPx()
                var x = 3.dp.toPx()
                var idx = 0
                while (x < size.width) {
                    val light = (idx % 2 == 0)
                    drawRect(
                        color = if (light) Color(0x28C49466) else Color(0x33000000),
                        topLeft = Offset(x, 0f),
                        size = Size(if (light) 1.4.dp.toPx() else 2.2.dp.toPx(), size.height)
                    )
                    x += step
                    idx++
                }
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(21.dp)
                    .align(Alignment.BottomCenter)
                    .background(
                        Brush.verticalGradient(
                            listOf(Color(0xC224262A), Color(0xF03F4248), Color(0xFF2E3036))
                        )
                    )
            )
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 6.dp)
                    .padding(bottom = 4.dp),
                horizontalArrangement = Arrangement.spacedBy(3.dp),
                verticalAlignment = Alignment.Bottom
            ) {
                filters.forEach { f ->
                    val isSel = (f == candidateFilter)
                    StandingOpticalFilterDisc(
                        filter = f,
                        isSelected = isSel,
                        modifier = Modifier
                            .weight(1f)
                            .clickable { onSelectFilter(f) }
                    )
                }
            }
        }

        // Brushed-steel horizontal code rail: UV · Y2 · O2 · R25 · G11 · BM · ST + Crimson active underline
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(1.2.dp)
                .background(Color(0x66FFFFFF))
        )
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(Brush.verticalGradient(listOf(Color(0xFFA2A5AC), Color(0xFF7D8088))))
                .padding(horizontal = 6.dp, vertical = 3.dp),
            horizontalArrangement = Arrangement.spacedBy(3.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            filters.forEach { f ->
                val isSel = (f == candidateFilter)
                val codeLabel = if (f == OpticalColorFilter.OFF) "UV" else f.code
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .clickable { onSelectFilter(f) },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Text(
                        text = codeLabel,
                        color = if (isSel) Color(0xFF101114) else Color(0xFF2E3036),
                        fontSize = 9.2.sp,
                        fontWeight = if (isSel) FontWeight.Black else FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                    Box(
                        modifier = Modifier
                            .width(if (isSel) 22.dp else 0.dp)
                            .height(2.2.dp)
                            .clip(RoundedCornerShape(1.dp))
                            .background(if (isSel) PlataColors.MechanicalRed else Color.Transparent)
                    )
                }
            }
        }

        // Engraved Mood Tagline & Filter Mount Bar
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(Brush.verticalGradient(listOf(Color(0xFF34363C), Color(0xFF202227))))
                .padding(horizontal = 9.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .clip(RoundedCornerShape(50))
                    .background(Color.Black.copy(alpha = 0.45f))
                    .border(0.6.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(50))
                    .then(if (onOpenSpecs != null) Modifier.clickable { onOpenSpecs() } else Modifier)
                    .padding(horizontal = 8.dp, vertical = 3.5.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp)
            ) {
                CrimsonPilotDot(size = 4.5.dp, glow = false)
                Text(
                    text = "${tr(candidateFilter.labelZh)} · ${tr(candidateFilter.moodTaglineZh)}",
                    color = Color(0xFFE6E6EA),
                    fontSize = 9.8.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                Text(
                    text = "· ${tr(candidateFilter.opticalSpecBadge)}",
                    color = PlataColors.TextMuted,
                    fontSize = 8.5.sp,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1
                )
            }

            if (canMountFilter) {
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(if (filterChanged) PlataColors.MechanicalRed else Color.White.copy(alpha = 0.08f))
                        .border(
                            0.6.dp,
                            if (filterChanged) Color.White.copy(alpha = 0.32f) else Color.White.copy(alpha = 0.14f),
                            RoundedCornerShape(50)
                        )
                        .then(if (filterChanged) Modifier.clickable { onMountFilter() } else Modifier)
                        .padding(horizontal = 8.dp, vertical = 3.5.dp)
                ) {
                    Text(
                        text = if (filterChanged) tr("装上") else tr("✓ 已装"),
                        color = if (filterChanged) Color.White else PlataColors.BrushedSilverMid,
                        fontSize = 9.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1
                    )
                }
            }
        }
    }
}

@Composable
private fun StandingOpticalFilterDisc(
    filter: OpticalColorFilter,
    isSelected: Boolean,
    modifier: Modifier = Modifier
) {
    val liftY by animateDpAsState(
        targetValue = if (isSelected) (-4.5).dp else 0.dp,
        animationSpec = spring(dampingRatio = 0.78f, stiffness = 420f),
        label = "discLift"
    )
    val scale by animateFloatAsState(
        targetValue = if (isSelected) 1.08f else 1.0f,
        animationSpec = spring(dampingRatio = 0.78f, stiffness = 420f),
        label = "discScale"
    )
    val causticColor = when (filter) {
        OpticalColorFilter.OFF -> Color(0xFFADE6F5)
        OpticalColorFilter.Y2 -> Color(0xFFFFD624)
        OpticalColorFilter.O2 -> Color(0xFFFF801A)
        OpticalColorFilter.R25 -> Color(0xFFF51F29)
        OpticalColorFilter.G11 -> Color(0xFF29DB5C)
        OpticalColorFilter.BM -> Color(0xFFE6D6C2)
        OpticalColorFilter.ST -> Color(0xFFDBEDFF)
    }
    val glassRadialColors = when (filter) {
        OpticalColorFilter.OFF -> listOf(Color(0x10D1F2FA), Color(0x21ADE0EB), Color(0x47C2F0FA))
        OpticalColorFilter.Y2 -> listOf(Color(0x4DFFDB29), Color(0x75F0BD14), Color(0xA8D1990A))
        OpticalColorFilter.O2 -> listOf(Color(0x52FF851A), Color(0x7AEB660F), Color(0xADC24708))
        OpticalColorFilter.R25 -> listOf(Color(0x61EB1A24), Color(0x8FBD0D14), Color(0xBD85050A))
        OpticalColorFilter.G11 -> listOf(Color(0x4D29C757), Color(0x7A1A9938), Color(0xAD0D6624))
        OpticalColorFilter.BM -> listOf(Color(0x85D6C7B3), Color(0x9EAD9E8F), Color(0xBD85786B))
        OpticalColorFilter.ST -> listOf(Color(0x10E6F2FF), Color(0x1FC7DBF5), Color(0x42DBEBFF))
    }
    val rimRefractionTint = when (filter) {
        OpticalColorFilter.OFF -> Color(0xFFC2F5FF)
        OpticalColorFilter.Y2 -> Color(0xFFFFEB6B)
        OpticalColorFilter.O2 -> Color(0xFFFFAD4D)
        OpticalColorFilter.R25 -> Color(0xFFFF5C5C)
        OpticalColorFilter.G11 -> Color(0xFF6BF594)
        OpticalColorFilter.BM -> Color(0xFFEBE0D1)
        OpticalColorFilter.ST -> Color(0xFFEBF5FF)
    }
    val isBlackBarrel = (filter == OpticalColorFilter.BM)

    Box(
        modifier = modifier.height(60.dp),
        contentAlignment = Alignment.BottomCenter
    ) {
        Canvas(
            modifier = Modifier
                .fillMaxWidth()
                .height(60.dp)
        ) {
            val h = size.height
            val w = size.width
            val discH = (h * 0.78f).coerceAtMost(w * 1.12f)
            val faceW = discH * 0.80f
            val liftPx = liftY.toPx()
            val scaledH = discH * scale
            val scaledW = faceW * scale
            val cx = w * 0.5f
            val baseY = h - 4.dp.toPx()
            val barrelDx = 2.4.dp.toPx()

            // 1) Luminous colored optical caustic glow pool on the shelf floor
            drawOval(
                brush = Brush.radialGradient(
                    colors = listOf(
                        causticColor.copy(alpha = if (isSelected) 0.86f else 0.54f),
                        causticColor.copy(alpha = if (isSelected) 0.36f else 0.18f),
                        Color.Transparent
                    ),
                    center = Offset(cx, baseY + 1.dp.toPx()),
                    radius = faceW * 0.78f
                ),
                topLeft = Offset(cx - faceW * 0.70f, baseY - 5.dp.toPx()),
                size = Size(faceW * 1.40f, 14.dp.toPx())
            )

            // 2) Crisp thin milled slot cut
            drawOval(
                color = Color.Black.copy(alpha = 0.84f),
                topLeft = Offset(cx - faceW * 0.42f, baseY - 1.5.dp.toPx()),
                size = Size(faceW * 0.86f, 3.0.dp.toPx())
            )

            val topY = baseY - scaledH + liftPx
            val frontLeft = cx - scaledW * 0.5f - barrelDx * 0.4f

            // 3) Thin Rear Machined Rim (visible delicately THROUGH the translucent crystal glass!)
            val rearStroke = 1.7.dp.toPx()
            drawOval(
                brush = Brush.verticalGradient(
                    colors = if (isBlackBarrel) {
                        listOf(Color(0xFF3D3F45), Color(0xFF1A1B1F), Color(0xFF101114))
                    } else if (isSelected) {
                        listOf(Color(0xFFEBEEF2), Color(0xFF8A8E96), Color(0xFF4D5057))
                    } else {
                        listOf(Color(0xFFB8BCC4), Color(0xFF666A73), Color(0xFF383A40))
                    },
                    startY = topY,
                    endY = topY + scaledH
                ),
                topLeft = Offset(frontLeft + barrelDx + rearStroke * 0.5f, topY + 0.3.dp.toPx() + rearStroke * 0.5f),
                size = Size((scaledW - rearStroke).coerceAtLeast(4f), (scaledH - rearStroke).coerceAtLeast(4f)),
                style = Stroke(width = rearStroke)
            )

            // 4) Crystalline Translucent Optical Glass Disc (airy center -> Fresnel rim depth!)
            val glassInset = 1.2.dp.toPx()
            val gLeft = frontLeft + glassInset
            val gTop = topY + glassInset
            val gW = (scaledW - glassInset * 2f).coerceAtLeast(4f)
            val gH = (scaledH - glassInset * 2f).coerceAtLeast(4f)
            drawOval(
                brush = Brush.radialGradient(
                    colors = glassRadialColors,
                    center = Offset(gLeft + gW * 0.44f, gTop + gH * 0.42f),
                    radius = gH * 0.54f
                ),
                topLeft = Offset(gLeft, gTop),
                size = Size(gW, gH)
            )

            // Diagonal optical coating reflection sweep + bottom-right rim caustic gleam
            drawOval(
                brush = Brush.linearGradient(
                    colors = listOf(
                        Color.White.copy(alpha = if (filter == OpticalColorFilter.BM) 0.24f else 0.36f),
                        Color.White.copy(alpha = 0.08f),
                        Color.Transparent,
                        rimRefractionTint.copy(alpha = 0.24f)
                    ),
                    start = Offset(gLeft, gTop),
                    end = Offset(gLeft + gW, gTop + gH)
                ),
                topLeft = Offset(gLeft, gTop),
                size = Size(gW, gH)
            )

            // Delicate internal glass thickness edge refraction stroke
            drawOval(
                brush = Brush.linearGradient(
                    colors = listOf(Color.White.copy(alpha = 0.55f), rimRefractionTint.copy(alpha = 0.70f), Color.White.copy(alpha = 0.22f)),
                    start = Offset(gLeft, gTop),
                    end = Offset(gLeft + gW, gTop + gH)
                ),
                topLeft = Offset(gLeft + 0.6.dp.toPx(), gTop + 0.6.dp.toPx()),
                size = Size((gW - 1.2.dp.toPx()).coerceAtLeast(4f), (gH - 1.2.dp.toPx()).coerceAtLeast(4f)),
                style = Stroke(width = 0.95.dp.toPx())
            )

            // ST hairline laser-etched 4-point cross-screen diffraction lines
            if (filter == OpticalColorFilter.ST) {
                val gCx = gLeft + gW * 0.5f
                val gCy = gTop + gH * 0.5f
                val r = minOf(gW, gH) * 0.46f
                val lineColor = Color.White.copy(alpha = 0.46f)
                val sw = 0.55.dp.toPx()
                drawLine(lineColor, Offset(gCx - r, gCy), Offset(gCx + r, gCy), strokeWidth = sw)
                drawLine(lineColor, Offset(gCx, gCy - r), Offset(gCx, gCy + r), strokeWidth = sw)
                drawLine(lineColor, Offset(gCx - r * 0.72f, gCy - r * 0.72f), Offset(gCx + r * 0.72f, gCy + r * 0.72f), strokeWidth = sw)
                drawLine(lineColor, Offset(gCx + r * 0.72f, gCy - r * 0.72f), Offset(gCx - r * 0.72f, gCy + r * 0.72f), strokeWidth = sw)
            }

            // 5) Ultra-Thin Precision CNC Front Metal Ring (1.25-1.55dp hairline machined bezel!)
            val frontStroke = (if (isSelected) 1.55 else 1.25).dp.toPx()
            drawOval(
                brush = Brush.linearGradient(
                    colors = if (isBlackBarrel) {
                        listOf(Color(0xFF57595E), Color(0xFF24262A), Color(0xFF101114))
                    } else if (isSelected) {
                        listOf(Color.White, Color(0xFFBDC0C7), Color(0xFF61646B))
                    } else {
                        listOf(Color(0xFFDBDDE2), Color(0xFF858991), Color(0xFF42454B))
                    },
                    start = Offset(frontLeft, topY),
                    end = Offset(frontLeft + scaledW, topY + scaledH)
                ),
                topLeft = Offset(frontLeft + frontStroke * 0.5f, topY + frontStroke * 0.5f),
                size = Size((scaledW - frontStroke).coerceAtLeast(4f), (scaledH - frontStroke).coerceAtLeast(4f)),
                style = Stroke(width = frontStroke)
            )
        }
    }
}
