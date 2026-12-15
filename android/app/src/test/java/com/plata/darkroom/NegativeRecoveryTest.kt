package com.plata.darkroom

import com.plata.darkroom.data.NegativeSelection
import com.plata.darkroom.data.NegativeStorage
import com.plata.darkroom.data.NegativeBrowseRequests
import java.io.File
import kotlin.io.path.createTempDirectory
import org.junit.Assert.*
import org.junit.Test

class NegativeRecoveryTest {
    private fun isolated(work: (File) -> Unit) {
        val root = createTempDirectory("ag47-").toFile()
        try { work(root) } finally { root.deleteRecursively() }
    }

    @Test fun lockedSessionIsNeverReusedWithoutItsLock() = isolated { dir ->
        NegativeStorage.acquireSessionStagingDir(dir, "sess_peer").use { owner ->
            val active = File(owner.dir, "stage.tmp").apply { writeText("unfinished") }
            assertTrue(runCatching { NegativeStorage.obtainProcessSessionStagingDir(dir, owner.sessionId) }.isFailure)
            assertEquals("unfinished", active.readText())
        }
    }

    @Test fun malformedMarkersCannotDeleteOtherFilesOrDirectories() = isolated { dir ->
        val other = File(dir, "other.txt").apply { writeText("keep") }
        val folder = File(dir, "NEG_folder.jpg").apply { mkdir() }
        val stale = File(dir, "NEG_partial.jpg").apply { writeText("unconfirmed") }
        for (f in listOf(other, folder, stale)) NegativeStorage.inflightMarkerFor(dir, f.name).writeText("unconfirmed\n")
        assertEquals(1, NegativeStorage.recoverUnconfirmedPublishesInDir(dir))
        assertEquals("keep", other.readText())
        assertTrue(folder.isDirectory)
        assertFalse(stale.exists())
    }

    @Test fun emptyFileCannotEvictLastUsableNegative() = isolated { dir ->
        val store = NegativeStorage.ImportCommitCoordinator()
        val prior = File(dir, "NEG_good.jpg").apply { writeText("kept") }
        try {
            val staged = File(dir, "stage.tmp").apply { createNewFile() }
            assertNull(store.commitStagedFile(staged, dir, maxKeep = 1))
            assertEquals("kept", prior.readText())
            assertEquals(listOf(prior), dir.listFiles()!!.toList())
        } finally { store.shutdown() }
    }

    @Test fun trimFailureDoesNotReportSuccessfulCommitAsFailed() = isolated { dir ->
        val store = NegativeStorage.ImportCommitCoordinator(listDirFiles = { throw java.io.IOException("scan") })
        try {
            val staged = File(dir, "stage.tmp").apply { writeText("saved") }
            val result = store.commitStagedFile(staged, dir)
            assertEquals("saved", result?.readText())
        } finally { store.shutdown() }
    }

    @Test fun oldCaptureCannotReplaceCurrentSelection() {
        val order = NegativeSelection()
        val first = order.begin()
        val later = order.begin()
        assertFalse(order.isLatest(first))
        assertTrue(order.isLatest(later))
        // Preserve capture/import acceptance ordering; browsing adds its own latest-ticket gate.
        assertTrue(order.accept(later))
        assertFalse(order.accept(first))
        assertFalse(order.accept(later))
        assertTrue(order.accept(order.begin()))

        val completionOrder = NegativeSelection()
        val olderCapture = completionOrder.begin()
        val newerCapture = completionOrder.begin()
        assertTrue(completionOrder.accept(olderCapture))
        assertTrue(completionOrder.accept(newerCapture))
    }

    @Test fun rapidBrowseStepsAccumulateAndBoundaryKeepsLatestTarget() {
        val files = (0..3).map { File("/vault/NEG_$it.jpg") }
        val selection = NegativeSelection()
        val browsing = NegativeBrowseRequests()

        assertEquals(1, browsing.request(0, 1, files, selection)?.index)
        assertEquals(2, browsing.request(0, 1, files, selection)?.index)
        val last = browsing.request(0, 1, files, selection)!!
        assertEquals(3, last.index)
        assertNull(browsing.request(0, 1, files, selection))
        assertEquals(last, browsing.latest())
        assertTrue(selection.isLatest(last.ticket))
    }

    @Test fun browseTargetRemapsOnNewCaptureAndFailureResetsToDisplayedIndex() {
        val original = (0..3).map { File("/vault/NEG_$it.jpg") }
        val selection = NegativeSelection()
        val browsing = NegativeBrowseRequests()
        val first = browsing.request(0, 1, original, selection)!!
        assertEquals(original[1], first.file)

        val afterCapture = listOf(File("/vault/NEG_new.jpg")) + original
        browsing.remapFiles(afterCapture)
        assertEquals(2, browsing.latest()?.index)
        assertEquals(original[1], browsing.latest()?.file)

        val failed = browsing.latest()!!
        browsing.clearIfCurrent(failed)
        assertNull(browsing.latest())
        assertEquals(1, browsing.request(0, 1, afterCapture, selection)?.index)
    }

    @Test fun returningToDisplayedFrameCanCancelPendingBrowseAndNewSelectionClearsIt() {
        val files = (0..2).map { File("/vault/NEG_$it.jpg") }
        val selection = NegativeSelection()
        val browsing = NegativeBrowseRequests()
        browsing.request(0, 1, files, selection)
        val backToDisplayed = browsing.request(0, -1, files, selection)!!
        assertEquals(0, backToDisplayed.index)
        browsing.clearIfCurrent(backToDisplayed)
        assertNull(browsing.latest())
        assertTrue(selection.isLatest(backToDisplayed.ticket))

        val next = browsing.request(0, 1, files, selection)!!
        browsing.reset() // a new import/capture/review selection invalidates the browse request
        selection.begin()
        assertNull(browsing.latest())
        assertFalse(selection.isLatest(next.ticket))
    }
}
