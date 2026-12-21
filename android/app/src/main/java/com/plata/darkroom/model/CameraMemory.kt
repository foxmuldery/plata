package com.plata.darkroom.model

/** The M presets belong to the camera, independently of the R presets in the darkroom. */
internal data class CameraMemoryPreset(
    val recipeId: String,
    val filter: OpticalColorFilter,
    val aspect: EaselAspectRatio,
    val exposure: Float,
    val focalMm: Int,
    val focus: SnapFocusMode
) {
    init {
        require(recipeId.isNotBlank() && focalMm > 0 && exposure.isFinite())
    }

    companion object {
        val defaults = listOf(
            CameraMemoryPreset("mono_m", OpticalColorFilter.OFF, EaselAspectRatio.RATIO_3_4, 0f, 35, SnapFocusMode.AF),
            CameraMemoryPreset("street_400", OpticalColorFilter.OFF, EaselAspectRatio.RATIO_3_4, 0f, 50, SnapFocusMode.AF),
            CameraMemoryPreset("street_hc", OpticalColorFilter.OFF, EaselAspectRatio.RATIO_3_2, -0.3f, 28, SnapFocusMode.AF)
        )
    }
}

/** Only explicit saves persist. Switching slots keeps the first free-mode settings until reset. */
internal data class CameraMemoryState(
    val slots: List<CameraMemoryPreset>,
    val active: Int? = null,
    val free: CameraMemoryPreset? = null
) {
    fun select(index: Int, current: CameraMemoryPreset): CameraMemoryState {
        require(index in slots.indices)
        return copy(active = index, free = free ?: current)
    }

    fun save(index: Int, current: CameraMemoryPreset): CameraMemoryState =
        select(index, current).copy(slots = slots.toMutableList().also { it[index] = current })

    fun reset() = CameraMemoryState(slots)
}
