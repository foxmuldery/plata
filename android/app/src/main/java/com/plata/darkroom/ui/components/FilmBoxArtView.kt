package com.plata.darkroom.ui.components

import android.content.Context
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.R
import com.plata.darkroom.model.FilmRecipe
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.Locale

private val StudioVitrineMat = Color(0xFF16171B)

/**
 * In-memory pre-downsampled thumbnail cache for 35mm film boxes (maxEdge ~240px)
 * so scrolling the 4-per-shelf smoked-walnut Film Cabinet stays locked at 60fps.
 */
object FilmBoxThumbnailCache {
    private val cache = object : LruCache<Long, ImageBitmap>(32) {}

    private fun cacheKey(@DrawableRes resId: Int, targetPx: Int): Long =
        (resId.toLong() shl 16) or (targetPx.toLong() and 0xFFFFL)

    fun getCached(@DrawableRes resId: Int, targetPx: Int = 240): ImageBitmap? =
        cache.get(cacheKey(resId, targetPx))

    fun decodeSync(context: Context, @DrawableRes resId: Int, targetPx: Int = 240): ImageBitmap? {
        val key = cacheKey(resId, targetPx)
        cache.get(key)?.let { return it }
        return runCatching {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeResource(context.resources, resId, bounds)
            val maxDim = maxOf(bounds.outWidth, bounds.outHeight).coerceAtLeast(1)
            var sample = 1
            while (maxDim / (sample * 2) >= targetPx) {
                sample *= 2
            }
            val opts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = android.graphics.Bitmap.Config.RGB_565
            }
            val bmp = BitmapFactory.decodeResource(context.resources, resId, opts) ?: return null
            val img = bmp.asImageBitmap()
            cache.put(key, img)
            img
        }.getOrNull()
    }
}

@DrawableRes
fun studioBoxDrawableFor(recipe: FilmRecipe): Int = when (recipe.id) {
    "mono_m" -> R.drawable.film_box_mono_m
    "street_hc" -> R.drawable.film_box_street_hc
    "instant_600" -> R.drawable.film_box_instant_600
    "frost_100" -> R.drawable.film_box_frost_100
    "pan_50" -> R.drawable.film_box_pan_50
    "ortho_100" -> R.drawable.film_box_ortho_100
    "street_400" -> R.drawable.film_box_street_400
    "cine_250" -> R.drawable.film_box_cine_250
    "noir_1600" -> R.drawable.film_box_noir_1600
    "grit_3200" -> R.drawable.film_box_grit_3200
    "infra_400" -> R.drawable.film_box_infra_400
    "deep_sky_r25" -> R.drawable.film_box_deep_sky_r25
    "selenium_gallery" -> R.drawable.film_box_selenium_gallery
    "warm_baryta" -> R.drawable.film_box_warm_baryta
    "high_key_air" -> R.drawable.film_box_high_key_air
    else -> R.drawable.film_box_custom_lab
}

@Composable
fun rememberFilmBoxThumbnail(recipe: FilmRecipe, targetPx: Int = 240): ImageBitmap? {
    val context = LocalContext.current.applicationContext
    val resId = studioBoxDrawableFor(recipe)
    var bitmap by remember(resId, targetPx) {
        mutableStateOf(FilmBoxThumbnailCache.getCached(resId, targetPx))
    }
    LaunchedEffect(resId, targetPx) {
        if (bitmap == null) {
            bitmap = withContext(Dispatchers.IO) {
                FilmBoxThumbnailCache.decodeSync(context, resId, targetPx)
            }
        }
    }
    return bitmap
}

/**
 * Displays the bespoke studio-lit 3D 35mm paperboard box + ANSI/ISO 1007 DX-coded
 * metal film canister for each monochrome preset inside a darkroom vitrine frame.
 */
@Composable
fun FilmBoxArtCard(
    recipe: FilmRecipe,
    compact: Boolean = false,
    fillContainer: Boolean = false,
    modifier: Modifier = Modifier
) {
    val shape = RoundedCornerShape(7.dp)
    val thumb = rememberFilmBoxThumbnail(recipe, targetPx = if (compact) 200 else 280)
    val sizeMod = if (fillContainer) {
        modifier
    } else {
        modifier
            .width(if (compact) 108.dp else 120.dp)
            .height(if (compact) 81.dp else 90.dp)
    }

    BoxWithConstraints(
        modifier = sizeMod
            .shadow(elevation = 5.dp, shape = shape, ambientColor = Color.Black, spotColor = Color.Black)
            .clip(shape)
            .background(StudioVitrineMat)
            .border(
                width = 0.75.dp,
                brush = Brush.linearGradient(
                    colors = listOf(
                        Color.White.copy(alpha = 0.14f),
                        Color.White.copy(alpha = 0.04f),
                        Color.Black.copy(alpha = 0.45f)
                    )
                ),
                shape = shape
            ),
        contentAlignment = Alignment.Center
    ) {
        if (thumb != null) {
            Image(
                bitmap = thumb,
                contentDescription = recipe.name,
                contentScale = ContentScale.Fit,
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xFF1A1B20)),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = recipe.name,
                    color = Color.White.copy(alpha = 0.55f),
                    fontSize = 8.sp,
                    fontFamily = FontFamily.Monospace,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1
                )
            }
        }

        if (recipe.isCustom) {
            Column(
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .offset(x = maxWidth * 0.31f, y = maxHeight * 0.34f)
                    .width(maxWidth * 0.28f)
                    .rotate(-2.5f)
            ) {
                Text(
                    text = recipe.name,
                    color = Color(0xFF222222),
                    fontSize = if (compact) 6.sp else 7.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    lineHeight = 7.5.sp
                )
                Text(
                    text = String.format(
                        Locale.US,
                        "H%+.0f S%+.0f G%+.0f",
                        recipe.highlights,
                        recipe.shadows,
                        recipe.grade
                    ),
                    color = Color(0xFF555555),
                    fontSize = if (compact) 4.5.sp else 5.sp,
                    fontWeight = FontWeight.SemiBold,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1,
                    lineHeight = 6.sp
                )
            }
        }
    }
}
