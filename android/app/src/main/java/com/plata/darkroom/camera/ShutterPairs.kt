package com.plata.darkroom.camera

/** Called under the controller's capture lock. JPEG and metadata can arrive in either order. */
internal class ShutterPairs<T : Any>(private val limit: Int, private val deliver: (T, ByteArray) -> Unit) {
    private val requests = linkedMapOf<T, Long?>()
    private val images = linkedMapOf<Long, ByteArray>()

    fun reserve(shot: T): Boolean {
        if (requests.size >= limit || shot in requests) return false
        requests[shot] = null
        return true
    }

    fun started(shot: T, timestamp: Long) {
        if (shot !in requests || requests[shot] != null) return
        requests[shot] = timestamp
        images.remove(timestamp)?.let { finish(shot, it) }
    }

    fun image(timestamp: Long, bytes: ByteArray) {
        if (requests.isEmpty()) return
        val shot = requests.entries.firstOrNull { it.value == timestamp }?.key
        if (shot != null) return finish(shot, bytes)
        images[timestamp] = bytes
        if (images.size > limit) images.remove(images.keys.first())
    }

    private fun finish(shot: T, bytes: ByteArray) {
        cancel(shot)
        deliver(shot, bytes)
    }

    fun cancel(shot: T): Boolean {
        if (shot !in requests) return false
        requests.remove(shot)?.let { images.remove(it) }
        if (requests.isEmpty()) images.clear()
        return true
    }

    fun reset(): List<T> = requests.keys.toList().also {
        requests.clear()
        images.clear()
    }
}
