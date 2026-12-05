package com.plata.darkroom.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

object PlataColors {
    val ChassisBlack = Color(0xFF141518)
    val ChassisPanel = Color(0xFF1A1B1F)
    val ChassisElevated = Color(0xFF26282E)
    val ChassisRecessed = Color(0xFF0A0B0D)

    val BrushedSilver = Color(0xFFDCDCE0)
    val BrushedSilverMid = Color(0xFF9E9EA6)
    val BrushedSilverDark = Color(0xFF56565E)
    val EtchedLine = Color(0xFF32343B)

    val MechanicalRed = Color(0xFFC8232C)
    val MechanicalRedGlow = Color(0xFFE5303A)
    val MechanicalRedDark = Color(0xFF7D161C)
    val WarmGoldHighlight = Color(0xFFF6E7C6)
    val AmberWarn = Color(0xFFF5A324)

    val TextPrimary = Color(0xFFF2F2F4)
    val TextSecondary = Color(0xFFA0A2AA)
    val TextMuted = Color(0xFF6B6D76)
}

private val PlataDarkColorScheme = darkColorScheme(
    primary = PlataColors.MechanicalRed,
    onPrimary = Color.White,
    secondary = PlataColors.BrushedSilver,
    onSecondary = PlataColors.ChassisBlack,
    background = PlataColors.ChassisBlack,
    onBackground = PlataColors.TextPrimary,
    surface = PlataColors.ChassisPanel,
    onSurface = PlataColors.TextPrimary,
    surfaceVariant = PlataColors.ChassisElevated,
    onSurfaceVariant = PlataColors.TextSecondary,
    outline = PlataColors.EtchedLine
)

@Composable
fun PlataTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = PlataDarkColorScheme,
        content = content
    )
}
