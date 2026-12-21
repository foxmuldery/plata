package com.plata.darkroom.audio

import org.junit.Assert.*
import org.junit.Test

class HapticPatternTest {
    private val all = HapticPart.entries.toSet()

    @Test fun checkEveryCompositionAndFallback() {
        for (pattern in HapticPattern.entries) {
            val steps = requireNotNull(pattern.supportedPulses(31, all))
            assertEquals(pattern.pulses.toList(), steps)
            assertTrue(steps.all { it.strength in 0f..1f && it.delayMs >= 0 })
            assertNull(pattern.supportedPulses(29, all))
            for (pulse in steps) assertNull(pattern.supportedPulses(36, all - pulse.part))
        }
    }

    @Test fun legacyFeedbackNeverUsesAnUnavailableThud() {
        val basic = all - HapticPart.THUD
        assertEquals(listOf(HapticPart.CLICK, HapticPart.CLICK, HapticPart.TICK, HapticPart.TICK, HapticPart.TICK),
            HapticPattern.CELEBRATION.supportedPulses(30, basic)?.map { it.part })
        assertNull(HapticPattern.SHUTTER.supportedPulses(30, all))
        assertNull(HapticPattern.BLUR_WARNING.supportedPulses(30, basic))
        assertEquals(HapticFallback.HEAVY, HapticPattern.SHUTTER.fallback)
        assertEquals(HapticFallback.TICK, HapticPattern.DISK_CONFIRM.fallback)
    }

    @Test fun shutterTimingAndFocusCadencesDoNotOverlap() {
        assertEquals(listOf(0, 55), HapticPattern.SHUTTER.pulses.map { it.delayMs })
        assertEquals(1, HapticPattern.SLOW_SHUTTER.pulses.size)
        assertEquals(1, HapticPattern.FRONT_CURTAIN.pulses.size)
        assertEquals(listOf(0, 85), HapticPattern.FOCUS_HOME.pulses.map { it.delayMs })
        assertEquals(listOf(0, 85, 85), HapticPattern.BLUR_WARNING.pulses.map { it.delayMs })
        assertEquals(listOf(0, 115, 110, 130), HapticPattern.FILM_LOAD.pulses.map { it.delayMs })
    }
}
