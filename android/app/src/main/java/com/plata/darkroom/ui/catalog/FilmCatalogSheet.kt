package com.plata.darkroom.ui.catalog

import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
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
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.components.CrimsonPilotDot
import com.plata.darkroom.ui.components.FilmBoxArtCard
import com.plata.darkroom.ui.components.PlataGLViewport
import com.plata.darkroom.ui.components.TonalZoneStrip
import com.plata.darkroom.ui.components.anodizedDeckBackground
import com.plata.darkroom.ui.components.cncRecessedWell
import com.plata.darkroom.ui.components.sculptedKeyBackground
import com.plata.darkroom.ui.theme.PlataColors
import kotlin.math.abs
import kotlin.math.roundToInt

private class HorizontalSplitShape(private val fraction: Float) : Shape {
    override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density): Outline {
        val w = (size.width * fraction.coerceIn(0f, 1f))
        return Outline.Rectangle(Rect(0f, 0f, w, size.height))
    }
}

@Composable
fun FilmCatalogSheet(
    recipes: List<FilmRecipe>,
    currentLoadedRecipe: FilmRecipe,
    activeFilter: OpticalColorFilter,
    samplePhoto: Bitmap?,
    userLatestPhoto: Bitmap?,
    maxAutoGain: Float,
    audio: PlataAudioHaptics,
    onSelectRecipe: (FilmRecipe) -> Unit,
    onDeleteCustomRecipe: (String) -> Unit,
    onOpenRecipeImport: () -> Unit,
    onDismiss: () -> Unit
) {
    BackHandler { onDismiss() }

    var candidateId by remember { mutableStateOf(currentLoadedRecipe.id) }
    var compareAgainstNeutral by remember { mutableStateOf(true) }
    var useUserPhoto by remember { mutableStateOf(false) }
    var splitRatio by remember { mutableFloatStateOf(0.50f) }
    var didHitCenter by remember { mutableStateOf(true) }
    var stageWidthPx by remember { mutableFloatStateOf(600f) }

    val candidate = recipes.firstOrNull { it.id == candidateId } ?: currentLoadedRecipe
    val previewBmp = if (useUserPhoto && userLatestPhoto != null) userLatestPhoto else samplePhoto

    val candidateFilter = if (candidate.defaultFilter != OpticalColorFilter.OFF) {
        candidate.defaultFilter
    } else {
        activeFilter
    }
    val leftParams = DarkroomParams.fromRecipe(
        recipe = candidate,
        activeFilter = candidateFilter,
        grainSeed = 23.7f,
        maxAutoGain = maxAutoGain
    )
    val rightParams = if (compareAgainstNeutral) {
        DarkroomParams.NEUTRAL_DIGITAL_REFERENCE.copy(maxAutoGain = maxAutoGain)
    } else {
        DarkroomParams.fromRecipe(
            recipe = currentLoadedRecipe,
            activeFilter = activeFilter,
            grainSeed = 23.7f,
            maxAutoGain = maxAutoGain
        )
    }

    val comparisonStage: @Composable (Modifier) -> Unit = { stageMod ->
        // Live OpenGL ES 3.0 A/B Split Comparison Stage
        Box(
            modifier = stageMod
                .clip(RoundedCornerShape(10.dp))
                .background(Color.Black)
                .border(1.dp, PlataColors.EtchedLine, RoundedCornerShape(10.dp))
                .onSizeChanged { stageWidthPx = it.width.toFloat().coerceAtLeast(1f) }
                .pointerInput(Unit) {
                    detectTapGestures(
                        onDoubleTap = {
                            audio.playVernierZero()
                            splitRatio = 0.50f
                            didHitCenter = true
                        }
                    )
                }
                .pointerInput(Unit) {
                    detectHorizontalDragGestures { change, dragAmount ->
                        change.consume()
                        var next = (splitRatio + dragAmount / stageWidthPx).coerceIn(0.08f, 0.92f)
                        if (abs(next - 0.50f) < 0.022f) {
                            next = 0.50f
                            if (!didHitCenter) {
                                didHitCenter = true
                                audio.playVernierZero()
                            }
                        } else {
                            didHitCenter = false
                        }
                        splitRatio = next
                    }
                }
        ) {
            // Right / B Reference Layer
            PlataGLViewport(
                bitmap = previewBmp,
                params = rightParams,
                useExternalCamera = false,
                modifier = Modifier.fillMaxSize()
            )
            // Left / A Candidate Layer clipped to splitRatio
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .clip(HorizontalSplitShape(splitRatio))
                    .clipToBounds()
            ) {
                PlataGLViewport(
                    bitmap = previewBmp,
                    params = leftParams,
                    useExternalCamera = false,
                    modifier = Modifier.fillMaxSize()
                )
            }

            // Vertical divider line + knurled pill handle
            val dividerX = (stageWidthPx * splitRatio).roundToInt()
            Box(
                modifier = Modifier
                    .offset { IntOffset(dividerX - 1, 0) }
                    .width(2.dp)
                    .fillMaxHeight()
                    .background(Color.White.copy(alpha = 0.85f))
            )
            Box(
                modifier = Modifier
                    .align(Alignment.CenterStart)
                    .offset { IntOffset(dividerX - 18.dp.roundToPx(), 0) }
                    .size(width = 36.dp, height = 28.dp)
                    .clip(RoundedCornerShape(7.dp))
                    .background(Color(0xDD202228))
                    .border(1.dp, PlataColors.BrushedSilver, RoundedCornerShape(7.dp)),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = "◂▸",
                    color = Color.White,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold
                )
            }

            // Top A / B plaques
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(10.dp),
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(5.dp))
                        .background(Color.Black.copy(alpha = 0.78f))
                        .border(0.7.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(5.dp))
                        .padding(horizontal = 8.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    Box(modifier = Modifier.size(5.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                    Text(
                        text = "A · ${candidate.name}",
                        color = Color.White,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                }

                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(5.dp))
                        .background(Color.Black.copy(alpha = 0.78f))
                        .border(0.7.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(5.dp))
                        .padding(horizontal = 8.dp, vertical = 4.dp)
                ) {
                    Text(
                        text = if (compareAgainstNeutral) "B · NEUTRAL B&W" else "B · ${currentLoadedRecipe.name}",
                        color = PlataColors.BrushedSilver,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }

            // Optional source switch (Sample vs My Negative) at bottom-right
            if (userLatestPhoto != null) {
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(8.dp)
                        .clip(RoundedCornerShape(5.dp))
                        .background(Color.Black.copy(alpha = 0.78f))
                        .border(0.7.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(5.dp))
                        .clickable {
                            audio.playSwitchSnap()
                            useUserPhoto = !useUserPhoto
                        }
                        .padding(horizontal = 8.dp, vertical = 4.dp)
                ) {
                    Text(
                        text = if (useUserPhoto) tr("我的底片 ⇄") else tr("标准样片 ⇄"),
                        color = PlataColors.BrushedSilver,
                        fontSize = 9.5.sp
                    )
                }
            }
        }
    }

    val filmListColumn: @Composable (Modifier) -> Unit = { listMod ->
        LazyColumn(
            modifier = listMod,
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            item {
                Text(
                    text = tr("SILVER PRESETS · 10 款银盐黑白预设"),
                    color = PlataColors.TextMuted,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = 1.sp
                )
            }
            items(recipes.filter { !it.isCustom }, key = { it.id }) { stock ->
                FilmCatalogRow(
                    recipe = stock,
                    isCandidate = stock.id == candidate.id,
                    isLoaded = stock.id == currentLoadedRecipe.id,
                    onClick = {
                        audio.playDetentTick()
                        candidateId = stock.id
                    },
                    onDelete = null
                )
            }

            val customs = recipes.filter { it.isCustom }
            if (customs.isNotEmpty()) {
                item {
                    Spacer(modifier = Modifier.height(6.dp))
                    Text(
                        text = tr("DARKROOM CUSTOM RECIPES · 自定义暗房配方"),
                        color = PlataColors.TextMuted,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        letterSpacing = 1.sp
                    )
                }
                items(customs, key = { it.id }) { custom ->
                    FilmCatalogRow(
                        recipe = custom,
                        isCandidate = custom.id == candidate.id,
                        isLoaded = custom.id == currentLoadedRecipe.id,
                        onClick = {
                            audio.playDetentTick()
                            candidateId = custom.id
                        },
                        onDelete = { onDeleteCustomRecipe(custom.id) }
                    )
                }
            }

            item { Spacer(modifier = Modifier.height(10.dp)) }
        }
    }

    val bottomActionBar: @Composable () -> Unit = {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .anodizedDeckBackground(topHairline = true)
                .padding(horizontal = 14.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Box(
                modifier = Modifier
                    .height(48.dp)
                    .width(82.dp)
                    .sculptedKeyBackground(cornerRadius = 10.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .clickable {
                        audio.playFilterClick()
                        onDismiss()
                    },
                contentAlignment = Alignment.Center
            ) {
                Text(text = tr("取消"), color = PlataColors.TextPrimary, fontSize = 13.sp, fontWeight = FontWeight.Medium)
            }

            Row(
                modifier = Modifier
                    .weight(1f)
                    .height(48.dp)
                    .sculptedKeyBackground(cornerRadius = 10.dp, isCrimsonAccented = true)
                    .clip(RoundedCornerShape(10.dp))
                    .clickable {
                        audio.playFilmLoad()
                        onSelectRecipe(candidate)
                        onDismiss()
                    },
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                CrimsonPilotDot(size = 7.dp, glow = true)
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = trf("装入胶卷 · %@", candidate.name),
                    color = Color.White,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1
                )
            }
        }
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(PlataColors.ChassisBlack)
    ) {
        val isTwoColumn = maxWidth > maxHeight || (maxWidth >= 560.dp && maxHeight > 0.dp && (maxWidth / maxHeight) >= 0.72f)

        Column(modifier = Modifier.fillMaxSize()) {
            // Header
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp, vertical = 12.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(modifier = Modifier.size(7.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                    Column {
                        Text(
                            text = "FILM CATALOG",
                            color = Color.White,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 1.6.sp
                        )
                        Text(
                            text = tr("实体胶卷盒 · 实时 OpenGL 风格对比"),
                            color = PlataColors.TextSecondary,
                            fontSize = 10.5.sp
                        )
                    }
                }

                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .background(PlataColors.ChassisElevated)
                            .border(0.8.dp, PlataColors.WarmGoldHighlight.copy(alpha = 0.45f), RoundedCornerShape(8.dp))
                            .clickable {
                                audio.playFilterClick()
                                onOpenRecipeImport()
                            }
                            .padding(horizontal = 9.dp, vertical = 7.dp)
                    ) {
                        Text(
                            text = tr("导入配方"),
                            color = PlataColors.WarmGoldHighlight,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }

                    // Baseline toggle: Neutral B&W vs Current Stock
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(8.dp))
                            .background(PlataColors.ChassisRecessed)
                            .border(0.8.dp, PlataColors.EtchedLine, RoundedCornerShape(8.dp))
                            .padding(2.dp)
                    ) {
                        listOf(false to tr("当前卷"), true to tr("中性灰")).forEach { (isNeutral, label) ->
                            val active = compareAgainstNeutral == isNeutral
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(6.dp))
                                    .background(if (active) PlataColors.ChassisElevated else Color.Transparent)
                                    .clickable {
                                        audio.playSwitchSnap()
                                        compareAgainstNeutral = isNeutral
                                    }
                                    .padding(horizontal = 8.dp, vertical = 6.dp)
                            ) {
                                Text(
                                    text = label,
                                    color = if (active) Color.White else PlataColors.TextMuted,
                                    fontSize = 10.5.sp,
                                    fontWeight = if (active) FontWeight.Bold else FontWeight.Normal
                                )
                            }
                        }
                    }
                }
            }

            if (isTwoColumn) {
                // Two-Column Foldable / Landscape Exhibition Split: Left Massive Live A/B Stage | Right 3D Film Box Shelf
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(horizontal = 14.dp),
                    horizontalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    Column(
                        modifier = Modifier
                            .weight(0.48f)
                            .fillMaxHeight()
                            .padding(bottom = 12.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        comparisonStage(Modifier.fillMaxWidth().weight(1f))
                        bottomActionBar()
                    }
                    filmListColumn(
                        Modifier
                            .weight(0.52f)
                            .fillMaxHeight()
                    )
                }
            } else {
                comparisonStage(
                    Modifier
                        .fillMaxWidth()
                        .height(214.dp)
                        .padding(horizontal = 16.dp)
                )
                Spacer(modifier = Modifier.height(10.dp))
                filmListColumn(
                    Modifier
                        .weight(1f)
                        .fillMaxWidth()
                        .padding(horizontal = 16.dp)
                )
                bottomActionBar()
            }
        }
    }
}

@Composable
private fun FilmCatalogRow(
    recipe: FilmRecipe,
    isCandidate: Boolean,
    isLoaded: Boolean,
    onClick: () -> Unit,
    onDelete: (() -> Unit)?
) {
    val previewParams = remember(recipe) { DarkroomParams.fromRecipe(recipe) }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .sculptedKeyBackground(
                cornerRadius = 11.dp,
                isDepressed = isCandidate,
                accentBorderColor = if (isCandidate) Color.White.copy(alpha = 0.72f) else null
            )
            .clip(RoundedCornerShape(11.dp))
            .clickable(onClick = onClick)
            .padding(10.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        FilmBoxArtCard(recipe = recipe)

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
                        text = recipe.name,
                        color = Color.White,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                    Text(
                        text = recipe.isoLabel,
                        color = PlataColors.TextMuted,
                        fontSize = 10.sp,
                        fontFamily = FontFamily.Monospace
                    )
                }
                if (isLoaded) {
                    Text(
                        text = tr("• 已装入"),
                        color = PlataColors.MechanicalRedGlow,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold
                    )
                } else if (onDelete != null) {
                    Text(
                        text = tr("删除"),
                        color = PlataColors.TextMuted,
                        fontSize = 10.sp,
                        modifier = Modifier.clickable(onClick = onDelete)
                    )
                }
            }

            Text(
                text = "${tr(recipe.displayNameZh)} · ${tr(recipe.subtitle)}",
                color = PlataColors.TextSecondary,
                fontSize = 11.sp,
                lineHeight = 15.sp,
                maxLines = 2
            )

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                TonalZoneStrip(params = previewParams, modifier = Modifier.weight(1f))
                Text(
                    text = tr(recipe.paperTone.labelZh),
                    color = PlataColors.BrushedSilverMid,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Medium
                )
            }
        }
    }
}
