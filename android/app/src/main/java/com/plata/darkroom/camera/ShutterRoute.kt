package com.plata.darkroom.camera

/** A press can only finish in the camera mode where it began. */
internal enum class ShutterRoute {
    BLOCKED, STANDARD, QUICK, SUPER;

    companion object {
        fun resolve(
            resumed: Boolean, cameraVisible: Boolean, covered: Boolean,
            superSnap: Boolean, quickSnap: Boolean, cameraMenuOpen: Boolean
        ): ShutterRoute = when {
            !resumed || !cameraVisible || covered -> BLOCKED
            superSnap -> SUPER
            quickSnap -> QUICK
            cameraMenuOpen -> BLOCKED
            else -> STANDARD
        }
    }
}

internal class VolumeShutterPresses {
    private val down = mutableMapOf<Int, ShutterRoute>()

    fun begin(key: Int, route: ShutterRoute, repeat: Boolean): Boolean {
        if (repeat) return key in down
        down.remove(key)
        if (route == ShutterRoute.BLOCKED) return false
        down[key] = route
        return true
    }

    fun release(key: Int, route: ShutterRoute, cancelled: Boolean): Boolean {
        val original = down.remove(key) ?: return false
        return !cancelled && original == route
    }

    fun clear() = down.clear()
}

/** For a single UP dispatch only. Compose still decides whether a click was accepted. */
internal class CameraKeyRelease {
    private var held = false

    fun record(down: Long, up: Long, threshold: Long) {
        held = up >= down && up - down >= threshold
    }

    fun takeLong(): Boolean = held.also { clear() }

    fun clear() {
        held = false
    }
}
