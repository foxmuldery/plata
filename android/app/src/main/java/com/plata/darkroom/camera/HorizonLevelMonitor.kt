package com.plata.darkroom.camera

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.round

/**
 * Low-pass filtered gyroscope/gravity optical horizon level monitor for Android.
 * Computes tilt relative to the nearest cardinal axis (Portrait / Landscape) and notifies
 * when crossing ±1.0° true level for haptic center detent.
 */
class HorizonLevelMonitor(
    context: Context,
    private val onStateUpdate: (rollDegrees: Float, isLevel: Boolean, isFlatOrInactive: Boolean) -> Unit,
    private val onLevelLockDetent: () -> Unit
) : SensorEventListener {

    private val sensorManager = context.getSystemService(Context.SENSOR_SERVICE) as? SensorManager
    private val sensor: Sensor? =
        sensorManager?.getDefaultSensor(Sensor.TYPE_GRAVITY)
            ?: sensorManager?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)

    private var isRunning = false
    private var filteredDegrees = 0f
    private var wasLevel = false
    private var lastDetentMs = 0L

    fun start() {
        if (isRunning || sensor == null) return
        isRunning = sensorManager?.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI) == true
    }

    fun stop() {
        if (!isRunning) return
        isRunning = false
        sensorManager?.unregisterListener(this)
    }

    override fun onSensorChanged(event: SensorEvent?) {
        if (!isRunning) return
        val values = event?.values ?: return
        if (values.size < 3) return
        val gx = values[0]
        val gy = values[1]
        val gz = values[2]
        if (!gx.isFinite() || !gy.isFinite() || !gz.isFinite()) return
        val norm = kotlin.math.sqrt(gx * gx + gy * gy + gz * gz).coerceAtLeast(1e-4f)
        val nz = gz / norm
        if (abs(nz) > 0.86f) {
            wasLevel = false
            onStateUpdate(0f, false, true)
            return
        }

        // In Android sensor coordinates, gravity points +Y when portrait upright and +X/-X when landscape.
        val rawDeg = (atan2(gx.toDouble(), gy.toDouble()) * 180.0 / Math.PI).toFloat()
        val nearestCardinal = round(rawDeg / 90f) * 90f
        val delta = (rawDeg - nearestCardinal).coerceIn(-35f, 35f)
        filteredDegrees = filteredDegrees * 0.76f + delta * 0.24f

        val nowLevel = abs(filteredDegrees) <= 1.05f
        if (nowLevel && !wasLevel) {
            val now = android.os.SystemClock.elapsedRealtime()
            if (now - lastDetentMs > 650L) {
                lastDetentMs = now
                onLevelLockDetent()
            }
        }
        wasLevel = nowLevel
        onStateUpdate(filteredDegrees, nowLevel, false)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
