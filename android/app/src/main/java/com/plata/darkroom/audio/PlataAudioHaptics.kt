package com.plata.darkroom.audio

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import com.plata.darkroom.R

/**
 * Low-latency real-recorded CC0 mechanical foley engine (SoundPool) + precision Android haptics.
 * Respects device silent/vibrate ringer mode and user Sound / Haptics toggles.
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

    private fun playSample(soundId: Int, volume: Float = 0.72f, rate: Float = 1.0f) {
        if (!isSoundEnabled) return
        if (audioManager.ringerMode != AudioManager.RINGER_MODE_NORMAL) return
        runCatching {
            soundPool.play(soundId, volume, volume, 1, 0, rate)
        }
    }

    private fun vibratePredefined(effectId: Int, fallbackMs: Long, fallbackAmp: Int) {
        if (!isHapticsEnabled) return
        runCatching {
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                vm?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            } ?: return

            if (!vibrator.hasVibrator()) return
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                vibrator.vibrate(VibrationEffect.createPredefined(effectId))
            } else {
                vibrator.vibrate(VibrationEffect.createOneShot(fallbackMs, fallbackAmp))
            }
        }
    }

    fun playShutterRelease() {
        playSample(sShutter, 0.88f)
        vibratePredefined(VibrationEffect.EFFECT_HEAVY_CLICK, 22L, 210)
    }

    fun playDetentTick() {
        playSample(sDetent, 0.42f)
        vibratePredefined(VibrationEffect.EFFECT_TICK, 8L, 80)
    }

    fun playVernierZero() {
        playSample(sVernierZero, 0.68f)
        vibratePredefined(VibrationEffect.EFFECT_CLICK, 14L, 150)
    }

    fun playFilterClick() {
        playSample(sFilterClick, 0.62f)
        vibratePredefined(VibrationEffect.EFFECT_CLICK, 12L, 130)
    }

    fun playSwitchSnap() {
        playSample(sSwitchSnap, 0.66f)
        vibratePredefined(VibrationEffect.EFFECT_CLICK, 12L, 145)
    }

    fun playFilmLoad() {
        playSample(sFilmLoad, 0.76f)
        vibratePredefined(VibrationEffect.EFFECT_DOUBLE_CLICK, 18L, 175)
    }

    fun playDarkroomExpose() {
        playSample(sExpose, 0.82f)
        vibratePredefined(VibrationEffect.EFFECT_HEAVY_CLICK, 24L, 200)
    }

    fun playDarkroomDone() {
        playSample(sExposeDone, 0.74f)
        vibratePredefined(VibrationEffect.EFFECT_DOUBLE_CLICK, 16L, 160)
    }

    fun release() {
        runCatching { soundPool.release() }
    }

    companion object {
        private const val PREFS_NAME = "plata_audio_haptics_prefs"
        private const val KEY_SOUND = "sound_enabled_v1"
        private const val KEY_HAPTICS = "haptics_enabled_v1"
    }
}
