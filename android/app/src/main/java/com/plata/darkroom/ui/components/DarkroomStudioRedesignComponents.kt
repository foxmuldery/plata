package com.plata.darkroom.ui.components

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas as AndroidCanvas
import android.graphics.ColorMatrix as AndroidColorMatrix
import android.graphics.ColorMatrixColorFilter
import android.graphics.Paint
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.gl.PlataOffscreenExporter
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.EaselAspectRatio
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintMatStyle
import com.plata.darkroom.model.tr
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/**
 * Subtle top-edge optical lamp wash matching iOS DynamicIslandLampOverlay fallback on
 * punch-hole / standard Android displays (zero hanging fixture taking vertical height!).
 */
@Composable
fun AndroidStudioTopLightOverlay(
    isGallerySpotlight: Boolean,
    paperTone: PaperTone = PaperTone.SILVER,
    modifier: Modifier = Modifier
) {
    val targetLip = when {
        isGallerySpotlight -> Color(0xFFFFE4AE)
        paperTone == PaperTone.SELENIUM -> Color(0xFFE0D6DC)
        paperTone == PaperTone.WARM -> Color(0xFFF3E0C0)
        else -> Color(0xFFE8E6E0)
    }
    val lipColor by animateColorAsState(
        targetValue = targetLip,
        animationSpec = tween(durationMillis = 260),
        label = "studio_top_lip_color"
    )
    val conePeak = if (isGallerySpotlight) 0.24f else 0.13f

    Canvas(modifier = modifier.fillMaxSize()) {
        val cx = size.width * 0.5f
        val topW = 54.dp.toPx()
        val botW = size.width * (if (isGallerySpotlight) 0.52f else 0.44f)
        val coneH = size.height * (if (isGallerySpotlight) 0.58f else 0.40f)

        val conePath = Path().apply {
            moveTo(cx - topW, 0f)
            lineTo(cx + topW, 0f)
            lineTo(cx + botW, coneH)
            lineTo(cx - botW, coneH)
            close()
        }
        drawPath(
            path = conePath,
            brush = Brush.verticalGradient(
                0.00f to lipColor.copy(alpha = conePeak),
                0.36f to lipColor.copy(alpha = conePeak * 0.42f),
                0.76f to lipColor.copy(alpha = conePeak * 0.10f),
                1.00f to Color.Transparent,
                startY = 0f,
                endY = coneH
            )
        )
        drawCircle(
            brush = Brush.radialGradient(
                0.0f to lipColor.copy(alpha = conePeak * 0.85f),
                0.6f to lipColor.copy(alpha = conePeak * 0.22f),
                1.0f to Color.Transparent,
                center = Offset(cx, 0f),
                radius = size.width * 0.42f
            ),
            radius = size.width * 0.42f,
            center = Offset(cx, 0f)
        )
        // Thin top-bezel optical slit glow
        drawRect(
            brush = Brush.horizontalGradient(
                0.0f to Color.Transparent,
                0.5f to lipColor.copy(alpha = 0.65f),
                1.0f to Color.Transparent,
                startX = cx - 44.dp.toPx(),
                endX = cx + 44.dp.toPx()
            ),
            topLeft = Offset(cx - 44.dp.toPx(), 0f),
            size = androidx.compose.ui.geometry.Size(88.dp.toPx(), 1.8.dp.toPx())
        )
    }
}

private fun makeDownsampledGrayBitmap(src: Bitmap, maxEdge: Int = 144): Bitmap? {
    if (src.isRecycled) return null
    val sw = src.width.coerceAtLeast(1)
    val sh = src.height.coerceAtLeast(1)
    val scale = (maxEdge.toFloat() / maxOf(sw, sh).toFloat()).coerceAtMost(1f)
    val dw = (sw * scale).roundToInt().coerceAtLeast(16)
    val dh = (sh * scale).roundToInt().coerceAtLeast(16)
    val scaled = runCatching { Bitmap.createScaledBitmap(src, dw, dh, true) }.getOrNull() ?: return null
    val out = Bitmap.createBitmap(dw, dh, Bitmap.Config.ARGB_8888)
    val canvas = AndroidCanvas(out)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    val cm = AndroidColorMatrix().apply { setSaturation(0f) }
    paint.colorFilter = ColorMatrixColorFilter(cm)
    canvas.drawBitmap(scaled, 0f, 0f, paint)
    if (scaled !== src && !scaled.isRecycled) scaled.recycle()
    return out
}

/**
 * Proposal C calm meta row + 1-tap horizontal live film strip replacing the dropdown & aspect-ratio bar.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun DarkroomLiveFilmStrip(
    currentNegative: Bitmap?,
    params: DarkroomParams,
    physicalFilms: List<FilmRecipe>,
    stockDisplayName: String,
    activeNegativeIndex: Int,
    negativeCount: Int,
    isStockUnlocked: (String) -> Boolean,
    onSelectFilm: (FilmRecipe) -> Unit,
    onOpenFilmCatalog: () -> Unit,
    onSelectAspectRatio: (EaselAspectRatio) -> Unit,
    onCycleColorFilter: () -> Unit,
    onOpenFilterCatalog: () -> Unit,
    onStepNegative: (Int) -> Unit,
    modifier: Modifier = Modifier
) {
    val context: Context = LocalContext.current
    val warmIvory = Color(0xFFEAE5DC)
    val mutedCrimson = Color(0xFFA83232)
    val lockedGold = Color(0xFFD6C094)

    var showAspectMenu by remember { mutableStateOf(false) }
    val thumbMap = remember { mutableStateMapOf<String, Bitmap>() }
    var fallbackGray by remember { mutableStateOf<Bitmap?>(null) }

    val negKey = currentNegative?.generationId ?: -1
    LaunchedEffect(negKey, params.colorFilter, physicalFilms.map { it.id }) {
        val src = currentNegative ?: return@LaunchedEffect
        if (src.isRecycled) return@LaunchedEffect
        val tiny = withContext(Dispatchers.Default) { makeDownsampledGrayBitmap(src, 144) }
        fallbackGray = tiny
        if (tiny == null) return@LaunchedEffect
        val baseTiny = withContext(Dispatchers.Default) {
            val sw = src.width.coerceAtLeast(1)
            val sh = src.height.coerceAtLeast(1)
            val scale = (144f / maxOf(sw, sh).toFloat()).coerceAtMost(1f)
            runCatching {
                Bitmap.createScaledBitmap(
                    src,
                    (sw * scale).roundToInt().coerceAtLeast(16),
                    (sh * scale).roundToInt().coerceAtLeast(16),
                    true
                )
            }.getOrNull()
        } ?: return@LaunchedEffect

        for (stock in physicalFilms) {
            val effectiveFilter = if (params.colorFilter != OpticalColorFilter.OFF) params.colorFilter else stock.defaultFilter
            val previewParams = DarkroomParams.fromRecipe(
                recipe = stock,
                activeFilter = effectiveFilter,
                aspectRatio = EaselAspectRatio.RATIO_3_4,
                paperBorder = false,
                grainSeed = 42f,
                maxAutoGain = 1.0f
            ).copy(matStyle = PrintMatStyle.FULL_BLEED)
            val rendered = withContext(Dispatchers.IO) {
                PlataOffscreenExporter.renderDevelopedPreviewBitmap(context, baseTiny, previewParams, maxLongEdge = 128)
            }
            if (rendered != null) {
                thumbMap[stock.id] = rendered
            }
        }
    }

    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(7.dp)
    ) {
        // Single quiet meta row: [Film Name · CODE  全部胶卷 ›]   [1/N] [3:4] [无滤镜]
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            Row(
                modifier = Modifier
                    .weight(1f)
                    .heightIn(min = 30.dp)
                    .clickable { onOpenFilmCatalog() },
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Text(
                    text = stockDisplayName,
                    color = warmIvory,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                if (stockDisplayName != params.baseRecipeName) {
                    Text(
                        text = "· ${params.baseRecipeName}",
                        color = PlataMaterialColors.DimEngraving,
                        fontSize = 9.2.sp,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1
                    )
                }
                Text(
                    text = "${tr("全部胶卷")} ›",
                    color = PlataMaterialColors.SatinSilverMid,
                    fontSize = 9.6.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1
                )
            }

            if (negativeCount > 1) {
                val clampedIdx = activeNegativeIndex.coerceIn(0, negativeCount - 1)
                Row(
                    modifier = Modifier
                        .height(25.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(Color.White.copy(alpha = 0.05f))
                        .border(0.6.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(6.dp))
                        .padding(horizontal = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(2.dp)
                ) {
                    Text(
                        text = "‹",
                        color = if (clampedIdx > 0) warmIvory else PlataMaterialColors.DimEngraving.copy(alpha = 0.35f),
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier
                            .clickable(enabled = clampedIdx > 0) { onStepNegative(-1) }
                            .padding(horizontal = 4.dp)
                    )
                    Text(
                        text = "${clampedIdx + 1}/$negativeCount",
                        color = PlataMaterialColors.SatinSilverLight,
                        fontSize = 9.2.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                    Text(
                        text = "›",
                        color = if (clampedIdx + 1 < negativeCount) warmIvory else PlataMaterialColors.DimEngraving.copy(alpha = 0.35f),
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier
                            .clickable(enabled = clampedIdx + 1 < negativeCount) { onStepNegative(1) }
                            .padding(horizontal = 4.dp)
                    )
                }
            }

            Box {
                Box(
                    modifier = Modifier
                        .height(25.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(Color.White.copy(alpha = 0.05f))
                        .border(0.6.dp, Color.White.copy(alpha = 0.15f), RoundedCornerShape(6.dp))
                        .clickable { showAspectMenu = true }
                        .padding(horizontal = 8.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = params.aspectRatio.label,
                        color = warmIvory.copy(alpha = 0.92f),
                        fontSize = 9.8.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                }
                DropdownMenu(
                    expanded = showAspectMenu,
                    onDismissRequest = { showAspectMenu = false }
                ) {
                    EaselAspectRatio.entries.forEach { ratio ->
                        DropdownMenuItem(
                            text = {
                                Text(
                                    text = if (ratio == params.aspectRatio) "✓ ${ratio.label}" else ratio.label,
                                    fontFamily = FontFamily.Monospace
                                )
                            },
                            onClick = {
                                showAspectMenu = false
                                onSelectAspectRatio(ratio)
                            }
                        )
                    }
                }
            }

            Row(
                modifier = Modifier
                    .height(25.dp)
                    .clip(RoundedCornerShape(6.dp))
                    .background(Color.White.copy(alpha = if (params.colorFilter == OpticalColorFilter.OFF) 0.04f else 0.10f))
                    .border(
                        0.6.dp,
                        Color.White.copy(alpha = if (params.colorFilter == OpticalColorFilter.OFF) 0.13f else 0.28f),
                        RoundedCornerShape(6.dp)
                    )
                    .combinedClickable(
                        onClick = onCycleColorFilter,
                        onLongClick = onOpenFilterCatalog
                    )
                    .padding(horizontal = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                if (params.colorFilter != OpticalColorFilter.OFF) {
                    OpticalGlassLensBead(filter = params.colorFilter, diameter = 9.dp)
                }
                Text(
                    text = tr(params.colorFilter.labelZh),
                    color = if (params.colorFilter == OpticalColorFilter.OFF) PlataMaterialColors.EngravedLabel else warmIvory,
                    fontSize = 9.8.sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1
                )
            }
        }

        // Horizontal 8-film live thumbnail strip with smooth right-edge fade mask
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
                .horizontalScroll(rememberScrollState()),
            horizontalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            physicalFilms.forEach { stock ->
                val isSelected = stock.id == params.baseRecipeId
                val unlocked = isStockUnlocked(stock.id)
                val bmp = thumbMap[stock.id] ?: fallbackGray
                val shortLabel = run {
                    val localized = tr(stock.displayNameZh)
                    val spaceIdx = localized.indexOf(' ')
                    if (spaceIdx >= 2 && localized.any { it.code > 0x4E00 }) {
                        "${localized.take(2)} ${localized.substring(spaceIdx + 1)}"
                    } else {
                        stock.name
                    }
                }
                Column(
                    modifier = Modifier
                        .width(64.dp)
                        .clickable { onSelectFilm(stock) },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(4.5.dp)
                ) {
                    Box(
                        modifier = Modifier
                            .size(width = 62.dp, height = 74.dp)
                            .clip(RoundedCornerShape(7.dp))
                            .background(Color(0xFF242426))
                            .border(
                                width = if (isSelected) 1.35.dp else 0.6.dp,
                                color = if (isSelected) warmIvory else Color.White.copy(alpha = 0.11f),
                                shape = RoundedCornerShape(7.dp)
                            )
                    ) {
                        if (bmp != null && !bmp.isRecycled) {
                            Image(
                                bitmap = bmp.asImageBitmap(),
                                contentDescription = tr(stock.displayNameZh),
                                contentScale = ContentScale.Crop,
                                modifier = Modifier
                                    .fillMaxSize()
                                    .alpha(if (unlocked) 1f else 0.78f)
                            )
                        }
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(3.dp)
                    ) {
                        if (isSelected) {
                            Box(
                                modifier = Modifier
                                    .size(4.dp)
                                    .clip(CircleShape)
                                    .background(mutedCrimson)
                            )
                        } else if (!unlocked) {
                            Icon(
                                imageVector = Icons.Outlined.Lock,
                                contentDescription = null,
                                tint = lockedGold.copy(alpha = 0.85f),
                                modifier = Modifier.size(8.dp)
                            )
                        }
                        Text(
                            text = shortLabel,
                            color = if (isSelected) warmIvory else PlataMaterialColors.DimEngraving,
                            fontSize = 9.2.sp,
                            fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
            Spacer(modifier = Modifier.width(6.dp))
        }
    }
}

enum class PrintRoomDockedDrawer {
    CROP,
    PLAQUE,
    SPEC
}

/**
 * Borderless thin-icon button for Proposal B Framing Studio bottom tool dock.
 */
@Composable
fun PrintRoomMinimalDockButton(
    icon: ImageVector,
    label: String,
    isActive: Boolean = false,
    isLoading: Boolean = false,
    enabled: Boolean = true,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val warmIvory = Color(0xFFEAE5DC)
    val mutedSilver = Color(0xFFA29C93)
    Column(
        modifier = modifier
            .heightIn(min = 46.dp)
            .alpha(if (enabled) 1f else 0.45f)
            .clickable(enabled = enabled, onClick = onClick)
            .padding(vertical = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(3.dp)
    ) {
        Box(modifier = Modifier.height(22.dp), contentAlignment = Alignment.Center) {
            if (isLoading) {
                CircularProgressIndicator(
                    modifier = Modifier.size(16.dp),
                    strokeWidth = 1.6.dp,
                    color = warmIvory
                )
            } else {
                Icon(
                    imageVector = icon,
                    contentDescription = label,
                    tint = if (isActive) warmIvory else mutedSilver,
                    modifier = Modifier.size(19.dp)
                )
            }
        }
        Text(
            text = label,
            color = if (isActive) warmIvory else mutedSilver.copy(alpha = 0.92f),
            fontSize = 9.8.sp,
            fontWeight = if (isActive) FontWeight.SemiBold else FontWeight.Normal,
            maxLines = 1
        )
    }
}
