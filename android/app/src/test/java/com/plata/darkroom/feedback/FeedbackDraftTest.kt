package com.plata.darkroom.feedback

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLDecoder
import org.junit.Assert.*
import org.junit.Test

class FeedbackDraftTest {
    @Test fun advancedDiagnosticsReturnsToTheSameFeedbackSession() {
        val host = FeedbackHost()
        host.open(FeedbackOrigin.SETTINGS)
        host.showDiagnostics()
        assertTrue(host.showingDiagnostics)
        host.open(FeedbackOrigin.EXPORT, "export failed")
        assertEquals("export failed", host.reportFailure)
        assertEquals(FeedbackOrigin.SETTINGS, host.origin)
        host.returnToDraft()
        assertFalse(host.showingDiagnostics)
        assertNull(host.reportFailure)
        assertNull(host.error)
        assertEquals(FeedbackOrigin.SETTINGS, host.origin)
        host.close()
        host.open(FeedbackOrigin.PHOTO)
        host.showDiagnostics()
        assertFalse(host.showingDiagnostics)
    }

    @Test fun optOutOmitsMetadataAndPreservesMailBody() {
        val body = "A+B & ?# 中文\nB"
        val draft = FeedbackDraft(Category.IDEA, body, "  ", null)
        assertEquals(mapOf("app_id" to "ag47", "message" to body, "category" to "idea"), draft.fields())
        assertTrue(draft.mailto().startsWith("mailto:hi@hisscraft.com?"))
        assertEquals(body, URLDecoder.decode(draft.mailto().substringAfter("&body="), "UTF-8"))
        assertFalse(draft.mailto().contains("Android"))
    }

    @Test fun boundsAndReply() {
        for (size in listOf(3,4,2000,2001)) {
            val draft = FeedbackDraft(Category.BILLING, "字".repeat(size), "qa+1@example.org",
                mapOf("context" to FeedbackOrigin.LICENSE.tag))
            assertEquals(size in 4..2000, draft.valid)
            assertTrue(draft.mailto().contains("qa%2B1"))
            assertTrue(draft.mailto().contains("license_activation"))
            assertEquals("qa+1@example.org", draft.fields()["reply_email"])
        }
        assertFalse(FeedbackDraft(Category.BUG, "test", "hello\nbcc:a@example.org", null).valid)
    }

    @Test fun relayErrorsAndOfflineNeverLoseDraftOrFollowRedirects() {
        val draft = FeedbackDraft(Category.OTHER,"test message","",null)
        for (status in listOf(204,301,400,429,503,0)) {
            val output = ByteArrayOutputStream()
            var closed = false
            val stub = object : HttpURLConnection(URL(FeedbackDraft.ENDPOINT)) {
                override fun connect() {}
                override fun disconnect() { closed = true }
                override fun usingProxy() = false
                override fun getOutputStream() = output
                override fun getResponseCode(): Int = if (status == 0) throw IOException("offline") else status
                override fun getInputStream() = byteArrayOf().inputStream()
            }
            assertEquals(status == 204, draft.post("{}".toByteArray()) { stub })
            assertEquals("POST", stub.requestMethod)
            assertEquals("application/json", stub.getRequestProperty("Content-Type"))
            assertFalse(stub.instanceFollowRedirects)
            assertTrue(closed)
            assertEquals("{}",output.toString())
            assertEquals("test message",draft.message)
        }
    }
}
