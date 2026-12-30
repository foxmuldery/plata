package com.plata.darkroom.ui.components

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.unit.dp
import com.plata.darkroom.model.PaperTone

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
    val conePeak = if (isGallerySpotlight) 0.22f else 0.14f

    Canvas(modifier = modifier.fillMaxSize()) {
        val cx = size.width * 0.5f
        val topW = 54.dp.toPx()
        val botW = size.width * (if (isGallerySpotlight) 0.50f else 0.44f)
        val coneH = size.height * (if (isGallerySpotlight) 0.56f else 0.40f)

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
