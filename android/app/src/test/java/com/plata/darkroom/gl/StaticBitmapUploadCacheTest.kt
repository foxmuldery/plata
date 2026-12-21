package com.plata.darkroom.gl

import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class StaticBitmapUploadCacheTest {
    @Test
    fun blindCaptureRetainsLiveInputAndRepaintsOnEachPeekTransition() {
        val hidden = PreviewInputs(true, "mono", Any(), 1, previewVisible = false)
        assertTrue(hidden.live)
        assertNull(hidden.bitmap)
        assertTrue(hidden.matches(true, "mono", null, 0, previewVisible = false))
        assertFalse(hidden.matches(true, "mono", null, 0, previewVisible = true))
        val peeking = PreviewInputs<Any, String>(true, "mono", null, 0)
        assertFalse(peeking.matches(true, "mono", null, 0, previewVisible = false))
    }

    @Test
    fun staticInputsCompareIdentityGenerationAndRecipe() {
        val first = String(charArrayOf('a'))
        val duplicate = String(charArrayOf('a'))
        val snapshot = PreviewInputs(false, "mono", first, 9)
        assertTrue(snapshot.matches(false, "mono", first, 9))
        assertFalse(snapshot.matches(false, "mono", duplicate, 9))
        assertFalse(snapshot.matches(false, "mono", first, 10))
        assertFalse(snapshot.matches(false, "warm", first, 9))
        assertFalse(snapshot.matches(false, "mono", null, 0))
        assertFalse(snapshot.matches(true, "mono", first, 9))
    }

    @Test
    fun livePreviewNeverPinsThePhotoAndStillDetectsModeAndRecipeChanges() {
        val live = PreviewInputs(true, "mono", Any(), 1)
        assertNull(live.bitmap)
        assertTrue(live.matches(true, "mono", Any(), 2))
        assertFalse(live.matches(true, "selenium", null, 0))
        assertFalse(live.matches(false, "mono", null, 0))
        val blank = PreviewInputs<Any, String>(false, "mono", null, 1)
        assertTrue(blank.matches(false, "mono", null, 0))
        assertFalse(blank.matches(false, "mono", Any(), 0))
    }

    @Test
    fun repeatedSameBitmapGenerationAndTargetSizeSkipsUpload() {
        val cache = StaticBitmapUploadCache<Any>()
        val bitmap = Any()

        assertTrue(cache.needsUpload(bitmap, generationId = 4, width = 800, height = 600))
        cache.recordUpload(bitmap, generationId = 4, width = 800, height = 600)

        assertFalse(cache.needsUpload(bitmap, generationId = 4, width = 800, height = 600))
    }

    @Test
    fun generationAndTargetDimensionChangesInvalidateHit() {
        val cache = StaticBitmapUploadCache<Any>()
        val bitmap = Any()
        cache.recordUpload(bitmap, generationId = 4, width = 800, height = 600)

        assertTrue(cache.needsUpload(bitmap, generationId = 5, width = 800, height = 600))
        assertTrue(cache.needsUpload(bitmap, generationId = 4, width = 1024, height = 600))
    }

    @Test
    fun switchingAToBToAUploadsEachTextureContentInOrder() {
        val cache = StaticBitmapUploadCache<Any>()
        val bitmapA = Any()
        val bitmapB = Any()
        cache.recordUpload(bitmapA, generationId = 1, width = 640, height = 480)

        assertTrue(cache.needsUpload(bitmapB, generationId = 1, width = 640, height = 480))
        cache.recordUpload(bitmapB, generationId = 1, width = 640, height = 480)
        assertTrue(cache.needsUpload(bitmapA, generationId = 1, width = 640, height = 480))
        cache.recordUpload(bitmapA, generationId = 1, width = 640, height = 480)
        assertFalse(cache.needsUpload(bitmapA, generationId = 1, width = 640, height = 480))
    }

    @Test
    fun contextRecreationReturnsPreviousSourceAndInvalidatesTextureHit() {
        val cache = StaticBitmapUploadCache<Any>()
        val bitmap = Any()
        cache.recordUpload(bitmap, generationId = 2, width = 1200, height = 900)

        assertSame(bitmap, cache.onContextCreated())
        assertTrue(cache.needsUpload(bitmap, generationId = 2, width = 1200, height = 900))
    }

    @Test
    fun releaseClearsWeakIdentityAndMetadata() {
        val cache = StaticBitmapUploadCache<Any>()
        val bitmap = Any()
        cache.recordUpload(bitmap, generationId = 2, width = 1200, height = 900)

        cache.clear()

        assertTrue(cache.needsUpload(bitmap, generationId = 2, width = 1200, height = 900))
        assertNull(cache.onContextCreated())
    }
}
