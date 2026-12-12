package com.plata.darkroom

import com.plata.darkroom.data.NegativeSelection
import com.plata.darkroom.data.NegativeStorage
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
        assertTrue(order.accept(later))
        assertFalse(order.accept(first))
        assertFalse(order.accept(later))
        assertTrue(order.accept(order.begin()))
    }
}
