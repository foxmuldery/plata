package com.plata.darkroom.ui.components

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.random.Random
import com.plata.darkroom.BuildConfig
import com.plata.darkroom.R
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.data.DarkroomRecipeCardRenderer
import com.plata.darkroom.data.PlataRecipePayload
import com.plata.darkroom.data.RecipeRepository
import com.plata.darkroom.license.Ag47LicenseCore
import com.plata.darkroom.model.BuiltInFilms
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintMatStyle
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.theme.PlataColors

private val WarmTitaniumGold = Color(0xFFE2C894)
private val ChampagneBrassAccent = Color(0xFFD8B878)
private val BrushedPlatinum = Color(0xFFE6E4DE)

enum class Ag47FeatureShowcaseKind {
    FILMS_AND_FILTERS,
    DARKROOM_AND_MEMORY,
    GALLERY_MOUNTS,
    RECIPE_CARD
}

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
        is ProFilm -> trf("正在试看 %@ · Ag+ 专属胶卷", code)
        is ProFilter -> trf("正在试看 %@ · Ag+ 特效滤镜", title)
        is ProMount -> trf("正在预览 %@ · Ag+ 画廊装裱", name)
        is MemorySlot -> trf("%@ · Ag+ 机身记忆档", label)
        RecipeCard -> tr("Ag+ · 暗房配方分享卡")
        BrandStamp -> tr("Ag+ · 隐藏边框 • Ag47 落款")
        DarkroomPrints -> tr("免费试印已用完 · 无限暗房导出")
        CustomRecipe -> tr("Ag+ · 自定义调色配方")
    }

    @Composable
    fun headline(): String = when (this) {
        General -> tr("一次买断 · 解锁全部胶卷、滤镜与暗房")
        is ProFilm -> trf("解锁 %@ 与全部完整功能", code)
        is ProFilter -> trf("解锁 %@ 与全部完整功能", title)
        is ProMount -> trf("解锁「%@」与全部 7 款画廊装裱", name)
        is MemorySlot -> trf("解锁 %@ 与完整 M1–M3 机身记忆档", label)
        RecipeCard -> tr("解锁暗房配方分享卡与 7 阶色卡")
        BrandStamp -> tr("解锁隐藏边框署名与自定义作者留言")
        DarkroomPrints -> tr("解除 5 张试印上限 · 无限暗房精修")
        CustomRecipe -> tr("无限保存暗房专属调色配方")
    }
}

/**
 * Refined German-industrial micro-plaque badge indicating an Ag47+ locked item that remains 100% live-previewable.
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
            fontSize = if (compact) 7.5.sp else 8.5.sp,
            fontWeight = FontWeight.Black,
            fontFamily = FontFamily.Monospace,
            letterSpacing = if (compact) 0.4.sp else 0.6.sp
        )
    }
}

/**
 * Sleek non-intrusive floating viewfinder pill shown when previewing an Ag47+ film or specialty optical glass filter.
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
        Ag47ProMicroBadge(compact = false, showLock = true)
        Text(
            text = label,
            color = Color.White.copy(alpha = 0.94f),
            fontSize = 10.5.sp,
            fontWeight = FontWeight.SemiBold,
            fontFamily = FontFamily.Monospace,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis
        )
        Text(
            text = tr("解锁拍下"),
            color = Color.White,
            fontSize = 10.sp,
            fontWeight = FontWeight.Bold,
            modifier = Modifier
                .clip(RoundedCornerShape(50))
                .background(PlataColors.MechanicalRed)
                .padding(horizontal = 7.5.dp, vertical = 2.5.dp)
        )
    }
}

/**
 * Context-aware German precision industrial one-time buyout overlay for Ag47+ (Android 1:1 with iOS).
 * Zero subscription, plain-language copy, tappable visual showcase popups on every feature row.
 */
@Composable
fun Ag47PaywallSheet(
    context: Ag47PaywallContext,
    remainingFreePrints: Int,
    isSimulatedFreeTier: Boolean,
    audio: PlataAudioHaptics,
    onActivate: () -> Unit,
    onDismiss: () -> Unit,
    useLicenseCodeFlow: Boolean = BuildConfig.ENABLE_LICENSE_CODE,
    isUnlocked: Boolean = false,
    showCelebrationWelcome: Boolean = false,
    activeLicenseId: String? = null,
    onOpenLicenseManage: (() -> Unit)? = null
) {
    var activeShowcase by remember { mutableStateOf<Ag47FeatureShowcaseKind?>(null) }
    val appContext = LocalContext.current.applicationContext
    val samples = remember(appContext) { ShowcaseSamples(appContext) }
    val showUnlockedState = isUnlocked || showCelebrationWelcome

    LaunchedEffect(showCelebrationWelcome) {
        if (showCelebrationWelcome) {
            audio.playCelebrationPopper()
        }
    }

    if (activeShowcase != null) {
        Ag47FeatureShowcaseModal(
            kind = activeShowcase!!,
            samples = samples,
            audio = audio,
            onDismiss = { activeShowcase = null }
        )
        return
    }

    BackHandler { onDismiss() }
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF141518))
    ) {
    Column(
        modifier = Modifier.fillMaxSize()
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
                if (showUnlockedState) {
                    Box(modifier = Modifier.size(6.5.dp).clip(CircleShape).background(WarmTitaniumGold))
                } else {
                    CrimsonPilotDot(size = 6.5.dp, glow = true)
                }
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
            verticalArrangement = Arrangement.spacedBy(13.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            // Context-Aware Hero Plaque (Switches cleanly to Celebration Welcome or Activated Benefits when unlocked)
            val accentPillColor = WarmTitaniumGold
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(7.dp)
            ) {
                Row(
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(if (showUnlockedState) Color(0xFF1F1B14) else Color.Black.copy(alpha = 0.55f))
                        .border(0.7.dp, accentPillColor.copy(alpha = if (showUnlockedState) 0.56f else 0.42f), RoundedCornerShape(50))
                        .padding(horizontal = 10.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(5.dp)
                ) {
                    Box(modifier = Modifier.size(4.5.dp).clip(CircleShape).background(accentPillColor))
                    Text(
                        text = when {
                            showCelebrationWelcome -> tr("Ag47+ · 激活成功")
                            showUnlockedState -> tr("Ag47+ · 已永久激活")
                            else -> context.pillTag()
                        },
                        color = accentPillColor,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }

                Text(
                    text = when {
                        showCelebrationWelcome -> tr("恭喜！欢迎加入 Ag47+")
                        showUnlockedState -> tr("Ag47+ 全部权益已永久启用")
                        else -> context.headline()
                    },
                    color = Color.White,
                    fontSize = 19.sp,
                    fontWeight = FontWeight.Bold,
                    textAlign = TextAlign.Center,
                    lineHeight = 25.sp
                )

                Text(
                    text = when {
                        showCelebrationWelcome -> tr("全部高阶胶卷、光学滤镜与暗房装裱已永久解锁，现在即可直接体验：")
                        showUnlockedState -> tr("无需再付款 · 零订阅 · 全部功能永久可用")
                        else -> tr("一次付款永久使用 · 零订阅 · 无月费 · 纯本地离线处理")
                    },
                    color = PlataColors.TextMuted,
                    fontSize = 11.sp,
                    textAlign = TextAlign.Center
                )
            }

            // Status / Price Card: Unlocked Brass Plaque vs Free Trial Box
            if (showUnlockedState) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(13.dp))
                        .background(
                            Brush.linearGradient(
                                listOf(Color(0xD6262016), Color(0xFF151517))
                            )
                        )
                        .border(0.9.dp, ChampagneBrassAccent.copy(alpha = 0.48f), RoundedCornerShape(13.dp))
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(9.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text("Ag47+", color = Color.White, fontSize = 26.sp, fontWeight = FontWeight.Black)
                        Spacer(modifier = Modifier.weight(1f))
                        Text(
                            text = "✓ ${tr("已永久解锁")}",
                            color = Color(0xFF16130E),
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier
                                .clip(RoundedCornerShape(50))
                                .background(WarmTitaniumGold)
                                .padding(horizontal = 9.dp, vertical = 4.dp)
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
                        Box(modifier = Modifier.size(5.5.dp).clip(CircleShape).background(WarmTitaniumGold))
                        Text(
                            text = if (!activeLicenseId.isNullOrBlank()) {
                                "$activeLicenseId · ${tr("正版已激活 · 永久有效")}"
                            } else {
                                tr("全系 8 卷胶卷 · 6 片光学镜 · 无限暗房与装裱已启用")
                            },
                            color = PlataColors.BrushedSilver,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            } else {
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
                    verticalArrangement = Arrangement.spacedBy(9.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        verticalAlignment = Alignment.Bottom,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text("Ag47+", color = Color.White, fontSize = 26.sp, fontWeight = FontWeight.Black)
                        Spacer(modifier = Modifier.weight(1f))
                        if (useLicenseCodeFlow) Text(
                            text = tr("一次买断 · 永久有效"),
                            color = Color.White,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier
                                .padding(bottom = 4.dp)
                                .clip(RoundedCornerShape(50))
                                .background(PlataColors.MechanicalRed)
                                .padding(horizontal = 8.5.dp, vertical = 4.dp)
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
                            text = trf(
                                "免费版含 %d 张暗房试印（当前剩余 %d / %d 张）",
                                RecipeRepository.MAX_FREE_PRINTS,
                                remainingFreePrints,
                                RecipeRepository.MAX_FREE_PRINTS
                            ),
                            color = PlataColors.BrushedSilver,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.SemiBold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }

            // 4 Tappable Plain-Language Feature Rows — actionable quick-start copy when unlocked/welcomed!
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(13.dp))
                    .background(Color(0xFF0A0B0D))
                    .border(
                        0.8.dp,
                        if (showUnlockedState) ChampagneBrassAccent.copy(alpha = 0.28f) else Color.White.copy(alpha = 0.11f),
                        RoundedCornerShape(13.dp)
                    )
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = when {
                            showCelebrationWelcome -> tr("立刻试试这些已解锁功能")
                            showUnlockedState -> tr("你已解锁以下全部功能")
                            else -> tr("升级完整版包含以下功能")
                        },
                        color = if (showUnlockedState) WarmTitaniumGold else PlataColors.BrushedSilverMid,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = tr("点击任意项查看实拍图"),
                        color = WarmTitaniumGold.copy(alpha = 0.86f),
                        fontSize = 10.sp,
                        fontWeight = FontWeight.Medium
                    )
                }
                Box(modifier = Modifier.fillMaxWidth().height(0.6.dp).background(Color.White.copy(alpha = 0.08f)))

                TappablePaywallFeatureRow(
                    badge = "FILM",
                    title = tr("解锁全部 8 款黑白胶卷 + 6 片光学滤镜"),
                    detail = if (showUnlockedState) {
                        tr("回取景器滑动胶卷轮或滤镜拨盘，立刻拍下红外 INFRA 400、粗粒 GRIT 3200 与 R25 红镜 / BM 黑柔 / ST 星芒")
                    } else {
                        tr("免费版含 3 卷 3 镜；升级新增 5 款高阶胶卷（含红外 INFRA 400、粗粒 GRIT 3200）与 3 片特效滤镜（R25 红镜 / BM 黑柔 / ST 星芒）")
                    },
                    isUnlocked = showUnlockedState,
                    onClick = {
                        audio.playFilterClick()
                        activeShowcase = Ag47FeatureShowcaseKind.FILMS_AND_FILTERS
                    }
                )
                Box(modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp).height(0.6.dp).background(Color.White.copy(alpha = 0.07f)))
                TappablePaywallFeatureRow(
                    badge = "M3",
                    title = tr("无限暗房精修 · 暗房调色配方 · M1–M3 记忆档"),
                    detail = if (showUnlockedState) {
                        tr("5 张试印限制已解除，可不限次数精修导出；在暗房保存专属配方，或长按机身 M1–M3 存下常用配置")
                    } else {
                        tr("解除 5 张试印上限，不限次数精修导出；支持在暗房内无限保存个人调色配方一键复用，并解锁全部 3 组机身快捷记忆档")
                    },
                    isUnlocked = showUnlockedState,
                    onClick = {
                        audio.playFilterClick()
                        activeShowcase = Ag47FeatureShowcaseKind.DARKROOM_AND_MEMORY
                    }
                )
                Box(modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp).height(0.6.dp).background(Color.White.copy(alpha = 0.07f)))
                TappablePaywallFeatureRow(
                    badge = "MAT",
                    title = tr("解锁全部 7 款画廊装裱 · 自定义个人署名"),
                    detail = if (showUnlockedState) {
                        tr("导出时任选手工锉边、135 齿孔、暗房黑卡、典藏双线、即影展片 5 款新装裱，并可自定义署名或隐藏落款")
                    } else {
                        tr("在满幅与画廊白卡之外，新增 5 款展陈边框（手工锉边、135 齿孔、暗房黑卡、典藏双线、即影展片）；可在展签区添加个人署名与作品留言，也可一键隐藏边框 • Ag47 落款（满幅原图始终无水印）")
                    },
                    isUnlocked = showUnlockedState,
                    onClick = {
                        audio.playFilterClick()
                        activeShowcase = Ag47FeatureShowcaseKind.GALLERY_MOUNTS
                    }
                )
                Box(modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp).height(0.6.dp).background(Color.White.copy(alpha = 0.07f)))
                TappablePaywallFeatureRow(
                    badge = "R2",
                    title = tr("生成暗房配方分享卡与 7 阶影调色卡"),
                    detail = if (showUnlockedState) {
                        tr("在暗房导出页开启「配方分享卡」开关，随片生成 Ag47-R2 无二维码光学条配方卡与 7 阶色卡分享给好友")
                    } else {
                        tr("导出照片时可同步生成 Ag47-R2 无二维码光学条配方卡与色卡（识别导入他人配方卡始终免费，兼容旧版 QR 卡）")
                    },
                    isUnlocked = showUnlockedState,
                    onClick = {
                        audio.playFilterClick()
                        activeShowcase = Ag47FeatureShowcaseKind.RECIPE_CARD
                    }
                )
            }

            if (!showUnlockedState && isSimulatedFreeTier && !RecipeRepository.PAYWALL_ENABLED) {
                Text(
                    text = if (useLicenseCodeFlow) {
                        tr("当前为测试版「模拟免费视角」· 点下方按钮可输入真实激活码实测 Ed25519 离线验签与 409 换绑")
                    } else {
                        tr("当前为测试版「模拟免费视角」预览")
                    },
                    color = WarmTitaniumGold.copy(alpha = 0.9f),
                    fontSize = 10.5.sp,
                    textAlign = TextAlign.Center
                )
            }
            Spacer(modifier = Modifier.height(6.dp))
        }

        // Bottom Fixed CTA Dock: Actionable Return/Start Shooting when unlocked, Purchase CTA when locked
        val androidContext = LocalContext.current
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(Color(0xFF0E0E10))
                .border(0.6.dp, Color.White.copy(alpha = 0.08f))
                .padding(horizontal = 18.dp, vertical = 12.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(10.dp)
        ) {
            if (showUnlockedState) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(48.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(
                            if (showCelebrationWelcome) {
                                Brush.verticalGradient(listOf(PlataColors.MechanicalRed, Color(0xFF9E1820)))
                            } else {
                                Brush.verticalGradient(listOf(Color(0xFF282520), Color(0xFF1A191B)))
                            }
                        )
                        .border(
                            0.7.dp,
                            if (showCelebrationWelcome) Color.White.copy(alpha = 0.24f) else ChampagneBrassAccent.copy(alpha = 0.45f),
                            RoundedCornerShape(12.dp)
                        )
                        .clickable {
                            audio.playFilterClick()
                            onDismiss()
                        },
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = if (showCelebrationWelcome) tr("开始创作") else tr("返回拍摄"),
                        color = Color.White,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Bold
                    )
                }

                if (useLicenseCodeFlow && onOpenLicenseManage != null) {
                    Text(
                        text = tr("查看授权管理"),
                        color = PlataColors.TextMuted,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Medium,
                        modifier = Modifier.clickable {
                            audio.playFilterClick()
                            onOpenLicenseManage()
                        }
                    )
                }
            } else {
                if (useLicenseCodeFlow) Row(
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
                            runCatching {
                                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(Ag47LicenseCore.OFFICIAL_BUY_URL)).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                androidContext.startActivity(intent)
                            }
                        },
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    CrimsonPilotDot(size = 6.dp, glow = false)
                    Spacer(modifier = Modifier.size(8.dp))
                    Text(
                        text = tr("前往官网永久买断 · 获取激活码"),
                        color = Color.White,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.Bold
                    )
                }

                Row(
                    horizontalArrangement = Arrangement.spacedBy(24.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    if (useLicenseCodeFlow) Text(
                        text = tr("已有激活码？输入激活 / 换绑"),
                        color = WarmTitaniumGold.copy(alpha = 0.92f),
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold,
                        modifier = Modifier.clickable {
                            audio.playFilterClick()
                            onActivate()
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

    if (showCelebrationWelcome) {
        Ag47CelebrationConfettiOverlay(modifier = Modifier.fillMaxSize())
    }
    }
}

private data class ConfettiFoilParticle(
    val startXFrac: Float,
    val vx: Float,
    val vy: Float,
    val gravity: Float,
    val drag: Float,
    val widthDp: Float,
    val heightDp: Float,
    val baseAngle: Float,
    val spinDegPerSec: Float,
    val color: Color,
    val delaySec: Float
)

@Composable
private fun Ag47CelebrationConfettiOverlay(modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val animScale = remember(context) {
        runCatching {
            Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f)
        }.getOrDefault(1f)
    }
    if (animScale <= 0f) return

    val particles = remember {
        val rng = Random(47073)
        val palette = listOf(
            WarmTitaniumGold,
            PlataColors.MechanicalRed,
            ChampagneBrassAccent,
            BrushedPlatinum,
            Color(0xFFF3DDB0)
        )
        List(52) { idx ->
            val fromLeft = idx % 2 == 0
            val spreadAngle = if (fromLeft) {
                (-66.0 + rng.nextDouble() * 52.0) * PI / 180.0
            } else {
                (-166.0 + rng.nextDouble() * 52.0) * PI / 180.0
            }
            val speed = 460f + rng.nextFloat() * 560f
            ConfettiFoilParticle(
                startXFrac = if (fromLeft) 0.05f + rng.nextFloat() * 0.08f else 0.87f + rng.nextFloat() * 0.08f,
                vx = (cos(spreadAngle) * speed).toFloat(),
                vy = (sin(spreadAngle) * speed).toFloat(),
                gravity = 640f + rng.nextFloat() * 260f,
                drag = 0.72f + rng.nextFloat() * 0.35f,
                widthDp = 4.5f + rng.nextFloat() * 5.0f,
                heightDp = 8.5f + rng.nextFloat() * 7.5f,
                baseAngle = rng.nextFloat() * 360f,
                spinDegPerSec = (if (rng.nextBoolean()) 1f else -1f) * (160f + rng.nextFloat() * 300f),
                color = palette[idx % palette.size],
                delaySec = rng.nextFloat() * 0.12f
            )
        }
    }

    val progress = remember { Animatable(0f) }
    LaunchedEffect(Unit) {
        progress.animateTo(
            targetValue = 1f,
            animationSpec = tween(durationMillis = 2400, easing = LinearEasing)
        )
    }

    val tTotal = progress.value * 2.4f
    if (progress.value >= 1f) return

    Canvas(modifier = modifier) {
        val originY = size.height * 0.15f
        for (p in particles) {
            val t = tTotal - p.delaySec
            if (t <= 0f) continue
            val damp = 1f / (1f + p.drag * t)
            val dx = p.vx * t * damp
            val dy = p.vy * t * damp + 0.5f * p.gravity * t * t
            val x = size.width * p.startXFrac + dx
            val y = originY + dy
            if (y > size.height + 40f) continue
            val fade = (1f - ((t - 1.45f) / 0.90f).coerceIn(0f, 1f))
            if (fade <= 0.01f) continue
            val wPx = p.widthDp.dp.toPx()
            val tumble = cos(t * 7.5f + p.baseAngle).coerceIn(-1f, 1f)
            val hPx = (p.heightDp.dp.toPx() * (0.28f + 0.72f * kotlin.math.abs(tumble)))
            rotate(degrees = p.baseAngle + p.spinDegPerSec * t, pivot = Offset(x, y)) {
                drawRect(
                    color = p.color.copy(alpha = fade * 0.92f),
                    topLeft = Offset(x - wPx / 2f, y - hPx / 2f),
                    size = Size(wPx, hPx)
                )
            }
        }
    }
}

@Composable
private fun TappablePaywallFeatureRow(
    badge: String,
    title: String,
    detail: String,
    isUnlocked: Boolean = false,
    onClick: () -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onClick() }
            .padding(horizontal = 14.dp, vertical = 11.dp),
        horizontalArrangement = Arrangement.spacedBy(11.dp),
        verticalAlignment = Alignment.Top
    ) {
        Box(
            modifier = Modifier.size(30.dp),
            contentAlignment = Alignment.Center
        ) {
            Box(
                modifier = Modifier
                    .size(28.dp)
                    .clip(RoundedCornerShape(6.dp))
                    .background(if (isUnlocked) WarmTitaniumGold.copy(alpha = 0.13f) else Color.White.copy(alpha = 0.06f))
                    .border(
                        0.5.dp,
                        if (isUnlocked) WarmTitaniumGold.copy(alpha = 0.46f) else WarmTitaniumGold.copy(alpha = 0.30f),
                        RoundedCornerShape(6.dp)
                    ),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    text = badge,
                    color = WarmTitaniumGold,
                    fontSize = 8.5.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace
                )
            }
            if (isUnlocked) {
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .size(11.dp)
                        .clip(CircleShape)
                        .background(WarmTitaniumGold)
                        .border(1.dp, Color(0xFF0A0B0D), CircleShape),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = "✓",
                        color = Color(0xFF16130E),
                        fontSize = 7.sp,
                        fontWeight = FontWeight.Black,
                        lineHeight = 7.sp
                    )
                }
            }
        }
        Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween
            ) {
                Text(
                    text = title,
                    color = PlataMaterialColors.EngravedLabel,
                    fontSize = 12.4.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.weight(1f)
                )
                Spacer(modifier = Modifier.width(6.dp))
                Text(
                    text = "${tr("效果图")} ›",
                    color = WarmTitaniumGold.copy(alpha = 0.92f),
                    fontSize = 9.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier
                        .clip(RoundedCornerShape(50))
                        .background(WarmTitaniumGold.copy(alpha = 0.12f))
                        .padding(horizontal = 6.5.dp, vertical = 2.dp)
                )
            }
            Text(
                text = detail,
                color = PlataColors.TextMuted,
                fontSize = 10.8.sp,
                lineHeight = 15.sp
            )
        }
    }
}

// Share the two images only while this sheet is open. Resolve them on workers,
// and only when an example that uses the corresponding image is requested.
private class ShowcaseSamples(private val context: Context) {
    private fun decode(id: Int): Bitmap? {
        val opts = BitmapFactory.Options().apply { inSampleSize = 2 }
        return BitmapFactory.decodeResource(context.resources, id, opts)
    }

    val day by lazy { decode(R.drawable.sample_reference_photo) }
    val night by lazy { decode(R.drawable.sample_night_reference) ?: day }
}

@Composable
private fun Ag47FeatureShowcaseModal(
    kind: Ag47FeatureShowcaseKind,
    samples: ShowcaseSamples,
    audio: PlataAudioHaptics,
    onDismiss: () -> Unit
) {
    BackHandler { onDismiss() }
    // Mount every SurfaceView with the page, including when its sample is pending.
    // A bitmap submitted after decoding invalidates the viewport in place.
    val daySample = produceState<Bitmap?>(null, samples) {
        value = withContext(Dispatchers.Default) { samples.day }
    }.value
    val nightSample = if (kind == Ag47FeatureShowcaseKind.FILMS_AND_FILTERS) {
        produceState<Bitmap?>(null, samples) {
            value = withContext(Dispatchers.Default) { samples.night }
        }.value
    } else null

    val title = when (kind) {
        Ag47FeatureShowcaseKind.FILMS_AND_FILTERS -> tr("5 款高阶胶卷 + 3 片特效滤镜")
        Ag47FeatureShowcaseKind.DARKROOM_AND_MEMORY -> tr("无限暗房精修与 M1–M3 记忆档")
        Ag47FeatureShowcaseKind.GALLERY_MOUNTS -> tr("5 款画廊装裱与自定义个人署名")
        Ag47FeatureShowcaseKind.RECIPE_CARD -> tr("暗房配方分享卡与 7 阶色卡")
    }
    val subtitle = when (kind) {
        Ag47FeatureShowcaseKind.FILMS_AND_FILTERS -> tr("以下均为 Ag47 引擎实时渲染的真实成像效果预览")
        Ag47FeatureShowcaseKind.DARKROOM_AND_MEMORY -> tr("不限次数精细调色、保存暗房专属配方一键复用、3 组快捷键一键切换")
        Ag47FeatureShowcaseKind.GALLERY_MOUNTS -> tr("以下为 5 款 Ag47+ 展陈装裱及无落款展陈的真实成片效果")
        Ag47FeatureShowcaseKind.RECIPE_CARD -> tr("导出照片时可附带一张 Ag47-R2 无二维码光学条与 7 阶色卡配方海报")
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF141518))
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Ag47ProMicroBadge(compact = true)
                    Text(title, color = Color.White, fontSize = 14.5.sp, fontWeight = FontWeight.Bold)
                }
                Text(subtitle, color = PlataColors.TextMuted, fontSize = 10.8.sp)
            }
            Spacer(modifier = Modifier.width(8.dp))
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
        Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(Color.White.copy(alpha = 0.08f)))

        Column(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            when (kind) {
                Ag47FeatureShowcaseKind.FILMS_AND_FILTERS -> {
                    ShowcaseSectionHeader(tr("5 款 Ag47+ 专属黑白胶卷"))
                    val proFilms = listOf(
                        BuiltInFilms.INSTANT_600 to R.drawable.film_box_instant_600,
                        BuiltInFilms.FROST_100 to R.drawable.film_box_frost_100,
                        BuiltInFilms.CINE_250 to R.drawable.film_box_cine_250,
                        BuiltInFilms.GRIT_3200 to R.drawable.film_box_grit_3200,
                        BuiltInFilms.INFRA_400 to R.drawable.film_box_infra_400
                    )
                    proFilms.chunked(2).forEach { pair ->
                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            pair.forEach { (film, boxRes) ->
                                Column(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(11.dp))
                                        .background(Color(0xFF0A0B0D))
                                        .border(0.7.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(11.dp))
                                        .padding(6.dp),
                                    verticalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .height(142.dp)
                                            .clip(RoundedCornerShape(8.dp))
                                            .background(Color.Black)
                                    ) {
                                        PlataGLViewport(
                                            bitmap = daySample,
                                            params = DarkroomParams.fromRecipe(film, OpticalColorFilter.OFF, grainSeed = 19f),
                                            useExternalCamera = false,
                                            modifier = Modifier.fillMaxSize()
                                        )
                                        Image(
                                            painter = painterResource(id = boxRes),
                                            contentDescription = film.name,
                                            contentScale = ContentScale.Fit,
                                            modifier = Modifier
                                                .align(Alignment.BottomEnd)
                                                .padding(6.dp)
                                                .width(50.dp)
                                                .height(38.dp)
                                                .clip(RoundedCornerShape(4.dp))
                                                .border(0.6.dp, Color.White.copy(alpha = 0.28f), RoundedCornerShape(4.dp))
                                        )
                                    }
                                    Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
                                        Text(film.name, color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace)
                                        Text(tr(film.displayNameZh), color = WarmTitaniumGold, fontSize = 9.5.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    }
                                    Text(tr(film.subtitle), color = PlataColors.TextMuted, fontSize = 9.8.sp, maxLines = 2, overflow = TextOverflow.Ellipsis, lineHeight = 13.sp)
                                }
                            }
                            if (pair.size == 1) Spacer(modifier = Modifier.weight(1f))
                        }
                    }

                    ShowcaseSectionHeader(tr("3 片 Ag47+ 特效光学滤镜"))
                    val proFilters = listOf(
                        Triple(OpticalColorFilter.R25, R.drawable.filter_disc_r25, tr("蓝天压至暴风墨黑，建筑与云层反差极强")),
                        Triple(OpticalColorFilter.BM, R.drawable.filter_disc_bm, tr("柔化夜灯与高光晕染，保留暗部干净银盐质感")),
                        Triple(OpticalColorFilter.ST, R.drawable.filter_disc_st, tr("夜景路灯与金属反光自然生出四芒光学星辉"))
                    )
                    proFilters.forEach { (flt, discRes, desc) ->
                        val bmp = if (flt == OpticalColorFilter.R25) daySample else nightSample
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(11.dp))
                                .background(Color(0xFF0A0B0D))
                                .border(0.7.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(11.dp))
                                .padding(10.dp),
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Box(
                                modifier = Modifier
                                    .width(112.dp)
                                    .height(88.dp)
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(Color.Black)
                            ) {
                                PlataGLViewport(
                                    bitmap = bmp,
                                    params = DarkroomParams.fromRecipe(BuiltInFilms.STREET_400, flt, grainSeed = 23f),
                                    useExternalCamera = false,
                                    modifier = Modifier.fillMaxSize()
                                )
                                Image(
                                    painter = painterResource(id = discRes),
                                    contentDescription = flt.code,
                                    contentScale = ContentScale.Fit,
                                    modifier = Modifier
                                        .align(Alignment.BottomStart)
                                        .padding(4.dp)
                                        .size(32.dp)
                                )
                            }
                            Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Text(tr(flt.labelZh), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                                    Ag47ProMicroBadge(compact = true)
                                }
                                Text(desc, color = PlataColors.TextMuted, fontSize = 11.sp, lineHeight = 15.sp)
                            }
                        }
                    }
                }

                Ag47FeatureShowcaseKind.DARKROOM_AND_MEMORY -> {
                    ShowcaseSectionHeader(tr("暗房相纸调色与无限精修对比"))
                    val tones = listOf(
                        Triple(PaperTone.SILVER, tr("纯银中性"), tr("清澈纯净黑白层次")),
                        Triple(PaperTone.SELENIUM, tr("硒调深黑"), tr("冷润黑位更具立体感")),
                        Triple(PaperTone.WARM, tr("暖调相纸"), tr("温润奶油纸基与棕调"))
                    )
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        tones.forEach { (tone, label, note) ->
                            val p = DarkroomParams.fromRecipe(BuiltInFilms.STREET_400, OpticalColorFilter.OFF, grainSeed = 29f).copy(
                                paperTone = tone,
                                grade = if (tone == PaperTone.SELENIUM) 1.2f else 0f,
                                shadows = if (tone == PaperTone.SELENIUM) -0.8f else if (tone == PaperTone.WARM) 0.5f else 0f,
                                highlights = if (tone == PaperTone.WARM) 0.6f else 0f
                            )
                            Column(
                                modifier = Modifier
                                    .weight(1f)
                                    .clip(RoundedCornerShape(10.dp))
                                    .background(Color(0xFF0A0B0D))
                                    .border(0.7.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(10.dp))
                                    .padding(6.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height(142.dp)
                                        .clip(RoundedCornerShape(7.dp))
                                        .background(Color.Black)
                                ) {
                                    PlataGLViewport(bitmap = daySample, params = p, useExternalCamera = false, modifier = Modifier.fillMaxSize())
                                }
                                Text(label, color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                                Text(note, color = PlataColors.TextMuted, fontSize = 9.5.sp, textAlign = TextAlign.Center, lineHeight = 13.sp)
                            }
                        }
                    }

                    ShowcaseSectionHeader(tr("M1–M3 机身记忆档 · 一键切换整套拍摄参数"))
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color(0xFF0A0B0D))
                            .border(0.7.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(12.dp))
                            .padding(12.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        ShowcaseMemoryRow("M1", true, "STREET 400 · 35mm · UV · 0.0EV")
                        ShowcaseMemoryRow("M2", false, "INFRA 400 · 28mm · R25 · -0.7EV")
                        ShowcaseMemoryRow("M3", false, "GRIT 3200 · 50mm · BM · +0.3EV")
                    }

                    ShowcaseSectionHeader(tr("无限暗房专属调色配方"))
                    Text(
                        text = tr("在暗房微调高光、暗部、反差、颗粒与调色后，可存为暗房专属配方，随时在暗房内一键复用到任意底片或生成分享卡（不混入相机物理胶卷）。"),
                        color = PlataColors.TextMuted,
                        fontSize = 11.5.sp,
                        lineHeight = 17.sp,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(11.dp))
                            .background(Color(0xFF0A0B0D))
                            .padding(12.dp)
                    )
                }

                Ag47FeatureShowcaseKind.GALLERY_MOUNTS -> {
                    ShowcaseSectionHeader(tr("5 款 Ag47+ 博物馆展陈装裱"))
                    val proMats = listOf(
                        PrintMatStyle.FILED_CARRIER,
                        PrintMatStyle.FILM_STRIP,
                        PrintMatStyle.OBSIDIAN_MAT,
                        PrintMatStyle.DOUBLE_RULE,
                        PrintMatStyle.INSTANT_PLATE
                    )
                    proMats.chunked(3).forEach { rowMats ->
                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            rowMats.forEach { mat ->
                                Column(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(10.dp))
                                        .background(Color(0xFF0A0B0D))
                                        .border(0.7.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(10.dp))
                                        .padding(6.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(5.dp)
                                ) {
                                    ShowcaseMountFramePreview(mat = mat, sample = daySample, showBrand = true, compact = true)
                                    Row(horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.CenterVertically) {
                                        Text(tr(mat.labelZh), color = Color.White, fontSize = 10.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                        Ag47ProMicroBadge(compact = true)
                                    }
                                }
                            }
                            repeat(3 - rowMats.size) { Spacer(modifier = Modifier.weight(1f)) }
                        }
                    }

                    ShowcaseSectionHeader(tr("边框个人署名与隐藏落款对比（满幅原图始终无水印）"))
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Column(
                            modifier = Modifier.weight(1f).clip(RoundedCornerShape(11.dp)).background(Color(0xFF0A0B0D)).padding(8.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            ShowcaseMountFramePreview(mat = PrintMatStyle.MUSEUM_MAT, sample = daySample, showBrand = true)
                            Text(tr("免费版 · 保留 • Ag47 落款"), color = PlataMaterialColors.EngravedLabel, fontSize = 10.sp, textAlign = TextAlign.Center)
                        }
                        Column(
                            modifier = Modifier.weight(1f).clip(RoundedCornerShape(11.dp)).background(Color(0xFF0A0B0D)).padding(8.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            ShowcaseMountFramePreview(mat = PrintMatStyle.MUSEUM_MAT, sample = daySample, showBrand = false)
                            Text(tr("Ag47+ · 添加个人署名 / 隐藏落款"), color = WarmTitaniumGold, fontSize = 10.sp, textAlign = TextAlign.Center)
                        }
                    }
                }

                Ag47FeatureShowcaseKind.RECIPE_CARD -> {
                    ShowcaseSectionHeader(tr("双图流一键输出：洁净成片 + Ag47-R2 配方分享卡"))
                    val cardBitmap = produceState<Bitmap?>(null, samples) {
                        value = withContext(Dispatchers.Default) {
                            val p = DarkroomParams.fromRecipe(BuiltInFilms.INFRA_400, OpticalColorFilter.OFF)
                            val payload = PlataRecipePayload.fromParams(
                                name = BuiltInFilms.INFRA_400.displayNameZh,
                                baseStockId = BuiltInFilms.INFRA_400.id,
                                params = p
                            )
                            DarkroomRecipeCardRenderer.renderCard(payload, samples.day)
                        }
                    }.value
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Column(
                            modifier = Modifier.weight(1f).clip(RoundedCornerShape(11.dp)).background(Color(0xFF0A0B0D)).padding(8.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Box(modifier = Modifier.fillMaxWidth().aspectRatio(0.75f).clip(RoundedCornerShape(7.dp)).background(Color.Black)) {
                                PlataGLViewport(
                                    bitmap = daySample,
                                    params = DarkroomParams.fromRecipe(BuiltInFilms.INFRA_400, OpticalColorFilter.OFF),
                                    useExternalCamera = false,
                                    modifier = Modifier.fillMaxSize()
                                )
                            }
                            Text(tr("图 1 · 洁净银盐成片"), color = PlataMaterialColors.EngravedLabel, fontSize = 10.5.sp, fontWeight = FontWeight.SemiBold)
                        }
                        Column(
                            modifier = Modifier.weight(1f).clip(RoundedCornerShape(11.dp)).background(Color(0xFF0A0B0D)).padding(8.dp),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            val cardFrame = Modifier.fillMaxWidth().aspectRatio(0.75f).clip(RoundedCornerShape(7.dp))
                            if (cardBitmap != null) {
                                Image(
                                    bitmap = cardBitmap.asImageBitmap(),
                                    contentDescription = "Recipe Card",
                                    contentScale = ContentScale.Fit,
                                    modifier = cardFrame
                                )
                            } else {
                                Spacer(modifier = cardFrame)
                            }
                            Text(tr("图 2 · Ag47-R2 配方分享卡"), color = WarmTitaniumGold, fontSize = 10.5.sp, fontWeight = FontWeight.SemiBold)
                        }
                    }
                    Text(
                        text = tr("发小红书 / Instagram 划两张图时，首图保持干净无字，第二张附带本张照片的胶卷、滤镜、暗房参数与 Ag47-R2 无二维码光学条；好友从相册导入即可一键复刻同款影调（兼容旧版 QR 卡，导入始终免费）。"),
                        color = PlataColors.TextMuted,
                        fontSize = 11.5.sp,
                        lineHeight = 17.sp,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(11.dp))
                            .background(Color(0xFF0A0B0D))
                            .padding(12.dp)
                    )
                }
            }
        }
    }
}

@Composable
private fun ShowcaseSectionHeader(text: String) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        CrimsonPilotDot(size = 5.5.dp, glow = false)
        Text(text, color = Color.White, fontSize = 12.5.sp, fontWeight = FontWeight.Bold)
    }
}

@Composable
private fun ShowcaseMemoryRow(slot: String, free: Boolean, spec: String) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .background(Color.Black.copy(alpha = 0.38f))
            .padding(horizontal = 10.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Box(
            modifier = Modifier
                .widthIn(min = 30.dp)
                .heightIn(min = 24.dp)
                .clip(RoundedCornerShape(5.dp))
                .background(if (free) Color.White.copy(alpha = 0.14f) else PlataColors.MechanicalRed)
                .padding(horizontal = 5.dp, vertical = 2.dp),
            contentAlignment = Alignment.Center
        ) {
            Text(slot, color = Color.White, fontSize = 11.5.sp, fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace)
        }
        Text(spec, color = PlataMaterialColors.EngravedLabel, fontSize = 10.5.sp, fontFamily = FontFamily.Monospace, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (free) {
            Text(tr("免费"), color = PlataColors.TextMuted, fontSize = 9.5.sp, fontWeight = FontWeight.SemiBold)
        } else {
            Ag47ProMicroBadge(compact = true)
        }
    }
}

@Composable
private fun ShowcaseMountFramePreview(mat: PrintMatStyle, sample: Bitmap?, showBrand: Boolean, compact: Boolean = false) {
    val isDark = mat == PrintMatStyle.OBSIDIAN_MAT || mat == PrintMatStyle.FILM_STRIP
    val bg = when (mat) {
        PrintMatStyle.OBSIDIAN_MAT, PrintMatStyle.FILM_STRIP -> Color(0xFF141416)
        PrintMatStyle.DOUBLE_RULE -> Color(0xFFF5F2EB)
        PrintMatStyle.INSTANT_PLATE -> Color(0xFFF4F3EF)
        else -> Color(0xFFF2F2F4)
    }
    val ink = if (isDark) Color(0xFFD8D8DC) else Color(0xFF222226)
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(if (compact) 110.dp else 148.dp)
            .clip(RoundedCornerShape(6.dp))
            .background(bg)
            .border(if (mat == PrintMatStyle.DOUBLE_RULE) 1.5.dp else 0.7.dp, if (isDark) Color.White.copy(alpha = 0.16f) else Color.Black.copy(alpha = 0.12f), RoundedCornerShape(6.dp))
            .padding(
                start = if (mat == PrintMatStyle.FILM_STRIP) 14.dp else 10.dp,
                end = if (mat == PrintMatStyle.INSTANT_PLATE) 28.dp else if (mat == PrintMatStyle.FILM_STRIP) 14.dp else 10.dp,
                top = 10.dp,
                bottom = 22.dp
            )
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .border(
                    width = if (mat == PrintMatStyle.FILED_CARRIER) 2.5.dp else if (mat == PrintMatStyle.DOUBLE_RULE) 0.8.dp else 0.dp,
                    color = if (mat == PrintMatStyle.FILED_CARRIER) Color.Black else Color.Black.copy(alpha = 0.45f)
                )
        ) {
            PlataGLViewport(
                bitmap = sample,
                params = DarkroomParams.fromRecipe(BuiltInFilms.STREET_400, OpticalColorFilter.OFF),
                useExternalCamera = false,
                modifier = Modifier.fillMaxSize()
            )
        }
        if (mat != PrintMatStyle.FILM_STRIP) {
            Row(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .padding(top = 4.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text("STREET 400", color = ink.copy(alpha = 0.7f), fontSize = 6.5.sp, fontFamily = FontFamily.Monospace)
                Text(
                    text = if (showBrand) "• Ag47" else "EDITION 01",
                    color = if (showBrand) ink else ink.copy(alpha = 0.55f),
                    fontSize = 6.8.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace
                )
            }
        }
    }
}
