package com.plata.darkroom.data

import android.content.Context
import com.plata.darkroom.model.BuiltInFilms
import com.plata.darkroom.model.CameraFlashMode
import com.plata.darkroom.model.CameraMemoryPreset
import com.plata.darkroom.model.CaptureSourceMode
import com.plata.darkroom.model.DarkroomChemistryMode
import com.plata.darkroom.model.DarkroomMemorySlot
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.EaselAspectRatio
import com.plata.darkroom.model.FilmRecipe
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PaperTone
import com.plata.darkroom.model.PrintMatStyle
import com.plata.darkroom.model.SnapFocusMode
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

class RecipeRepository(private val context: Context) {

    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun loadAllRecipes(): List<FilmRecipe> {
        val overrides = loadCalibrationOverrides()
        val resolvedBuiltIns = BuiltInFilms.ALL.map { overrides[it.id] ?: it }
        return resolvedBuiltIns + loadCustomRecipes()
    }

    fun isSpectralEngineEnabled(): Boolean =
        prefs.getBoolean(KEY_SPECTRAL_81WL, true)

    fun setSpectralEngineEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_SPECTRAL_81WL, enabled).apply()
    }

    fun hasCalibrationOverrides(): Boolean = loadCalibrationOverrides().isNotEmpty()

    fun loadCalibrationOverrides(): Map<String, FilmRecipe> {
        val raw = prefs.getString(KEY_PRO_CALIBRATIONS, null) ?: return emptyMap()
        return try {
            val root = JSONObject(raw)
            val map = mutableMapOf<String, FilmRecipe>()
            for (base in BuiltInFilms.ALL) {
                val obj = root.optJSONObject(base.id) ?: continue
                map[base.id] = parseCalibratedRecipe(base, obj)
            }
            map
        } catch (_: Exception) {
            emptyMap()
        }
    }

    fun saveBuiltInCalibration(recipe: FilmRecipe) {
        if (BuiltInFilms.ALL.none { it.id == recipe.id }) return
        val map = loadCalibrationOverrides().toMutableMap()
        map[recipe.id] = recipe
        persistCalibrationOverrides(map)
    }

    fun resetBuiltInCalibration(stockId: String) {
        val map = loadCalibrationOverrides().toMutableMap()
        map.remove(stockId)
        persistCalibrationOverrides(map)
    }

    fun resetAllCalibrations() {
        prefs.edit().remove(KEY_PRO_CALIBRATIONS).apply()
    }

    /** Exports cross-platform JSON identical to iOS StockCalibrationPack schema. */
    fun exportCalibrationJson(appVersion: String, notes: String = ""): String {
        val overrides = loadCalibrationOverrides()
        val stocksObj = JSONObject()
        for (base in BuiltInFilms.ALL) {
            val r = overrides[base.id] ?: base
            stocksObj.put(base.id, recipeToCalibrationJson(r))
        }
        val sdf = java.text.SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", java.util.Locale.US).apply {
            timeZone = java.util.TimeZone.getTimeZone("UTC")
        }
        return JSONObject().apply {
            put("schemaVersion", 1)
            put("appVersion", appVersion)
            put("exportedAtISO8601", sdf.format(java.util.Date()))
            put("notes", notes.ifBlank { "Ag47 Pro Photographer Sensitometric Calibration Profile" })
            put("stocks", stocksObj)
        }.toString(2)
    }

    fun importCalibrationJson(jsonText: String): Int {
        val root = JSONObject(jsonText)
        val stocksObj = root.getJSONObject("stocks")
        val map = loadCalibrationOverrides().toMutableMap()
        var count = 0
        for (base in BuiltInFilms.ALL) {
            val obj = stocksObj.optJSONObject(base.id) ?: continue
            map[base.id] = parseCalibratedRecipe(base, obj)
            count++
        }
        require(count > 0) { "未在 JSON 中找到有效的 Ag47 胶卷校准条目" }
        persistCalibrationOverrides(map)
        return count
    }

    private fun parseCalibratedRecipe(base: FilmRecipe, obj: JSONObject): FilmRecipe {
        val toneStr = obj.optString("toning", obj.optString("paperTone", base.paperTone.name)).uppercase()
        val tone = runCatching { PaperTone.valueOf(toneStr) }.getOrDefault(base.paperTone)
        return base.copy(
            filmWeightR = obj.optDouble("filmWeightR", base.filmWeightR.toDouble()).toFloat(),
            filmWeightG = obj.optDouble("filmWeightG", base.filmWeightG.toDouble()).toFloat(),
            filmWeightB = obj.optDouble("filmWeightB", base.filmWeightB.toDouble()).toFloat(),
            blackFloor = obj.optDouble("blackFloor", base.blackFloor.toDouble()).toFloat(),
            whiteCeil = obj.optDouble("whiteCeil", base.whiteCeil.toDouble()).toFloat(),
            pivotEV = obj.optDouble("pivotEV", base.pivotEV.toDouble()).toFloat(),
            baseContrast = obj.optDouble("baseContrast", base.baseContrast.toDouble()).toFloat(),
            nu = obj.optDouble("nu", base.nu.toDouble()).toFloat(),
            eps = obj.optDouble("eps", base.eps.toDouble()).toFloat(),
            filmSoftness = obj.optDouble("filmSoftness", base.filmSoftness.toDouble()).toFloat(),
            callierQ = obj.optDouble("callierQ", base.callierQ.toDouble()).toFloat(),
            acutanceAmount = obj.optDouble("acutanceAmount", base.acutanceAmount.toDouble()).toFloat(),
            acutanceRadius = obj.optDouble("acutanceRadius", base.acutanceRadius.toDouble()).toFloat(),
            halationThresh = obj.optDouble("halationThresh", base.halationThresh.toDouble()).toFloat(),
            halationGlow = obj.optDouble("halationGlow", base.halationGlow.toDouble()).toFloat(),
            halationRadiusFrac = obj.optDouble("halationRadiusFrac", base.halationRadiusFrac.toDouble()).toFloat(),
            grainStrength = obj.optDouble("grainStrength", base.grainStrength.toDouble()).toFloat(),
            grainSize = obj.optDouble("grainSize", base.grainSize.toDouble()).toFloat(),
            grainClumpMix = obj.optDouble("grainClumpMix", base.grainClumpMix.toDouble()).toFloat(),
            grainShadowFloor = obj.optDouble("grainShadowFloor", base.grainShadowFloor.toDouble()).toFloat(),
            grainMorphology = obj.optDouble("grainMorphology", base.grainMorphology.toDouble()).toFloat(),
            spectralProfileIndex = obj.optInt("spectralProfileIndex", base.spectralProfileIndex).let { if (it < 0) base.spectralProfileIndex else it },
            paperTone = tone
        )
    }

    private fun recipeToCalibrationJson(r: FilmRecipe): JSONObject = JSONObject().apply {
        put("filmWeightR", r.filmWeightR.toDouble())
        put("filmWeightG", r.filmWeightG.toDouble())
        put("filmWeightB", r.filmWeightB.toDouble())
        put("blackFloor", r.blackFloor.toDouble())
        put("whiteCeil", r.whiteCeil.toDouble())
        put("pivotEV", r.pivotEV.toDouble())
        put("baseContrast", r.baseContrast.toDouble())
        put("nu", r.nu.toDouble())
        put("eps", r.eps.toDouble())
        put("filmSoftness", r.filmSoftness.toDouble())
        put("callierQ", r.callierQ.toDouble())
        put("acutanceAmount", r.acutanceAmount.toDouble())
        put("acutanceRadius", r.acutanceRadius.toDouble())
        put("halationThresh", r.halationThresh.toDouble())
        put("halationGlow", r.halationGlow.toDouble())
        put("halationRadiusFrac", r.halationRadiusFrac.toDouble())
        put("grainStrength", r.grainStrength.toDouble())
        put("grainSize", r.grainSize.toDouble())
        put("grainClumpMix", r.grainClumpMix.toDouble())
        put("grainShadowFloor", r.grainShadowFloor.toDouble())
        put("grainMorphology", r.grainMorphology.toDouble())
        put("spectralProfileIndex", r.spectralProfileIndex)
        put("toning", r.paperTone.code)
        put("highlights", 0.0)
        put("shadows", 0.0)
        put("grade", 0.0)
        put("grain", 0.0)
        put("defaultFilter", "OFF")
        put("addDarkroomBorder", false)
    }

    private fun persistCalibrationOverrides(map: Map<String, FilmRecipe>) {
        val root = JSONObject()
        map.forEach { (id, recipe) -> root.put(id, recipeToCalibrationJson(recipe)) }
        prefs.edit().putString(KEY_PRO_CALIBRATIONS, root.toString()).apply()
    }

    fun loadSelectedRecipeId(): String {
        val raw = prefs.getString(KEY_SELECTED_RECIPE, BuiltInFilms.STREET_400.id) ?: BuiltInFilms.STREET_400.id
        if (raw.startsWith("custom_")) return BuiltInFilms.STREET_400.id
        return BuiltInFilms.migratedActiveStockId(raw)
    }

    fun saveSelectedRecipeId(id: String) {
        prefs.edit().putString(KEY_SELECTED_RECIPE, id).apply()
    }

    fun loadFlashMode(): CameraFlashMode {
        val name = prefs.getString(KEY_FLASH_MODE, CameraFlashMode.AUTO.name) ?: CameraFlashMode.AUTO.name
        return runCatching { CameraFlashMode.valueOf(name) }.getOrDefault(CameraFlashMode.AUTO)
    }

    fun saveFlashMode(mode: CameraFlashMode) {
        prefs.edit().putString(KEY_FLASH_MODE, mode.name).apply()
    }

    fun isOrthoSoftProtectionEnabled(): Boolean =
        prefs.getBoolean(KEY_ORTHO_SOFT_PROTECTION, true)

    fun setOrthoSoftProtectionEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_ORTHO_SOFT_PROTECTION, enabled).apply()
    }

    fun loadCaptureSourceMode(): CaptureSourceMode {
        val raw = prefs.getString(KEY_CAPTURE_SOURCE_MODE, CaptureSourceMode.AUTO_RAW.name)
            ?: CaptureSourceMode.AUTO_RAW.name
        return runCatching { CaptureSourceMode.valueOf(raw) }.getOrDefault(CaptureSourceMode.AUTO_RAW)
    }

    fun saveCaptureSourceMode(mode: CaptureSourceMode) {
        prefs.edit().putString(KEY_CAPTURE_SOURCE_MODE, mode.name).apply()
    }

    fun isSaveRawDngEnabled(): Boolean =
        prefs.getBoolean(KEY_SAVE_RAW_DNG, true)

    fun setSaveRawDngEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_SAVE_RAW_DNG, enabled).apply()
    }

    fun loadScreenOrientationMode(): com.plata.darkroom.model.ScreenOrientationMode {
        val defaultMode = if (context.resources.configuration.smallestScreenWidthDp >= 600) {
            com.plata.darkroom.model.ScreenOrientationMode.AUTO
        } else {
            com.plata.darkroom.model.ScreenOrientationMode.STANDARD
        }
        val raw = prefs.getString(KEY_SCREEN_ORIENTATION, null) ?: return defaultMode
        if (raw == "LANDSCAPE") {
            return com.plata.darkroom.model.ScreenOrientationMode.AUTO
        }
        return runCatching { com.plata.darkroom.model.ScreenOrientationMode.valueOf(raw) }
            .getOrDefault(defaultMode)
    }

    fun saveScreenOrientationMode(mode: com.plata.darkroom.model.ScreenOrientationMode) {
        prefs.edit().putString(KEY_SCREEN_ORIENTATION, mode.name).apply()
    }

    fun isVolumeShutterEnabled(): Boolean = prefs.getBoolean(KEY_VOLUME_SHUTTER, true)
    fun setVolumeShutterEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_VOLUME_SHUTTER, enabled).apply()
    }

    fun isHorizonLevelEnabled(): Boolean = prefs.getBoolean(KEY_HORIZON_LEVEL, true)
    fun setHorizonLevelEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_HORIZON_LEVEL, enabled).apply()
    }

    fun isDualCardExportEnabled(): Boolean = prefs.getBoolean(KEY_DUAL_CARD_EXPORT, false)
    fun setDualCardExportEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_DUAL_CARD_EXPORT, enabled).apply()
    }

    fun loadPrintExportPreset(): com.plata.darkroom.model.PrintExportPreset {
        val raw = prefs.getString(KEY_PRINT_EXPORT_PRESET, null)
        return com.plata.darkroom.model.PrintExportPreset.entries.firstOrNull { it.name == raw }
            ?: com.plata.darkroom.model.PrintExportPreset.ARCHIVE_FULL
    }
    fun setPrintExportPreset(preset: com.plata.darkroom.model.PrintExportPreset) {
        prefs.edit().putString(KEY_PRINT_EXPORT_PRESET, preset.name).apply()
    }

    fun loadSavedPrintMatStyle(): com.plata.darkroom.model.PrintMatStyle? {
        val raw = prefs.getString(KEY_PRINT_MAT_STYLE, null) ?: return null
        return com.plata.darkroom.model.PrintMatStyle.entries.firstOrNull { it.name == raw }
    }
    fun setSavedPrintMatStyle(style: com.plata.darkroom.model.PrintMatStyle) {
        prefs.edit().putString(KEY_PRINT_MAT_STYLE, style.name).apply()
    }

    fun isPrintShowFilmInfoEnabled(): Boolean = prefs.getBoolean(KEY_PRINT_SHOW_FILM_INFO, true)
    fun setPrintShowFilmInfoEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_PRINT_SHOW_FILM_INFO, enabled).apply()
    }

    fun isPrintShowSwatchesEnabled(): Boolean = prefs.getBoolean(KEY_PRINT_SHOW_SWATCHES, true)
    fun setPrintShowSwatchesEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_PRINT_SHOW_SWATCHES, enabled).apply()
    }

    fun isPrintShowBrandStampEnabled(): Boolean = prefs.getBoolean(KEY_PRINT_SHOW_BRAND_STAMP, true)
    fun setPrintShowBrandStampEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_PRINT_SHOW_BRAND_STAMP, enabled).apply()
    }

    fun loadPrintArtistNote(): String = (prefs.getString(KEY_PRINT_ARTIST_NOTE, "") ?: "").take(42)
    fun setPrintArtistNote(note: String) {
        prefs.edit().putString(KEY_PRINT_ARTIST_NOTE, note.take(42)).apply()
    }

    fun isPrintArtistNoteVisible(): Boolean {
        val note = loadPrintArtistNote().trim()
        if (note.isEmpty()) return false
        return if (prefs.contains(KEY_PRINT_SHOW_ARTIST_NOTE)) {
            prefs.getBoolean(KEY_PRINT_SHOW_ARTIST_NOTE, false)
        } else {
            true
        }
    }

    fun setPrintArtistNoteVisible(visible: Boolean) {
        prefs.edit().putBoolean(KEY_PRINT_SHOW_ARTIST_NOTE, visible).apply()
    }

    fun loadCameraAspectRatio(): com.plata.darkroom.model.EaselAspectRatio {
        val raw = prefs.getString(KEY_CAMERA_ASPECT_RATIO, null)
        return com.plata.darkroom.model.EaselAspectRatio.entries.firstOrNull { it.name == raw }
            ?: com.plata.darkroom.model.EaselAspectRatio.RATIO_3_4
    }
    fun setCameraAspectRatio(ratio: com.plata.darkroom.model.EaselAspectRatio) {
        prefs.edit().putString(KEY_CAMERA_ASPECT_RATIO, ratio.name).apply()
    }

    fun loadCameraMeterOverlay(): com.plata.darkroom.model.ViewfinderMeterOverlay {
        val raw = prefs.getString(KEY_CAMERA_METER_OVERLAY, null)
        return com.plata.darkroom.model.ViewfinderMeterOverlay.entries.firstOrNull { it.name == raw }
            ?: com.plata.darkroom.model.ViewfinderMeterOverlay.OFF
    }
    fun setCameraMeterOverlay(overlay: com.plata.darkroom.model.ViewfinderMeterOverlay) {
        prefs.edit().putString(KEY_CAMERA_METER_OVERLAY, overlay.name).apply()
    }

    fun loadCameraOpticalFilter(): com.plata.darkroom.model.OpticalColorFilter? {
        val raw = prefs.getString(KEY_CAMERA_OPTICAL_FILTER, null) ?: return null
        return com.plata.darkroom.model.OpticalColorFilter.entries.firstOrNull { it.name == raw }
    }
    fun setCameraOpticalFilter(filter: com.plata.darkroom.model.OpticalColorFilter) {
        prefs.edit().putString(KEY_CAMERA_OPTICAL_FILTER, filter.name).apply()
    }

    /** Opt-in automatic upload of previous error sessions. Default OFF for privacy compliance. */
    fun isAutoUploadDiagnosticsEnabled(): Boolean = prefs.getBoolean(KEY_AUTO_UPLOAD_DIAG, false)
    fun setAutoUploadDiagnosticsEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_AUTO_UPLOAD_DIAG, enabled).apply()
    }

    fun loadAppLanguage(): com.plata.darkroom.model.AppLanguage {
        val raw = prefs.getString(KEY_APP_LANGUAGE, com.plata.darkroom.model.AppLanguage.SYSTEM.name)
            ?: com.plata.darkroom.model.AppLanguage.SYSTEM.name
        return runCatching { com.plata.darkroom.model.AppLanguage.valueOf(raw) }
            .getOrDefault(com.plata.darkroom.model.AppLanguage.SYSTEM)
    }

    fun saveAppLanguage(lang: com.plata.darkroom.model.AppLanguage) {
        prefs.edit().putString(KEY_APP_LANGUAGE, lang.name).apply()
    }

    fun getTotalSuccessfulPrints(): Int = prefs.getInt(KEY_TOTAL_PRINTS, 0)

    fun importSharedRecipe(payload: PlataRecipePayload): FilmRecipe {
        val base = payload.resolvedBaseStock()
        val params = payload.toDarkroomParams()
        val title = payload.displayTitle()
        val code = title.take(12).uppercase()
        val recipe = FilmRecipe(
            id = "custom_${UUID.randomUUID().toString().take(8)}",
            name = code,
            displayNameZh = title,
            iso = base.iso,
            isoLabel = "IMPORTED · ISO ${base.iso}",
            subtitle = "导入自离线暗房配方卡（基于 ${base.name} · ${payload.resolvedFilter().code} · ${payload.resolvedChemistry().shortZh}显影）。",
            isCustom = true,
            filmWeightR = params.filmWeightR,
            filmWeightG = params.filmWeightG,
            filmWeightB = params.filmWeightB,
            blackFloor = params.blackFloor,
            whiteCeil = params.whiteCeil,
            pivotEV = params.pivotEV,
            baseContrast = params.baseContrast,
            nu = params.nu,
            eps = params.eps,
            filmSoftness = params.filmSoftness,
            callierQ = params.callierQ,
            acutanceAmount = params.acutanceAmount,
            acutanceRadius = params.acutanceRadius,
            halationThresh = params.halationThresh,
            halationGlow = params.halationGlow,
            halationRadiusFrac = params.halationRadiusFrac,
            grainStrength = params.grainStrength,
            grainSize = params.grainSize,
            grainClumpMix = params.grainClumpMix,
            grainShadowFloor = params.grainShadowFloor,
            grainMorphology = params.grainMorphology,
            spectralProfileIndex = params.spectralProfileIndex,
            highlights = params.highlights,
            shadows = params.shadows,
            grade = params.grade,
            grain = params.grain,
            paperTone = params.paperTone,
            defaultFilter = params.colorFilter,
            chemistryMode = params.chemistryMode
        )
        val existing = loadCustomRecipes().toMutableList()
        existing.add(0, recipe)
        persistCustomRecipes(existing)
        autoPinIfSlotFree(recipe.id)
        return recipe
    }

    fun loadCustomRecipes(): List<FilmRecipe> {
        val raw = prefs.getString(KEY_CUSTOM_RECIPES, null) ?: return emptyList()
        return decodeCustomRecipesJson(raw)
    }

    fun saveCustomRecipe(name: String, baseIso: Int, params: DarkroomParams): FilmRecipe {
        val trimmed = name.trim()
        val code = if (trimmed.isEmpty()) "MY ${loadCustomRecipes().size + 1}" else trimmed.take(12).uppercase()
        val recipe = FilmRecipe(
            id = "custom_${UUID.randomUUID().toString().take(8)}",
            name = code,
            displayNameZh = trimmed.ifEmpty { "自定义配方 ${loadCustomRecipes().size + 1}" },
            iso = baseIso,
            isoLabel = "CUSTOM · ISO $baseIso",
            subtitle = "保存自 Ag47 独立银盐暗房的个人调色卡。",
            isCustom = true,
            filmWeightR = params.filmWeightR,
            filmWeightG = params.filmWeightG,
            filmWeightB = params.filmWeightB,
            blackFloor = params.blackFloor,
            whiteCeil = params.whiteCeil,
            pivotEV = params.pivotEV,
            baseContrast = params.baseContrast,
            nu = params.nu,
            eps = params.eps,
            filmSoftness = params.filmSoftness,
            callierQ = params.callierQ,
            acutanceAmount = params.acutanceAmount,
            acutanceRadius = params.acutanceRadius,
            halationThresh = params.halationThresh,
            halationGlow = params.halationGlow,
            halationRadiusFrac = params.halationRadiusFrac,
            grainStrength = params.grainStrength,
            grainSize = params.grainSize,
            grainClumpMix = params.grainClumpMix,
            grainShadowFloor = params.grainShadowFloor,
            grainMorphology = params.grainMorphology,
            spectralProfileIndex = params.spectralProfileIndex,
            highlights = params.highlights,
            shadows = params.shadows,
            grade = params.grade,
            grain = params.grain,
            paperTone = params.paperTone,
            defaultFilter = params.colorFilter,
            chemistryMode = params.chemistryMode
        )
        val existing = loadCustomRecipes().toMutableList()
        existing.add(0, recipe)
        persistCustomRecipes(existing)
        autoPinIfSlotFree(recipe.id)
        return recipe
    }

    fun deleteCustomRecipe(recipeId: String) {
        val filtered = loadCustomRecipes().filterNot { it.id == recipeId }
        persistCustomRecipes(filtered)
        val pins = loadPinnedToningCardSlots().toMutableMap()
        val removed = pins.entries.removeAll { it.value == recipeId }
        if (removed) persistPinnedToningCardSlots(pins)
        if (loadSelectedRecipeId() == recipeId) {
            saveSelectedRecipeId(BuiltInFilms.STREET_400.id)
        }
    }

    fun renameCustomRecipe(recipeId: String, newName: String): FilmRecipe? {
        val trimmed = newName.trim()
        if (trimmed.isEmpty()) return null
        val list = loadCustomRecipes().toMutableList()
        val idx = list.indexOfFirst { it.id == recipeId }
        if (idx < 0) return null
        val safeTitle = trimmed.take(18)
        val updated = list[idx].copy(
            displayNameZh = safeTitle,
            name = safeTitle.take(12).uppercase()
        )
        list[idx] = updated
        persistCustomRecipes(list)
        return updated
    }

    // MARK: - Darkroom Quick Toning Card Shortcuts (R1 / R2 / R3)

    fun loadPinnedToningCardSlots(): Map<Int, String> {
        val raw = prefs.getString(KEY_PINNED_TONING_CARDS, null) ?: return emptyMap()
        val validIds = loadCustomRecipes().map { it.id }.toSet()
        return runCatching {
            val obj = JSONObject(raw)
            val out = mutableMapOf<Int, String>()
            for (slot in 1..3) {
                val id = obj.optString(slot.toString(), "")
                if (id.isNotEmpty() && id in validIds) {
                    out[slot] = id
                }
            }
            out.toMap()
        }.getOrDefault(emptyMap())
    }

    fun pinToningCard(cardId: String, slot: Int): Map<Int, String> {
        if (slot !in 1..3) return loadPinnedToningCardSlots()
        val map = loadPinnedToningCardSlots().toMutableMap()
        map.entries.removeAll { it.value == cardId }
        map[slot] = cardId
        persistPinnedToningCardSlots(map)
        return map.toMap()
    }

    fun unpinToningCard(slot: Int): Map<Int, String> {
        val map = loadPinnedToningCardSlots().toMutableMap()
        map.remove(slot)
        persistPinnedToningCardSlots(map)
        return map.toMap()
    }

    fun toggleQuickPin(cardId: String, preferredSlot: Int? = null): Pair<Map<Int, String>, Int?> {
        val map = loadPinnedToningCardSlots().toMutableMap()
        if (preferredSlot != null && preferredSlot in 1..3) {
            if (map[preferredSlot] == cardId) {
                map.remove(preferredSlot)
                persistPinnedToningCardSlots(map)
                return map.toMap() to null
            }
            map.entries.removeAll { it.value == cardId }
            map[preferredSlot] = cardId
            persistPinnedToningCardSlots(map)
            return map.toMap() to preferredSlot
        }
        val existing = map.entries.firstOrNull { it.value == cardId }?.key
        if (existing != null) {
            map.remove(existing)
            persistPinnedToningCardSlots(map)
            return map.toMap() to null
        }
        val freeSlot = (1..3).firstOrNull { it !in map } ?: 3
        map[freeSlot] = cardId
        persistPinnedToningCardSlots(map)
        return map.toMap() to freeSlot
    }

    private fun autoPinIfSlotFree(cardId: String) {
        val map = loadPinnedToningCardSlots().toMutableMap()
        if (map.values.contains(cardId)) return
        val freeSlot = (1..3).firstOrNull { it !in map } ?: return
        map[freeSlot] = cardId
        persistPinnedToningCardSlots(map)
    }

    private fun persistPinnedToningCardSlots(map: Map<Int, String>) {
        val obj = JSONObject()
        map.forEach { (slot, id) -> obj.put(slot.toString(), id) }
        prefs.edit().putString(KEY_PINNED_TONING_CARDS, obj.toString()).apply()
    }

    private fun persistCustomRecipes(recipes: List<FilmRecipe>) {
        prefs.edit().putString(KEY_CUSTOM_RECIPES, encodeCustomRecipesJson(recipes)).apply()
    }

    // Each M slot has its own key, so replacing or recovering one cannot change its neighbours.
    internal fun loadCameraMemorySlots(): List<CameraMemoryPreset> =
        CameraMemoryPreset.defaults.mapIndexed { index, fallback ->
            runCatching {
                val raw = prefs.getString(KEY_CAMERA_MEMORY_PREFIX + index, null) ?: return@mapIndexed fallback
                val slot = JSONObject(raw)
                CameraMemoryPreset(
                    slot.getString("recipeId"),
                    OpticalColorFilter.valueOf(slot.getString("filter")),
                    EaselAspectRatio.valueOf(slot.getString("aspect")),
                    slot.getDouble("exposure").toFloat(),
                    slot.getInt("focalMm"),
                    SnapFocusMode.valueOf(slot.getString("focus"))
                )
            }.getOrDefault(fallback)
        }

    internal fun saveCameraMemorySlot(index: Int, preset: CameraMemoryPreset) {
        require(index in CameraMemoryPreset.defaults.indices)
        val data = JSONObject()
            .put("recipeId", preset.recipeId)
            .put("filter", preset.filter.name)
            .put("aspect", preset.aspect.name)
            .put("exposure", preset.exposure.toDouble())
            .put("focalMm", preset.focalMm)
            .put("focus", preset.focus.name)
        prefs.edit().putString(KEY_CAMERA_MEMORY_PREFIX + index, data.toString()).apply()
    }

    // MARK: - 3 Persisted Darkroom Recipe Preset Slots (R1 / R2 / R3)

    fun loadMemorySlots(): Map<Int, DarkroomMemorySlot> {
        val raw = prefs.getString(KEY_MEMORY_SLOTS, null)
        if (raw == null) {
            return seedDefaultStarterMemorySlots()
        }
        return try {
            val arr = JSONArray(raw)
            val map = mutableMapOf<Int, DarkroomMemorySlot>()
            for (i in 0 until arr.length()) {
                val obj = arr.getJSONObject(i)
                val idx = obj.getInt("slotIndex")
                val pObj = obj.getJSONObject("params")
                val filter = runCatching { OpticalColorFilter.valueOf(pObj.optString("colorFilter", "OFF")) }
                    .getOrDefault(OpticalColorFilter.OFF)
                val tone = runCatching { PaperTone.valueOf(pObj.optString("paperTone", "SILVER")) }
                    .getOrDefault(PaperTone.SILVER)
                val aspect = runCatching { EaselAspectRatio.valueOf(pObj.optString("aspectRatio", "RATIO_3_4")) }
                    .getOrDefault(EaselAspectRatio.RATIO_3_4)
                val params = DarkroomParams(
                    baseRecipeId = obj.optString("recipeId", BuiltInFilms.STREET_400.id),
                    baseRecipeName = obj.optString("recipeName", BuiltInFilms.STREET_400.name),
                    filmWeightR = pObj.optDouble("filmWeightR", 0.21).toFloat(),
                    filmWeightG = pObj.optDouble("filmWeightG", 0.38).toFloat(),
                    filmWeightB = pObj.optDouble("filmWeightB", 0.41).toFloat(),
                    blackFloor = pObj.optDouble("blackFloor", 0.014).toFloat(),
                    whiteCeil = pObj.optDouble("whiteCeil", 0.978).toFloat(),
                    pivotEV = pObj.optDouble("pivotEV", 0.0).toFloat(),
                    baseContrast = pObj.optDouble("baseContrast", 1.02).toFloat(),
                    nu = pObj.optDouble("nu", 1.22).toFloat(),
                    eps = pObj.optDouble("eps", 0.0025).toFloat(),
                    acutanceAmount = pObj.optDouble("acutanceAmount", 0.20).toFloat(),
                    acutanceRadius = pObj.optDouble("acutanceRadius", 2.2).toFloat(),
                    halationThresh = pObj.optDouble("halationThresh", 0.92).toFloat(),
                    halationGlow = pObj.optDouble("halationGlow", 0.12).toFloat(),
                    halationRadiusFrac = pObj.optDouble("halationRadiusFrac", 0.008).toFloat(),
                    grainStrength = pObj.optDouble("grainStrength", 0.036).toFloat(),
                    grainSize = pObj.optDouble("grainSize", 1.5).toFloat(),
                    grainClumpMix = pObj.optDouble("grainClumpMix", 0.38).toFloat(),
                    grainShadowFloor = pObj.optDouble("grainShadowFloor", 0.124).toFloat(),
                    highlights = pObj.optDouble("highlights", 0.0).toFloat(),
                    shadows = pObj.optDouble("shadows", 0.0).toFloat(),
                    grade = pObj.optDouble("grade", 0.0).toFloat(),
                    grain = pObj.optDouble("grain", 0.0).toFloat(),
                    colorFilter = filter,
                    paperTone = tone,
                    aspectRatio = aspect,
                    paperBorder = pObj.optBoolean("paperBorder", false)
                )
                map[idx] = DarkroomMemorySlot(idx, params.baseRecipeId, params.baseRecipeName, params)
            }
            map
        } catch (_: Exception) {
            emptyMap()
        }
    }

    private fun seedDefaultStarterMemorySlots(): Map<Int, DarkroomMemorySlot> {
        val r1 = DarkroomParams.fromRecipe(
            recipe = BuiltInFilms.MONO_M,
            activeFilter = OpticalColorFilter.OFF
        ).copy(highlights = 0.0f, shadows = 0.0f, grade = 0.0f, grain = 0.0f, paperTone = PaperTone.SILVER)
        val r2 = DarkroomParams.fromRecipe(
            recipe = BuiltInFilms.STREET_400,
            activeFilter = OpticalColorFilter.OFF
        ).copy(highlights = 0.0f, shadows = 0.0f, grade = 0.4f, grain = 0.2f, paperTone = PaperTone.SILVER)
        val r3 = DarkroomParams.fromRecipe(
            recipe = BuiltInFilms.STREET_HC,
            activeFilter = OpticalColorFilter.OFF
        ).copy(highlights = 0.4f, shadows = -0.6f, grade = 0.8f, grain = 0.4f, paperTone = PaperTone.SILVER)

        val map = mapOf(
            1 to DarkroomMemorySlot(1, r1.baseRecipeId, r1.baseRecipeName, r1),
            2 to DarkroomMemorySlot(2, r2.baseRecipeId, r2.baseRecipeName, r2),
            3 to DarkroomMemorySlot(3, r3.baseRecipeId, r3.baseRecipeName, r3)
        )
        persistMemorySlots(map)
        return map
    }

    private fun persistMemorySlots(map: Map<Int, DarkroomMemorySlot>) {
        val arr = JSONArray()
        map.values.sortedBy { it.slotIndex }.forEach { s ->
            val p = s.params
            arr.put(JSONObject().apply {
                put("slotIndex", s.slotIndex)
                put("recipeId", s.recipeId)
                put("recipeName", s.recipeName)
                put("params", JSONObject().apply {
                    put("filmWeightR", p.filmWeightR.toDouble())
                    put("filmWeightG", p.filmWeightG.toDouble())
                    put("filmWeightB", p.filmWeightB.toDouble())
                    put("blackFloor", p.blackFloor.toDouble())
                    put("whiteCeil", p.whiteCeil.toDouble())
                    put("pivotEV", p.pivotEV.toDouble())
                    put("baseContrast", p.baseContrast.toDouble())
                    put("nu", p.nu.toDouble())
                    put("eps", p.eps.toDouble())
                    put("acutanceAmount", p.acutanceAmount.toDouble())
                    put("acutanceRadius", p.acutanceRadius.toDouble())
                    put("halationThresh", p.halationThresh.toDouble())
                    put("halationGlow", p.halationGlow.toDouble())
                    put("halationRadiusFrac", p.halationRadiusFrac.toDouble())
                    put("grainStrength", p.grainStrength.toDouble())
                    put("grainSize", p.grainSize.toDouble())
                    put("grainClumpMix", p.grainClumpMix.toDouble())
                    put("grainShadowFloor", p.grainShadowFloor.toDouble())
                    put("highlights", p.highlights.toDouble())
                    put("shadows", p.shadows.toDouble())
                    put("grade", p.grade.toDouble())
                    put("grain", p.grain.toDouble())
                    put("colorFilter", p.colorFilter.name)
                    put("paperTone", p.paperTone.name)
                    put("aspectRatio", p.aspectRatio.name)
                    put("paperBorder", p.paperBorder)
                })
            })
        }
        prefs.edit().putString(KEY_MEMORY_SLOTS, arr.toString()).apply()
    }

    fun saveMemorySlot(slotIndex: Int, params: DarkroomParams): Map<Int, DarkroomMemorySlot> {
        val map = loadMemorySlots().toMutableMap()
        map[slotIndex] = DarkroomMemorySlot(slotIndex, params.baseRecipeId, params.baseRecipeName, params)
        persistMemorySlots(map)
        return map
    }

    fun clearMemorySlot(slotIndex: Int): Map<Int, DarkroomMemorySlot> {
        val map = loadMemorySlots().toMutableMap()
        map.remove(slotIndex)
        val arr = JSONArray()
        map.values.sortedBy { it.slotIndex }.forEach { s ->
            val p = s.params
            arr.put(JSONObject().apply {
                put("slotIndex", s.slotIndex)
                put("recipeId", s.recipeId)
                put("recipeName", s.recipeName)
                put("params", JSONObject().apply {
                    put("filmWeightR", p.filmWeightR.toDouble())
                    put("filmWeightG", p.filmWeightG.toDouble())
                    put("filmWeightB", p.filmWeightB.toDouble())
                    put("blackFloor", p.blackFloor.toDouble())
                    put("whiteCeil", p.whiteCeil.toDouble())
                    put("pivotEV", p.pivotEV.toDouble())
                    put("baseContrast", p.baseContrast.toDouble())
                    put("nu", p.nu.toDouble())
                    put("eps", p.eps.toDouble())
                    put("acutanceAmount", p.acutanceAmount.toDouble())
                    put("acutanceRadius", p.acutanceRadius.toDouble())
                    put("halationThresh", p.halationThresh.toDouble())
                    put("halationGlow", p.halationGlow.toDouble())
                    put("halationRadiusFrac", p.halationRadiusFrac.toDouble())
                    put("grainStrength", p.grainStrength.toDouble())
                    put("grainSize", p.grainSize.toDouble())
                    put("grainClumpMix", p.grainClumpMix.toDouble())
                    put("grainShadowFloor", p.grainShadowFloor.toDouble())
                    put("highlights", p.highlights.toDouble())
                    put("shadows", p.shadows.toDouble())
                    put("grade", p.grade.toDouble())
                    put("grain", p.grain.toDouble())
                    put("colorFilter", p.colorFilter.name)
                    put("paperTone", p.paperTone.name)
                    put("aspectRatio", p.aspectRatio.name)
                    put("paperBorder", p.paperBorder)
                })
            })
        }
        prefs.edit().putString(KEY_MEMORY_SLOTS, arr.toString()).apply()
        return map
    }

    // Paywall kept OFF during beta so all testers enjoy 100% of features unlocked.
    // The distribution flavor controls the production paywall independently of the beta preview.
    fun isSimulateFreeTierEnabled(): Boolean = prefs.getBoolean(KEY_SIMULATE_FREE_TIER, false)

    fun setSimulateFreeTierEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_SIMULATE_FREE_TIER, enabled).apply()
        if (enabled) {
            resetSimulatedTrialPrints()
        }
    }

    fun isPaywallEnforced(): Boolean = PAYWALL_ENABLED || isSimulateFreeTierEnabled()

    /**
     * Evaluates commercial Ag47+ entitlement.
     * - When `PAYWALL_ENABLED == true`: strictly requires an offline-verified Ed25519 license certificate
     *   (never trusts an unsigned SharedPreferences boolean).
     * - When `PAYWALL_ENABLED == false` (stealth beta):
     *   - If `simulateFreeTierEnabled` is ON, enforces the real offline-verified Ed25519 certificate so
     *     QA/Founder can test full activation, 409 unbind, and offline verification end-to-end.
     *   - Otherwise stays unlocked for beta testers.
     */
    fun isDarkroomProUnlocked(offlineLicenseValid: Boolean = false): Boolean {
        if (PAYWALL_ENABLED) return offlineLicenseValid
        if (isSimulateFreeTierEnabled()) return offlineLicenseValid
        return true
    }

    fun isStockUnlocked(stockId: String, offlineLicenseValid: Boolean = false): Boolean =
        isDarkroomProUnlocked(offlineLicenseValid) || FREE_BUILTIN_STOCK_IDS.contains(stockId)

    fun isFilterUnlocked(filterCode: String, offlineLicenseValid: Boolean = false): Boolean =
        isDarkroomProUnlocked(offlineLicenseValid) || FREE_FILTER_CODES.contains(filterCode.uppercase())

    fun isMatStyleUnlocked(style: PrintMatStyle, offlineLicenseValid: Boolean = false): Boolean =
        isDarkroomProUnlocked(offlineLicenseValid) || FREE_MAT_STYLES.contains(style)

    fun isMemorySlotUnlocked(slotOneBased: Int, offlineLicenseValid: Boolean = false): Boolean =
        isDarkroomProUnlocked(offlineLicenseValid) || slotOneBased <= 1

    fun canExportRecipeCard(offlineLicenseValid: Boolean = false): Boolean = isDarkroomProUnlocked(offlineLicenseValid)

    fun canHideBrandStamp(offlineLicenseValid: Boolean = false): Boolean = isDarkroomProUnlocked(offlineLicenseValid)

    fun canSaveCustomRecipe(offlineLicenseValid: Boolean = false): Boolean = isDarkroomProUnlocked(offlineLicenseValid)

    fun canExportFromDarkroom(offlineLicenseValid: Boolean = false): Boolean =
        isDarkroomProUnlocked(offlineLicenseValid) || getRemainingFreePrints(offlineLicenseValid) > 0

    fun getRemainingFreePrints(offlineLicenseValid: Boolean = false): Int {
        if (isDarkroomProUnlocked(offlineLicenseValid)) return MAX_FREE_PRINTS
        val used = prefs.getInt(KEY_FREE_PRINTS_USED, 0)
        return (MAX_FREE_PRINTS - used).coerceAtLeast(0)
    }

    fun resetSimulatedTrialPrints() {
        prefs.edit().putInt(KEY_FREE_PRINTS_USED, 0).apply()
    }

    fun consumeFreePrintIfNeeded(offlineLicenseValid: Boolean = false) {
        val total = prefs.getInt(KEY_TOTAL_PRINTS, 0) + 1
        prefs.edit().putInt(KEY_TOTAL_PRINTS, total).apply()
        if (!isPaywallEnforced() || isDarkroomProUnlocked(offlineLicenseValid)) return
        val used = prefs.getInt(KEY_FREE_PRINTS_USED, 0)
        prefs.edit().putInt(KEY_FREE_PRINTS_USED, used + 1).apply()
    }

    companion object {
        val PAYWALL_ENABLED: Boolean = com.plata.darkroom.BuildConfig.PAYWALL_ENABLED
        private const val PREFS_NAME = "plata_darkroom_prefs"
        private const val KEY_CUSTOM_RECIPES = "custom_recipes_v2_json"
        private const val KEY_SELECTED_RECIPE = "selected_recipe_id_v1"
        private const val KEY_FLASH_MODE = "flash_mode_v1"
        private const val KEY_ORTHO_SOFT_PROTECTION = "ortho_soft_protection_v1"
        private const val KEY_CAPTURE_SOURCE_MODE = "capture_source_mode_v1"
        private const val KEY_SAVE_RAW_DNG = "save_raw_dng_v1"
        private const val KEY_SCREEN_ORIENTATION = "screen_orientation_mode_v1"
        private const val KEY_VOLUME_SHUTTER = "volume_shutter_enabled_v1"
        private const val KEY_HORIZON_LEVEL = "horizon_level_enabled_v1"
        private const val KEY_DUAL_CARD_EXPORT = "dual_card_export_enabled_v1"
        private const val KEY_PRINT_EXPORT_PRESET = "ag47_print_export_preset_v1"
        private const val KEY_PRINT_MAT_STYLE = "ag47_print_mat_style_v1"
        private const val KEY_PRINT_SHOW_FILM_INFO = "ag47_print_show_film_info_v1"
        private const val KEY_PRINT_SHOW_SWATCHES = "ag47_print_show_swatches_v1"
        private const val KEY_PRINT_SHOW_BRAND_STAMP = "ag47_print_show_brand_stamp_v1"
        private const val KEY_PRINT_ARTIST_NOTE = "ag47_print_artist_note_v1"
        private const val KEY_PRINT_SHOW_ARTIST_NOTE = "ag47_print_show_artist_note_v1"
        private const val KEY_CAMERA_ASPECT_RATIO = "ag47_camera_aspect_ratio_v1"
        private const val KEY_CAMERA_METER_OVERLAY = "ag47_camera_meter_overlay_v1"
        private const val KEY_CAMERA_OPTICAL_FILTER = "ag47_camera_optical_filter_v1"
        private const val KEY_AUTO_UPLOAD_DIAG = "auto_upload_diagnostics_enabled_v1"
        private const val KEY_APP_LANGUAGE = "app_language_v1"
        private const val KEY_TOTAL_PRINTS = "total_successful_prints_v1"
        private const val KEY_SPECTRAL_81WL = "spectral_81wl_enabled_v1"
        private const val KEY_PRO_CALIBRATIONS = "pro_calibration_overrides_v1"
        private const val KEY_MEMORY_SLOTS = "darkroom_memory_slots_v1"
        private const val KEY_CAMERA_MEMORY_PREFIX = "camera_memory_v1_"
        private const val KEY_PINNED_TONING_CARDS = "plata_pinned_toning_cards_v1"
        private const val KEY_PRO_UNLOCKED = "pro_unlocked_com_plata_darkroom_pro"
        private const val KEY_FREE_PRINTS_USED = "free_prints_used"
        private const val KEY_SIMULATE_FREE_TIER = "ag47_simulate_free_tier_preview_v1"
        const val MAX_FREE_PRINTS = 5
        val FREE_BUILTIN_STOCK_IDS = setOf("mono_m", "street_400", "street_hc")
        val FREE_FILTER_CODES = setOf("OFF", "Y2", "O2", "G11")
        val FREE_MAT_STYLES = setOf(PrintMatStyle.FULL_BLEED, PrintMatStyle.MUSEUM_MAT)
        const val PRO_PRODUCT_ID = "com.plata.darkroom.ag47plus"

        private fun jsonEsc(s: String): String = buildString(s.length + 8) {
            append('"')
            for (ch in s) {
                when (ch) {
                    '\\' -> append("\\\\")
                    '"' -> append("\\\"")
                    '\n' -> append("\\n")
                    '\r' -> append("\\r")
                    '\t' -> append("\\t")
                    else -> if (ch.code < 0x20) {
                        append(String.format(java.util.Locale.US, "\\u%04x", ch.code))
                    } else {
                        append(ch)
                    }
                }
            }
            append('"')
        }

        /** Pure-Kotlin JSON serializer for custom recipes (works identically on Android runtime & local JVM tests). */
        fun encodeCustomRecipesJson(recipes: List<FilmRecipe>): String = buildString(recipes.size * 384 + 4) {
            append('[')
            recipes.forEachIndexed { idx, r ->
                if (idx > 0) append(',')
                append('{')
                append("\"id\":").append(jsonEsc(r.id)).append(',')
                append("\"name\":").append(jsonEsc(r.name)).append(',')
                append("\"displayNameZh\":").append(jsonEsc(r.displayNameZh)).append(',')
                append("\"iso\":").append(r.iso).append(',')
                append("\"isoLabel\":").append(jsonEsc(r.isoLabel)).append(',')
                append("\"subtitle\":").append(jsonEsc(r.subtitle)).append(',')
                append("\"filmWeightR\":").append(r.filmWeightR.toDouble()).append(',')
                append("\"filmWeightG\":").append(r.filmWeightG.toDouble()).append(',')
                append("\"filmWeightB\":").append(r.filmWeightB.toDouble()).append(',')
                append("\"blackFloor\":").append(r.blackFloor.toDouble()).append(',')
                append("\"whiteCeil\":").append(r.whiteCeil.toDouble()).append(',')
                append("\"pivotEV\":").append(r.pivotEV.toDouble()).append(',')
                append("\"baseContrast\":").append(r.baseContrast.toDouble()).append(',')
                append("\"nu\":").append(r.nu.toDouble()).append(',')
                append("\"eps\":").append(r.eps.toDouble()).append(',')
                append("\"filmSoftness\":").append(r.filmSoftness.toDouble()).append(',')
                append("\"callierQ\":").append(r.callierQ.toDouble()).append(',')
                append("\"acutanceAmount\":").append(r.acutanceAmount.toDouble()).append(',')
                append("\"acutanceRadius\":").append(r.acutanceRadius.toDouble()).append(',')
                append("\"halationThresh\":").append(r.halationThresh.toDouble()).append(',')
                append("\"halationGlow\":").append(r.halationGlow.toDouble()).append(',')
                append("\"halationRadiusFrac\":").append(r.halationRadiusFrac.toDouble()).append(',')
                append("\"grainStrength\":").append(r.grainStrength.toDouble()).append(',')
                append("\"grainSize\":").append(r.grainSize.toDouble()).append(',')
                append("\"grainClumpMix\":").append(r.grainClumpMix.toDouble()).append(',')
                append("\"grainShadowFloor\":").append(r.grainShadowFloor.toDouble()).append(',')
                append("\"grainMorphology\":").append(r.grainMorphology.toDouble()).append(',')
                append("\"spectralProfileIndex\":").append(r.spectralProfileIndex).append(',')
                append("\"highlights\":").append(r.highlights.toDouble()).append(',')
                append("\"shadows\":").append(r.shadows.toDouble()).append(',')
                append("\"grade\":").append(r.grade.toDouble()).append(',')
                append("\"grain\":").append(r.grain.toDouble()).append(',')
                append("\"paperTone\":").append(jsonEsc(r.paperTone.name)).append(',')
                append("\"defaultFilter\":").append(jsonEsc(r.defaultFilter.name)).append(',')
                append("\"chemistryMode\":").append(jsonEsc(r.chemistryMode.name))
                append('}')
            }
            append(']')
        }

        /** Pure-Kotlin backward-compatible JSON deserializer for custom recipes (missing `chemistryMode` defaults to STANDARD). */
        fun decodeCustomRecipesJson(raw: String): List<FilmRecipe> {
            return runCatching {
                val objects = parseFlatJsonObjectArray(raw)
                objects.mapNotNull { obj ->
                    val id = obj["id"] ?: return@mapNotNull null
                    val name = obj["name"] ?: return@mapNotNull null
                    val toneName = obj["paperTone"] ?: PaperTone.SILVER.name
                    val filterName = obj["defaultFilter"] ?: OpticalColorFilter.OFF.name
                    val chemName = obj["chemistryMode"] ?: DarkroomChemistryMode.STANDARD.name
                    FilmRecipe(
                        id = id,
                        name = name,
                        displayNameZh = obj["displayNameZh"] ?: name,
                        iso = obj["iso"]?.toIntOrNull() ?: 400,
                        isoLabel = obj["isoLabel"] ?: "CUSTOM",
                        subtitle = obj["subtitle"] ?: "保存自独立银盐暗房的个人默认配方。",
                        isCustom = true,
                        filmWeightR = obj["filmWeightR"]?.toFloatOrNull() ?: 0.21f,
                        filmWeightG = obj["filmWeightG"]?.toFloatOrNull() ?: 0.38f,
                        filmWeightB = obj["filmWeightB"]?.toFloatOrNull() ?: 0.41f,
                        blackFloor = obj["blackFloor"]?.toFloatOrNull() ?: 0.014f,
                        whiteCeil = obj["whiteCeil"]?.toFloatOrNull() ?: 0.978f,
                        pivotEV = obj["pivotEV"]?.toFloatOrNull() ?: 0.0f,
                        baseContrast = obj["baseContrast"]?.toFloatOrNull() ?: 1.02f,
                        nu = obj["nu"]?.toFloatOrNull() ?: 1.22f,
                        eps = obj["eps"]?.toFloatOrNull() ?: 0.0025f,
                        filmSoftness = obj["filmSoftness"]?.toFloatOrNull() ?: 0.16f,
                        callierQ = obj["callierQ"]?.toFloatOrNull() ?: 0.22f,
                        acutanceAmount = obj["acutanceAmount"]?.toFloatOrNull() ?: 0.20f,
                        acutanceRadius = obj["acutanceRadius"]?.toFloatOrNull() ?: 2.2f,
                        halationThresh = obj["halationThresh"]?.toFloatOrNull() ?: 0.92f,
                        halationGlow = obj["halationGlow"]?.toFloatOrNull() ?: 0.12f,
                        halationRadiusFrac = obj["halationRadiusFrac"]?.toFloatOrNull() ?: 0.008f,
                        grainStrength = obj["grainStrength"]?.toFloatOrNull() ?: 0.036f,
                        grainSize = obj["grainSize"]?.toFloatOrNull() ?: 1.5f,
                        grainClumpMix = obj["grainClumpMix"]?.toFloatOrNull() ?: 0.38f,
                        grainShadowFloor = obj["grainShadowFloor"]?.toFloatOrNull() ?: 0.124f,
                        grainMorphology = obj["grainMorphology"]?.toFloatOrNull() ?: 0.78f,
                        spectralProfileIndex = obj["spectralProfileIndex"]?.toIntOrNull() ?: -1,
                        highlights = obj["highlights"]?.toFloatOrNull() ?: 0.0f,
                        shadows = obj["shadows"]?.toFloatOrNull() ?: 0.0f,
                        grade = obj["grade"]?.toFloatOrNull() ?: 0.0f,
                        grain = obj["grain"]?.toFloatOrNull() ?: 0.0f,
                        paperTone = runCatching { PaperTone.valueOf(toneName) }.getOrDefault(PaperTone.SILVER),
                        defaultFilter = runCatching { OpticalColorFilter.valueOf(filterName) }
                            .getOrElse { OpticalColorFilter.entries.firstOrNull { it.code.equals(filterName, true) } ?: OpticalColorFilter.OFF },
                        chemistryMode = runCatching { DarkroomChemistryMode.valueOf(chemName) }
                            .getOrElse { DarkroomChemistryMode.entries.firstOrNull { it.code.equals(chemName, true) } ?: DarkroomChemistryMode.STANDARD }
                    )
                }
            }.getOrDefault(emptyList())
        }

        private fun parseFlatJsonObjectArray(json: String): List<Map<String, String>> {
            val list = mutableListOf<Map<String, String>>()
            var i = 0
            val n = json.length
            fun skipWs() { while (i < n && json[i].isWhitespace()) i++ }
            fun readString(): String {
                require(i < n && json[i] == '"') { "Expected JSON string" }
                i++
                val sb = StringBuilder()
                while (i < n) {
                    val ch = json[i++]
                    if (ch == '"') return sb.toString()
                    if (ch == '\\' && i < n) {
                        when (val esc = json[i++]) {
                            '"', '\\', '/' -> sb.append(esc)
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> if (i + 4 <= n) {
                                sb.append(json.substring(i, i + 4).toInt(16).toChar())
                                i += 4
                            }
                            else -> sb.append(esc)
                        }
                    } else {
                        sb.append(ch)
                    }
                }
                throw IllegalArgumentException("Unterminated JSON string")
            }
            skipWs()
            require(i < n && json[i] == '[') { "Expected JSON array" }
            i++
            while (i < n) {
                skipWs()
                if (i < n && json[i] == ']') break
                require(i < n && json[i] == '{') { "Expected JSON object" }
                i++
                val map = mutableMapOf<String, String>()
                while (i < n) {
                    skipWs()
                    if (i < n && json[i] == '}') { i++; break }
                    val key = readString()
                    skipWs()
                    require(i < n && json[i] == ':') { "Expected ':'" }
                    i++
                    skipWs()
                    val value = if (i < n && json[i] == '"') {
                        readString()
                    } else {
                        val start = i
                        while (i < n && json[i] != ',' && json[i] != '}' && !json[i].isWhitespace()) i++
                        json.substring(start, i)
                    }
                    map[key] = value
                    skipWs()
                    if (i < n && json[i] == ',') i++
                }
                list.add(map)
                skipWs()
                if (i < n && json[i] == ',') i++
            }
            return list
        }
    }
}
