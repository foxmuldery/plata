package com.plata.darkroom.ui.diagnostics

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
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.model.CaptureSourceMode
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.theme.PlataColors

private data class AndroidRawModeSpec(
    val mode: CaptureSourceMode,
    val tag: String,
    val title: String,
    val bestFor: String,
    val sharpness: String,
    val lowLight: String,
    val speed: String,
    val detail: String
)

/**
 * Dedicated German Precision Optical Manual explaining PLATA Android's Camera2 RAW_SENSOR & anti-sharpening
 * pipelines, accessible inside Settings (kept out of the main viewfinder to preserve distraction-free shooting).
 */
@Composable
fun RawPipelineGuideSheet(
    currentMode: CaptureSourceMode,
    saveRawDngEnabled: Boolean,
    isRawSensorSupported: Boolean,
    audio: PlataAudioHaptics,
    onSelectMode: (CaptureSourceMode) -> Unit,
    onToggleSaveRawDng: (Boolean) -> Unit,
    onDismiss: () -> Unit
) {
    BackHandler { onDismiss() }

    val specs = listOf(
        AndroidRawModeSpec(
            mode = CaptureSourceMode.AUTO_RAW,
            tag = "推荐 · DEFAULT",
            title = "AUTO RAW · 智能光学路由",
            bestFor = "全天候街拍 / 日常默认首选",
            sharpness = "零算法白边",
            lowLight = "暗光自动护噪",
            speed = "极快",
            detail = "白天充足光线（ISO < 1200）自动走 Camera2 RAW_SENSOR 零锐化原始信号；暗光高感自动回退低噪保护流，兼顾纯净胶片质感与夜间信噪比。"
        ),
        AndroidRawModeSpec(
            mode = CaptureSourceMode.FORCE_RAW,
            tag = "极致底片 · PURE",
            title = "BAYER RAW · 纯 Camera2 拜耳底片",
            bestFor = "晴天街拍 / 暗房深度重冲 / 纯粹银盐党",
            sharpness = "100% 零锐化",
            lowLight = "保留原始微噪",
            speed = "单帧直采",
            detail = "彻底绕开手机厂商的多帧强锐化、局部提亮与算法涂抹，直接采集 CMOS 线性光域 RAW 数据并可同步写出带方向原生 DNG（非 RAW_SENSOR 机型将自动回退）。"
        ),
        AndroidRawModeSpec(
            mode = CaptureSourceMode.PROCESSED,
            tag = "轻快 · LITE",
            title = "STANDARD · 标准光学流 + 双向反锐化",
            bestFor = "高频连拍 / 节省手机存储空间 / 全机型通用",
            sharpness = "前端反锐化柔化",
            lowLight = "系统多帧降噪",
            speed = "最快 / 体积最小",
            detail = "写入速度最快、占用空间最小。PLATA 会在 OpenGL ES 3.0 着色器前端施加物理双向高斯柔化，消除系统自带生硬锐化白边后再叠加银盐颗粒。"
        )
    )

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
                    text = tr("RAW 采集管线详解 · GUIDE"),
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
                .padding(horizontal = 16.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // Signal-Path Explanation Box
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(12.dp))
                    .background(PlataColors.ChassisRecessed)
                    .border(0.9.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(12.dp))
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Text(
                    text = tr("WHY RAW MATTERS · 为什么银盐黑白需要绕开手机算法锐化？"),
                    color = PlataColors.WarmGoldHighlight,
                    fontSize = 10.5.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace
                )
                Text(
                    text = tr("现代手机默认相机为了讨好直出观感，会对树叶、建筑边缘和皮肤施加激进的多帧锐化与局部提亮，转黑白后极易出现生硬的“数码塑料白边”。PLATA 原生 RAW 管线让你在源头切入线性光域，把影像轮廓完全交还给银盐乳剂与颗粒。"),
                    color = PlataColors.TextPrimary.copy(alpha = 0.90f),
                    fontSize = 12.sp,
                    lineHeight = 18.sp
                )
                Text(
                    text = trf(
                        "本机 Camera2 RAW_SENSOR 状态：%@",
                        if (isRawSensorSupported) tr("已就绪（支持原生拜耳 DNG）") else tr("当前相机未暴露 RAW_SENSOR，已自动启用前端双向反锐化")
                    ),
                    color = if (isRawSensorSupported) Color(0xFF8BE28B) else PlataColors.TextMuted,
                    fontSize = 10.5.sp,
                    fontFamily = FontFamily.Monospace
                )
            }

            Text(
                text = tr("SELECT PIPELINE · 点选切换当前采集模式"),
                color = PlataColors.TextMuted,
                fontSize = 10.5.sp,
                fontWeight = FontWeight.Bold,
                fontFamily = FontFamily.Monospace
            )

            specs.forEach { spec ->
                val isSelected = currentMode == spec.mode
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(if (isSelected) Color(0xFF1D1E23) else PlataColors.ChassisRecessed)
                        .border(
                            width = if (isSelected) 1.3.dp else 0.8.dp,
                            color = if (isSelected) PlataColors.WarmGoldHighlight.copy(alpha = 0.78f) else Color.White.copy(alpha = 0.11f),
                            shape = RoundedCornerShape(12.dp)
                        )
                        .clickable {
                            audio.playSwitchSnap()
                            onSelectMode(spec.mode)
                        }
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                            Box(
                                modifier = Modifier
                                    .size(8.dp)
                                    .clip(CircleShape)
                                    .background(if (isSelected) PlataColors.MechanicalRed else Color.White.copy(alpha = 0.2f))
                            )
                            Text(tr(spec.title), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
                        }
                        Text(
                            text = if (isSelected) tr("已启用") else tr(spec.tag),
                            color = if (isSelected) PlataColors.WarmGoldHighlight else PlataColors.TextMuted,
                            fontSize = 9.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                    Text(tr(spec.detail), color = PlataColors.TextPrimary.copy(alpha = 0.84f), fontSize = 12.sp, lineHeight = 17.sp)
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        RawMetricChip(tr("边缘质感"), tr(spec.sharpness), Modifier.weight(1f))
                        RawMetricChip(tr("弱光表现"), tr(spec.lowLight), Modifier.weight(1f))
                        RawMetricChip(tr("快门速度"), tr(spec.speed), Modifier.weight(1f))
                    }
                    Text(trf("适用场景：%@", tr(spec.bestFor)), color = PlataColors.WarmGoldHighlight.copy(alpha = 0.88f), fontSize = 11.sp)
                }
            }

            // Paired DNG Switch
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(11.dp))
                    .background(PlataColors.ChassisRecessed)
                    .border(0.8.dp, PlataColors.EtchedLine, RoundedCornerShape(11.dp))
                    .padding(14.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f).padding(end = 10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(tr("相册同步保存原生 DNG 底片"), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                    Text(
                        tr("开启后：RAW 拍摄时同步将零算法 DNG 原片写入相册，方便桌面端无损精修；关闭后仅保存轻量黑白成片。"),
                        color = PlataColors.TextSecondary,
                        fontSize = 11.sp,
                        lineHeight = 15.sp
                    )
                }
                Switch(
                    checked = saveRawDngEnabled,
                    onCheckedChange = {
                        audio.playSwitchSnap()
                        onToggleSaveRawDng(it)
                    },
                    colors = SwitchDefaults.colors(
                        checkedThumbColor = Color.White,
                        checkedTrackColor = PlataColors.MechanicalRed
                    )
                )
            }

            Spacer(modifier = Modifier.height(14.dp))
        }
    }
}

@Composable
private fun RawMetricChip(label: String, value: String, modifier: Modifier = Modifier) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(6.dp))
            .background(Color.Black.copy(alpha = 0.42f))
            .padding(horizontal = 7.dp, vertical = 5.dp)
    ) {
        Text(label, color = PlataColors.TextMuted, fontSize = 9.sp)
        Text(value, color = PlataColors.BrushedSilver, fontSize = 10.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}
