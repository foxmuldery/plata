package com.plata.darkroom.ui.catalog

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.R
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.tr
import com.plata.darkroom.ui.components.BrushedSilverFilterRing
import com.plata.darkroom.ui.components.CrimsonPilotDot
import com.plata.darkroom.ui.components.OpticalGlassLensBead
import com.plata.darkroom.ui.components.PlataGLViewport
import com.plata.darkroom.ui.components.PlataMaterialColors
import com.plata.darkroom.ui.components.cncRecessedWell
import com.plata.darkroom.ui.components.sculptedKeyBackground
import com.plata.darkroom.ui.theme.PlataColors

private enum class FilterSceneMode(val labelZh: String) {
    DAYLIGHT("日景"),
    NIGHT("夜景"),
    MY_SHOT("底片")
}

private enum class FilterBaselineMode(val labelZh: String) {
    BARE_LENS("无滤镜"),
    COLOR_RAW("彩色原图")
}

/**
 * 1:1 Android counterpart to iOS OpticalFilterCatalogSheet ("光学滤镜图鉴"):
 * - Live side-by-side OpenGL ES 3.0 comparison: Candidate Optical Filter vs Bare Lens (OFF) or Original Color RGB
 * - Built-in Daylight & Night sample scenes + User's latest negative with smart auto-scene pairing for BM / ST
 * - Machined 7-slot E39 optical glass filter specimen case + wavelength / EV factor / RGB tonal response datasheet + 1-tap Mount
 */
@Composable
fun OpticalFilterCatalogSheet(
    activeRecipe: FilmRecipe,
    currentFilter: OpticalColorFilter,
    samplePhoto: Bitmap?,
    userLatestPhoto: Bitmap?,
    maxAutoGain: Float,
    audio: PlataAudioHaptics,
    initialFilter: OpticalColorFilter? = null,
    defaultToUserPhoto: Boolean = false,
    onMountFilter: (OpticalColorFilter) -> Unit,
    onDismiss: () -> Unit
) {
    BackHandler { onDismiss() }

    val context = LocalContext.current
    val nightSample = remember(context) {
        runCatching {
            val opts = BitmapFactory.Options().apply { inSampleSize = 1 }
            BitmapFactory.decodeResource(context.resources, R.drawable.sample_night_reference, opts)
        }.getOrNull() ?: samplePhoto
    }

    val startFilter = initialFilter ?: if (currentFilter == OpticalColorFilter.OFF) OpticalColorFilter.R25 else currentFilter
    var candidateFilter by remember(initialFilter) { mutableStateOf(startFilter) }
    var sceneMode by remember(initialFilter, defaultToUserPhoto) {
        mutableStateOf(
            when {
                defaultToUserPhoto && userLatestPhoto != null -> FilterSceneMode.MY_SHOT
                startFilter.prefersNightSample -> FilterSceneMode.NIGHT
                else -> FilterSceneMode.DAYLIGHT
            }
        )
    }
    var baselineMode by remember { mutableStateOf(FilterBaselineMode.BARE_LENS) }

    val availableScenes = if (userLatestPhoto != null) {
        listOf(FilterSceneMode.DAYLIGHT, FilterSceneMode.NIGHT, FilterSceneMode.MY_SHOT)
    } else {
        listOf(FilterSceneMode.DAYLIGHT, FilterSceneMode.NIGHT)
    }

    val previewBmp = when (sceneMode) {
        FilterSceneMode.DAYLIGHT -> samplePhoto
        FilterSceneMode.NIGHT -> nightSample
        FilterSceneMode.MY_SHOT -> userLatestPhoto ?: samplePhoto
    }

    val leftParams = remember(activeRecipe, candidateFilter, maxAutoGain) {
        DarkroomParams.fromRecipe(
            recipe = activeRecipe,
            activeFilter = candidateFilter,
            grainSeed = 19.3f,
            maxAutoGain = maxAutoGain
        ).copy(showOriginal = false)
    }
    val rightParams = remember(activeRecipe, baselineMode, maxAutoGain) {
        DarkroomParams.fromRecipe(
            recipe = activeRecipe,
            activeFilter = OpticalColorFilter.OFF,
            grainSeed = 19.3f,
            maxAutoGain = maxAutoGain
        ).copy(showOriginal = baselineMode == FilterBaselineMode.COLOR_RAW)
    }

    val bgDark = Color(0xFF11100F)

    @Composable
    fun SheetHeader() {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(Brush.verticalGradient(listOf(Color(0xFF242424), Color(0xFF171717))))
                .padding(horizontal = 14.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(7.dp)
            ) {
                CrimsonPilotDot(size = 7.dp)
                Text(
                    text = tr("光学滤镜图鉴"),
                    color = PlataMaterialColors.EngravedLabel,
                    fontSize = 14.5.sp,
                    fontWeight = FontWeight.Bold
                )
            }
            Spacer(modifier = Modifier.weight(1f))

            Row(
                modifier = Modifier
                    .cncRecessedWell(cornerRadius = 6.5.dp)
                    .padding(2.dp),
                horizontalArrangement = Arrangement.spacedBy(2.dp)
            ) {
                availableScenes.forEach { mode ->
                    val isSel = (sceneMode == mode)
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(4.5.dp))
                            .background(if (isSel) PlataMaterialColors.KeyFaceTop else Color.Transparent)
                            .clickable {
                                audio.playSwitchSnap()
                                sceneMode = mode
                            }
                            .padding(horizontal = 8.dp, vertical = 4.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        Text(
                            text = tr(mode.labelZh),
                            color = if (isSel) Color.White else PlataMaterialColors.DimEngraving,
                            fontSize = 10.5.sp,
                            fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium
                        )
                    }
                }
            }

            Spacer(modifier = Modifier.width(8.dp))

            Box(
                modifier = Modifier
                    .size(32.dp)
                    .sculptedKeyBackground(cornerRadius = 7.dp)
                    .clip(RoundedCornerShape(7.dp))
                    .clickable {
                        audio.playFilterClick()
                        onDismiss()
                    },
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = "✕",
                    color = PlataMaterialColors.SatinSilverLight,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Bold
                )
            }
        }
    }

    @Composable
    fun ComparisonStage(modifier: Modifier) {
        Row(
            modifier = modifier,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            // Left Frame: Active Recipe + Candidate Optical Filter
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxHeight()
                    .clip(RoundedCornerShape(8.dp))
                    .background(Color.Black)
                    .border(0.9.dp, Color.White.copy(alpha = 0.24f), RoundedCornerShape(8.dp))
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
                        .clip(RoundedCornerShape(12.dp))
                        .background(Color.Black.copy(alpha = 0.76f))
                        .border(0.7.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(12.dp))
                        .padding(horizontal = 8.dp, vertical = 3.5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    OpticalGlassLensBead(filter = candidateFilter, diameter = 11.dp)
                    Text(
                        text = tr(candidateFilter.labelZh),
                        color = Color.White,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }

            // Right Frame: Bare Lens (OFF) or Original Color RGB Baseline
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
                Row(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(7.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(Color.Black.copy(alpha = 0.76f))
                        .border(0.7.dp, Color.White.copy(alpha = 0.20f), RoundedCornerShape(12.dp))
                        .clickable {
                            audio.playSwitchSnap()
                            baselineMode = if (baselineMode == FilterBaselineMode.BARE_LENS) {
                                FilterBaselineMode.COLOR_RAW
                            } else {
                                FilterBaselineMode.BARE_LENS
                            }
                        }
                        .padding(horizontal = 8.dp, vertical = 3.5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Text(
                        text = "${tr(baselineMode.labelZh)} ⇄",
                        color = PlataMaterialColors.SatinSilverLight,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }
    }

    @Composable
    fun FilterSpecimenSlot(
        filter: OpticalColorFilter,
        diameter: Dp,
        compact: Boolean,
        modifier: Modifier = Modifier
    ) {
        val isSelected = (candidateFilter == filter)
        val isMounted = (currentFilter == filter)
        Column(
            modifier = modifier
                .height(if (compact) 62.dp else 76.dp)
                .clip(RoundedCornerShape(9.dp))
                .background(if (isSelected) Color.White.copy(alpha = 0.08f) else Color.Black.copy(alpha = 0.28f))
                .border(
                    width = if (isSelected) 1.dp else 0.6.dp,
                    color = if (isSelected) PlataMaterialColors.SatinSilverLight.copy(alpha = 0.55f) else Color.White.copy(alpha = 0.08f),
                    shape = RoundedCornerShape(9.dp)
                )
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null
                ) {
                    audio.playFilterClick()
                    candidateFilter = filter
                    if (sceneMode != FilterSceneMode.MY_SHOT) {
                        if (filter.prefersNightSample && sceneMode == FilterSceneMode.DAYLIGHT) {
                            sceneMode = FilterSceneMode.NIGHT
                        } else if (!filter.prefersNightSample && filter != OpticalColorFilter.OFF && sceneMode == FilterSceneMode.NIGHT) {
                            sceneMode = FilterSceneMode.DAYLIGHT
                        }
                    }
                },
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center
        ) {
            Box(
                modifier = Modifier.height(diameter + 8.dp),
                contentAlignment = Alignment.Center
            ) {
                if (isSelected) {
                    BrushedSilverFilterRing(diameter = diameter + 7.dp)
                } else {
                    Box(
                        modifier = Modifier
                            .size(diameter + 4.dp)
                            .border(1.dp, Color.White.copy(alpha = 0.14f), CircleShape)
                    )
                }
                OpticalGlassLensBead(filter = filter, diameter = diameter)
                if (isMounted) {
                    Box(
                        modifier = Modifier
                            .offset(x = diameter * 0.44f, y = -diameter * 0.42f)
                            .size(5.dp)
                            .clip(CircleShape)
                            .background(PlataColors.MechanicalRed)
                    )
                }
            }
            Spacer(modifier = Modifier.height(if (compact) 2.dp else 3.dp))
            Row(
                horizontalArrangement = Arrangement.spacedBy(3.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = filter.code,
                    color = if (isSelected) Color.White else PlataMaterialColors.EngravedLabel,
                    fontSize = if (compact) 9.5.sp else 10.5.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace
                )
                Text(
                    text = tr(filter.shortNameZh),
                    color = if (isSelected) PlataMaterialColors.SatinSilverLight else PlataMaterialColors.DimEngraving,
                    fontSize = if (compact) 8.5.sp else 9.5.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }

    @Composable
    fun OpticalFilterCase(compact: Boolean) {
        val row1 = listOf(OpticalColorFilter.OFF, OpticalColorFilter.Y2, OpticalColorFilter.O2, OpticalColorFilter.R25)
        val row2 = listOf(OpticalColorFilter.G11, OpticalColorFilter.BM, OpticalColorFilter.ST)
        val discD = if (compact) 32.dp else 40.dp
        val gap = if (compact) 6.dp else 8.dp

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .cncRecessedWell(cornerRadius = 12.dp)
                .padding(if (compact) 8.dp else 10.dp),
            verticalArrangement = Arrangement.spacedBy(gap)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 4.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = tr("E39 光学滤色镜标本盒"),
                    color = PlataMaterialColors.DimEngraving,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.SemiBold,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = 0.8.sp
                )
                Text(
                    text = "${tr("胶卷")} · ${activeRecipe.name}",
                    color = PlataMaterialColors.EngravedLabel.copy(alpha = 0.76f),
                    fontSize = 9.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    fontFamily = FontFamily.Monospace
                )
            }

            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(gap)) {
                row1.forEach { f ->
                    FilterSpecimenSlot(filter = f, diameter = discD, compact = compact, modifier = Modifier.weight(1f))
                }
            }
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(gap)) {
                row2.forEach { f ->
                    FilterSpecimenSlot(filter = f, diameter = discD, compact = compact, modifier = Modifier.weight(1f))
                }
                // Balanced 8th archival specification plaque
                Column(
                    modifier = Modifier
                        .weight(1f)
                        .height(if (compact) 62.dp else 76.dp)
                        .clip(RoundedCornerShape(9.dp))
                        .background(Color.White.copy(alpha = 0.025f))
                        .border(0.6.dp, Color.White.copy(alpha = 0.07f), RoundedCornerShape(9.dp)),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Box(modifier = Modifier.size(4.5.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                        Text(
                            text = "Ag47",
                            color = PlataMaterialColors.EngravedLabel,
                            fontSize = if (compact) 9.5.sp else 10.5.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }
                    Spacer(modifier = Modifier.height(2.dp))
                    Text(
                        text = "E39 · 81λ",
                        color = PlataMaterialColors.DimEngraving,
                        fontSize = if (compact) 7.5.sp else 8.5.sp,
                        fontFamily = FontFamily.Monospace
                    )
                    Text(
                        text = tr("线性光谱"),
                        color = PlataMaterialColors.DimEngraving.copy(alpha = 0.8f),
                        fontSize = if (compact) 8.sp else 8.5.sp
                    )
                }
            }
        }
    }

    @Composable
    fun OpticalDatasheetCard(compact: Boolean) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(11.dp))
                .background(Color(0xFF181716))
                .border(0.7.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(11.dp))
                .padding(if (compact) 10.dp else 12.dp),
            verticalArrangement = Arrangement.spacedBy(if (compact) 6.dp else 8.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                OpticalGlassLensBead(filter = candidateFilter, diameter = 18.dp)
                Text(
                    text = tr(candidateFilter.labelZh),
                    color = Color.White,
                    fontSize = if (compact) 13.sp else 14.5.sp,
                    fontWeight = FontWeight.Bold
                )
                Spacer(modifier = Modifier.weight(1f))
                Text(
                    text = tr(candidateFilter.opticalSpecBadge),
                    color = PlataMaterialColors.SatinSilverLight,
                    fontSize = 9.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    fontFamily = FontFamily.Monospace,
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(Color.White.copy(alpha = 0.07f))
                        .padding(horizontal = 7.dp, vertical = 3.dp)
                )
                Text(
                    text = candidateFilter.filterFactorLabel,
                    color = if (candidateFilter == OpticalColorFilter.OFF) PlataMaterialColors.DimEngraving else Color(0xFFF5D698),
                    fontSize = 9.5.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    modifier = Modifier
                        .clip(RoundedCornerShape(10.dp))
                        .background(Color.Black.copy(alpha = 0.45f))
                        .border(0.6.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(10.dp))
                        .padding(horizontal = 7.dp, vertical = 3.dp)
                )
            }

            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                candidateFilter.toneImpactTags.forEach { (label, delta) ->
                    val arrow = when (delta) {
                        2 -> "↑↑"
                        1 -> "↑"
                        -1 -> "↓"
                        -2 -> "↓↓"
                        else -> "—"
                    }
                    val tint = when {
                        delta > 0 -> Color(0xFFEEE0BA)
                        delta < 0 -> Color(0xFFA2C2E4)
                        else -> PlataMaterialColors.DimEngraving
                    }
                    Row(
                        modifier = Modifier
                            .weight(1f)
                            .clip(RoundedCornerShape(6.dp))
                            .background(Color.Black.copy(alpha = 0.35f))
                            .border(0.6.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(6.dp))
                            .padding(vertical = if (compact) 4.5.dp else 5.5.dp),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = tr(label),
                            color = PlataMaterialColors.EngravedLabel,
                            fontSize = if (compact) 9.5.sp else 10.sp
                        )
                        Spacer(modifier = Modifier.width(4.dp))
                        Text(
                            text = arrow,
                            color = tint,
                            fontSize = if (compact) 9.5.sp else 10.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                }
            }

            Text(
                text = tr(candidateFilter.opticalSummaryZh),
                color = PlataMaterialColors.EngravedLabel.copy(alpha = 0.86f),
                fontSize = if (compact) 11.sp else 12.sp,
                lineHeight = if (compact) 15.sp else 17.sp
            )
        }
    }

    @Composable
    fun BottomMountDock(compact: Boolean) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(if (compact) Color.Transparent else Color(0xFF0E0D0C))
                .padding(
                    horizontal = if (compact) 0.dp else 12.dp,
                    vertical = if (compact) 0.dp else 10.dp
                ),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (candidateFilter != OpticalColorFilter.OFF) {
                Box(
                    modifier = Modifier
                        .height(if (compact) 40.dp else 46.dp)
                        .sculptedKeyBackground(cornerRadius = 10.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .clickable {
                            audio.playSwitchSnap()
                            onMountFilter(OpticalColorFilter.OFF)
                            onDismiss()
                        }
                        .padding(horizontal = 14.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = tr("卸下滤镜"),
                        color = PlataMaterialColors.EngravedLabel,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }

            Row(
                modifier = Modifier
                    .weight(1f)
                    .height(if (compact) 40.dp else 46.dp)
                    .sculptedKeyBackground(cornerRadius = 10.dp, isCrimsonAccented = true)
                    .clip(RoundedCornerShape(10.dp))
                    .clickable {
                        audio.playFilterClick()
                        onMountFilter(candidateFilter)
                        onDismiss()
                    },
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                OpticalGlassLensBead(filter = candidateFilter, diameter = 16.dp)
                Spacer(modifier = Modifier.width(7.dp))
                Text(
                    text = if (candidateFilter == OpticalColorFilter.OFF) {
                        tr("使用无滤镜")
                    } else {
                        "${tr("旋入")} ${tr(candidateFilter.labelZh)}"
                    },
                    color = Color.White,
                    fontSize = 13.5.sp,
                    fontWeight = FontWeight.Bold
                )
            }
        }
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(bgDark)
    ) {
        val isLandscape = maxWidth > maxHeight * 1.05f
        if (isLandscape) {
            Column(modifier = Modifier.fillMaxSize()) {
                SheetHeader()
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f)
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    ComparisonStage(
                        modifier = Modifier
                            .weight(0.54f)
                            .fillMaxHeight()
                    )
                    Column(
                        modifier = Modifier
                            .weight(0.46f)
                            .fillMaxHeight(),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        OpticalFilterCase(compact = true)
                        OpticalDatasheetCard(compact = true)
                        Spacer(modifier = Modifier.weight(1f))
                        BottomMountDock(compact = true)
                    }
                }
            }
        } else {
            val stageH = (maxHeight * 0.34f).coerceIn(210.dp, 300.dp)
            Column(modifier = Modifier.fillMaxSize()) {
                SheetHeader()
                ComparisonStage(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(stageH)
                        .padding(horizontal = 12.dp, vertical = 8.dp)
                )
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f)
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 12.dp, vertical = 4.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    OpticalFilterCase(compact = false)
                    OpticalDatasheetCard(compact = false)
                    Spacer(modifier = Modifier.height(6.dp))
                }
                BottomMountDock(compact = false)
            }
        }
    }
}
