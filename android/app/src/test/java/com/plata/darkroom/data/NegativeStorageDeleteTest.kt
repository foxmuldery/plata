package com.plata.darkroom.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.io.path.createTempDirectory

class NegativeStorageDeleteTest {

    @Test
    fun deleteManagedNegativeOnlyDeletesCommittedFilesInsideNegativesDir() {
        val root = createTempDirectory("ag47-neg-del-").toFile()
        try {
            val negativesDir = File(root, "negatives").apply { mkdirs() }
            val otherDir = File(root, "rolls").apply { mkdirs() }

            val neg1 = File(negativesDir, "NEG_1001.jpg").apply { writeBytes(byteArrayOf(1, 2, 3)) }
            val neg2 = File(negativesDir, "NEG_1002.jpg").apply { writeBytes(byteArrayOf(4, 5, 6)) }
            val foreign = File(otherDir, "NEG_1003.jpg").apply { writeBytes(byteArrayOf(7, 8, 9)) }
            val nonNeg = File(negativesDir, "OTHER.jpg").apply { writeBytes(byteArrayOf(10, 11)) }

            assertTrue(NegativeStorage.isManagedNegativeFileInDir(negativesDir, neg1))
            assertFalse(NegativeStorage.isManagedNegativeFileInDir(negativesDir, foreign))
            assertFalse(NegativeStorage.isManagedNegativeFileInDir(negativesDir, nonNeg))

            // Refuse deleting foreign or non-NEG files
            assertFalse(NegativeStorage.deleteManagedNegativeFileInDir(negativesDir, foreign))
            assertTrue(foreign.exists())
            assertFalse(NegativeStorage.deleteManagedNegativeFileInDir(negativesDir, nonNeg))
            assertTrue(nonNeg.exists())

            // Delete committed negative cleanly
            assertTrue(NegativeStorage.deleteManagedNegativeFileInDir(negativesDir, neg1))
            assertFalse(neg1.exists())
            assertTrue(neg2.exists())

            val remaining = negativesDir.listFiles()?.filter { NegativeStorage.isCommittedNegativeFile(it) }.orEmpty()
            assertEquals(listOf(neg2.name), remaining.map { it.name })

            // Deleting already-deleted file returns false
            assertFalse(NegativeStorage.deleteManagedNegativeFileInDir(negativesDir, neg1))

            // Star protection: oldest unstarred file must be evicted before an older starred file
            val starDir = File(root, "star_vault").apply { mkdirs() }
            val oldStarred = File(starDir, "NEG_2001.jpg").apply { writeBytes(byteArrayOf(1)); setLastModified(1000L) }
            val midUnstarred = File(starDir, "NEG_2002.jpg").apply { writeBytes(byteArrayOf(2)); setLastModified(2000L) }
            val newest = File(starDir, "NEG_2003.jpg").apply { writeBytes(byteArrayOf(3)); setLastModified(3000L) }
            NegativeStorage.setStarredInDir(starDir, oldStarred.name, true)
            assertEquals(setOf(oldStarred.name), NegativeStorage.readStarredNamesInDir(starDir))
            val evicted = NegativeStorage.trimCommittedNegativesInDir(starDir, maxKeep = 2)
            assertEquals(1, evicted)
            assertTrue("Starred negative must survive FIFO eviction", oldStarred.exists())
            assertFalse("Oldest unstarred negative must be evicted first", midUnstarred.exists())
            assertTrue(newest.exists())
            // Explicit deletion of a starred file also clears its star entry
            assertTrue(NegativeStorage.deleteManagedNegativeFileInDir(starDir, oldStarred))
            assertTrue(NegativeStorage.readStarredNamesInDir(starDir).isEmpty())
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun fullVaultAllStarredProtectsAllStarredAndNewlyCommittedNegative() {
        val root = createTempDirectory("ag47-neg-full-").toFile()
        try {
            val dir = File(root, "negatives").apply { mkdirs() }
            val s1 = File(dir, "NEG_1001.jpg").apply { writeBytes(byteArrayOf(1)); setLastModified(1000L) }
            val s2 = File(dir, "NEG_1002.jpg").apply { writeBytes(byteArrayOf(2)); setLastModified(2000L) }
            val fresh = File(dir, "NEG_1003.jpg").apply { writeBytes(byteArrayOf(3)); setLastModified(3000L) }
            assertTrue(NegativeStorage.setStarredCheckedInDir(dir, s1.name, true).first)
            assertTrue(NegativeStorage.setStarredCheckedInDir(dir, s2.name, true).first)

            // Eviction must NOT delete either starred frame OR the newly committed frame
            val evicted = NegativeStorage.trimCommittedNegativesInDir(
                dir = dir,
                maxKeep = 2,
                protectedFileName = fresh.name
            )
            assertEquals(0, evicted)
            assertTrue("Old starred frame must survive", s1.exists())
            assertTrue("Second starred frame must survive", s2.exists())
            assertTrue("Newly committed frame must survive", fresh.exists())
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun setStarredCheckedInDirReturnsFalseAndPreservesPreviousOnWriteFailure() {
        val root = createTempDirectory("ag47-star-fail-").toFile()
        try {
            val dir = File(root, "negatives").apply { mkdirs() }
            val neg = File(dir, "NEG_1001.jpg").apply { writeBytes(byteArrayOf(1)) }
            // Occupy the sidecar path with a directory so writing fails deterministically
            val blocker = File(dir, ".starred_negatives").apply { mkdirs() }
            assertTrue(blocker.isDirectory)

            val (saved, names) = NegativeStorage.setStarredCheckedInDir(dir, neg.name, true)
            assertFalse("Write failure must report saved=false", saved)
            assertTrue("Failed write must preserve previous empty set", names.isEmpty())
        } finally {
            root.deleteRecursively()
        }
    }
}
