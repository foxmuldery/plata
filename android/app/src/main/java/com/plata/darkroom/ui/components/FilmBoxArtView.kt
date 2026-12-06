package com.plata.darkroom.ui.components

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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.R
import com.plata.darkroom.model.FilmRecipe
import java.util.Locale

private val StudioVitrineMat = Color(0xFF16171B)

@DrawableRes
private fun studioBoxDrawableFor(recipe: FilmRecipe): Int = when (recipe.id) {
    "pan_50" -> R.drawable.film_box_pan_50
    "ortho_100" -> R.drawable.film_box_ortho_100
    "street_400" -> R.drawable.film_box_street_400
    "cine_250" -> R.drawable.film_box_cine_250
    "noir_1600" -> R.drawable.film_box_noir_1600
    "grit_3200" -> R.drawable.film_box_grit_3200
    "deep_sky_r25" -> R.drawable.film_box_deep_sky_r25
    "selenium_gallery" -> R.drawable.film_box_selenium_gallery
    "warm_baryta" -> R.drawable.film_box_warm_baryta
    "high_key_air" -> R.drawable.film_box_high_key_air
    else -> R.drawable.film_box_custom_lab
}

/**
 * 1:1 Android port of iOS FilmBoxArtView.swift (AG47 v2.2.0).
 * Displays the bespoke studio-lit 3D 35mm paperboard box + ANSI/ISO 1007 DX-coded
 * metal film canister for each monochrome preset inside a darkroom vitrine frame.
 */
@Composable
fun FilmBoxArtCard(
    recipe: FilmRecipe,
    compact: Boolean = false,
    modifier: Modifier = Modifier
) {
    val shape = RoundedCornerShape(7.dp)
    val cardWidth = if (compact) 108.dp else 120.dp
    val cardHeight = if (compact) 81.dp else 90.dp

    BoxWithConstraints(
        modifier = modifier
            .width(cardWidth)
            .height(cardHeight)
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
        Image(
            painter = painterResource(id = studioBoxDrawableFor(recipe)),
            contentDescription = recipe.name,
            contentScale = ContentScale.Fit,
            modifier = Modifier.fillMaxSize()
        )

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
                    fontSize = if (compact) 6.5.sp else 7.2.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    lineHeight = 8.sp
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
                    fontSize = if (compact) 4.8.sp else 5.2.sp,
                    fontWeight = FontWeight.SemiBold,
                    fontFamily = FontFamily.Monospace,
                    maxLines = 1,
                    lineHeight = 6.5.sp
                )
            }
        }
    }
}
