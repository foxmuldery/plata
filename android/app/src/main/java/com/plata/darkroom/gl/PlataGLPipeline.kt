package com.plata.darkroom.gl

import android.content.Context
import android.opengl.GLES11Ext
import android.opengl.GLES30
import com.plata.darkroom.model.emulsionOptics
import com.plata.darkroom.model.BuiltInFilms
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.SpectralAtlasLookup
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** Process-wide cached raw bytes for the 384x320 Float16 81-wavelength spectral chromaticity atlas. */
object SpectralAtlasAssetCache {
    @Volatile
    private var cachedBytes: ByteArray? = null

    fun loadBytes(context: Context?): ByteArray? {
        cachedBytes?.let { return it }
        val ctx = context ?: return null
        return runCatching {
            ctx.assets.open("spectral_luts/plata_spectral_81wl_384x320_f16.bin").use { it.readBytes() }
        }.getOrNull()?.takeIf { it.size == 384 * 320 * 2 }?.also { cachedBytes = it }
    }
}

/**
 * Shared 3-Pass OpenGL ES 3.0 Photochemical FBO Pipeline used identically by both real-time
 * GLSurfaceView rendering and high-resolution offscreen EGL14 print export.
 *
 * Uses GL_RGBA16F intermediate buffers when GL_EXT_color_buffer_float / half_float is supported,
 * with automatic fallback to GL_RGBA8 for guaranteed compatibility across all Android GPUs.
 */
class PlataGLPipeline(private val supportOes: Boolean) {

    private var bypassProgram2D = 0
    private var bypassProgramOes = 0
    private var baseProgram2D = 0
    private var baseProgramOes = 0
    private var blurProgram = 0
    private var compositeProgram = 0

    // Uniform locations belong to their linked program and GL context. Rebuild them
    // after every program link; never query by string in the draw path.
    private var bypassUniforms2D: BypassUniforms? = null
    private var bypassUniformsOes: BypassUniforms? = null
    private var baseUniforms2D: BaseUniforms? = null
    private var baseUniformsOes: BaseUniforms? = null
    private var blurUniforms: BlurUniforms? = null
    private var compositeUniforms: CompositeUniforms? = null

    private class DodgeBurnUniforms(program: Int) {
        val header = GLES30.glGetUniformLocation(program, "uDbHeader")
        val points0 = GLES30.glGetUniformLocation(program, "uDb0")
        val points1 = GLES30.glGetUniformLocation(program, "uDb1")
    }

    private class BypassUniforms(program: Int) {
        val texture = GLES30.glGetUniformLocation(program, "uTexture")
        val texMatrix = GLES30.glGetUniformLocation(program, "uTexMatrix")
    }

    private class BaseUniforms(program: Int) {
        val texture = GLES30.glGetUniformLocation(program, "uTexture")
        val spectralAtlas = GLES30.glGetUniformLocation(program, "uSpectralAtlas")
        val texMatrix = GLES30.glGetUniformLocation(program, "uTexMatrix")
        val filmWeightsAndGain = GLES30.glGetUniformLocation(program, "uFilmWeightsAndGain")
        val filterTrans = GLES30.glGetUniformLocation(program, "uFilterTrans")
        val inputSampling = GLES30.glGetUniformLocation(program, "uInputSampling")
        val inputUvBounds = GLES30.glGetUniformLocation(program, "uInputUvBounds")
        val spectralTileAndTau = GLES30.glGetUniformLocation(program, "uSpectralTileAndTau")
        val hdCore = GLES30.glGetUniformLocation(program, "uHdCore")
        val hdCurveAndOffsets = GLES30.glGetUniformLocation(program, "uHdCurveAndOffsets")
        val shadowsAndHalThresh = GLES30.glGetUniformLocation(program, "uShadowsAndHalThresh")
        val darkroomCraft = GLES30.glGetUniformLocation(program, "uDarkroomCraft")
        val dodgeBurn = DodgeBurnUniforms(program)
    }

    private class BlurUniforms(program: Int) {
        val sourceTexture = GLES30.glGetUniformLocation(program, "uSrcTex")
        val texelStep = GLES30.glGetUniformLocation(program, "uTexelStep")
        val useGreenChannel = GLES30.glGetUniformLocation(program, "uUseGreenChannel")
    }

    private class CompositeUniforms(program: Int) {
        val baseTexture = GLES30.glGetUniformLocation(program, "uBaseTex")
        val halationNarrowTexture = GLES30.glGetUniformLocation(program, "uHalNarrowTex")
        val halationWideTexture = GLES30.glGetUniformLocation(program, "uHalWideTex")
        val acutanceAndHalation = GLES30.glGetUniformLocation(program, "uAcutanceAndHal")
        val grainParams = GLES30.glGetUniformLocation(program, "uGrainParams")
        val grainSeedAndZoom = GLES30.glGetUniformLocation(program, "uGrainSeedAndZoom")
        val panAndSizes = GLES30.glGetUniformLocation(program, "uPanAndSizes")
        val viewSize = GLES30.glGetUniformLocation(program, "uViewSize")
        val toneShadowAndDmax = GLES30.glGetUniformLocation(program, "uToneShadowAndDmax")
        val toneMid = GLES30.glGetUniformLocation(program, "uToneMid")
        val toneHigh = GLES30.glGetUniformLocation(program, "uToneHigh")
        val emulsionCraft = GLES30.glGetUniformLocation(program, "uEmulsionCraft")
        val darkroomCraft = GLES30.glGetUniformLocation(program, "uDarkroomCraft")
        val opticalAperture = GLES30.glGetUniformLocation(program, "uOpticalAperture")
        val spectralTileAndTau = GLES30.glGetUniformLocation(program, "uSpectralTileAndTau")
        val dodgeBurn = DodgeBurnUniforms(program)
    }

    private fun clearUniformLocations() {
        bypassUniforms2D = null
        bypassUniformsOes = null
        baseUniforms2D = null
        baseUniformsOes = null
        blurUniforms = null
        compositeUniforms = null
    }

    private var useFloatFbo = false
    private var fboW = 0
    private var fboH = 0
    private var spectralAtlasTexId = 0
    var isSpectralAtlasLoaded: Boolean = false
        private set

    // 5 reusable FBOs + Textures: base (full), halQ1 (1/4), halNarrow (1/4), halE1 (1/8), halWide (1/8)
    private val fbos = IntArray(5)
    private val texs = IntArray(5)

    // Pre-allocated zero-GC uniform staging buffers for up to 32 parametric Dodge & Burn primitives
    private val db0Buf = FloatArray(32 * 4)
    private val db1Buf = FloatArray(32 * 4)

    private fun uploadDodgeBurnUniforms(locations: DodgeBurnUniforms, params: DarkroomParams, showMask: Boolean) {
        val prims = params.dodgeBurnPrimitives
        val count = min(prims.size, 32)
        GLES30.glUniform4f(
            locations.header,
            count.toFloat(),
            if (showMask && count > 0) 1f else 0f,
            0.90f,
            0f
        )
        if (count > 0) {
            for (i in 0 until count) {
                val p = prims[i]
                val base = i * 4
                db0Buf[base] = p.p0x
                db0Buf[base + 1] = p.p0y
                db0Buf[base + 2] = p.p1x
                db0Buf[base + 3] = p.p1y

                val rClamped = p.radius.coerceIn(0.03f, 0.85f)
                db1Buf[base] = p.tool.shaderIndex + rClamped
                db1Buf[base + 1] = p.deltaEV
                db1Buf[base + 2] = p.seedLogLuma
                db1Buf[base + 3] = if (p.edgeLock) 1f else 0f
            }
            GLES30.glUniform4fv(locations.points0, count, db0Buf, 0)
            GLES30.glUniform4fv(locations.points1, count, db1Buf, 0)
        }
    }

    private val screenQuad: FloatBuffer = ByteBuffer.allocateDirect(16 * 4)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer()
        .apply {
            put(
                floatArrayOf(
                    -1f, -1f, 0f, 0f,
                     1f, -1f, 1f, 0f,
                    -1f,  1f, 0f, 1f,
                     1f,  1f, 1f, 1f
                )
            )
            position(0)
        }

    fun initPrograms(context: Context? = null): String {
        clearUniformLocations()
        val rendererName = GLES30.glGetString(GLES30.GL_RENDERER) ?: "OpenGL ES 3.0"
        val extensions = GLES30.glGetString(GLES30.GL_EXTENSIONS) ?: ""
        useFloatFbo = extensions.contains("GL_EXT_color_buffer_float") ||
            extensions.contains("GL_EXT_color_buffer_half_float")

        bypassProgram2D = createProgram(PlataShaders.VERTEX_SHADER, PlataShaders.buildBypassFragmentShader(false))
        baseProgram2D = createProgram(PlataShaders.VERTEX_SHADER, PlataShaders.buildBasePassFragmentShader(false))
        if (supportOes) {
            bypassProgramOes = createProgram(PlataShaders.VERTEX_SHADER, PlataShaders.buildBypassFragmentShader(true))
            baseProgramOes = createProgram(PlataShaders.VERTEX_SHADER, PlataShaders.buildBasePassFragmentShader(true))
        }
        blurProgram = createProgram(PlataShaders.FULLSCREEN_VERTEX_SHADER, PlataShaders.BLUR_PASS_FRAGMENT_SHADER)
        compositeProgram = createProgram(PlataShaders.FULLSCREEN_VERTEX_SHADER, PlataShaders.COMPOSITE_PASS_FRAGMENT_SHADER)
        bypassUniforms2D = bypassProgram2D.takeIf { it != 0 }?.let(::BypassUniforms)
        bypassUniformsOes = bypassProgramOes.takeIf { it != 0 }?.let(::BypassUniforms)
        baseUniforms2D = baseProgram2D.takeIf { it != 0 }?.let(::BaseUniforms)
        baseUniformsOes = baseProgramOes.takeIf { it != 0 }?.let(::BaseUniforms)
        blurUniforms = blurProgram.takeIf { it != 0 }?.let(::BlurUniforms)
        compositeUniforms = compositeProgram.takeIf { it != 0 }?.let(::CompositeUniforms)
        initSpectralAtlasTexture(context)
        return rendererName
    }

    private fun initSpectralAtlasTexture(context: Context?) {
        if (spectralAtlasTexId != 0) {
            GLES30.glDeleteTextures(1, intArrayOf(spectralAtlasTexId), 0)
            spectralAtlasTexId = 0
        }
        val ids = IntArray(1)
        GLES30.glGenTextures(1, ids, 0)
        spectralAtlasTexId = ids[0]
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, spectralAtlasTexId)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_CLAMP_TO_EDGE)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)

        val rawBytes = SpectralAtlasAssetCache.loadBytes(context)
        if (rawBytes != null) {
            val buf = ByteBuffer.allocateDirect(rawBytes.size).order(ByteOrder.nativeOrder())
            buf.put(rawBytes)
            buf.position(0)
            GLES30.glPixelStorei(GLES30.GL_UNPACK_ALIGNMENT, 2)
            GLES30.glTexImage2D(
                GLES30.GL_TEXTURE_2D,
                0,
                GLES30.GL_R16F,
                384,
                320,
                0,
                GLES30.GL_RED,
                GLES30.GL_HALF_FLOAT,
                buf
            )
            GLES30.glPixelStorei(GLES30.GL_UNPACK_ALIGNMENT, 4)
            isSpectralAtlasLoaded = true
        } else {
            // Safe 1x1 fallback (~0.3333 in FP16)
            val fb = ByteBuffer.allocateDirect(2).order(ByteOrder.LITTLE_ENDIAN)
            fb.putShort(0x3555.toShort())
            fb.position(0)
            GLES30.glPixelStorei(GLES30.GL_UNPACK_ALIGNMENT, 2)
            GLES30.glTexImage2D(
                GLES30.GL_TEXTURE_2D,
                0,
                GLES30.GL_R16F,
                1,
                1,
                0,
                GLES30.GL_RED,
                GLES30.GL_HALF_FLOAT,
                fb
            )
            GLES30.glPixelStorei(GLES30.GL_UNPACK_ALIGNMENT, 4)
            isSpectralAtlasLoaded = false
        }
    }

    private fun ensureFbos(width: Int, height: Int): Boolean {
        val safeW = max(width, 4)
        val safeH = max(height, 4)
        if (fboW == safeW && fboH == safeH && fbos[0] != 0) return true

        deleteFbos()

        val qW = max(safeW / 4, 2)
        val qH = max(safeH / 4, 2)
        val eW = max(safeW / 8, 2)
        val eH = max(safeH / 8, 2)

        val dims = arrayOf(
            safeW to safeH,
            qW to qH,
            qW to qH,
            eW to eH,
            eW to eH
        )

        fun tryAllocate(floatFormat: Boolean): Boolean {
            GLES30.glGenFramebuffers(5, fbos, 0)
            GLES30.glGenTextures(5, texs, 0)
            val internalFmt = if (floatFormat) GLES30.GL_RGBA16F else GLES30.GL_RGBA8
            val dataType = if (floatFormat) GLES30.GL_HALF_FLOAT else GLES30.GL_UNSIGNED_BYTE

            for (i in 0 until 5) {
                val (w, h) = dims[i]
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texs[i])
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR)
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_CLAMP_TO_EDGE)
                GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)
                GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D, 0, internalFmt, w, h, 0, GLES30.GL_RGBA, dataType, null)

                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, fbos[i])
                GLES30.glFramebufferTexture2D(
                    GLES30.GL_FRAMEBUFFER,
                    GLES30.GL_COLOR_ATTACHMENT0,
                    GLES30.GL_TEXTURE_2D,
                    texs[i],
                    0
                )
                val status = GLES30.glCheckFramebufferStatus(GLES30.GL_FRAMEBUFFER)
                if (status != GLES30.GL_FRAMEBUFFER_COMPLETE) {
                    GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
                    deleteFbos()
                    return false
                }
            }
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, 0)
            return true
        }

        var isFloatAllocated = false
        val ok = if (useFloatFbo) {
            if (tryAllocate(true)) {
                isFloatAllocated = true
                true
            } else {
                android.util.Log.w("PlataGLPipeline", "RGBA16F FBO allocation failed at ${safeW}x${safeH}; falling back to RGBA8")
                tryAllocate(false)
            }
        } else {
            android.util.Log.i("PlataGLPipeline", "Using RGBA8 FBO pipeline at ${safeW}x${safeH} (EXT_color_buffer_float unavailable)")
            tryAllocate(false)
        }
        if (ok) {
            fboW = safeW
            fboH = safeH
            activeFloatFbo = isFloatAllocated
            if (isFloatAllocated) {
                android.util.Log.i("PlataGLPipeline", "Allocated RGBA16F FBO pipeline at ${safeW}x${safeH}")
            }
        }
        return ok
    }

    @Volatile
    var activeFloatFbo: Boolean = false
        private set

    fun render(
        sourceTextureId: Int,
        isExternalOes: Boolean,
        texMatrix: FloatArray,
        quadBuffer: FloatBuffer,
        srcWidth: Int,
        srcHeight: Int,
        targetWidth: Int,
        targetHeight: Int,
        params: DarkroomParams,
        effectiveGrainSeed: Float,
        targetFbo: Int = 0,
        maxHalationCascades: Int = 4,
        isLivePreview: Boolean = false
    ): Boolean {
        val safeW = max(targetWidth, 4)
        val safeH = max(targetHeight, 4)

        // Fast bypass for long-press RAW color comparison
        if (params.showOriginal) {
            val prog = if (isExternalOes) bypassProgramOes else bypassProgram2D
            val uniforms = if (isExternalOes) bypassUniformsOes else bypassUniforms2D
            if (prog == 0 || uniforms == null) return false
            GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, targetFbo)
            GLES30.glViewport(0, 0, safeW, safeH)
            GLES30.glUseProgram(prog)
            GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
            GLES30.glBindTexture(
                if (isExternalOes) GLES11Ext.GL_TEXTURE_EXTERNAL_OES else GLES30.GL_TEXTURE_2D,
                sourceTextureId
            )
            GLES30.glUniform1i(uniforms.texture, 0)
            GLES30.glUniformMatrix4fv(uniforms.texMatrix, 1, false, texMatrix, 0)
            drawQuad(quadBuffer)
            return true
        }

        val baseProg = if (isExternalOes) baseProgramOes else baseProgram2D
        val baseUniforms = (if (isExternalOes) baseUniformsOes else baseUniforms2D) ?: return false
        val blurLocations = blurUniforms ?: return false
        val compositeLocations = compositeUniforms ?: return false
        if (baseProg == 0 || blurProgram == 0 || compositeProgram == 0) return false
        if (!ensureFbos(safeW, safeH)) return false

        // PASS 1: Full-res Base (Linearize -> Spectral x Filter -> Log-Richards H&D + dY/dEV + Halation Energy)
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, fbos[0])
        GLES30.glViewport(0, 0, safeW, safeH)
        GLES30.glUseProgram(baseProg)
        GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
        GLES30.glBindTexture(
            if (isExternalOes) GLES11Ext.GL_TEXTURE_EXTERNAL_OES else GLES30.GL_TEXTURE_2D,
            sourceTextureId
        )
        GLES30.glUniform1i(baseUniforms.texture, 0)
        GLES30.glActiveTexture(GLES30.GL_TEXTURE1)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, spectralAtlasTexId)
        GLES30.glUniform1i(baseUniforms.spectralAtlas, 1)
        GLES30.glUniformMatrix4fv(baseUniforms.texMatrix, 1, false, texMatrix, 0)
        GLES30.glUniform4f(
            baseUniforms.filmWeightsAndGain,
            params.filmWeightR, params.filmWeightG, params.filmWeightB, params.maxAutoGain
        )
        GLES30.glUniform4f(
            baseUniforms.filterTrans,
            params.colorFilter.transR, params.colorFilter.transG, params.colorFilter.transB, 0f
        )
        val stockIdx = params.spectralProfileIndex
        var use81WL = isSpectralAtlasLoaded && params.useSpectralLUT && !params.colorFilter.isStarFilter && stockIdx in 0..5
        if (use81WL) {
            val legacyIds = listOf("pan_50", "ortho_100", "street_400", "cine_250", "noir_1600", "grit_3200")
            val base = BuiltInFilms.findByIdIncludingLegacy(legacyIds[stockIdx])
            if (base != null) {
                val delta = abs(params.filmWeightR - base.filmWeightR) +
                    abs(params.filmWeightG - base.filmWeightG) +
                    abs(params.filmWeightB - base.filmWeightB)
                if (delta > 0.005f) use81WL = false
            }
        }
        val tau81 = if (use81WL) SpectralAtlasLookup.tau(stockIdx, params.colorFilter) else 1.0f

        // Physical Black Mist 1 (Tier E) & 4-Point Cross-Screen Star Filter (ST) optical glass parameters
        val isBlackMist = params.colorFilter.isBlackMist
        val isStarFilter = params.colorFilter.isStarFilter
        val optics = params.colorFilter.emulsionOptics(params)
        val effHalThresh = optics.threshold
        val effHalGlow = optics.glow
        val effHalRadius = optics.radius
        val effAcutance = optics.acutance
        // #899 Optimization 3: Skip multi-pass live halation on everyday low-halation stocks (6 passes -> 2 passes);
        // full halation always runs on CINE 250 / INFRA 400 / BM / ST and on every offscreen capture/export!
        val halActive = if (isLivePreview) {
            effHalGlow >= 0.22f || isBlackMist || isStarFilter
        } else {
            effHalGlow > 0.001f || isStarFilter
        }

        // Camera2 的 OES 缓冲物理上是横向；渲染器传入的宽/高会按界面方向交换。
        // 着色器采样 UV 已过旋转矩阵，因此步长仍须使用实际纹理轴，不能使用输出窗口尺寸。
        val texW = if (isExternalOes) max(srcWidth, srcHeight) else srcWidth
        val texH = if (isExternalOes) min(srcWidth, srcHeight) else srcHeight
        val sourceStepX = 1f / max(texW, 1)
        val sourceStepY = 1f / max(texH, 1)
        GLES30.glUniform4f(
            baseUniforms.inputSampling,
            sourceStepX, sourceStepY,
            if (isLivePreview && isExternalOes) params.isoNoiseFactor.coerceIn(0f, 1f) else 0f,
            if (halActive) 1f else 0f
        )
        val halfX = sourceStepX * 0.5f
        val halfY = sourceStepY * 0.5f
        if (isExternalOes) {
            // vTexCoord 已是 M*aTexCoord，M = SurfaceTexture*R*C。C 是居中 cover 子窗口，
            // R 是绕中心的直角旋转，故 M([0,1]²) 始终包含于生产者有效窗。
            // 只使用同帧 M 的可见子矩形，不依赖可能在旋转时被异步重读的界面方向。
            // 不声称恢复 HAL 完整裁切窗：在可见图边最多牺牲约一个邻域纹素，避免读到边外填充。
            val centerU = texMatrix[12] + 0.5f * (texMatrix[0] + texMatrix[4])
            val centerV = texMatrix[13] + 0.5f * (texMatrix[1] + texMatrix[5])
            val radiusU = 0.5f * (abs(texMatrix[0]) + abs(texMatrix[4]))
            val radiusV = 0.5f * (abs(texMatrix[1]) + abs(texMatrix[5]))
            if (!centerU.isFinite() || !centerV.isFinite() || !radiusU.isFinite() || !radiusV.isFinite()) return false
            val minU = (centerU - radiusU).coerceIn(0f, 1f)
            val minV = (centerV - radiusV).coerceIn(0f, 1f)
            val maxU = (centerU + radiusU).coerceIn(0f, 1f)
            val maxV = (centerV + radiusV).coerceIn(0f, 1f)
            // 极窄有效窗最多收缩至中点，保证 clamp 的上下限不倒置。
            val insetU = min(halfX, (maxU - minU) * 0.5f)
            val insetV = min(halfY, (maxV - minV) * 0.5f)
            GLES30.glUniform4f(baseUniforms.inputUvBounds, minU + insetU, minV + insetV, maxU - insetU, maxV - insetV)
        } else {
            GLES30.glUniform4f(baseUniforms.inputUvBounds, halfX, halfY, 1f - halfX, 1f - halfY)
        }

        GLES30.glUniform4f(
            baseUniforms.spectralTileAndTau,
            stockIdx.toFloat(),
            params.colorFilter.spectralRowIndex.toFloat(),
            tau81,
            if (use81WL) 1f else 0f
        )
        GLES30.glUniform4f(
            baseUniforms.hdCore,
            params.blackFloor, params.whiteCeil, params.pivotEV, params.baseContrast
        )
        GLES30.glUniform4f(
            baseUniforms.hdCurveAndOffsets,
            params.nu, params.eps, params.grade, params.highlights
        )
        GLES30.glUniform4f(
            baseUniforms.shadowsAndHalThresh,
            params.shadows, effHalThresh, 0f, 0f
        )
        GLES30.glUniform4f(
            baseUniforms.darkroomCraft,
            params.chemistryMode.shaderIndex,
            if (params.showZoneMap) 1f else 0f,
            1f,
            params.grainLumaMode.shaderIndex
        )
        uploadDodgeBurnUniforms(baseUniforms.dodgeBurn, params, showMask = false)
        drawQuad(quadBuffer)

        // PASS 2: Dual-Radius Separable 9-Tap Gaussian Halation Pyramid (1/4 narrow + 1/8 wide)
        if (halActive) {
            val qW = max(safeW / 4, 2)
            val qH = max(safeH / 4, 2)
            val eW = max(safeW / 8, 2)
            val eH = max(safeH / 8, 2)

            val shortEdge = min(safeW, safeH).toFloat()
            val sigma1Px = max(effHalRadius * shortEdge, 1.5f)
            // Keep Pass 2a (base -> 1/4 res) strictly Nyquist-bandlimited (<= 5.5 full-res px/tap; <= 2.2px for razor-crisp ST star cores)
            val narrowCap = if (isStarFilter) 2.2f else 5.5f
            val narrowStepPx = minOf(sigma1Px / 2.2f, narrowCap)
            val narrowStepX = narrowStepPx / safeW.toFloat()
            val narrowStepY = narrowStepPx / safeH.toFloat()
            val wideStepPx = minOf(sigma1Px * 2.5f / 2.2f, 13.0f)
            val wideStepX = wideStepPx / safeW.toFloat()
            val wideStepY = wideStepPx / safeH.toFloat()

            fun runBlur(srcTex: Int, dstFbo: Int, w: Int, h: Int, stepX: Float, stepY: Float, useGreen: Boolean) {
                GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, dstFbo)
                GLES30.glViewport(0, 0, w, h)
                GLES30.glUseProgram(blurProgram)
                GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, srcTex)
                GLES30.glUniform1i(blurLocations.sourceTexture, 0)
                GLES30.glUniform2f(blurLocations.texelStep, stepX, stepY)
                GLES30.glUniform1f(blurLocations.useGreenChannel, if (useGreen) 1f else 0f)
                drawQuad(screenQuad)
            }

            runBlur(texs[0], fbos[1], qW, qH, narrowStepX, 0f, true)
            runBlur(texs[1], fbos[2], qW, qH, 0f, narrowStepY, false)
            runBlur(texs[2], fbos[3], eW, eH, wideStepX, 0f, false)
            runBlur(texs[3], fbos[4], eW, eH, 0f, wideStepY, false)
            // Nyquist-safe tightly-overlapping 1/8-res cascaded Gaussian passes for silky, isotropic Black-Mist bloom
            if (effHalRadius > 0.020f) {
                val scale = (effHalRadius / 0.020f).coerceIn(1.0f, 2.8f)
                val basePasses = when {
                    effHalRadius > 0.044f -> 4
                    effHalRadius > 0.032f -> 3
                    else -> 2
                }
                val passes = min(basePasses, max(1, maxHalationCascades))
                for (pIdx in 0 until passes) {
                    val mult = (1.15f + pIdx * 0.28f) * (1.0f + (scale - 1.0f) * 0.25f).coerceAtMost(1.45f)
                    val stepX = wideStepX * mult
                    val stepY = wideStepY * mult
                    runBlur(texs[4], fbos[3], eW, eH, stepX, 0f, false)
                    runBlur(texs[3], fbos[4], eW, eH, 0f, stepY, false)
                }
            }
        }

        // PASS 3: Full-res Composite (MTF DoG Acutance -> Linear Halation -> Exposure-Coupled Organic Grain -> 3-Zone Toning)
        GLES30.glBindFramebuffer(GLES30.GL_FRAMEBUFFER, targetFbo)
        GLES30.glViewport(0, 0, safeW, safeH)
        GLES30.glUseProgram(compositeProgram)

        GLES30.glActiveTexture(GLES30.GL_TEXTURE0)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texs[0])
        GLES30.glUniform1i(compositeLocations.baseTexture, 0)

        GLES30.glActiveTexture(GLES30.GL_TEXTURE1)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texs[2])
        GLES30.glUniform1i(compositeLocations.halationNarrowTexture, 1)

        GLES30.glActiveTexture(GLES30.GL_TEXTURE2)
        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texs[4])
        GLES30.glUniform1i(compositeLocations.halationWideTexture, 2)

        GLES30.glUniform4f(
            compositeLocations.acutanceAndHalation,
            effAcutance, params.acutanceRadius, effHalGlow, if (halActive) 1f else 0f
        )
        GLES30.glUniform4f(
            compositeLocations.grainParams,
            params.grainStrength,
            params.grainSize * max(params.exportGrainScaleBoost, 0.5f),
            params.grainClumpMix,
            params.grainShadowFloor
        )
        GLES30.glUniform4f(
            compositeLocations.grainSeedAndZoom,
            params.grain, effectiveGrainSeed, params.zoom, params.vignetteStrength
        )
        GLES30.glUniform4f(
            compositeLocations.panAndSizes,
            params.panX, params.panY, max(srcWidth, 1).toFloat(), max(srcHeight, 1).toFloat()
        )
        GLES30.glUniform2f(
            compositeLocations.viewSize,
            safeW.toFloat(), safeH.toFloat()
        )
        val t = params.paperTone
        val bt = params.baseTint
        GLES30.glUniform4f(
            compositeLocations.toneShadowAndDmax,
            t.shadowR * bt.shadowR, t.shadowG * bt.shadowG, t.shadowB * bt.shadowB, t.seleniumDmaxBoost
        )
        GLES30.glUniform4f(
            compositeLocations.toneMid,
            t.midR * bt.midR, t.midG * bt.midG, t.midB * bt.midB, 0f
        )
        GLES30.glUniform4f(
            compositeLocations.toneHigh,
            t.highR * bt.highR, t.highG * bt.highG, t.highB * bt.highB, 0f
        )
        val baseSoftness = if (params.isRawOpticalSource) {
            minOf(params.filmSoftness * 0.35f, 0.12f)
        } else {
            params.filmSoftness
        }
        val effectiveSoftness = if (isBlackMist) {
            minOf(maxOf(baseSoftness + 0.18f, 0.18f), 0.46f)
        } else {
            baseSoftness
        }
        GLES30.glUniform4f(
            compositeLocations.emulsionCraft,
            effectiveSoftness,
            params.callierQ,
            params.grainMorphology,
            if (params.showHighlightZebra) 1f else 0f
        )
        GLES30.glUniform4f(
            compositeLocations.darkroomCraft,
            params.chemistryMode.shaderIndex,
            if (params.showZoneMap) 1f else 0f,
            if (isLivePreview) 2f else 1f,
            params.grainLumaMode.shaderIndex
        )
        GLES30.glUniform4f(
            compositeLocations.opticalAperture,
            params.opticalApertureMode.bokehStrength,
            params.opticalFocusX,
            params.opticalFocusY,
            params.opticalApertureMode.deepClarityBoost
        )
        GLES30.glUniform4f(
            compositeLocations.spectralTileAndTau,
            stockIdx.toFloat(),
            params.colorFilter.spectralRowIndex.toFloat(),
            tau81,
            if (use81WL) 1f else 0f
        )
        uploadDodgeBurnUniforms(compositeLocations.dodgeBurn, params, showMask = params.showDodgeBurnMask)
        drawQuad(screenQuad)
        return true
    }

    private fun drawQuad(buf: FloatBuffer) {
        buf.position(0)
        GLES30.glEnableVertexAttribArray(0)
        GLES30.glVertexAttribPointer(0, 2, GLES30.GL_FLOAT, false, 16, buf)

        buf.position(2)
        GLES30.glEnableVertexAttribArray(1)
        GLES30.glVertexAttribPointer(1, 2, GLES30.GL_FLOAT, false, 16, buf)

        GLES30.glDrawArrays(GLES30.GL_TRIANGLE_STRIP, 0, 4)

        GLES30.glDisableVertexAttribArray(0)
        GLES30.glDisableVertexAttribArray(1)
    }

    private fun deleteFbos() {
        if (fbos[0] != 0) {
            GLES30.glDeleteFramebuffers(5, fbos, 0)
            fbos.fill(0)
        }
        if (texs[0] != 0) {
            GLES30.glDeleteTextures(5, texs, 0)
            texs.fill(0)
        }
        fboW = 0
        fboH = 0
    }

    fun release() {
        deleteFbos()
        if (spectralAtlasTexId != 0) {
            GLES30.glDeleteTextures(1, intArrayOf(spectralAtlasTexId), 0)
            spectralAtlasTexId = 0
        }
        isSpectralAtlasLoaded = false
        for (p in intArrayOf(bypassProgram2D, bypassProgramOes, baseProgram2D, baseProgramOes, blurProgram, compositeProgram)) {
            if (p != 0) GLES30.glDeleteProgram(p)
        }
        bypassProgram2D = 0
        bypassProgramOes = 0
        baseProgram2D = 0
        baseProgramOes = 0
        clearUniformLocations()
        blurProgram = 0
        compositeProgram = 0
    }

    companion object {
        fun compileShader(type: Int, source: String): Int {
            val shader = GLES30.glCreateShader(type)
            GLES30.glShaderSource(shader, source)
            GLES30.glCompileShader(shader)
            val status = IntArray(1)
            GLES30.glGetShaderiv(shader, GLES30.GL_COMPILE_STATUS, status, 0)
            if (status[0] == 0) {
                GLES30.glDeleteShader(shader)
                return 0
            }
            return shader
        }

        fun createProgram(vertexSource: String, fragmentSource: String): Int {
            val vs = compileShader(GLES30.GL_VERTEX_SHADER, vertexSource)
            val fs = compileShader(GLES30.GL_FRAGMENT_SHADER, fragmentSource)
            if (vs == 0 || fs == 0) return 0
            val program = GLES30.glCreateProgram()
            GLES30.glAttachShader(program, vs)
            GLES30.glAttachShader(program, fs)
            GLES30.glLinkProgram(program)
            GLES30.glDeleteShader(vs)
            GLES30.glDeleteShader(fs)
            val status = IntArray(1)
            GLES30.glGetProgramiv(program, GLES30.GL_LINK_STATUS, status, 0)
            if (status[0] == 0) {
                GLES30.glDeleteProgram(program)
                return 0
            }
            return program
        }
    }
}
