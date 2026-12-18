package com.plata.darkroom.gl

import android.content.Context
import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import android.opengl.GLES11Ext
import android.opengl.GLES30
import android.opengl.GLSurfaceView
import android.opengl.GLUtils
import android.opengl.Matrix
import com.plata.darkroom.model.AndroidPerformanceTier
import com.plata.darkroom.model.DarkroomParams
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10

class PlataGLRenderer(
    private val appContext: Context? = null,
    private val onSurfaceTextureReady: ((SurfaceTexture) -> Unit)? = null,
    private val onGpuRendererDetected: ((String) -> Unit)? = null,
    private val onFrameAvailable: (() -> Unit)? = null
) : GLSurfaceView.Renderer {

    private val paramsRef = AtomicReference(DarkroomParams())
    private val pendingBitmap = AtomicReference<Bitmap?>(null)
    private val staticBitmapUploadCache = StaticBitmapUploadCache<Bitmap>()
    private val bitmapLifecycleGeneration = AtomicLong(0L)
    private val liveFrameCounter = AtomicInteger(0)
    private val performanceTier: AndroidPerformanceTier = AndroidPerformanceTier.detect(appContext)

    @Volatile
    var useExternalCamera: Boolean = false

    private val hasNewCameraFrame = AtomicBoolean(false)

    private var surfaceWidth = 1
    private var surfaceHeight = 1
    private var bitmapWidth = 1
    private var bitmapHeight = 1
    private var cameraWidth = 4
    private var cameraHeight = 3

    private lateinit var pipeline: PlataGLPipeline
    private var texture2DId = 0
    private var textureOesId = 0
    private var cameraSurfaceTexture: SurfaceTexture? = null

    private val texMatrix = FloatArray(16)
    private val cropMatrix = FloatArray(16)
    // GL-thread-only scratch matrices for composing SurfaceTexture, rotation, and cover transforms.
    private val cameraInputMatrix = FloatArray(16)
    private val cameraRotationMatrix = FloatArray(16)
    private val rotatedCropMatrix = FloatArray(16)
    private var cachedCameraRotationDegrees = -1

    private val bitmapQuadVertices: FloatBuffer = ByteBuffer
        .allocateDirect(BITMAP_QUAD_DATA.size * 4)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer()
        .apply {
            put(BITMAP_QUAD_DATA)
            position(0)
        }

    private val cameraQuadVertices: FloatBuffer = ByteBuffer
        .allocateDirect(CAMERA_QUAD_DATA.size * 4)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer()
        .apply {
            put(CAMERA_QUAD_DATA)
            position(0)
        }

    @Volatile
    private var displayRotationDegrees: Int = 0

    fun setDisplayRotationDegrees(degrees: Int) {
        displayRotationDegrees = ((degrees % 360) + 360) % 360
    }

    fun updateParams(params: DarkroomParams) {
        paramsRef.set(params)
    }

    fun setBitmap(bitmap: Bitmap?) {
        if (bitmap != null && !bitmap.isRecycled) pendingBitmap.set(bitmap)
    }

    fun setCameraBufferSize(width: Int, height: Int) {
        if (width > 0 && height > 0) {
            cameraWidth = width
            cameraHeight = height
        }
    }

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        GLES30.glClearColor(0.035f, 0.035f, 0.043f, 1.0f)
        // Context recreation invalidates all GL names, including the cached same-size FBOs.
        // Do not delete the old names in the new context.
        pipeline = PlataGLPipeline(supportOes = true)
        val gpuName = pipeline.initPrograms(appContext)
        onGpuRendererDetected?.invoke(gpuName)

        val texIds = IntArray(2)
        GLES30.glGenTextures(2, texIds, 0)
        texture2DId = texIds[0]
        textureOesId = texIds[1]

        GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texture2DId)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_CLAMP_TO_EDGE)
        GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)

        GLES30.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureOesId)
        GLES30.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR)
        GLES30.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_CLAMP_TO_EDGE)
        GLES30.glTexParameteri(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE)

        // EGL may recreate the GL context while the renderer survives. The 2D texture is empty in
        // the new context, so restore its source through the latest-request slot without replacing
        // a newer bitmap already queued by Compose.
        val contextGeneration = bitmapLifecycleGeneration.get()
        val previousStaticBitmap = staticBitmapUploadCache.onContextCreated()
        if (contextGeneration == bitmapLifecycleGeneration.get() &&
            previousStaticBitmap != null && !previousStaticBitmap.isRecycled
        ) {
            pendingBitmap.compareAndSet(null, previousStaticBitmap)
        }

        if (onSurfaceTextureReady != null) {
            cameraSurfaceTexture?.let { stale ->
                runCatching {
                    stale.setOnFrameAvailableListener(null)
                    stale.release()
                }
            }
            hasNewCameraFrame.set(false)
            val st = SurfaceTexture(textureOesId)
            st.setOnFrameAvailableListener {
                hasNewCameraFrame.set(true)
                liveFrameCounter.incrementAndGet()
                onFrameAvailable?.invoke()
            }
            cameraSurfaceTexture = st
            onSurfaceTextureReady.invoke(st)
        }
    }

    override fun onSurfaceChanged(gl: GL10?, width: Int, height: Int) {
        surfaceWidth = width.coerceAtLeast(1)
        surfaceHeight = height.coerceAtLeast(1)
        GLES30.glViewport(0, 0, surfaceWidth, surfaceHeight)
    }

    override fun onDrawFrame(gl: GL10?) {
        GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT)

        val bmp = pendingBitmap.getAndSet(null)
        if (bmp != null && !bmp.isRecycled) {
            val maxEdge = performanceTier.darkroomPreviewMaxEdge
            val longest = maxOf(bmp.width, bmp.height)
            val scaleRatio = if (longest > maxEdge && longest > 0) {
                maxEdge.toFloat() / longest.toFloat()
            } else {
                1f
            }
            val targetWidth = if (scaleRatio < 1f) {
                (bmp.width * scaleRatio).toInt().coerceAtLeast(1)
            } else {
                bmp.width
            }
            val targetHeight = if (scaleRatio < 1f) {
                (bmp.height * scaleRatio).toInt().coerceAtLeast(1)
            } else {
                bmp.height
            }
            val sourceGenerationId = bmp.generationId
            if (staticBitmapUploadCache.needsUpload(bmp, sourceGenerationId, targetWidth, targetHeight)) {
                val uploadBmp = if (scaleRatio < 1f) {
                    Bitmap.createScaledBitmap(bmp, targetWidth, targetHeight, true)
                } else {
                    bmp
                }
                // A failed replacement must not leave the old bitmap marked as resident.
                staticBitmapUploadCache.clear()
                val uploadGeneration = bitmapLifecycleGeneration.get()
                val uploadSucceeded = try {
                    GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, texture2DId)
                    GLUtils.texImage2D(GLES30.GL_TEXTURE_2D, 0, uploadBmp, 0)
                    GLES30.glGetError() == GLES30.GL_NO_ERROR
                } finally {
                    if (uploadBmp !== bmp) {
                        uploadBmp.recycle()
                    }
                }
                if (uploadSucceeded) {
                    bitmapWidth = targetWidth
                    bitmapHeight = targetHeight
                    if (uploadGeneration == bitmapLifecycleGeneration.get()) {
                        staticBitmapUploadCache.recordUpload(bmp, sourceGenerationId, targetWidth, targetHeight)
                    }
                }
            }
        }

        val params = paramsRef.get()
        val drawOes = useExternalCamera && cameraSurfaceTexture != null && cameraSurfaceTexture?.isReleased == false

        val rotDeg = if (drawOes) displayRotationDegrees else 0
        val isLandscapeOes = drawOes && ((rotDeg % 180) == 90)
        if (drawOes) {
            val st = cameraSurfaceTexture ?: return
            if (hasNewCameraFrame.getAndSet(false)) {
                runCatching { st.updateTexImage() }
            }
            st.getTransformMatrix(cameraInputMatrix)
            val srcAspect = if (isLandscapeOes) {
                cameraWidth.toFloat() / cameraHeight.coerceAtLeast(1).toFloat()
            } else {
                cameraHeight.toFloat() / cameraWidth.coerceAtLeast(1).toFloat()
            }
            computeCoverTransformMatrix(
                sourceAspect = srcAspect,
                targetAspect = surfaceWidth.toFloat() / surfaceHeight.coerceAtLeast(1).toFloat(),
                zoom = 1.0f,
                panX = 0f,
                panY = 0f,
                outMatrix = cropMatrix
            )
            if (rotDeg != 0) {
                if (cachedCameraRotationDegrees != rotDeg) {
                    Matrix.setIdentityM(cameraRotationMatrix, 0)
                    Matrix.translateM(cameraRotationMatrix, 0, 0.5f, 0.5f, 0f)
                    // SurfaceTexture.getTransformMatrix already produces portrait UV space.
                    Matrix.rotateM(cameraRotationMatrix, 0, -rotDeg.toFloat(), 0f, 0f, 1f)
                    Matrix.translateM(cameraRotationMatrix, 0, -0.5f, -0.5f, 0f)
                    cachedCameraRotationDegrees = rotDeg
                }
                Matrix.multiplyMM(rotatedCropMatrix, 0, cameraRotationMatrix, 0, cropMatrix, 0)
                Matrix.multiplyMM(texMatrix, 0, cameraInputMatrix, 0, rotatedCropMatrix, 0)
            } else {
                Matrix.multiplyMM(texMatrix, 0, cameraInputMatrix, 0, cropMatrix, 0)
            }
        } else {
            computeCoverTransformMatrix(
                sourceAspect = bitmapWidth.toFloat() / bitmapHeight.coerceAtLeast(1).toFloat(),
                targetAspect = surfaceWidth.toFloat() / surfaceHeight.coerceAtLeast(1).toFloat(),
                zoom = params.zoom,
                panX = params.panX,
                panY = params.panY,
                straightenDegrees = params.straightenDegrees,
                outMatrix = texMatrix
            )
        }

        // Dynamic live camera photon-shot seed vs negative-locked static seed in Darkroom & Catalog
        val effectiveSeed = if (drawOes) {
            val idx = (liveFrameCounter.get() and 0x7FFFFFFF) % 997 + 1
            idx * 1.6180339f
        } else {
            params.grainSeed
        }

        pipeline.render(
            sourceTextureId = if (drawOes) textureOesId else texture2DId,
            isExternalOes = drawOes,
            texMatrix = texMatrix,
            quadBuffer = if (drawOes) cameraQuadVertices else bitmapQuadVertices,
            srcWidth = if (drawOes) (if (isLandscapeOes) cameraWidth else cameraHeight) else bitmapWidth,
            srcHeight = if (drawOes) (if (isLandscapeOes) cameraHeight else cameraWidth) else bitmapHeight,
            targetWidth = surfaceWidth,
            targetHeight = surfaceHeight,
            params = params,
            effectiveGrainSeed = effectiveSeed,
            targetFbo = 0,
            maxHalationCascades = if (drawOes) performanceTier.liveHalationMaxCascades else 4,
            isLivePreview = drawOes
        )
    }

    fun release() {
        bitmapLifecycleGeneration.incrementAndGet()
        pendingBitmap.set(null)
        staticBitmapUploadCache.clear()
        cameraSurfaceTexture?.release()
        cameraSurfaceTexture = null
        if (::pipeline.isInitialized) pipeline.release()
    }

    private fun computeCoverTransformMatrix(
        sourceAspect: Float,
        targetAspect: Float,
        zoom: Float,
        panX: Float,
        panY: Float,
        straightenDegrees: Float = 0f,
        outMatrix: FloatArray
    ) {
        fillCoverTransformMatrix(
            sourceAspect = sourceAspect,
            targetAspect = targetAspect,
            zoom = zoom,
            panX = panX,
            panY = panY,
            straightenDegrees = straightenDegrees,
            outMatrix = outMatrix
        )
    }

    companion object {
        /**
         * Pure OpenGL column-major 4×4 UV transform matrix supporting cover-crop, zoom, pan, AND
         * in-shader straighten rotation (required because Android `GLSurfaceView`/`SurfaceView`
         * silently ignores Compose `Modifier.graphicsLayer { rotationZ; scaleX; scaleY }`).
         * Matches `PrintCropTransform.inverseMapViewportPoint` & `PlataOffscreenExporter.transformNegativeForPrint` 1:1.
         */
        internal fun fillCoverTransformMatrix(
            sourceAspect: Float,
            targetAspect: Float,
            zoom: Float,
            panX: Float,
            panY: Float,
            straightenDegrees: Float = 0f,
            outMatrix: FloatArray
        ) {
            val safeSrc = sourceAspect.coerceAtLeast(0.01f)
            val rv = targetAspect.coerceAtLeast(0.01f)
            val scaleX = if (safeSrc > rv) rv / safeSrc else 1f
            val scaleY = if (safeSrc < rv) safeSrc / rv else 1f
            val safeZoom = zoom.coerceAtLeast(1f)

            val rad = straightenDegrees.toDouble() * kotlin.math.PI / 180.0
            val c = kotlin.math.cos(rad).toFloat()
            val s = kotlin.math.sin(rad).toFloat()

            val sxz = scaleX / safeZoom
            val syz = scaleY / safeZoom
            val m00 = sxz * c
            val m01 = sxz * (s / rv)
            val m10 = syz * (-s * rv)
            val m11 = syz * c
            val tx = (0.5f - panX) - 0.5f * (m00 + m01)
            val ty = (0.5f - panY) - 0.5f * (m10 + m11)

            outMatrix[0] = m00; outMatrix[1] = m10; outMatrix[2] = 0f;  outMatrix[3] = 0f
            outMatrix[4] = m01; outMatrix[5] = m11; outMatrix[6] = 0f;  outMatrix[7] = 0f
            outMatrix[8] = 0f;  outMatrix[9] = 0f;  outMatrix[10] = 1f; outMatrix[11] = 0f
            outMatrix[12] = tx; outMatrix[13] = ty; outMatrix[14] = 0f; outMatrix[15] = 1f
        }
        /**
         * Pure UV rotation verification helper matching `Matrix.rotateM(..., -displayRotationDegrees, 0, 0, 1)`
         * around (0.5, 0.5) so portrait SurfaceTexture UVs stay 100% upright in ROTATION_0 / 90 / 180 / 270.
         */
        fun mapScreenUvToPortraitCameraUv(u: Float, v: Float, displayRotationDegrees: Int): Pair<Float, Float> {
            val angleRad = Math.toRadians((-((displayRotationDegrees % 360) + 360) % 360).toDouble())
            val cosA = kotlin.math.cos(angleRad).toFloat()
            val sinA = kotlin.math.sin(angleRad).toFloat()
            val dx = u - 0.5f
            val dy = v - 0.5f
            val rx = dx * cosA - dy * sinA + 0.5f
            val ry = dx * sinA + dy * cosA + 0.5f
            return rx to ry
        }

        // Android Bitmap has top-left origin -> flip V for upright GL display
        private val BITMAP_QUAD_DATA = floatArrayOf(
            -1f, -1f, 0f, 1f,
             1f, -1f, 1f, 1f,
            -1f,  1f, 0f, 0f,
             1f,  1f, 1f, 0f
        )

        // Camera2 SurfaceTexture.getTransformMatrix already accounts for vertical orientation -> standard GL bottom-left UVs
        private val CAMERA_QUAD_DATA = floatArrayOf(
            -1f, -1f, 0f, 0f,
             1f, -1f, 1f, 0f,
            -1f,  1f, 0f, 1f,
             1f,  1f, 1f, 1f
        )
    }
}
