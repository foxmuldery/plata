package com.plata.darkroom.audio

import com.plata.darkroom.audio.HapticPart.CLICK
import com.plata.darkroom.audio.HapticPart.RISE
import com.plata.darkroom.audio.HapticPart.THUD
import com.plata.darkroom.audio.HapticPart.TICK

internal enum class HapticPart { CLICK, TICK, THUD, RISE }
internal enum class HapticFallback { CLICK, TICK, HEAVY, DOUBLE }
internal data class Pulse(val part: HapticPart, val strength: Float, val delayMs: Int = 0)

/** Timing and amplitude of each mechanical action, independent of Android's vibration API. */
internal enum class HapticPattern(val fallback: HapticFallback, vararg val pulses: Pulse) {
    SLOW_SHUTTER(HapticFallback.HEAVY, Pulse(CLICK, 1f)),
    SHUTTER(HapticFallback.HEAVY, Pulse(CLICK, 1f), Pulse(THUD, 0.92f, 55)),
    DETENT(HapticFallback.CLICK, Pulse(TICK, 0.78f)),
    SWITCH(HapticFallback.HEAVY, Pulse(CLICK, 0.95f)),
    FILTER(HapticFallback.CLICK, Pulse(CLICK, 0.85f)),
    FILM_LOAD(HapticFallback.DOUBLE, Pulse(CLICK, 1f), Pulse(TICK, 0.80f, 115),
        Pulse(TICK, 0.90f, 110), Pulse(CLICK, 1f, 130)),
    EXPOSE(HapticFallback.HEAVY, Pulse(RISE, 0.80f), Pulse(CLICK, 1f, 55)),
    DONE(HapticFallback.DOUBLE, Pulse(CLICK, 0.95f), Pulse(CLICK, 1f, 90)),
    CELEBRATION(HapticFallback.DOUBLE, Pulse(CLICK, 1f), Pulse(THUD, 0.96f, 80),
        Pulse(TICK, 0.72f, 85), Pulse(TICK, 0.80f, 80), Pulse(TICK, 0.60f, 85)),
    LEVEL(HapticFallback.TICK, Pulse(TICK, 0.65f)),
    FOCUS_HOME(HapticFallback.DOUBLE, Pulse(CLICK, 0.95f), Pulse(CLICK, 1f, 85)),
    FOCUS_INFINITY(HapticFallback.HEAVY, Pulse(THUD, 1f)),
    FOCUS_STEP(HapticFallback.CLICK, Pulse(TICK, 0.90f)),
    FRONT_CURTAIN(HapticFallback.HEAVY, Pulse(CLICK, 1f)),
    DISK_CONFIRM(HapticFallback.TICK, Pulse(THUD, 0.82f)),
    BLUR_WARNING(HapticFallback.HEAVY, Pulse(THUD, 0.95f), Pulse(THUD, 0.88f, 85), Pulse(THUD, 0.78f, 85)),
    REWIND(HapticFallback.DOUBLE, Pulse(TICK, 0.88f), Pulse(TICK, 0.72f, 90), Pulse(THUD, 1f, 95));

    /** A partial composition can feel like a different action. Fall back as a unit. */
    fun supportedPulses(sdk: Int, available: Set<HapticPart>): List<Pulse>? {
        if (sdk < 30) return null
        return pulses.map { pulse ->
            // Android 11 had neither THUD nor LOW_TICK. The celebration used a second click there.
            val step = if (sdk < 31 && pulse.part == THUD) {
                if (this != CELEBRATION) return null
                pulse.copy(part = CLICK)
            } else pulse
            if (step.part !in available) return null
            step
        }
    }
}
