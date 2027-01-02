package com.plata.darkroom.ui.components

import com.plata.darkroom.feedback.FeedbackOrigin
import com.plata.darkroom.feedback.LocalFeedback
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.plata.darkroom.BuildConfig
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.license.ActivateResult
import com.plata.darkroom.license.Ag47AndroidLicenseManager
import com.plata.darkroom.license.Ag47LicenseCore
import com.plata.darkroom.license.BoundDeviceInfo
import com.plata.darkroom.license.CodeParseResult
import com.plata.darkroom.license.OfflineLicenseSnapshot
import com.plata.darkroom.license.OfflineRescueParseResult
import com.plata.darkroom.model.LocalAppLanguage
import com.plata.darkroom.model.PlataL10n
import com.plata.darkroom.model.tr
import com.plata.darkroom.ui.theme.PlataColors
import kotlinx.coroutines.launch

private val LicenseGold = Color(0xFFE2C894)
private val LicenseGreen = Color(0xFF5CC48B)
private val LicenseAmber = Color(0xFFE5A44D)
private const val SUPPORT_EMAIL = "ag47@foxlaoy.com"

/**
 * German-industrial Ag47+ Commercial License Activation & 409 Self-Service Unbind Sheet.
 *
 * - Local Crockford Base32 + CRC-10 pre-validation with full WeChat/Taobao/Xiaohongshu paste extraction
 * - Online activation (`POST /api/v1/activate`) + strict offline Ed25519 verification via pinned public key
 * - HTTP 409 bound-device list with one-tap self-service unbind (`POST /api/v1/unbind`) + auto-reactivate
 * - Explicit HTTP 403 (risk lock / revoke) and HTTP 429 (30-day 4x unbind limit) server feedback
 */
@Composable
fun Ag47LicenseActivationSheet(
    licenseManager: Ag47AndroidLicenseManager,
    initialSnapshot: OfflineLicenseSnapshot,
    audio: PlataAudioHaptics,
    onLicenseChanged: (OfflineLicenseSnapshot, String?, Boolean) -> Unit,
    onDismiss: () -> Unit
) {
    BackHandler { onDismiss() }

    val scope = rememberCoroutineScope()
    val clipboard = LocalClipboardManager.current
    val androidContext = LocalContext.current
    val appLanguage = LocalAppLanguage.current
    val fp = remember(licenseManager) { licenseManager.fingerprint() }
    fun t(key: String): String = PlataL10n.tr(key, appLanguage)

    var snapshot by remember(initialSnapshot) { mutableStateOf(initialSnapshot) }
    var rawInput by remember { mutableStateOf("") }
    var isBusy by remember { mutableStateOf(false) }
    var statusMessage by remember { mutableStateOf<String?>(null) }
    val feedback = LocalFeedback.current
    var errorMessage by remember { mutableStateOf<String?>(null) }
    var showContactSupportHint by remember { mutableStateOf(false) }
    var deviceFullState by remember { mutableStateOf<ActivateResult.DeviceFull?>(null) }
    var unbindingFpHash by remember { mutableStateOf<String?>(null) }
    var showRedeemPanelsWhenLicensed by remember { mutableStateOf(false) }

    val offlineParse: OfflineRescueParseResult = remember(rawInput) {
        if (rawInput.isBlank()) OfflineRescueParseResult.NotOfflineToken
        else Ag47LicenseCore.parseOfflineRescueToken(rawInput)
    }
    val localParse: CodeParseResult? = remember(rawInput, offlineParse) {
        if (rawInput.isBlank() || offlineParse !is OfflineRescueParseResult.NotOfflineToken) null
        else Ag47LicenseCore.extractAndValidateCode(rawInput)
    }
    val deviceCode8 = remember(fp) { fp.fpHash.take(8).uppercase() }

    fun handleActivateResult(result: ActivateResult) {
        when (result) {
            is ActivateResult.Success -> {
                val updated = licenseManager.evaluateOffline()
                snapshot = updated
                deviceFullState = null
                showRedeemPanelsWhenLicensed = false
                errorMessage = null
                showContactSupportHint = false
                statusMessage = t("Ag47+ 激活成功")
                onLicenseChanged(updated, t("Ag47+ 激活成功"), true)
            }
            is ActivateResult.DeviceFull -> {
                deviceFullState = result
                statusMessage = null
                errorMessage = result.error
                showContactSupportHint = false
                audio.playSwitchSnap()
            }
            is ActivateResult.Forbidden -> {
                deviceFullState = null
                statusMessage = null
                errorMessage = result.error
                showContactSupportHint = true
                audio.playSwitchSnap()
            }
            is ActivateResult.RateLimited -> {
                statusMessage = null
                errorMessage = result.error
                showContactSupportHint = true
                audio.playSwitchSnap()
            }
            is ActivateResult.Error -> {
                statusMessage = null
                errorMessage = result.error
                showContactSupportHint = false
                audio.playSwitchSnap()
            }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF141518))
    ) {
        // Top header bar matching Ag47 hardware deck
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 18.dp, vertical = 14.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(7.dp)
            ) {
                CrimsonPilotDot(size = 6.5.dp, glow = snapshot.isLicensed)
                Text(
                    text = tr("Ag47+ 激活码授权"),
                    color = Color.White,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold,
                    fontFamily = FontFamily.Monospace
                )
            }
            Box(
                modifier = Modifier
                    .size(32.dp)
                    .sculptedKeyBackground(cornerRadius = 8.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(enabled = !isBusy) {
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
                .padding(horizontal = 18.dp, vertical = 14.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            // 1. Active Offline License Plaque (if already verified)
            val activePayload = snapshot.payload
            val showSecondaryPanels = !snapshot.isLicensed || activePayload == null || showRedeemPanelsWhenLicensed || deviceFullState != null
            if (snapshot.isLicensed && activePayload != null) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(Color(0xFF0E1310))
                        .border(0.9.dp, LicenseGreen.copy(alpha = 0.48f), RoundedCornerShape(12.dp))
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(7.dp)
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
                            Box(modifier = Modifier.size(7.dp).clip(CircleShape).background(LicenseGreen))
                            Text(
                                text = tr("Ag47+ 正版已激活"),
                                color = LicenseGreen,
                                fontSize = 13.sp,
                                fontWeight = FontWeight.Bold
                            )
                        }
                        Text(
                            text = planDisplayName(activePayload.plan),
                            color = LicenseGold,
                            fontSize = 10.5.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                    Text(
                        text = "ID: ${activePayload.licId} · " +
                            (activePayload.expiresAt?.let {
                                tr("有效期至") + " ${Ag47LicenseCore.formatBeijingDate(it)}"
                            } ?: tr("永久有效")),
                        color = PlataColors.BrushedSilver,
                        fontSize = 10.5.sp,
                        fontFamily = FontFamily.Monospace
                    )
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            text = "${tr("本机指纹")}: ${fp.fpHash.take(8).uppercase()} · ${fp.deviceName}",
                            color = PlataColors.TextMuted,
                            fontSize = 10.sp,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f)
                        )
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                            Spacer(modifier = Modifier.width(2.dp))
                            Box(
                                modifier = Modifier
                                    .clip(RoundedCornerShape(6.dp))
                                    .background(Color.White.copy(alpha = 0.08f))
                                    .border(0.6.dp, LicenseGold.copy(alpha = 0.35f), RoundedCornerShape(6.dp))
                                    .clickable {
                                        audio.playFilterClick()
                                        clipboard.setText(AnnotatedString(deviceCode8))
                                        statusMessage = t("已复制本机 8 位设备码：$deviceCode8")
                                    }
                                    .padding(horizontal = 9.dp, vertical = 4.dp)
                            ) {
                                Text(
                                    text = tr("复制设备码"),
                                    color = LicenseGold,
                                    fontSize = 10.5.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                            }
                            if (!snapshot.canonicalCode.isNullOrBlank()) {
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(Color.White.copy(alpha = 0.08f))
                                        .border(0.6.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(6.dp))
                                        .clickable(enabled = !isBusy) {
                                            audio.playFilterClick()
                                            isBusy = true
                                            errorMessage = null
                                            statusMessage = t("正在刷新授权状态…")
                                            scope.launch {
                                                val ok = licenseManager.silentRenewIfNeeded(force = true)
                                                val updated = licenseManager.evaluateOffline()
                                                snapshot = updated
                                                isBusy = false
                                                if (ok && updated.isLicensed) {
                                                    statusMessage = t("授权状态已刷新")
                                                    onLicenseChanged(updated, t("授权已刷新"), false)
                                                } else if (!updated.isLicensed) {
                                                    statusMessage = null
                                                    errorMessage = updated.errorReason ?: t("授权已失效或被封禁，请重新激活")
                                                    onLicenseChanged(updated, null, false)
                                                } else {
                                                    statusMessage = null
                                                    errorMessage = t("当前网络不可用，现有授权仍可正常使用")
                                                }
                                            }
                                        }
                                        .padding(horizontal = 9.dp, vertical = 4.dp)
                                ) {
                                    Text(
                                        text = tr("刷新状态"),
                                        color = Color.White,
                                        fontSize = 10.5.sp,
                                        fontWeight = FontWeight.SemiBold
                                    )
                                }
                            }
                        }
                    }
                }
            } else if (!snapshot.errorReason.isNullOrBlank()) {
                // Existing persisted cert is invalid / grace expired / clock rolled back
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(11.dp))
                        .background(Color(0xFF221614))
                        .border(0.8.dp, LicenseAmber.copy(alpha = 0.5f), RoundedCornerShape(11.dp))
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Text(
                        text = tr("授权状态提示"),
                        color = LicenseAmber,
                        fontSize = 11.5.sp,
                        fontWeight = FontWeight.Bold
                    )
                    Text(
                        text = snapshot.errorReason.orEmpty(),
                        color = Color.White.copy(alpha = 0.9f),
                        fontSize = 11.sp,
                        lineHeight = 16.sp
                    )
                }
            }

            // 2. Paste / Input Activation Code Box (hidden by default when already licensed)
            if (showSecondaryPanels) {
            ActivationCodePanel {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = tr("输入或整段粘贴发货激活码"),
                        color = Color.White,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (rawInput.isNotEmpty()) {
                            Text(
                                text = tr("清空"),
                                color = PlataColors.TextMuted,
                                fontSize = 11.sp,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(6.dp))
                                    .clickable(enabled = !isBusy) {
                                        audio.playFilterClick()
                                        rawInput = ""
                                        errorMessage = null
                                        deviceFullState = null
                                    }
                                    .padding(horizontal = 6.dp, vertical = 3.dp)
                            )
                        }
                        Text(
                            text = tr("从剪贴板粘贴"),
                            color = LicenseGold,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier
                                .clip(RoundedCornerShape(6.dp))
                                .background(LicenseGold.copy(alpha = 0.12f))
                                .border(0.6.dp, LicenseGold.copy(alpha = 0.35f), RoundedCornerShape(6.dp))
                                .clickable(enabled = !isBusy) {
                                    audio.playFilterClick()
                                    val pasted = clipboard.getText()?.text.orEmpty()
                                    if (pasted.isNotBlank()) {
                                        rawInput = pasted
                                        errorMessage = null
                                        deviceFullState = null
                                    } else {
                                        errorMessage = t("剪贴板为空，请先复制微信/淘宝发货消息或 18 位激活码")
                                    }
                                }
                                .padding(horizontal = 8.dp, vertical = 3.dp)
                        )
                    }
                }

                Text(
                    text = tr("支持直接整段粘贴邮件/订单发货消息，自动提取 18 位激活码并纠错 O→0、I/L→1。"),
                    color = PlataColors.TextMuted,
                    fontSize = 10.5.sp,
                    lineHeight = 15.sp
                )

                val inputBorderColor = when {
                    offlineParse is OfflineRescueParseResult.Valid || localParse is CodeParseResult.Valid ->
                        LicenseGreen.copy(alpha = 0.55f)
                    offlineParse is OfflineRescueParseResult.Invalid || localParse is CodeParseResult.Invalid ->
                        LicenseAmber.copy(alpha = 0.45f)
                    else -> Color.White.copy(alpha = 0.14f)
                }

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(9.dp))
                        .background(Color(0xFF17191E))
                        .border(0.9.dp, inputBorderColor, RoundedCornerShape(9.dp))
                        .padding(horizontal = 12.dp, vertical = 11.dp)
                ) {
                    if (rawInput.isEmpty()) {
                        Text(
                            text = "XXXX-XXXX-XXXX-XXXX-XX",
                            color = PlataColors.TextMuted.copy(alpha = 0.55f),
                            fontSize = 12.sp,
                            fontFamily = FontFamily.Monospace
                        )
                    }
                    BasicTextField(
                        value = rawInput,
                        onValueChange = {
                            rawInput = it
                            if (deviceFullState != null) deviceFullState = null
                        },
                        enabled = !isBusy,
                        textStyle = TextStyle(
                            color = Color.White,
                            fontSize = 13.sp,
                            fontFamily = FontFamily.Monospace,
                            lineHeight = 19.sp
                        ),
                        cursorBrush = SolidColor(PlataColors.MechanicalRed),
                        maxLines = 5,
                        modifier = Modifier.fillMaxWidth()
                    )
                }

                // Local real-time GR-OFFLINE-V1 OR Crockford + CRC-10 check feedback
                when (offlineParse) {
                    is OfflineRescueParseResult.Valid -> {
                        val p0 = offlineParse.payload.fpParts.firstOrNull().orEmpty()
                        val modeTag = when {
                            p0.startsWith(Ag47LicenseCore.FP_PREFIX_MARKER) -> tr("单机设备码绑定")
                            p0 == Ag47LicenseCore.OFFLINE_ANY_MARKER -> tr("通用应急")
                            else -> tr("离线凭证")
                        }
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(7.dp))
                                .background(LicenseGreen.copy(alpha = 0.10f))
                                .padding(horizontal = 10.dp, vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(6.dp)
                        ) {
                            Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(LicenseGreen))
                            Text(
                                text = "${tr("已识别纯离线应急凭证")}（$modeTag · ${offlineParse.payload.licId} · ${tr("不发起网络请求")}）",
                                color = LicenseGreen,
                                fontSize = 10.8.sp,
                                fontWeight = FontWeight.SemiBold,
                                fontFamily = FontFamily.Monospace
                            )
                        }
                    }
                    is OfflineRescueParseResult.Invalid -> {
                        Text(
                            text = offlineParse.errorMessage,
                            color = LicenseAmber,
                            fontSize = 10.8.sp,
                            lineHeight = 15.sp
                        )
                    }
                    OfflineRescueParseResult.NotOfflineToken -> {
                        when (localParse) {
                            is CodeParseResult.Valid -> {
                                Row(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .clip(RoundedCornerShape(7.dp))
                                        .background(LicenseGreen.copy(alpha = 0.10f))
                                        .padding(horizontal = 10.dp, vertical = 6.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    Box(modifier = Modifier.size(6.dp).clip(CircleShape).background(LicenseGreen))
                                    Text(
                                        text = "${tr("本地校验通过")}：${localParse.canonicalCode}",
                                        color = LicenseGreen,
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                            }
                            is CodeParseResult.Invalid -> {
                                Text(
                                    text = localParse.errorMessage,
                                    color = LicenseAmber,
                                    fontSize = 10.8.sp,
                                    lineHeight = 15.sp
                                )
                            }
                            null -> Unit
                        }
                    }
                }

                // Primary Activate CTA (online code OR zero-network GR-OFFLINE-V1 rescue)
                val isOfflineMode = offlineParse is OfflineRescueParseResult.Valid
                val canSubmit = !isBusy && (isOfflineMode || localParse is CodeParseResult.Valid)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(46.dp)
                        .clip(RoundedCornerShape(10.dp))
                        .background(
                            if (canSubmit) {
                                Brush.verticalGradient(listOf(PlataColors.MechanicalRed, Color(0xFF9E1820)))
                            } else {
                                Brush.verticalGradient(listOf(Color(0xFF2D2E33), Color(0xFF232428)))
                            }
                        )
                        .border(
                            0.7.dp,
                            if (canSubmit) Color.White.copy(alpha = 0.25f) else Color.White.copy(alpha = 0.08f),
                            RoundedCornerShape(10.dp)
                        )
                        .clickable(enabled = canSubmit) {
                            audio.playFilterClick()
                            isBusy = true
                            errorMessage = null
                            statusMessage = if (isOfflineMode) {
                                t("正在验证激活凭证…")
                            } else {
                                t("正在验证并激活…")
                            }
                            deviceFullState = null
                            scope.launch {
                                val res = licenseManager.activate(rawInput)
                                isBusy = false
                                handleActivateResult(res)
                            }
                        },
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    if (isBusy && unbindingFpHash == null) {
                        CircularProgressIndicator(
                            modifier = Modifier.size(16.dp),
                            strokeWidth = 2.dp,
                            color = Color.White
                        )
                        Spacer(modifier = Modifier.width(8.dp))
                    }
                    Text(
                        text = when {
                            isBusy && unbindingFpHash == null -> tr("验证中…")
                            isOfflineMode -> tr("验证并解锁 Ag47+")
                            else -> tr("验证并激活 Ag47+")
                        },
                        color = if (canSubmit) Color.White else PlataColors.TextMuted,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Bold
                    )
                }

                // Direct-distribution only: quick links to official website checkout (#buy) and order recovery (#redeem)
                if (BuildConfig.ENABLE_LICENSE_CODE && !snapshot.isLicensed) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(8.dp))
                                .background(LicenseGold.copy(alpha = 0.12f))
                                .border(0.6.dp, LicenseGold.copy(alpha = 0.36f), RoundedCornerShape(8.dp))
                                .clickable(enabled = !isBusy) {
                                    audio.playFilterClick()
                                    runCatching {
                                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(Ag47LicenseCore.OFFICIAL_BUY_URL)).apply {
                                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                        }
                                        androidContext.startActivity(intent)
                                    }
                                }
                                .padding(horizontal = 10.dp, vertical = 8.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = tr("前往官网购买激活码"),
                                color = LicenseGold,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Bold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        Box(
                            modifier = Modifier
                                .weight(1f)
                                .clip(RoundedCornerShape(8.dp))
                                .background(Color.White.copy(alpha = 0.06f))
                                .border(0.6.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(8.dp))
                                .clickable(enabled = !isBusy) {
                                    audio.playFilterClick()
                                    runCatching {
                                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(Ag47LicenseCore.OFFICIAL_REDEEM_URL)).apply {
                                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                        }
                                        androidContext.startActivity(intent)
                                    }
                                }
                                .padding(horizontal = 10.dp, vertical = 8.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                text = tr("已付款？找回激活码"),
                                color = PlataColors.BrushedSilver,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                }
            }
            } // end if (showSecondaryPanels) for ActivationCodePanel

            // 3. Status / Error / 403 & 429 Support Banner
            if (!statusMessage.isNullOrBlank()) {
                Text(
                    text = statusMessage.orEmpty(),
                    color = LicenseGreen,
                    fontSize = 11.5.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(9.dp))
                        .background(LicenseGreen.copy(alpha = 0.10f))
                        .border(0.6.dp, LicenseGreen.copy(alpha = 0.35f), RoundedCornerShape(9.dp))
                        .padding(horizontal = 12.dp, vertical = 9.dp)
                )
            }

            if (!errorMessage.isNullOrBlank()) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .background(Color(0xFF271316))
                        .border(0.8.dp, PlataColors.MechanicalRed.copy(alpha = 0.55f), RoundedCornerShape(10.dp))
                        .padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        text = errorMessage.orEmpty(),
                        color = Color(0xFFFFB5BA),
                        fontSize = 11.8.sp,
                        lineHeight = 17.sp,
                        fontWeight = FontWeight.Medium
                    )
                    androidx.compose.material3.TextButton(onClick = {
                        audio.playFilterClick()
                        feedback.open(FeedbackOrigin.LICENSE)
                    }) { Text(tr("发给开发者"), color = PlataColors.TextPrimary) }
                    if (showContactSupportHint) {
                        Row(
                            modifier = Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Text(
                                text = "${tr("客服邮箱")}：$SUPPORT_EMAIL · ${tr("指纹")} ${fp.fpHash.take(8).uppercase()}",
                                color = PlataColors.BrushedSilver,
                                fontSize = 10.5.sp,
                                fontFamily = FontFamily.Monospace,
                                modifier = Modifier.weight(1f)
                            )
                            Text(
                                text = tr("复制邮箱"),
                                color = LicenseGold,
                                fontSize = 10.5.sp,
                                fontWeight = FontWeight.Bold,
                                modifier = Modifier
                                    .clip(RoundedCornerShape(6.dp))
                                    .background(Color.White.copy(alpha = 0.08f))
                                    .clickable {
                                        clipboard.setText(AnnotatedString(SUPPORT_EMAIL))
                                        statusMessage = t("已复制客服邮箱：$SUPPORT_EMAIL")
                                    }
                                    .padding(horizontal = 8.dp, vertical = 4.dp)
                            )
                        }
                    }
                }
            }

            // 4. HTTP 409 Bound-Device Self-Service Unbind Panel
            val full = deviceFullState
            if (full != null) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(12.dp))
                        .background(Color(0xFF1A1614))
                        .border(0.9.dp, LicenseGold.copy(alpha = 0.48f), RoundedCornerShape(12.dp))
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        CrimsonPilotDot(size = 6.dp, glow = true)
                        Text(
                            text = tr("已绑设备已满 · 选择闲置设备自助换绑"),
                            color = LicenseGold,
                            fontSize = 12.5.sp,
                            fontWeight = FontWeight.Bold
                        )
                    }
                    Text(
                        text = tr("点击下方任意旧设备右侧「移出并激活」，将释放该名额并自动为当前手机完成激活（30 天内最多自助换绑 4 次）。"),
                        color = PlataColors.TextMuted,
                        fontSize = 10.5.sp,
                        lineHeight = 15.sp
                    )

                    if (full.devices.isEmpty()) {
                        Text(
                            text = tr("服务端未返回设备列表，请联系客服处理。"),
                            color = PlataColors.TextMuted,
                            fontSize = 11.sp
                        )
                    } else {
                        full.devices.forEach { dev: BoundDeviceInfo ->
                            val isRemovingThis = unbindingFpHash == dev.fpHash
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(9.dp))
                                    .background(Color.Black.copy(alpha = 0.45f))
                                    .border(0.6.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(9.dp))
                                    .padding(horizontal = 11.dp, vertical = 9.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.SpaceBetween
                            ) {
                                Column(
                                    modifier = Modifier.weight(1f),
                                    verticalArrangement = Arrangement.spacedBy(2.dp)
                                ) {
                                    Text(
                                        text = dev.deviceName,
                                        color = Color.White,
                                        fontSize = 12.5.sp,
                                        fontWeight = FontWeight.Bold,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                    val boundDate = if (dev.boundAt > 0L) {
                                        Ag47LicenseCore.formatBeijingDate(dev.boundAt)
                                    } else {
                                        "-"
                                    }
                                    Text(
                                        text = "${tr("绑定于")} $boundDate · ${dev.fpHash.take(8).uppercase()}",
                                        color = PlataColors.TextMuted,
                                        fontSize = 10.sp,
                                        fontFamily = FontFamily.Monospace
                                    )
                                }
                                Spacer(modifier = Modifier.width(8.dp))
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(7.dp))
                                        .background(PlataColors.MechanicalRed)
                                        .clickable(enabled = !isBusy) {
                                            audio.playFilterClick()
                                            isBusy = true
                                            unbindingFpHash = dev.fpHash
                                            errorMessage = null
                                            statusMessage = t("正在移出旧设备并重试激活…")
                                            scope.launch {
                                                val res = licenseManager.unbindAndReactivate(
                                                    rawCode = full.canonicalCode,
                                                    targetFpHash = dev.fpHash
                                                )
                                                isBusy = false
                                                unbindingFpHash = null
                                                handleActivateResult(res)
                                            }
                                        }
                                        .padding(horizontal = 10.dp, vertical = 6.dp)
                                ) {
                                    Text(
                                        text = if (isRemovingThis) tr("处理中…") else tr("移出并激活"),
                                        color = Color.White,
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                }
                            }
                        }
                    }
                }
            }

            // 5. Dedicated 8-Char Device Rescue Code Plaque & Offline Verification Footer (hidden by default when already licensed)
            if (showSecondaryPanels) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(10.dp))
                    .background(Color(0xFF0E1014))
                    .border(0.7.dp, Color.White.copy(alpha = 0.10f), RoundedCornerShape(10.dp))
                    .padding(12.dp),
                verticalArrangement = Arrangement.spacedBy(7.dp)
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(modifier = Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(
                            text = tr("本机 8 位设备码（断网售后应急核对）"),
                            color = PlataColors.TextMuted,
                            fontSize = 10.sp
                        )
                        Text(
                            text = "$deviceCode8  ·  ${fp.deviceName}",
                            color = LicenseGold,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold,
                            fontFamily = FontFamily.Monospace,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Spacer(modifier = Modifier.width(8.dp))
                    Text(
                        text = tr("复制设备码"),
                        color = Color.White,
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .background(Color.White.copy(alpha = 0.10f))
                            .border(0.5.dp, LicenseGold.copy(alpha = 0.35f), RoundedCornerShape(6.dp))
                            .clickable {
                                audio.playFilterClick()
                                clipboard.setText(AnnotatedString(deviceCode8))
                                statusMessage = t("已复制本机 8 位设备码：$deviceCode8")
                            }
                            .padding(horizontal = 9.dp, vertical = 5.dp)
                    )
                }
                Box(modifier = Modifier.fillMaxWidth().height(0.6.dp).background(Color.White.copy(alpha = 0.07f)))
                Text(
                    text = tr("• 激活后权益永久保存在本机，日常拍照与暗房精修无需联网。"),
                    color = PlataColors.TextMuted,
                    fontSize = 10.2.sp,
                    lineHeight = 15.sp
                )
                Text(
                    text = tr("• 如遇无法激活或换机问题，可将上方 8 位设备码发给客服协助处理。"),
                    color = PlataColors.TextMuted,
                    fontSize = 10.2.sp,
                    lineHeight = 15.sp
                )
            }
            } else {
                // Subtle on-demand toggle to reveal activation/rescue panels for switching or renewing a license
                val toggleLabel = if (activePayload.expiresAt != null) tr("续费 / 更换激活码") else tr("更换激活码")
                Box(
                    modifier = Modifier.fillMaxWidth().padding(top = 2.dp),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        text = toggleLabel,
                        color = PlataColors.TextMuted.copy(alpha = 0.72f),
                        fontSize = 11.sp,
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .clickable(enabled = !isBusy) {
                                audio.playFilterClick()
                                showRedeemPanelsWhenLicensed = true
                            }
                            .padding(horizontal = 10.dp, vertical = 6.dp)
                    )
                }
            }
        }
    }
}

@Composable
private fun ActivationCodePanel(content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(Color(0xFF0C0D10))
            .border(0.8.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(12.dp))
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
        content = content
    )
}

private fun planDisplayName(plan: String): String = when (plan.lowercase()) {
    "lifetime_v2" -> "LIFETIME"
    "annual" -> "ANNUAL"
    "semester" -> "SEMESTER"
    "team" -> "TEAM"
    "offline_rescue" -> "OFFLINE RESCUE"
    else -> plan.uppercase()
}
