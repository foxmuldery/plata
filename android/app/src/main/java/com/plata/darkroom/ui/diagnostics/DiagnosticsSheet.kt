package com.plata.darkroom.ui.diagnostics

import com.plata.darkroom.feedback.FeedbackOrigin
import com.plata.darkroom.feedback.LocalFeedback
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.BuildConfig
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.license.Ag47LicenseCore
import com.plata.darkroom.license.OfflineLicenseSnapshot
import com.plata.darkroom.data.FirstLaunchSnapshot
import com.plata.darkroom.data.LaunchSessionRecord
import com.plata.darkroom.model.AppLanguage
import com.plata.darkroom.model.LocalAppLanguage
import com.plata.darkroom.model.CaptureSourceMode
import com.plata.darkroom.model.FocalLengthMode
import com.plata.darkroom.model.HardwarePipelineTier
import com.plata.darkroom.model.ScreenOrientationMode
import com.plata.darkroom.model.tr
import com.plata.darkroom.model.trf
import com.plata.darkroom.data.RecipeRepository
import com.plata.darkroom.ui.components.Ag47ProMicroBadge
import com.plata.darkroom.ui.components.CrimsonPilotDot
import com.plata.darkroom.ui.components.MachinedKnurledToggleSwitch
import com.plata.darkroom.ui.components.MachinedSlottedScrew
import com.plata.darkroom.ui.components.cncRecessedWell
import com.plata.darkroom.ui.components.sculptedKeyBackground
import com.plata.darkroom.ui.theme.PlataColors
import com.plata.darkroom.updater.PlataAppUpdater
import com.plata.darkroom.updater.UpdateReleaseInfo

/**
 * Ag47 v2.9.0 Skeuomorphic Pure-Single-Language Settings Page.
 * 100% Unified Camera Body Material System:
 * - Matte pebbled vulcanite leatherette chassis background
 * - Brushed satin titanium top plate with corner slotted micro-screws & crimson dot
 * - Recessed dark-anodized panels & physical diamond-knurled brushed-steel sliding switches
 * - Zero mixed Chinese/English headings; removed RAW/DNG, focal-mode, volume-shutter clutter
 */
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
    appLanguage: AppLanguage,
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
    onCancelUpdate: () -> Unit = {},
    onToggleSound: (Boolean) -> Unit,
    onToggleHaptics: (Boolean) -> Unit,
    onToggleVolumeShutter: (Boolean) -> Unit,
    onToggleHorizonLevel: (Boolean) -> Unit,
    onToggleOrthoSoftProtection: (Boolean) -> Unit,
    onCycleCaptureSourceMode: () -> Unit,
    onOpenRawPipelineGuide: () -> Unit,
    onCycleAppLanguage: () -> Unit,
    onSelectAppLanguage: ((AppLanguage) -> Unit)? = null,
    onToggleSaveRawDng: (Boolean) -> Unit,
    onToggleAutoUploadDiagnostics: (Boolean) -> Unit,
    onSelectScreenOrientationMode: (ScreenOrientationMode) -> Unit,
    onSelectFocalLengthMode: (FocalLengthMode) -> Unit = {},
    onUploadDiagnostics: () -> Unit,
    onExportFullReport: () -> Unit,
    onExportErrorReport: () -> Unit = {},
    hasProAccess: Boolean = true,
    remainingFreePrints: Int = RecipeRepository.MAX_FREE_PRINTS,
    simulateFreeTierEnabled: Boolean = false,
    licenseSnapshot: OfflineLicenseSnapshot = OfflineLicenseSnapshot(isLicensed = false),
    onToggleSimulateFreeTier: (Boolean) -> Unit = {},
    onOpenPaywallPreview: () -> Unit = {},
    onOpenLicenseActivation: () -> Unit = {},
    onDismiss: () -> Unit
) {
    val appContext = LocalContext.current.applicationContext
    val founderPrefs = remember(appContext) {
        appContext.getSharedPreferences("ag47_founder_gate_prefs", android.content.Context.MODE_PRIVATE)
    }
    val feedback = LocalFeedback.current
    var founderProPanelUnlocked by remember {
        mutableStateOf(founderPrefs.getBoolean("ag47_founder_pro_panel_unlocked", false))
    }
    var brandBadgeTapCount by remember { mutableIntStateOf(0) }
    var lastBrandBadgeTapMs by remember { mutableLongStateOf(0L) }
    var expandedSessionId by remember { mutableStateOf<String?>(null) }
    var versionTapCount by remember { mutableIntStateOf(0) }
    var showDiagnosticsLogsSubpage by remember { mutableStateOf(false) }

    BackHandler {
        if (showDiagnosticsLogsSubpage) {
            showDiagnosticsLogsSubpage = false
        } else {
            onDismiss()
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF101114))
    ) {
        // Matte Black Pebbled Vulcanite Leatherette Backdrop (identical to Camera Deck)
        Canvas(modifier = Modifier.fillMaxSize()) {
            val step = 6.dp.toPx()
            val cols = (size.width / step).toInt() + 1
            val rows = (size.height / step).toInt() + 1
            for (r in 0 until rows) {
                for (c in 0 until cols) {
                    val h = ((r * 73856093) xor (c * 19349663)) and 0xFF
                    if (h < 95) {
                        val alpha = if ((h and 1) == 0) 0.045f else 0.025f
                        val col = if ((h and 2) == 0) Color.White.copy(alpha = alpha) else Color.Black.copy(alpha = alpha * 3f)
                        drawCircle(
                            color = col,
                            radius = (1.15f + (h % 3) * 0.35f),
                            center = Offset(c * step + (h % 4), r * step + ((h shr 2) % 4))
                        )
                    }
                }
            }
        }

        Column(modifier = Modifier.fillMaxSize()) {
            // Brushed Satin Titanium Top Header Bar (Exact Match to Camera Top Plate: Left ● Ag47 | Center 设置 | Right ✕)
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .background(
                        Brush.verticalGradient(
                            listOf(Color(0xFFDFDFE3), Color(0xFFC5C7CC), Color(0xFFA9ACB3))
                        )
                    )
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(54.dp)
                        .padding(start = 18.dp, end = 10.dp)
                ) {
                    // Top-left red-dot + Ag47 brand badge strictly matching Camera top plate
                    // Silent 5-tap founder gate reveals/hides the Ag47+ beta preview panel without exposing it to regular testers.
                    val brandInteraction = remember { MutableInteractionSource() }
                    Row(
                        modifier = Modifier
                            .align(Alignment.CenterStart)
                            .clickable(
                                interactionSource = brandInteraction,
                                indication = null
                            ) {
                                val now = System.currentTimeMillis()
                                if (now - lastBrandBadgeTapMs > 1800L) {
                                    brandBadgeTapCount = 0
                                }
                                lastBrandBadgeTapMs = now
                                brandBadgeTapCount += 1
                                if (brandBadgeTapCount >= 5) {
                                    brandBadgeTapCount = 0
                                    audio.playFilmLoad()
                                    val next = !founderProPanelUnlocked
                                    founderProPanelUnlocked = next
                                    founderPrefs.edit().putBoolean("ag47_founder_pro_panel_unlocked", next).apply()
                                    if (!next && simulateFreeTierEnabled) {
                                        onToggleSimulateFreeTier(false)
                                    }
                                }
                            },
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.5.dp)
                    ) {
                        CrimsonPilotDot(size = 7.5.dp, glow = false, concave = true)
                        Text(
                            text = "Ag47",
                            color = Color(0xFF141518),
                            fontSize = 15.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.SansSerif,
                            letterSpacing = (-0.4).sp,
                            maxLines = 1
                        )
                    }

                    // Dead-center Settings title
                    Text(
                        text = tr("设置"),
                        color = Color(0xFF141518),
                        fontSize = 15.5.sp,
                        fontWeight = FontWeight.Bold,
                        fontFamily = FontFamily.SansSerif,
                        letterSpacing = (-0.3).sp,
                        maxLines = 1,
                        modifier = Modifier.align(Alignment.Center)
                    )

                    // Right circular machined close button
                    Box(
                        modifier = Modifier
                            .align(Alignment.CenterEnd)
                            .size(44.dp)
                            .clickable {
                                audio.playFilterClick()
                                onDismiss()
                            },
                        contentAlignment = Alignment.Center
                    ) {
                        Box(
                            modifier = Modifier
                                .size(28.dp)
                                .clip(CircleShape)
                                .background(
                                    Brush.linearGradient(
                                        listOf(Color(0xFFE0E0E3), Color(0xFFAEAFB4))
                                    )
                                )
                                .border(0.85.dp, Color.Black.copy(alpha = 0.45f), CircleShape),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = "✕",
                                color = Color(0xFF141518),
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Bold
                            )
                        }
                    }
                }
                // Machined top-plate bevel seam
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(1.5.dp)
                        .background(Color.Black.copy(alpha = 0.85f))
                )
            }

            LazyColumn(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .padding(horizontal = 14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                item { Spacer(modifier = Modifier.height(2.dp)) }

                // 0. Ag47+ Entitlement & Commercial License Panel
                // Strictly hidden from regular beta testers while PAYWALL_ENABLED == false unless unlocked via 5-tap on top-left Ag47 badge or an active cert exists.
                if (RecipeRepository.PAYWALL_ENABLED || founderProPanelUnlocked || simulateFreeTierEnabled || licenseSnapshot.isLicensed) {
                item {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color(0xFF16171B))
                            .border(
                                0.9.dp,
                                if (hasProAccess) Color.White.copy(alpha = 0.12f) else PlataColors.MechanicalRed.copy(alpha = 0.42f),
                                RoundedCornerShape(12.dp)
                            )
                            .padding(horizontal = 14.dp, vertical = 12.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Column(
                                modifier = Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(3.dp)
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    CrimsonPilotDot(size = 6.dp, glow = hasProAccess)
                                    Text(
                                        text = when {
                                            licenseSnapshot.isLicensed -> tr("Ag47+ · 已激活")
                                            hasProAccess -> tr("Ag47+ · 已解锁")
                                            else -> tr("Ag47 免费体验版")
                                        },
                                        color = Color.White,
                                        fontSize = 14.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                    if (!hasProAccess) {
                                        Ag47ProMicroBadge(compact = true, showLock = true)
                                    }
                                }
                                val activeCert = licenseSnapshot.payload
                                Text(
                                    text = when {
                                        licenseSnapshot.isLicensed && activeCert != null -> {
                                            val validity = activeCert.expiresAt?.let {
                                                "${tr("有效期至")} ${Ag47LicenseCore.formatBeijingDate(it)}"
                                            } ?: tr("永久有效")
                                            "${activeCert.licId} · $validity"
                                        }
                                        hasProAccess -> tr("全系 8 卷胶卷 · 6 片光学镜 · 无限暗房与装裱已启用")
                                        else -> trf("暗房试印剩余 %d/%d 张 · 可免费预览全部 Ag47+ 效果", remainingFreePrints, RecipeRepository.MAX_FREE_PRINTS)
                                    },
                                    color = PlataColors.TextMuted,
                                    fontSize = 11.sp
                                )
                            }
                            Spacer(modifier = Modifier.width(8.dp))
                            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                if (BuildConfig.ENABLE_LICENSE_CODE) {
                                    Box(
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(50))
                                            .background(Color.White.copy(alpha = 0.10f))
                                            .border(0.6.dp, Color.White.copy(alpha = 0.18f), RoundedCornerShape(50))
                                            .clickable {
                                                audio.playFilterClick()
                                                onOpenLicenseActivation()
                                            }
                                            .padding(horizontal = 11.dp, vertical = 6.dp)
                                    ) {
                                        Text(
                                            text = if (licenseSnapshot.isLicensed) tr("授权管理") else tr("激活码"),
                                            color = Color.White,
                                            fontSize = 11.sp,
                                            fontWeight = FontWeight.Bold
                                        )
                                    }
                                }
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(50))
                                        .background(if (hasProAccess) Color.White.copy(alpha = 0.10f) else PlataColors.MechanicalRed)
                                        .border(0.6.dp, Color.White.copy(alpha = 0.18f), RoundedCornerShape(50))
                                        .clickable {
                                            audio.playFilterClick()
                                            onOpenPaywallPreview()
                                        }
                                        .padding(horizontal = 11.dp, vertical = 6.dp)
                                ) {
                                    Text(
                                        text = if (hasProAccess) tr("查看权益") else tr("解锁 Ag47+"),
                                        color = Color.White,
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                }
                            }
                        }

                        if (!RecipeRepository.PAYWALL_ENABLED) {
                            Box(modifier = Modifier.fillMaxWidth().height(0.6.dp).background(Color.White.copy(alpha = 0.08f)))
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    Text(tr("模拟免费版视角"), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
                                    Text(tr("内测专用 · 开启后可实测所有 Ag+ 徽标与买断弹窗"), color = PlataColors.TextMuted, fontSize = 10.5.sp)
                                }
                                MachinedKnurledToggleSwitch(
                                    isOn = simulateFreeTierEnabled,
                                    onToggle = {
                                        audio.playSwitchSnap()
                                        onToggleSimulateFreeTier(!simulateFreeTierEnabled)
                                    }
                                )
                            }
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.End
                            ) {
                                Text(
                                    text = tr("隐藏面板"),
                                    color = PlataColors.TextMuted,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(6.dp))
                                        .clickable {
                                            audio.playFilterClick()
                                            if (simulateFreeTierEnabled) {
                                                onToggleSimulateFreeTier(false)
                                            }
                                            founderProPanelUnlocked = false
                                            founderPrefs.edit().putBoolean("ag47_founder_pro_panel_unlocked", false).apply()
                                        }
                                        .padding(horizontal = 8.dp, vertical = 4.dp)
                                )
                            }
                        }
                    }
                }
                }

                // 1. Machined Version Nameplate & OTA Update Plate
                item {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(
                                Brush.verticalGradient(listOf(Color(0xFF212328), Color(0xFF16171B)))
                            )
                            .border(0.9.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(12.dp))
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(9.dp)
                            ) {
                                CrimsonPilotDot(size = 8.dp, glow = true)
                                Column {
                                    Text(
                                        text = tr("Ag47 银盐相机"),
                                        color = Color.White,
                                        fontSize = 15.sp,
                                        fontWeight = FontWeight.Bold,
                                        fontFamily = FontFamily.SansSerif,
                                        letterSpacing = (-0.35).sp
                                    )
                                    Text(
                                        text = trf("版本 %@ · 构建 %@", appVersion, buildNumber),
                                        color = PlataColors.TextSecondary,
                                        fontSize = 11.sp,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                            }

                            // 5-Tap Hidden Calibration Lab Nameplate Pill
                            Row(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(7.dp))
                                    .cncRecessedWell(cornerRadius = 7.dp)
                                    .clickable {
                                        versionTapCount += 1
                                        audio.playFilterClick()
                                        if (versionTapCount >= 5) {
                                            versionTapCount = 0
                                            audio.playFilmLoad()
                                            onOpenCalibrationLab()
                                        }
                                    }
                                    .padding(horizontal = 10.dp, vertical = 6.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(5.dp)
                            ) {
                                if (hasCalibrationOverrides) {
                                    Box(
                                        modifier = Modifier
                                            .size(5.dp)
                                            .clip(CircleShape)
                                            .background(PlataColors.MechanicalRed)
                                    )
                                }
                                Text(
                                    text = "v$appVersion",
                                    color = PlataColors.BrushedSilver,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    fontFamily = FontFamily.Monospace
                                )
                            }
                        }

                        if (com.plata.darkroom.BuildConfig.ENABLE_SELF_UPDATER) {
                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .height(0.7.dp)
                                .background(Color.White.copy(alpha = 0.08f))
                        )

                        // Clean OTA Update Row (Direct distribution flavor only)
                        if (availableUpdate != null) {
                            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    CrimsonPilotDot(size = 6.dp, glow = true)
                                    Text(
                                        text = trf("发现新版本 v%@ (Build %@)", availableUpdate.versionName, availableUpdate.versionCode),
                                        color = PlataColors.WarmGoldHighlight,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                }
                                val displayUpdateNotes = availableUpdate.localizedNotes(
                                    LocalAppLanguage.current.resolvedConcrete().code
                                )
                                if (displayUpdateNotes.isNotBlank()) {
                                    Text(
                                        text = displayUpdateNotes,
                                        color = PlataColors.TextSecondary,
                                        fontSize = 11.sp,
                                        lineHeight = 15.sp
                                    )
                                }
                                if (downloadProgress != null) {
                                    LinearProgressIndicator(
                                        progress = { downloadProgress.coerceIn(0f, 1f) },
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .height(6.dp)
                                            .clip(RoundedCornerShape(3.dp)),
                                        color = PlataColors.MechanicalRedGlow,
                                        trackColor = Color(0xFF0C0D10)
                                    )
                                    Row(
                                        modifier = Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceBetween,
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        Text(
                                            text = updateStatusText?.takeIf { it.isNotBlank() }?.let {
                                                "$it · ${(downloadProgress * 100).toInt()}%"
                                            } ?: trf("正在下载更新 · %@%%", (downloadProgress * 100).toInt()),
                                            color = PlataColors.BrushedSilver,
                                            fontSize = 10.sp,
                                            fontFamily = FontFamily.Monospace,
                                            maxLines = 2,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.weight(1f).padding(end = 8.dp)
                                        )
                                        Box(
                                            modifier = Modifier
                                                .clip(RoundedCornerShape(6.dp))
                                                .background(Color(0xFF1E2026))
                                                .border(0.8.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(6.dp))
                                                .clickable {
                                                    audio.playSwitchSnap()
                                                    onCancelUpdate()
                                                }
                                                .padding(horizontal = 10.dp, vertical = 5.dp),
                                            contentAlignment = Alignment.Center
                                        ) {
                                            Text(
                                                text = tr("暂停"),
                                                color = PlataColors.TextPrimary,
                                                fontSize = 10.5.sp,
                                                fontWeight = FontWeight.Medium
                                            )
                                        }
                                    }
                                } else {
                                    val currentCode = buildNumber.toIntOrNull() ?: 0
                                    val matchedDelta = availableUpdate.deltaFor(currentCode)
                                    val appContext = LocalContext.current
                                    val savedPartial = remember(availableUpdate.sha256, currentCode, updateStatusText, downloadProgress) {
                                        PlataAppUpdater.getSavedPartialInfo(appContext, availableUpdate, currentCode)
                                    }
                                    val actionLabel = if (savedPartial != null && savedPartial.totalBytes > 0L) {
                                        val doneMb = String.format(java.util.Locale.US, "%.1f", savedPartial.downloadedBytes / (1024.0 * 1024.0))
                                        val totalMb = String.format(java.util.Locale.US, "%.1f", savedPartial.totalBytes / (1024.0 * 1024.0))
                                        val kindTag = if (savedPartial.isDelta) tr("增量") else tr("全量")
                                        "${trf("继续断点续传 v%@", availableUpdate.versionName)} · ${kindTag} ${doneMb}/${totalMb}MB"
                                    } else if (matchedDelta != null && availableUpdate.sizeBytes > 0L && matchedDelta.patchSizeBytes < availableUpdate.sizeBytes) {
                                        val deltaMb = String.format(java.util.Locale.US, "%.1f", matchedDelta.patchSizeBytes / (1024.0 * 1024.0))
                                        val savePct = (((availableUpdate.sizeBytes - matchedDelta.patchSizeBytes) * 100L) / availableUpdate.sizeBytes).toInt()
                                        "${trf("下载并安装 v%@", availableUpdate.versionName)} · ${tr("增量")} ${deltaMb}MB (-${savePct}%)"
                                    } else {
                                        trf("下载并安装 v%@", availableUpdate.versionName)
                                    }
                                    Box(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .height(42.dp)
                                            .clip(RoundedCornerShape(8.dp))
                                            .background(
                                                Brush.verticalGradient(listOf(Color(0xFFC8232C), Color(0xFF9F1820)))
                                            )
                                            .border(0.9.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(8.dp))
                                            .clickable {
                                                audio.playFilmLoad()
                                                onInstallUpdate(availableUpdate)
                                            },
                                        contentAlignment = Alignment.Center
                                    ) {
                                        Text(
                                            text = actionLabel,
                                            color = Color.White,
                                            fontSize = 12.2.sp,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis,
                                            modifier = Modifier.padding(horizontal = 8.dp)
                                        )
                                    }
                                    if (!updateStatusText.isNullOrBlank()) {
                                        Text(
                                            text = updateStatusText,
                                            color = PlataColors.TextSecondary,
                                            fontSize = 10.5.sp,
                                            maxLines = 2,
                                            overflow = TextOverflow.Ellipsis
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
                                    text = updateStatusText ?: tr("支持联网检测最新测试版"),
                                    color = PlataColors.TextSecondary,
                                    fontSize = 11.sp,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                    modifier = Modifier
                                        .weight(1f)
                                        .padding(end = 10.dp)
                                )
                                Box(
                                    modifier = Modifier
                                        .height(36.dp)
                                        .sculptedKeyBackground(cornerRadius = 8.dp)
                                        .clip(RoundedCornerShape(8.dp))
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
                }

                // 2. Mechanical Instrument Controls Panel (Knurled Sliding Switches + Orientation + Language)
                item {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(
                                Brush.verticalGradient(listOf(Color(0xFF1E2025), Color(0xFF15161A)))
                            )
                            .border(0.9.dp, Color.White.copy(alpha = 0.13f), RoundedCornerShape(12.dp))
                            .padding(horizontal = 14.dp, vertical = 6.dp)
                    ) {
                        SkeuomorphicToggleRow(
                            title = tr("机械音效"),
                            subtitle = tr("快门、拨盘与暗房实录声效"),
                            checked = soundEnabled,
                            onCheckedChange = onToggleSound
                        )
                        PanelHairline()
                        SkeuomorphicToggleRow(
                            title = tr("精密触感"),
                            subtitle = tr("棘轮刻度与快门阻尼震动"),
                            checked = hapticsEnabled,
                            onCheckedChange = onToggleHaptics
                        )
                        PanelHairline()
                        SkeuomorphicToggleRow(
                            title = tr("电子水平仪"),
                            subtitle = tr("取景器中线水平归零微震提示"),
                            checked = horizonLevelEnabled,
                            onCheckedChange = onToggleHorizonLevel
                        )
                        PanelHairline()
                        SkeuomorphicToggleRow(
                            title = tr("保留彩色原片"),
                            subtitle = tr("拍摄时同步保存彩色原片至相册（关闭仅存黑白，暗房底片库不受影响）"),
                            checked = saveRawDngEnabled,
                            onCheckedChange = onToggleSaveRawDng
                        )
                        PanelHairline()

                        // Landscape Mode 3-Way CNC Selector (不变 / 标准 / 进阶)
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(vertical = 11.dp),
                            verticalArrangement = Arrangement.spacedBy(9.dp)
                        ) {
                            Text(
                                text = tr("横屏"),
                                color = Color.White,
                                fontSize = 13.5.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .cncRecessedWell(cornerRadius = 9.dp)
                                    .padding(4.dp),
                                horizontalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                val labels = mapOf(
                                    ScreenOrientationMode.PORTRAIT to tr("不变"),
                                    ScreenOrientationMode.STANDARD to tr("标准"),
                                    ScreenOrientationMode.AUTO to tr("进阶")
                                )
                                listOf(
                                    ScreenOrientationMode.PORTRAIT,
                                    ScreenOrientationMode.STANDARD,
                                    ScreenOrientationMode.AUTO
                                ).forEach { mode ->
                                    val isSel = screenOrientationMode == mode
                                    Row(
                                        modifier = Modifier
                                            .weight(1f)
                                            .height(34.dp)
                                            .clip(RoundedCornerShape(6.dp))
                                            .background(
                                                if (isSel) {
                                                    Brush.verticalGradient(listOf(Color(0xFFDADCE0), Color(0xFFB5B8BF)))
                                                } else {
                                                    Brush.verticalGradient(listOf(Color(0xFF1A1C21), Color(0xFF141519)))
                                                }
                                            )
                                            .border(
                                                width = if (isSel) 0.9.dp else 0.6.dp,
                                                color = if (isSel) Color.White.copy(alpha = 0.72f) else Color.White.copy(alpha = 0.08f),
                                                shape = RoundedCornerShape(6.dp)
                                            )
                                            .clickable {
                                                if (!isSel) {
                                                    audio.playSwitchSnap()
                                                    onSelectScreenOrientationMode(mode)
                                                }
                                            },
                                        horizontalArrangement = Arrangement.Center,
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        if (isSel) {
                                            Box(
                                                modifier = Modifier
                                                    .size(5.dp)
                                                    .clip(CircleShape)
                                                    .background(PlataColors.MechanicalRed)
                                            )
                                            Spacer(modifier = Modifier.width(5.dp))
                                        }
                                        Text(
                                            text = labels[mode] ?: tr(mode.shortBadge),
                                            color = if (isSel) Color(0xFF141518) else PlataColors.TextSecondary,
                                            fontSize = 11.5.sp,
                                            fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium,
                                            maxLines = 1
                                        )
                                    }
                                }
                            }
                            Text(
                                text = tr(screenOrientationMode.labelZh),
                                color = PlataColors.TextMuted,
                                fontSize = 11.sp,
                                lineHeight = 15.sp
                            )
                        }

                        PanelHairline()

                        // CNC Knurled Horizontal Language Dial (globe symbol + simultaneously visible native scripts!)
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(vertical = 11.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Canvas(modifier = Modifier.size(14.dp)) {
                                        val s = 1.2.dp.toPx()
                                        val c = PlataColors.BrushedSilver
                                        val r = size.minDimension * 0.44f
                                        val cx = size.width * 0.5f
                                        val cy = size.height * 0.5f
                                        drawCircle(color = c, radius = r, center = androidx.compose.ui.geometry.Offset(cx, cy), style = androidx.compose.ui.graphics.drawscope.Stroke(s))
                                        drawLine(color = c, start = androidx.compose.ui.geometry.Offset(cx - r, cy), end = androidx.compose.ui.geometry.Offset(cx + r, cy), strokeWidth = s * 0.9f)
                                        drawOval(
                                            color = c,
                                            topLeft = androidx.compose.ui.geometry.Offset(cx - r * 0.48f, cy - r),
                                            size = androidx.compose.ui.geometry.Size(r * 0.96f, r * 2f),
                                            style = androidx.compose.ui.graphics.drawscope.Stroke(s * 0.9f)
                                        )
                                    }
                                    Text(
                                        text = tr("界面语言"),
                                        color = Color.White,
                                        fontSize = 13.5.sp,
                                        fontWeight = FontWeight.SemiBold
                                    )
                                }
                                Text(
                                    text = if (appLanguage.code.equals("auto", ignoreCase = true) || appLanguage.code.equals("system", ignoreCase = true)) tr("跟随系统") else appLanguage.nativeLabel,
                                    color = PlataColors.MechanicalRedGlow,
                                    fontSize = 11.sp,
                                    fontWeight = FontWeight.SemiBold,
                                    fontFamily = FontFamily.Monospace
                                )
                            }

                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(44.dp)
                                    .cncRecessedWell(cornerRadius = 9.dp)
                            ) {
                                Canvas(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height(8.dp)
                                        .align(Alignment.BottomCenter)
                                ) {
                                    val step = 5.5.dp.toPx()
                                    var x = 0f
                                    var idx = 0
                                    while (x < size.width) {
                                        val isMajor = (idx % 4 == 0)
                                        val h = (if (isMajor) 5.5.dp else 3.dp).toPx()
                                        drawLine(
                                            color = Color.White.copy(alpha = if (isMajor) 0.24f else 0.10f),
                                            start = Offset(x, size.height - h),
                                            end = Offset(x, size.height),
                                            strokeWidth = 1.1.dp.toPx()
                                        )
                                        x += step
                                        idx += 1
                                    }
                                }

                                Row(
                                    modifier = Modifier
                                        .fillMaxSize()
                                        .horizontalScroll(rememberScrollState())
                                        .padding(horizontal = 8.dp, vertical = 5.dp),
                                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    AppLanguage.entries.forEach { lang ->
                                        val isSel = (appLanguage == lang)
                                        val displayText = if (lang.code.equals("auto", ignoreCase = true) || lang.code.equals("system", ignoreCase = true)) "AUTO" else lang.nativeLabel
                                        Row(
                                            modifier = Modifier
                                                .height(30.dp)
                                                .then(
                                                    if (isSel) Modifier.sculptedKeyBackground(cornerRadius = 6.5.dp, isCrimsonAccented = true)
                                                    else Modifier
                                                        .clip(RoundedCornerShape(6.5.dp))
                                                        .background(Color.White.copy(alpha = 0.04f))
                                                        .border(0.6.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(6.5.dp))
                                                )
                                                .clip(RoundedCornerShape(6.5.dp))
                                                .clickable {
                                                    if (appLanguage != lang) {
                                                        audio.playDetentTick()
                                                        if (onSelectAppLanguage != null) {
                                                            onSelectAppLanguage(lang)
                                                        } else {
                                                            onCycleAppLanguage()
                                                        }
                                                    }
                                                }
                                                .padding(horizontal = 10.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                            horizontalArrangement = Arrangement.spacedBy(4.dp)
                                        ) {
                                            if (isSel) {
                                                Box(
                                                    modifier = Modifier
                                                        .size(4.5.dp)
                                                        .clip(CircleShape)
                                                        .background(PlataColors.MechanicalRed)
                                                )
                                            }
                                            Text(
                                                text = displayText,
                                                color = if (isSel) Color.White else PlataColors.TextSecondary,
                                                fontSize = 11.5.sp,
                                                fontWeight = if (isSel) FontWeight.Bold else FontWeight.Medium,
                                                maxLines = 1
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 2.5 Play Store Review (play flavor only) & Neutral Feedback/Support Entry (all flavors)
                if (com.plata.darkroom.BuildConfig.ENABLE_PLAY_IN_APP_REVIEW) {
                    item {
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(11.dp))
                                .background(
                                    Brush.verticalGradient(listOf(Color(0xFF23252B), Color(0xFF17181C)))
                                )
                                .border(0.7.dp, Color.White.copy(alpha = 0.11f), RoundedCornerShape(11.dp))
                                .clickable {
                                    audio.playFilterClick()
                                    com.plata.darkroom.review.AppReviewPrompter.openPlayStoreReview(appContext)
                                }
                                .padding(horizontal = 14.dp, vertical = 12.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Column(
                                modifier = Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(2.dp)
                            ) {
                                Text(
                                    text = tr("去 Google Play 评个分"),
                                    color = PlataColors.BrushedSilver,
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                                Text(
                                    text = "Google Play · Ag47",
                                    color = PlataColors.TextMuted,
                                    fontSize = 10.5.sp,
                                    fontFamily = FontFamily.Monospace,
                                    maxLines = 1
                                )
                            }
                            Spacer(modifier = Modifier.width(8.dp))
                            Text(
                                text = "↗",
                                color = PlataColors.TextMuted,
                                fontSize = 14.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                    }
                }

                items(2) { index ->
                    val directFeedback = index == 0
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(11.dp))
                            .background(
                                Brush.verticalGradient(listOf(Color(0xFF23252B), Color(0xFF17181C)))
                            )
                            .border(0.7.dp, Color.White.copy(alpha = 0.11f), RoundedCornerShape(11.dp))
                            .clickable {
                                audio.playFilterClick()
                                if (directFeedback) feedback.open(FeedbackOrigin.SETTINGS)
                                else com.plata.darkroom.review.AppReviewPrompter.openSupportPage(appContext)
                            }
                            .padding(horizontal = 14.dp, vertical = 12.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(
                            modifier = Modifier.weight(1f),
                            verticalArrangement = Arrangement.spacedBy(2.dp)
                        ) {
                            Text(
                                text = tr(if (directFeedback) "反馈给开发者" else "问题反馈 / 技术支持"),
                                color = PlataColors.BrushedSilver,
                                fontSize = 13.5.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                            Text(
                                text = if (directFeedback) com.plata.darkroom.feedback.FeedbackDraft.ADDRESS else "ag47.foxlaoy.com/support",
                                color = PlataColors.TextSecondary,
                                fontSize = 10.5.sp,
                                fontFamily = FontFamily.Monospace,
                                maxLines = 1
                            )
                        }
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(
                            text = if (directFeedback) "›" else "↗",
                            color = PlataColors.TextSecondary,
                            fontSize = 14.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                }

                // 3. Subtle Single-Line Entry to Secondary Diagnostics & Logs Sub-Page
                item {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(11.dp))
                            .background(Color.White.copy(alpha = 0.03f))
                            .border(0.7.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(11.dp))
                            .clickable {
                                audio.playFilterClick()
                                showDiagnosticsLogsSubpage = true
                            }
                            .padding(horizontal = 14.dp, vertical = 12.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Column(
                            modifier = Modifier.weight(1f),
                            verticalArrangement = Arrangement.spacedBy(2.dp)
                        ) {
                            Text(
                                text = tr("诊断与日志"),
                                color = PlataColors.BrushedSilver,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Medium
                            )
                            Text(
                                text = tr("异常自动上报、启动记录与问题上报"),
                                color = PlataColors.TextMuted,
                                fontSize = 10.5.sp,
                                maxLines = 1
                            )
                        }
                        Spacer(modifier = Modifier.width(8.dp))
                        Text(
                            text = "›",
                            color = PlataColors.TextMuted,
                            fontSize = 18.sp,
                            fontWeight = FontWeight.Normal
                        )
                    }
                }

                item { Spacer(modifier = Modifier.height(16.dp)) }
            }
        }

        // Dedicated Secondary Sub-Page: Diagnostics, Error Auto-Upload Toggle & Recent 10 Launch Sessions
        if (showDiagnosticsLogsSubpage) {
            Column(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color(0xFF101114))
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(
                            Brush.verticalGradient(
                                listOf(Color(0xFFDFDFE3), Color(0xFFC5C7CC), Color(0xFFA9ACB3))
                            )
                        )
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(54.dp)
                            .padding(horizontal = 10.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .align(Alignment.CenterStart)
                                .size(36.dp)
                                .clip(CircleShape)
                                .clickable {
                                    audio.playFilterClick()
                                    showDiagnosticsLogsSubpage = false
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = "‹",
                                color = Color(0xFF141518),
                                fontSize = 24.sp,
                                fontWeight = FontWeight.SemiBold
                            )
                        }
                        Text(
                            text = tr("诊断与日志"),
                            color = Color(0xFF141518),
                            fontSize = 15.5.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier.align(Alignment.Center)
                        )
                        Box(
                            modifier = Modifier
                                .align(Alignment.CenterEnd)
                                .size(28.dp)
                                .clip(CircleShape)
                                .background(
                                    Brush.verticalGradient(listOf(Color(0xFFE0E0E3), Color(0xFFAEAEB2)))
                                )
                                .border(0.85.dp, Color.Black.copy(alpha = 0.45f), CircleShape)
                                .clickable {
                                    audio.playFilterClick()
                                    showDiagnosticsLogsSubpage = false
                                    onDismiss()
                                },
                            contentAlignment = Alignment.Center
                        ) {
                            Text("✕", color = Color(0xFF141518), fontSize = 11.sp, fontWeight = FontWeight.Bold)
                        }
                    }
                    Box(modifier = Modifier.fillMaxWidth().height(1.5.dp).background(Color.Black.copy(alpha = 0.92f)))
                }

                LazyColumn(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(horizontal = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    item { Spacer(modifier = Modifier.height(6.dp)) }
                    item {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(12.dp))
                                .background(
                                    Brush.verticalGradient(listOf(Color(0xFF1E2025), Color(0xFF141519)))
                                )
                                .border(0.9.dp, Color.White.copy(alpha = 0.13f), RoundedCornerShape(12.dp))
                                .padding(14.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp)
                        ) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Text(
                                    text = tr("启动诊断记录"),
                                    color = Color.White,
                                    fontSize = 13.5.sp,
                                    fontWeight = FontWeight.Bold
                                )
                                Text(
                                    text = trf("近 %@ 次", sessions.size),
                                    color = PlataColors.BrushedSilver,
                                    fontSize = 10.5.sp,
                                    fontFamily = FontFamily.Monospace
                                )
                            }

                            SkeuomorphicToggleRow(
                                title = tr("异常自动上报"),
                                subtitle = tr("可选：仅上传结构化版本、机型、系统大版本、GPU 与报错分类计数（零照片/零定位/零自由日志）"),
                                checked = autoUploadDiagnosticsEnabled,
                                onCheckedChange = onToggleAutoUploadDiagnostics,
                                compactVertical = true
                            )

                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .cncRecessedWell(cornerRadius = 9.dp)
                                    .padding(8.dp),
                                verticalArrangement = Arrangement.spacedBy(6.dp)
                            ) {
                                sessions.take(10).forEach { session ->
                                    val expanded = expandedSessionId == session.sessionId
                                    Column(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clip(RoundedCornerShape(6.dp))
                                            .background(if (expanded) Color(0xFF1C1E23) else Color(0xFF121317))
                                            .border(0.6.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(6.dp))
                                            .clickable {
                                                audio.playDetentTick()
                                                expandedSessionId = if (expanded) null else session.sessionId
                                            }
                                            .padding(horizontal = 10.dp, vertical = 8.dp),
                                        verticalArrangement = Arrangement.spacedBy(4.dp)
                                    ) {
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            horizontalArrangement = Arrangement.SpaceBetween,
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            Text(
                                                text = session.startedAtIso.take(19).replace("T", " "),
                                                color = Color.White,
                                                fontSize = 11.sp,
                                                fontWeight = FontWeight.SemiBold,
                                                fontFamily = FontFamily.Monospace
                                            )
                                            Text(
                                                text = "v${session.appVersion} · E:${session.errorCount} W:${session.warningCount}",
                                                color = if (session.errorCount > 0) PlataColors.MechanicalRedGlow else PlataColors.TextSecondary,
                                                fontSize = 10.sp,
                                                fontFamily = FontFamily.Monospace
                                            )
                                        }
                                        if (expanded) {
                                            Spacer(modifier = Modifier.height(2.dp))
                                            session.events.takeLast(14).forEach { ev ->
                                                Text(
                                                    text = "[${ev.level}] [${ev.category}] ${ev.message}",
                                                    color = when (ev.level) {
                                                        "FATAL", "ERROR" -> PlataColors.MechanicalRedGlow
                                                        "WARN" -> PlataColors.AmberWarn
                                                        else -> PlataColors.TextSecondary
                                                    },
                                                    fontSize = 9.5.sp,
                                                    fontFamily = FontFamily.Monospace,
                                                    lineHeight = 13.5.sp
                                                )
                                            }
                                        }
                                    }
                                }
                            }

                            if (diagnosticsUploadReportId != null) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .cncRecessedWell(cornerRadius = 7.dp)
                                        .padding(horizontal = 10.dp, vertical = 6.dp),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = "✓ " + trf("已匿名上报 · 编号 #%@", diagnosticsUploadReportId),
                                        color = PlataColors.WarmGoldHighlight,
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                            } else if (diagnosticsUploadError != null) {
                                Text(
                                    text = diagnosticsUploadError,
                                    color = PlataColors.MechanicalRedGlow,
                                    fontSize = 11.sp,
                                    textAlign = TextAlign.Center,
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }

                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(9.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .height(44.dp)
                                        .sculptedKeyBackground(cornerRadius = 9.dp)
                                        .clip(RoundedCornerShape(9.dp))
                                        .clickable {
                                            audio.playFilterClick()
                                            onExportFullReport()
                                        },
                                    contentAlignment = Alignment.Center
                                ) {
                                    Text(
                                        text = tr("导出近 10 次记录"),
                                        color = PlataColors.BrushedSilver,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        maxLines = 1
                                    )
                                }

                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .height(44.dp)
                                        .clip(RoundedCornerShape(9.dp))
                                        .background(
                                            Brush.verticalGradient(listOf(Color(0xFFC8232C), Color(0xFF9F1820)))
                                        )
                                        .border(0.9.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(9.dp))
                                        .clickable(enabled = !isUploadingDiagnostics) {
                                            audio.playFilmLoad()
                                            onUploadDiagnostics()
                                        },
                                    contentAlignment = Alignment.Center
                                ) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                                    ) {
                                        if (isUploadingDiagnostics) {
                                            CircularProgressIndicator(
                                                modifier = Modifier.size(13.dp),
                                                color = Color.White,
                                                strokeWidth = 1.7.dp
                                            )
                                        }
                                        Text(
                                            text = if (isUploadingDiagnostics) tr("上报中...") else tr("一键云端上报"),
                                            color = Color.White,
                                            fontSize = 12.sp,
                                            fontWeight = FontWeight.Bold,
                                            maxLines = 1
                                        )
                                    }
                                }
                            }
                        }
                    }
                    item { Spacer(modifier = Modifier.height(16.dp)) }
                }
            }
        }
    }
}

@Composable
private fun PanelHairline() {
    Box(
        modifier = Modifier
            .fillMaxWidth()
            .height(0.7.dp)
            .background(Color.White.copy(alpha = 0.08f))
    )
}

@Composable
private fun SkeuomorphicToggleRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    compactVertical: Boolean = false
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = if (compactVertical) 4.dp else 10.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(
            modifier = Modifier
                .weight(1f)
                .padding(end = 12.dp),
            verticalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            Text(
                text = title,
                color = Color.White,
                fontSize = 13.5.sp,
                fontWeight = FontWeight.SemiBold
            )
            Text(
                text = subtitle,
                color = PlataColors.TextSecondary,
                fontSize = 10.5.sp,
                lineHeight = 14.sp
            )
        }
        MachinedKnurledToggleSwitch(
            isOn = checked,
            onToggle = onCheckedChange
        )
    }
}
