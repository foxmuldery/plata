package com.plata.darkroom.camera

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ShutterRouteTest {
    @Test
    fun delayedDeliveryUsesEventTimesAndRespectsSystemHoldDuration() {
        val release = CameraKeyRelease()
        release.record(1106602, 1107661, 400)
        assertTrue(release.takeLong())
        assertFalse(release.takeLong())
        release.record(1106602, 1107661, 1500)
        assertFalse(release.takeLong())
        release.record(10, 409, 400)
        assertFalse(release.takeLong())
        release.record(10, 410, 400)
        assertTrue(release.takeLong())
    }

    @Test
    fun cancelledOrInvalidReleaseDoesNotAffectTheNextAction() {
        val release = CameraKeyRelease()
        release.record(40, 800, 400)
        release.clear()
        assertFalse(release.takeLong())
        release.record(900, 300, 400)
        assertFalse(release.takeLong())
        release.record(1100, 1180, 400)
        assertFalse(release.takeLong())
    }

    @Test
    fun backgroundSheetsAndMenusNeverFireThroughAnOverlay() {
        for (mask in 0..63) {
            val expected = when {
                mask and 7 != 3 -> ShutterRoute.BLOCKED
                mask and 8 != 0 -> ShutterRoute.SUPER
                mask and 16 != 0 -> ShutterRoute.QUICK
                mask and 32 != 0 -> ShutterRoute.BLOCKED
                else -> ShutterRoute.STANDARD
            }
            assertEquals("state $mask", expected, ShutterRoute.resolve(
                resumed = mask and 1 != 0, cameraVisible = mask and 2 != 0,
                covered = mask and 4 != 0, superSnap = mask and 8 != 0,
                quickSnap = mask and 16 != 0, cameraMenuOpen = mask and 32 != 0
            ))
        }
    }

    @Test
    fun repeatsAndDuplicateReleasesProduceAtMostOnePhoto() {
        val keys = VolumeShutterPresses()
        assertFalse(keys.begin(24, ShutterRoute.BLOCKED, false))
        assertFalse(keys.begin(24, ShutterRoute.QUICK, true))
        assertFalse(keys.release(24, ShutterRoute.QUICK, false))
        assertTrue(keys.begin(24, ShutterRoute.QUICK, false))
        repeat(30) { assertTrue(keys.begin(24, ShutterRoute.QUICK, true)) }
        assertTrue(keys.release(24, ShutterRoute.QUICK, false))
        assertFalse(keys.release(24, ShutterRoute.QUICK, false))
    }

    @Test
    fun cancelledInterruptedAndTransferredPressesAreIgnored() {
        val keys = VolumeShutterPresses()
        for (initial in ShutterRoute.entries) for (final in ShutterRoute.entries) {
            keys.begin(25, initial, false)
            assertEquals(initial != ShutterRoute.BLOCKED && initial == final, keys.release(25, final, false))
            keys.begin(25, initial, false)
            assertFalse(keys.release(25, final, true))
            keys.begin(25, initial, false)
            keys.clear()
            assertFalse(keys.release(25, final, false))
        }
    }
}
