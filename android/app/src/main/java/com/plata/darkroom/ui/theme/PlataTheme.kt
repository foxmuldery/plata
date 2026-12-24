package com.plata.darkroom.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.TextUnit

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

private val PlataBaseTypography = Typography()
private val PlataNoFontPaddingStyle = PlatformTextStyle(includeFontPadding = false)

// Prevent Material3's default 24.sp bodyLarge lineHeight and OEM fontPadding (OPPO Sans / MiSans / etc.)
// from inflating compact 8–12sp mechanical dial labels and clipping them inside instrument wells.
private fun TextStyle.compactUnclipped(): TextStyle = copy(
    lineHeight = TextUnit.Unspecified,
    platformStyle = PlataNoFontPaddingStyle
)

private val PlataTypography = PlataBaseTypography.copy(
    displayLarge = PlataBaseTypography.displayLarge.copy(platformStyle = PlataNoFontPaddingStyle),
    displayMedium = PlataBaseTypography.displayMedium.copy(platformStyle = PlataNoFontPaddingStyle),
    displaySmall = PlataBaseTypography.displaySmall.copy(platformStyle = PlataNoFontPaddingStyle),
    headlineLarge = PlataBaseTypography.headlineLarge.copy(platformStyle = PlataNoFontPaddingStyle),
    headlineMedium = PlataBaseTypography.headlineMedium.copy(platformStyle = PlataNoFontPaddingStyle),
    headlineSmall = PlataBaseTypography.headlineSmall.copy(platformStyle = PlataNoFontPaddingStyle),
    titleLarge = PlataBaseTypography.titleLarge.copy(platformStyle = PlataNoFontPaddingStyle),
    titleMedium = PlataBaseTypography.titleMedium.copy(platformStyle = PlataNoFontPaddingStyle),
    titleSmall = PlataBaseTypography.titleSmall.copy(platformStyle = PlataNoFontPaddingStyle),
    bodyLarge = PlataBaseTypography.bodyLarge.compactUnclipped(),
    bodyMedium = PlataBaseTypography.bodyMedium.compactUnclipped(),
    bodySmall = PlataBaseTypography.bodySmall.compactUnclipped(),
    labelLarge = PlataBaseTypography.labelLarge.compactUnclipped(),
    labelMedium = PlataBaseTypography.labelMedium.compactUnclipped(),
    labelSmall = PlataBaseTypography.labelSmall.compactUnclipped()
)

@Composable
fun PlataTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = PlataDarkColorScheme,
        typography = PlataTypography,
        content = content
    )
}
