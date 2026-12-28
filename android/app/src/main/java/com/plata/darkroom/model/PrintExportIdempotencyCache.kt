package com.plata.darkroom.model

/**
 * Distinguishes explicit Print Room exposure saves from share-triggered expose-first exports.
 */
enum class PrintExportTriggerSource {
    EXPOSE_SAVE,
    SHARE
}

/**
 * Deterministic parameter signature builder uniting Print Room "冲印保存 · EXPOSE" and "分享"
 * so identical darkroom/mat/crop/plaque/preset states share one idempotency cache key.
 */
object PrintExportSignatureBuilder {
    fun build(
        negativeIdentity: String,
        recipeId: String,
        filterCode: String,
        aspectCode: String,
        presetCode: String,
        grainSeed: Float,
        maxAutoGain: Float,
        useSpectralLUT: Boolean,
        paramsDescriptor: String,
        cropDescriptor: String,
        plaqueDescriptor: String
    ): String {
        return listOf(
            negativeIdentity, recipeId, filterCode, aspectCode, presetCode,
            grainSeed.toRawBits().toString(), maxAutoGain.toRawBits().toString(), if (useSpectralLUT) "1" else "0",
            paramsDescriptor, cropDescriptor, plaqueDescriptor
        ).joinToString("") { "${it.length}:$it" }
    }
}

/**
 * Shared idempotency cache uniting Print Room expose/share and Recipe Card save/share flows.
 * - Reuses the cached artifact for share in 0ms iff the signature matches, `savedToGallery == true`,
 *   and `isArtifactValid(artifact)` passes (e.g. cached share file still exists on disk).
 * - Recording an unsaved fallback (e.g. MediaStore failure during share) keeps `savedToGallery == false`
 *   so subsequent attempts still retry gallery archiving once available.
 */
class PrintExportIdempotencyCache<T> {
    var signature: String? = null
        private set
    var artifact: T? = null
        private set
    var savedToGallery: Boolean = false
        private set
    private var shareOnlySignature: String? = null
    private var shareOnlyArtifact: T? = null

    fun reusableForShare(
        currentSignature: String,
        isArtifactValid: (T) -> Boolean = { true }
    ): T? {
        if (!savedToGallery || signature != currentSignature) return null
        val cached = artifact ?: return null
        return if (isArtifactValid(cached)) cached else null
    }

    fun reusableShareOnly(
        currentSignature: String,
        isArtifactValid: (T) -> Boolean = { true }
    ): T? {
        if (shareOnlySignature != currentSignature) return null
        val cached = shareOnlyArtifact ?: return null
        return if (isArtifactValid(cached)) cached else null
    }

    fun shouldSaveToGallery(currentSignature: String): Boolean {
        return !(savedToGallery && signature == currentSignature)
    }

    fun recordExport(newSignature: String, newArtifact: T, didSaveToGallery: Boolean) {
        signature = newSignature
        artifact = newArtifact
        savedToGallery = didSaveToGallery
    }

    fun recordShareOnly(newSignature: String, newArtifact: T) {
        shareOnlySignature = newSignature
        shareOnlyArtifact = newArtifact
    }

    fun invalidate() {
        signature = null
        artifact = null
        savedToGallery = false
        shareOnlySignature = null
        shareOnlyArtifact = null
    }
}
