package com.plata.darkroom.camera

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.ImageFormat
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.TotalCaptureResult
import android.media.ImageReader
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.PowerManager
import android.util.Range
import android.util.Rational
import android.util.Size
import android.view.Surface
import com.plata.darkroom.model.CameraFlashMode
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.roundToInt

class Camera2Controller(
    private val context: Context,
    private val onPreviewSizeSelected: (Int, Int) -> Unit,
    private val onTelemetryUpdate: (iso: Int, shutterLabel: String) -> Unit,
    private val onJpegCaptured: (ByteArray) -> Unit,
    private val onCameraError: (String) -> Unit
) {

    private var cameraThread: HandlerThread? = null
    private var cameraHandler: Handler? = null
    private var cameraDevice: CameraDevice? = null
    private var captureSession: CameraCaptureSession? = null
    private var imageReader: ImageReader? = null
    private var previewSurface: Surface? = null
    private var activeSurfaceTexture: SurfaceTexture? = null
    private var isStarting = false

    private var aeCompRange: Range<Int> = Range(0, 0)
    private var aeCompStep: Rational = Rational(1, 3)
    private var isFlashAvailable: Boolean = false
    private var sensorOrientation: Int = 90

    @Volatile
    var flashMode: CameraFlashMode = CameraFlashMode.AUTO

    @Volatile
    var exposureBiasEV: Float = 0.0f

    @Volatile
    var isAeLocked: Boolean = false

    /** True when live shutter speed is slower than 1/30s (used to omit rear-curtain haptic pulse for OIS safety). */
    @Volatile
    var isSlowShutter: Boolean = false

    /** Latest valid ADPF thermal headroom [0.0..1.0+] polled safely at >=10s intervals. */
    @Volatile
    var latestThermalHeadroom: Float = Float.NaN

    private val isCapturing = AtomicBoolean(false)
    private var lastTelemetryMs: Long = 0L
    private var lastThermalPollMs: Long = 0L

    @SuppressLint("MissingPermission")
    fun start(surfaceTexture: SurfaceTexture) {
        if (surfaceTexture.isReleased) return
        if (activeSurfaceTexture === surfaceTexture && (isStarting || cameraDevice != null)) return
        // If returning to camera with a brand-new SurfaceTexture, cleanly tear down any stale session first
        if (activeSurfaceTexture !== surfaceTexture && (isStarting || cameraDevice != null)) {
            stop()
        }
        activeSurfaceTexture = surfaceTexture
        isStarting = true

        val thread = HandlerThread("PlataCamera2Thread").also { it.start() }
        cameraThread = thread
        cameraHandler = Handler(thread.looper)

        val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val cameraId = selectBackCameraId(manager)
        if (cameraId == null) {
            isStarting = false
            onCameraError("未检测到可用后置镜头，已切换至底片模式")
            return
        }

        val characteristics = manager.getCameraCharacteristics(cameraId)
        aeCompRange = characteristics.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE) ?: Range(0, 0)
        aeCompStep = characteristics.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP) ?: Rational(1, 3)
        isFlashAvailable = characteristics.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
        sensorOrientation = characteristics.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90

        val map = characteristics.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        val previewSize = chooseOptimalSize(
            map?.getOutputSizes(SurfaceTexture::class.java) ?: arrayOf(Size(1280, 960)),
            maxWidth = 1440,
            maxHeight = 1080
        )
        val captureSize = chooseOptimalSize(
            map?.getOutputSizes(ImageFormat.JPEG) ?: arrayOf(Size(2560, 1920)),
            maxWidth = 3264,
            maxHeight = 2448
        )

        surfaceTexture.setDefaultBufferSize(previewSize.width, previewSize.height)
        onPreviewSizeSelected(previewSize.width, previewSize.height)

        previewSurface = Surface(surfaceTexture)
        imageReader = ImageReader.newInstance(
            captureSize.width,
            captureSize.height,
            ImageFormat.JPEG,
            2
        ).apply {
            setOnImageAvailableListener({ reader ->
                val image = reader.acquireLatestImage() ?: return@setOnImageAvailableListener
                try {
                    val buffer = image.planes[0].buffer
                    val bytes = ByteArray(buffer.remaining())
                    buffer.get(bytes)
                    onJpegCaptured(bytes)
                } finally {
                    image.close()
                }
            }, cameraHandler)
        }

        runCatching {
            manager.openCamera(
                cameraId,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(camera: CameraDevice) {
                        isStarting = false
                        cameraDevice = camera
                        createSession(camera)
                    }

                    override fun onDisconnected(camera: CameraDevice) {
                        isStarting = false
                        camera.close()
                        cameraDevice = null
                    }

                    override fun onError(camera: CameraDevice, error: Int) {
                        isStarting = false
                        camera.close()
                        cameraDevice = null
                        onCameraError("相机硬件初始化失败 ($error)")
                    }
                },
                cameraHandler
            )
        }.onFailure {
            isStarting = false
            onCameraError("无法打开系统相机")
        }
    }

    fun updateExposureBias(ev: Float) {
        exposureBiasEV = ev.coerceIn(-2.0f, 2.0f)
        applyRepeatingPreviewRequest()
    }

    fun updateFlashMode(mode: CameraFlashMode) {
        flashMode = mode
        applyRepeatingPreviewRequest()
    }

    fun toggleAeLock(): Boolean {
        isAeLocked = !isAeLocked
        applyRepeatingPreviewRequest()
        return isAeLocked
    }

    private fun pollThermalHeadroomIfDue(nowMs: Long) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return
        if (nowMs - lastThermalPollMs < 10_000L) return
        lastThermalPollMs = nowMs
        runCatching {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            val headroom = pm?.getThermalHeadroom(10) ?: Float.NaN
            if (!headroom.isNaN()) {
                latestThermalHeadroom = headroom
            }
        }
    }

    private fun computeAeCompSteps(): Int {
        val step = aeCompStep.toFloat().takeIf { it > 0.001f } ?: (1f / 3f)
        val steps = (exposureBiasEV / step).roundToInt()
        return steps.coerceIn(aeCompRange.lower, aeCompRange.upper)
    }

    private fun configureAeAndFlash(builder: CaptureRequest.Builder, forStillCapture: Boolean) {
        builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
        builder.set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, computeAeCompSteps())
        builder.set(CaptureRequest.CONTROL_AE_LOCK, isAeLocked)
        if (isFlashAvailable) {
            when (flashMode) {
                CameraFlashMode.AUTO -> {
                    builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON_AUTO_FLASH)
                    builder.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_OFF)
                }
                CameraFlashMode.ON -> {
                    builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON_ALWAYS_FLASH)
                    if (forStillCapture) {
                        builder.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_SINGLE)
                    }
                }
                CameraFlashMode.OFF -> {
                    builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
                    builder.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_OFF)
                }
            }
        } else {
            builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
        }
    }

    private fun applyRepeatingPreviewRequest() {
        val camera = cameraDevice ?: return
        val session = captureSession ?: return
        val pSurface = previewSurface ?: return
        runCatching {
            val req = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                addTarget(pSurface)
                configureAeAndFlash(this, forStillCapture = false)
            }.build()
            session.setRepeatingRequest(req, previewCaptureCallback, cameraHandler)
        }
    }

    private val previewCaptureCallback = object : CameraCaptureSession.CaptureCallback() {
        override fun onCaptureCompleted(
            session: CameraCaptureSession,
            request: CaptureRequest,
            result: TotalCaptureResult
        ) {
            val now = System.currentTimeMillis()
            if (now - lastTelemetryMs < 260L) return
            lastTelemetryMs = now
            pollThermalHeadroomIfDue(now)

            val iso = result.get(TotalCaptureResult.SENSOR_SENSITIVITY) ?: 400
            val expNs = result.get(TotalCaptureResult.SENSOR_EXPOSURE_TIME) ?: 2_000_000L
            isSlowShutter = expNs > 33_333_333L
            val secs = expNs.toDouble() / 1_000_000_000.0
            val shutterLabel = if (secs >= 0.5) {
                String.format(java.util.Locale.US, "%.1fs", secs)
            } else {
                val denom = (1.0 / secs.coerceAtLeast(1e-5)).roundToInt().coerceAtLeast(1)
                "1/${denom}s"
            }
            onTelemetryUpdate(iso, shutterLabel)
        }
    }

    @Suppress("DEPRECATION")
    private fun createSession(camera: CameraDevice) {
        val pSurface = previewSurface ?: return
        val rSurface = imageReader?.surface ?: return
        runCatching {
            camera.createCaptureSession(
                listOf(pSurface, rSurface),
                object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(session: CameraCaptureSession) {
                        captureSession = session
                        applyRepeatingPreviewRequest()
                    }

                    override fun onConfigureFailed(session: CameraCaptureSession) {
                        onCameraError("取景通道配置失败")
                    }
                },
                cameraHandler
            )
        }
    }

    fun captureStillNegative(): Boolean {
        val camera = cameraDevice ?: return false
        val session = captureSession ?: return false
        val rSurface = imageReader?.surface ?: return false
        if (!isCapturing.compareAndSet(false, true)) return false
        return runCatching {
            val request = camera.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE).apply {
                addTarget(rSurface)
                configureAeAndFlash(this, forStillCapture = true)
                set(CaptureRequest.JPEG_QUALITY, 96.toByte())
                set(CaptureRequest.JPEG_ORIENTATION, sensorOrientation)
            }.build()
            session.capture(
                request,
                object : CameraCaptureSession.CaptureCallback() {
                    override fun onCaptureCompleted(
                        s: CameraCaptureSession,
                        req: CaptureRequest,
                        result: TotalCaptureResult
                    ) {
                        isCapturing.set(false)
                        // Re-assert repeating preview stream so Camera2 HAL never stalls after capture
                        applyRepeatingPreviewRequest()
                    }

                    override fun onCaptureFailed(
                        s: CameraCaptureSession,
                        req: CaptureRequest,
                        failure: android.hardware.camera2.CaptureFailure
                    ) {
                        isCapturing.set(false)
                        applyRepeatingPreviewRequest()
                    }
                },
                cameraHandler
            )
            true
        }.getOrElse {
            isCapturing.set(false)
            false
        }
    }

    fun stop() {
        isStarting = false
        isCapturing.set(false)
        activeSurfaceTexture = null
        runCatching { captureSession?.close() }
        captureSession = null
        runCatching { cameraDevice?.close() }
        cameraDevice = null
        runCatching { imageReader?.close() }
        imageReader = null
        runCatching { previewSurface?.release() }
        previewSurface = null
        cameraThread?.quitSafely()
        cameraThread = null
        cameraHandler = null
    }

    private fun selectBackCameraId(manager: CameraManager): String? {
        return runCatching {
            manager.cameraIdList.firstOrNull { id ->
                val facing = manager.getCameraCharacteristics(id)
                    .get(CameraCharacteristics.LENS_FACING)
                facing == CameraCharacteristics.LENS_FACING_BACK
            } ?: manager.cameraIdList.firstOrNull()
        }.getOrNull()
    }

    private fun chooseOptimalSize(sizes: Array<Size>, maxWidth: Int, maxHeight: Int): Size {
        val candidates = sizes.filter { it.width <= maxWidth && it.height <= maxHeight }
        val targetRatio = 4f / 3f
        return (candidates.ifEmpty { sizes.toList() })
            .minByOrNull { size ->
                val ratio = size.width.toFloat() / size.height.coerceAtLeast(1).toFloat()
                kotlin.math.abs(ratio - targetRatio) * 10000f - (size.width * size.height) / 100000f
            } ?: Size(1280, 960)
    }
}
