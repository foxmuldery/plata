package com.plata.darkroom.ui.components

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.data.RecipeRepository
import com.plata.darkroom.model.AppLanguage
import com.plata.darkroom.model.LocalAppLanguage
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.theme.PlataColors

private val WarmTitaniumGold = Color(0xFFE2C894)

sealed class Ag47PaywallContext {
    data object General : Ag47PaywallContext()
    data class ProFilm(val code: String) : Ag47PaywallContext()
    data class ProFilter(val title: String) : Ag47PaywallContext()
    data class ProMount(val name: String) : Ag47PaywallContext()
    data class MemorySlot(val label: String) : Ag47PaywallContext()
    data object RecipeCard : Ag47PaywallContext()
    data object BrandStamp : Ag47PaywallContext()
    data object DarkroomPrints : Ag47PaywallContext()
    data object CustomRecipe : Ag47PaywallContext()

    @Composable
    fun pillTag(): String = when (this) {
        General -> tr("Ag47+ · 一次永久买断")
        is ProFilm -> trf("正在试看 %@ · Ag47+ 银盐胶卷", code)
        is ProFilter -> trf("正在试看 %@ · Ag47+ 光学玻璃", title)
        is ProMount -> trf("正在预览 %@ · Ag47+ 博物馆装裱", name)
        is MemorySlot -> trf("%@ · Ag47+ 机身记忆档", label)
        RecipeCard -> tr("Ag47+ 双图流 · 暗房配方卡与色卡")
        BrandStamp -> tr("Ag47+ 纯净落款 · 隐藏 • Ag47 标识")
        DarkroomPrints -> tr("试印相纸盒已用完 · 无限暗房冲印")
        CustomRecipe -> tr("Ag47+ 自定义配方 · 回流相机滚轮")
    }

    @Composable
    fun headline(): String = when (this) {
        General -> tr("一次买断 · 永久拥有完整银盐暗房")
        is ProFilm -> trf("解锁 %@ 与全系 81λ 银盐乳剂", code)
        is ProFilter -> trf("解锁 %@ 与特种光学玻璃滤镜", title)
        is ProMount -> trf("解锁「%@」与全部 7 款博物馆装裱", name)
        is MemorySlot -> trf("解锁 %@ 与完整 M1–M3 机身记忆档", label)
        RecipeCard -> tr("解锁专属 Ag47-R1 配方卡与 7 阶色卡")
        BrandStamp -> tr("解锁纯净无落款展陈与自定义作者署名")
        DarkroomPrints -> tr("解锁无限量机械银盐暗房冲印")
        CustomRecipe -> tr("解锁无限自定义配方并回流相机主滚轮")
    }
}

/**
 * Refined German-industrial micro-plaque badge indicating a PRO-locked item that remains 100% live-previewable.
 * Warm champagne-titanium engraved hairline on matte obsidian — zero garish gold crowns.
 */
@Composable
fun Ag47ProMicroBadge(
    compact: Boolean = false,
    showLock: Boolean = false,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier
            .clip(RoundedCornerShape(4.dp))
            .background(Color.Black.copy(alpha = 0.84f))
            .border(0.65.dp, WarmTitaniumGold.copy(alpha = 0.56f), RoundedCornerShape(4.dp))
            .padding(
                horizontal = if (compact) 4.dp else 5.5.dp,
                vertical = if (compact) 1.5.dp else 2.dp
            ),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(if (compact) 2.dp else 3.dp)
    ) {
        if (showLock) {
            Text(
                text = "▪",
                color = WarmTitaniumGold,
                fontSize = if (compact) 6.5.sp else 7.5.sp,
                fontWeight = FontWeight.Black
            )
        } else {
            Box(
                modifier = Modifier
                    .size(if (compact) 3.dp else 3.8.dp)
                    .clip(CircleShape)
                    .background(WarmTitaniumGold)
            )
        }
        Text(
            text = "Ag+",
            color = WarmTitaniumGold,
            fontSize = if (compact) 6.8.sp else 7.8.sp,
            fontWeight = FontWeight.ExtraBold,
            fontFamily = FontFamily.Monospace,
            letterSpacing = 0.5.sp,
            maxLines = 1
        )
    }
}

/**
 * Non-intrusive live-viewfinder floating pill shown ONLY when a Free user is actively live-previewing
 * a PRO silver-gelatin film or PRO optical glass filter.
 */
@Composable
fun Ag47ProPreviewFloatingPill(
    label: String,
    onTapUnlock: () -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier
            .clip(RoundedCornerShape(50))
            .background(Color.Black.copy(alpha = 0.78f))
            .border(0.7.dp, WarmTitaniumGold.copy(alpha = 0.45f), RoundedCornerShape(50))
            .clickable { onTapUnlock() }
            .padding(start = 6.dp, end = 5.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Ag47ProMicroBadge(compact = true, showLock = true)
        Text(
            text = label,
            color = Color.White.copy(alpha = 0.94f),
            fontSize = 10.sp,
            fontWeight = FontWeight.SemiBold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        Text(
            text = tr("解锁拍下"),
            color = Color.White,
            fontSize = 9.5.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier
                .clip(RoundedCornerShape(50))
                .background(PlataColors.MechanicalRed)
                .padding(horizontal = 7.dp, vertical = 2.dp)
        )
    }
}

/**
 * Context-aware German precision industrial one-time buyout overlay for Ag47 PRO (Android 1:1 with iOS).
 * Zero subscription, single non-consumable buyout (`com.plata.darkroom.pro`), Family Sharing OFF.
 */
@Composable
fun Ag47PaywallSheet(
    context: Ag47PaywallContext,
    remainingFreePrints: Int,
    isSimulatedFreeTier: Boolean,
    audio: PlataAudioHaptics,
    onPurchasePro: () -> Unit,
    onRestorePurchases: () -> Unit,
    onDismiss: () -> Unit
) {
    BackHandler { onDismiss() }
    val resolvedLang = LocalAppLanguage.current.resolvedConcrete()
    val isZh = resolvedLang == AppLanguage.ZH_HANS || resolvedLang == AppLanguage.ZH_HANT
    val priceLabel = if (isZh) "¥48" else "$9.99"
    val regularLabel = if (isZh) "¥68" else "$14.99"

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF141518))
    ) {
        // Top header bar
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 18.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                CrimsonPilotDot(size = 6.5.dp, glow = true)
                Text(
                    text = "Ag47+",
                    color = PlataMaterialColors.EngravedLabel,
                    fontSize = 12.5.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = 0.8.sp
                )
            }
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .sculptedKeyBackground(cornerRadius = 8.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .clickable {
                        audio.playFilterClick()
                        onDismiss()
                    },
                contentAlignment = Alignment.Center
            ) {
                Text("✕", color = PlataColors.BrushedSilver, fontSize = 12.sp, fontWeight = FontWeight.Bold)
            }
        }

        // Scrollable content
        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            // Context-Aware Hero Plaque
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(Color.Black.copy(alpha = 0.55f))
                        .border(0.7.dp, WarmTitaniumGold.copy(alpha = 0.42f), RoundedCornerShape(50))
                        .padding(horizontal = 10.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    Box(modifier = Modifier.size(4.5.dp).clip(CircleShape).background(WarmTitaniumGold))
                    Text(
                        text = context.pillTag(),
                        color = WarmTitaniumGold,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                Text(
                    text = context.headline(),
                    color = Color.White,
                    fontSize = 19.sp,
                    fontWeight = FontWeight.Bold,
                    textAlign = TextAlign.Center,
                    lineHeight = 25.sp
                )

                Text(
                    text = tr("彻底零订阅 · 无月费 · 无云端账号 · 81λ 线性物理银盐本地渲染"),
                    color = PlataColors.TextMuted,
                    fontSize = 11.sp,
                    textAlign = TextAlign.Center
                )
            }

            // Price & Trial Paper Box Card
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(13.dp))
                    .background(
                        Brush.linearGradient(
                            listOf(Color(0xB82E1416), Color(0xFF161517))
                        )
                    )
                    .border(0.9.dp, PlataColors.MechanicalRed.copy(alpha = 0.45f), RoundedCornerShape(13.dp))
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.Bottom,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        text = priceLabel,
                        color = Color.White,
                        fontSize = 30.sp,
                        fontWeight = FontWeight.Black,
                        fontFamily = FontFamily.Monospace
                    )
                    Text(
                        text = trf("原价 %@", regularLabel),
                        color = PlataColors.TextMuted,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace,
                        textDecoration = TextDecoration.LineThrough,
                        modifier = Modifier.padding(bottom = 4.dp)
                    )
                    Spacer(modifier = Modifier.weight(1f))
                    Text(
                        text = tr("一次性买断"),
                        color = Color.White,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier
                            .padding(bottom = 4.dp)
                            .clip(RoundedCornerShape(50))
                            .background(PlataColors.MechanicalRed)
                            .padding(horizontal = 8.dp, vertical = 3.5.dp)
                    )
                }

                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(Color.Black.copy(alpha = 0.42f))
                        .padding(horizontal = 10.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    CrimsonPilotDot(size = 5.5.dp, glow = false)
                    Text(
                        text = trf("暗房试印相纸盒 · 剩余 %d / %d 张", remainingFreePrints, RecipeRepository.MAX_FREE_PRINTS),
                        color = PlataColors.BrushedSilver,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.SemiBold,
                        fontFamily = FontFamily.Monospace
                    )
                    Spacer(modifier = Modifier.weight(1f))
                    Text(
                        text = tr("永久有效"),
                        color = WarmTitaniumGold,
                        fontSize = 10.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }

            // 4 Grouped High-Impact Entitlements (Covering All 7 PRO Points)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(13.dp))
                    .background(Color(0xFF0A0B0D))
                    .border(0.8.dp, Color.White.copy(alpha = 0.11f), RoundedCornerShape(13.dp))
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(11.dp)
            ) {
                PaywallFeatureRow(
                    badge = "81λ",
                    title = tr("全系 8 卷 81λ 银盐胶卷 + 6 片光学玻璃"),
                    detail = tr("解锁 5 款专业银盐胶卷（含 720nm INFRA 400、GRIT 3200）与 3 片特种滤镜（R25 暴风红 / BM 黑柔 / ST 星芒）")
                )
                Box(modifier = Modifier.fillMaxWidth().height(0.6.dp).background(Color.White.copy(alpha = 0.07f)))
                PaywallFeatureRow(
                    badge = "M3",
                    title = tr("无限机械暗房 · 自定义配方 · M1–M3 记忆档"),
                    detail = tr("无限量银盐冲印（局部加减光 / 4 种化学显影 / 硒暖调色），无限保存自定义配方回流相机滚轮，解锁全部 M1–M3 机身记忆档")
                )
                Box(modifier = Modifier.fillMaxWidth().height(0.6.dp).background(Color.White.copy(alpha = 0.07f)))
                PaywallFeatureRow(
                    badge = "MAT",
                    title = tr("7 款博物馆装裱 · 自由去除 • Ag47 标识"),
                    detail = tr("解锁手工锉边、135 齿孔、暗房黑卡、典藏双线、即影展片 5 款高阶装裱；可一键隐藏边框 • Ag47 厂牌落款或定制个人署名（满幅原图永远零水印）")
                )
                Box(modifier = Modifier.fillMaxWidth().height(0.6.dp).background(Color.White.copy(alpha = 0.07f)))
                PaywallFeatureRow(
                    badge = "QR",
                    title = tr("专属 Ag47-R1 暗房配方卡与 7 阶色卡"),
                    detail = tr("双图流一键导出可扫码暗房配方卡与银盐影调色卡；扫码导入他人配方卡永久免费")
                )
            }

            if (isSimulatedFreeTier && !RecipeRepository.PAYWALL_ENABLED) {
                Text(
                    text = tr("当前为测试版「模拟免费视角」预览，点下方按钮将直接切回完整解锁态"),
                    color = WarmTitaniumGold.copy(alpha = 0.9f),
                    fontSize = 10.5.sp,
                    textAlign = TextAlign.Center
                )
            }
            Spacer(modifier = Modifier.height(6.dp))
        }

        // Bottom Fixed Purchase CTA Dock
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(Color(0xFF0E0E10))
                .border(0.6.dp, Color.White.copy(alpha = 0.08f))
                .padding(horizontal = 18.dp, vertical = 12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(48.dp)
                    .clip(RoundedCornerShape(12.dp))
                    .background(
                        Brush.verticalGradient(listOf(PlataColors.MechanicalRed, Color(0xFF9E1820)))
                    )
                    .border(0.7.dp, Color.White.copy(alpha = 0.24f), RoundedCornerShape(12.dp))
                    .clickable {
                        audio.playFilmLoad()
                        onPurchasePro()
                    },
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                CrimsonPilotDot(size = 6.dp, glow = false)
                Spacer(modifier = Modifier.size(8.dp))
                Text(
                    text = trf("一次永久买断 · %@", priceLabel),
                    color = Color.White,
                    fontSize = 15.sp,
                    fontWeight = FontWeight.Bold
                )
            }

            Row(
                horizontalArrangement = Arrangement.spacedBy(28.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = tr("恢复购买"),
                    color = PlataColors.TextMuted,
                    fontSize = 12.sp,
                    modifier = Modifier.clickable {
                        audio.playFilterClick()
                        onRestorePurchases()
                    }
                )
                Text(
                    text = tr("继续免费试看"),
                    color = PlataColors.TextMuted,
                    fontSize = 12.sp,
                    modifier = Modifier.clickable {
                        audio.playFilterClick()
                        onDismiss()
                    }
                )
            }
        }
    }
}

@Composable
private fun PaywallFeatureRow(badge: String, title: String, detail: String) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(11.dp),
        verticalAlignment = Alignment.Top
    ) {
        Box(
            modifier = Modifier
                .size(28.dp)
                .clip(RoundedCornerShape(6.dp))
                .background(Color.White.copy(alpha = 0.06f))
                .border(0.5.dp, WarmTitaniumGold.copy(alpha = 0.30f), RoundedCornerShape(6.dp)),
            contentAlignment = Alignment.Center
        ) {
            Text(
                text = badge,
                color = WarmTitaniumGold,
                fontSize = 9.sp,
                fontWeight = FontWeight.Bold,
                fontFamily = FontFamily.Monospace
            )
        }
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = title,
                color = PlataMaterialColors.EngravedLabel,
                fontSize = 12.5.sp,
                fontWeight = FontWeight.Bold
            )
            Text(
                text = detail,
                color = PlataColors.TextMuted,
                fontSize = 11.sp,
                lineHeight = 15.5.sp
            )
        }
    }
}
