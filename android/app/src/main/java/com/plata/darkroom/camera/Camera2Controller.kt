package com.plata.darkroom.camera

import android.Manifest
import android.annotation.SuppressLint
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
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import android.util.Range
import android.util.Rational
import android.util.Size
import android.view.Surface
import androidx.core.content.ContextCompat
import androidx.exifinterface.media.ExifInterface
import com.plata.darkroom.data.publishImage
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
    private val onTelemetryUpdate: (iso: Int, shutterLabel: String, ev: Float) -> Unit,
    private val onCameraError: (String) -> Unit,
    private val onCameraSuspended: (String) -> Unit = {},
    private val onRawDngSaved: (String) -> Unit = {},
    private val onRawFallbackBanner: (String) -> Unit = {},
    private val onCapabilitiesDetected: (rawSupported: Boolean, minFocusDiopters: Float) -> Unit = { _, _ -> },
    private val onFocalCapabilitiesDetected: (nativeStops: List<AdaptiveFocalStop>, classicStops: List<AdaptiveFocalStop>, summary: String) -> Unit = { _, _, _ -> },
    private val onDiagnosticsLog: (String) -> Unit = {},
    private val onCameraTelemetryCaptured: (
        previewWidth: Int,
        previewHeight: Int,
        captureWidth: Int,
        captureHeight: Int,
        rawSupported: Boolean,
        rawConfigured: Boolean,
        logicalMultiCam: Boolean,
        physicalLensCount: Int,
        focalStops: List<String>,
        hardwareTier: String
    ) -> Unit = { _, _, _, _, _, _, _, _, _, _ -> },
) {

    private class SessionHandler(looper: Looper) : Handler(looper) {
        val stillTemplate = StillTemplate<CaptureRequest.Builder>()
    }

    @Volatile
    private var cameraHandler: SessionHandler? = null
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
    private var isLogicalMultiCamera: Boolean = false
    private var rawStreamConfiguredInSession: Boolean = false
    private var supportsHighQualityNr: Boolean = false
    private var supportsHighQualityEdge: Boolean = false
    private var supportsHighQualityAberration: Boolean = false
    @Volatile
    private var lastActivePhysicalCameraId: String? = null
    @Volatile
    private var activeRearLogicalCameraId: String? = null
    @Volatile
    private var activeOpenedCameraId: String? = null
    @Volatile
    private var requestedStandaloneCameraId: String? = null
    private val failedStandaloneCameraIds = java.util.Collections.synchronizedSet(mutableSetOf<String>())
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

    /**
     * Gravity-backed equivalent display rotation (`0 / 90 / 180 / 270`, CCW) populated by
     * `OrientationEventListener` in `ScreenOrientationMode.AUTO`. Keeps saved JPEG/DNG upright
     * even if an OEM/windowing mode delays or blocks Activity rotation; null when the user
     * explicitly locks orientation inside Ag47 Settings.
     */
    @Volatile
    var physicalCaptureRotationDegrees: Int? = null

    /** View-to-sensor mapping for tap-to-focus/meter always uses the actual rendered UI display rotation. */
    fun effectiveViewToSensorOrientationDegrees(): Int =
        computeCaptureOrientationDegrees(
            sensorOrientation = sensorOrientation,
            isFrontCamera = isFrontCamera,
            displayRotationDegrees = displayRotationDegrees,
            physicalCaptureRotationDegrees = null
        )

    /** Still capture (JPEG_ORIENTATION + DNG EXIF) prefers physical gravity orientation in AUTO mode. */
    fun effectiveCaptureOrientationDegrees(): Int =
        computeCaptureOrientationDegrees(
            sensorOrientation = sensorOrientation,
            isFrontCamera = isFrontCamera,
            displayRotationDegrees = displayRotationDegrees,
            physicalCaptureRotationDegrees = physicalCaptureRotationDegrees
        )

    fun toggleCameraPosition(): Boolean {
        val st = lifecycle.currentActiveSurfaceToken() as? SurfaceTexture
        isFrontCamera = !isFrontCamera
        requestedStandaloneCameraId = null
        shutterSpeedMode = ShutterSpeedMode.AUTO
        isAeLocked = false
        activeMeteringRect = null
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

    private val starting = java.util.concurrent.atomic.AtomicReference<Still?>(null)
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
    // Each still owns its delivery closure, preset snapshot and exactly one original-archive decision.
    private class Still(
        val angle: Int, val keep: Boolean,
        val receive: (ByteArray, kotlinx.coroutines.Deferred<Boolean>) -> Unit
    ) {
        val rawClaimed = AtomicBoolean(false)
        val needsJpeg = kotlinx.coroutines.CompletableDeferred<Boolean>()
        fun expireRaw() {
            if (rawClaimed.compareAndSet(false, true)) needsJpeg.complete(keep)
        }
    }
    private val pendingJpegs = ShutterPairs<Still>(4) { shot, bytes ->
        shot.receive(bytes, shot.needsJpeg)
    }

    private fun snapshotFor(result: TotalCaptureResult, generation: Long): RawWriteSnapshot? {
        val shot = result.request.tag as? Still ?: return null
        val chars = activeCharacteristics ?: return null
        if (!shot.rawClaimed.compareAndSet(false, true)) return null
        return RawWriteSnapshot(chars, shot.angle, generation, shot.keep)
    }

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
        if (resources.isEmpty()) return
        deviceQueue.release {
            runCatching { resources.session?.close() }
            runCatching { resources.device?.close() }
            runCatching { resources.imageReader?.close() }
            runCatching { resources.rawImageReader?.close() }
            runCatching { resources.previewSurface?.release() }
            resources.handlerThread?.quitSafely()
        }
    }

    private fun closeStaleDevice(camera: CameraDevice) {
        deviceQueue.release { runCatching { camera.close() } }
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
                decision.staleDeviceOnly?.let(::closeStaleDevice)
            }
            is Camera2LifecycleCoordinator.FailureDecision.ScheduleRetry -> {
                starting.set(null)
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
                starting.set(null)
                clearPendingRawBuffers()
                disposeResources(decision.resourcesToDispose, decision.cancelledRetry)
                onCameraSuspended(suspendedMessage)
            }
            is Camera2LifecycleCoordinator.FailureDecision.Fatal -> {
                starting.set(null)
                clearPendingRawBuffers()
                disposeResources(decision.resourcesToDispose, decision.cancelledRetry)
                onCameraError(fatalMessage)
            }
        }
    }

    private val nextLens = NextLensInfo<CameraDiscovery>()

    fun prepareLensInfo() {
        val front = isFrontCamera
        nextLens.prepare(front, deviceQueue) {
            if (hasCameraPermission()) discoverCamera(front) else null
        }
    }

    fun cancelLensPreparation() = nextLens.cancel()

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
            starting.set(null)
            clearPendingRawBuffers()
        }
        if (!outcome.staleResourcesToDispose.isEmpty() || outcome.cancelledRetry != null) {
            disposeResources(outcome.staleResourcesToDispose, outcome.cancelledRetry)
        }
        val ticket = outcome.ticket ?: return
        val startGen = ticket.sessionGen
        val readerCaptureGen = ticket.captureGen

        val front = isFrontCamera
        val pending = nextLens.take(front)
        // Never evaluate an unfinished query on the main thread. If lookup
        // is still in progress, the worker will reuse its result in FIFO order.
        val ready = pending?.takeIf { it.isInitialized() }?.value
        if (ready != null) {
            configureCamera(surfaceTexture, startGen, readerCaptureGen, ready)
            return
        }
        deviceQueue.queryIfCurrent(
            isCurrent = { lifecycle.isCallbackCurrent(startGen, readerCaptureGen) },
            query = { pending?.value ?: discoverCamera(front) },
            post = { work -> mainHandler.post { work() } }
        ) { info ->
            if (front != isFrontCamera || surfaceTexture.isReleased || !hasCameraPermission()) {
                stop()
            } else {
                configureCamera(surfaceTexture, startGen, readerCaptureGen, info)
            }
        }
    }

    private data class CameraDiscovery(
        val manager: CameraManager,
        val ids: String,
        val id: String,
        val logicalRearId: String?,
        val characteristics: CameraCharacteristics?,
        val logicalZoomRange: Range<Float>?,
        val physicalLenses: List<PhysicalLensSpec>,
        val topLevelLensSummary: String
    )

    // This cache is local to one attempt. A later start must see changes in
    // availability, permissions and physical lenses.
    private fun discoverCamera(front: Boolean): CameraDiscovery? = runCatching {
        val manager = context.getSystemService(Context.CAMERA_SERVICE) as CameraManager
        val ids = manager.cameraIdList
        val seen = mutableMapOf<String, CameraCharacteristics>()
        fun read(id: String) = seen.getOrPut(id) { manager.getCameraCharacteristics(id) }
        val logicalId = selectCameraId(ids, front, ::read) ?: return@runCatching null
        val standalone = if (!front) requestedStandaloneCameraId?.takeIf { it in ids && it !in failedStandaloneCameraIds } else null
        val openId = standalone ?: logicalId
        val logicalChars = runCatching { read(logicalId) }.getOrNull()
        val openChars = runCatching { read(openId) }.getOrNull() ?: logicalChars
        val blocked = synchronized(failedStandaloneCameraIds) { failedStandaloneCameraIds.toSet() }
        val lenses = if (front || logicalChars == null) {
            emptyList()
        } else {
            discoverPhysicalRearLenses(manager, logicalChars, logicalId, ids, blocked)
        }
        val logicalZoom = if (!front && logicalChars != null) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                logicalChars.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE) ?: Range(1.0f, 4.0f)
            } else {
                val maxDigital = logicalChars.get(CameraCharacteristics.SCALER_AVAILABLE_MAX_DIGITAL_ZOOM) ?: 4.0f
                Range(1.0f, maxDigital.coerceAtLeast(1.0f))
            }
        } else {
            null
        }
        val topSummary = ids.mapNotNull { id ->
            runCatching {
                val c = read(id)
                val facing = when (c.get(CameraCharacteristics.LENS_FACING)) {
                    CameraCharacteristics.LENS_FACING_BACK -> "B"
                    CameraCharacteristics.LENS_FACING_FRONT -> "F"
                    else -> "E"
                }
                val f = c.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)?.firstOrNull() ?: 0f
                val s = c.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
                val act = c.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
                val pix = c.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
                val eq = if (f > 0f && s != null) {
                    computeEquivalent35mm(f, s.width, s.height, act?.width() ?: 0, act?.height() ?: 0, pix?.width ?: 0, pix?.height ?: 0)
                } else 0f
                val eqText = if (eq > 1f) "${"%.1f".format(Locale.US, eq)}mm" else "-"
                "$id($facing:$eqText)"
            }.getOrNull()
        }.joinToString(",")
        CameraDiscovery(
            manager = manager,
            ids = ids.joinToString(","),
            id = openId,
            logicalRearId = if (front) null else logicalId,
            characteristics = openChars,
            logicalZoomRange = logicalZoom,
            physicalLenses = lenses,
            topLevelLensSummary = topSummary
        )
    }.getOrNull()

    @SuppressLint("MissingPermission")
    private fun configureCamera(
        surfaceTexture: SurfaceTexture,
        startGen: Long,
        readerCaptureGen: Long,
        info: CameraDiscovery?
    ) {
        if (info == null) {
            disposeResources(lifecycle.abortStartBeforeOpen(startGen))
            onCameraError("未检测到可用镜头，已切换至底片模式")
            return
        }
        val manager = info.manager
        val cameraId = info.id
        val characteristics = info.characteristics
        if (characteristics == null) {
            disposeResources(lifecycle.abortStartBeforeOpen(startGen))
            onCameraError("无法读取相机特性，已切换至底片模式")
            return
        }
        val thread = HandlerThread("PlataCamera2Thread").also { it.start() }
        val localHandler = SessionHandler(thread.looper)
        activeCharacteristics = characteristics
        activeOpenedCameraId = cameraId
        if (!isFrontCamera) {
            activeRearLogicalCameraId = info.logicalRearId ?: cameraId
        }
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
        val capabilities = characteristics.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
        val hasLogicalMultiCam = Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
            capabilities.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_LOGICAL_MULTI_CAMERA)
        val physicalLenses = info.physicalLenses
        isLogicalMultiCamera = !isFrontCamera && hasLogicalMultiCam && physicalLenses.size >= 2
        lastActivePhysicalCameraId = null

        val (nativeStops, classicStops, lensSummary) = if (isFrontCamera) {
            val frontStop = AdaptiveFocalStop("front_24", 24, 1.0f, "1×", true)
            Triple(listOf(frontStop), listOf(frontStop), "24mm (1×)")
        } else {
            val stopZoomRange = info.logicalZoomRange ?: zoomRatioRange
            buildAdaptiveFocalStopsFromSpecs(stopZoomRange, physicalLenses, Build.MANUFACTURER ?: "")
        }
        onFocalCapabilitiesDetected(nativeStops, classicStops, lensSummary)
        isFlashAvailable = characteristics.get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
        sensorOrientation = characteristics.get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 90
        minFocusDistanceDiopters = characteristics.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f
        sensorActiveArray = characteristics.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
        maxAfRegions = characteristics.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AF) ?: 0
        maxAeRegions = characteristics.get(CameraCharacteristics.CONTROL_MAX_REGIONS_AE) ?: 0
        supportsHighQualityNr = (characteristics.get(CameraCharacteristics.NOISE_REDUCTION_AVAILABLE_NOISE_REDUCTION_MODES) ?: IntArray(0))
            .contains(CaptureRequest.NOISE_REDUCTION_MODE_HIGH_QUALITY)
        supportsHighQualityEdge = (characteristics.get(CameraCharacteristics.EDGE_AVAILABLE_EDGE_MODES) ?: IntArray(0))
            .contains(CaptureRequest.EDGE_MODE_HIGH_QUALITY)
        supportsHighQualityAberration = (characteristics.get(CameraCharacteristics.COLOR_CORRECTION_AVAILABLE_ABERRATION_MODES) ?: IntArray(0))
            .contains(CaptureRequest.COLOR_CORRECTION_ABERRATION_MODE_HIGH_QUALITY)

        val map = characteristics.get(CameraCharacteristics.SCALER_STREAM_CONFIGURATION_MAP)
        val hasRawCapability = capabilities.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_RAW)
        val rawSizes = if (hasRawCapability) map?.getOutputSizes(ImageFormat.RAW_SENSOR) else null
        val largestRawSize = rawSizes?.maxByOrNull { it.width.toLong() * it.height.toLong() }
        // Hardcoded Hardware Tier: only open RAW_SENSOR pipeline on >6GB Flagship devices
        isRawSupported = (hardwareTier == HardwarePipelineTier.FLAGSHIP_ADAPTIVE) && hasRawCapability && largestRawSize != null
        onCapabilitiesDetected(isRawSupported, minFocusDistanceDiopters)

        val rawPreviewSizes = (map?.getOutputSizes(SurfaceTexture::class.java) ?: arrayOf(Size(1280, 960)))
            .map { it.width to it.height }
        val chosenPreview = OemCameraQuirks.selectSafe43PreviewDimensions(rawPreviewSizes)
        val previewSize = Size(chosenPreview.first, chosenPreview.second)

        val regularJpegSizes = (map?.getOutputSizes(ImageFormat.JPEG) ?: arrayOf(Size(4000, 3000)))
            .map { it.width to it.height }
        val highResJpegSizes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            map?.getHighResolutionOutputSizes(ImageFormat.JPEG)?.map { it.width to it.height }.orEmpty()
        } else {
            emptyList()
        }
        val chosenCapture = OemCameraQuirks.selectGolden43JpegDimensions(
            regularSizes = regularJpegSizes,
            highResSizes = highResJpegSizes,
            deviceName = Build.DEVICE ?: ""
        )
        val captureSize = Size(chosenCapture.first, chosenCapture.second)

        val configureRawStream = shouldConfigureRawStreamInSession(
            isRawSupported = isRawSupported,
            saveRawDngToGallery = saveRawDngToGallery,
            captureSourceMode = captureSourceMode,
            isLogicalMultiCamera = isLogicalMultiCamera,
            manufacturer = Build.MANUFACTURER ?: "",
            isFrontCamera = isFrontCamera
        )
        rawStreamConfiguredInSession = configureRawStream
        val logical = isLogicalMultiCamera
        val zoom = zoomRatioRange

        surfaceTexture.setDefaultBufferSize(previewSize.width, previewSize.height)
        onPreviewSizeSelected(previewSize.width, previewSize.height)
        onCameraTelemetryCaptured(
            previewSize.width,
            previewSize.height,
            captureSize.width,
            captureSize.height,
            isRawSupported,
            configureRawStream,
            logical,
            physicalLenses.size,
            nativeStops.map { "${it.mm}mm" },
            hardwareTier.name
        )

        var localPreviewSurface: Surface? = null
        var localRawReader: ImageReader? = null
        var localJpegReader: ImageReader? = null
        try {
            localPreviewSurface = Surface(surfaceTexture)
            localRawReader = if (configureRawStream && largestRawSize != null) {
                ImageReader.newInstance(
                    largestRawSize.width,
                    largestRawSize.height,
                    ImageFormat.RAW_SENSOR,
                    3
                ).apply {
                    setOnImageAvailableListener({ reader ->
                        val img = runCatching { reader.acquireNextImage() }.getOrNull() ?: return@setOnImageAvailableListener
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
                    val image = runCatching { reader.acquireNextImage() }.getOrNull() ?: return@setOnImageAvailableListener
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
                        synchronized(rawSyncLock) {
                            if (lifecycle.isCallbackCurrent(startGen, readerCaptureGen)) {
                                pendingJpegs.image(image.timestamp, bytes)
                            }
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

        val callbacks = object : CameraDevice.StateCallback() {
            override fun onOpened(camera: CameraDevice) {
                if (surfaceTexture.isReleased || !hasCameraPermission()) {
                    closeStaleDevice(camera)
                    if (lifecycle.isCallbackCurrent(startGen, readerCaptureGen)) stop()
                    return
                }
                if (!lifecycle.onDeviceOpened(startGen, camera, surfaceTexture.isReleased)) {
                    closeStaleDevice(camera)
                    return
                }
                // The open may complete after a surface or permission change.
                // Configure streams only on the worker that owns this session.
                if (!localHandler.post { createSession(camera, startGen) } &&
                    lifecycle.isCallbackCurrent(startGen, readerCaptureGen)
                ) stop()
            }

            override fun onDisconnected(camera: CameraDevice) {
                val stopOutcome = lifecycle.onDeviceDisconnected(startGen)
                if (stopOutcome == null) {
                    closeStaleDevice(camera)
                    return
                }
                starting.set(null)
                clearPendingRawBuffers()
                val toDispose = if (stopOutcome.resourcesToDispose.device == null) {
                    stopOutcome.resourcesToDispose.copy(device = camera)
                } else {
                    stopOutcome.resourcesToDispose
                }
                disposeResources(toDispose, stopOutcome.cancelledRetry)
            }

            override fun onError(camera: CameraDevice, error: Int) {
                if (fallbackFromStandaloneCameraIfNeeded(cameraId, "onError($error)", surfaceTexture)) {
                    closeStaleDevice(camera)
                    return
                }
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
        }
        deviceQueue.openIfCurrent({ lifecycle.isCallbackCurrent(startGen, readerCaptureGen) }) {
            if (surfaceTexture.isReleased || !hasCameraPermission()) {
                mainHandler.post { if (lifecycle.isCallbackCurrent(startGen, readerCaptureGen)) stop() }
                return@openIfCurrent
            }
            // Device callbacks can outlive a per-session worker. Dispatch them to
            // the stable main looper, with all blocking open/close calls on deviceQueue.
            runCatching { manager.openCamera(cameraId, callbacks, mainHandler) }.onFailure { err ->
                mainHandler.post {
                    if (!lifecycle.isCallbackCurrent(startGen, readerCaptureGen)) return@post
                    if (fallbackFromStandaloneCameraIfNeeded(cameraId, err.javaClass.simpleName, surfaceTexture)) {
                        return@post
                    }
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
            // Querying vendor extensions may block on Binder. Let the open
            // proceed first and keep diagnostics off the UI thread.
            if (lifecycle.isCallbackCurrent(startGen, readerCaptureGen)) {
                emitCamera2HardwareFingerprint(
                    manager, cameraId, characteristics, physicalLenses,
                    regularJpegSizes, highResJpegSizes, previewSize, captureSize,
                    configureRawStream, info.ids, info.topLevelLensSummary, logical, zoom
                )
            }
        }
    }

    /**
     * Circuit-breaker: if an OEM blocks opening a standalone top-level physical rear camera ID
     * (e.g. hidden/protected auxiliary sensor), blacklist that ID for this process and cleanly
     * fall back to the logical rear camera `"0"` without crashing or leaving a black preview.
     */
    private fun fallbackFromStandaloneCameraIfNeeded(
        failedId: String,
        reason: String,
        surfaceTexture: SurfaceTexture
    ): Boolean {
        val standalone = requestedStandaloneCameraId ?: return false
        if (isFrontCamera || standalone != failedId || failedId == activeRearLogicalCameraId) return false
        failedStandaloneCameraIds.add(failedId)
        requestedStandaloneCameraId = null
        nextLens.cancel()
        onDiagnosticsLog("Standalone rear camera id=$failedId failed ($reason); circuit-breaker reverting to logical rear camera")
        if (!surfaceTexture.isReleased && hasCameraPermission()) {
            stop()
            start(surfaceTexture)
        }
        return true
    }

    fun updateExposureBias(ev: Float) {
        exposureBiasEV = ev.coerceIn(-2.0f, 2.0f)
        applyRepeatingPreviewRequest()
    }

    @Volatile private var quickSnapEnabled = false
    @Volatile private var quickSnapZoom = 1f
    @Volatile var lastMeteredExposureValue = 7f
        private set

    fun setQuickSnap(enabled: Boolean, zoomRatio: Float = 1f) {
        if (quickSnapEnabled == enabled && quickSnapZoom == zoomRatio) return
        quickSnapZoom = zoomRatio
        quickSnapEnabled = enabled
        if (enabled) isVirtualNDActive = false
        if (enabled && !isFrontCamera && requestedStandaloneCameraId != null) {
            requestedStandaloneCameraId = null
            nextLens.cancel()
            val st = lifecycle.currentActiveSurfaceToken() as? SurfaceTexture
            if (st != null && !st.isReleased && lifecycle.currentSession() != null) {
                stop()
                start(st)
                return
            }
        }
        applyRepeatingPreviewRequest()
    }

    fun updateZoomRatio(ratio: Float) {
        activeZoomRatio = ratio.coerceIn(zoomRatioRange.lower, zoomRatioRange.upper.coerceAtMost(10.0f))
        applyRepeatingPreviewRequest()
    }

    /**
     * Routes a focal-stop selection to either logical rear `"0"` `CONTROL_ZOOM_RATIO` (zero-latency)
     * or a verified standalone top-level physical rear camera ID with automatic circuit-breaker fallback.
     */
    fun updateFocalStop(stop: AdaptiveFocalStop) {
        if (isFrontCamera) {
            updateZoomRatio(1.0f)
            return
        }
        val desiredStandalone = stop.openCameraId?.takeIf { it !in failedStandaloneCameraIds }
        val currentStandalone = requestedStandaloneCameraId
        if (desiredStandalone != currentStandalone) {
            requestedStandaloneCameraId = desiredStandalone
            activeZoomRatio = if (desiredStandalone != null) 1.0f else stop.zoomRatio.coerceIn(zoomRatioRange.lower, zoomRatioRange.upper.coerceAtMost(10.0f))
            nextLens.cancel()
            val st = lifecycle.currentActiveSurfaceToken() as? SurfaceTexture
            if (st != null && !st.isReleased && lifecycle.currentSession() != null) {
                stop()
                start(st)
                return
            }
        }
        val targetZoom = if (desiredStandalone != null) 1.0f else stop.zoomRatio
        updateZoomRatio(targetZoom)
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
        val (sx, sy) = mapNormalizedViewToSensor(normX, normY, effectiveViewToSensorOrientationDegrees())
        val cx = (sx * array.width()).roundToInt().coerceIn(0, array.width() - 1)
        val cy = (sy * array.height()).roundToInt().coerceIn(0, array.height() - 1)
        val half = (minOf(array.width(), array.height()) * 0.08f).roundToInt().coerceAtLeast(32)
        val left = (cx - half).coerceIn(0, (array.width() - 2).coerceAtLeast(0))
        val top = (cy - half).coerceIn(0, (array.height() - 2).coerceAtLeast(0))
        val right = (cx + half).coerceIn(left + 1, array.width())
        val bottom = (cy + half).coerceIn(top + 1, array.height())
        requestMetering(MeteringRectangle(left, top, right - left, bottom - top, 900))
    }

    /** Resets spot exposure metering (and AF only when in AF mode) back to center. */
    fun resetCenterFocusAndMeter() = requestMetering(null)

    private fun requestMetering(region: MeteringRectangle?) {
        activeMeteringRect = region
        val autofocusAtTap = snapFocusMode == SnapFocusMode.AF
        val worker = cameraHandler ?: return
        if (lifecycle.currentSession() == null) return
        worker.post {
            // A later focus tap, mode change or camera switch supersedes this request.
            if (activeMeteringRect !== region || cameraHandler !== worker) return@post
            val preview = lifecycle.previewFor(Thread.currentThread()) ?: return@post
            val autofocus = autofocusAtTap && snapFocusMode == SnapFocusMode.AF
            if (region != null || autofocus) {
                runCatching {
                    val trigger = preview.device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                        addTarget(preview.surface)
                        configureAeAndFlash(this, forStillCapture = false)
                        if (autofocus) {
                            set(CaptureRequest.CONTROL_AF_TRIGGER, if (region == null)
                                CaptureRequest.CONTROL_AF_TRIGGER_CANCEL else CaptureRequest.CONTROL_AF_TRIGGER_START)
                        }
                        if (region != null && !isAeLocked) {
                            set(CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER, CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER_START)
                        }
                    }.build()
                    preview.session.capture(trigger, createPreviewCaptureCallback(preview.sessionGen), worker)
                }
            }
            if (cameraHandler === worker) applyRepeatingPreviewRequest()
        }
    }

    fun setSuperSnapFocusDiopters(diopters: Float?) {
        superSnapFocusDiopters = diopters
        applyRepeatingPreviewRequest()
    }

    fun updateCaptureSourceMode(mode: CaptureSourceMode, saveDng: Boolean) {
        captureSourceMode = mode
        saveRawDngToGallery = saveDng
        val shouldHaveRaw = shouldConfigureRawStreamInSession(
            isRawSupported = isRawSupported,
            saveRawDngToGallery = saveDng,
            captureSourceMode = mode,
            isLogicalMultiCamera = isLogicalMultiCamera,
            manufacturer = Build.MANUFACTURER ?: "",
            isFrontCamera = isFrontCamera
        )
        if (shouldHaveRaw != rawStreamConfiguredInSession) {
            val st = lifecycle.currentActiveSurfaceToken() as? SurfaceTexture
            if (st != null && !st.isReleased && lifecycle.currentSession() != null) {
                stop()
                start(st)
            }
        }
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
        if (quickSnapEnabled) {
            builder.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE)
            builder.set(CaptureRequest.CONTROL_AE_MODE, CaptureRequest.CONTROL_AE_MODE_ON)
            builder.set(CaptureRequest.CONTROL_AE_LOCK, false)
            builder.set(CaptureRequest.CONTROL_AE_EXPOSURE_COMPENSATION, 0)
            builder.set(CaptureRequest.FLASH_MODE, CaptureRequest.FLASH_MODE_OFF)
            val ratio = if (isFrontCamera) 1f else quickSnapZoom
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                builder.set(CaptureRequest.CONTROL_ZOOM_RATIO, ratio.coerceIn(zoomRatioRange.lower, zoomRatioRange.upper))
            } else {
                sensorActiveArray?.let { array ->
                    val safeRatio = ratio.coerceAtLeast(1f)
                    val w = (array.width() / safeRatio / 2f).toInt().coerceAtLeast(1)
                    val h = (array.height() / safeRatio / 2f).toInt().coerceAtLeast(1)
                    builder.set(CaptureRequest.SCALER_CROP_REGION, Rect(
                        array.centerX() - w, array.centerY() - h, array.centerX() + w, array.centerY() + h
                    ))
                }
            }
            return
        }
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
        } else if (activeZoomRatio > 1.01f) {
            sensorActiveArray?.let { array ->
                val safeRatio = activeZoomRatio.coerceIn(1.0f, zoomRatioRange.upper.coerceAtMost(10.0f))
                val w = (array.width() / safeRatio / 2f).toInt().coerceAtLeast(1)
                val h = (array.height() / safeRatio / 2f).toInt().coerceAtLeast(1)
                builder.set(
                    CaptureRequest.SCALER_CROP_REGION,
                    Rect(
                        array.centerX() - w,
                        array.centerY() - h,
                        array.centerX() + w,
                        array.centerY() + h
                    )
                )
            }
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

    private val refreshPreview = Runnable {
        val worker = cameraHandler ?: return@Runnable
        if (worker.looper !== Looper.myLooper()) return@Runnable
        val preview = lifecycle.previewFor(Thread.currentThread()) ?: return@Runnable
        runCatching {
            val request = preview.device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply {
                addTarget(preview.surface)
                configureAeAndFlash(this, forStillCapture = false)
            }.build()
            preview.session.setRepeatingRequest(request, createPreviewCaptureCallback(preview.sessionGen), worker)
        }
    }

    private fun applyRepeatingPreviewRequest() {
        val worker = cameraHandler ?: return
        if (lifecycle.currentSession() == null) return
        // Consecutive dial updates need only the latest setting. Never coalesce
        // still captures, which have their own reservation and delivery contract.
        worker.removeCallbacks(refreshPreview)
        if (worker.looper === Looper.myLooper()) refreshPreview.run() else worker.post(refreshPreview)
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
                if (lifecycle.onStablePreviewFrame(expectedSessionGen)) {
                    cameraHandler?.let { prepareStillTemplate(it, session) }
                }

                val now = System.currentTimeMillis()
                if (now - lastTelemetryMs < 260L) return
                lastTelemetryMs = now
                pollThermalHeadroomIfDue(now)

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && isLogicalMultiCamera) {
                    val activePhys = result.get(android.hardware.camera2.CaptureResult.LOGICAL_MULTI_CAMERA_ACTIVE_PHYSICAL_ID)
                    if (!activePhys.isNullOrEmpty() && activePhys != lastActivePhysicalCameraId) {
                        lastActivePhysicalCameraId = activePhys
                        val effZoom = if (quickSnapEnabled) quickSnapZoom else activeZoomRatio
                        val focalMm = result.get(android.hardware.camera2.CaptureResult.LENS_FOCAL_LENGTH)
                        val focusD = result.get(android.hardware.camera2.CaptureResult.LENS_FOCUS_DISTANCE)
                        val isoNow = result.get(TotalCaptureResult.SENSOR_SENSITIVITY)
                        onDiagnosticsLog(
                            "Active physical lens -> id=$activePhys reqZoom=${"%.2f".format(Locale.US, effZoom)}x " +
                                "focalMm=${focalMm?.let { "%.2f".format(Locale.US, it) } ?: "-"} " +
                                "focusD=${focusD?.let { "%.2f".format(Locale.US, it) } ?: "-"} " +
                                "iso=${isoNow ?: "-"}"
                        )
                    }
                }

                val iso = result.get(TotalCaptureResult.SENSOR_SENSITIVITY) ?: 400
                lastLiveIso = iso
                val expNs = result.get(TotalCaptureResult.SENSOR_EXPOSURE_TIME) ?: 2_000_000L
                lastExposureTimeNs = expNs
                val aperture = result.get(TotalCaptureResult.LENS_APERTURE)?.takeIf { it > 0f } ?: 1.8f
                lastMeteredExposureValue = kotlin.math.log2(
                    aperture * aperture * 1_000_000_000f / expNs.coerceAtLeast(1L) * 100f / iso.coerceAtLeast(1)
                )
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
                onTelemetryUpdate(iso, shutterLabel, lastMeteredExposureValue)
            }
        }

    @Suppress("DEPRECATION")
    private fun createSession(camera: CameraDevice, startGen: Long) {
        if (lifecycle.currentSessionGeneration() != startGen) return
        runCatching {
            // A stop can close an ImageReader while the worker obtains its surface.
            val pSurface = lifecycle.currentPreviewSurface() ?: return
            val rSurface = lifecycle.currentImageReader()?.surface ?: return
            val outputs = buildList {
                add(pSurface)
                add(rSurface)
                lifecycle.currentRawImageReader()?.surface?.let { add(it) }
            }
            if (lifecycle.currentSessionGeneration() != startGen) return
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
            if (lifecycle.currentSessionGeneration() != startGen) return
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
        if (!shouldUseRawForShotContext(
                isLogicalMultiCamera = isLogicalMultiCamera,
                activeZoomRatio = activeZoomRatio,
                quickSnapEnabled = quickSnapEnabled
            )
        ) {
            lastRawFallbackReason = "变焦/副摄自动启用多摄光学融合流"
            return false
        }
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
                    val reason = "DNG 归档暂不可用，将尝试保存相机 JPEG"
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

    private fun prepareStillTemplate(worker: SessionHandler, session: CameraCaptureSession) {
        worker.post {
            if (cameraHandler !== worker || lifecycle.currentSession() !== session) return@post
            worker.stillTemplate.prepare {
                runCatching { session.device.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE) }.getOrNull()
            }
        }
    }

    fun captureStillNegative(receive: (ByteArray, kotlinx.coroutines.Deferred<Boolean>) -> Unit): Boolean {
        val worker = cameraHandler ?: return false
        val preview = lifecycle.previewFor(worker.looper.thread) ?: return false
        val camera = preview.device
        val session = preview.session
        val shotSessionGen = preview.sessionGen
        val shotGeneration = lifecycle.currentCaptureGeneration()
        val rSurface = runCatching { lifecycle.currentImageReader()?.surface }.getOrNull() ?: return false

        val keep = saveRawDngToGallery
        val rawSurface = if (keep && shouldUseRawForCurrentShot()) {
            runCatching { lifecycle.currentRawImageReader()?.surface }.getOrNull()
        } else null
        if (cameraHandler !== worker || !lifecycle.isCallbackCurrent(shotSessionGen, shotGeneration)) return false
        val shot = Still(effectiveCaptureOrientationDegrees(), keep, receive)
        if (!starting.compareAndSet(null, shot)) return false
        if (rawSurface == null) {
            shot.rawClaimed.set(true)
            shot.needsJpeg.complete(resolveShotColorArchivePlan(keep, false))
        }
        synchronized(rawSyncLock) {
            if (!pendingJpegs.reserve(shot)) {
                starting.compareAndSet(shot, null)
                return false
            }
        }
        val accepted = runCatching {
            // Keep exposure, focus, JPEG orientation and RAW choices at shutter time.
            // An immediate first shot can still proceed before the template is ready.
            val builder = worker.stillTemplate.take() ?: camera.createCaptureRequest(CameraDevice.TEMPLATE_STILL_CAPTURE)
            val request = builder.apply {
                setTag(shot)
                addTarget(rSurface)
                if (rawSurface != null) {
                    addTarget(rawSurface)
                    // Mandatory Camera2 RAW metadata (NEVER set EDGE_MODE_OFF / NOISE_REDUCTION_MODE_OFF on shared JPEG+RAW request,
                    // as RAW_SENSOR is unaffected by ISP modes while OFF disables HDR+ / Super Res Zoom / MFNR on the JPEG develop stream!)
                    set(CaptureRequest.STATISTICS_LENS_SHADING_MAP_MODE, CaptureRequest.STATISTICS_LENS_SHADING_MAP_MODE_ON)
                    set(CaptureRequest.STATISTICS_HOT_PIXEL_MAP_MODE, true)
                }
                if (supportsHighQualityNr) {
                    set(CaptureRequest.NOISE_REDUCTION_MODE, CaptureRequest.NOISE_REDUCTION_MODE_HIGH_QUALITY)
                }
                if (supportsHighQualityEdge) {
                    set(CaptureRequest.EDGE_MODE, CaptureRequest.EDGE_MODE_HIGH_QUALITY)
                }
                if (supportsHighQualityAberration) {
                    set(CaptureRequest.COLOR_CORRECTION_ABERRATION_MODE, CaptureRequest.COLOR_CORRECTION_ABERRATION_MODE_HIGH_QUALITY)
                }
                // Preserve Pixel HDR+ / modern multi-frame ZSL on standard TEMPLATE_STILL_CAPTURE
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    set(CaptureRequest.CONTROL_ENABLE_ZSL, true)
                }
                configureAeAndFlash(this, forStillCapture = true)
                // Tensor / Exynos / Snapdragon 3A redline: never trigger AE precapture while AE is locked
                if (isAeLocked) {
                    set(CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER, CaptureRequest.CONTROL_AE_PRECAPTURE_TRIGGER_IDLE)
                }
                val shotZoom = if (quickSnapEnabled) quickSnapZoom else activeZoomRatio
                set(CaptureRequest.JPEG_QUALITY, OemCameraQuirks.stillCaptureJpegQuality(shotZoom))
                set(CaptureRequest.JPEG_ORIENTATION, shot.angle)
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
                        if (!lifecycle.isCallbackCurrent(shotSessionGen, shotGeneration)) return
                        synchronized(rawSyncLock) { pendingJpegs.started(shot, timestamp) }
                        starting.compareAndSet(shot, null)
                    }

                    override fun onCaptureCompleted(
                        s: CameraCaptureSession,
                        req: CaptureRequest,
                        result: TotalCaptureResult
                    ) {
                        if (!lifecycle.isCallbackCurrent(shotSessionGen, shotGeneration)) return
                        result.get(android.hardware.camera2.CaptureResult.SENSOR_TIMESTAMP)?.let { ts ->
                            synchronized(rawSyncLock) { pendingJpegs.started(shot, ts) }
                        }
                        starting.compareAndSet(shot, null)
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
                        if (!lifecycle.isCallbackCurrent(shotSessionGen, shotGeneration)) return
                        starting.compareAndSet(shot, null)
                        val lost = synchronized(rawSyncLock) { pendingJpegs.cancel(shot) }
                        shot.expireRaw()
                        if (lost) onRawFallbackBanner("底片保存失败，请重试")
                        applyRepeatingPreviewRequest()
                    }
                },
                worker
            )
            mainHandler.postDelayed({
                shot.expireRaw()
                val lost = synchronized(rawSyncLock) { pendingJpegs.cancel(shot) }
                if (lost && lifecycle.isCallbackCurrent(shotSessionGen, shotGeneration)) {
                    starting.compareAndSet(shot, null)
                    onRawFallbackBanner("底片保存失败，请重试")
                }
            }, 10_000L)
            true
        }.getOrElse {
            synchronized(rawSyncLock) { pendingJpegs.cancel(shot) }
            starting.compareAndSet(shot, null)
            false
        }
        prepareStillTemplate(worker, session)
        return accepted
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
                snapshot = snapshotFor(found.result, readerGen)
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
                snapshot = snapshotFor(result, shotGen)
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
        val shot = captureResult.request.tag as Still
        if (inFlightDngWrites.incrementAndGet() > 2 || !snapshot.saveDngToGallery ||
            snapshot.generation != lifecycle.currentCaptureGeneration()) {
            inFlightDngWrites.decrementAndGet()
            runCatching { rawImage.close() }
            shot.needsJpeg.complete(shot.keep)
            return
        }
        val job = Runnable {
            var dngSaved = false
            try {
                val stamp = SimpleDateFormat("yyyyMMdd_HHmmss", Locale.US).format(Date())
                val name = "Ag47_RAW_${stamp}_${java.util.UUID.randomUUID()}.dng"
                val current = { snapshot.generation == lifecycle.currentCaptureGeneration() }
                dngSaved = publishImage(context, name, "image/x-adobe-dng", current) { out ->
                    DngCreator(snapshot.characteristics, captureResult).use { creator ->
                        creator.setOrientation(exifOrientationFromSensor(snapshot.captureOrientationDeg))
                        creator.setDescription("Ag47 Native RAW_SENSOR Negative (Zero-Sharpen)")
                        creator.writeImage(out, rawImage)
                    }
                    true
                } != null
                if (dngSaved) {
                    runCatching { onRawDngSaved(name) }
                } else if (current()) {
                    val reason = "DNG 归档暂不可用，将尝试保存相机 JPEG"
                    lastRawFallbackReason = reason
                    onRawFallbackBanner(reason)
                }
            } finally {
                runCatching { rawImage.close() }
                shot.needsJpeg.complete(shot.keep && !dngSaved)
                inFlightDngWrites.decrementAndGet()
            }
        }
        try {
            dngWriteExecutor.execute(job)
        } catch (_: java.util.concurrent.RejectedExecutionException) {
            inFlightDngWrites.decrementAndGet()
            runCatching { rawImage.close() }
            shot.needsJpeg.complete(shot.keep)
        }
    }

    private fun clearPendingRawBuffers() {
        synchronized(rawSyncLock) {
            pendingJpegs.reset().forEach { it.expireRaw() }
            pruneStalePendingRawLocked(System.currentTimeMillis(), forceAll = true)
        }
    }

    fun stop() {
        cancelLensPreparation()
        val stopOutcome = lifecycle.stop()
        starting.set(null)
        clearPendingRawBuffers()
        cameraHandler = null
        disposeResources(stopOutcome.resourcesToDispose, stopOutcome.cancelledRetry)
    }

    /**
     * Emits a compact, anonymized `camera2_diag_v2026_12` hardware fingerprint to diagnostics on open
     * so any Android device report can be diagnosed deterministically from a single log.
     */
    private fun emitCamera2HardwareFingerprint(
        manager: CameraManager,
        cameraId: String,
        characteristics: CameraCharacteristics,
        physicalLenses: List<PhysicalLensSpec>,
        regularJpegSizes: List<Pair<Int, Int>>,
        highResJpegSizes: List<Pair<Int, Int>>,
        previewSize: Size,
        captureSize: Size,
        configureRawStream: Boolean,
        topIds: String,
        topLevelLensSummary: String,
        isLogicalMultiCamera: Boolean,
        zoomRatioRange: Range<Float>
    ) {
        runCatching {
            val hwLevel = when (characteristics.get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)) {
                CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_3 -> "LEVEL_3"
                CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_FULL -> "FULL"
                CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_LIMITED -> "LIMITED"
                CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL_EXTERNAL -> "EXTERNAL"
                else -> "LEGACY"
            }
            val soc = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) Build.SOC_MODEL else Build.HARDWARE
            val physSize = characteristics.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
            val pixArr = characteristics.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
            val actArr = characteristics.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
            val topJpeg = regularJpegSizes
                .sortedByDescending { (w, h) -> w.toLong() * h.toLong() }
                .take(5)
                .joinToString(",") { (w, h) -> "${w}x${h}" }
            val hiResJpeg = highResJpegSizes
                .sortedByDescending { (w, h) -> w.toLong() * h.toLong() }
                .take(3)
                .joinToString(",") { (w, h) -> "${w}x${h}" }
            val extSummary = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                runCatching {
                    val extChars = manager.getCameraExtensionCharacteristics(cameraId)
                    extChars.supportedExtensions.joinToString(",") { ext ->
                        when (ext) {
                            android.hardware.camera2.CameraExtensionCharacteristics.EXTENSION_AUTOMATIC -> "AUTO"
                            android.hardware.camera2.CameraExtensionCharacteristics.EXTENSION_HDR -> "HDR"
                            android.hardware.camera2.CameraExtensionCharacteristics.EXTENSION_NIGHT -> "NIGHT"
                            android.hardware.camera2.CameraExtensionCharacteristics.EXTENSION_BOKEH -> "BOKEH"
                            android.hardware.camera2.CameraExtensionCharacteristics.EXTENSION_FACE_RETOUCH -> "RETOUCH"
                            else -> ext.toString()
                        }
                    }
                }.getOrDefault("")
            } else {
                ""
            }
            onDiagnosticsLog(
                "Camera2[v2026_12] mfg=${Build.MANUFACTURER} model=${Build.MODEL} dev=${Build.DEVICE} " +
                    "soc=$soc sdk=${Build.VERSION.SDK_INT} topIds=[$topIds] topLenses=[$topLevelLensSummary] openId=$cameraId hw=$hwLevel " +
                    "logicalMulti=$isLogicalMultiCamera zoom=[${"%.2f".format(Locale.US, zoomRatioRange.lower)}..${"%.2f".format(Locale.US, zoomRatioRange.upper)}] " +
                    "sensorMm=${physSize?.let { "${"%.2f".format(Locale.US, it.width)}x${"%.2f".format(Locale.US, it.height)}" } ?: "-"} " +
                    "pix=${pixArr?.let { "${it.width}x${it.height}" } ?: "-"} " +
                    "act=${actArr?.let { "${it.width()}x${it.height()}" } ?: "-"} " +
                    "preview=${previewSize.width}x${previewSize.height} capture=${captureSize.width}x${captureSize.height} " +
                    "rawStream=$configureRawStream ext=[$extSummary] " +
                    "topJpeg=[$topJpeg] hiResJpeg=[$hiResJpeg] " +
                    "phys=[${physicalLenses.joinToString { "${it.id}:${"%.1f".format(Locale.US, it.eq35mmExact)}mm${if (it.isStandaloneTopLevel) "*" else ""}" }}]"
            )
        }
    }

    private fun selectCameraId(
        ids: Array<out String>, front: Boolean, read: (String) -> CameraCharacteristics
    ): String? {
        val targetFacing = if (front) CameraCharacteristics.LENS_FACING_FRONT else CameraCharacteristics.LENS_FACING_BACK
        return runCatching {
            val matching = ids.filter { id ->
                val chars = runCatching { read(id) }.getOrNull() ?: return@filter false
                val facing = chars.get(CameraCharacteristics.LENS_FACING)
                val caps = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
                if (facing != targetFacing || !caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_BACKWARD_COMPATIBLE)) {
                    return@filter false
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
                    caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_MONOCHROME)
                ) {
                    return@filter false
                }
                val pix = chars.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
                val mp = if (pix != null) pix.width.toLong() * pix.height.toLong() else 0L
                val minFocus = chars.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 0f
                // Reject <=2.3MP macro/depth filler nodes and <=5.2MP fixed-focus filler nodes on rear array
                if (!front && (mp in 1L..2_300_000L || (mp in 1L..5_200_000L && minFocus == 0f))) {
                    return@filter false
                }
                true
            }
            if (front && matching.size > 1) {
                // On Samsung etc., front ID "3" is a center-cropped virtual node of physical "1";
                // pick the front sensor with the largest physical sensor area!
                matching.maxByOrNull { id ->
                    val s = runCatching {
                        read(id).get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
                    }.getOrNull()
                    if (s != null) s.width * s.height else 0f
                }
            } else if (!front && matching.size > 1 && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                // Prefer logical multi-camera with the richest physical rear lens array & widest optical zoom span
                matching.maxByOrNull { id ->
                    val chars = read(id)
                    val caps = chars.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
                    val isLogical = if (caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_LOGICAL_MULTI_CAMERA)) 10_000 else 0
                    val physCount = chars.physicalCameraIds.size * 100
                    val zoomSpan = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        val zr = chars.get(CameraCharacteristics.CONTROL_ZOOM_RATIO_RANGE)
                        if (zr != null) ((zr.upper - zr.lower) * 10f).roundToInt().coerceAtMost(90) else 0
                    } else 0
                    isLogical + physCount + zoomSpan
                }
            } else {
                matching.firstOrNull()
            } ?: ids.firstOrNull { id ->
                read(id).get(CameraCharacteristics.LENS_FACING) == targetFacing
            } ?: ids.firstOrNull()
        }.getOrNull()
    }

    private fun chooseOptimalSize(sizes: Array<Size>, maxWidth: Int, maxHeight: Int): Size {
        val chosen = chooseOptimalDimensionsPure(sizes.map { it.width to it.height }, maxWidth, maxHeight)
        return Size(chosen.first, chosen.second)
    }

    companion object {
        private val deviceQueue = CameraDeviceQueue()

        data class PhysicalLensSpec(
            val id: String,
            val eq35mmExact: Float,
            val isStandaloneTopLevel: Boolean = false
        ) {
            val eq35mmRounded: Int get() = eq35mmExact.roundToInt()
        }

        /**
         * Pure optimal 4:3 stream size selector (100% JVM-testable without android.util.Size stub).
         * Prefers the largest 4:3 output within [maxWidth] x [maxHeight] so flagship 12–12.5MP streams
         * (e.g. Google Pixel 4080x3072, Samsung 4000x3000) are chosen instead of dropping to 2–3MP!
         */
        internal fun chooseOptimalDimensionsPure(
            sizes: List<Pair<Int, Int>>,
            maxWidth: Int,
            maxHeight: Int
        ): Pair<Int, Int> {
            val candidates = sizes.filter { (w, h) -> w <= maxWidth && h <= maxHeight }
            val targetRatio = 4f / 3f
            return (candidates.ifEmpty { sizes })
                .minByOrNull { (w, h) ->
                    val ratio = w.toFloat() / h.coerceAtLeast(1).toFloat()
                    kotlin.math.abs(ratio - targetRatio) * 10000f - (w.toLong() * h.toLong()) / 100000f
                } ?: (1280 to 960)
        }

        /**
         * Computes true 35mm full-frame diagonal equivalent focal length from physical lens & sensor geometry,
         * accounting for active-array crop ratio when `SENSOR_INFO_ACTIVE_ARRAY_SIZE < SENSOR_INFO_PIXEL_ARRAY_SIZE`.
         */
        internal fun computeEquivalent35mm(
            focalLengthMm: Float,
            sensorWidthMm: Float,
            sensorHeightMm: Float,
            activeArrayWidth: Int = 0,
            activeArrayHeight: Int = 0,
            pixelArrayWidth: Int = 0,
            pixelArrayHeight: Int = 0
        ): Float {
            if (focalLengthMm <= 0f || sensorWidthMm <= 0f || sensorHeightMm <= 0f) return 0f
            val effW = if (activeArrayWidth in 1..pixelArrayWidth && pixelArrayWidth > 0) {
                sensorWidthMm * (activeArrayWidth.toFloat() / pixelArrayWidth.toFloat())
            } else {
                sensorWidthMm
            }
            val effH = if (activeArrayHeight in 1..pixelArrayHeight && pixelArrayHeight > 0) {
                sensorHeightMm * (activeArrayHeight.toFloat() / pixelArrayHeight.toFloat())
            } else {
                sensorHeightMm
            }
            val diag = kotlin.math.hypot(effW.toDouble(), effH.toDouble()).toFloat()
            if (diag <= 0.1f) return 0f
            return (focalLengthMm * 43.266617f) / diag
        }

        /**
         * Maps a raw physical telephoto magnification ratio (`teleEq / wideEq`) to the OEM HAL's
         * canonical `CONTROL_ZOOM_RATIO` optical switch threshold via [OemCameraQuirks].
         */
        internal fun snapOpticalTeleZoomRatio(
            rawRatio: Float,
            maxZoom: Float,
            manufacturer: String = ""
        ): Pair<Float, String> {
            val aligned = OemCameraQuirks.alignToHalSwitchThreshold(manufacturer, rawRatio)
            val targetZoom = maxOf(rawRatio, aligned).coerceIn(1.8f, maxZoom.coerceAtLeast(1.8f))
            val tag = if (kotlin.math.abs(targetZoom - targetZoom.roundToInt()) < 0.12f) {
                "${targetZoom.roundToInt()}×"
            } else {
                String.format(Locale.US, "%.1f×", targetZoom)
            }
            return targetZoom to tag
        }

        /**
         * On logical multi-camera devices (e.g. Google Pixel Pro / Pro Fold, Galaxy S-Ultra), configuring a
         * logical RAW_SENSOR stream inside the CameraCaptureSession locks Tensor/OEM HAL out of HDR+,
         * Super Res Zoom, and physical telephoto sensor switching. On OPPO/OnePlus/Realme CamX HAL,
         * simultaneous Preview + RAW_SENSOR + JPEG causes `-38` session rejection and is always disabled.
         */
        internal fun shouldConfigureRawStreamInSession(
            isRawSupported: Boolean,
            saveRawDngToGallery: Boolean,
            captureSourceMode: CaptureSourceMode,
            isLogicalMultiCamera: Boolean,
            manufacturer: String = "",
            isFrontCamera: Boolean = false
        ): Boolean {
            if (!isRawSupported || !saveRawDngToGallery) return false
            if (OemCameraQuirks.forbidSimultaneousRawAndJpeg(manufacturer)) return false
            return when (captureSourceMode) {
                CaptureSourceMode.PROCESSED -> false
                CaptureSourceMode.FORCE_RAW -> !isFrontCamera
                CaptureSourceMode.AUTO_RAW ->
                    !isLogicalMultiCamera && !isFrontCamera && !OemCameraQuirks.forbidAutoRawStream(manufacturer)
            }
        }

        /**
         * Never attach a 1x-wide-sized logical RAW_SENSOR target when shooting on ultrawide/telephoto/zoomed
         * focal stops on a logical multi-camera, preventing HAL from forcing a 1x digital crop.
         */
        internal fun shouldUseRawForShotContext(
            isLogicalMultiCamera: Boolean,
            activeZoomRatio: Float,
            quickSnapEnabled: Boolean
        ): Boolean {
            if (!isLogicalMultiCamera) return true
            if (quickSnapEnabled) return false
            return kotlin.math.abs(activeZoomRatio - 1.0f) <= 0.05f
        }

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

        /**
         * Reads actual physical rear lens 35mm-equivalent focal lengths on API 28+ multi-camera logical devices,
         * and merges any compliant standalone top-level rear camera IDs (e.g. Sony Xperia / OEM standalone
         * telephoto or ultrawide) not already exposed inside logical `"0"`.
         */
        private fun discoverPhysicalRearLenses(
            manager: CameraManager,
            logicalChars: CameraCharacteristics,
            logicalId: String = "0",
            allTopLevelIds: Array<out String> = emptyArray(),
            blacklistedIds: Set<String> = emptySet()
        ): List<PhysicalLensSpec> {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return emptyList()
            val rawSubCandidates = mutableListOf<OemCameraQuirks.RawPhysicalLensCandidate>()
            val candidateIds = logicalChars.physicalCameraIds
            fun readCandidate(pid: String, isSubSensor: Boolean): OemCameraQuirks.RawPhysicalLensCandidate? = runCatching {
                val pc = manager.getCameraCharacteristics(pid)
                val facing = pc.get(CameraCharacteristics.LENS_FACING)
                if (facing != null && facing != CameraCharacteristics.LENS_FACING_BACK) return@runCatching null
                val caps = pc.get(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES) ?: IntArray(0)
                if (caps.isNotEmpty() && !caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_BACKWARD_COMPATIBLE)) {
                    return@runCatching null
                }
                val isMonoCap = caps.contains(CameraCharacteristics.REQUEST_AVAILABLE_CAPABILITIES_MONOCHROME)
                val focals = pc.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
                val sensor = pc.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
                if (focals == null || focals.isEmpty() || sensor == null || sensor.width <= 0f || sensor.height <= 0f) {
                    return@runCatching null
                }
                val active = pc.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
                val pixel = pc.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
                val pixelCount = if (pixel != null) pixel.width.toLong() * pixel.height.toLong() else 12_000_000L
                val minFocus = pc.get(CameraCharacteristics.LENS_INFO_MINIMUM_FOCUS_DISTANCE) ?: 1f
                val eq = computeEquivalent35mm(
                    focalLengthMm = focals[0],
                    sensorWidthMm = sensor.width,
                    sensorHeightMm = sensor.height,
                    activeArrayWidth = active?.width() ?: 0,
                    activeArrayHeight = active?.height() ?: 0,
                    pixelArrayWidth = pixel?.width ?: 0,
                    pixelArrayHeight = pixel?.height ?: 0
                )
                val cfa = pc.get(CameraCharacteristics.SENSOR_INFO_COLOR_FILTER_ARRANGEMENT)
                val isColor = !isMonoCap &&
                    cfa != CameraCharacteristics.SENSOR_INFO_COLOR_FILTER_ARRANGEMENT_MONO &&
                    cfa != CameraCharacteristics.SENSOR_INFO_COLOR_FILTER_ARRANGEMENT_NIR
                OemCameraQuirks.RawPhysicalLensCandidate(
                    id = pid,
                    focalLengthMm = focals[0],
                    sensorAreaMm2 = sensor.width * sensor.height,
                    pixelCount = pixelCount,
                    minFocusDistanceDiopters = minFocus,
                    eq35mmExact = eq,
                    isColorRgb = isColor,
                    isSubSensor = isSubSensor
                )
            }.getOrNull()

            for (pid in candidateIds) {
                readCandidate(pid, isSubSensor = true)?.let(rawSubCandidates::add)
            }
            val cleanedLogical = OemCameraQuirks.filterAndClusterOpticalLenses(rawSubCandidates).toMutableList()

            if (cleanedLogical.isEmpty()) {
                // Fallback: inspect logical camera's own focal lengths if OEM hid physicalCameraIds
                runCatching {
                    val focals = logicalChars.get(CameraCharacteristics.LENS_INFO_AVAILABLE_FOCAL_LENGTHS)
                    val sensor = logicalChars.get(CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE)
                    val active = logicalChars.get(CameraCharacteristics.SENSOR_INFO_ACTIVE_ARRAY_SIZE)
                    val pixel = logicalChars.get(CameraCharacteristics.SENSOR_INFO_PIXEL_ARRAY_SIZE)
                    if (focals != null && sensor != null && sensor.width > 0f && sensor.height > 0f) {
                        for ((idx, f) in focals.withIndex()) {
                            val eq = computeEquivalent35mm(
                                focalLengthMm = f,
                                sensorWidthMm = sensor.width,
                                sensorHeightMm = sensor.height,
                                activeArrayWidth = active?.width() ?: 0,
                                activeArrayHeight = active?.height() ?: 0,
                                pixelArrayWidth = pixel?.width ?: 0,
                                pixelArrayHeight = pixel?.height ?: 0
                            )
                            if (eq in 10f..280f && cleanedLogical.none { kotlin.math.abs(it.eq35mmExact - eq) <= 3.5f }) {
                                cleanedLogical.add(PhysicalLensSpec("logical_$idx", eq))
                            }
                        }
                    }
                }
            }

            // Rule 2: Discover compliant standalone top-level rear cameras not already covered by logical "0"
            val standaloneCandidates = allTopLevelIds
                .filter { it != logicalId && it !in candidateIds && it !in blacklistedIds }
                .mapNotNull { readCandidate(it, isSubSensor = false) }
            val cleanedStandalone = OemCameraQuirks.filterAndClusterOpticalLenses(standaloneCandidates)
            for (extra in cleanedStandalone) {
                if (cleanedLogical.none { kotlin.math.abs(it.eq35mmExact - extra.eq35mmExact) <= 3.5f }) {
                    cleanedLogical.add(extra.copy(isStandaloneTopLevel = true))
                }
            }
            return cleanedLogical.sortedBy { it.eq35mmExact }
        }

        fun buildAdaptiveFocalStops(
            zoomRange: Range<Float>,
            physicalOpticalMMs: List<Int> = emptyList()
        ): Triple<List<AdaptiveFocalStop>, List<AdaptiveFocalStop>, String> {
            val specs = physicalOpticalMMs.mapIndexed { i, mm -> PhysicalLensSpec("p$i", mm.toFloat()) }
            return buildAdaptiveFocalStopsPure(zoomRange.lower, zoomRange.upper, specs)
        }

        internal fun buildAdaptiveFocalStopsFromSpecs(
            zoomRange: Range<Float>,
            physicalLenses: List<PhysicalLensSpec>,
            manufacturer: String = ""
        ): Triple<List<AdaptiveFocalStop>, List<AdaptiveFocalStop>, String> =
            buildAdaptiveFocalStopsPure(zoomRange.lower, zoomRange.upper, physicalLenses, manufacturer)

        internal fun buildAdaptiveFocalStopsPure(
            minZ: Float,
            maxZ: Float,
            physicalLenses: List<PhysicalLensSpec>,
            manufacturer: String = ""
        ): Triple<List<AdaptiveFocalStop>, List<AdaptiveFocalStop>, String> {
            val wideSpec = physicalLenses
                .filter { it.eq35mmExact in 20f..36f }
                .minByOrNull { kotlin.math.abs(it.eq35mmExact - 24f) }
            val wideExact = wideSpec?.eq35mmExact ?: 24f
            val wideMM = wideExact.roundToInt().coerceIn(20, 36)

            val standaloneUwSpec = physicalLenses
                .firstOrNull { it.isStandaloneTopLevel && it.eq35mmExact in 10f..(wideExact - 4f) }
            val hasLogicalUltraWide = minZ <= 0.65f
            val hasUltraWide = hasLogicalUltraWide || standaloneUwSpec != null

            // Discover up to 2 distinct optical telephoto lenses (e.g. 3x + 5x or 3x + 10x) confirmed by physical specs
            val teleSpecs = physicalLenses
                .filter { it.eq35mmExact >= wideExact + 14f && (it.eq35mmExact / wideExact) >= 1.75f }
                .filter { it.isStandaloneTopLevel || (it.eq35mmExact / wideExact) <= maxZ.coerceAtMost(10.5f) + 0.5f }
                .sortedBy { it.eq35mmExact }
                .take(2)
            val hasOpticalTele = teleSpecs.isNotEmpty()

            val nativeStops = buildList {
                if (hasLogicalUltraWide) {
                    val uwRatio = minZ.coerceIn(0.40f, 0.68f)
                    val uwSpec = physicalLenses
                        .filter { it.eq35mmExact in 10f..(wideExact - 4f) }
                        .minByOrNull { kotlin.math.abs(it.eq35mmExact - wideExact * uwRatio) }
                    val uwMM = uwSpec?.eq35mmRounded ?: (wideExact * uwRatio).roundToInt().coerceIn(12, 16)
                    add(AdaptiveFocalStop("native_$uwMM", uwMM, uwRatio, "0.5×", true))
                } else if (standaloneUwSpec != null) {
                    val uwMM = standaloneUwSpec.eq35mmRounded.coerceIn(12, 18)
                    add(AdaptiveFocalStop("native_$uwMM", uwMM, 1.0f, "0.5×", true, openCameraId = standaloneUwSpec.id))
                }
                add(AdaptiveFocalStop("native_$wideMM", wideMM, 1.0f, "1×", true))
                for (tele in teleSpecs) {
                    val rawRatio = tele.eq35mmExact / wideExact
                    if (tele.isStandaloneTopLevel) {
                        val tag = if (kotlin.math.abs(rawRatio - rawRatio.roundToInt()) < 0.15f) {
                            "${rawRatio.roundToInt()}×"
                        } else {
                            String.format(Locale.US, "%.1f×", rawRatio)
                        }
                        val displayMM = tele.eq35mmRounded
                        if (none { kotlin.math.abs(it.mm - displayMM) <= 4 }) {
                            add(AdaptiveFocalStop("native_$displayMM", displayMM, 1.0f, tag, true, openCameraId = tele.id))
                        }
                    } else {
                        val (snappedRatio, tag) = snapOpticalTeleZoomRatio(rawRatio, maxZ.coerceAtMost(10.0f), manufacturer)
                        val displayMM = maxOf(tele.eq35mmRounded, (wideMM * snappedRatio).roundToInt()).let {
                            if (kotlin.math.abs(tele.eq35mmExact - wideMM * snappedRatio) <= 12f) {
                                (wideMM * snappedRatio).roundToInt()
                            } else {
                                tele.eq35mmRounded
                            }
                        }
                        if (none { it.openCameraId == null && kotlin.math.abs(it.zoomRatio - snappedRatio) < 0.25f }) {
                            add(AdaptiveFocalStop("native_$displayMM", displayMM, snappedRatio, tag, true))
                        }
                    }
                }
            }

            // Rule 1: Strict 1-to-1 invariant — ONLY verified physical optical lenses receive isNativeOptical = true.
            // On high-zoom flagships (maxZ >= 6x) where OEM hides telephoto IDs from physicalCameraIds (e.g. OPPO/OnePlus/vivo),
            // never cap the Classic wheel at 50mm: unlock 75mm (OEM-aligned >= 3.0x) marked digital (isNativeOptical = false).
            val allowHighZoomDigitalTele = !hasOpticalTele && maxZ >= 6.0f
            val classicStops = buildList {
                nativeStops.forEach { n ->
                    add(AdaptiveFocalStop("classic_${n.mm}", n.mm, n.zoomRatio, n.lensTag, true, openCameraId = n.openCameraId))
                }
                listOf(28, 35, 50, 75).forEach { mm ->
                    if (kotlin.math.abs(mm - wideMM) <= 1) return@forEach
                    if (nativeStops.any { it.isNativeOptical && kotlin.math.abs(mm - it.mm) <= 4 }) return@forEach
                    val rawRatio = mm.toFloat() / wideExact
                    val ratio = if (mm == 75 && allowHighZoomDigitalTele) {
                        maxOf(rawRatio, OemCameraQuirks.alignToHalSwitchThreshold(manufacturer, rawRatio))
                    } else {
                        rawRatio
                    }
                    if (ratio <= maxZ.coerceAtMost(10.0f) && (mm < 75 || hasOpticalTele || allowHighZoomDigitalTele)) {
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
         * Converts Android `OrientationEventListener` clockwise degrees (`0..359`, or `-1` when flat)
         * into a hysteresis-stabilized equivalent `Display.rotation` degrees (`0/90/180/270` CCW).
         * - Upright (`0° CW`) -> `0°`
         * - Landscape-Left (`270° CW`, top points left) -> `90°`
         * - Upside-Down (`180° CW`) -> `180°`
         * - Landscape-Right (`90° CW`, top points right) -> `270°`
         */
        fun stabilizePhysicalDisplayRotationDegrees(
            rawOrientationCw: Int,
            previousDisplayRotationDegrees: Int?,
            hysteresisDegrees: Int = 15
        ): Int? {
            if (rawOrientationCw < 0) return previousDisplayRotationDegrees
            val normalizedCw = ((rawOrientationCw % 360) + 360) % 360
            fun angularDistance(a: Int, b: Int): Int {
                val diff = kotlin.math.abs(a - b) % 360
                return minOf(diff, 360 - diff)
            }
            val threshold = 45 + hysteresisDegrees.coerceIn(0, 25)
            if (previousDisplayRotationDegrees != null) {
                val prevCw = (360 - ((previousDisplayRotationDegrees % 360) + 360) % 360) % 360
                if (angularDistance(normalizedCw, prevCw) <= threshold) {
                    return previousDisplayRotationDegrees
                }
            }
            val cardinals = intArrayOf(0, 90, 180, 270)
            val nearestCw = cardinals.minBy { angularDistance(normalizedCw, it) }
            return (360 - nearestCw) % 360
        }

        fun computeCaptureOrientationDegrees(
            sensorOrientation: Int,
            isFrontCamera: Boolean,
            displayRotationDegrees: Int,
            physicalCaptureRotationDegrees: Int?
        ): Int {
            val effectiveDisplayDeg = physicalCaptureRotationDegrees ?: displayRotationDegrees
            return if (isFrontCamera) {
                ((sensorOrientation + effectiveDisplayDeg) % 360 + 360) % 360
            } else {
                ((sensorOrientation - effectiveDisplayDeg) % 360 + 360) % 360
            }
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
