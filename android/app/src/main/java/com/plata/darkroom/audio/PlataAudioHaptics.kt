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
import com.plata.darkroom.R
import com.plata.darkroom.model.SuperSnapFocusStop
import kotlin.random.Random

/**
 * Low-latency real-recorded CC0 mechanical foley engine (SoundPool) + precision Android LRA haptics.
 * Uses API 30+ VibrationEffect.Composition gated by areAllPrimitivesSupported() (never degrades to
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
            prefs.edit().putBoolean(KEY_HAPTICS, value).apply()
        }

    private var lastDetentHapticMs: Long = 0L

    private val vibrator: Vibrator? by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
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
        if (!isSoundEnabled) return
        if (audioManager.ringerMode != AudioManager.RINGER_MODE_NORMAL) return
        val rate = if (microPitchVariance) 0.985f + Random.nextFloat() * 0.03f else 1.0f
        runCatching {
            soundPool.play(soundId, volume, volume, 1, 0, rate)
        }
    }

    private fun vibratePrimitives(
        primitives: IntArray,
        fallbackPredefinedId: Int,
        build: (VibrationEffect.Composition) -> Unit
    ) {
        if (!isHapticsEnabled) return
        val vib = vibrator ?: return
        if (!vib.hasVibrator()) return
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && vib.areAllPrimitivesSupported(*primitives)) {
                val comp = VibrationEffect.startComposition()
                build(comp)
                vib.vibrate(comp.compose())
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                // Clean predefined LRA click only; never degrade to noisy raw ERM buzz
                vib.vibrate(VibrationEffect.createPredefined(fallbackPredefinedId))
            }
        }
    }

    /** Dual-curtain leaf shutter (t=0ms CLICK 1.0 + 55ms THUD 0.7); omits 2nd curtain on slow shutter >1/30s for OIS safety. */
    fun playShutterRelease(isSlowShutter: Boolean = false) {
        playSample(sShutter, 0.88f, microPitchVariance = true)
        if (isSlowShutter) {
            vibratePrimitives(
                intArrayOf(VibrationEffect.Composition.PRIMITIVE_CLICK),
                VibrationEffect.EFFECT_CLICK
            ) { comp ->
                comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.85f, 0)
            }
        } else {
            val secondPrimitive = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                VibrationEffect.Composition.PRIMITIVE_THUD
            } else {
                VibrationEffect.Composition.PRIMITIVE_LOW_TICK
            }
            vibratePrimitives(
                intArrayOf(VibrationEffect.Composition.PRIMITIVE_CLICK, secondPrimitive),
                VibrationEffect.EFFECT_HEAVY_CLICK
            ) { comp ->
                comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 1.0f, 0)
                comp.addPrimitive(secondPrimitive, 0.7f, 55)
            }
        }
    }

    /** Calibrated knurled detent tick with 40ms angular-velocity throttle to prevent finger numbness. */
    fun playDetentTick() {
        playSample(sDetent, 0.42f, microPitchVariance = true)
        val now = SystemClock.uptimeMillis()
        if (now - lastDetentHapticMs < 40L) return
        lastDetentHapticMs = now
        vibratePrimitives(
            intArrayOf(VibrationEffect.Composition.PRIMITIVE_TICK),
            VibrationEffect.EFFECT_TICK
        ) { comp ->
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.5f, 0)
        }
    }

    fun playVernierZero() {
        playSample(sVernierZero, 0.68f)
        vibratePrimitives(
            intArrayOf(VibrationEffect.Composition.PRIMITIVE_CLICK),
            VibrationEffect.EFFECT_CLICK
        ) { comp ->
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.7f, 0)
        }
    }

    fun playFilterClick() {
        playSample(sFilterClick, 0.62f, microPitchVariance = true)
        vibratePrimitives(
            intArrayOf(VibrationEffect.Composition.PRIMITIVE_CLICK),
            VibrationEffect.EFFECT_CLICK
        ) { comp ->
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.6f, 0)
        }
    }

    fun playSwitchSnap() {
        playSample(sSwitchSnap, 0.66f)
        vibratePrimitives(
            intArrayOf(VibrationEffect.Composition.PRIMITIVE_CLICK),
            VibrationEffect.EFFECT_CLICK
        ) { comp ->
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.7f, 0)
        }
    }

    /** Authentic 35mm film-loading latch thud + 4-tooth mechanical film-advance lever wind & spring return clack. */
    fun playFilmLoad() {
        playSample(sFilmLoad, 0.84f)
        val h = android.os.Handler(android.os.Looper.getMainLooper())
        listOf(115L, 170L, 225L, 280L).forEach { delayMs ->
            h.postDelayed({ playSample(sDetent, 0.58f, microPitchVariance = true) }, delayMs)
        }
        h.postDelayed({ playSample(sSwitchSnap, 0.78f) }, 355L)
        vibratePrimitives(
            intArrayOf(
                VibrationEffect.Composition.PRIMITIVE_CLICK,
                VibrationEffect.Composition.PRIMITIVE_TICK,
                VibrationEffect.Composition.PRIMITIVE_TICK,
                VibrationEffect.Composition.PRIMITIVE_CLICK
            ),
            VibrationEffect.EFFECT_DOUBLE_CLICK
        ) { comp ->
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.9f, 0)
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.55f, 115)
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.65f, 110)
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 1.0f, 130)
        }
    }

    fun playDarkroomExpose() {
        playSample(sExpose, 0.82f)
        vibratePrimitives(
            intArrayOf(VibrationEffect.Composition.PRIMITIVE_QUICK_RISE, VibrationEffect.Composition.PRIMITIVE_CLICK),
            VibrationEffect.EFFECT_HEAVY_CLICK
        ) { comp ->
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_QUICK_RISE, 0.5f, 0)
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.8f, 55)
        }
    }

    fun playDarkroomDone() {
        playSample(sExposeDone, 0.74f)
        vibratePrimitives(
            intArrayOf(VibrationEffect.Composition.PRIMITIVE_CLICK),
            VibrationEffect.EFFECT_DOUBLE_CLICK
        ) { comp ->
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.7f, 0)
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 1.0f, 90)
        }
    }

    /** Real-recorded party-popper burst + paper confetti shimmer + tactile celebration pulse on Ag47+ activation. */
    fun playCelebrationPopper() {
        playSample(sCelebrationPopper, 0.92f)
        val thud = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            VibrationEffect.Composition.PRIMITIVE_THUD
        } else {
            VibrationEffect.Composition.PRIMITIVE_CLICK
        }
        vibratePrimitives(
            intArrayOf(
                VibrationEffect.Composition.PRIMITIVE_CLICK,
                thud,
                VibrationEffect.Composition.PRIMITIVE_TICK
            ),
            VibrationEffect.EFFECT_DOUBLE_CLICK
        ) { comp ->
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 1.0f, 0)
            comp.addPrimitive(thud, 0.78f, 80)
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.45f, 85)
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.52f, 80)
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.34f, 85)
        }
    }

    private val mediaActionSound: MediaActionSound by lazy { MediaActionSound() }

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
        vibratePrimitives(
            intArrayOf(VibrationEffect.Composition.PRIMITIVE_TICK),
            VibrationEffect.EFFECT_TICK
        ) { comp ->
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.38f, 0)
        }
    }

    /**
     * Super-Snap: 6-stop blind zone-focus haptic language (>80ms pulse spacing, >61ms human threshold).
     * - 2.5m (home street default): crisp double-click anchor
     * - ∞ (infinity stop): solid low-frequency thud
     * - other stops: single calibrated mechanical tick
     */
    fun playSuperSnapFocusStep(stop: SuperSnapFocusStop) {
        when (stop) {
            SuperSnapFocusStop.M2_5 -> {
                vibratePrimitives(
                    intArrayOf(VibrationEffect.Composition.PRIMITIVE_CLICK),
                    VibrationEffect.EFFECT_DOUBLE_CLICK
                ) { comp ->
                    comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.72f, 0)
                    comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.92f, 85)
                }
            }
            SuperSnapFocusStop.INF -> {
                val thud = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    VibrationEffect.Composition.PRIMITIVE_THUD
                } else {
                    VibrationEffect.Composition.PRIMITIVE_LOW_TICK
                }
                vibratePrimitives(
                    intArrayOf(thud),
                    VibrationEffect.EFFECT_HEAVY_CLICK
                ) { comp ->
                    comp.addPrimitive(thud, 0.95f, 0)
                }
            }
            else -> {
                vibratePrimitives(
                    intArrayOf(VibrationEffect.Composition.PRIMITIVE_TICK),
                    VibrationEffect.EFFECT_TICK
                ) { comp ->
                    comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.65f, 0)
                }
            }
        }
    }

    /** Super-Snap Stage 1 (t=0ms): crisp front-curtain trigger; plays statutory shutter click in JP/KR regions. */
    fun playSuperSnapFrontCurtain() {
        if (mustPlaySystemShutterSound()) {
            runCatching { mediaActionSound.play(MediaActionSound.SHUTTER_CLICK) }
        } else {
            playSample(sShutter, 0.62f, microPitchVariance = true)
        }
        vibratePrimitives(
            intArrayOf(VibrationEffect.Composition.PRIMITIVE_CLICK),
            VibrationEffect.EFFECT_CLICK
        ) { comp ->
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.92f, 0)
        }
    }

    /** Super-Snap Stage 2 (~85ms post-write): closed-loop disk confirmation pulse. */
    fun playSuperSnapDiskConfirm() {
        val low = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            VibrationEffect.Composition.PRIMITIVE_THUD
        } else {
            VibrationEffect.Composition.PRIMITIVE_LOW_TICK
        }
        vibratePrimitives(
            intArrayOf(low),
            VibrationEffect.EFFECT_TICK
        ) { comp ->
            comp.addPrimitive(low, 0.55f, 0)
        }
    }

    /** Super-Snap motion-blur warning (<1/60s): 3-pulse dull cadence (85ms spacing, <=3 primitives). */
    fun playSuperSnapBlurWarning() {
        val low = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            VibrationEffect.Composition.PRIMITIVE_THUD
        } else {
            VibrationEffect.Composition.PRIMITIVE_LOW_TICK
        }
        vibratePrimitives(
            intArrayOf(low),
            VibrationEffect.EFFECT_HEAVY_CLICK
        ) { comp ->
            comp.addPrimitive(low, 0.72f, 0)
            comp.addPrimitive(low, 0.62f, 85)
            comp.addPrimitive(low, 0.52f, 85)
        }
    }

    /** Super-Snap film roll rewind into canister (3 decaying primitives + mechanical stop). */
    fun playSuperSnapRollRewind() {
        playSample(sFilmLoad, 0.76f)
        val thud = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            VibrationEffect.Composition.PRIMITIVE_THUD
        } else {
            VibrationEffect.Composition.PRIMITIVE_LOW_TICK
        }
        vibratePrimitives(
            intArrayOf(VibrationEffect.Composition.PRIMITIVE_TICK, thud),
            VibrationEffect.EFFECT_DOUBLE_CLICK
        ) { comp ->
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.65f, 0)
            comp.addPrimitive(VibrationEffect.Composition.PRIMITIVE_TICK, 0.45f, 90)
            comp.addPrimitive(thud, 0.95f, 95)
        }
    }

    fun release() {
        runCatching { soundPool.release() }
        runCatching { mediaActionSound.release() }
    }

    companion object {
        private const val PREFS_NAME = "plata_audio_haptics_prefs"
        private const val KEY_SOUND = "sound_enabled_v1"
        private const val KEY_HAPTICS = "haptics_enabled_v1"
    }
}
