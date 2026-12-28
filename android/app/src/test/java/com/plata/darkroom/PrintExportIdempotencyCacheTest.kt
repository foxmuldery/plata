package com.plata.darkroom

import com.plata.darkroom.model.PrintExportIdempotencyCache
import com.plata.darkroom.model.PrintExportSignatureBuilder
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PrintExportIdempotencyCacheTest {
    @Test fun distinctFloatsAndFieldBoundaries() {
        fun sign(seed: Float, gain: Float, crop: String, plaque: String) =
            PrintExportSignatureBuilder.build("N", "S", "F", "4:5", "full", seed, gain, false, "p", crop, plaque)
        val original = sign(1f, 2f, "a|b", "c")
        assertNotEquals(original, sign(Math.nextUp(1f), 2f, "a|b", "c"))
        assertNotEquals(original, sign(1f, Math.nextUp(2f), "a|b", "c"))
        assertNotEquals(original, sign(1f, 2f, "a", "b|c"))
        assertEquals(original, sign(1f, 2f, "a|b", "c"))
    }


    @Test
    fun optionA_reuseAfterExposeAndShareAvoidsDuplicateSave() {
        val cache = PrintExportIdempotencyCache<String>()
        val sig = PrintExportSignatureBuilder.build(
            negativeIdentity = "neg-001:4000x3000",
            recipeId = "street_400",
            filterCode = "OFF",
            aspectCode = "RATIO_4_5",
            presetCode = "SOCIAL_1440",
            grainSeed = 123.456f,
            maxAutoGain = 1.5f,
            useSpectralLUT = true,
            paramsDescriptor = "ev=0.0,mat=MUSEUM_MAT",
            cropDescriptor = "aspect=ORIGINAL,rot=0",
            plaqueDescriptor = "info=true,brand=true"
        )

        // Fresh state: share misses cache and triggers expose + save
        assertNull(cache.reusableForShare(sig))
        assertTrue(cache.shouldSaveToGallery(sig))

        // After exposeSave commits to gallery, share hits in 0ms with zero duplicate save
        cache.recordExport(sig, "Ag47_STREET_400_v1.jpg", didSaveToGallery = true)
        assertEquals("Ag47_STREET_400_v1.jpg", cache.reusableForShare(sig))
        assertFalse(cache.shouldSaveToGallery(sig))

        // Repeated share taps continue reusing the same cached print
        assertEquals("Ag47_STREET_400_v1.jpg", cache.reusableForShare(sig))
    }

    @Test
    fun optionA_anyParameterOrNegativeChangeInvalidatesSignature() {
        val cache = PrintExportIdempotencyCache<String>()
        val baseSig = PrintExportSignatureBuilder.build(
            negativeIdentity = "neg-001:4000x3000",
            recipeId = "street_400",
            filterCode = "OFF",
            aspectCode = "RATIO_4_5",
            presetCode = "SOCIAL_1440",
            grainSeed = 42.0f,
            maxAutoGain = 1.5f,
            useSpectralLUT = true,
            paramsDescriptor = "ev=0.0,mat=MUSEUM_MAT",
            cropDescriptor = "aspect=ORIGINAL",
            plaqueDescriptor = "info=true"
        )
        cache.recordExport(baseSig, "print_base.jpg", didSaveToGallery = true)

        val mutatedSigs = listOf(
            PrintExportSignatureBuilder.build(
                negativeIdentity = "neg-002:4000x3000",
                recipeId = "street_400",
                filterCode = "OFF",
                aspectCode = "RATIO_4_5",
                presetCode = "SOCIAL_1440",
                grainSeed = 42.0f,
                maxAutoGain = 1.5f,
                useSpectralLUT = true,
                paramsDescriptor = "ev=0.0,mat=MUSEUM_MAT",
                cropDescriptor = "aspect=ORIGINAL",
                plaqueDescriptor = "info=true"
            ),
            PrintExportSignatureBuilder.build(
                negativeIdentity = "neg-001:4000x3000",
                recipeId = "street_400",
                filterCode = "R25",
                aspectCode = "RATIO_4_5",
                presetCode = "SOCIAL_1440",
                grainSeed = 42.0f,
                maxAutoGain = 1.5f,
                useSpectralLUT = true,
                paramsDescriptor = "ev=0.0,mat=MUSEUM_MAT",
                cropDescriptor = "aspect=ORIGINAL",
                plaqueDescriptor = "info=true"
            ),
            PrintExportSignatureBuilder.build(
                negativeIdentity = "neg-001:4000x3000",
                recipeId = "street_400",
                filterCode = "OFF",
                aspectCode = "RATIO_4_5",
                presetCode = "ARCHIVE_FULL",
                grainSeed = 42.0f,
                maxAutoGain = 1.5f,
                useSpectralLUT = true,
                paramsDescriptor = "ev=0.0,mat=MUSEUM_MAT",
                cropDescriptor = "aspect=ORIGINAL",
                plaqueDescriptor = "info=true"
            ),
            PrintExportSignatureBuilder.build(
                negativeIdentity = "neg-001:4000x3000",
                recipeId = "street_400",
                filterCode = "OFF",
                aspectCode = "RATIO_4_5",
                presetCode = "SOCIAL_1440",
                grainSeed = 42.0f,
                maxAutoGain = 1.5f,
                useSpectralLUT = true,
                paramsDescriptor = "ev=0.0,mat=FULL_BLEED",
                cropDescriptor = "aspect=ORIGINAL",
                plaqueDescriptor = "info=true"
            )
        )

        for (mutated in mutatedSigs) {
            assertNotEquals(baseSig, mutated)
            assertNull(cache.reusableForShare(mutated))
            assertTrue(cache.shouldSaveToGallery(mutated))
        }
    }

    @Test
    fun optionA_permissionFailureAndMissingCacheFileFallBackCleanly() {
        val cache = PrintExportIdempotencyCache<String>()
        val sig = "neg-001|street_400|OFF"

        // MediaStore save skipped during share -> savedToGallery = false must NOT suppress future saves
        cache.recordExport(sig, "temp_share.jpg", didSaveToGallery = false)
        assertNull(cache.reusableForShare(sig))
        assertTrue(cache.shouldSaveToGallery(sig))

        // Saved successfully -> reusable when file exists, falls back if OS evicted cache file
        cache.recordExport(sig, "saved_share.jpg", didSaveToGallery = true)
        assertEquals("saved_share.jpg", cache.reusableForShare(sig) { true })
        assertNull(cache.reusableForShare(sig) { false })

        // Negative switch invalidates cache
        cache.invalidate()
        assertNull(cache.reusableForShare(sig))
        assertTrue(cache.shouldSaveToGallery(sig))
    }

    @Test
    fun optionA_shareOnlyArchive2KReusesWithoutClobberingSavedFullArchive() {
        val cache = PrintExportIdempotencyCache<String>()
        val sigFull = "neg-001|ARCHIVE_FULL"
        val sigShare2k = "neg-001|MOMENTS_2K"

        cache.recordExport(sigFull, "full.jpg", didSaveToGallery = true)
        cache.recordShareOnly(sigShare2k, "share_2k.jpg")

        assertEquals("share_2k.jpg", cache.reusableShareOnly(sigShare2k))
        assertEquals("full.jpg", cache.reusableForShare(sigFull))
        assertNull(cache.reusableShareOnly(sigFull))
        assertNull(cache.reusableForShare(sigShare2k))

        cache.invalidate()
        assertNull(cache.reusableShareOnly(sigShare2k))
        assertNull(cache.reusableForShare(sigFull))
    }
}
