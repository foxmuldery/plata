package com.plata.darkroom.model

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test

class CameraMemoryTest {
    private val defaults = CameraMemoryPreset.defaults
    private val user = CameraMemoryPreset(
        "street_400", OpticalColorFilter.Y2, EaselAspectRatio.RATIO_1_1, -1.3f, 24, SnapFocusMode.INFINITY
    )

    @Test
    fun cyclingSeveralSlotsRestoresFirstFreeSettingsWithoutOverwritingSlots() {
        var state = CameraMemoryState(defaults)
        var current = user
        for (index in defaults.indices) {
            state = state.select(index, current)
            assertEquals(index, state.active)
            assertEquals(user, state.free)
            current = state.slots[index]
        }
        assertEquals(CameraMemoryState(defaults), state.reset())
    }

    @Test
    fun explicitSaveChangesOnlyOneSlotAndRestartsInFreeMode() {
        for (index in defaults.indices) {
            val state = CameraMemoryState(defaults).save(index, user)
            val restarted = CameraMemoryState(state.slots)
            assertNull(restarted.active)
            assertNull(restarted.free)
            for (slot in defaults.indices) {
                assertEquals(if (index == slot) user else defaults[slot], restarted.slots[slot])
            }
            assertEquals(user, state.free)
            assertEquals(user, state.reset().slots[index])
        }
    }

    @Test
    fun savingWhileActiveKeepsTheFreeSnapshotUntilTheNextSession() {
        val state = CameraMemoryState(defaults).select(1, user)
        val edited = user.copy(recipeId = "mono_m", exposure = 0.3f, focus = SnapFocusMode.M1_5)
        val saved = state.save(2, edited)
        assertEquals(edited, saved.slots[2])
        assertEquals(user, saved.free)
        assertEquals(edited, saved.reset().select(0, edited).free)
    }

    @Test
    fun invalidSettingsCannotReplaceAPreset() {
        assertThrows(IllegalArgumentException::class.java) { user.copy(exposure = Float.NaN) }
        assertThrows(IllegalArgumentException::class.java) { user.copy(focalMm = 0) }
        assertThrows(IllegalArgumentException::class.java) { user.copy(recipeId = " ") }
        assertThrows(IllegalArgumentException::class.java) { CameraMemoryState(defaults).save(3, user) }
    }
}
