package com.plata.darkroom

import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit

/** Resolve only at network time. A country hint can reorder trusted mirrors but never supply one. */
internal enum class HkRoute {
    OFF, FIRST, BACKUP;

    fun order(hk: String, original: List<String>): List<String> = when (this) {
        OFF -> original
        FIRST -> (listOf(hk) + original).distinct()
        BACKUP -> (original.take(1) + hk + original.drop(1)).distinct()
    }

    companion object {
        private data class Hint(val route: HkRoute, val until: Long)
        @Volatile private var hint: Hint? = null

        fun current(enabled: Boolean, country: String?): HkRoute = when {
            !enabled -> OFF
            country == "CN" || country == null -> FIRST
            else -> BACKUP
        }

        fun country(trace: String): String? = trace.lineSequence()
            .firstOrNull { it.matches(Regex("loc=[A-Z]{2}")) }?.substringAfter('=')
            ?.takeUnless { it == "XX" }

        // If the international probe fails, try HK before the international source.
        fun forRequest(): HkRoute {
            if (!BuildConfig.HISSCRAFT_HK) return OFF
            hint?.let { if (System.nanoTime() < it.until) return it.route }
            val code = runCatching {
                val c = URL("https://license.hisscraft.com/cdn-cgi/trace").openConnection() as HttpURLConnection
                try {
                    c.connectTimeout = 1200
                    c.readTimeout = 1200
                    c.instanceFollowRedirects = false
                    c.useCaches = false
                    if (c.responseCode != 200) null else c.inputStream.bufferedReader().use { input ->
                        val buf = CharArray(2048)
                        var size = 0
                        while (size < buf.size) {
                            val count = input.read(buf, size, buf.size - size)
                            if (count < 0) break
                            size += count
                        }
                        country(String(buf, 0, size))
                    }
                } finally { c.disconnect() }
            }.getOrNull()
            val route = current(true, code)
            hint = Hint(route, System.nanoTime() + TimeUnit.SECONDS.toNanos(if (code == null) 20L else 120L))
            return route
        }
    }
}
