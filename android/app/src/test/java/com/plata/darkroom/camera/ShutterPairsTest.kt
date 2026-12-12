package com.plata.darkroom.camera

import org.junit.Assert.*
import org.junit.Test

class ShutterPairsTest {
    private val delivered = mutableListOf<String>()
    private val queue = ShutterPairs<String>(2) { tag, bytes -> delivered.add(tag + bytes.single()) }

    @Test fun outOfOrderAndDuplicateCallbacks() {
        assertTrue(queue.reserve("A"))
        assertTrue(queue.reserve("B"))
        assertFalse(queue.reserve("C"))
        queue.image(200, byteArrayOf(2))
        queue.started("A", 100)
        queue.started("B", 200)
        queue.started("B", 200)
        queue.image(100, byteArrayOf(1))
        queue.image(100, byteArrayOf(1))
        assertEquals(listOf("B2", "A1"), delivered)
    }

    @Test fun timeoutAndSessionReplacementCannotStealNextFrame() {
        queue.reserve("A")
        queue.started("A", 100)
        assertTrue(queue.cancel("A"))
        queue.reserve("B")
        queue.image(100, byteArrayOf(1))
        assertEquals(listOf("B"), queue.reset())
        queue.reserve("C")
        queue.started("C", 100)
        assertTrue(delivered.isEmpty())
        queue.image(100, byteArrayOf(3))
        assertEquals(listOf("C3"), delivered)
    }
}
