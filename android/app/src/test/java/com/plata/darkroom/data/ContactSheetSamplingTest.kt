package com.plata.darkroom.data

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class ContactSheetSamplingTest {
    @Test
    fun contactSheetResolvesTheExactNegativeAfterNewerCaptures() {
        val files = listOf(File("negatives/new.jpg"), File("negatives/selected.jpg"), File("negatives/old.jpg"))
        val (pages, position) = contactSheetPosition(files, "selected.jpg", File("roll/selected_full.jpg"))
        assertEquals(files, pages)
        assertEquals(1, position)
        assertEquals(files.first(), pages[position - 1])
        assertEquals(files.last(), pages[position + 1])
    }

    @Test
    fun legacyOrTrimmedFramesStayInReachWithoutDuplicatingVaultFiles() {
        val files = listOf(File("negatives/new.jpg"), File("negatives/old.jpg"))
        val old = File("roll/old_full.jpg")
        val next = File("roll/next_full.jpg")
        val legacy = contactSheetPosition(files, null, old)
        assertEquals(listOf(old) + files, legacy.first)
        assertEquals(0, legacy.second)
        assertEquals(listOf(next) + files, contactSheetPosition(legacy.first, "trimmed.jpg", next).first)
        assertEquals(files to 1, contactSheetPosition(legacy.first, "old.jpg", next))
    }

    @Test
    fun loupePreservesEnoughPixelsForTheZoomedShortEdge() {
        assertEquals(4, thumbnailSampleSize(8064, 6048, 1500))
        assertEquals(4, thumbnailSampleSize(6048, 8064, 1500))
        assertEquals(1, thumbnailSampleSize(8064, 1024, 1500))
        assertEquals(1, thumbnailSampleSize(1280, 960, 1500))
    }

    @Test
    fun missingThumbnailsDoNotDecodeAnEntireCameraOriginal() {
        for (edge in listOf(512, 1023, 1024, 2048, 4032, 8064, 12000, Int.MAX_VALUE)) {
            val sample = thumbnailSampleSize(edge, 320)
            assertEquals(sample, thumbnailSampleSize(320, edge))
            assertEquals(0, sample and (sample - 1))
            assertTrue(edge / sample in 512..1023)
        }
        assertEquals(1, thumbnailSampleSize(320, 240))
        assertEquals(1, thumbnailSampleSize(-1, -1))
        assertEquals(8, thumbnailSampleSize(8064, 6048))
    }
}
