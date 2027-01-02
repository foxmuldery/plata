package com.plata.darkroom.feedback

import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import org.json.JSONObject

internal enum class FeedbackOrigin(val tag: String) {
    SETTINGS("settings"), EXPORT("export"), PHOTO("photo_write"), CAPTURE("capture_save"),
    RECIPE("recipe_card"), CONTACT("contact_sheet"), LICENSE("license_activation")
}

internal enum class Category(val code: String, val label: String) {
    BUG("bug", "遇到问题"), IDEA("idea", "功能建议"), BILLING("billing", "购买与授权"), OTHER("other", "其他留言")
}

internal class FeedbackDraft(
    private val category: Category, text: String, email: String, private val diagnostics: Map<String, String>?
) {
    companion object {
        const val ADDRESS = "hi@hisscraft.com"
        const val ENDPOINT = "https://license.hisscraft.com/api/v1/feedback"
        private val emailPattern = Regex("""[^\s@<>()\[\]\\,;:"]+@[^\s@<>()\[\]\\,;:"]+\.[^\s@<>()\[\]\\,;:"]{2,}""")
    }

    val message = text.trim()
    private val reply = email.trim()
    val validEmail = reply.isEmpty() || (reply.length <= 254 && emailPattern.matches(reply))
    val valid = message.length in 4..2000 && validEmail

    fun fields(): Map<String, Any> = buildMap {
        put("app_id", "ag47")
        put("category", category.code)
        put("message", message)
        if (reply.isNotEmpty()) put("reply_email", reply)
        if (diagnostics != null) put("diagnostics", diagnostics)
    }

    fun mailto(): String {
        fun encode(value: String) = URLEncoder.encode(value, "UTF-8").replace("+", "%20")
        val parts = mutableListOf(message)
        if (reply.isNotEmpty()) parts.add("Reply: $reply")
        if (diagnostics != null) parts.add(diagnostics.values.joinToString(" · "))
        return "mailto:$ADDRESS?subject=" + encode("[Ag47] " + category.code) +
            "&body=" + encode(parts.joinToString("\n\n"))
    }

    // Blocking, called on Dispatchers.IO. No redirects, cookies, retry queue or payload logging.
    fun submit(): Boolean {
        if (!valid) return false
        return try {
            post(JSONObject(fields()).toString().toByteArray()) {
                URL(ENDPOINT).openConnection() as HttpURLConnection
            }
        } catch (_: Exception) { false }
    }

    internal fun post(bytes: ByteArray, open: () -> HttpURLConnection): Boolean {
        val connection = try { open() } catch (_: java.io.IOException) { return false }
        try {
            connection.apply {
                instanceFollowRedirects = false
                useCaches = false
                connectTimeout = 10000
                readTimeout = 12000
                requestMethod = "POST"
                setRequestProperty("User-Agent", "Ag47")
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setFixedLengthStreamingMode(bytes.size)
            }
            connection.outputStream.use { it.write(bytes) }
            if (connection.responseCode !in 200..299) return false
            val response = connection.inputStream.bufferedReader().use { it.readText() }
            if (response.isEmpty()) return true
            val receipt = JSONObject(response)
            return receipt.optBoolean("ok") && receipt.optBoolean("forwarded", true)
        } catch (_: java.io.IOException) {
            return false
        } finally { connection.disconnect() }
    }
}
