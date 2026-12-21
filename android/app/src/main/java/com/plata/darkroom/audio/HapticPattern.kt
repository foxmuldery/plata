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
    SLOW_SHUTTER(HapticFallback.CLICK, Pulse(CLICK, 0.85f)),
    SHUTTER(HapticFallback.HEAVY, Pulse(CLICK, 1f), Pulse(THUD, 0.7f, 55)),
    DETENT(HapticFallback.TICK, Pulse(TICK, 0.5f)),
    SWITCH(HapticFallback.CLICK, Pulse(CLICK, 0.7f)),
    FILTER(HapticFallback.CLICK, Pulse(CLICK, 0.6f)),
    FILM_LOAD(HapticFallback.DOUBLE, Pulse(CLICK, 0.9f), Pulse(TICK, 0.55f, 115),
        Pulse(TICK, 0.65f, 110), Pulse(CLICK, 1f, 130)),
    EXPOSE(HapticFallback.HEAVY, Pulse(RISE, 0.5f), Pulse(CLICK, 0.8f, 55)),
    DONE(HapticFallback.DOUBLE, Pulse(CLICK, 0.7f), Pulse(CLICK, 1f, 90)),
    CELEBRATION(HapticFallback.DOUBLE, Pulse(CLICK, 1f), Pulse(THUD, 0.78f, 80),
        Pulse(TICK, 0.45f, 85), Pulse(TICK, 0.52f, 80), Pulse(TICK, 0.34f, 85)),
    LEVEL(HapticFallback.TICK, Pulse(TICK, 0.38f)),
    FOCUS_HOME(HapticFallback.DOUBLE, Pulse(CLICK, 0.72f), Pulse(CLICK, 0.92f, 85)),
    FOCUS_INFINITY(HapticFallback.HEAVY, Pulse(THUD, 0.95f)),
    FOCUS_STEP(HapticFallback.TICK, Pulse(TICK, 0.65f)),
    FRONT_CURTAIN(HapticFallback.CLICK, Pulse(CLICK, 0.92f)),
    DISK_CONFIRM(HapticFallback.TICK, Pulse(THUD, 0.55f)),
    BLUR_WARNING(HapticFallback.HEAVY, Pulse(THUD, 0.72f), Pulse(THUD, 0.62f, 85), Pulse(THUD, 0.52f, 85)),
    REWIND(HapticFallback.DOUBLE, Pulse(TICK, 0.65f), Pulse(TICK, 0.45f, 90), Pulse(THUD, 0.95f, 95));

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
