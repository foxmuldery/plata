package com.plata.darkroom.ui.print

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.outlined.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import com.plata.darkroom.model.tr
import kotlinx.coroutines.*
import java.io.File
import java.time.LocalDate

private val gold = Color(0xFFE8C97E)
private val ivory = Color(0xFFEAE4DA)

@Composable
internal fun AlbumSheet(
    files: List<File>, exporter: AlbumExporter, authorize: () -> Boolean,
    didExport: () -> Unit, dismiss: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var draft by remember { mutableStateOf(AlbumDraft(files)) }
    var focus by remember { mutableStateOf(files.firstOrNull()) }
    var page by remember { mutableStateOf(AlbumPage.COVER) }
    val album = tr("影集")
    var bookStyle by remember { mutableStateOf(AlbumStyle.WARM) }
    var printStyle by remember { mutableStateOf(AlbumStyle.DARK_GRID) }
    var naming by remember { mutableStateOf(AlbumNaming.STYLED) }
    val date = remember { LocalDate.now() }
    val style = if (page == AlbumPage.POSTER) printStyle else bookStyle
    val styleName = tr(style.label)
    val snapshot = draft.copy(title = draft.title.trim().ifEmpty { album }, style = style)
    var output by remember { mutableStateOf<File?>(null) }
    var job by remember { mutableStateOf<Job?>(null) }
    var failed by remember { mutableStateOf(false) }
    val poster = page == AlbumPage.POSTER
    val mime = if (poster) "image/jpeg" else "application/pdf"
    // A temporary file is only a proof. Record a print after a completed write or
    // an actual share target selection, never after cancelling either system sheet.
    val onDelivered by rememberUpdatedState(didExport)
    val shareAction = output?.let { "${context.packageName}.ALBUM_SHARED.${it.parentFile?.name}" }
    DisposableEffect(shareAction) {
        if (shareAction == null) return@DisposableEffect onDispose {}
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action != shareAction || output == null) return
                output = null
                onDelivered()
            }
        }
        ContextCompat.registerReceiver(context, receiver, IntentFilter(shareAction), ContextCompat.RECEIVER_NOT_EXPORTED)
        onDispose { context.unregisterReceiver(receiver) }
    }
    val save = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument(mime)) { uri ->
        val file = output
        if (uri != null && file != null) {
            job = scope.launch {
                try {
                    withContext(Dispatchers.IO) {
                        checkNotNull(context.contentResolver.openOutputStream(uri)).use { dest ->
                            file.inputStream().use { it.copyTo(dest) }
                        }
                        file.delete()
                        file.parentFile?.delete()
                    }
                    output = null
                    onDelivered()
                } catch (e: CancellationException) { throw e }
                catch (e: Exception) { failed = true }
                finally { job = null }
            }
        }
    }
    fun generate() {
        if (job != null || !authorize()) return
        job = scope.launch {
            try {
                output = exporter.export(snapshot, naming, styleName, date)
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { failed = true }
            catch (e: OutOfMemoryError) { failed = true }
            finally { job = null }
        }
    }
    Dialog(onDismissRequest = { if (job == null) dismiss() },
        properties = DialogProperties(usePlatformDefaultWidth = false)) {
        MaterialTheme(colorScheme = MaterialTheme.colorScheme.copy(primary = gold, onPrimary = Color.Black)) {
            Column(Modifier.fillMaxSize().background(Color(0xFF171412)).safeDrawingPadding()) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween) {
                    IconButton(onClick = dismiss) { Icon(Icons.Outlined.Close, tr("关闭"), tint = ivory) }
                    Text(album, fontSize = 17.sp, color = ivory)
                    TextButton(onClick = ::generate, enabled = draft.selection.isNotEmpty() && job == null) {
                        Text(tr("导出"))
                    }
                }
                if (files.isEmpty()) {
                    Box(Modifier.fillMaxSize().padding(24.dp), contentAlignment = Alignment.Center) {
                        Text(tr("先在装裱室点亮底片下方的星标。"), color = ivory)
                    }
                } else {
                    BoxWithConstraints(Modifier.fillMaxSize()) {
                        val height = (maxHeight * 0.39f).coerceIn(270.dp, 570.dp)
                        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                listOf("PDF  ·  A4", "JPG  ·  4096 px").forEachIndexed { index, text ->
                                    val active = poster == (index == 1)
                                    val colors = ButtonDefaults.filledTonalButtonColors(
                                        containerColor = if (active) ivory else Color(0xFF312E2A),
                                        contentColor = if (active) Color.Black else ivory)
                                    FilledTonalButton(onClick = { page = if (index == 0) AlbumPage.COVER else AlbumPage.POSTER },
                                        modifier = Modifier.weight(1f), colors = colors, contentPadding = PaddingValues(6.dp)) {
                                        Text(text, fontSize = 13.sp)
                                    }
                                }
                            }
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                                AlbumOption(tr("款式"), style, AlbumStyle.entries.filter { it.poster == poster },
                                    { it.label }, Modifier.weight(1f)) {
                                    if (poster) printStyle = it else bookStyle = it
                                }
                                AlbumOption(tr("文件命名"), naming, AlbumNaming.entries,
                                    { it.label }, Modifier.weight(1f)) { naming = it }
                            }
                            OutlinedTextField(value = draft.title, onValueChange = {
                                if (it.codePointCount(0, it.length) <= 40) draft = draft.copy(title = it)
                            }, modifier = Modifier.fillMaxWidth(), label = { Text(tr("影集标题")) }, singleLine = true)
                            Text(naming.filename(snapshot, styleName, date), color = ivory.copy(alpha = 0.8f),
                                fontSize = 13.sp, fontFamily = androidx.compose.ui.text.font.FontFamily.Monospace)
                            Box(Modifier.fillMaxWidth().height(height), contentAlignment = Alignment.Center) {
                                if (draft.selection.isEmpty()) Text(tr("选入影集"), color = ivory)
                                else key(snapshot, page, focus) {
                                    AlbumImage(tr("预览")) {
                                        delay(150)
                                        exporter.proof(snapshot, page, focus)
                                    }
                                }
                            }
                            if (!poster) Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically) {
                                TextButton(onClick = { page = AlbumPage.COVER }) { Text(tr("封面")) }
                                Text("${draft.selection.size} / ${files.size}", color = ivory)
                                TextButton(onClick = { page = AlbumPage.INDEX }) { Text(tr("联系印样")) }
                            }
                            val strip = rememberLazyListState()
                            LazyRow(state = strip, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                itemsIndexed(draft.files, key = { _, file -> file.name }) { i, file ->
                                    val label = tr("预览") + " " + (i + 1)
                                    Box(Modifier.size(82.dp, 68.dp).clickable {
                                        focus = file
                                        if (!poster && file !in draft.excluded) page = AlbumPage.PRINT
                                    }.semantics { selected = focus == file }.border(1.dp, if (focus == file) gold else Color.Transparent)
                                        .padding(3.dp).background(Color.Black)
                                        .alpha(if (file in draft.excluded) 0.32f else 1f),
                                        contentAlignment = Alignment.Center) {
                                        AlbumImage(label) { exporter.thumbnail(file) }
                                        if (draft.cover == file) Icon(Icons.Outlined.Book, tr("封面"),
                                            Modifier.align(Alignment.TopEnd).background(Color.Black).size(18.dp), tint = gold)
                                    }
                                }
                            }
                            focus?.let { file ->
                                val included = file !in draft.excluded
                                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                                    IconButton(onClick = {
                                        draft = draft.copy(excluded = if (included) draft.excluded + file else draft.excluded - file)
                                        if (!poster) page = if (included) AlbumPage.COVER else AlbumPage.PRINT
                                    }) {
                                        Icon(if (included) Icons.Outlined.CheckCircle else Icons.Outlined.RadioButtonUnchecked,
                                            tr(if (included) "从影集移除" else "选入影集"), tint = gold)
                                    }
                                    TextButton(onClick = {
                                        draft = draft.copy(preferredCover = file)
                                        if (!poster) page = AlbumPage.COVER
                                    }, enabled = included, modifier = Modifier.weight(1f)) {
                                        Text(tr(if (draft.cover == file) "封面" else "设为封面"))
                                    }
                                    listOf(-1, 1).forEach { delta ->
                                        val next = draft.files.indexOf(file) + delta
                                        IconButton(enabled = next in draft.files.indices,
                                            colors = IconButtonDefaults.iconButtonColors(contentColor = ivory, disabledContentColor = ivory.copy(alpha = 0.32f)),
                                            onClick = {
                                            draft = draft.move(file, delta)
                                            scope.launch { strip.scrollToItem(next) }
                                        }) {
                                            Icon(if (delta < 0) Icons.AutoMirrored.Filled.ArrowBack else Icons.AutoMirrored.Filled.ArrowForward,
                                                tr(if (delta < 0) "向前移" else "向后移"))
                                        }
                                    }
                                }
                            }
                            Text(tr("整本使用当前黑白显影设置，保留每张底片的原始构图。"),
                                color = ivory.copy(alpha = 0.78f), fontSize = 13.sp, modifier = Modifier.padding(bottom = 24.dp))
                        }
                    }
                }
            }
            if (job != null) {
                AlertDialog(onDismissRequest = {}, title = { Text(tr("正在导出")) },
                    text = { LinearProgressIndicator() }, confirmButton = {
                        if (output == null) TextButton(onClick = { job?.cancel() }) { Text(tr("取消")) }
                    })
            } else if (failed) {
                AlertDialog(onDismissRequest = { failed = false },
                    text = { Text(tr("影集导出失败，请检查底片和可用空间。")) },
                    confirmButton = { TextButton(onClick = { failed = false }) { Text(tr("关闭")) } })
            } else output?.let { file ->
                AlertDialog(onDismissRequest = {
                    output = null
                    scope.launch(Dispatchers.IO) { file.delete(); file.parentFile?.delete() }
                }, title = { Text(file.name) },
                    confirmButton = {
                        TextButton(onClick = {
                            try { save.launch(file.name) }
                            catch (e: android.content.ActivityNotFoundException) { failed = true }
                        }) {
                            Text(tr("保存"))
                        }
                    }, dismissButton = {
                        TextButton(onClick = {
                            try {
                                val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
                                val send = Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, uri)
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                val chosen = PendingIntent.getBroadcast(
                                    context, 0, Intent(shareAction).setPackage(context.packageName),
                                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT
                                )
                                context.startActivity(Intent.createChooser(send, null, chosen.intentSender))
                            } catch (e: Exception) { failed = true }
                        }) { Text(tr("分享")) }
                    })
            }
        }
    }
}

@Composable
private fun <T> AlbumOption(
    title: String, value: T, choices: List<T>, key: (T) -> String, modifier: Modifier, select: (T) -> Unit
) {
    var expanded by remember { mutableStateOf(false) }
    Box(modifier) {
        Column(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable { expanded = true }) {
            Text(title, color = ivory.copy(alpha = 0.76f), fontSize = 12.sp)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(tr(key(value)), color = gold, fontSize = 15.sp, modifier = Modifier.weight(1f))
                Icon(Icons.Outlined.ExpandMore, null, tint = gold, modifier = Modifier.size(18.dp))
            }
        }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            choices.forEach { choice ->
                DropdownMenuItem(text = { Text(tr(key(choice))) }, onClick = {
                    select(choice)
                    expanded = false
                }, modifier = Modifier.semantics { selected = value == choice },
                    trailingIcon = { if (choice == value) Icon(Icons.Outlined.Check, null, tint = gold) })
            }
        }
    }
}

@Composable
private fun AlbumImage(label: String, load: suspend () -> Bitmap) {
    var image by remember { mutableStateOf<Bitmap?>(null) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        try { image = load() }
        catch (e: CancellationException) { throw e }
        catch (e: Exception) { failed = true }
        catch (e: OutOfMemoryError) { failed = true }
    }
    val bitmap = image
    if (bitmap != null) Image(bitmap.asImageBitmap(), label, Modifier.fillMaxSize())
    else if (failed) Icon(Icons.Outlined.BrokenImage, tr("底片读取失败"), tint = ivory)
    else CircularProgressIndicator(Modifier.size(24.dp))
}
