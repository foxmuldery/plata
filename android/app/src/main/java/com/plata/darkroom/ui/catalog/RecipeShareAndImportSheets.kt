package com.plata.darkroom.ui.catalog

import com.plata.darkroom.feedback.FeedbackOrigin
import com.plata.darkroom.feedback.LocalFeedback
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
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
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.data.DarkroomRecipeCardRenderer
import com.plata.darkroom.data.PlataRecipePayload
import com.plata.darkroom.data.RecipeShareCodec
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.LocalAppLanguage
import com.plata.darkroom.model.PlataL10n
import com.plata.darkroom.model.SensitometryMath
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.theme.PlataColors
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import java.util.Locale
import kotlin.math.pow

@Composable
fun RecipeShareSheet(
    baseRecipe: FilmRecipe,
    params: DarkroomParams,
    previewPrint: Bitmap?,
    isPreviewLoading: Boolean = false,
    audio: PlataAudioHaptics,
    onSaveToCamera: (String) -> Unit,
    onSaveCardToGallery: (PlataRecipePayload, (Boolean) -> Unit) -> Unit,
    onShareCard: (PlataRecipePayload) -> Unit,
    onDismiss: () -> Unit
) {
    BackHandler { onDismiss() }
    val context = LocalContext.current
    val currentLanguage = LocalAppLanguage.current

    var recipeName by remember { mutableStateOf("${baseRecipe.name} LAB") }
    var savingCard by remember { mutableStateOf(false) }
    var cardPreview by remember { mutableStateOf<Bitmap?>(null) }
    val feedback = LocalFeedback.current
    var feedbackMsg by remember { mutableStateOf<String?>(null) }

    val payload = remember(recipeName, baseRecipe.id, params) {
        PlataRecipePayload.fromParams(
            name = recipeName.ifBlank { "${baseRecipe.name} LAB" },
            baseStockId = if (baseRecipe.isCustom) "" else baseRecipe.id,
            params = params
        )
    }

    LaunchedEffect(payload, previewPrint, isPreviewLoading) {
        feedbackMsg = null
        if (isPreviewLoading) return@LaunchedEffect
        if (previewPrint != null && previewPrint.isRecycled) return@LaunchedEffect
        // Keep the first render immediate. New keystrokes cancel a pending preview,
        // while save/share below always use the current payload.
        if (cardPreview != null) delay(120)
        val rendered = withContext(Dispatchers.Default) {
            DarkroomRecipeCardRenderer.renderCard(
                payload = payload,
                previewPrint = previewPrint,
                cardWidth = 720,
                cardHeight = 960
            )
        }
        cardPreview = rendered
    }
    LaunchedEffect(feedbackMsg) {
        if (feedbackMsg != null) {
            delay(2600)
            feedbackMsg = null
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(PlataColors.ChassisBlack)
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(modifier = Modifier.size(7.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                Text(
                    text = tr("DARKROOM RECIPE CARD · 配方卡"),
                    color = Color.White,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace
                )
            }
            Text(
                text = tr("完成"),
                color = PlataColors.BrushedSilver,
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                modifier = Modifier
                    .clickable { onDismiss() }
                    .padding(horizontal = 8.dp, vertical = 4.dp)
            )
        }

        Column(
            modifier = Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 6.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            OutlinedTextField(
                value = recipeName,
                onValueChange = { if (it.length <= 18 || it.length < recipeName.length) recipeName = it },
                singleLine = true,
                label = { Text(tr("配方名称"), color = PlataColors.TextMuted, fontSize = 12.sp) },
                colors = OutlinedTextFieldDefaults.colors(
                    focusedTextColor = Color.White,
                    unfocusedTextColor = Color.White,
                    focusedBorderColor = PlataColors.WarmGoldHighlight,
                    unfocusedBorderColor = PlataColors.EtchedLine
                ),
                modifier = Modifier.fillMaxWidth()
            )

            cardPreview?.let { bmp ->
                Image(
                    bitmap = bmp.asImageBitmap(),
                    contentDescription = tr("暗房配方卡预览，含 H&D 特性曲线与 Ag47-R2 光学配方条"),
                    contentScale = ContentScale.Fit,
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(310.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .border(0.9.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(10.dp))
                )
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(48.dp)
                    .clip(RoundedCornerShape(11.dp))
                    .background(PlataColors.MechanicalRed)
                    .clickable {
                        audio.playFilmLoad()
                        onSaveToCamera(recipeName.ifBlank { "${baseRecipe.name} LAB" })
                        onDismiss()
                    },
                contentAlignment = Alignment.Center
            ) {
                Text(tr("存入暗房调色卡"), color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Bold)
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(46.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(PlataColors.ChassisElevated)
                        .border(0.9.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(10.dp))
                        .clickable(enabled = !savingCard) {
                            savingCard = true
                            onSaveCardToGallery(payload) { savedOk ->
                                savingCard = false
                                if (savedOk) {
                                    audio.playDarkroomDone()
                                    feedbackMsg = PlataL10n.tr("暗房配方卡（1440×1920）已保存至相册", currentLanguage)
                                } else {
                                    feedback.open(FeedbackOrigin.RECIPE, PlataL10n.tr("配方卡保存失败，请重试", currentLanguage))
                                }
                            }
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Text(tr("保存配方卡"), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }

                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(46.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(PlataColors.ChassisElevated)
                        .border(0.9.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(10.dp))
                        .clickable {
                            audio.playSwitchSnap()
                            val code = RecipeShareCodec.encodeR2BatchCode(payload)
                            val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                            cm?.setPrimaryClip(ClipData.newPlainText("Ag47 Recipe", code))
                            feedbackMsg = PlataL10n.tr("已复制离线配方口令（可贴入小红书正文）", currentLanguage)
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Text(tr("复制口令"), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                }
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(44.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(PlataColors.ChassisRecessed)
                    .border(0.8.dp, PlataColors.EtchedLine, RoundedCornerShape(10.dp))
                    .clickable {
                        audio.playFilterClick()
                        onShareCard(payload)
                    },
                contentAlignment = Alignment.Center
            ) {
                Text(tr("系统分享高清暗房配方卡（1440×1920）"), color = PlataColors.BrushedSilver, fontSize = 12.5.sp)
            }

            feedbackMsg?.let { msg ->
                Text(
                    text = msg,
                    color = PlataColors.WarmGoldHighlight,
                    fontSize = 12.sp,
                    modifier = Modifier.fillMaxWidth()
                )
            }
            Spacer(modifier = Modifier.height(12.dp))
        }
    }
}

@Composable
fun RecipeImportSheet(
    initialPayload: PlataRecipePayload?,
    audio: PlataAudioHaptics,
    onPickQrImage: () -> Unit,
    onConfirmImport: (PlataRecipePayload) -> Unit,
    onDismiss: () -> Unit
) {
    BackHandler { onDismiss() }
    val context = LocalContext.current
    val currentLanguage = LocalAppLanguage.current

    var codeInput by remember(initialPayload) {
        mutableStateOf(initialPayload?.let { RecipeShareCodec.encodeR2BatchCode(it) } ?: "")
    }
    var decoded by remember(initialPayload) { mutableStateOf(initialPayload) }
    var errorMsg by remember { mutableStateOf<String?>(null) }

    fun tryDecode(text: String) {
        if (text.isBlank()) {
            decoded = null
            errorMsg = null
            return
        }
        runCatching { RecipeShareCodec.decode(text) }
            .onSuccess {
                decoded = it
                errorMsg = null
                audio.playFilterClick()
            }
            .onFailure {
                decoded = null
                errorMsg = it.message ?: PlataL10n.tr("未识别到有效的 Ag47 胶片配方", currentLanguage)
            }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(PlataColors.ChassisBlack)
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(modifier = Modifier.size(7.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                Text(
                    text = tr("IMPORT RECIPE · 离线导入配方"),
                    color = Color.White,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace
                )
            }
            Text(
                text = tr("关闭"),
                color = PlataColors.BrushedSilver,
                fontSize = 13.sp,
                modifier = Modifier
                    .clickable { onDismiss() }
                    .padding(horizontal = 8.dp, vertical = 4.dp)
            )
        }

        Column(
            modifier = Modifier
                .weight(1f)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(11.dp))
                    .background(PlataColors.ChassisElevated)
                    .border(0.9.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(11.dp))
                    .clickable {
                        audio.playFilterClick()
                        onPickQrImage()
                    }
                    .padding(14.dp)
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(tr("从相册识码导入配方卡 / 截图"), color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                    Text(tr("离线导入 · 支持识别光学条配方卡、旧版 QR 卡或粘贴口令"), color = PlataColors.TextSecondary, fontSize = 11.sp)
                }
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(tr("RECIPE CODE · 配方口令 / 链接"), color = PlataColors.TextMuted, fontSize = 10.5.sp, fontFamily = FontFamily.Monospace)
                Text(
                    text = tr("粘贴剪贴板"),
                    color = PlataColors.WarmGoldHighlight,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.clickable {
                        val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                        val clipText = cm?.primaryClip?.getItemAt(0)?.coerceToText(context)?.toString().orEmpty()
                        if (clipText.isNotBlank()) {
                            codeInput = clipText
                            tryDecode(clipText)
                        } else {
                            errorMsg = PlataL10n.tr("剪贴板为空", currentLanguage)
                        }
                    }
                )
            }

            OutlinedTextField(
                value = codeInput,
                onValueChange = {
                    codeInput = it
                    tryDecode(it)
                },
                minLines = 2,
                maxLines = 4,
                placeholder = { Text(tr("粘贴 Ag47 配方口令或整段小红书配文"), color = PlataColors.TextMuted, fontSize = 12.sp) },
                colors = OutlinedTextFieldDefaults.colors(
                    focusedTextColor = Color.White,
                    unfocusedTextColor = Color.White,
                    focusedBorderColor = PlataColors.WarmGoldHighlight,
                    unfocusedBorderColor = PlataColors.EtchedLine
                ),
                modifier = Modifier.fillMaxWidth()
            )

            errorMsg?.let { err ->
                Text(err, color = PlataColors.MechanicalRedGlow, fontSize = 12.sp)
            }

            decoded?.let { p ->
                val base = p.resolvedBaseStock()
                val dp = p.toDarkroomParams()
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(PlataColors.ChassisRecessed)
                        .border(1.dp, PlataColors.WarmGoldHighlight.copy(alpha = 0.45f), RoundedCornerShape(12.dp))
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Column {
                            Text(p.displayTitle(), color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                            Text(trf("基底乳剂：%@（%@ · ISO %@）", base.name, tr(base.displayNameZh), base.iso), color = PlataColors.TextSecondary, fontSize = 11.sp)
                        }
                        Text(tr("参数透明拆解"), color = PlataColors.WarmGoldHighlight, fontSize = 10.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                    }

                    MiniHDCurveCanvas(params = dp, modifier = Modifier.fillMaxWidth().height(92.dp))

                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        BreakdownChip(tr("滤镜"), p.resolvedFilter().code, Modifier.weight(1f))
                        BreakdownChip(tr("显影"), tr(p.resolvedChemistry().shortZh), Modifier.weight(1f))
                        BreakdownChip(tr("相纸"), tr(p.resolvedToning().labelZh), Modifier.weight(1f))
                        BreakdownChip(tr("装裱"), tr(p.resolvedMatStyle().shortZh), Modifier.weight(1f))
                    }
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        BreakdownChip(tr("高光"), String.format(Locale.US, "%+.1f", p.h), Modifier.weight(1f))
                        BreakdownChip(tr("低光"), String.format(Locale.US, "%+.1f", p.s), Modifier.weight(1f))
                        BreakdownChip(tr("反差"), String.format(Locale.US, "%+.1f", p.g), Modifier.weight(1f))
                        BreakdownChip(tr("颗粒"), String.format(Locale.US, "%+.1f", p.r), Modifier.weight(1f))
                    }
                }

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(50.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(PlataColors.MechanicalRed)
                        .clickable {
                            audio.playFilmLoad()
                            onConfirmImport(p)
                            onDismiss()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Text(tr("装入自定义胶卷槽并立即启用"), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                }
            }
        }
    }
}

@Composable
private fun BreakdownChip(title: String, value: String, modifier: Modifier = Modifier) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(7.dp))
            .background(Color.White.copy(alpha = 0.05f))
            .padding(vertical = 7.dp),
        horizontalAlignment = Alignment.CenterHorizontally
    ) {
        Text(title, color = PlataColors.TextMuted, fontSize = 10.sp)
        Text(value, color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
    }
}

@Composable
private fun MiniHDCurveCanvas(params: DarkroomParams, modifier: Modifier = Modifier) {
    Canvas(
        modifier = modifier
            .clip(RoundedCornerShape(8.dp))
            .background(Color(0xFF0C0D10))
            .border(0.7.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(8.dp))
    ) {
        val pad = 10.dp.toPx()
        val w = size.width - pad * 2
        val h = size.height - pad * 2
        val refPath = Path()
        val activePath = Path()
        val steps = 40
        for (i in 0..steps) {
            val t = i.toFloat() / steps
            val ev = -4f + t * 8f
            val expLin = 0.18f * 2.0.pow(ev.toDouble()).toFloat()
            val yRef = SensitometryMath.evalHDCurve(expLin, DarkroomParams.NEUTRAL_DIGITAL_REFERENCE)
            val yAct = SensitometryMath.evalHDCurve(expLin, params)
            val px = pad + t * w
            val pyRef = pad + (1f - yRef) * h
            val pyAct = pad + (1f - yAct) * h
            if (i == 0) {
                refPath.moveTo(px, pyRef)
                activePath.moveTo(px, pyAct)
            } else {
                refPath.lineTo(px, pyRef)
                activePath.lineTo(px, pyAct)
            }
        }
        drawPath(
            path = refPath,
            color = Color.White.copy(alpha = 0.24f),
            style = Stroke(width = 1.2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(8f, 8f)))
        )
        drawPath(
            path = activePath,
            color = Color(0xFFF5E8C4),
            style = Stroke(width = 2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)
        )
    }
}
