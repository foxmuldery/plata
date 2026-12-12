package com.plata.darkroom.camera

import android.Manifest
import android.annotation.SuppressLint
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.ImageFormat
import android.graphics.Rect
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.hardware.camera2.DngCreator
import android.hardware.camera2.TotalCaptureResult
import android.hardware.camera2.params.MeteringRectangle
import android.media.Image
import android.media.ImageReader
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import android.provider.MediaStore
import android.util.Range
import android.util.Rational
import android.util.Size
import android.view.Surface
import androidx.core.content.ContextCompat
import androidx.exifinterface.media.ExifInterface
import com.plata.darkroom.model.AdaptiveFocalStop
import com.plata.darkroom.model.CameraFlashMode
import com.plata.darkroom.model.CaptureSourceMode
import com.plata.darkroom.model.HardwarePipelineTier
import com.plata.darkroom.model.ShutterSpeedMode
import com.plata.darkroom.model.SnapFocusMode
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.roundToInt

class Camera2Controller(
    private val context: Context,
    private val onPreviewSizeSelected: (Int, Int) -> Unit,
    private val onTelemetryUpdate: (iso: Int, shutterLabel: String) -> Unit,
    private val onJpegCaptured: (ByteArray) -> Unit,
    private val onCameraError: (String) -> Unit,
    private val onCameraSuspended: (String) -> Unit = {},
    private val onRawDngSaved: (String) -> Unit = {},
    private val onRawFallbackBanner: (String) -> Unit = {},
    private val onCapabilitiesDetected: (rawSupported: Boolean, minFocusDiopters: Float) -> Unit = { _, _ -> },
    private val onFocalCapabilitiesDetected: (nativeStops: List<AdaptiveFocalStop>, classicStops: List<AdaptiveFocalStop>, summary: String) -> Unit = { _, _, _ -> },
    // 【新增每帧原片归档回调】将当前快门在 Camera2 层的真实 DNG 落盘决策随 JPEG 字节流一并回调，
    // 消除 MainActivity 仅凭整机静态 isRawSensorSupported 判断导致的夜拍/连拍/副摄/温控场景漏存彩色原片缺陷。
    private val onJpegCapturedWithPlan: ((jpegBytes: ByteArray, archiveColorJpegFallback: Boolean) -> Unit)? = null
) {

    @Volatile
    private var cameraHandler: Handler? = null
    @Volatile
    private var activeCharacteristics: CameraCharacteristics? = null
    private val lifecycle = Camera2LifecycleCoordinator<
        CameraDevice,
        CameraCaptureSession,
        ImageReader,
        ImageReader,
        Surface,
        HandlerThread,
        Runnable
    >(maxTransientRetries = 2, baseRetryDelayMs = 280L)

    private var aeCompRange: Range<Int> = Range(0, 0)
    private var aeCompStep: Rational = Rational(1, 3)
    private var zoomRatioRange: Range<Float> = Range(1.0f, 4.0f)
    private var sensorIsoRange: Range<Int> = Range(50, 3200)
    private var sensorExposureRangeNs: Range<Long> = Range(100_000L, 500_000_000L)
    private var supportsManualAeOff: Boolean = false
    private var isFlashAvailable: Boolean = false
    val hardwareTier: HardwarePipelineTier = HardwarePipelineTier.detect(context)

    @Volatile
    var activeZoomRatio: Float = 1.0f

    @Volatile
    var shutterSpeedMode: ShutterSpeedMode = ShutterSpeedMode.AUTO

    @Volatile
    var isVirtualNDActive: Boolean = false

    @Volatile
    var isFrontCamera: Boolean = false
        private set

    private var lastAutoIsoBaseline: Int = 200
    private var lastAutoExpBaselineNs: Long = 4_000_000L
    private var lastCaptureTimestampMs: Long = 0L
    private var sensorOrientation: Int = 90
    private var minFocusDistanceDiopters: Float = 0f
    private var sensorActiveArray: Rect? = null
    private var maxAfRegions: Int = 0
    private var maxAeRegions: Int = 0
    @Volatile
    private var activeMeteringRect: MeteringRectangle? = null

    @Volatile
    var isRawSupported: Boolean = false

    @Volatile
    var flashMode: CameraFlashMode = CameraFlashMode.AUTO

    @Volatile
    var snapFocusMode: SnapFocusMode = SnapFocusMode.AF

    /** Optional diopter override (1/m) used while Super-Snap dark-field console is active. */
    @Volatile
    var superSnapFocusDiopters: Float? = null
        private set

    @Volatile
    var lastExposureTimeNs: Long = 2_000_000L

    @Volatile
    var displayRotationDegrees: Int = 0

    fun effectiveCaptureOrientationDegrees(): Int =
        if (isFrontCamera) {
            ((sensorOrientation + displayRotationDegrees) % 360 + 360) % 360
        } else {
            ((sensorOrientation - displayRotationDegrees) % 360 + 360) % 360
        }

    fun toggleCameraPosition(): Boolean {
        val st = lifecycle.currentActiveSurfaceToken() as? SurfaceTexture
        isFrontCamera = !isFrontCamera
        shutterSpeedMode = ShutterSpeedMode.AUTO
        isVirtualNDActive = false
        if (st != null && !st.isReleased) {
            stop()
            start(st)
        }
        return isFrontCamera
    }

    @Volatile
    var captureSourceMode: CaptureSourceMode = CaptureSourceMode.AUTO_RAW

    @Volatile
    var saveRawDngToGallery: Boolean = true

    @Volatile
    var exposureBiasEV: Float = 0.0f

    @Volatile
    var isAeLocked: Boolean = false

    /** True when live shutter speed is slower than 1/30s (used to omit rear-curtain haptic pulse for OIS safety). */
    @Volatile
    var isSlowShutter: Boolean = false

    @Volatile
    var lastLiveIso: Int = 400

    /** Latest valid ADPF thermal headroom [0.0..1.0+] polled safely at >=10s intervals. */
    @Volatile
    var latestThermalHeadroom: Float = Float.NaN

    private val isCapturing = AtomicBoolean(false)
    private val inFlightDngWrites = AtomicInteger(0)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val dngWriteExecutor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "PlataDngWriter").apply { isDaemon = true }
    }
    private var lastTelemetryMs: Long = 0L
    private var lastThermalPollMs: Long = 0L

    private data class ParkedRawImage(val image: Image, val arrivedMs: Long, val generation: Long)
    private data class ParkedRawResult(val result: TotalCaptureResult, val arrivedMs: Long, val generation: Long)
    private data class RawWriteSnapshot(
        val characteristics: CameraCharacteristics,
        val captureOrientationDeg: Int,
        val generation: Long,
        // 【状态快照契约】固化按下快门瞬间的原片保存意愿，防止快门后立即切换设置开关产生跨线程竞态
        val saveDngToGallery: Boolean
    )

    private val rawSyncLock = Any()
    private val pendingRawImages = LinkedHashMap<Long, ParkedRawImage>()
    private val pendingRawResults = LinkedHashMap<Long, ParkedRawResult>()
    // 【每帧彩色 JPEG 兜底计划队列】受 rawSyncLock 保护，严格按快门 FIFO 顺序将 needsColorJpegFallback 传递给 JPEG ImageReader
    private val pendingJpegColorFallbackQueue = ArrayDeque<Boolean>()
    @Volatile
    var lastRawFallbackReason: String? = null
        private set

    @SuppressLint("MissingPermission")
    fun start(surfaceTexture: SurfaceTexture) {
        startInternal(surfaceTexture, resetRetries = true, expectedRetrySessionGen = null)
    }

    private fun hasCameraPermission(): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

    private fun disposeResources(
        resources: Camera2LifecycleCoordinator.ResourceSet<
            CameraDevice,
            CameraCaptureSession,
            ImageReader,
            ImageReader,
            Surface,
            HandlerThread
        >,
        cancelledRetry: Runnable? = null
    ) {
        cancelledRetry?.let { mainHandler.removeCallbacks(it) }
        val deadLooper = resources.handlerThread?.looper
        if (deadLooper != null && cameraHandler?.looper === deadLooper) {
            cameraHandler = null
        }
        runCatching { resources.session?.close() }
        runCatching { resources.device?.close() }
        runCatching { resources.imageReader?.close() }
        runCatching { resources.rawImageReader?.close() }
        runCatching { resources.previewSurface?.release() }
        resources.handlerThread?.quitSafely()
    }

    private fun handleFailureOrError(
        startGen: Long,
        surfaceTexture: SurfaceTexture,
        isTransient: Boolean,
        incomingDevice: CameraDevice?,
        retryStatusMessage: (Int) -> String,
        suspendedMessage: String,
        fatalMessage: String
    ) {
        val decision = lifecycle.onFailureOrError(
            expectedSessionGen = startGen,
            isTransient = isTransient,
            isSurfaceReleased = surfaceTexture.isReleased,
            hasPermission = hasCameraPermission(),
            incomingDevice = incomingDevice
        )
        when (decision) {
            is Camera2LifecycleCoordinator.FailureDecision.Ignored -> {
                runCatching { decision.staleDeviceOnly?.close() }
            }
            is Camera2LifecycleCoordinator.FailureDecision.ScheduleRetry -> {
                isCapturing.set(false)
                clearPendingRawBuffers()
                disposeResources(decision.resourcesToDispose, decision.cancelledRetry)
                val retryTask = Runnable {
                    startInternal(
                        surfaceTexture = surfaceTexture,
                        resetRetries = false,
                        expectedRetrySessionGen = decision.expectedSessionGen
                    )
                }
                if (lifecycle.registerPendingRetry(decision.expectedSessionGen, retryTask)) {
                    mainHandler.postDelayed(retryTask, decision.delayMs)
                    onCameraSuspended(retryStatusMessage(decision.attemptNumber))
                }
            }
            is Camera2LifecycleCoordinator.FailureDecision.Suspended -> {
                isCapturing.set(false)
                clearPendingRawBuffers()
                disposeResources(decision.resourcesToDispose, decision.cancelledRetry)
                onCameraSuspended(suspendedMessage)
            }
            is Camera2LifecycleCoordinator.FailureDecision.Fatal -> {
                isCapturing.set(false)
                clearPendingRawBuffers()
                disposeResources(decision.resourcesToDispose, decision.cancelledRetry)
                onCameraError(fatalMessage)
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun startInternal(
        surfaceTexture: SurfaceTexture,
        resetRetries: Boolean,
        expectedRetrySessionGen: Long?
    ) {
        val outcome = lifecycle.beginStart(
            surfaceToken = surfaceTexture,
            hasPermission = hasCameraPermission(),
            isSurfaceReleased = surfaceTexture.isReleased,
            resetRetries = resetRetries,
            expectedRetrySessionGen = expectedRetrySessionGen
        )
        if (outcome.shouldClearPendingRaw) {
            isCapturing.set(false)
            clearPendingRawBuffers()
        }
        if (!outcome.staleResourcesToDispose.isEmpty() || outcome.cancelledRetry != null) {
            disposeResources(outcome.staleResourcesToDispose, outcome.cancelledRetry)
        }
        val ticket = outcome.ticket ?: return
        val startGen = ticket.sessionGen
        val readerCaptureGen = ticket.captureGen

        val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val cameraId = selectCameraId(manager, isFrontCamera)
        if (cameraId == null) {
            disposeResources(lifecycle.abortStartBeforeOpen(startGen))
            onCameraError("未检测到可用镜头，已切换至底片模式")
            return
        }

        val thread = HandlerThread("PlataCamera2Thread").also { it.start() }
        val localHandler = Handler(thread.looper)

        val characteristics = runCatching { manager.getCameraCharacteristics(cameraId) }.getOrNull()
        if (characteristics == null) {
            thread.quitSafely()
            disposeResources(lifecycle.abortStartBeforeOpen(startGen))
            onCameraError("无法读取相机特性，已切换至底片模式")
            return
        }
        activeCharacteristics = characteristics
        aeCompRange = characteristics.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_RANGE) ?: Range(0, 0)
        aeCompStep = characteristics.get(CameraCharacteristics.CONTROL_AE_COMPENSATION_STEP) ?: Rational(1, 3)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            zoomRatioRange = characteristics.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE) ?: Range(1.0f, 4.0f)
        } else {
            val maxDigital = characteristics.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 4.0f
            zoomRatioRange = Range(1.0f, maxDigital.coerceAtLeast(1.0f))
        }
        sensorIsoRange = characteristics.get(CameraCharacteristics.SENSOR_INFO_SENSITIVITY_RANGE) ?: Range(50, 3200)
        sensorExposureRangeNs = characteristics.get(CameraCharacteristics.SENSOR_INFO_EXPOSURE_TIME_RANGE) ?: Range(100_000L, 500_000_000L)
        val aeModes = characteristics.get(CameraCharacteristics.CONTROL_AE_AVAILABLE_MODES) ?: intArrayOf()
        supportsManualAeOff = aeModes.contains(CaptureRequest.CONTROL_AE_MODE_OFF) &&
            sensorIsoRange.lower <= sensorIsoRange.upper &&
            sensorExposureRangeNs.lower <= sensorExposureRangeNs.upper &&
            sensorExposureRangeNs.lower > 0L
        val (nativeStops, classicStops, lensSummary) = if (isFrontCamera) {
            val frontStop = AdaptiveFocalStop("front_24", 24, 1.0f, "1×", true)
            Triple(listOf(frontStop), listOf(frontStop), "24mm (1×)")
        } else {
            val physicalOpticalMMs = discoverPhysicalRearFocalLengthsMM(manager, characteristics)
            buildAdaptiveFocalStops(zoomRatioRange, physicalOpticalMMs)
        }
        onFocalCapabilitiesDetected(nativeStops, classicStops, lensSummary)
        isFlashAvailable = characteristics.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
        sensorOrientation = characteristics.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        minFocusDistanceDiopters = characteristics.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f
        sensorActiveArray = characteristics.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
        maxAfRegions = characteristics.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AF) ?: 0
        maxAeRegions = characteristics.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0

        val map = characteristics.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        val capabilities = characteristics.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
        val hasRawCapability = capabilities.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_RAW)
        val rawSizes = if (hasRawCapability) map?.getOutputSizes(ImageFormat.RAW_SENSOR) else null
        val largestRawSize = rawSizes?.maxByOrNull { it.width.toLong() * it.height.toLong() }
        // Hardcoded Hardware Tier: only open RAW_SENSOR pipeline on >6GB Flagship devices
        isRawSupported = (hardwareTier == HardwarePipelineTier.FLAGSHIP_ADAPTIVE) && hasRawCapability && largestRawSize != null
        onCapabilitiesDetected(isRawSupported, minFocusDistanceDiopters)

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

        var localPreviewSurface: Surface? = null
        var localRawReader: ImageReader? = null
        var localJpegReader: ImageReader? = null
        try {
            localPreviewSurface = Surface(surfaceTexture)
            localRawReader = if (isRawSupported && largestRawSize != null) {
                ImageReader.newInstance(
                    largestRawSize.width,
                    largestRawSize.height,
                    ImageFormat.RAW_SENSOR,
                    3
                ).apply {
                    setOnImageAvailableListener({ reader ->
                        val img = reader.acquireLatestImage() ?: return@setOnImageAvailableListener
                        if (!lifecycle.isCallbackCurrent(startGen, readerCaptureGen)) {
                            runCatching { img.close() }
                            return@setOnImageAvailableListener
                        }
                        onRawImageArrived(img, startGen, readerCaptureGen)
                    }, localHandler)
                }
            } else {
                null
            }
            localJpegReader = ImageReader.newInstance(
                captureSize.width,
                captureSize.height,
                ImageFormat.JPEG,
                2
            ).apply {
                setOnImageAvailableListener({ reader ->
                    val image = reader.acquireLatestImage() ?: return@setOnImageAvailableListener
                    try {
                        if (!lifecycle.isCallbackCurrent(startGen, readerCaptureGen)) {
                            return@setOnImageAvailableListener
                        }
                        val buffer = image.planes[0].buffer
                        val bytes = ByteArray(buffer.remaining())
                        buffer.get(bytes)
                        if (!lifecycle.isCallbackCurrent(startGen, readerCaptureGen)) {
                            return@setOnImageAvailableListener
                        }
                        val needsColorFallback = synchronized(rawSyncLock) {
                            if (pendingJpegColorFallbackQueue.isNotEmpty()) {
                                pendingJpegColorFallbackQueue.removeFirst()
                            } else {
                                saveRawDngToGallery && (!isRawSupported || captureSourceMode == CaptureSourceMode.PROCESSED)
                            }
                        }
                        if (onJpegCapturedWithPlan != null) {
                            onJpegCapturedWithPlan.invoke(bytes, needsColorFallback)
                        } else {
                            onJpegCaptured(bytes)
                        }
                    } finally {
                        runCatching { image.close() }
                    }
                }, localHandler)
            }
        } catch (allocErr: Throwable) {
            runCatching { localJpegReader?.close() }
            runCatching { localRawReader?.close() }
            runCatching { localPreviewSurface?.release() }
            thread.quitSafely()
            disposeResources(lifecycle.abortStartBeforeOpen(startGen))
            if (surfaceTexture.isReleased) {
                onCameraSuspended("取景画面已切换，等待新画布就绪")
            } else {
                onCameraError("相机流初始化失败 (${allocErr.javaClass.simpleName})")
            }
            return
        }

        val attemptBundle = Camera2LifecycleCoordinator.ResourceSet<
            CameraDevice,
            CameraCaptureSession,
            ImageReader,
            ImageReader,
            Surface,
            HandlerThread
        >(
            imageReader = localJpegReader,
            rawImageReader = localRawReader,
            previewSurface = localPreviewSurface,
            handlerThread = thread
        )
        val rejected = lifecycle.attachAttemptResources(startGen, attemptBundle)
        if (rejected != null) {
            disposeResources(rejected)
            return
        }
        cameraHandler = localHandler

        runCatching {
            manager.openCamera(
                cameraId,
                object : CameraDevice.StateCallback() {
                    override fun onOpened(camera: CameraDevice) {
                        if (!lifecycle.onDeviceOpened(startGen, camera, surfaceTexture.isReleased)) {
                            runCatching { camera.close() }
                            return
                        }
                        createSession(camera, startGen)
                    }

                    override fun onDisconnected(camera: CameraDevice) {
                        val stopOutcome = lifecycle.onDeviceDisconnected(startGen)
                        if (stopOutcome == null) {
                            runCatching { camera.close() }
                            return
                        }
                        isCapturing.set(false)
                        clearPendingRawBuffers()
                        val toDispose = if (stopOutcome.resourcesToDispose.device == null) {
                            stopOutcome.resourcesToDispose.copy(device = camera)
                        } else {
                            stopOutcome.resourcesToDispose
                        }
                        disposeResources(toDispose, stopOutcome.cancelledRetry)
                    }

                    override fun onError(camera: CameraDevice, error: Int) {
                        val isTransient = error == ERROR_CAMERA_DISABLED ||
                            error == ERROR_CAMERA_IN_USE ||
                            error == ERROR_MAX_CAMERAS_IN_USE
                        handleFailureOrError(
                            startGen = startGen,
                            surfaceTexture = surfaceTexture,
                            isTransient = isTransient,
                            incomingDevice = camera,
                            retryStatusMessage = { attempt -> "相机通道暂忙 ($error)，正在自动重试 (#$attempt)" },
                            suspendedMessage = "系统锁屏/切后台或折叠切换暂挂相机 ($error)",
                            fatalMessage = "相机硬件初始化失败 ($error)"
                        )
                    }
                },
                localHandler
            )
        }.onFailure { err ->
            val isTransient = hasCameraPermission() && !surfaceTexture.isReleased
            handleFailureOrError(
                startGen = startGen,
                surfaceTexture = surfaceTexture,
                isTransient = isTransient,
                incomingDevice = null,
                retryStatusMessage = { attempt -> "等待系统相机服务就绪 (${err.javaClass.simpleName})，自动重试 (#$attempt)" },
                suspendedMessage = "系统相机服务暂不可用 (${err.javaClass.simpleName})",
                fatalMessage = "无法打开系统相机"
            )
        }
    }

    fun updateExposureBias(ev: Float) {
        exposureBiasEV = ev.coerceIn(-2.0f, 2.0f)
        applyRepeatingPreviewRequest()
    }

    fun updateZoomRatio(ratio: Float) {
        activeZoomRatio = ratio.coerceIn(zoomRatioRange.lower, zoomRatioRange.upper.coerceAtMost(10.0f))
        applyRepeatingPreviewRequest()
    }

    fun updateShutterSpeedMode(mode: ShutterSpeedMode) {
        shutterSpeedMode = mode
        if (mode == ShutterSpeedMode.AUTO) {
            isVirtualNDActive = false
        }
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

    fun updateSnapFocusMode(mode: SnapFocusMode) {
        snapFocusMode = mode
        if (mode != SnapFocusMode.AF) {
            activeMeteringRect = null
        }
        applyRepeatingPreviewRequest()
    }

    /**
     * Triggers hardware Camera2 spot AE metering (and spot AF only when in AF mode).
     * Respects explicit Manual Focus (MF) lock — never resets MF back to AF on viewfinder tap!
     */
    fun focusAndMeterAt(normX: Float, normY: Float) {
        val array = sensorActiveArray ?: return
        if (array.width() <= 0 || array.height() <= 0) return
        val keepManualFocus = (snapFocusMode != SnapFocusMode.AF)
        val (sx, sy) = mapNormalizedViewToSensor(normX, normY, effectiveCaptureOrientationDegrees())
        val cx = (sx * array.width()).roundToInt().coerceIn(0, array.width() - 1)
        val cy = (sy * array.height()).roundToInt().coerceIn(0, array.height() - 1)
        val half = (minOf(array.width(), array.height()) * 0.08f).roundToInt().coerceAtLeast(32)
        val left = (cx - half).coerceIn(0, (array.width() - 2).coerceAtLeast(0))
        val top = (cy - half).coerceIn(0, (array.height() - 2).coerceAtLeast(0))
        val right = (cx + half).coerceIn(left + 1, array.width())
        val bottom = (cy + half).coerceIn(top + 1, array.height())
        activeMeteringRect = MeteringRectangle(left, top, right - left, bottom - top, 900)

        val camera = lifecycle.currentDevice() ?: return
        val session = lifecycle.currentSession() ?: return
        val pSurface = lifecycle.currentPreviewSurface() ?: return
        val gen = lifecycle.currentSessionGeneration()
        runCatching {
            // 1. Fire one-shot AF trigger ONLY when in AF mode; always respect MF lock!
            val triggerReq = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                addTarget(pSurface)
                configureAeAndFlash(this, forStillCapture = false)
                if (!keepManualFocus) {
                    set(CaptureRequest.CONTROL_AF_TRIGGER, CaptureRequest.CONTROL_AF_TRIGGER_START)
                }
                if (!isAeLocked) {
                    set(CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER, CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER_START)
                }
            }.build()
            session.capture(triggerReq, createPreviewCaptureCallback(gen), cameraHandler)
            // 2. Maintain repeating preview with the new spot metering region active
            applyRepeatingPreviewRequest()
        }
    }

    /** Resets spot exposure metering (and AF only when in AF mode) back to center; preserves explicit MF lock. */
    fun resetCenterFocusAndMeter() {
        val keepManualFocus = (snapFocusMode != SnapFocusMode.AF)
        activeMeteringRect = null
        val camera = lifecycle.currentDevice() ?: return
        val session = lifecycle.currentSession() ?: return
        val pSurface = lifecycle.currentPreviewSurface() ?: return
        val gen = lifecycle.currentSessionGeneration()
        runCatching {
            if (!keepManualFocus) {
                val cancelReq = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                    addTarget(pSurface)
                    configureAeAndFlash(this, forStillCapture = false)
                    set(CaptureRequest.CONTROL_AF_TRIGGER, CaptureRequest.CONTROL_AF_TRIGGER_CANCEL)
                }.build()
                session.capture(cancelReq, createPreviewCaptureCallback(gen), cameraHandler)
            }
            applyRepeatingPreviewRequest()
        }
    }

    fun setSuperSnapFocusDiopters(diopters: Float?) {
        superSnapFocusDiopters = diopters
        applyRepeatingPreviewRequest()
    }

    fun updateCaptureSourceMode(mode: CaptureSourceMode, saveDng: Boolean) {
        captureSourceMode = mode
        saveRawDngToGallery = saveDng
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
        val targetDiopters = superSnapFocusDiopters ?: snapFocusMode.diopters
        if (targetDiopters != null && minFocusDistanceDiopters > 0.01f) {
            builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_OFF)
            builder.set(CaptureRequest.LENS_FOCUS_DISTANCE, targetDiopters.coerceIn(0f, minFocusDistanceDiopters))
        } else {
            builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
            activeMeteringRect?.let { region ->
                if (maxAfRegions > 0) {
                    builder.set(CaptureRequest.CONTROL_AF_REGIONS, arrayOf(region))
                }
            }
        }
        if (!isAeLocked && maxAeRegions > 0) {
            activeMeteringRect?.let { region ->
                builder.set(CaptureRequest.CONTROL_AE_REGIONS, arrayOf(region))
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            builder.set(
                CaptureRequest.CONTROL_ZOOM_RATIO,
                activeZoomRatio.coerceIn(zoomRatioRange.lower, zoomRatioRange.upper.coerceAtMost(10.0f))
            )
        }
        val fixedDurNs = shutterSpeedMode.targetDurationNs
        if (fixedDurNs != null && !isAeLocked && supportsManualAeOff) {
            // True physical Shutter Speed Priority (Tv): CONTROL_AE_MODE_OFF + exact SENSOR_EXPOSURE_TIME + EV-conserved ISO
            val minExp = sensorExposureRangeNs.lower.coerceAtLeast(10_000L)
            val maxExp = sensorExposureRangeNs.upper.coerceAtLeast(minExp)
            val minIso = sensorIsoRange.lower.coerceAtLeast(10)
            val maxIso = sensorIsoRange.upper.coerceAtLeast(minIso)
            val targetNs = fixedDurNs.coerceIn(minExp, maxExp)
            val evMult = Math.pow(2.0, exposureBiasEV.toDouble())
            val rawIdealIso = lastAutoIsoBaseline.toDouble() * (lastAutoExpBaselineNs.toDouble() / targetNs.toDouble()) * evMult
            val idealIso = if (rawIdealIso.isFinite()) rawIdealIso else minIso.toDouble()
            val overexposed = shutterSpeedMode.isMotionBlurStop && (idealIso < minIso * 0.65)
            isVirtualNDActive = overexposed
            val appliedIso = idealIso.roundToInt().coerceIn(minIso, maxIso)
            val appliedDurNs = if (overexposed) {
                val rawDur = lastAutoIsoBaseline.toDouble() * lastAutoExpBaselineNs.toDouble() / minIso.toDouble() * evMult
                (if (rawDur.isFinite()) rawDur.toLong() else targetNs).coerceIn(minExp, targetNs)
            } else {
                targetNs
            }
            builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_OFF)
            builder.set(CaptureRequest.SENSOR_EXPOSURE_TIME, appliedDurNs)
            builder.set(CaptureRequest.SENSOR_SENSITIVITY, appliedIso)
            builder.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_OFF)
        } else {
            isVirtualNDActive = (fixedDurNs != null && shutterSpeedMode.isMotionBlurStop)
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
    }

    private fun applyRepeatingPreviewRequest() {
        val camera = lifecycle.currentDevice() ?: return
        val session = lifecycle.currentSession() ?: return
        val pSurface = lifecycle.currentPreviewSurface() ?: return
        val gen = lifecycle.currentSessionGeneration()
        runCatching {
            val req = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                addTarget(pSurface)
                configureAeAndFlash(this, forStillCapture = false)
            }.build()
            session.setRepeatingRequest(req, createPreviewCaptureCallback(gen), cameraHandler)
        }
    }

    private fun createPreviewCaptureCallback(expectedSessionGen: Long) =
        object : CameraCaptureSession.CaptureCallback() {
            override fun onCaptureCompleted(
                session: CameraCaptureSession,
                request: CaptureRequest,
                result: TotalCaptureResult
            ) {
                if (lifecycle.currentSessionGeneration() != expectedSessionGen) return
                // Only after a verified repeating preview frame completes do we reset the transient retry counter!
                lifecycle.onStablePreviewFrame(expectedSessionGen)

                val now = System.currentTimeMillis()
                if (now - lastTelemetryMs < 260L) return
                lastTelemetryMs = now
                pollThermalHeadroomIfDue(now)

                val iso = result.get(TotalCaptureResult.SENSOR_SENSITIVITY) ?: 400
                lastLiveIso = iso
                val expNs = result.get(TotalCaptureResult.SENSOR_EXPOSURE_TIME) ?: 2_000_000L
                lastExposureTimeNs = expNs
                if (shutterSpeedMode == ShutterSpeedMode.AUTO) {
                    lastAutoIsoBaseline = iso.coerceAtLeast(25)
                    lastAutoExpBaselineNs = expNs.coerceAtLeast(100_000L)
                }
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
    private fun createSession(camera: CameraDevice, startGen: Long) {
        if (lifecycle.currentSessionGeneration() != startGen) return
        val pSurface = lifecycle.currentPreviewSurface() ?: return
        val rSurface = lifecycle.currentImageReader()?.surface ?: return
        val outputs = buildList {
            add(pSurface)
            add(rSurface)
            lifecycle.currentRawImageReader()?.surface?.let { add(it) }
        }
        runCatching {
            camera.createCaptureSession(
                outputs,
                object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(session: CameraCaptureSession) {
                        if (!lifecycle.onSessionConfigured(startGen, session)) {
                            runCatching { session.close() }
                            return
                        }
                        applyRepeatingPreviewRequest()
                    }

                    override fun onConfigureFailed(session: CameraCaptureSession) {
                        if (lifecycle.currentSessionGeneration() != startGen) return
                        // Self-healing fallback: if OEM HAL rejects concurrent RAW+JPEG+Preview session, retry without RAW
                        val detachedRaw = lifecycle.detachRawReaderForFallback(startGen)
                        if (detachedRaw != null) {
                            runCatching { detachedRaw.close() }
                            isRawSupported = false
                            createSession(camera, startGen)
                        } else {
                            val activeSt = lifecycle.currentActiveSurfaceToken() as? SurfaceTexture
                            if (activeSt != null) {
                                handleFailureOrError(
                                    startGen = startGen,
                                    surfaceTexture = activeSt,
                                    isTransient = false,
                                    incomingDevice = camera,
                                    retryStatusMessage = { "" },
                                    suspendedMessage = "取景通道配置失败",
                                    fatalMessage = "取景通道配置失败"
                                )
                            } else {
                                stop()
                                onCameraError("取景通道配置失败")
                            }
                        }
                    }
                },
                cameraHandler
            )
        }.onFailure { err ->
            val activeSt = lifecycle.currentActiveSurfaceToken() as? SurfaceTexture
            if (activeSt != null) {
                handleFailureOrError(
                    startGen = startGen,
                    surfaceTexture = activeSt,
                    isTransient = hasCameraPermission() && !activeSt.isReleased,
                    incomingDevice = camera,
                    retryStatusMessage = { attempt -> "取景会话建立异常 (${err.javaClass.simpleName})，自动重试 (#$attempt)" },
                    suspendedMessage = "取景会话已暂挂 (${err.javaClass.simpleName})",
                    fatalMessage = "无法建立取景会话"
                )
            } else {
                stop()
                onCameraSuspended("取景会话已中止")
            }
        }
    }

    fun shouldUseRawForCurrentShot(): Boolean {
        lastRawFallbackReason = null
        when (captureSourceMode) {
            CaptureSourceMode.PROCESSED -> return false
            CaptureSourceMode.FORCE_RAW -> {
                if (!isRawSupported || lifecycle.currentRawImageReader() == null) {
                    val reason = "当前镜头不支持 RAW_SENSOR，使用标准光学流显影（无 DNG 归档）"
                    lastRawFallbackReason = reason
                    onRawFallbackBanner(reason)
                    return false
                }
                if (inFlightDngWrites.get() >= 2) {
                    val reason = "DNG 归档队列繁忙，本帧仅保存标准光学成片"
                    lastRawFallbackReason = reason
                    onRawFallbackBanner(reason)
                    return false
                }
                return true
            }
            CaptureSourceMode.AUTO_RAW -> {
                if (hardwareTier == HardwarePipelineTier.HIGH_SPEED_OPTICAL) {
                    lastRawFallbackReason = "高速光学档，本帧采用标准光学"
                    return false
                }
                if (!isRawSupported || lifecycle.currentRawImageReader() == null) {
                    lastRawFallbackReason = "当前镜头不支持 RAW_SENSOR，使用标准光学流显影（无 DNG 归档）"
                    return false
                }
                if (!latestThermalHeadroom.isNaN() && latestThermalHeadroom >= 0.85f) {
                    lastRawFallbackReason = "机身温控/内存护稳，已降级标准光学"
                    if (saveRawDngToGallery) onRawFallbackBanner(lastRawFallbackReason!!)
                    return false
                }
                val nowMs = System.currentTimeMillis()
                val isRapidBurst = (nowMs - lastCaptureTimestampMs) < 1250L || inFlightDngWrites.get() >= 1
                lastCaptureTimestampMs = nowMs
                if (isRapidBurst) {
                    lastRawFallbackReason = "连拍护稳，本帧切回标准光学"
                    return false
                }
                if (lastLiveIso >= 1200) {
                    lastRawFallbackReason = "高感光自动护稳，本帧采用标准光学"
                    return false
                }
                return true
            }
        }
    }

    fun captureStillNegative(): Boolean {
        val camera = lifecycle.currentDevice() ?: return false
        val session = lifecycle.currentSession() ?: return false
        val rSurface = lifecycle.currentImageReader()?.surface ?: return false
        if (!isCapturing.compareAndSet(false, true)) return false

        // 【核心修复】在快门触发瞬间锁定用户“保留彩色原片”开关状态：
        // 1. 若开关关闭，绝不调用 shouldUseRawForCurrentShot()，避免前置/副摄误弹 RAW 降级横幅及无谓的 RAW DMA 开销；
        // 2. 若开关开启，真实评估本帧是否能拿到有效 rawSurface（涵盖 AUTO_RAW 高ISO/连拍/温控/高速档/副摄降级）；
        // 3. 只要本帧开启了保留原片但未挂载 rawSurface，立即标记 needsColorJpegFallback = true，交由上层 100% 兜底保存彩色 JPEG。
        val wantColorArchive = saveRawDngToGallery
        val rawAllowed = if (wantColorArchive) shouldUseRawForCurrentShot() else false
        val rawSurface = if (rawAllowed) lifecycle.currentRawImageReader()?.surface else null
        val needsColorJpegFallback = resolveShotColorArchivePlan(
            keepColorOriginal = wantColorArchive,
            hasActiveRawSurfaceForShot = (rawSurface != null)
        )
        synchronized(rawSyncLock) {
            while (pendingJpegColorFallbackQueue.size >= 4) {
                pendingJpegColorFallbackQueue.removeFirst()
            }
            pendingJpegColorFallbackQueue.addLast(needsColorJpegFallback)
        }
        val shotSessionGen = lifecycle.currentSessionGeneration()
        val shotGeneration = lifecycle.currentCaptureGeneration()
        return runCatching {
            val request = camera.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE).apply {
                addTarget(rSurface)
                if (rawSurface != null) {
                    addTarget(rawSurface)
                    // Mandatory Camera2 RAW metadata & anti-oversharpening flags
                    set(CaptureRequest.STATISTICS_LENS_SHADING_MAP_MODE, CaptureRequest.STATISTICS_LENS_SHADING_MAP_MODE_ON)
                    set(CaptureRequest.STATISTICS_HOT_PIXEL_MAP_MODE, true)
                    set(CaptureRequest.EDGE_MODE, CaptureRequest.EDGE_MODE_OFF)
                    set(CaptureRequest.NOISE_REDUCTION_MODE, CaptureRequest.NOISE_REDUCTION_MODE_OFF)
                }
                configureAeAndFlash(this, forStillCapture = true)
                set(CaptureRequest.JPEG_QUALITY, 96.toByte())
                set(CaptureRequest.JPEG_ORIENTATION, effectiveCaptureOrientationDegrees())
            }.build()
            session.capture(
                request,
                object : CameraCaptureSession.CaptureCallback() {
                    override fun onCaptureStarted(
                        s: CameraCaptureSession,
                        req: CaptureRequest,
                        timestamp: Long,
                        frameNumber: Long
                    ) {
                        // Release shutter lock as soon as sensor exposure starts (~40–80ms) for instant street cadence
                        isCapturing.set(false)
                    }

                    override fun onCaptureCompleted(
                        s: CameraCaptureSession,
                        req: CaptureRequest,
                        result: TotalCaptureResult
                    ) {
                        isCapturing.set(false)
                        if (!lifecycle.isCallbackCurrent(shotSessionGen, shotGeneration)) return
                        if (rawSurface != null) {
                            onRawResultArrived(result, shotSessionGen, shotGeneration)
                        }
                        // Re-assert repeating preview stream so Camera2 HAL never stalls after capture
                        applyRepeatingPreviewRequest()
                    }

                    override fun onCaptureFailed(
                        s: CameraCaptureSession,
                        req: CaptureRequest,
                        failure: android.hardware.camera2.CaptureFailure
                    ) {
                        isCapturing.set(false)
                        if (!lifecycle.isCallbackCurrent(shotSessionGen, shotGeneration)) return
                        synchronized(rawSyncLock) {
                            if (pendingJpegColorFallbackQueue.isNotEmpty()) {
                                pendingJpegColorFallbackQueue.removeFirst()
                            }
                            pruneStalePendingRawLocked(System.currentTimeMillis(), forceAll = false)
                        }
                        applyRepeatingPreviewRequest()
                    }
                },
                cameraHandler
            )
            true
        }.getOrElse {
            synchronized(rawSyncLock) {
                if (pendingJpegColorFallbackQueue.isNotEmpty()) {
                    pendingJpegColorFallbackQueue.removeLast()
                }
            }
            isCapturing.set(false)
            false
        }
    }

    private fun scheduleActiveRawEviction(timestampNs: Long, generation: Long) {
        cameraHandler?.postDelayed({
            synchronized(rawSyncLock) {
                val nowMs = System.currentTimeMillis()
                // Strictly generation-scoped eviction: NEVER touch entries belonging to any newer generation!
                pendingRawImages[timestampNs]?.let { parked ->
                    if (parked.generation == generation && (generation != lifecycle.currentCaptureGeneration() || nowMs - parked.arrivedMs >= 4_900L)) {
                        runCatching { parked.image.close() }
                        pendingRawImages.remove(timestampNs)
                    }
                }
                pendingRawResults[timestampNs]?.let { parked ->
                    if (parked.generation == generation && (generation != lifecycle.currentCaptureGeneration() || nowMs - parked.arrivedMs >= 4_900L)) {
                        pendingRawResults.remove(timestampNs)
                    }
                }
            }
        }, 5_000L)
    }

    private fun pruneStalePendingRawLocked(nowMs: Long, forceAll: Boolean) {
        val currentGen = lifecycle.currentCaptureGeneration()
        val imgIt = pendingRawImages.entries.iterator()
        while (imgIt.hasNext()) {
            val entry = imgIt.next()
            val parked = entry.value
            if (forceAll || parked.generation != currentGen || (nowMs - parked.arrivedMs) > 5_000L || pendingRawImages.size > 3) {
                runCatching { parked.image.close() }
                imgIt.remove()
            }
        }
        val resIt = pendingRawResults.entries.iterator()
        while (resIt.hasNext()) {
            val entry = resIt.next()
            val parked = entry.value
            if (forceAll || parked.generation != currentGen || (nowMs - parked.arrivedMs) > 5_000L || pendingRawResults.size > 4) {
                resIt.remove()
            }
        }
    }

    private fun onRawImageArrived(image: Image, sessionGen: Long, readerGen: Long) {
        val ts = image.timestamp
        val nowMs = System.currentTimeMillis()
        val matchedResult: TotalCaptureResult?
        val snapshot: RawWriteSnapshot?
        var parked = false
        synchronized(rawSyncLock) {
            if (!lifecycle.isCallbackCurrent(sessionGen, readerGen)) {
                runCatching { image.close() }
                return
            }
            pruneStalePendingRawLocked(nowMs, forceAll = false)
            val found = pendingRawResults[ts]?.takeIf { it.generation == readerGen }
            if (found != null) {
                pendingRawResults.remove(ts)
                matchedResult = found.result
                val chars = activeCharacteristics
                snapshot = chars?.let {
                    RawWriteSnapshot(
                        characteristics = it,
                        captureOrientationDeg = effectiveCaptureOrientationDegrees(),
                        generation = readerGen,
                        saveDngToGallery = saveRawDngToGallery
                    )
                }
            } else {
                pendingRawImages.remove(ts)?.image?.let { runCatching { it.close() } }
                pendingRawImages[ts] = ParkedRawImage(image, nowMs, readerGen)
                matchedResult = null
                snapshot = null
                parked = true
            }
        }
        if (parked) {
            scheduleActiveRawEviction(ts, readerGen)
        }
        if (matchedResult != null) {
            if (snapshot != null) {
                writeDngAndCloseImage(image, matchedResult, snapshot)
            } else {
                runCatching { image.close() }
            }
        }
    }

    private fun onRawResultArrived(result: TotalCaptureResult, sessionGen: Long, shotGen: Long) {
        val ts = result.get(android.hardware.camera2.CaptureResult.SENSOR_TIMESTAMP) ?: return
        val nowMs = System.currentTimeMillis()
        val matchedImage: Image?
        val snapshot: RawWriteSnapshot?
        var parked = false
        synchronized(rawSyncLock) {
            if (!lifecycle.isCallbackCurrent(sessionGen, shotGen)) return
            pruneStalePendingRawLocked(nowMs, forceAll = false)
            val found = pendingRawImages[ts]?.takeIf { it.generation == shotGen }
            if (found != null) {
                pendingRawImages.remove(ts)
                matchedImage = found.image
                val chars = activeCharacteristics
                snapshot = chars?.let {
                    RawWriteSnapshot(
                        characteristics = it,
                        captureOrientationDeg = effectiveCaptureOrientationDegrees(),
                        generation = shotGen,
                        saveDngToGallery = saveRawDngToGallery
                    )
                }
            } else {
                pendingRawResults[ts] = ParkedRawResult(result, nowMs, shotGen)
                matchedImage = null
                snapshot = null
                parked = true
            }
        }
        if (parked) {
            scheduleActiveRawEviction(ts, shotGen)
        }
        if (matchedImage != null) {
            if (snapshot != null) {
                writeDngAndCloseImage(matchedImage, result, snapshot)
            } else {
                runCatching { matchedImage.close() }
            }
        }
    }

    private fun writeDngAndCloseImage(rawImage: Image, captureResult: TotalCaptureResult, snapshot: RawWriteSnapshot) {
        // 【线程/状态契约】严格读取快门快照中的 saveDngToGallery，而非全局可变属性，确保连拍后切开关零竞态；
        // 若拦截返回则立即 close() 释放 maxImages=3 槽位，杜绝 Camera2 预览卡死。
        if (!snapshot.saveDngToGallery || snapshot.generation != lifecycle.currentCaptureGeneration()) {
            runCatching { rawImage.close() }
            return
        }
        // Guard maxImages=3 buffer pool under rapid burst shooting so Camera2 preview never stalls
        if (inFlightDngWrites.get() >= 2) {
            runCatching { rawImage.close() }
            onRawFallbackBanner("DNG 归档队列繁忙，本帧仅保存标准光学成片")
            return
        }
        inFlightDngWrites.incrementAndGet()
        dngWriteExecutor.execute {
            var pendingUri: android.net.Uri? = null
            val resolver = context.contentResolver
            var staleAborted = false
            try {
                if (snapshot.generation != lifecycle.currentCaptureGeneration()) {
                    staleAborted = true
                    return@execute
                }
                val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
                val dngName = "Ag47_RAW_$stamp.dng"
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, dngName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/x-adobe-dng")
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                        put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/Ag47")
                        put(MediaStore.Images.Media.IS_PENDING, 1)
                    }
                }
                val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    ?: throw java.io.IOException("MediaStore insert returned null for $dngName")
                pendingUri = uri
                var bytesWritten = 0L
                val outStream = resolver.openOutputStream(uri)
                    ?: throw java.io.IOException("Unable to open MediaStore output stream for DNG")
                DngCreator(snapshot.characteristics, captureResult).use { dngCreator ->
                    // Explicitly tag effective display-compensated orientation captured in the same frame snapshot
                    dngCreator.setOrientation(exifOrientationFromSensor(snapshot.captureOrientationDeg))
                    dngCreator.setDescription("Ag47 Native RAW_SENSOR Negative (Zero-Sharpen)")
                    outStream.use { rawOut ->
                        val countingOut = object : java.io.FilterOutputStream(rawOut) {
                            override fun write(b: Int) {
                                out.write(b)
                                bytesWritten++
                            }
                            override fun write(b: ByteArray, off: Int, len: Int) {
                                out.write(b, off, len)
                                bytesWritten += len
                            }
                        }
                        dngCreator.writeImage(countingOut, rawImage)
                        countingOut.flush()
                    }
                }
                if (bytesWritten <= 0L) {
                    throw java.io.IOException("DngCreator wrote 0 bytes")
                }
                // Final generation gate right before publishing URI so a torn-down session can never publish stale DNG
                if (snapshot.generation != lifecycle.currentCaptureGeneration()) {
                    staleAborted = true
                    runCatching { resolver.delete(uri, null, null) }
                    pendingUri = null
                    return@execute
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val complete = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
                    val updatedRows = resolver.update(uri, complete, null, null)
                    if (updatedRows <= 0) {
                        throw java.io.IOException("MediaStore IS_PENDING clear updated 0 rows for $dngName")
                    }
                }
                pendingUri = null
                onRawDngSaved(dngName)
            } catch (_: Throwable) {
                pendingUri?.let { orphan -> runCatching { resolver.delete(orphan, null, null) } }
                if (!staleAborted && snapshot.generation == lifecycle.currentCaptureGeneration()) {
                    val reason = "DNG 归档写入失败，仅保留标准光学成片"
                    lastRawFallbackReason = reason
                    onRawFallbackBanner(reason)
                }
            } finally {
                runCatching { rawImage.close() }
                inFlightDngWrites.decrementAndGet()
            }
        }
    }

    private fun clearPendingRawBuffers() {
        synchronized(rawSyncLock) {
            pendingJpegColorFallbackQueue.clear()
            pruneStalePendingRawLocked(System.currentTimeMillis(), forceAll = true)
        }
    }

    fun stop() {
        val stopOutcome = lifecycle.stop()
        isCapturing.set(false)
        clearPendingRawBuffers()
        cameraHandler = null
        disposeResources(stopOutcome.resourcesToDispose, stopOutcome.cancelledRetry)
    }

    private fun selectCameraId(manager: CameraManager, front: Boolean): String? {
        val targetFacing = if (front) CameraCharacteristics.LENS_FACING_FRONT else CameraCharacteristics.LENS_FACING_BACK
        return runCatching {
            manager.cameraIdList.firstOrNull { id ->
                val facing = manager.getCameraCharacteristics(id)
                    .get(CameraCharacteristics.LENS_FACING)
                facing == targetFacing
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

    companion object {
        /**
         * Maps normalized viewfinder coordinates (nx, ny in 0..1) into Camera2 sensor-array coordinates
         * respecting the effective clockwise capture orientation degrees (0, 90, 180, 270).
         */
        fun mapNormalizedViewToSensor(
            nx: Float,
            ny: Float,
            effectiveOrientationDeg: Int
        ): Pair<Float, Float> {
            val u = nx.coerceIn(0f, 1f)
            val v = ny.coerceIn(0f, 1f)
            return when (((effectiveOrientationDeg % 360) + 360) % 360) {
                90 -> v to (1f - u)
                180 -> (1f - u) to (1f - v)
                270 -> (1f - v) to u
                else -> u to v
            }
        }

        /** Reads actual physical rear lens 35mm-equivalent focal lengths on API 28+ multi-camera logical devices. */
        private fun discoverPhysicalRearFocalLengthsMM(
            manager: CameraManager,
            logicalChars: CameraCharacteristics
        ): List<Int> {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return emptyList()
            val physIds = logicalChars.physicalCameraIds
            if (physIds.isEmpty()) return emptyList()
            val eqList = mutableListOf<Int>()
            for (pid in physIds) {
                runCatching {
                    val pc = manager.getCameraCharacteristics(pid)
                    val focals = pc.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
                    val sensor = pc.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
                    if (focals != null && focals.isNotEmpty() && sensor != null && sensor.width > 0f) {
                        val eq = ((focals[0] * 36f) / sensor.width).roundToInt()
                        if (eq in 10..260 && eqList.none { kotlin.math.abs(it - eq) <= 3 }) {
                            eqList.add(eq)
                        }
                    }
                }
            }
            return eqList.sorted()
        }

        fun buildAdaptiveFocalStops(
            zoomRange: Range<Float>,
            physicalOpticalMMs: List<Int> = emptyList()
        ): Triple<List<AdaptiveFocalStop>, List<AdaptiveFocalStop>, String> {
            val minZ = zoomRange.lower
            val maxZ = zoomRange.upper
            val hasUltraWide = minZ <= 0.65f
            val wideMM = physicalOpticalMMs.firstOrNull { it in 22..28 } ?: 24

            // Only mark a telephoto optical lens as native if confirmed by physicalCameraIds (or true telephoto zoom range when unavailable)
            val opticalTeleMM: Int? = if (physicalOpticalMMs.isNotEmpty()) {
                physicalOpticalMMs.firstOrNull { it >= wideMM + 16 }
            } else {
                null
            }
            val hasOpticalTele = opticalTeleMM != null

            val nativeStops = buildList {
                if (hasUltraWide) {
                    val uwRatio = minZ.coerceIn(0.5f, 0.6f)
                    val uwMM = physicalOpticalMMs.firstOrNull { it in 11..18 }
                        ?: (wideMM * uwRatio).roundToInt().coerceIn(12, 16)
                    add(AdaptiveFocalStop("native_$uwMM", uwMM, uwRatio, "0.5×", true))
                }
                add(AdaptiveFocalStop("native_$wideMM", wideMM, 1.0f, "1×", true))
                if (opticalTeleMM != null) {
                    val ratio = (opticalTeleMM.toFloat() / wideMM.toFloat()).coerceIn(1.8f, maxZ)
                    val tag = "${ratio.roundToInt()}×"
                    add(AdaptiveFocalStop("native_$opticalTeleMM", opticalTeleMM, ratio, tag, true))
                }
            }

            // Strict 1-to-1 invariant: ONLY exact physical optical lenses receive isNativeOptical = true!
            val classicStops = buildList {
                nativeStops.forEach { n ->
                    add(AdaptiveFocalStop("classic_${n.mm}", n.mm, n.zoomRatio, n.lensTag, true))
                }
                listOf(28, 35, 50, 75).forEach { mm ->
                    if (mm == wideMM) return@forEach
                    if (opticalTeleMM != null && kotlin.math.abs(mm - opticalTeleMM) <= 3) return@forEach
                    val ratio = mm.toFloat() / wideMM.toFloat()
                    if (ratio <= maxZ.coerceAtMost(5.0f) && (mm < 75 || hasOpticalTele)) {
                        val tag = String.format(Locale.US, "%.1f×", ratio)
                        add(AdaptiveFocalStop("classic_$mm", mm, ratio, tag, false))
                    }
                }
            }.sortedBy { it.mm }

            val summary = nativeStops.joinToString(" · ") { "${it.mm}mm (${it.lensTag})" }
            return Triple(nativeStops, classicStops, summary)
        }

        /** Maps Android CameraCharacteristics.SENSOR_ORIENTATION degrees to standard EXIF/DNG orientation tags. */
        fun exifOrientationFromSensor(sensorOrientationDegrees: Int): Int = when ((sensorOrientationDegrees % 360 + 360) % 360) {
            90 -> ExifInterface.ORIENTATION_ROTATE_90
            180 -> ExifInterface.ORIENTATION_ROTATE_180
            270 -> ExifInterface.ORIENTATION_ROTATE_270
            else -> ExifInterface.ORIENTATION_NORMAL
        }

        /**
         * 纯函数裁决本帧快门是否需要由 JPEG 流兜底归档彩色原片（100% 可在 JVM 单测覆盖）：
         * 仅当用户开启「保留彩色原片」且本帧实际未启用 RAW DNG 落盘通道（如副摄/前置无 RAW、PROCESSED 模式、
         * AUTO_RAW 夜拍 ISO>=1200、1.25s 连拍护稳、温控护稳或高速光学档）时返回 true，确保双端 1:1 零漏存、零双存。
         */
        internal fun resolveShotColorArchivePlan(
            keepColorOriginal: Boolean,
            hasActiveRawSurfaceForShot: Boolean
        ): Boolean = keepColorOriginal && !hasActiveRawSurfaceForShot
    }
}
