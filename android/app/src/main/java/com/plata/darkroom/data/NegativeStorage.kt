package com.plata.darkroom.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ColorSpace
import android.graphics.Matrix
import android.net.Uri
import androidx.exifinterface.media.ExifInterface
import java.io.Closeable
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import java.nio.channels.FileLock
import java.nio.channels.OverlappingFileLockException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.sqrt

class NegativeStorage(private val context: Context) {

    companion object {
        const val MAX_IMPORT_BYTES: Long = 50L * 1024L * 1024L
        const val MAX_DECODE_PIXELS: Long = 20_000_000L
        const val PREVIEW_DECODE_MAX_EDGE: Int = 2048
        const val FULL_RES_DECODE_MAX_EDGE: Int = 4624
        internal const val INFLIGHT_MARKER_PREFIX = ".inflight_"
        internal const val STAGING_SESSION_PREFIX = "sess_"
        internal const val SESSION_LOCK_FILE = ".session.lock"

        /** Unique staging session directory owned exclusively by the current live OS process. */
        internal val PROCESS_STAGING_SESSION_ID: String =
            "$STAGING_SESSION_PREFIX${UUID.randomUUID().toString().replace("-", "")}"

        private val processSessionLocks = HashMap<String, SessionStagingHandle>()
        private val processCommitCoordinators = ProcessCommitCoordinatorRegistry()

        internal class SessionStagingHandle(
            val dir: File,
            val sessionId: String,
            private val raf: RandomAccessFile,
            private val lock: FileLock
        ) : Closeable {
            fun active() = lock.isValid && dir.isDirectory && File(dir, SESSION_LOCK_FILE).isFile

            override fun close() {
                runCatching { lock.release() }
                runCatching { raf.close() }
            }
        }

        /**
         * Creates and locks a dedicated per-session staging subdirectory `<stagingRoot>/<sessionId>/`
         * holding an OS-level advisory lock on `.session.lock` so startup recovery in any process
         * can distinguish live active staging directories from terminated-process orphans.
         */
        internal fun acquireSessionStagingDir(
            stagingRootDir: File,
            sessionId: String
        ): SessionStagingHandle {
            if (!stagingRootDir.exists()) stagingRootDir.mkdirs()
            val dir = File(stagingRootDir, sessionId)
            if (!dir.exists()) dir.mkdirs()
            val lockFile = File(dir, SESSION_LOCK_FILE)
            val raf = RandomAccessFile(lockFile, "rw")
            val lock = try {
                raf.channel.tryLock() ?: error("Session staging dir $sessionId is locked by another process")
            } catch (t: Throwable) {
                runCatching { raf.close() }
                throw t
            }
            return SessionStagingHandle(dir = dir, sessionId = sessionId, raf = raf, lock = lock)
        }

        internal fun obtainProcessSessionStagingDir(
            stagingRootDir: File,
            sessionId: String = PROCESS_STAGING_SESSION_ID
        ): File {
            if (!stagingRootDir.exists()) stagingRootDir.mkdirs()
            val key = "${runCatching { stagingRootDir.canonicalPath }.getOrElse { stagingRootDir.absolutePath }}::$sessionId"
            synchronized(processSessionLocks) {
                val existing = processSessionLocks[key]
                if (existing != null && existing.active()) return existing.dir
                processSessionLocks.remove(key)?.close()
                // Never stage into an unlocked directory. Recovery could delete a live write.
                val handle = acquireSessionStagingDir(stagingRootDir, sessionId)
                processSessionLocks[key] = handle
                return handle.dir
            }
        }

        private fun isDeadSessionDirAndClean(sessionDir: File): Boolean {
            val lockFile = File(sessionDir, SESSION_LOCK_FILE)
            return try {
                RandomAccessFile(lockFile, "rw").use { raf ->
                    val probeLock = try {
                        raf.channel.tryLock()
                    } catch (_: OverlappingFileLockException) {
                        null
                    }
                    if (probeLock == null) {
                        // Currently locked by a live process/session — MUST NOT delete!
                        return false
                    }
                    runCatching { probeLock.release() }
                }
                sessionDir.deleteRecursively()
            } catch (_: Throwable) {
                false
            }
        }

        internal fun inflightMarkerFor(destDir: File, fileName: String): File =
            File(destDir, "$INFLIGHT_MARKER_PREFIX$fileName")

        internal fun isCommittedNegativeFile(file: File): Boolean {
            if (!file.isFile ||
                file.name.startsWith(".") ||
                !file.name.startsWith("NEG_") ||
                !file.extension.equals("jpg", ignoreCase = true)
            ) {
                return false
            }
            val parent = file.parentFile ?: return true
            return !inflightMarkerFor(parent, file.name).exists()
        }

        internal fun isManagedNegativeFileInDir(destDir: File, file: File): Boolean {
            val sameDir = runCatching {
                file.parentFile?.canonicalFile == destDir.canonicalFile
            }.getOrDefault(false)
            return sameDir && isCommittedNegativeFile(file)
        }

        private const val STARRED_SIDECAR_NAME = ".starred_negatives"

        internal fun readStarredNamesInDir(dir: File): Set<String> {
            val file = File(dir, STARRED_SIDECAR_NAME)
            if (!file.isFile) return emptySet()
            return runCatching {
                file.readLines(Charsets.UTF_8)
                    .map { it.trim() }
                    .filter { it.isNotEmpty() && !it.contains('/') && !it.contains('\\') }
                    .toSet()
            }.getOrDefault(emptySet())
        }

        private fun writeStarredNamesInDir(dir: File, names: Set<String>): Boolean {
            return runCatching {
                val target = File(dir, STARRED_SIDECAR_NAME)
                if (names.isEmpty()) {
                    if (target.exists()) target.delete()
                    return@runCatching true
                }
                val tmp = File(dir, "$STARRED_SIDECAR_NAME.tmp")
                tmp.writeText(names.sorted().joinToString("\n") + "\n", Charsets.UTF_8)
                if (!tmp.renameTo(target)) {
                    target.writeText(names.sorted().joinToString("\n") + "\n", Charsets.UTF_8)
                    tmp.delete()
                }
                true
            }.getOrDefault(false)
        }

        internal fun setStarredCheckedInDir(dir: File, fileName: String, starred: Boolean): Pair<Boolean, Set<String>> {
            val previous = readStarredNamesInDir(dir)
            val next = previous.toMutableSet()
            if (starred) next.add(fileName) else next.remove(fileName)
            val ok = writeStarredNamesInDir(dir, next)
            return if (ok) true to next else false to previous
        }

        internal fun setStarredInDir(dir: File, fileName: String, starred: Boolean): Set<String> =
            setStarredCheckedInDir(dir, fileName, starred).second

        internal fun deleteManagedNegativeFileInDir(destDir: File, file: File): Boolean {
            if (!isManagedNegativeFileInDir(destDir, file)) return false
            val ok = runCatching { file.delete() && !file.exists() }.getOrDefault(false)
            if (ok && file.name in readStarredNamesInDir(destDir)) {
                setStarredInDir(destDir, file.name, false)
            }
            return ok
        }

        /**
         * Crash-recovery cleanup for any unconfirmed publish left behind if an earlier process
         * terminated between `renameTo(NEG_*.jpg)` and commit confirmation/rollback, PLUS cleanup
         * of staging directories confirmed to belong to terminated processes.
         * - Always deletes the unconfirmed `NEG_*.jpg` BEFORE deleting its `.inflight_*` marker.
         * - NEVER deletes the current process's active session staging directory (`activeSessionId`)
         *   or any session directory whose `.session.lock` is still held by a live process.
         */
        internal fun recoverUnconfirmedPublishesInDir(
            destDir: File,
            stagingRootDir: File? = null,
            activeSessionId: String = PROCESS_STAGING_SESSION_ID
        ): Int {
            var cleaned = 0
            destDir.listFiles()?.forEach { marker ->
                if (marker.isFile && marker.name.startsWith(INFLIGHT_MARKER_PREFIX)) {
                    val targetName = marker.name.removePrefix(INFLIGHT_MARKER_PREFIX)
                    if (!targetName.startsWith("NEG_") || !targetName.endsWith(".jpg", true) ||
                        '/' in targetName || '\\' in targetName) return@forEach
                    val unconfirmed = File(destDir, targetName)
                    if (unconfirmed.isFile && unconfirmed.delete()) cleaned++
                    if (!unconfirmed.exists()) runCatching { marker.delete() }
                }
            }
            stagingRootDir?.listFiles()?.forEach { entry ->
                when {
                    entry.isDirectory && entry.name.startsWith(STAGING_SESSION_PREFIX) -> {
                        if (entry.name != activeSessionId) {
                            isDeadSessionDirAndClean(entry)
                        }
                    }
                    // Legacy flat `.tmp` files directly under `negatives_staging/` from pre-session builds
                    entry.isFile && entry.name.endsWith(".tmp") -> {
                        runCatching { entry.delete() }
                    }
                }
            }
            return cleaned
        }

        private val newestFirst = compareByDescending<File> { it.lastModified() }.thenByDescending { it.name }

        internal fun trimCommittedNegativesInDir(
            dir: File,
            maxKeep: Int = 40,
            protectedFileName: String? = null,
            listDirFiles: (File) -> Array<File>? = { it.listFiles() }
        ): Int {
            val files = listDirFiles(dir)
                ?.filter { isCommittedNegativeFile(it) }
                ?.sortedWith(newestFirst)
                ?: return 0
            if (files.size <= maxKeep) return 0
            val starred = readStarredNamesInDir(dir)
            val remaining = files.toMutableList()
            var deleted = 0
            // Evict oldest unstarred non-protected negatives only — NEVER evict starred frames or the newly committed frame.
            while (remaining.size > maxKeep) {
                val evictIdx = remaining.indexOfLast { it.name !in starred && it.name != protectedFileName }
                if (evictIdx < 0) break
                val victim = remaining.removeAt(evictIdx)
                if (victim.delete()) {
                    deleted++
                }
            }
            return deleted
        }
    }

    /**
     * Pure-JVM crash-consistent generation & commit coordinator backed by a single-threaded
     * background FIFO serial queue plus a wait-free [AtomicLong] generation counter:
     * - [beginGeneration] & [currentGeneration] NEVER block the caller (safe on Android Main thread)
     *   even when disk `listFiles()` / `delete()` inside a prior commit is slow.
     * - Reversible preparation (claiming `stagedFile` into an internal hidden `.pending_*.tmp`
     *   outside `destDir` and computing `outFile`) executes BEFORE the explicit commit gate.
     * - Crash-safe publish writes and fsyncs `.inflight_<outFile.name>` in `destDir` BEFORE
     *   renaming into `NEG_*.jpg`. While `.inflight_*` exists, [isCommittedNegativeFile] treats
     *   `outFile` as unconfirmed (excluded from reads, counts, and eviction).
     * - Final confirmation deletes `.inflight_*` ONLY after re-verifying generation validity; if
     *   superseded in-flight (or if the process is killed before confirmation), `outFile` is
     *   rolled back before `.inflight_*` is deleted (immediately or on next-process recovery)
     *   and eviction is never triggered for an unconfirmed publish.
     */
    internal class ImportCommitCoordinator(
        private val listDirFiles: (File) -> Array<File>? = { it.listFiles() },
        private val beforePublish: () -> Unit = {},
        private val publishFile: (File, File) -> Boolean = { src, dst -> src.renameTo(dst) }
    ) {
        private val latestGeneration = AtomicLong(0L)
        private val serialExecutor = Executors.newSingleThreadExecutor { runnable ->
            Thread(runnable, "ag47-negative-commit").apply { isDaemon = true }
        }
        // Mutated and read exclusively on [serialExecutor]
        private var serialActiveGeneration: Long = 0L
        private val recoveredDirs = HashSet<String>()

        private fun isGenerationActiveOnSerialThread(expectedGeneration: Long?): Boolean {
            if (expectedGeneration == null) return true
            return serialActiveGeneration == expectedGeneration &&
                latestGeneration.get() == expectedGeneration
        }

        private fun ensureRecoveredOnSerialThread(
            destDir: File,
            stagingRootDir: File? = null,
            activeSessionId: String = PROCESS_STAGING_SESSION_ID
        ): Int {
            val key = runCatching { destDir.canonicalPath }.getOrElse { destDir.absolutePath }
            if (recoveredDirs.add(key)) {
                return recoverUnconfirmedPublishesInDir(destDir, stagingRootDir, activeSessionId)
            }
            return 0
        }

        fun scheduleStartupRecovery(
            destDirProvider: () -> File,
            stagingRootDirProvider: () -> File,
            activeSessionId: String = PROCESS_STAGING_SESSION_ID
        ) {
            runCatching {
                serialExecutor.execute {
                    runCatching {
                        ensureRecoveredOnSerialThread(
                            destDir = destDirProvider(),
                            stagingRootDir = stagingRootDirProvider(),
                            activeSessionId = activeSessionId
                        )
                    }
                }
            }
        }

        fun <T> runSerialized(block: () -> T): T {
            return serialExecutor.submit(Callable<T> { block() }).get()
        }

        fun recoverUnconfirmed(
            destDir: File,
            stagingRootDir: File? = null,
            activeSessionId: String = PROCESS_STAGING_SESSION_ID
        ): Int {
            return try {
                serialExecutor.submit(Callable<Int> {
                    val key = runCatching { destDir.canonicalPath }.getOrElse { destDir.absolutePath }
                    recoveredDirs.add(key)
                    recoverUnconfirmedPublishesInDir(destDir, stagingRootDir, activeSessionId)
                }).get()
            } catch (_: Throwable) {
                0
            }
        }

        fun beginGeneration(): Long {
            val gen = latestGeneration.incrementAndGet()
            runCatching {
                serialExecutor.execute {
                    if (gen > serialActiveGeneration) {
                        serialActiveGeneration = gen
                    }
                }
            }
            return gen
        }

        fun currentGeneration(): Long = latestGeneration.get()

        fun commitStagedFile(
            stagedFile: File,
            destDir: File,
            expectedGeneration: Long? = null,
            maxKeep: Int = 40
        ): File? {
            return try {
                serialExecutor.submit(Callable<File?> {
                    var pendingFile: File? = null
                    var inflightMarker: File? = null
                    var publishedUnconfirmed: File? = null
                    try {
                        // Recover any unconfirmed `.inflight_*` files left by a prior crashed process
                        // BEFORE evaluating/committing/evicting in this directory.
                        ensureRecoveredOnSerialThread(destDir)

                        // Fast fail before any preparation if already superseded
                        if (!isGenerationActiveOnSerialThread(expectedGeneration)) {
                            runCatching { stagedFile.delete() }
                            return@Callable null
                        }

                        // Phase 1 (Reversible preparation): claim stagedFile into an internal hidden
                        // `.pending_*.tmp` in staging (never creating `NEG_*.jpg` in `destDir`) and
                        // compute destination filename. `destDir` remains completely untouched here.
                        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).format(Date())
                        val pendingDir = stagedFile.parentFile ?: destDir
                        val claimed = File(pendingDir, ".pending_${stamp}_${UUID.randomUUID()}.tmp")
                        if (!stagedFile.renameTo(claimed)) {
                            runCatching { stagedFile.delete() }
                            runCatching { claimed.delete() }
                            return@Callable null
                        }
                        pendingFile = claimed

                        var outFile = File(destDir, "NEG_$stamp.jpg")
                        while (outFile.exists() || inflightMarkerFor(destDir, outFile.name).exists()) {
                            outFile = File(destDir, "NEG_${stamp}_${UUID.randomUUID()}.jpg")
                        }

                        beforePublish()

                        // Phase 2 (Explicit commit authorization gate): unapproved tasks must NOT
                        // touch `destDir`, write a marker, publish, or evict any existing negative.
                        if (!isGenerationActiveOnSerialThread(expectedGeneration)) {
                            runCatching { claimed.delete() }
                            return@Callable null
                        }

                        // Phase 3 (Crash-safe two-phase publish):
                        // Step 3a: Persist & fsync `.inflight_<name>` BEFORE renaming to `NEG_*.jpg`.
                        // If the process is SIGKILL'd after renameTo, restarts ignore & roll back `outFile`.
                        val marker = inflightMarkerFor(destDir, outFile.name)
                        check(marker.createNewFile())
                        inflightMarker = marker
                        FileOutputStream(marker).use { fos ->
                            fos.write("unconfirmed\n".toByteArray(Charsets.UTF_8))
                            fos.flush()
                            fos.fd.sync()
                        }

                        // Step 3b: Move claimed file into `destDir/NEG_*.jpg` (still unconfirmed while marker exists)
                        if (!publishFile(claimed, outFile)) {
                            runCatching { claimed.delete() }
                            runCatching { marker.delete() }
                            return@Callable null
                        }
                        pendingFile = null
                        publishedUnconfirmed = outFile

                        // Step 3c: Final confirmation gate. If superseded in-flight, roll back `outFile`
                        // FIRST and delete `marker` ONLY once `outFile` is gone (preserving crash safety
                        // even on partial rollback) and NEVER invoke eviction.
                        if (!isGenerationActiveOnSerialThread(expectedGeneration)) {
                            runCatching { outFile.delete() }
                            if (!outFile.exists()) {
                                runCatching { marker.delete() }
                            }
                            return@Callable null
                        }

                        // Step 3d: Single atomic commit confirmation point — removing `.inflight_*`
                        // promotes `outFile` from unconfirmed to durably committed.
                        // A missing output or marker is not a successful confirmation.
                        if (!outFile.isFile || outFile.length() == 0L || !marker.delete()) {
                            runCatching { outFile.delete() }
                            if (!outFile.exists()) {
                                runCatching { marker.delete() }
                            }
                            return@Callable null
                        }
                        inflightMarker = null
                        publishedUnconfirmed = null

                        // Eviction is housekeeping. A failed scan cannot undo a committed image,
                        // and NEVER evicts starred negatives or the newly committed output file.
                        runCatching {
                            trimCommittedNegativesInDir(
                                dir = destDir,
                                maxKeep = maxKeep,
                                protectedFileName = outFile.name,
                                listDirFiles = listDirFiles
                            )
                        }
                        outFile.takeIf { it.isFile }
                    } catch (_: Throwable) {
                        runCatching { stagedFile.delete() }
                        pendingFile?.let { runCatching { it.delete() } }
                        publishedUnconfirmed?.let { runCatching { it.delete() } }
                        if (publishedUnconfirmed?.exists() != true) {
                            inflightMarker?.let { runCatching { it.delete() } }
                        }
                        null
                    }
                }).get()
            } catch (_: Throwable) {
                runCatching { stagedFile.delete() }
                null
            }
        }

        fun shutdown() {
            serialExecutor.shutdown()
        }
    }

    /**
     * The commit queue and its one-time recovery belong to the directory for the lifetime of
     * the app process, not to an Activity. A replacement UI must never recover a live publish.
     * The key uses the fixed app-private directory spelling without disk I/O under this lock.
     */
    internal class ProcessCommitCoordinatorRegistry(
        private val newCoordinator: () -> ImportCommitCoordinator = { ImportCommitCoordinator() }
    ) {
        private val coordinators = HashMap<String, ImportCommitCoordinator>()

        @Synchronized
        fun forDirectory(destDir: File, stagingRootDir: File): ImportCommitCoordinator {
            val key = destDir.absolutePath
            return coordinators.getOrPut(key) {
                newCoordinator().also { coordinator ->
                    coordinator.scheduleStartupRecovery(
                        destDirProvider = { destDir },
                        stagingRootDirProvider = { stagingRootDir }
                    )
                }
            }
        }
    }

    private val filesRoot = context.filesDir
    private val coordinator = processCommitCoordinators.forDirectory(
        File(filesRoot, "negatives"),
        File(filesRoot, "negatives_staging")
    )

    fun beginImportGeneration(): Long = coordinator.beginGeneration()

    fun currentImportGeneration(): Long = coordinator.currentGeneration()

    private val negativesDir: File
        get() = File(filesRoot, "negatives").apply {
            if (!exists()) mkdirs()
        }

    /**
     * Root staging directory on the same filesystem (`filesDir`) as `negatives/`.
     * Each OS process writes active staging files strictly inside its own locked
     * `sess_<uuid>/` subdirectory so startup recovery only cleans dead processes' dirs.
     */
    private val stagingRootDir: File
        get() = File(filesRoot, "negatives_staging").apply {
            if (!exists()) mkdirs()
        }

    private val stagingDir: File
        get() = obtainProcessSessionStagingDir(stagingRootDir, PROCESS_STAGING_SESSION_ID)

    /**
     * Stages JPEG encoding to an isolated `.tmp` file in `negatives_staging/` OUTSIDE the commit lock,
     * verifies `compress()` + non-zero output, then enters the single shared [coordinator] critical
     * section to atomically verify [expectedImportGeneration], rename into `negatives/NEG_*.jpg`,
     * and trim committed files. Returns `null` (preserving existing negatives untouched) if stale/failed.
     */
    fun saveSilentNegative(
        bitmap: Bitmap,
        expectedImportGeneration: Long? = null,
        capturedAtMs: Long? = null
    ): File? {
        val stage = runCatching { stagingDir }.getOrNull() ?: return null
        val temp = File(stage, "stage_neg_${UUID.randomUUID()}.tmp")
        return try {
            FileOutputStream(temp).use { stream ->
                if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 95, stream)) return null
                stream.fd.sync()
            }
            if (temp.length() <= 0L) return null
            // Rotation and browsing use the same ordering, even if a previous JPEG arrived late.
            if (capturedAtMs != null) temp.setLastModified(capturedAtMs)
            coordinator.commitStagedFile(temp, negativesDir, expectedImportGeneration)
        } catch (_: Exception) { null } finally { temp.delete() }
    }

    data class SavedNegative(val image: Bitmap, val file: File)

    data class StagedGalleryImport(val preview: Bitmap, val stagedFile: File) {
        fun cleanupStagedFile() {
            runCatching { stagedFile.delete() }
        }
    }

    private fun isValidJpegFile(file: File): Boolean {
        if (!file.isFile || file.length() < 4L) return false
        val header = ByteArray(3)
        val read = runCatching {
            file.inputStream().use { it.read(header) }
        }.getOrDefault(0)
        if (read < 3) return false
        if ((header[0].toInt() and 0xFF) != 0xFF ||
            (header[1].toInt() and 0xFF) != 0xD8 ||
            (header[2].toInt() and 0xFF) != 0xFF
        ) {
            return false
        }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.absolutePath, bounds)
        return bounds.outWidth > 0 && bounds.outHeight > 0
    }

    /**
     * Persists the untouched original Camera2 JPEG bytes atomically into `negatives/NEG_*.jpg`
     * with ZERO re-compression and ZERO downscaling, while decoding only a lightweight oriented
     * preview Bitmap (`previewMaxEdge`, default 2048px) for responsive Darkroom UI memory usage.
     */
    fun saveRawJpegNegative(
        jpegBytes: ByteArray,
        capturedAtMs: Long = System.currentTimeMillis(),
        previewMaxEdge: Int = PREVIEW_DECODE_MAX_EDGE
    ): SavedNegative? {
        if (jpegBytes.isEmpty()) return null
        val stage = runCatching { stagingDir }.getOrNull() ?: return null
        val stagedRaw = File(stage, "stage_raw_${UUID.randomUUID()}.tmp")
        return try {
            FileOutputStream(stagedRaw).use { stream ->
                stream.write(jpegBytes)
                stream.flush()
                stream.fd.sync()
            }
            if (stagedRaw.length() <= 0L) return null
            val preview = decodeOrientedBitmap(stagedRaw.absolutePath, maxEdge = previewMaxEdge) ?: return null
            stagedRaw.setLastModified(capturedAtMs)
            val file = coordinator.commitStagedFile(stagedRaw, negativesDir, expectedGeneration = null)
            if (file != null) {
                SavedNegative(preview, file)
            } else {
                preview.recycle()
                null
            }
        } catch (_: Exception) {
            null
        } finally {
            if (stagedRaw.exists()) runCatching { stagedRaw.delete() }
        }
    }

    /**
     * Stages a gallery URI (<= 50 MB) WITHOUT persisting to `negatives/` yet:
     * - Original JPEGs are preserved verbatim (0 re-compression, 0 downscaling, original EXIF intact).
     * - Non-JPEG sources (HEIC/PNG/WebP) are transcoded once at full native resolution (<= 4624px, Q98).
     * Returns a lightweight 2048px UI preview plus the staged file ready for [commitStagedGalleryImport].
     */
    fun stageGalleryUriWithoutPersisting(
        uri: Uri,
        previewMaxEdge: Int = PREVIEW_DECODE_MAX_EDGE
    ): StagedGalleryImport? {
        val stage = runCatching { stagingDir }.getOrNull() ?: return null
        val rawTemp = File(stage, "stage_gallery_raw_${UUID.randomUUID()}.tmp")
        var finalStaged: File? = null
        try {
            val copied = context.contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(rawTemp).use { output ->
                    val buf = ByteArray(16 * 1024)
                    var total = 0L
                    while (true) {
                        val read = input.read(buf)
                        if (read <= 0) break
                        total += read
                        if (total > MAX_IMPORT_BYTES) {
                            return null
                        }
                        output.write(buf, 0, read)
                    }
                    output.flush()
                    output.fd.sync()
                    total
                }
            } ?: return null
            if (copied <= 0L) return null

            val preview = decodeOrientedBitmap(rawTemp.absolutePath, maxEdge = previewMaxEdge) ?: return null
            if (isValidJpegFile(rawTemp)) {
                finalStaged = rawTemp
                return StagedGalleryImport(preview = preview, stagedFile = rawTemp)
            }

            // Non-JPEG import (e.g. PNG/HEIC/WebP): preserve full resolution at Q98 in staged JPEG
            val fullRes = decodeOrientedBitmap(rawTemp.absolutePath, maxEdge = FULL_RES_DECODE_MAX_EDGE)
            if (fullRes == null) {
                preview.recycle()
                return null
            }
            val encodedTemp = File(stage, "stage_gallery_enc_${UUID.randomUUID()}.tmp")
            val encodedOk = try {
                FileOutputStream(encodedTemp).use { stream ->
                    val ok = fullRes.compress(Bitmap.CompressFormat.JPEG, 98, stream)
                    if (ok) stream.fd.sync()
                    ok
                } && encodedTemp.length() > 0L
            } finally {
                fullRes.recycle()
            }
            if (!encodedOk) {
                preview.recycle()
                runCatching { encodedTemp.delete() }
                return null
            }
            runCatching { rawTemp.delete() }
            finalStaged = encodedTemp
            return StagedGalleryImport(preview = preview, stagedFile = encodedTemp)
        } catch (_: Exception) {
            return null
        } finally {
            if (finalStaged == null && rawTemp.exists()) {
                runCatching { rawTemp.delete() }
            }
        }
    }

    fun commitStagedGalleryImport(
        staged: StagedGalleryImport,
        expectedImportGeneration: Long? = null,
        capturedAtMs: Long? = null
    ): File? {
        return try {
            if (!staged.stagedFile.isFile || staged.stagedFile.length() <= 0L) return null
            if (capturedAtMs != null) staged.stagedFile.setLastModified(capturedAtMs)
            coordinator.commitStagedFile(staged.stagedFile, negativesDir, expectedImportGeneration)
        } catch (_: Exception) {
            null
        } finally {
            if (staged.stagedFile.exists()) runCatching { staged.stagedFile.delete() }
        }
    }

    /**
     * Copies (<= 50 MB) and decodes a gallery URI into a bounded sRGB Bitmap WITHOUT
     * persisting to `negatives/` or trimming older negatives (used for QR scan / legacy callers).
     */
    fun decodeGalleryUriWithoutPersisting(uri: Uri, maxEdge: Int = 2400): Bitmap? {
        val tempFile = File(context.cacheDir, "import_temp_${System.currentTimeMillis()}_${System.nanoTime()}.jpg")
        try {
            val copied = context.contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(tempFile).use { output ->
                    val buf = ByteArray(16 * 1024)
                    var total = 0L
                    while (true) {
                        val read = input.read(buf)
                        if (read <= 0) break
                        total += read
                        if (total > MAX_IMPORT_BYTES) {
                            return null
                        }
                        output.write(buf, 0, read)
                    }
                    output.flush()
                    total
                }
            } ?: return null
            if (copied <= 0L) return null

            return decodeOrientedBitmap(tempFile.absolutePath, maxEdge)
        } catch (_: Exception) {
            return null
        } finally {
            tempFile.delete()
        }
    }

    fun importFromGalleryUri(uri: Uri, maxEdge: Int = 2400): Bitmap? {
        val bitmap = decodeGalleryUriWithoutPersisting(uri, maxEdge) ?: return null
        saveSilentNegative(bitmap)
        return bitmap
    }

    fun listCommittedNegativeFiles(): List<File> {
        return negativesDir.listFiles()
            ?.filter { isCommittedNegativeFile(it) }
            ?.sortedWith(newestFirst)
            ?: emptyList()
    }

    fun isManagedNegativeFile(file: File): Boolean =
        isManagedNegativeFileInDir(negativesDir, file)

    fun listStarredNegativeNames(): Set<String> =
        readStarredNamesInDir(negativesDir)

    data class StarToggleResult(
        val saved: Boolean,
        val isStarred: Boolean,
        val starredNames: Set<String>
    )

    fun toggleStar(file: File): StarToggleResult =
        coordinator.runSerialized {
            if (!isManagedNegativeFile(file)) {
                val current = readStarredNamesInDir(negativesDir)
                return@runSerialized StarToggleResult(false, file.name in current, current)
            }
            val current = readStarredNamesInDir(negativesDir)
            val nextStarred = file.name !in current
            val (ok, updated) = setStarredCheckedInDir(negativesDir, file.name, nextStarred)
            StarToggleResult(ok, if (ok) nextStarred else file.name in updated, updated)
        }

    fun deleteNegativeFile(file: File): Boolean =
        coordinator.runSerialized {
            deleteManagedNegativeFileInDir(negativesDir, file)
        }

    fun loadNegativeFile(file: File, maxEdge: Int = PREVIEW_DECODE_MAX_EDGE): Bitmap? {
        if (!file.isFile) return null
        return decodeOrientedBitmap(file.absolutePath, maxEdge = maxEdge)
    }

    /** Decodes the untouched original negative on disk at full export target resolution (never capped at 2048px preview). */
    fun loadNegativeFileForExport(file: File, maxEdge: Int = FULL_RES_DECODE_MAX_EDGE): Bitmap? {
        if (!file.isFile) return null
        return decodeOrientedBitmap(file.absolutePath, maxEdge = maxEdge.coerceAtLeast(PREVIEW_DECODE_MAX_EDGE))
    }

    fun loadLatestNegative(): Bitmap? {
        val latest = listCommittedNegativeFiles().firstOrNull() ?: return null
        return decodeOrientedBitmap(latest.absolutePath, maxEdge = PREVIEW_DECODE_MAX_EDGE)
    }

    private fun trimOldNegativesIfNeeded(maxKeep: Int = 40) {
        coordinator.runSerialized {
            trimCommittedNegativesInDir(negativesDir, maxKeep)
        }
    }

    private fun decodeOrientedBitmap(path: String, maxEdge: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sampleSize = 1
        while (
            (bounds.outWidth / sampleSize) > maxEdge * 2 ||
            (bounds.outHeight / sampleSize) > maxEdge * 2 ||
            ((bounds.outWidth.toLong() / sampleSize) * (bounds.outHeight.toLong() / sampleSize)) > MAX_DECODE_PIXELS
        ) {
            sampleSize *= 2
        }

        val decodeOpts = BitmapFactory.Options().apply {
            inSampleSize = sampleSize
            inPreferredConfig = Bitmap.Config.ARGB_8888
            // Enforce explicit sRGB working colorspace so wide-gamut inputs (Display P3) match GLSL sRGB EOTF
            inPreferredColorSpace = ColorSpace.get(ColorSpace.Named.SRGB)
        }
        val decoded = BitmapFactory.decodeFile(path, decodeOpts) ?: return null

        val orientation = runCatching {
            ExifInterface(path).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL
            )
        }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)

        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> matrix.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> matrix.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                matrix.postRotate(90f)
                matrix.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                matrix.postRotate(270f)
                matrix.postScale(-1f, 1f)
            }
        }

        val maxDim = maxOf(decoded.width, decoded.height)
        val totalPixels = decoded.width.toLong() * decoded.height.toLong()
        val edgeScale = if (maxDim > maxEdge) maxEdge.toFloat() / maxDim.toFloat() else 1f
        val areaScale = if (totalPixels > MAX_DECODE_PIXELS) {
            sqrt(MAX_DECODE_PIXELS.toDouble() / totalPixels.toDouble()).toFloat()
        } else {
            1f
        }
        val finalScale = minOf(edgeScale, areaScale)
        if (finalScale < 0.999f) {
            matrix.postScale(finalScale, finalScale)
        }

        if (matrix.isIdentity) return decoded
        val transformed = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, matrix, true)
        if (transformed !== decoded) decoded.recycle()
        return transformed
    }
}

/** A developed frame can outlive its gallery entry. Keep at most one roll-only
 * page in the current browser without importing a duplicate into the vault. */
internal fun contactSheetPosition(files: List<File>, negativeName: String?, rollFile: File): Pair<List<File>, Int> {
    val vault = files.filterNot { it.parentFile == rollFile.parentFile }
    val index = vault.indexOfFirst { it.name == negativeName }
    return if (index >= 0) vault to index else (listOf(rollFile) + vault) to 0
}

/** Main-thread ticket ordering; browsing also gates acceptance on [isLatest]. */
internal class NegativeSelection {
    private var requested = 0L
    private var displayed = 0L
    fun begin(): Long = ++requested
    fun isLatest(ticket: Long): Boolean = ticket == requested
    fun accept(ticket: Long): Boolean {
        if (ticket <= displayed) return false
        displayed = ticket
        return true
    }
}

internal data class NegativeBrowseRequest(
    val ticket: Long,
    val index: Int,
    val file: File
)

/** Main-thread only; coalesces rapid navigation into one latest target. */
internal class NegativeBrowseRequests {
    private var pending: NegativeBrowseRequest? = null

    private fun targetIndex(activeIndex: Int, fileCount: Int): Int? {
        if (fileCount <= 0) return null
        return (pending?.index ?: activeIndex).coerceIn(0, fileCount - 1)
    }

    fun request(
        activeIndex: Int,
        delta: Int,
        files: List<File>,
        selection: NegativeSelection
    ): NegativeBrowseRequest? {
        if (files.isEmpty() || delta == 0) return null
        val baseIndex = targetIndex(activeIndex, files.size) ?: return null
        val target = baseIndex.toLong() + delta.toLong()
        if (target < 0L || target >= files.size.toLong()) return null
        val index = target.toInt()
        val request = NegativeBrowseRequest(selection.begin(), index, files[index])
        pending = request
        return request
    }

    fun latest(): NegativeBrowseRequest? = pending

    fun remapFiles(files: List<File>) {
        val current = pending ?: return
        val index = files.indexOf(current.file)
        if (index < 0) {
            reset()
            return
        }
        pending = current.copy(index = index)
    }

    fun reset() {
        pending = null
    }

    fun clearIfCurrent(request: NegativeBrowseRequest) {
        if (pending?.ticket == request.ticket) reset()
    }
}
