package com.plata.darkroom

import com.plata.darkroom.model.ChinagraphMark
import com.plata.darkroom.model.ContactSheetExport
import com.plata.darkroom.model.SuperSnapFrame
import com.plata.darkroom.model.SuperSnapRoll
import com.plata.darkroom.model.SuperSnapRollFormat
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ContactSheetExportTest {
    private val roll = SuperSnapRoll("test", 0L, format = SuperSnapRollFormat.SESSION_BAG, frames = (1..100).map {
        SuperSnapFrame("$it", it, 0L, "inf", "1/60", 400, 0f, 0f, false, "$it.jpg", "t$it.jpg")
    })

    @Test fun retrySkipsWrittenPagesButIncludesChangedMarks() {
        for (edit in listOf(false, true)) {
            val task = ContactSheetExport()
            val saved = mutableListOf<Int>()
            assertFalse(task.export(roll) { page ->
                val start = page.frames.first().frameIndex
                start != 73 && saved.add(start)
            })
            val retry = if (!edit) roll else roll.copy(frames = roll.frames.map {
                if (it.frameIndex == 1) it.copy(mark = ChinagraphMark.KEEPER) else it
            })
            assertTrue(task.export(retry) { saved.add(it.frames.first().frameIndex) })
            assertEquals(if (edit) listOf(1, 37, 1, 73) else listOf(1, 37, 73), saved)
            saved.clear()
            assertTrue(task.export(retry) { saved.add(it.frames.size) })
            assertEquals(listOf(36, 36, 28), saved)
        }
    }

    @Test fun rejectsEmptyAndConcurrentExportsAndRetriesAfterError() {
        val task = ContactSheetExport()
        assertFalse(task.export(roll.copy(frames = emptyList())) { true })
        val failure = runCatching {
            task.export(roll) { page ->
                assertFalse(task.export(roll) { true })
                if (page.frames.first().frameIndex == 37) throw java.io.IOException()
                true
            }
        }
        assertTrue(failure.exceptionOrNull() is java.io.IOException)
        val saved = mutableListOf<Int>()
        assertTrue(task.export(roll) { saved.add(it.frames.first().frameIndex) })
        assertEquals(listOf(37, 73), saved)
    }
}
