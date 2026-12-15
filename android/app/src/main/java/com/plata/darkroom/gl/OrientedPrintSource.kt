package com.plata.darkroom.gl

import com.plata.darkroom.model.PrintCropTransform

/**
 * A full-size rotated negative shared by the preview and any in-flight export.
 * Keep this reference alive for both consumers. Neither owns the pixels exclusively,
 * so leaving the screen must not recycle them while the export coroutine is reading.
 */
internal class OrientedPrintSource<T : Any>(
    private val original: T,
    private val generation: Int,
    transform: PrintCropTransform,
    orient: (T, Int, Boolean) -> T
) {
    private val turns = transform.normalizedQuarterTurns
    private val flipped = transform.isFlippedHorizontal
    val image = orient(original, turns, flipped)

    fun matching(source: T, generationId: Int, crop: PrintCropTransform): T? =
        image.takeIf {
            source === original && generation == generationId &&
                turns == crop.normalizedQuarterTurns && flipped == crop.isFlippedHorizontal
        }
}
