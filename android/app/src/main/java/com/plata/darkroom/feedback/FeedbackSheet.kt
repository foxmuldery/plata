package com.plata.darkroom.feedback

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.OpenInNew
import androidx.compose.material.icons.filled.MonitorHeart
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.plata.darkroom.BuildConfig
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.model.LocalAppLanguage
import com.plata.darkroom.model.tr
import com.plata.darkroom.ui.components.MachinedKnurledToggleSwitch
import com.plata.darkroom.ui.components.cncRecessedWell
import com.plata.darkroom.ui.components.sculptedKeyBackground
import com.plata.darkroom.ui.theme.PlataColors
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal class FeedbackHost {
    var origin by mutableStateOf<FeedbackOrigin?>(null)
    var error by mutableStateOf<String?>(null)
    var showingDiagnostics by mutableStateOf(false)
        private set
    var reportFailure by mutableStateOf<String?>(null)
        private set

    fun showDiagnostics() {
        if (origin == FeedbackOrigin.SETTINGS && error == null) showingDiagnostics = true
    }

    fun returnToDraft() {
        reportFailure = null
        showingDiagnostics = false
    }

    fun open(source: FeedbackOrigin, reason: String? = null) {
        if (showingDiagnostics && source == FeedbackOrigin.EXPORT) {
            reportFailure = reason
            return
        }
        if (origin != null) return
        error = reason
        origin = source
    }
    fun close() {
        returnToDraft()
        origin = null
        error = null
    }
}

internal val LocalFeedback = staticCompositionLocalOf { FeedbackHost() }

@Composable
internal fun FeedbackDialog(host: FeedbackHost, audio: PlataAudioHaptics) {
    val source = host.origin ?: return
    val reason = host.error
    if (reason != null) {
        AlertDialog(
            onDismissRequest = host::close,
            containerColor = PlataColors.ChassisPanel,
            text = { Text(reason, color = PlataColors.TextPrimary) },
            confirmButton = { TextButton(onClick = { audio.playFilterClick(); host.error = null }) {
                Text(tr("发给开发者"), color = PlataColors.BrushedSilver)
            } },
            dismissButton = { TextButton(onClick = host::close) { Text(tr("关闭"), color = PlataColors.TextSecondary) } }
        )
        return
    }

    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val language = LocalAppLanguage.current.resolvedConcrete().code
    var category by remember { mutableStateOf(if (source == FeedbackOrigin.LICENSE) Category.BILLING else Category.BUG) }
    var message by remember { mutableStateOf("") }
    var email by remember { mutableStateOf("") }
    var include by remember { mutableStateOf(true) }
    var details by remember { mutableStateOf(false) }
    var sending by remember { mutableStateOf(false) }
    var sent by remember { mutableStateOf(false) }
    var fallback by remember { mutableStateOf(false) }
    var copied by remember { mutableStateOf(false) }
    var noMail by remember { mutableStateOf(false) }
    val diagnostics = if (include) linkedMapOf(
        "platform" to "Android", "app_version" to BuildConfig.VERSION_NAME,
        "os_version" to Build.VERSION.RELEASE, "device_model" to Build.MODEL,
        "locale" to language, "context" to source.tag
    ) else null
    val draft = FeedbackDraft(category, message, email, diagnostics)
    val scroll = rememberScrollState()
    // Keep the draft and its scroll position composed while the settings layer shows logs.
    if (host.showingDiagnostics) return
    Dialog(onDismissRequest = { if (!sending) host.close() }, properties = DialogProperties(
        dismissOnClickOutside = false, dismissOnBackPress = !sending, usePlatformDefaultWidth = false
    )) {
        val focus = LocalFocusManager.current
        LaunchedEffect(fallback) {
            if (fallback) {
                withFrameNanos { }
                scroll.animateScrollTo(scroll.maxValue)
            }
        }
        Column(
            Modifier.imePadding().padding(12.dp).widthIn(max = 520.dp).fillMaxWidth()
                .clip(RoundedCornerShape(18.dp)).background(PlataColors.ChassisBlack)
                .border(1.dp, PlataColors.EtchedLine, RoundedCornerShape(18.dp))
        ) {
            Row(Modifier.fillMaxWidth().background(PlataColors.ChassisElevated).padding(horizontal = 16.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(8.dp).background(PlataColors.MechanicalRedGlow, RoundedCornerShape(4.dp)))
                Text(tr("反馈给开发者"), Modifier.weight(1f).padding(10.dp), fontSize = 17.sp,
                    color = PlataColors.TextPrimary, fontWeight = FontWeight.SemiBold)
                TextButton(enabled = !sending, onClick = host::close) {
                    Text(tr(if (sent) "完成" else "关闭"), color = PlataColors.BrushedSilver)
                }
            }
            Column(Modifier.verticalScroll(scroll).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) body@{
                if (sent) {
                    Text(tr("反馈已发送"), color = PlataColors.TextPrimary, fontSize = 18.sp)
                    Text(FeedbackDraft.ADDRESS, color = PlataColors.BrushedSilver, fontFamily = FontFamily.Monospace)
                    return@body
                }
                Category.entries.chunked(2).forEach { options ->
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        options.forEach { item ->
                            val chosen = item == category
                            Box(Modifier.weight(1f).heightIn(min = 48.dp)
                                .sculptedKeyBackground(isDepressed = chosen)
                                .semantics { selected = chosen }
                                .clickable(enabled = !sending) { audio.playFilterClick(); category = item }
                                .padding(7.dp), contentAlignment = Alignment.Center) {
                                Text((if (chosen) "✓  " else "") + tr(item.label),
                                    color = PlataColors.TextPrimary, fontWeight = FontWeight.Medium, fontSize = 14.sp)
                            }
                        }
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(tr("反馈内容"), Modifier.weight(1f), color = PlataColors.BrushedSilver)
                    Text("${draft.message.length} / 4–2000", fontFamily = FontFamily.Monospace, fontSize = 12.sp,
                        color = if (draft.message.length > 2000) PlataColors.AmberWarn else PlataColors.TextSecondary)
                }
                val fieldColors = TextFieldDefaults.colors(
                    focusedContainerColor = Color.Transparent, unfocusedContainerColor = Color.Transparent,
                    focusedTextColor = PlataColors.TextPrimary, unfocusedTextColor = PlataColors.TextPrimary,
                    unfocusedIndicatorColor = Color.Transparent, focusedIndicatorColor = PlataColors.MechanicalRedGlow,
                    cursorColor = PlataColors.BrushedSilver
                )
                val messageLabel = tr("反馈内容")
                TextField(message, { message = it }, Modifier.fillMaxWidth().cncRecessedWell()
                    .semantics { contentDescription = messageLabel }, enabled = !sending,
                    minLines = 4, maxLines = 6, colors = fieldColors)
                TextField(email, { email = it }, Modifier.fillMaxWidth().cncRecessedWell(), enabled = !sending,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email), singleLine = true,
                    placeholder = { Text(tr("回复邮箱（选填）"), color = PlataColors.TextSecondary) }, colors = fieldColors)
                if (!draft.validEmail) Text(tr("请检查邮箱地址"), color = PlataColors.AmberWarn)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    val label = tr("附带诊断信息")
                    Column(Modifier.weight(1f).padding(end = 8.dp)) {
                        Row(Modifier.heightIn(min = 48.dp)
                            .clickable(enabled = include && !sending, role = Role.Button) {
                                audio.playFilterClick()
                                details = !details
                            }, verticalAlignment = Alignment.CenterVertically) {
                            Text(label, color = PlataColors.TextPrimary, modifier = Modifier.weight(1f, fill = false))
                            if (include) Icon(
                                if (details) Icons.Default.ExpandLess else Icons.Default.ExpandMore,
                                tr(if (details) "收起" else "展开"), tint = PlataColors.BrushedSilver
                            )
                        }
                        if (details && diagnostics != null) Text(diagnostics.values.joinToString(" · "),
                            color = PlataColors.TextSecondary, fontFamily = FontFamily.Monospace, fontSize = 12.sp)
                    }
                    MachinedKnurledToggleSwitch(include, { enabled ->
                        if (!sending) {
                            audio.playSwitchSnap()
                            include = enabled
                            if (!enabled) details = false
                        }
                    },
                        Modifier.semantics { contentDescription = label; role = Role.Switch })
                }
                Text(tr("仅用于排查和回复") + " · " + FeedbackDraft.ADDRESS, color = PlataColors.TextSecondary, fontSize = 13.sp)
                if (fallback) {
                    Column(Modifier.fillMaxWidth().cncRecessedWell().padding(12.dp)) {
                        Text(tr("未能确认发送，内容已保留"), color = PlataColors.AmberWarn)
                        TextButton(enabled = !sending, onClick = {
                            val intent = Intent(Intent.ACTION_SENDTO, Uri.parse(draft.mailto()))
                            noMail = runCatching { context.startActivity(intent) }.isFailure
                        }) { Text(tr("改用本机邮箱发送"), color = PlataColors.TextPrimary) }
                        if (noMail) Text(FeedbackDraft.ADDRESS, color = PlataColors.BrushedSilver)
                        TextButton(onClick = {
                            context.getSystemService(ClipboardManager::class.java)
                                .setPrimaryClip(ClipData.newPlainText("Ag47", FeedbackDraft.ADDRESS))
                            audio.playFilterClick()
                            copied = true
                        }) { Text(tr(if (copied) "已复制" else "复制邮箱"), color = PlataColors.TextPrimary) }
                    }
                }
                Box(Modifier.fillMaxWidth().heightIn(min = 52.dp)
                    .sculptedKeyBackground(cornerRadius = 12.dp, isCrimsonAccented = draft.valid)
                    .clickable(enabled = draft.valid && !sending, role = Role.Button) {
                        if (!sending) {
                            focus.clearFocus()
                            audio.playFilterClick()
                            sending = true
                            scope.launch {
                                sent = withContext(Dispatchers.IO) { draft.submit() }
                                sending = false
                                fallback = !sent
                                if (sent) audio.playFilterClick()
                            }
                        }
                    }.padding(10.dp), contentAlignment = Alignment.Center) {
                    if (sending) CircularProgressIndicator(Modifier.size(22.dp), color = PlataColors.TextPrimary)
                    else Text(tr("发送反馈"), color = if (draft.valid) PlataColors.TextPrimary else PlataColors.TextSecondary,
                        fontWeight = FontWeight.SemiBold)
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    TextButton(enabled = !sending, modifier = Modifier.weight(1f), onClick = {
                        focus.clearFocus()
                        audio.playFilterClick()
                        com.plata.darkroom.review.AppReviewPrompter.openSupportPage(context)
                    }) {
                        Icon(Icons.Default.OpenInNew, null, Modifier.size(16.dp), tint = PlataColors.BrushedSilver)
                        Spacer(Modifier.width(6.dp))
                        Text(tr("技术支持"), color = PlataColors.BrushedSilver, fontSize = 13.sp)
                    }
                    if (source == FeedbackOrigin.SETTINGS) {
                        TextButton(enabled = !sending, modifier = Modifier.weight(1f), onClick = {
                            focus.clearFocus()
                            audio.playFilterClick()
                            host.showDiagnostics()
                        }) {
                            Icon(Icons.Default.MonitorHeart, null, Modifier.size(16.dp), tint = PlataColors.BrushedSilver)
                            Spacer(Modifier.width(6.dp))
                            Text(tr("高级诊断"), color = PlataColors.BrushedSilver, fontSize = 13.sp)
                        }
                    }
                }
            }
        }
    }
}
