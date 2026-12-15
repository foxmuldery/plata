package com.plata.darkroom.gl

import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class StaticBitmapUploadCacheTest {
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
