package com.plata.darkroom.ui.diagnostics

import android.graphics.Bitmap
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.model.BuiltInFilms
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.LocalAppLanguage
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PlataL10n
import com.plata.darkroom.model.tr
import com.plata.darkroom.ui.components.OpticalGlassLensBead
import com.plata.darkroom.ui.components.PlataGLViewport
import com.plata.darkroom.ui.theme.PlataColors
import java.util.Locale

private val TAB_LABELS = listOf("H&D 曲线", "颗粒晶体", "光学锐度", "光谱调色")

@Composable
fun ProCalibrationLabSheet(
    recipes: List<FilmRecipe>,
    modifiedIds: Set<String>,
    sampleBitmap: Bitmap?,
    spectralEngineEnabled: Boolean,
    maxAutoGain: Float,
    audio: PlataAudioHaptics,
    onUpdateRecipe: (FilmRecipe) -> Unit,
    onResetRecipe: (String) -> Unit,
    onToggleSpectralEngine: (Boolean) -> Unit,
    onExportJson: () -> Unit,
    onImportJson: (String) -> Result<Int>,
    onDismiss: () -> Unit
) {
    BackHandler { onDismiss() }
    val currentLanguage = LocalAppLanguage.current

    var selectedId by remember { mutableStateOf(BuiltInFilms.STREET_400.id) }
    var activeFilter by remember { mutableStateOf(OpticalColorFilter.OFF) }
    var activeTab by remember { mutableIntStateOf(0) }
    var loupeOn by remember { mutableStateOf(false) }
    var showImportDialog by remember { mutableStateOf(false) }
    var importInput by remember { mutableStateOf("") }
    var feedbackBanner by remember { mutableStateOf<String?>(null) }

    val activeRecipe = recipes.firstOrNull { it.id == selectedId } ?: BuiltInFilms.STREET_400
    val previewParams = remember(activeRecipe, activeFilter, loupeOn, spectralEngineEnabled, maxAutoGain) {
        DarkroomParams.fromRecipe(
            recipe = activeRecipe,
            activeFilter = activeFilter,
            grainSeed = 73.0f,
            maxAutoGain = maxAutoGain,
            useSpectralLUT = spectralEngineEnabled
        ).copy(zoom = if (loupeOn) 2.2f else 1.0f)
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(PlataColors.ChassisBlack)
    ) {
        // Header
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(modifier = Modifier.size(7.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                Text(
                    text = "PRO CALIBRATION LAB",
                    color = PlataColors.TextPrimary,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = 1.4.sp
                )
                if (selectedId in modifiedIds) {
                    Text(
                        text = "MOD",
                        color = PlataColors.MechanicalRedGlow,
                        fontSize = 9.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
            Box(
                modifier = Modifier
                    .height(48.dp)
                    .clickable {
                        audio.playFilterClick()
                        onDismiss()
                    }
                    .padding(horizontal = 10.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(tr("关闭"), color = PlataColors.BrushedSilver, fontSize = 13.sp, fontWeight = FontWeight.Medium)
            }
        }

        // Live GPU Preview + Loupe + Filter Strip
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp)
                .height(195.dp)
                .clip(RoundedCornerShape(10.dp))
                .border(0.9.dp, PlataColors.EtchedLine, RoundedCornerShape(10.dp))
        ) {
            PlataGLViewport(
                bitmap = sampleBitmap,
                params = previewParams,
                useExternalCamera = false,
                modifier = Modifier.fillMaxSize()
            )
            Box(
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(8.dp)
                    .clip(RoundedCornerShape(5.dp))
                    .background(Color(0xC8000000))
                    .padding(horizontal = 8.dp, vertical = 4.dp)
            ) {
                Text(
                    text = "${activeRecipe.name} · ${if (spectralEngineEnabled) "81-λ" else "3-CH"}${if (loupeOn) " · 1:1 2.2×" else ""}",
                    color = Color.White,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace
                )
            }
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(8.dp)
                    .clip(RoundedCornerShape(5.dp))
                    .background(if (loupeOn) PlataColors.MechanicalRed else Color(0xC8000000))
                    .clickable {
                        audio.playSwitchSnap()
                        loupeOn = !loupeOn
                    }
                    .padding(horizontal = 9.dp, vertical = 5.dp)
            ) {
                Text(
                    text = if (loupeOn) "1:1 ON" else "1:1",
                    color = Color.White,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace
                )
            }
            if (!feedbackBanner.isNullOrEmpty()) {
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .padding(bottom = 8.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(Color(0xDD141518))
                        .border(0.8.dp, PlataColors.MechanicalRed, RoundedCornerShape(12.dp))
                        .padding(horizontal = 10.dp, vertical = 4.dp)
                ) {
                    Text(feedbackBanner ?: "", color = Color.White, fontSize = 10.5.sp, fontFamily = FontFamily.Monospace)
                }
            }
        }

        // Filter row
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            OpticalColorFilter.entries.forEach { f ->
                val isOn = activeFilter == f
                Row(
                    modifier = Modifier
                        .weight(1f)
                        .height(30.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(if (isOn) PlataColors.ChassisElevated else PlataColors.ChassisRecessed)
                        .border(0.8.dp, if (isOn) PlataColors.BrushedSilver else PlataColors.EtchedLine, RoundedCornerShape(6.dp))
                        .clickable {
                            audio.playFilterClick()
                            activeFilter = f
                        },
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    OpticalGlassLensBead(filter = f, diameter = 8.dp)
                    Spacer(modifier = Modifier.size(4.dp))
                    Text(
                        text = f.code,
                        color = if (isOn) Color.White else PlataColors.TextMuted,
                        fontSize = 9.5.sp,
                        fontWeight = if (isOn) FontWeight.Bold else FontWeight.Normal,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }

        // Stock selector strip
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(horizontal = 16.dp),
            horizontalArrangement = Arrangement.spacedBy(7.dp)
        ) {
            BuiltInFilms.ALL.forEach { base ->
                val isSel = selectedId == base.id
                val isMod = base.id in modifiedIds
                Row(
                    modifier = Modifier
                        .height(34.dp)
                        .clip(RoundedCornerShape(7.dp))
                        .background(if (isSel) PlataColors.ChassisElevated else PlataColors.ChassisRecessed)
                        .border(0.9.dp, if (isSel) PlataColors.MechanicalRed else PlataColors.EtchedLine, RoundedCornerShape(7.dp))
                        .clickable {
                            audio.playFilterClick()
                            selectedId = base.id
                        }
                        .padding(horizontal = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    if (isMod) {
                        Box(modifier = Modifier.size(5.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                    }
                    Text(
                        text = base.name,
                        color = if (isSel) Color.White else PlataColors.TextMuted,
                        fontSize = 10.5.sp,
                        fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }

        // Group tabs
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 8.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            TAB_LABELS.forEachIndexed { idx, label ->
                val isOn = activeTab == idx
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .height(34.dp)
                        .clip(RoundedCornerShape(7.dp))
                        .background(if (isOn) PlataColors.ChassisElevated else PlataColors.ChassisRecessed)
                        .border(0.8.dp, if (isOn) PlataColors.BrushedSilver else PlataColors.EtchedLine, RoundedCornerShape(7.dp))
                        .clickable {
                            audio.playFilterClick()
                            activeTab = idx
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = tr(label),
                        color = if (isOn) Color.White else PlataColors.TextMuted,
                        fontSize = 10.5.sp,
                        fontWeight = if (isOn) FontWeight.Bold else FontWeight.Normal,
                        fontFamily = FontFamily.Monospace
                    )
                }
            }
        }

        // Sliders body
        LazyColumn(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(9.dp)
        ) {
            when (activeTab) {
                0 -> {
                    item {
                        CalSlider("BASE CONTRAST (Gbar)", "乳剂基础反差斜率", activeRecipe.baseContrast, 0.55f..1.85f, "%.2f") {
                            onUpdateRecipe(activeRecipe.copy(baseContrast = it))
                        }
                    }
                    item {
                        CalSlider("ASYMMETRY (nu)", "趾部/肩部不对称度 (>1长趾，<1硬黑)", activeRecipe.nu, 0.40f..2.00f, "%.2f") {
                            onUpdateRecipe(activeRecipe.copy(nu = it))
                        }
                    }
                    item {
                        CalSlider("BLACK FLOOR (Dmin)", "暗部黑位托底/烟熏底雾", activeRecipe.blackFloor, 0.0f..0.09f, "%.3f") {
                            onUpdateRecipe(activeRecipe.copy(blackFloor = it))
                        }
                    }
                    item {
                        CalSlider("WHITE CEILING", "相纸高光肩部封顶", activeRecipe.whiteCeil, 0.88f..1.00f, "%.3f") {
                            onUpdateRecipe(activeRecipe.copy(whiteCeil = it))
                        }
                    }
                    item {
                        CalSlider("PIVOT EV", "18%灰中调偏移 (+迫冲偏暗)", activeRecipe.pivotEV, -0.45f..0.60f, "%+.2f EV") {
                            onUpdateRecipe(activeRecipe.copy(pivotEV = it))
                        }
                    }
                }
                1 -> {
                    item {
                        CalSlider("GRAIN STRENGTH (RMS)", "中灰银盐颗粒强度标准差", activeRecipe.grainStrength, 0.0f..0.11f, "%.3f") {
                            onUpdateRecipe(activeRecipe.copy(grainStrength = it))
                        }
                    }
                    item {
                        CalSlider("CRYSTAL SCALE", "单粒银盐晶体物理直径", activeRecipe.grainSize, 0.65f..3.20f, "%.2f px") {
                            onUpdateRecipe(activeRecipe.copy(grainSize = it))
                        }
                    }
                    item {
                        CalSlider("CLUMP MIX", "粗聚团与微晶混合比例", activeRecipe.grainClumpMix, 0.05f..0.80f, "%.2f") {
                            onUpdateRecipe(activeRecipe.copy(grainClumpMix = it))
                        }
                    }
                    item {
                        CalSlider("CRYSTAL MORPHOLOGY", "0.0 扁平片状晶体(丝滑) ↔ 1.0 立方体银粒(硬朗脆感)", activeRecipe.grainMorphology, 0.0f..1.0f, "%.2f") {
                            onUpdateRecipe(activeRecipe.copy(grainMorphology = it))
                        }
                    }
                    item {
                        CalSlider("SHADOW FLOOR GRAIN", "暗部相纸基底颗粒残留权重", activeRecipe.grainShadowFloor, 0.02f..0.35f, "%.2f") {
                            onUpdateRecipe(activeRecipe.copy(grainShadowFloor = it))
                        }
                    }
                }
                2 -> {
                    item {
                        CalSlider("FILM RESOLUTION MTF SOFTNESS", "颗粒前线性域柔化 · 抵消手机算法过锐", activeRecipe.filmSoftness, 0.0f..0.45f, "%.2f") {
                            onUpdateRecipe(activeRecipe.copy(filmSoftness = it))
                        }
                    }
                    item {
                        CalSlider("CALLIER Q-FACTOR BITE", "金属银粒卡利尔散射 · 中灰密度区脆度", activeRecipe.callierQ, 0.0f..0.38f, "%.2f") {
                            onUpdateRecipe(activeRecipe.copy(callierQ = it))
                        }
                    }
                    item {
                        CalSlider("ADJACENCY ACUTANCE (DoG)", "显影边缘邻近效应微反差", activeRecipe.acutanceAmount, -0.20f..0.45f, "%+.2f") {
                            onUpdateRecipe(activeRecipe.copy(acutanceAmount = it))
                        }
                    }
                    item {
                        CalSlider("HALATION GLOW", "线性域双半径高光光晕强度", activeRecipe.halationGlow, 0.0f..0.45f, "%.2f") {
                            onUpdateRecipe(activeRecipe.copy(halationGlow = it))
                        }
                    }
                    item {
                        CalSlider("HALATION THRESHOLD", "高光溢光触发线性曝光阈值", activeRecipe.halationThresh, 0.55f..1.30f, "%.2f") {
                            onUpdateRecipe(activeRecipe.copy(halationThresh = it))
                        }
                    }
                }
                else -> {
                    item {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(9.dp))
                                .background(PlataColors.ChassisRecessed)
                                .border(0.7.dp, PlataColors.EtchedLine, RoundedCornerShape(9.dp))
                                .padding(horizontal = 12.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Column(modifier = Modifier.weight(1f)) {
                                Text("81-λ CONTINUOUS SPECTRAL ATLAS", color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                                Text(tr("关闭或修改 RGB 权重时切换自定义三通道"), color = PlataColors.TextMuted, fontSize = 10.sp)
                            }
                            com.plata.darkroom.ui.components.MechanicalCameraLeverSwitch(
                                checked = spectralEngineEnabled,
                                onCheckedChange = {
                                    audio.playSwitchSnap()
                                    onToggleSpectralEngine(it)
                                }
                            )
                        }
                    }
                    item {
                        CalSlider("RED SENSITIVITY (wR)", "红光灵敏度 (自动归一化)", activeRecipe.filmWeightR, 0.005f..0.50f, "%.3f") { v ->
                            val sum = (v + activeRecipe.filmWeightG + activeRecipe.filmWeightB).coerceAtLeast(1e-4f)
                            onUpdateRecipe(activeRecipe.copy(filmWeightR = v / sum, filmWeightG = activeRecipe.filmWeightG / sum, filmWeightB = activeRecipe.filmWeightB / sum))
                        }
                    }
                    item {
                        CalSlider("GREEN SENSITIVITY (wG)", "绿光灵敏度 (植被/肤色明度)", activeRecipe.filmWeightG, 0.10f..0.70f, "%.3f") { v ->
                            val sum = (activeRecipe.filmWeightR + v + activeRecipe.filmWeightB).coerceAtLeast(1e-4f)
                            onUpdateRecipe(activeRecipe.copy(filmWeightR = activeRecipe.filmWeightR / sum, filmWeightG = v / sum, filmWeightB = activeRecipe.filmWeightB / sum))
                        }
                    }
                    item {
                        CalSlider("BLUE SENSITIVITY (wB)", "蓝光灵敏度 (天空明度)", activeRecipe.filmWeightB, 0.10f..0.75f, "%.3f") { v ->
                            val sum = (activeRecipe.filmWeightR + activeRecipe.filmWeightG + v).coerceAtLeast(1e-4f)
                            onUpdateRecipe(activeRecipe.copy(filmWeightR = activeRecipe.filmWeightR / sum, filmWeightG = activeRecipe.filmWeightG / sum, filmWeightB = v / sum))
                        }
                    }
                    item {
                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            PaperTone.entries.forEach { tone ->
                                val isOn = activeRecipe.paperTone == tone
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .height(38.dp)
                                        .clip(RoundedCornerShape(7.dp))
                                        .background(if (isOn) PlataColors.ChassisElevated else PlataColors.ChassisRecessed)
                                        .border(0.8.dp, if (isOn) PlataColors.MechanicalRed else PlataColors.EtchedLine, RoundedCornerShape(7.dp))
                                        .clickable {
                                            audio.playSwitchSnap()
                                            onUpdateRecipe(activeRecipe.copy(paperTone = tone))
                                        },
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = "${tone.code} · ${tr(tone.labelZh)}",
                                        color = if (isOn) Color.White else PlataColors.TextMuted,
                                        fontSize = 10.sp,
                                        fontWeight = if (isOn) FontWeight.Bold else FontWeight.Normal,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                            }
                        }
                    }
                }
            }
            item { Spacer(modifier = Modifier.height(10.dp)) }
        }

        // Bottom action dock
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .background(PlataColors.ChassisPanel)
                .border(0.8.dp, PlataColors.EtchedLine)
                .padding(horizontal = 14.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Box(
                modifier = Modifier
                    .height(48.dp)
                    .clip(RoundedCornerShape(9.dp))
                    .background(PlataColors.ChassisRecessed)
                    .border(0.8.dp, PlataColors.BrushedSilverDark, RoundedCornerShape(9.dp))
                    .clickable {
                        audio.playSwitchSnap()
                        onResetRecipe(selectedId)
                        feedbackBanner = PlataL10n.trf("已重置 %@", currentLanguage, activeRecipe.name)
                    }
                    .padding(horizontal = 12.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(tr("重置本卷"), color = PlataColors.BrushedSilver, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
            }

            Box(
                modifier = Modifier
                    .weight(1f)
                    .height(48.dp)
                    .clip(RoundedCornerShape(9.dp))
                    .background(PlataColors.ChassisRecessed)
                    .border(0.8.dp, PlataColors.BrushedSilverDark, RoundedCornerShape(9.dp))
                    .clickable {
                        audio.playFilterClick()
                        importInput = ""
                        showImportDialog = true
                    },
                contentAlignment = Alignment.Center
            ) {
                Text(tr("导入 JSON"), color = PlataColors.TextPrimary, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
            }

            Box(
                modifier = Modifier
                    .weight(1.2f)
                    .height(48.dp)
                    .clip(RoundedCornerShape(9.dp))
                    .background(PlataColors.MechanicalRed)
                    .clickable {
                        audio.playFilmLoad()
                        onExportJson()
                    },
                contentAlignment = Alignment.Center
            ) {
                Text(tr("导出校准 JSON"), color = Color.White, fontSize = 11.5.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
            }
        }
    }

    if (showImportDialog) {
        AlertDialog(
            onDismissRequest = { showImportDialog = false },
            containerColor = PlataColors.ChassisPanel,
            title = { Text(tr("导入专业校准 JSON"), color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(tr("粘贴 iOS / Android 导出的 PLATA Calibration JSON，即可一键同步 6 款胶卷参数。"), color = PlataColors.TextSecondary, fontSize = 11.5.sp)
                    OutlinedTextField(
                        value = importInput,
                        onValueChange = { importInput = it },
                        minLines = 4,
                        maxLines = 8,
                        colors = OutlinedTextFieldDefaults.colors(
                            focusedBorderColor = PlataColors.BrushedSilver,
                            unfocusedBorderColor = PlataColors.EtchedLine,
                            focusedTextColor = Color.White,
                            unfocusedTextColor = Color.White
                        )
                    )
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        val res = onImportJson(importInput)
                        res.onSuccess { count ->
                            audio.playFilmLoad()
                            showImportDialog = false
                            feedbackBanner = PlataL10n.trf("已导入 %@ 款胶卷专业校准", currentLanguage, count)
                        }.onFailure { err ->
                            feedbackBanner = PlataL10n.trf("导入失败：%@", currentLanguage, err.message ?: "")
                        }
                    }
                ) {
                    Text(tr("验证并导入"), color = PlataColors.MechanicalRedGlow, fontWeight = FontWeight.Bold)
                }
            },
            dismissButton = {
                TextButton(onClick = { showImportDialog = false }) {
                    Text(tr("取消"), color = PlataColors.TextSecondary)
                }
            }
        )
    }
}

@Composable
private fun CalSlider(
    title: String,
    subtitle: String,
    value: Float,
    range: ClosedFloatingPointRange<Float>,
    fmt: String,
    onValueChange: (Float) -> Unit
) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(9.dp))
            .background(PlataColors.ChassisRecessed)
            .border(0.7.dp, PlataColors.EtchedLine, RoundedCornerShape(9.dp))
            .padding(horizontal = 12.dp, vertical = 9.dp)
    ) {
        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
            Column(modifier = Modifier.weight(1f)) {
                Text(title, color = PlataColors.TextPrimary, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, fontFamily = FontFamily.Monospace)
                Text(tr(subtitle), color = PlataColors.TextMuted, fontSize = 10.sp)
            }
            Text(
                text = String.format(Locale.US, fmt, value),
                color = PlataColors.BrushedSilver,
                fontSize = 11.5.sp,
                fontWeight = FontWeight.Bold,
                fontFamily = FontFamily.Monospace
            )
        }
        Slider(
            value = value.coerceIn(range.start, range.endInclusive),
            onValueChange = onValueChange,
            valueRange = range,
            colors = SliderDefaults.colors(
                thumbColor = PlataColors.BrushedSilver,
                activeTrackColor = PlataColors.MechanicalRed,
                inactiveTrackColor = Color(0xFF2C2E35)
            )
        )
    }
}
