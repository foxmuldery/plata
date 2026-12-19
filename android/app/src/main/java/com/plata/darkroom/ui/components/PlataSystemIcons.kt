package com.plata.darkroom.ui.components

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.unit.dp

/**
 * Inlined Material 24dp vector icons for the camera flash key so the app does not need to bundle
 * the 11,400-class `material-icons-extended` artifact.
 */
internal object PlataSystemIcons {
    val FlashOn: ImageVector by lazy {
        ImageVector.Builder(
            name = "FlashOn",
            defaultWidth = 24.dp,
            defaultHeight = 24.dp,
            viewportWidth = 24f,
            viewportHeight = 24f
        ).apply {
            path(fill = SolidColor(Color.Black), pathFillType = PathFillType.NonZero) {
                moveTo(7f, 2f)
                verticalLineToRelative(11f)
                horizontalLineToRelative(3f)
                verticalLineToRelative(9f)
                lineToRelative(7f, -12f)
                horizontalLineToRelative(-4f)
                lineToRelative(4f, -8f)
                close()
            }
        }.build()
    }

    val FlashOff: ImageVector by lazy {
        ImageVector.Builder(
            name = "FlashOff",
            defaultWidth = 24.dp,
            defaultHeight = 24.dp,
            viewportWidth = 24f,
            viewportHeight = 24f
        ).apply {
            path(fill = SolidColor(Color.Black), pathFillType = PathFillType.NonZero) {
                moveTo(3.27f, 3f)
                lineTo(2f, 4.27f)
                lineToRelative(5f, 5f)
                verticalLineTo(13f)
                horizontalLineToRelative(3f)
                verticalLineToRelative(9f)
                lineToRelative(3.58f, -6.14f)
                lineTo(17.73f, 20f)
                lineTo(19f, 18.73f)
                lineTo(3.27f, 3f)
                close()
                moveTo(17f, 10f)
                horizontalLineToRelative(-4f)
                lineToRelative(4f, -8f)
                horizontalLineTo(7f)
                verticalLineToRelative(2.18f)
                lineToRelative(8.46f, 8.46f)
                lineTo(17f, 10f)
                close()
            }
        }.build()
    }

    val FlashAuto: ImageVector by lazy {
        ImageVector.Builder(
            name = "FlashAuto",
            defaultWidth = 24.dp,
            defaultHeight = 24.dp,
            viewportWidth = 24f,
            viewportHeight = 24f
        ).apply {
            path(fill = SolidColor(Color.Black), pathFillType = PathFillType.NonZero) {
                moveTo(3f, 2f)
                verticalLineToRelative(12f)
                horizontalLineToRelative(3f)
                verticalLineToRelative(9f)
                lineToRelative(7f, -12f)
                horizontalLineTo(9f)
                lineToRelative(4f, -9f)
                horizontalLineTo(3f)
                close()
                moveTo(19f, 2f)
                horizontalLineToRelative(-2f)
                lineToRelative(-3.2f, 9f)
                horizontalLineToRelative(1.9f)
                lineToRelative(0.7f, -2f)
                horizontalLineToRelative(3.2f)
                lineToRelative(0.7f, 2f)
                horizontalLineToRelative(1.9f)
                lineTo(19f, 2f)
                close()
                moveTo(16.85f, 7.65f)
                lineTo(18f, 4f)
                lineToRelative(1.15f, 3.65f)
                horizontalLineToRelative(-2.3f)
                close()
            }
        }.build()
    }
}
