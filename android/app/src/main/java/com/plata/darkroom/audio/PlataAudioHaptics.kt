package com.plata.darkroom.audio

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaActionSound
import android.media.SoundPool
import android.os.Build
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import androidx.annotation.RequiresApi
import com.plata.darkroom.R
import com.plata.darkroom.model.SuperSnapFocusStop
import java.util.EnumMap
import kotlin.random.Random

/**
 * Low-latency real-recorded CC0 mechanical foley engine (SoundPool) + precision Android LRA haptics.
 * Uses API 30+ VibrationEffect.Composition gated by per-device capability checks (never degrades to
 * buzzy ERM motors), enforces 40ms angular-velocity dial throttling, and omits the rear-curtain pulse
 * on slow shutters (>1/30s) to protect OIS stabilization.
 */
class PlataAudioHaptics(private val context: Context) {

    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    @Volatile
    var isSoundEnabled: Boolean = prefs.getBoolean(KEY_SOUND, true)
        set(value) {
            field = value
            prefs.edit().putBoolean(KEY_SOUND, value).apply()
        }

    @Volatile
    var isHapticsEnabled: Boolean = prefs.getBoolean(KEY_HAPTICS, true)
        set(value) {
            field = value
            hapticQueue.setActive(value && foreground && !released)
            prefs.edit().putBoolean(KEY_HAPTICS, value).apply()
        }

    private var lastDetentHapticMs: Long = 0L
    private val soundHandler = android.os.Handler(android.os.Looper.getMainLooper())
    @Volatile private var released = false
    private var foreground = false

    fun setForeground(active: Boolean) {
        foreground = active
        hapticQueue.setActive(active && isHapticsEnabled && !released)
    }

    private val vibrator: Vibrator? by lazy {
        val app = context.applicationContext
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (app.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            app.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
    }

    // Capabilities of the default vibrator are stable for this activity. Query them
    // once instead of crossing into the system service on every dial detent.
    private val hasVibrator by lazy { vibrator?.hasVibrator() == true }
    private val supportedPrimitives by lazy {
        val vib = vibrator
        buildSet {
            if (vib != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val supported = vib.arePrimitivesSupported(
                    VibrationEffect.Composition.PRIMITIVE_CLICK,
                    VibrationEffect.Composition.PRIMITIVE_TICK,
                    VibrationEffect.Composition.PRIMITIVE_QUICK_RISE
                )
                if (supported[0]) add(HapticPart.CLICK)
                if (supported[1]) add(HapticPart.TICK)
                if (supported[2]) add(HapticPart.RISE)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    vib.areAllPrimitivesSupported(VibrationEffect.Composition.PRIMITIVE_THUD)
                ) add(HapticPart.THUD)
            }
        }
    }

    private val soundPool: SoundPool = SoundPool.Builder()
        .setMaxStreams(6)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
        )
        .build()

    private val sShutter: Int = soundPool.load(context, R.raw.shutter_release, 1)
    private val sDetent: Int = soundPool.load(context, R.raw.detent_tick, 1)
    private val sVernierZero: Int = soundPool.load(context, R.raw.vernier_zero, 1)
    private val sFilterClick: Int = soundPool.load(context, R.raw.filter_click, 1)
    private val sSwitchSnap: Int = soundPool.load(context, R.raw.switch_snap, 1)
    private val sFilmLoad: Int = soundPool.load(context, R.raw.film_load, 1)
    private val sExpose: Int = soundPool.load(context, R.raw.darkroom_expose, 1)
    private val sExposeDone: Int = soundPool.load(context, R.raw.darkroom_done, 1)
    private val sCelebrationPopper: Int = soundPool.load(context, R.raw.celebration_popper, 1)

    private fun playSample(soundId: Int, volume: Float = 0.72f, microPitchVariance: Boolean = false) {
        if (released || !isSoundEnabled) return
        if (audioManager.ringerMode != AudioManager.RINGER_MODE_NORMAL) return
        val rate = if (microPitchVariance) 0.985f + Random.nextFloat() * 0.03f else 1.0f
        runCatching {
            soundPool.play(soundId, volume, volume, 1, 0, rate)
        }
    }

    private val effects = EnumMap<HapticPattern, VibrationEffect>(HapticPattern::class.java)
    private val hapticQueue = HapticQueue(
        clockMs = SystemClock::elapsedRealtime,
        prepare = { pattern ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && hasVibrator) {
                effects.getOrPut(pattern) { makeEffect(pattern) }
            } else null
        },
        play = { effect -> vibrator?.vibrate(effect) }
    )

    private fun vibrate(pattern: HapticPattern) {
        if (released || !isHapticsEnabled || Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        hapticQueue.submit(pattern)
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun makeEffect(pattern: HapticPattern): VibrationEffect {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val steps = pattern.supportedPulses(Build.VERSION.SDK_INT, supportedPrimitives)
            if (steps != null) {
                val composition = VibrationEffect.startComposition()
                for ((part, amplitude, delay) in steps) {
                    when (part) {
                        HapticPart.CLICK -> composition.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, amplitude, delay)
                        HapticPart.TICK -> composition.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, amplitude, delay)
                        HapticPart.RISE -> composition.addPrimitive(VibrationEffect.Composition.PRIMITIVE_QUICK_RISE, amplitude, delay)
                        HapticPart.THUD -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            composition.addPrimitive(VibrationEffect.Composition.PRIMITIVE_THUD, amplitude, delay)
                        }
                    }
                }
                return composition.compose()
            }
        }
        // Preserve the predefined LRA feedback on devices without a complete composition.
        return VibrationEffect.createPredefined(when (pattern.fallback) {
            HapticFallback.CLICK -> VibrationEffect.EFFECT_CLICK
            HapticFallback.TICK -> VibrationEffect.EFFECT_TICK
            HapticFallback.HEAVY -> VibrationEffect.EFFECT_HEAVY_CLICK
            HapticFallback.DOUBLE -> VibrationEffect.EFFECT_DOUBLE_CLICK
        })
    }

    /** Dual-curtain leaf shutter (t=0ms CLICK 1.0 + 55ms THUD 0.92); omits 2nd curtain on slow shutter >1/30s for OIS safety. */
    fun playShutterRelease(isSlowShutter: Boolean = false) {
        playSample(sShutter, 0.88f, microPitchVariance = true)
        vibrate(if (isSlowShutter) HapticPattern.SLOW_SHUTTER else HapticPattern.SHUTTER)
    }

    /** Calibrated knurled detent tick with 40ms angular-velocity throttle to prevent finger numbness. */
    fun playDetentTick() {
        playSample(sDetent, 0.42f, microPitchVariance = true)
        val now = SystemClock.uptimeMillis()
        if (now - lastDetentHapticMs < 40L) return
        lastDetentHapticMs = now
        vibrate(HapticPattern.DETENT)
    }

    fun playVernierZero() {
        playSample(sVernierZero, 0.68f)
        vibrate(HapticPattern.SWITCH)
    }

    fun playFilterClick() {
        playSample(sFilterClick, 0.62f, microPitchVariance = true)
        vibrate(HapticPattern.FILTER)
    }

    fun playSwitchSnap() {
        playSample(sSwitchSnap, 0.66f)
        vibrate(HapticPattern.SWITCH)
    }

    /** Authentic 35mm film-loading latch thud + 4-tooth mechanical film-advance lever wind & spring return clack. */
    fun playFilmLoad() {
        playSample(sFilmLoad, 0.84f)
        val h = soundHandler
        listOf(115L, 170L, 225L, 280L).forEach { delayMs ->
            h.postDelayed({ playSample(sDetent, 0.58f, microPitchVariance = true) }, delayMs)
        }
        h.postDelayed({ playSample(sSwitchSnap, 0.78f) }, 355L)
        vibrate(HapticPattern.FILM_LOAD)
    }

    fun playDarkroomExpose() {
        playSample(sExpose, 0.82f)
        vibrate(HapticPattern.EXPOSE)
    }

    fun playDarkroomDone() {
        playSample(sExposeDone, 0.74f)
        vibrate(HapticPattern.DONE)
    }

    /** Real-recorded party-popper burst + paper confetti shimmer + tactile celebration pulse on Ag47+ activation. */
    fun playCelebrationPopper() {
        playSample(sCelebrationPopper, 0.92f)
        vibrate(HapticPattern.CELEBRATION)
    }

    private val mediaActionSound = lazy { MediaActionSound() }

    /** API 33+ JP/KR statutory shutter sound compliance check. */
    fun mustPlaySystemShutterSound(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            runCatching { MediaActionSound.mustPlayShutterSound() }.getOrDefault(false)
        } else {
            false
        }
    }

    /** Super-Snap: subtle horizon ±1.5° level lock detent (no sound to preserve acoustic discretion). */
    fun playSuperSnapLevelLock() {
        vibrate(HapticPattern.LEVEL)
    }

    /**
     * Super-Snap: 6-stop blind zone-focus haptic language (>80ms pulse spacing, >61ms human threshold).
     * - 2.5m (home street default): crisp double-click anchor
     * - ∞ (infinity stop): solid low-frequency thud
     * - other stops: single calibrated mechanical tick
     */
    fun playSuperSnapFocusStep(stop: SuperSnapFocusStop) {
        vibrate(when (stop) {
            SuperSnapFocusStop.M2_5 -> HapticPattern.FOCUS_HOME
            SuperSnapFocusStop.INF -> HapticPattern.FOCUS_INFINITY
            else -> HapticPattern.FOCUS_STEP
        })
    }

    /** Super-Snap Stage 1 (t=0ms): crisp front-curtain trigger; plays statutory shutter click in JP/KR regions. */
    fun playSuperSnapFrontCurtain() {
        if (released) return
        if (mustPlaySystemShutterSound()) {
            runCatching { mediaActionSound.value.play(MediaActionSound.SHUTTER_CLICK) }
        } else {
            playSample(sShutter, 0.62f, microPitchVariance = true)
        }
        vibrate(HapticPattern.FRONT_CURTAIN)
    }

    /** Super-Snap Stage 2 (~85ms post-write): closed-loop disk confirmation pulse. */
    fun playSuperSnapDiskConfirm() {
        vibrate(HapticPattern.DISK_CONFIRM)
    }

    /** Super-Snap motion-blur warning (<1/60s): 3-pulse dull cadence (85ms spacing, <=3 primitives). */
    fun playSuperSnapBlurWarning() {
        vibrate(HapticPattern.BLUR_WARNING)
    }

    /** Super-Snap film roll rewind into canister (3 decaying primitives + mechanical stop). */
    fun playSuperSnapRollRewind() {
        playSample(sFilmLoad, 0.76f)
        vibrate(HapticPattern.REWIND)
    }

    fun release() {
        released = true
        hapticQueue.release()
        soundHandler.removeCallbacksAndMessages(null)
        runCatching { soundPool.release() }
        if (mediaActionSound.isInitialized()) runCatching { mediaActionSound.value.release() }
    }

    companion object {
        private const val PREFS_NAME = "plata_audio_haptics_prefs"
        private const val KEY_SOUND = "sound_enabled_v1"
        private const val KEY_HAPTICS = "haptics_enabled_v1"
    }
}
