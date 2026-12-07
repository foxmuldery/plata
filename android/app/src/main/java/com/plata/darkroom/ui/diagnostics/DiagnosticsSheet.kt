package com.plata.darkroom.ui.diagnostics

import android.os.Build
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.ui.text.style.TextAlign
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
import com.plata.darkroom.data.FirstLaunchSnapshot
import com.plata.darkroom.data.LaunchSessionRecord
import com.plata.darkroom.model.CaptureSourceMode
import com.plata.darkroom.model.FocalLengthMode
import com.plata.darkroom.model.HardwarePipelineTier
import com.plata.darkroom.model.ScreenOrientationMode
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.ui.theme.PlataColors
import com.plata.darkroom.updater.UpdateReleaseInfo

@Composable
fun DiagnosticsSheet(
    appVersion: String,
    buildNumber: String,
    gpuRenderer: String,
    firstLaunchSnapshot: FirstLaunchSnapshot?,
    soundEnabled: Boolean,
    hapticsEnabled: Boolean,
    volumeShutterEnabled: Boolean,
    horizonLevelEnabled: Boolean,
    orthoSoftProtection: Boolean,
    spectralEngineEnabled: Boolean,
    captureSourceMode: CaptureSourceMode,
    saveRawDngEnabled: Boolean,
    isRawSensorSupported: Boolean,
    screenOrientationMode: ScreenOrientationMode,
    focalLengthMode: FocalLengthMode = FocalLengthMode.CLASSIC,
    detectedLensSummary: String = "13mm · 24mm · 72mm",
    hardwarePipelineTier: HardwarePipelineTier = HardwarePipelineTier.FLAGSHIP_ADAPTIVE,
    appLanguage: com.plata.darkroom.model.AppLanguage,
    hasCalibrationOverrides: Boolean,
    sessions: List<LaunchSessionRecord>,
    isCheckingUpdate: Boolean,
    availableUpdate: UpdateReleaseInfo?,
    updateStatusText: String?,
    downloadProgress: Float?,
    autoUploadDiagnosticsEnabled: Boolean,
    isUploadingDiagnostics: Boolean,
    diagnosticsUploadReportId: String?,
    diagnosticsUploadError: String?,
    audio: PlataAudioHaptics,
    onOpenCalibrationLab: () -> Unit,
    onCheckForUpdate: () -> Unit,
    onInstallUpdate: (UpdateReleaseInfo) -> Unit,
    onToggleSound: (Boolean) -> Unit,
    onToggleHaptics: (Boolean) -> Unit,
    onToggleVolumeShutter: (Boolean) -> Unit,
    onToggleHorizonLevel: (Boolean) -> Unit,
    onToggleOrthoSoftProtection: (Boolean) -> Unit,
    onCycleCaptureSourceMode: () -> Unit,
    onOpenRawPipelineGuide: () -> Unit,
    onCycleAppLanguage: () -> Unit,
    onToggleSaveRawDng: (Boolean) -> Unit,
    onToggleAutoUploadDiagnostics: (Boolean) -> Unit,
    onSelectScreenOrientationMode: (ScreenOrientationMode) -> Unit,
    onSelectFocalLengthMode: (FocalLengthMode) -> Unit = {},
    onUploadDiagnostics: () -> Unit,
    onExportFullReport: () -> Unit,
    onExportErrorReport: () -> Unit = {},
    onDismiss: () -> Unit
) {
    BackHandler { onDismiss() }
    var expandedSessionId by remember { mutableStateOf(sessions.firstOrNull()?.sessionId) }
    var versionTapCount by remember { mutableIntStateOf(0) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(PlataColors.ChassisBlack)
    ) {
        // Header
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = "INSTRUMENT · OTA & DIAGNOSTICS",
                color = PlataColors.TextMuted,
                fontSize = 11.sp,
                fontWeight = FontWeight.Bold,
                fontFamily = FontFamily.Monospace,
                letterSpacing = 1.4.sp
            )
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
                Text(text = tr("关闭"), color = PlataColors.BrushedSilver, fontSize = 13.sp, fontWeight = FontWeight.Medium)
            }
        }

        LazyColumn(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth()
                .padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // 1. Nameplate & OTA Online Update Card
            item {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(PlataColors.ChassisPanel)
                        .border(0.9.dp, PlataColors.EtchedLine, RoundedCornerShape(12.dp))
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Box(modifier = Modifier.size(8.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                            Column {
                                Text(
                                    text = "AG47",
                                    color = Color.White,
                                    fontSize = 20.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace,
                                    letterSpacing = 4.sp
                                )
                                Text(
                                    text = "SILVER GELATIN · MONOCHROME",
                                    color = PlataColors.TextMuted,
                                    fontSize = 8.5.sp,
                                    fontWeight = FontWeight.Medium,
                                    fontFamily = FontFamily.Monospace,
                                    letterSpacing = 1.4.sp
                                )
                            }
                        }
                        Row(
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(PlataColors.ChassisRecessed)
                                .border(0.8.dp, PlataColors.BrushedSilverDark, RoundedCornerShape(6.dp))
                                .clickable {
                                    versionTapCount += 1
                                    audio.playFilterClick()
                                    if (versionTapCount >= 5) {
                                        versionTapCount = 0
                                        audio.playFilmLoad()
                                        onOpenCalibrationLab()
                                    }
                                }
                                .padding(horizontal = 9.dp, vertical = 5.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(5.dp)
                        ) {
                            if (hasCalibrationOverrides) {
                                Box(modifier = Modifier.size(5.dp).clip(CircleShape).background(PlataColors.MechanicalRed))
                            }
                            Text(
                                text = "v$appVersion (Build $buildNumber)",
                                color = PlataColors.BrushedSilver,
                                fontSize = 11.sp,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }

                    SpecLine("UPDATE FEED", "GitHub Releases · foxmuldery/plata")
                    SpecLine("HARDWARE", "${Build.MANUFACTURER} ${Build.MODEL}".trim())
                    SpecLine("SYSTEM", "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})")
                    SpecLine("OPENGL GPU", gpuRenderer)
                    SpecLine(
                        "SPECTRAL",
                        if (spectralEngineEnabled) "81-λ (380–780 nm) · sRGB ICC" else "3-CH Custom Override · sRGB ICC"
                    )
                    SpecLine(
                        "LENSES",
                        "$detectedLensSummary · ${tr(focalLengthMode.shortBadge)}"
                    )
                    SpecLine(
                        "PIPELINE",
                        "${hardwarePipelineTier.code} · RAW_SENSOR ${if (isRawSensorSupported) "READY" else "OPTICAL"}"
                    )
                    SpecLine(
                        "PAPER BOX",
                        com.plata.darkroom.model.PlataL10n.text(com.plata.darkroom.model.L10nKey.PAPER_BOX_LABEL, appLanguage)
                    )

                    Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(PlataColors.EtchedLine))

                    // OTA Update Status + Action Row
                    if (availableUpdate != null) {
                        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(PlataColors.MechanicalRedGlow))
                                Text(
                                    text = trf("发现新版本 v%@ (Build %@)", availableUpdate.versionName, availableUpdate.versionCode),
                                    color = PlataColors.WarmGoldHighlight,
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.Bold,
                                    fontFamily = FontFamily.Monospace
                                )
                            }
                            if (availableUpdate.notes.isNotBlank()) {
                                Text(
                                    text = availableUpdate.notes,
                                    color = PlataColors.TextSecondary,
                                    fontSize = 11.sp,
                                    lineHeight = 16.sp
                                )
                            }
                            if (downloadProgress != null) {
                                LinearProgressIndicator(
                                    progress = { downloadProgress.coerceIn(0f, 1f) },
                                    modifier = Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(3.dp)),
                                    color = PlataColors.MechanicalRedGlow,
                                    trackColor = PlataColors.ChassisRecessed
                                )
                                Text(
                                    text = trf("正在下载并校验 SHA-256 · %@%%", (downloadProgress * 100).toInt()),
                                    color = PlataColors.BrushedSilver,
                                    fontSize = 10.sp,
                                    fontFamily = FontFamily.Monospace
                                )
                            } else {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height(44.dp)
                                        .clip(RoundedCornerShape(8.dp))
                                        .background(Color(0xFF28181A))
                                        .border(1.1.dp, PlataColors.MechanicalRed, RoundedCornerShape(8.dp))
                                        .clickable {
                                            audio.playFilmLoad()
                                            onInstallUpdate(availableUpdate)
                                        },
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = trf("下载并联网安装 v%@", availableUpdate.versionName),
                                        color = Color.White,
                                        fontSize = 12.5.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                }
                            }
                        }
                    } else {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = updateStatusText ?: tr("支持联网检测与一键安装最新 APK"),
                                color = PlataColors.TextSecondary,
                                fontSize = 11.sp,
                                modifier = Modifier.weight(1f).padding(end = 10.dp)
                            )
                            Box(
                                modifier = Modifier
                                    .height(40.dp)
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(PlataColors.ChassisElevated)
                                    .border(0.9.dp, PlataColors.BrushedSilverDark, RoundedCornerShape(8.dp))
                                    .clickable(enabled = !isCheckingUpdate) {
                                        audio.playFilterClick()
                                        onCheckForUpdate()
                                    }
                                    .padding(horizontal = 12.dp),
                                contentAlignment = Alignment.Center
                            ) {
                                Text(
                                    text = if (isCheckingUpdate) tr("检测中...") else tr("检查更新"),
                                    color = Color.White,
                                    fontSize = 11.5.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                            }
                        }
                    }
                }
            }

            // 2. Permanent First-Launch Hardware & Install Snapshot
            if (firstLaunchSnapshot != null) {
                item {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(PlataColors.ChassisPanel)
                            .border(0.9.dp, PlataColors.EtchedLine, RoundedCornerShape(12.dp))
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            text = tr("FIRST LAUNCH SNAPSHOT · 首次启动档案"),
                            color = PlataColors.TextMuted,
                            fontSize = 10.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            letterSpacing = 1.sp
                        )
                        SpecLine("FIRST INSTALL", firstLaunchSnapshot.firstInstalledAtIso.take(19).replace("T", " "))
                        SpecLine("FIRST VERSION", trf("v%@ (Build %@) · 累计启动 %@ 次", firstLaunchSnapshot.firstAppVersion, firstLaunchSnapshot.firstBuildNumber, firstLaunchSnapshot.totalLaunchCount))
                        SpecLine("RAM / SCREEN", "${firstLaunchSnapshot.totalRamMb} MB · ${firstLaunchSnapshot.screenMetrics}")
                        SpecLine("CAMERA2", firstLaunchSnapshot.cameraHardwareSummary)
                    }
                }
            }

            // 3. Instrument Feedback & Optical Toggles
            item {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(PlataColors.ChassisPanel)
                        .border(0.9.dp, PlataColors.EtchedLine, RoundedCornerShape(12.dp))
                        .padding(horizontal = 14.dp, vertical = 6.dp)
                ) {
                    ToggleRow(
                        title = tr("机械音效"),
                        subtitle = tr("真实实录快门、拨盘、游标与暗房提示音"),
                        checked = soundEnabled,
                        onCheckedChange = onToggleSound
                    )
                    Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(PlataColors.EtchedLine))
                    ToggleRow(
                        title = tr("精密触感"),
                        subtitle = tr("棘轮刻度与快门机械阻尼震动反馈"),
                        checked = hapticsEnabled,
                        onCheckedChange = onToggleHaptics
                    )
                    Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(PlataColors.EtchedLine))
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(9.dp)
                    ) {
                        Column(modifier = Modifier.fillMaxWidth()) {
                            Text(
                                text = tr("横屏操作界面模式"),
                                color = Color.White,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                            Text(
                                text = tr(screenOrientationMode.labelZh),
                                color = PlataColors.TextSecondary,
                                fontSize = 10.5.sp
                            )
                        }
                        // 3-position CNC mechanical selector so users pick exact mode directly (zero blind cycling)
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(8.dp))
                                .background(Color.Black.copy(alpha = 0.50f))
                                .border(0.7.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(8.dp))
                                .padding(4.dp),
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            ScreenOrientationMode.entries.forEach { mode ->
                                val isSelected = screenOrientationMode == mode
                                Row(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(
                                            if (isSelected) {
                                                androidx.compose.ui.graphics.Brush.verticalGradient(
                                                    listOf(Color(0xFF3D4047), Color(0xFF24262E))
                                                )
                                            } else {
                                                androidx.compose.ui.graphics.Brush.verticalGradient(
                                                    listOf(Color.Black.copy(alpha = 0.35f), Color.Black.copy(alpha = 0.25f))
                                                )
                                            }
                                        )
                                        .border(
                                            width = if (isSelected) 0.9.dp else 0.6.dp,
                                            color = if (isSelected) PlataColors.BrushedSilver.copy(alpha = 0.55f) else Color.White.copy(alpha = 0.08f),
                                            shape = RoundedCornerShape(6.dp)
                                        )
                                        .clickable {
                                            if (!isSelected) {
                                                audio.playSwitchSnap()
                                                onSelectScreenOrientationMode(mode)
                                            }
                                        }
                                        .padding(vertical = 8.dp, horizontal = 4.dp),
                                    horizontalArrangement = Arrangement.Center,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(5.5.dp)
                                            .clip(androidx.compose.foundation.shape.CircleShape)
                                            .background(
                                                if (isSelected) PlataColors.MechanicalRed
                                                else PlataColors.BrushedSilverDark.copy(alpha = 0.35f)
                                            )
                                    )
                                    Spacer(modifier = Modifier.width(5.dp))
                                    Text(
                                        text = tr(mode.shortBadge),
                                        color = if (isSelected) Color.White else PlataColors.TextSecondary,
                                        fontSize = 11.sp,
                                        fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium,
                                        fontFamily = FontFamily.Monospace,
                                        maxLines = 1
                                    )
                                }
                            }
                        }
                    }
                    Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(PlataColors.EtchedLine))
                    // Dual Focal Length Mode Selector (Classic Street vs Native Zero-Crop Hardware Lenses)
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 10.dp),
                        verticalArrangement = Arrangement.spacedBy(9.dp)
                    ) {
                        Column(modifier = Modifier.fillMaxWidth()) {
                            Text(
                                text = tr("焦段滚轮预设模式"),
                                color = Color.White,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                            Text(
                                text = tr(focalLengthMode.labelZh),
                                color = PlataColors.TextSecondary,
                                fontSize = 10.5.sp
                            )
                        }
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(8.dp))
                                .background(Color.Black.copy(alpha = 0.50f))
                                .border(0.7.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(8.dp))
                                .padding(4.dp),
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            FocalLengthMode.entries.forEach { mode ->
                                val isSelected = focalLengthMode == mode
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(if (isSelected) PlataColors.MechanicalRed.copy(alpha = 0.88f) else Color.Transparent)
                                        .clickable {
                                            if (!isSelected) {
                                                audio.playSwitchSnap()
                                                onSelectFocalLengthMode(mode)
                                            }
                                        }
                                        .padding(vertical = 8.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = tr(mode.shortBadge),
                                        color = if (isSelected) Color.White else PlataColors.TextSecondary,
                                        fontSize = 11.sp,
                                        fontWeight = if (isSelected) FontWeight.Bold else FontWeight.Medium,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                            }
                        }
                    }
                    Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(PlataColors.EtchedLine))
                    // Hardware-locked capture pipeline readout (zero user switching confusion)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 10.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = tr("硬件自适应采集管线"),
                                color = Color.White,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                            Text(
                                text = tr(hardwarePipelineTier.summaryZh),
                                color = PlataColors.TextSecondary,
                                fontSize = 10.5.sp
                            )
                        }
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(PlataColors.ChassisRecessed)
                                .border(0.8.dp, PlataColors.BrushedSilverDark, RoundedCornerShape(6.dp))
                                .padding(horizontal = 9.dp, vertical = 5.dp)
                        ) {
                            Text(
                                text = tr(hardwarePipelineTier.shortBadge),
                                color = if (hardwarePipelineTier == HardwarePipelineTier.FLAGSHIP_ADAPTIVE) Color(0xFFFFD60A) else PlataColors.BrushedSilver,
                                fontSize = 10.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }
                    Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(PlataColors.EtchedLine))
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                audio.playSwitchSnap()
                                onCycleAppLanguage()
                            }
                            .padding(vertical = 10.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = com.plata.darkroom.model.PlataL10n.text(com.plata.darkroom.model.L10nKey.LANGUAGE_TITLE, appLanguage),
                                color = Color.White,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                            Text(
                                text = appLanguage.nativeLabel,
                                color = PlataColors.TextSecondary,
                                fontSize = 10.5.sp
                            )
                        }
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(PlataColors.ChassisRecessed)
                                .border(0.8.dp, PlataColors.BrushedSilverDark, RoundedCornerShape(6.dp))
                                .padding(horizontal = 9.dp, vertical = 5.dp)
                        ) {
                            Text(
                                text = appLanguage.shortBadge,
                                color = PlataColors.WarmGoldHighlight,
                                fontSize = 10.5.sp,
                                fontWeight = FontWeight.Bold,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }
                    Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(PlataColors.EtchedLine))
                    ToggleRow(
                        title = tr("相册同步保存 DNG 底片"),
                        subtitle = tr("支持 Camera2 RAW_SENSOR 时同步写入带方向原生 DNG"),
                        checked = saveRawDngEnabled,
                        onCheckedChange = onToggleSaveRawDng
                    )
                    Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(PlataColors.EtchedLine))
                    ToggleRow(
                        title = tr("实体音量键盲拍快门"),
                        subtitle = tr("街头按音量加/减键零延迟击发快门，不弹出音量条"),
                        checked = volumeShutterEnabled,
                        onCheckedChange = onToggleVolumeShutter
                    )
                    Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(PlataColors.EtchedLine))
                    ToggleRow(
                        title = tr("陀螺仪电子水平仪"),
                        subtitle = tr("取景器中线 ±1° 归零触发精密微震动提示"),
                        checked = horizonLevelEnabled,
                        onCheckedChange = onToggleHorizonLevel
                    )
                    Box(modifier = Modifier.fillMaxWidth().height(0.7.dp).background(PlataColors.EtchedLine))
                    ToggleRow(
                        title = tr("自动匿名上报错误日志"),
                        subtitle = tr("遇到报错或内存警告时自动匿名上传近 10 次记录（0照片/0定位/0身份）"),
                        checked = autoUploadDiagnosticsEnabled,
                        onCheckedChange = onToggleAutoUploadDiagnostics
                    )
                }
            }

            // 4. Last 10 Launch Sessions
            item {
                Text(
                    text = trf("LAUNCH DIAGNOSTICS · 近 %@ 次启动记录", sessions.size),
                    color = PlataColors.TextMuted,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = 1.sp
                )
            }

            items(sessions, key = { it.sessionId }) { session ->
                val expanded = expandedSessionId == session.sessionId
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(PlataColors.ChassisPanel)
                        .border(0.8.dp, PlataColors.EtchedLine, RoundedCornerShape(10.dp))
                        .clickable {
                            audio.playDetentTick()
                            expandedSessionId = if (expanded) null else session.sessionId
                        }
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Text(
                            text = session.startedAtIso.take(19).replace("T", " "),
                            color = Color.White,
                            fontSize = 11.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                        Text(
                            text = "v${session.appVersion} (${session.buildNumber}) · E:${session.errorCount} W:${session.warningCount}",
                            color = if (session.errorCount > 0) PlataColors.MechanicalRedGlow else PlataColors.TextSecondary,
                            fontSize = 10.sp,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                    if (expanded) {
                        Spacer(modifier = Modifier.height(4.dp))
                        session.events.takeLast(16).forEach { ev ->
                            Text(
                                text = "[${ev.level}] [${ev.category}] ${ev.message}",
                                color = when (ev.level) {
                                    "FATAL", "ERROR" -> PlataColors.MechanicalRedGlow
                                    "WARN" -> PlataColors.AmberWarn
                                    else -> PlataColors.TextSecondary
                                },
                                fontSize = 10.sp,
                                fontFamily = FontFamily.Monospace,
                                lineHeight = 14.sp
                            )
                        }
                    }
                }
            }

            item { Spacer(modifier = Modifier.height(10.dp)) }
        }

        // Bottom Dual Action Dock: Local TXT Export + 1-Tap Anonymous Cloud Upload
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .background(PlataColors.ChassisPanel)
                .border(0.8.dp, PlataColors.EtchedLine)
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (diagnosticsUploadReportId != null) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(8.dp))
                        .background(PlataColors.ChassisRecessed)
                        .border(0.8.dp, PlataColors.BrushedSilverDark, RoundedCornerShape(8.dp))
                        .padding(horizontal = 12.dp, vertical = 7.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = "✓ " + trf("已匿名上报 · 编号 #%@", diagnosticsUploadReportId),
                        color = PlataColors.WarmGoldHighlight,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.Monospace
                    )
                }
            } else if (diagnosticsUploadError != null) {
                Text(
                    text = diagnosticsUploadError,
                    color = PlataColors.MechanicalRedGlow,
                    fontSize = 11.sp,
                    fontFamily = FontFamily.Monospace,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth()
                )
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Box(
                    modifier = Modifier
                        .weight(0.85f)
                        .height(48.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(PlataColors.ChassisElevated)
                        .border(0.9.dp, PlataColors.BrushedSilverDark, RoundedCornerShape(10.dp))
                        .clickable {
                            audio.playFilterClick()
                            onExportFullReport()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = tr("本地导出 TXT"),
                        color = PlataColors.BrushedSilver,
                        fontSize = 12.5.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1
                    )
                }

                Box(
                    modifier = Modifier
                        .weight(1.4f)
                        .height(48.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(Color(0xFF28181A))
                        .border(1.2.dp, PlataColors.MechanicalRed, RoundedCornerShape(10.dp))
                        .clickable(enabled = !isUploadingDiagnostics) {
                            audio.playFilmLoad()
                            onUploadDiagnostics()
                        },
                    contentAlignment = Alignment.Center
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        if (isUploadingDiagnostics) {
                            CircularProgressIndicator(
                                modifier = Modifier.size(14.dp),
                                color = Color.White,
                                strokeWidth = 1.8.dp
                            )
                        }
                        Text(
                            text = if (isUploadingDiagnostics) tr("正在上传匿名诊断...") else tr("一键上报给开发者"),
                            color = Color.White,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 1
                        )
                    }
                }
            }

            Text(
                text = tr("仅上传匿名技术日志（设备型号、耗时与报错），绝不含照片、定位或个人身份"),
                color = PlataColors.TextMuted,
                fontSize = 9.5.sp,
                fontFamily = FontFamily.Monospace,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth()
            )
        }
    }
}

@Composable
private fun SpecLine(label: String, value: String) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = label,
            color = PlataColors.TextMuted,
            fontSize = 9.5.sp,
            fontWeight = FontWeight.Bold,
            fontFamily = FontFamily.Monospace
        )
        Spacer(modifier = Modifier.size(8.dp))
        Text(
            text = value,
            color = PlataColors.TextPrimary,
            fontSize = 10.5.sp,
            fontFamily = FontFamily.Monospace,
            maxLines = 1
        )
    }
}

@Composable
private fun ToggleRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = 8.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f).padding(end = 12.dp)) {
            Text(text = title, color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            Text(text = subtitle, color = PlataColors.TextSecondary, fontSize = 10.5.sp)
        }
        com.plata.darkroom.ui.components.MechanicalCameraLeverSwitch(
            checked = checked,
            onCheckedChange = onCheckedChange
        )
    }
}
