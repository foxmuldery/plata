package com.plata.darkroom

import com.plata.darkroom.feedback.FeedbackOrigin
import com.plata.darkroom.feedback.LocalFeedback
import com.plata.darkroom.feedback.FeedbackHost
import com.plata.darkroom.feedback.FeedbackDialog
import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.SurfaceTexture
import android.hardware.display.DisplayManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.KeyEvent
import android.view.Surface
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import com.plata.darkroom.ui.camera.CoatedOpticsMath
import com.plata.darkroom.ui.camera.QuickSnapFocalState
import com.plata.darkroom.ui.camera.QuickSnapLedger
import com.plata.darkroom.ui.camera.QuickSnapScreen
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.plata.darkroom.audio.PlataAudioHaptics
import com.plata.darkroom.camera.Camera2Controller
import com.plata.darkroom.camera.HorizonLevelMonitor
import com.plata.darkroom.camera.ShutterRoute
import com.plata.darkroom.camera.VolumeShutterPresses
import com.plata.darkroom.data.DarkroomRecipeCardRenderer
import com.plata.darkroom.data.LaunchDiagnosticsLogger
import com.plata.darkroom.data.NegativeStorage
import com.plata.darkroom.data.contactSheetPosition
import com.plata.darkroom.data.PlataRecipePayload
import com.plata.darkroom.data.RecipeRepository
import com.plata.darkroom.data.RecipeShareCodec
import com.plata.darkroom.data.SampleNegativeGenerator
import com.plata.darkroom.data.SuperSnapRollStore
import com.plata.darkroom.gl.ExhibitionPlaqueSpec
import com.plata.darkroom.gl.PlataGLRenderer
import com.plata.darkroom.gl.OrientedPrintSource
import com.plata.darkroom.gl.PlataOffscreenExporter
import com.plata.darkroom.gl.PrintExportResult
import com.plata.darkroom.model.AppSurfaceMode
import com.plata.darkroom.model.CameraMemoryPreset
import com.plata.darkroom.model.CameraMemoryState
import com.plata.darkroom.model.CaptureSourceMode
import com.plata.darkroom.model.DarkroomParameter
import com.plata.darkroom.model.DarkroomParams
import com.plata.darkroom.model.FramelineFocal
import com.plata.darkroom.model.LocalAppLanguage
import com.plata.darkroom.model.OpticalApertureMode
import com.plata.darkroom.model.OpticalColorFilter
import com.plata.darkroom.model.PlataL10n
import com.plata.darkroom.model.PrintExportPreset
import com.plata.darkroom.model.PrintMatStyle
import com.plata.darkroom.model.ScreenOrientationMode
import com.plata.darkroom.model.SelfTimerMode
import com.plata.darkroom.model.SnapFocusMode
import com.plata.darkroom.model.SuperSnapFocusStop
import com.plata.darkroom.model.SuperSnapRoll
import com.plata.darkroom.model.ViewfinderMeterOverlay
import com.plata.darkroom.ui.camera.CameraScreen
import com.plata.darkroom.ui.catalog.CatalogInitialFocus
import com.plata.darkroom.ui.catalog.FilmCatalogSheet
import com.plata.darkroom.ui.catalog.RecipeImportSheet
import com.plata.darkroom.ui.catalog.RecipeShareSheet
import com.plata.darkroom.license.Ag47AndroidLicenseManager
import com.plata.darkroom.license.VerificationErrorCode
import com.plata.darkroom.ui.components.Ag47LicenseActivationSheet
import com.plata.darkroom.ui.components.Ag47PaywallContext
import com.plata.darkroom.ui.components.Ag47PaywallSheet
import com.plata.darkroom.ui.darkroom.DarkroomScreen
import com.plata.darkroom.ui.print.PrintRoomScreen
import com.plata.darkroom.ui.diagnostics.DiagnosticsSheet
import com.plata.darkroom.ui.diagnostics.ProCalibrationLabSheet
import com.plata.darkroom.ui.diagnostics.RawPipelineGuideSheet
import com.plata.darkroom.ui.supersnap.ContactSheetScreen
import com.plata.darkroom.ui.supersnap.SuperSnapScreen
import com.plata.darkroom.ui.theme.PlataTheme
import androidx.core.content.FileProvider
import java.io.File
import androidx.compose.runtime.collectAsState
import com.plata.darkroom.updater.PlataAppUpdater
import com.plata.darkroom.updater.PlataOtaDownloadService
import com.plata.darkroom.updater.UpdateCheckResult
import com.plata.darkroom.updater.UpdateReleaseInfo
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.random.Random

class MainActivity : ComponentActivity() {

    internal var volumeRoute: (() -> ShutterRoute)? = null
    internal var onVolumeShutterKey: ((ShutterRoute) -> Unit)? = null
    internal val volumePresses = VolumeShutterPresses()
    private var deepLinkRecipeState = mutableStateOf<PlataRecipePayload?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        PlataL10n.init(applicationContext)
        handleIncomingIntent(intent)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.dark(android.graphics.Color.BLACK),
            navigationBarStyle = SystemBarStyle.dark(android.graphics.Color.BLACK)
        )

        setContent {
            PlataTheme {
                Surface(
                    modifier = Modifier
                        .fillMaxSize()
                        .systemBarsPadding(),
                    color = Color.Black
                ) {
                    PlataAppRoot(
                        activity = this,
                        incomingDeepLinkPayload = deepLinkRecipeState.value,
                        onConsumeDeepLinkPayload = { deepLinkRecipeState.value = null }
                    )
                }
            }
        }
    }

    override fun onStop() {
        super.onStop()
        PlataOffscreenExporter.releasePrintResources()
    }

    override fun onPause() {
        volumePresses.clear()
        super.onPause()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        PlataOffscreenExporter.releasePrintResources()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIncomingIntent(intent)
    }

    private fun handleIncomingIntent(intent: Intent?) {
        val uriStr = intent?.dataString ?: return
        runCatching { RecipeShareCodec.decode(uriStr) }
            .onSuccess { deepLinkRecipeState.value = it }
    }

    private fun isVolumeKey(keyCode: Int): Boolean =
        keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (isVolumeKey(keyCode) && event != null &&
            volumePresses.begin(keyCode, volumeRoute?.invoke() ?: ShutterRoute.BLOCKED, event.repeatCount > 0)
        ) {
            if (event.repeatCount == 0) event.startTracking()
            return true
        }
        return super.onKeyDown(keyCode, event)
    }

    override fun onKeyUp(keyCode: Int, event: KeyEvent?): Boolean {
        if (isVolumeKey(keyCode)) {
            val route = volumeRoute?.invoke() ?: ShutterRoute.BLOCKED
            if (volumePresses.release(keyCode, route, event?.isTracking != true || event.isCanceled)) {
                onVolumeShutterKey?.invoke(route)
            }
            if (event?.isTracking == true) return true
        }
        return super.onKeyUp(keyCode, event)
    }
}

@Composable
private fun PlataAppRoot(
    activity: MainActivity,
    incomingDeepLinkPayload: PlataRecipePayload?,
    onConsumeDeepLinkPayload: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    val recipeRepo = remember { RecipeRepository(context) }
    val negativeStorage = remember { NegativeStorage(context) }
    val superSnapRollStore = remember { SuperSnapRollStore(context) }
    val audio = remember { PlataAudioHaptics(context) }
    val pkgInfo = remember(context) {
        runCatching {
            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageInfo(context.packageName, android.content.pm.PackageManager.PackageInfoFlags.of(0))
            } else {
                @Suppress("DEPRECATION")
                context.packageManager.getPackageInfo(context.packageName, 0)
            }
        }.getOrNull()
    }
    val currentVersionName = pkgInfo?.versionName ?: "2.7.0"
    val currentVersionCode = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.P) {
        (pkgInfo?.longVersionCode ?: 39L).toInt()
    } else {
        @Suppress("DEPRECATION")
        pkgInfo?.versionCode ?: 39
    }
    val diagnostics = remember {
        LaunchDiagnosticsLogger.default(context, currentVersionName, "$currentVersionCode").also {
            it.startNewLaunchSession(context = context)
            it.installUncaughtCrashHandler()
        }
    }
    val reviewPrompter = remember(currentVersionName) {
        com.plata.darkroom.review.AppReviewPrompter.fromContext(
            context = context,
            scope = scope,
            appVersion = currentVersionName,
            inAppReviewEnabled = BuildConfig.ENABLE_PLAY_IN_APP_REVIEW,
            onPromptedLog = { milestone, version, hist ->
                diagnostics.log(
                    "Review",
                    "Requested native Play In-App Review (milestone=${milestone.rawValue}, v=$version, days=${hist.activeDayKeys.size}, prints=${hist.savedPrintCount})"
                )
            }
        ).also { it.recordActiveDay() }
    }
    var pendingShareFailure by remember { mutableStateOf<Pair<FeedbackOrigin, String>?>(null) }
    var pendingShareReviewSignature by remember { mutableStateOf<String?>(null) }
    var isReviewBusyProvider by remember { mutableStateOf<() -> Boolean>({ false }) }
    var showFilmInfoOnPrint by remember { mutableStateOf(recipeRepo.isPrintShowFilmInfoEnabled()) }
    var showSwatchesOnPrint by remember { mutableStateOf(recipeRepo.isPrintShowSwatchesEnabled()) }
    var showBrandOnPrint by remember { mutableStateOf(recipeRepo.isPrintShowBrandStampEnabled()) }
    var artistExhibitionNote by remember { mutableStateOf(recipeRepo.loadPrintArtistNote()) }
    var showArtistNoteOnPrint by remember { mutableStateOf(recipeRepo.isPrintArtistNoteVisible()) }
    var hasOpenedPrintRoomOnce by remember { mutableStateOf(false) }
    var enteredPrintRoomFromDarkroom by remember { mutableStateOf(false) }
    var autoUploadDiagnosticsEnabled by remember { mutableStateOf(recipeRepo.isAutoUploadDiagnosticsEnabled()) }
    var isUploadingDiagnostics by remember { mutableStateOf(false) }
    var diagnosticsUploadReportId by remember { mutableStateOf<String?>(null) }
    var diagnosticsUploadError by remember { mutableStateOf<String?>(null) }
    var screenOrientationMode by remember { mutableStateOf(recipeRepo.loadScreenOrientationMode()) }
    var appLanguage by remember { mutableStateOf(recipeRepo.loadAppLanguage()) }
    var isFrontCamera by remember { mutableStateOf(false) }
    var cameraMemory by remember { mutableStateOf(CameraMemoryState(recipeRepo.loadCameraMemorySlots())) }
    val launchScreenExtra = remember { activity.intent?.getStringExtra("plata_launch_screen") }
    var volumeShutterEnabled by remember { mutableStateOf(recipeRepo.isVolumeShutterEnabled()) }
    var cameraMenuOpen by remember { mutableStateOf(false) }
    var superSnapHardware by remember { mutableStateOf<(() -> Unit)?>(null) }
    var horizonLevelEnabled by remember { mutableStateOf(recipeRepo.isHorizonLevelEnabled()) }
    var dualCardExportEnabled by remember { mutableStateOf(recipeRepo.isDualCardExportEnabled()) }
    var selfTimerMode by remember { mutableStateOf(SelfTimerMode.OFF) }
    var selfTimerRemaining by remember { mutableIntStateOf(0) }
    var selfTimerJob by remember { mutableStateOf<Job?>(null) }
    var horizonRollDegrees by remember { mutableFloatStateOf(0f) }
    var horizonIsLevel by remember { mutableStateOf(false) }
    var horizonIsFlat by remember { mutableStateOf(true) }
    val configuration = LocalConfiguration.current

    LaunchedEffect(screenOrientationMode) {
        val activity = context as? Activity ?: return@LaunchedEffect
        activity.requestedOrientation = when (screenOrientationMode) {
            // 进阶 (AUTO): rotate freely with physical accelerometer even when System Rotation Lock is on.
            ScreenOrientationMode.AUTO -> ActivityInfo.SCREEN_ORIENTATION_SENSOR
            // 不变 (PORTRAIT) & 标准 (STANDARD): keep portrait skeleton fixed; STANDARD rotates icons/labels in place.
            ScreenOrientationMode.PORTRAIT,
            ScreenOrientationMode.STANDARD -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
    }

    LaunchedEffect(Unit) {
        delay(3_000L)
        withContext(Dispatchers.IO) {
            diagnostics.autoUploadPreviousSessionIfNeeded(context, autoUploadDiagnosticsEnabled)
        }
    }

    var isCheckingUpdate by remember { mutableStateOf(false) }
    var availableUpdate by remember { mutableStateOf<UpdateReleaseInfo?>(null) }
    var updateStatusText by remember { mutableStateOf<String?>(null) }
    var lastOtaCheckElapsedMs by remember { mutableLongStateOf(0L) }
    var cameraAspectRatioBeforeEditor by remember {
        mutableStateOf<com.plata.darkroom.model.EaselAspectRatio?>(null)
    }
    val otaServiceState by PlataOtaDownloadService.state.collectAsState()
    val effectiveUpdateStatusText = otaServiceState.statusText ?: updateStatusText
    val effectiveDownloadProgress = otaServiceState.progress
    LaunchedEffect(otaServiceState.completedNonce) {
        val outcome = otaServiceState.completedOutcome ?: return@LaunchedEffect
        val dlMb = String.format(java.util.Locale.US, "%.1f", outcome.downloadedBytes / (1024.0 * 1024.0))
        val modeTag = if (outcome.usedDelta) "DELTA ($dlMb MB)" else "FULL ($dlMb MB)"
        diagnostics.log("Updater", "Foreground service verified [$modeTag] ${outcome.apkFile.name}")
    }

    var surfaceMode by remember {
        mutableStateOf(
            when (launchScreenExtra) {
                "print" -> AppSurfaceMode.PRINT_ROOM
                "darkroom" -> AppSurfaceMode.DARKROOM
                else -> AppSurfaceMode.CAMERA
            }
        )
    }
    var recipes by remember { mutableStateOf(recipeRepo.loadAllRecipes()) }
    var selectedRecipe by remember {
        val savedId = recipeRepo.loadSelectedRecipeId()
        mutableStateOf(recipes.firstOrNull { it.id == savedId } ?: recipes[2])
    }
    var orthoSoftProtection by remember { mutableStateOf(recipeRepo.isOrthoSoftProtectionEnabled()) }
    var spectralEngineEnabled by remember { mutableStateOf(recipeRepo.isSpectralEngineEnabled()) }
    var calibrationOverrides by remember { mutableStateOf(recipeRepo.loadCalibrationOverrides()) }
    val maxAutoGain = if (orthoSoftProtection) 12.0f else 1.0f

    var meterOverlay by remember { mutableStateOf(recipeRepo.loadCameraMeterOverlay()) }

    var params by remember {
        mutableStateOf(
            DarkroomParams.fromRecipe(
                recipe = selectedRecipe,
                activeFilter = recipeRepo.loadCameraOpticalFilter() ?: selectedRecipe.defaultFilter,
                aspectRatio = recipeRepo.loadCameraAspectRatio(),
                grainSeed = Random.nextFloat() * 900f + 10f,
                maxAutoGain = maxAutoGain,
                useSpectralLUT = spectralEngineEnabled
            ).let { base ->
                val savedMat = recipeRepo.loadSavedPrintMatStyle()
                val withOverlay = base.copy(
                    showHighlightZebra = (meterOverlay == ViewfinderMeterOverlay.ZEBRA),
                    showZoneMap = (meterOverlay == ViewfinderMeterOverlay.ZONE_MAP)
                )
                when {
                    launchScreenExtra == "print" -> withOverlay.copy(matStyle = PrintMatStyle.MUSEUM_MAT, paperBorder = true)
                    savedMat != null -> withOverlay.copy(matStyle = savedMat, paperBorder = (savedMat != PrintMatStyle.FULL_BLEED))
                    else -> withOverlay
                }
            }
        )
    }
    var selectedDarkroomParam by remember { mutableStateOf(DarkroomParameter.SHADOWS) }
    var memorySlots by remember { mutableStateOf(recipeRepo.loadMemorySlots()) }
    var activeMemorySlot by remember { mutableStateOf<Int?>(null) }
    var savedFreeDarkroomSnapshot by remember { mutableStateOf<Pair<com.plata.darkroom.model.FilmRecipe, DarkroomParams>?>(null) }
    var savedLookBeforePure by remember { mutableStateOf<Pair<com.plata.darkroom.model.FilmRecipe, DarkroomParams>?>(null) }

    var flashMode by remember { mutableStateOf(recipeRepo.loadFlashMode()) }
    var captureSourceMode by remember { mutableStateOf(recipeRepo.loadCaptureSourceMode()) }
    var saveRawDngEnabled by remember { mutableStateOf(recipeRepo.isSaveRawDngEnabled()) }
    var isRawSensorSupported by remember { mutableStateOf(false) }
    var snapFocusMode by remember { mutableStateOf(SnapFocusMode.AF) }
    var framelineFocal by remember { mutableStateOf(FramelineFocal.MM28) }
    var isAeLocked by remember { mutableStateOf(false) }
    var exportPreset by remember { mutableStateOf(recipeRepo.loadPrintExportPreset()) }
    var printCropTransform by remember { mutableStateOf(com.plata.darkroom.model.PrintCropTransform()) }
    var isPreparingShare by remember { mutableStateOf(false) }
    var evBias by remember { mutableFloatStateOf(0.0f) }
    var liveIso by remember { mutableIntStateOf(400) }
    // ISO 400 以下不附加阴影降噪，ISO 3200 及以上保持上限；只注入实时相机参数。
    val liveIsoNoiseFactor = ((liveIso.toFloat() - 400f) / 2800f).coerceIn(0f, 1f)
    var liveShutterLabel by remember { mutableStateOf("1/500s") }
    var gpuRenderer by remember { mutableStateOf("OpenGL ES 3.0") }

    var soundEnabled by remember { mutableStateOf(audio.isSoundEnabled) }
    var hapticsEnabled by remember { mutableStateOf(audio.isHapticsEnabled) }

    var samplePhoto by remember { mutableStateOf<Bitmap?>(null) }
    var currentNegative by remember { mutableStateOf<Bitmap?>(null) }
    val sourceID = remember(currentNegative) { java.util.UUID.randomUUID().toString() }

    var hasCameraPermission by remember {
        mutableStateOf(
            ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) ==
                PackageManager.PERMISSION_GRANTED
        )
    }
    var isLiveCameraActive by remember { mutableStateOf(hasCameraPermission) }
    var cameraSurfaceTexture by remember { mutableStateOf<SurfaceTexture?>(null) }
    var glRendererRef by remember { mutableStateOf<PlataGLRenderer?>(null) }

    var showFilmCatalog by remember {
        mutableStateOf(launchScreenExtra == "catalog" || launchScreenExtra == "filter_catalog")
    }
    var catalogInitialFocus by remember {
        mutableStateOf(
            if (launchScreenExtra == "filter_catalog") CatalogInitialFocus.FILTER
            else CatalogInitialFocus.FILM
        )
    }
    var showSuperSnap by remember { mutableStateOf(false) }
    var activeSuperSnapRoll by remember { mutableStateOf(superSnapRollStore.activeRoll) }
    var latestDevelopedRoll by remember { mutableStateOf(superSnapRollStore.developedRolls.firstOrNull()) }
    var activeContactSheetRoll by remember { mutableStateOf<SuperSnapRoll?>(null) }
    var runContactSheetRitual by remember { mutableStateOf(false) }
    var superSnapFocusStop by remember { mutableStateOf(SuperSnapFocusStop.DEFAULT) }
    var savedEvBeforeSuperSnap by remember { mutableStateOf<Float?>(null) }
    val feedback = remember { FeedbackHost() }
    var showDiagnostics by remember { mutableStateOf(launchScreenExtra == "settings") }
    var showCalibrationLab by remember { mutableStateOf(false) }
    var showRawPipelineGuide by remember { mutableStateOf(false) }
    var showRecipeShareSheet by remember { mutableStateOf(false) }
    var showRecipeImportSheet by remember { mutableStateOf(false) }
    var pendingImportPayload by remember { mutableStateOf<PlataRecipePayload?>(null) }
    var activeToningCardId by remember { mutableStateOf<String?>(null) }
    var pinnedToningCardSlots by remember { mutableStateOf(recipeRepo.loadPinnedToningCardSlots()) }

    // Ag47 PRO 7-point entitlement, Ed25519 offline license verification & Free-Tier QA simulation state
    val licenseManager = remember { Ag47AndroidLicenseManager(context) }
    var simulateFreeTier by remember { mutableStateOf(recipeRepo.isSimulateFreeTierEnabled()) }
    var proStateNonce by remember { mutableIntStateOf(0) }
    var paywallContext by remember { mutableStateOf<Ag47PaywallContext?>(null) }
    var showUnlockCelebration by remember { mutableStateOf(false) }
    var showLicenseActivationSheet by remember { mutableStateOf(false) }

    val licenseSnapshot = remember(proStateNonce) {
        licenseManager.evaluateOffline()
    }
    val hasProAccess = remember(proStateNonce, simulateFreeTier, licenseSnapshot) {
        recipeRepo.isDarkroomProUnlocked(licenseSnapshot.isLicensed)
    }
    val remainingFreePrints = remember(proStateNonce, simulateFreeTier, licenseSnapshot) {
        recipeRepo.getRemainingFreePrints(licenseSnapshot.isLicensed)
    }

    fun effectivePhysicalRecipe(): com.plata.darkroom.model.FilmRecipe =
        recipes.firstOrNull { it.id == params.baseRecipeId && !it.isCustom } ?: selectedRecipe

    fun refreshEntitlementForAction(): Boolean {
        val fresh = licenseManager.evaluateOffline()
        if (fresh != licenseSnapshot) {
            proStateNonce += 1
        }
        return fresh.isLicensed
    }

    fun resolveLockedCameraContext(licensedOverride: Boolean? = null): Ag47PaywallContext? {
        val licensed = licensedOverride ?: licenseSnapshot.isLicensed
        val unlocked = if (licensedOverride != null) recipeRepo.isDarkroomProUnlocked(licensed) else hasProAccess
        if (unlocked) return null
        val activeStock = effectivePhysicalRecipe()
        if (!activeStock.isCustom && !recipeRepo.isStockUnlocked(activeStock.id, licensed)) {
            return Ag47PaywallContext.ProFilm(activeStock.name)
        }
        if (!recipeRepo.isFilterUnlocked(params.colorFilter.code, licensed)) {
            return Ag47PaywallContext.ProFilter(PlataL10n.tr(params.colorFilter.labelZh, appLanguage))
        }
        return null
    }

    fun resolveLockedPrintContext(licensedOverride: Boolean? = null): Ag47PaywallContext? {
        val licensed = licensedOverride ?: licenseSnapshot.isLicensed
        val unlocked = if (licensedOverride != null) recipeRepo.isDarkroomProUnlocked(licensed) else hasProAccess
        if (unlocked) return null
        resolveLockedCameraContext(licensedOverride)?.let { return it }
        val activeMat = params.effectiveMatStyle
        if (!recipeRepo.isMatStyleUnlocked(activeMat, licensed)) {
            return Ag47PaywallContext.ProMount(PlataL10n.tr(activeMat.labelZh, appLanguage))
        }
        val hasCustomNote = showArtistNoteOnPrint && artistExhibitionNote.trim().isNotEmpty()
        if (activeMat.supportsExhibitionPlaque && (!showBrandOnPrint || hasCustomNote) && !recipeRepo.canHideBrandStamp(licensed)) {
            return Ag47PaywallContext.BrandStamp
        }
        if (dualCardExportEnabled && unlocked && !recipeRepo.canExportRecipeCard(licensed)) {
            return Ag47PaywallContext.RecipeCard
        }
        if (!recipeRepo.canExportFromDarkroom(licensed)) {
            return Ag47PaywallContext.DarkroomPrints
        }
        return null
    }

    LaunchedEffect(incomingDeepLinkPayload) {
        if (incomingDeepLinkPayload != null) {
            pendingImportPayload = incomingDeepLinkPayload
            showRecipeImportSheet = true
            onConsumeDeepLinkPayload()
        }
    }

    var shutterFlashCounter by remember { mutableIntStateOf(0) }
    val uiPrefs = remember { context.getSharedPreferences("ag47_camera_ui_prefs", android.content.Context.MODE_PRIVATE) }
    var showQuickSnap by remember { mutableStateOf(uiPrefs.getBoolean("quickSnapMode", false)) }
    var quickSnapRearStops by remember { mutableStateOf<List<com.plata.darkroom.model.AdaptiveFocalStop>>(emptyList()) }
    var quickSnapWideMainMm by remember {
        mutableIntStateOf(uiPrefs.getInt("quickSnapWideMainMm", QuickSnapFocalState.DEFAULT_WIDE_MAIN_MM).coerceIn(20, 30))
    }
    var quickSnapFocal by remember {
        val saved = uiPrefs.getInt("quickSnapLastRearFocal", 35)
        val migrated = when {
            saved in listOf(35, 50, 75) -> saved
            saved in 20..30 -> quickSnapWideMainMm
            else -> 35
        }
        mutableStateOf(QuickSnapFocalState(lastRearFocal = migrated))
    }
    var beforeQuickSnapFront by remember { mutableStateOf(false) }
    var restoreQuickSnapFocalPending by remember { mutableStateOf(false) }
    var quickSnapCapOn by remember { mutableStateOf(uiPrefs.getBoolean("quickSnapCapOn", true)) }
    var quickSnapLedger by remember {
        mutableStateOf(QuickSnapLedger(uiPrefs.getLong("totalShutterCount", 0L).coerceAtLeast(0L),
            uiPrefs.getInt("unreviewedQuickSnapCount", 0).coerceIn(0, 99),
            uiPrefs.getLong("latestQuickSnapAtMs", 0L).coerceAtLeast(0L)))
    }
    var isCoatedFinderEnabled by remember { mutableStateOf(uiPrefs.getBoolean("coatedFinderEnabled", true)) }
    var coatedFinderLevel by remember { mutableStateOf(false) }
    var meteredEv by remember { mutableFloatStateOf(7f) }
    var quickSnapExposureFlash by remember { mutableStateOf(false) }
    var quickSnapLensFlash by remember { mutableStateOf(false) }
    var quickSnapLensJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    val quickSnapSerial = remember {
        val installTime = runCatching { context.packageManager.getPackageInfo(context.packageName, 0).firstInstallTime }.getOrDefault(0L)
        (installTime % 10_000L).toString().padStart(4, '0')
    }
    val isUiTrueLandscape = configuration.screenWidthDp > configuration.screenHeightDp
    val quickSnapAspect = if (isUiTrueLandscape)
        com.plata.darkroom.model.EaselAspectRatio.RATIO_3_2 else com.plata.darkroom.model.EaselAspectRatio.RATIO_2_3
    val quickSnapParams = remember(quickSnapAspect) { DarkroomParams(aspectRatio = quickSnapAspect) }
    fun persistQuickSnapLedger(value: QuickSnapLedger) {
        quickSnapLedger = value
        uiPrefs.edit().putLong("totalShutterCount", value.totalShutterCount)
            .putInt("unreviewedQuickSnapCount", value.unreviewedQuickSnapCount)
            .putLong("latestQuickSnapAtMs", value.latestQuickSnapAtMs).apply()
    }
    var shutterSpeedMode by remember { mutableStateOf(com.plata.darkroom.model.ShutterSpeedMode.AUTO) }
    var focalLengthMode by remember {
        mutableStateOf(com.plata.darkroom.model.FocalLengthMode.fromCode(uiPrefs.getString("focal_length_mode", "CLASSIC")))
    }
    var nativeFocalStops by remember {
        mutableStateOf(
            listOf(
                com.plata.darkroom.model.AdaptiveFocalStop("native_13", 13, 0.5f, "0.5×", true),
                com.plata.darkroom.model.AdaptiveFocalStop("native_24", 24, 1.0f, "1×", true),
                com.plata.darkroom.model.AdaptiveFocalStop("native_72", 72, 3.0f, "3×", true)
            )
        )
    }
    var classicFocalStops by remember {
        mutableStateOf(
            listOf(
                com.plata.darkroom.model.AdaptiveFocalStop("classic_13", 13, 0.5f, "0.5×", true),
                com.plata.darkroom.model.AdaptiveFocalStop("classic_24", 24, 1.0f, "1×", true),
                com.plata.darkroom.model.AdaptiveFocalStop("classic_28", 28, 1.17f, "1.2×", false),
                com.plata.darkroom.model.AdaptiveFocalStop("classic_35", 35, 1.46f, "1.5×", false),
                com.plata.darkroom.model.AdaptiveFocalStop("classic_50", 50, 2.08f, "2.1×", false)
            )
        )
    }
    var activeFocalStop by remember {
        mutableStateOf(com.plata.darkroom.model.AdaptiveFocalStop("classic_28", 28, 1.17f, "1.2×", false))
    }
    var hasInitializedRearFocal by remember { mutableStateOf(false) }
    var lastRearFocalStopBeforeFront by remember {
        mutableStateOf<com.plata.darkroom.model.AdaptiveFocalStop?>(null)
    }
    var detectedLensSummary by remember { mutableStateOf("13mm · 24mm · 72mm") }
    var opticalApertureMode by remember { mutableStateOf(OpticalApertureMode.BALANCED) }
    var rollFrameCounter by remember {
        mutableIntStateOf(uiPrefs.getInt("roll_frame_counter", 14).coerceIn(0, 36))
    }
    var statusBanner by remember { mutableStateOf<String?>(null) }
    var statusBannerTone by remember { mutableStateOf(com.plata.darkroom.ui.print.PrintBannerTone.INFO) }
    var statusJob by remember { mutableStateOf<Job?>(null) }
    var isExposing by remember { mutableStateOf(false) }
    isReviewBusyProvider = {
        feedback.origin != null || isExposing || isPreparingShare || showFilmCatalog || showDiagnostics ||
            showRecipeShareSheet || showRecipeImportSheet || showRawPipelineGuide ||
            showLicenseActivationSheet || paywallContext != null || activeContactSheetRoll != null
    }
    LaunchedEffect(surfaceMode) {
        when (surfaceMode) {
            AppSurfaceMode.CAMERA -> reviewPrompter.cancelPendingPrompt()
            AppSurfaceMode.DARKROOM, AppSurfaceMode.PRINT_ROOM -> {
                reviewPrompter.maybePromptAfterCameraCapturesIfIdle(
                    activityProvider = { activity },
                    isBusyProvider = { isReviewBusyProvider() }
                )
            }
        }
    }
    var exportResult by remember { mutableStateOf<PrintExportResult?>(null) }
    var pendingRecipeCard by remember { mutableStateOf<String?>(null) }
    var savedRecipeCard by remember { mutableStateOf<String?>(null) }
    val printExportCache = remember { com.plata.darkroom.model.PrintExportIdempotencyCache<PrintExportResult>() }
    val recipeCardExportCache = remember { com.plata.darkroom.model.PrintExportIdempotencyCache<PrintExportResult>() }
    var negativeFiles by remember { mutableStateOf<List<java.io.File>>(emptyList()) }
    var starredNegativeNames by remember { mutableStateOf<Set<String>>(emptySet()) }
    var activeNegativeIndex by remember { mutableIntStateOf(0) }
    val selection = remember { com.plata.darkroom.data.NegativeSelection() }
    val negativeBrowseRequests = remember { com.plata.darkroom.data.NegativeBrowseRequests() }
    var negativeBrowseJob by remember { mutableStateOf<Job?>(null) }
    var isSteppingNegative by remember { mutableStateOf(false) }
    var isImportingNegative by remember { mutableStateOf(false) }
    var isDeletingNegative by remember { mutableStateOf(false) }
    val isBusyLoadingNegative = isSteppingNegative || isImportingNegative || isDeletingNegative
    var displayedNegativeFile by remember { mutableStateOf<java.io.File?>(null) }

    fun beginNegativeSelection(): Long {
        negativeBrowseRequests.reset()
        return selection.begin()
    }

    fun updateNegativeFiles(files: List<java.io.File>) {
        negativeFiles = files
        starredNegativeNames = negativeStorage.listStarredNegativeNames()
        negativeBrowseRequests.remapFiles(files)
        displayedNegativeFile?.let { displayed ->
            val updatedIndex = files.indexOf(displayed)
            if (updatedIndex >= 0) {
                activeNegativeIndex = updatedIndex
            } else {
                displayedNegativeFile = null
                if (files.isNotEmpty()) activeNegativeIndex = activeNegativeIndex.coerceIn(0, files.lastIndex)
            }
        }
    }

    fun postBanner(msg: String, tone: com.plata.darkroom.ui.print.PrintBannerTone = com.plata.darkroom.ui.print.PrintBannerTone.INFO) {
        statusJob?.cancel()
        statusBannerTone = tone
        statusBanner = msg
        statusJob = scope.launch {
            delay(2000)
            statusBanner = null
            statusJob = null
        }
    }

    fun sharePrint(result: PrintExportResult, title: String) {
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "image/jpeg"
            putExtra(Intent.EXTRA_STREAM, result.shareUri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(Intent.createChooser(intent, PlataL10n.tr(title, appLanguage)))
    }

    val cardLock = remember { kotlinx.coroutines.sync.Mutex() }
    fun exportCard(payload: PlataRecipePayload, onSaved: ((Boolean) -> Unit)? = null) {
        val freshLicensed = refreshEntitlementForAction()
        if (!recipeRepo.canExportRecipeCard(freshLicensed)) {
            showRecipeShareSheet = false
            onSaved?.invoke(false)
            paywallContext = Ag47PaywallContext.RecipeCard
            return
        }
        val sharing = onSaved == null
        val image = currentNegative
        val snapshotParams = params
        val signature = "${RecipeShareCodec.encodeR2BatchCode(payload)}|${payload.displayTitle()}|$sourceID:${image?.generationId}:${image?.width}x${image?.height}|$snapshotParams"
        scope.launch {
            val result = cardLock.withLock {
                if (sharing) {
                    val cached = recipeCardExportCache.reusableForShare(signature) {
                        File(File(context.cacheDir, "prints"), it.fileName).length() > 0L
                    }
                    if (cached != null) return@withLock cached
                }
                val saved = withContext(Dispatchers.IO) {
                    runCatching {
                        val developed = image?.let {
                            PlataOffscreenExporter.renderDevelopedPreviewBitmap(context, it, snapshotParams, maxLongEdge = 640)
                        }
                        val card = try {
                            DarkroomRecipeCardRenderer.renderCard(payload, developed)
                        } finally {
                            if (developed != null && developed !== image && !developed.isRecycled) developed.recycle()
                        }
                        try {
                            PlataOffscreenExporter.saveStandaloneBitmapToGallery(context, card,
                                "Ag47_CARD_${payload.displayTitle()}", allowShareOnGalleryFailure = sharing)
                        } finally { card.recycle() }
                    }.onFailure { diagnostics.log("Export", "Recipe card failed: ${it.message}", level = "ERROR") }
                        .getOrNull()
                }
                if (saved != null) {
                    recipeCardExportCache.recordExport(signature, saved, didSaveToGallery = saved.galleryUri != null)
                    if (sharing && saved.galleryUri != null) {
                        postBanner(PlataL10n.tr("成片已同步保存至相册", appLanguage))
                    }
                }
                saved
            }
            when {
                onSaved != null -> onSaved(result?.galleryUri != null)
                result != null -> {
                    if (result.galleryUri == null) {
                        pendingShareFailure = FeedbackOrigin.RECIPE to PlataL10n.tr("配方卡保存失败，请重试", appLanguage)
                    }
                    sharePrint(result, "分享 Ag47 暗房配方卡")
                }
                else -> feedback.open(FeedbackOrigin.RECIPE, PlataL10n.tr("暗房配方卡分享准备失败，请重试", appLanguage))
            }
        }
    }

    // Called on Main, where selection state and bitmap ownership are decided.
    fun recycleIfUnreferenced(bmp: Bitmap) {
        if (!bmp.isRecycled && bmp !== currentNegative && bmp !== samplePhoto) {
            bmp.recycle()
        }
    }

    fun stepNegative(delta: Int) {
        if (isExposing || isPreparingShare || isImportingNegative) return
        val files = negativeFiles
        val request = negativeBrowseRequests.request(activeNegativeIndex, delta, files, selection)
        if (request == null) {
            val message = if (delta > 0) "已是最早底片" else "已是最新底片"
            audio.playDetentTick()
            postBanner(PlataL10n.tr(message, appLanguage))
            return
        }

        val isAlreadyDisplayed = request.index == activeNegativeIndex &&
            request.file == displayedNegativeFile && currentNegative?.isRecycled == false
        if (isAlreadyDisplayed) {
            // This tap cancels any in-flight detour back to the frame already on screen.
            negativeBrowseRequests.clearIfCurrent(request)
            return
        }
        if (negativeBrowseJob?.isActive == true) return

        isSteppingNegative = true
        negativeBrowseJob = scope.launch {
            try {
                while (true) {
                    val work = negativeBrowseRequests.latest() ?: break
                    var decodedDuringLoad: Bitmap? = null
                    try {
                        withContext(Dispatchers.IO) {
                            decodedDuringLoad = negativeStorage.loadNegativeFile(work.file)
                        }
                    } catch (cancelled: CancellationException) {
                        decodedDuringLoad?.let { if (!it.isRecycled) it.recycle() }
                        throw cancelled
                    }

                    val latest = negativeBrowseRequests.latest()
                    val loaded = decodedDuringLoad
                    if (latest == null) {
                        loaded?.let(::recycleIfUnreferenced)
                        break
                    }
                    if (!selection.isLatest(latest.ticket)) {
                        loaded?.let(::recycleIfUnreferenced)
                        negativeBrowseRequests.clearIfCurrent(latest)
                        continue
                    }
                    if (latest.file != work.file) {
                        loaded?.let(::recycleIfUnreferenced)
                        continue
                    }
                    if (loaded == null) {
                        negativeBrowseRequests.clearIfCurrent(latest)
                        postBanner(PlataL10n.tr("底片读取失败或文件超限", appLanguage))
                        continue
                    }
                    if (!selection.accept(latest.ticket)) {
                        recycleIfUnreferenced(loaded)
                        negativeBrowseRequests.clearIfCurrent(latest)
                        continue
                    }

                    val displayIndex = negativeFiles.indexOf(latest.file).takeIf { it >= 0 } ?: latest.index
                    activeNegativeIndex = displayIndex
                    displayedNegativeFile = latest.file
                    currentNegative = loaded
                    params = params.copy(
                        aspectRatio = params.aspectRatio.orientedForDimensions(loaded.width, loaded.height),
                        zoom = 1.0f,
                        panX = 0f,
                        panY = 0f,
                        grainSeed = Random.nextFloat() * 900f + 10f,
                        dodgeBurnPrimitives = emptyList(),
                        showDodgeBurnMask = false
                    )
                    printCropTransform = com.plata.darkroom.model.PrintCropTransform()
                    exportResult = null
                    printExportCache.invalidate()
                    audio.playFilmLoad()
                    postBanner(PlataL10n.trf("底片 %@ / %@", appLanguage, displayIndex + 1, negativeFiles.size))
                    negativeBrowseRequests.clearIfCurrent(latest)
                }
            } finally {
                negativeBrowseJob = null
                isSteppingNegative = false
            }
        }
    }

    fun resolveRecipeTitle(recipeId: String, fallbackName: String): String {
        val matched = recipes.firstOrNull { it.id == recipeId }
            ?: com.plata.darkroom.model.BuiltInFilms.findByIdIncludingLegacy(recipeId)
        return matched?.let { PlataL10n.tr(it.displayNameZh, appLanguage) } ?: fallbackName
    }

    // Both the first-run fallback and the catalog share one decode. Opening a camera
    // with an existing negative does not need the bundled reference at all.
    val referencePhoto = remember {
        scope.async(Dispatchers.IO, start = CoroutineStart.LAZY) {
            SampleNegativeGenerator.loadReferencePhoto(context.applicationContext)
        }
    }

    fun toggleCurrentNegativeStar() {
        if (isExposing || isPreparingShare || isBusyLoadingNegative) return
        val targetFile = displayedNegativeFile?.takeIf { negativeStorage.isManagedNegativeFile(it) }
            ?: return
        scope.launch {
            val result = withContext(Dispatchers.IO) {
                negativeStorage.toggleStar(targetFile)
            }
            starredNegativeNames = result.starredNames
            if (!result.saved) {
                postBanner(PlataL10n.tr("星标保存失败，请重试", appLanguage))
                return@launch
            }
            audio.playFilterClick()
            postBanner(
                PlataL10n.tr(
                    if (result.isStarred) "已加星标 · 不会被自动淘汰" else "已取消星标",
                    appLanguage
                )
            )
        }
    }

    fun deleteCurrentNegative(expectedFilePath: String) {
        if (isExposing || isPreparingShare || isBusyLoadingNegative) return
        val targetFile = displayedNegativeFile?.takeIf {
            it.absolutePath == expectedFilePath && negativeStorage.isManagedNegativeFile(it)
        } ?: return
        val oldIndex = negativeFiles.indexOf(targetFile).takeIf { it >= 0 } ?: activeNegativeIndex
        val ticket = beginNegativeSelection()
        negativeBrowseJob?.cancel()
        negativeBrowseJob = null
        isSteppingNegative = false
        isDeletingNegative = true
        scope.launch {
            data class DeleteResult(
                val deleted: Boolean,
                val remaining: List<java.io.File>,
                val starred: Set<String>,
                val nextFile: java.io.File?,
                val nextBmp: Bitmap?
            )
            try {
                val res = withContext(Dispatchers.IO) {
                    val ok = negativeStorage.deleteNegativeFile(targetFile)
                    val files = negativeStorage.listCommittedNegativeFiles()
                    val stars = negativeStorage.listStarredNegativeNames()
                    val nextFile = if (ok && files.isNotEmpty()) files[oldIndex.coerceIn(0, files.lastIndex)] else null
                    val nextBmp = nextFile?.let { negativeStorage.loadNegativeFile(it) }
                    DeleteResult(ok, files, stars, nextFile, nextBmp)
                }
                if (!res.deleted) {
                    postBanner(PlataL10n.tr("移除底片失败，请重试", appLanguage))
                    return@launch
                }
                // Always synchronize disk list & stars even if selection changed while deleting.
                negativeFiles = res.remaining
                starredNegativeNames = res.starred
                negativeBrowseRequests.remapFiles(res.remaining)
                val nextFile = res.nextFile
                val nextBmp = res.nextBmp
                if (!selection.accept(ticket)) {
                    nextBmp?.let(::recycleIfUnreferenced)
                    if (displayedNegativeFile?.absolutePath == targetFile.absolutePath) {
                        activeNegativeIndex = res.remaining.indexOfFirst { it.absolutePath == displayedNegativeFile?.absolutePath }.coerceAtLeast(0)
                    }
                    return@launch
                }
                if (nextFile != null && nextBmp != null) {
                    activeNegativeIndex = res.remaining.indexOf(nextFile).coerceAtLeast(0)
                    displayedNegativeFile = nextFile
                    currentNegative = nextBmp
                    params = params.copy(
                        aspectRatio = params.aspectRatio.orientedForDimensions(nextBmp.width, nextBmp.height),
                        zoom = 1.0f,
                        panX = 0f,
                        panY = 0f,
                        grainSeed = Random.nextFloat() * 900f + 10f,
                        dodgeBurnPrimitives = emptyList(),
                        showDodgeBurnMask = false
                    )
                } else {
                    val fallback = samplePhoto ?: referencePhoto.await().also { samplePhoto = it }
                    activeNegativeIndex = 0
                    displayedNegativeFile = null
                    currentNegative = fallback
                    params = params.copy(
                        aspectRatio = params.aspectRatio.orientedForDimensions(fallback.width, fallback.height),
                        zoom = 1.0f,
                        panX = 0f,
                        panY = 0f,
                        grainSeed = Random.nextFloat() * 900f + 10f,
                        dodgeBurnPrimitives = emptyList(),
                        showDodgeBurnMask = false
                    )
                }
                printCropTransform = com.plata.darkroom.model.PrintCropTransform()
                exportResult = null
                printExportCache.invalidate()
                audio.playSwitchSnap()
                postBanner(PlataL10n.tr("已从底片库移除", appLanguage))
            } finally {
                isDeletingNegative = false
            }
        }
    }
    LaunchedEffect(showFilmCatalog, showCalibrationLab) {
        if (showFilmCatalog || showCalibrationLab) samplePhoto = referencePhoto.await()
    }
    LaunchedEffect(Unit) {
        val (files, restored) = withContext(Dispatchers.IO) {
            val files = negativeStorage.listCommittedNegativeFiles()
            files to files.firstOrNull()?.let { negativeStorage.loadNegativeFile(it) }
        }
        val latest = restored ?: referencePhoto.await().also { samplePhoto = it }
        if (currentNegative == null) {
            currentNegative = latest
            updateNegativeFiles(files)
            activeNegativeIndex = 0
            displayedNegativeFile = if (restored != null) files.firstOrNull() else null
        }
        diagnostics.log("Storage", "Latest negative loaded (${latest.width}x${latest.height}, vault=${files.size})")

        // Silent non-blocking startup license grace renewal (<3d remaining) (direct web-purchase flavor only)
        if (BuildConfig.ENABLE_LICENSE_CODE) {
            scope.launch {
                runCatching {
                    val prevLicensed = licenseManager.isLicensedOffline()
                    val renewed = licenseManager.silentRenewIfNeeded()
                    val afterLicensed = licenseManager.isLicensedOffline()
                    if (renewed || prevLicensed != afterLicensed) {
                        proStateNonce += 1
                        diagnostics.log("License", "Background renewal checked (renewed=$renewed, licensed=$afterLicensed)")
                    }
                }
            }
        }

        // Silent non-blocking startup OTA check against GitHub Releases feed (direct flavor only)
        if (BuildConfig.ENABLE_SELF_UPDATER) {
            lastOtaCheckElapsedMs = android.os.SystemClock.elapsedRealtime()
            runCatching {
                when (val res = PlataAppUpdater.checkForUpdate(currentVersionCode)) {
                    is UpdateCheckResult.UpdateAvailable -> {
                        availableUpdate = res.release
                        updateStatusText = PlataL10n.trf("发现新版本 v%@ (Build %@)", appLanguage, res.release.versionName, res.release.versionCode)
                        diagnostics.log("Updater", "Update available: v${res.release.versionName} (b${res.release.versionCode})")
                    }
                    is UpdateCheckResult.UpToDate -> {
                        updateStatusText = PlataL10n.trf("当前已是最新版本 v%@ (Build %@)", appLanguage, currentVersionName, currentVersionCode)
                    }
                    is UpdateCheckResult.Error -> {
                        // Stay silent on offline launch
                    }
                }
            }
        }
    }

    val cameraController = remember {
        Camera2Controller(
            context = context,
            onPreviewSizeSelected = { w, h ->
                glRendererRef?.setCameraBufferSize(w, h)
                diagnostics.log("Camera2", "Preview stream configured ${w}x${h}")
            },
            onTelemetryUpdate = { iso, shutter, ev ->
                liveIso = iso
                liveShutterLabel = shutter
                meteredEv = ev
            },
            onCameraError = { err ->
                scope.launch {
                    isLiveCameraActive = false
                    diagnostics.log("Camera2", err, level = "ERROR")
                    postBanner(err)
                }
            },
            onCameraSuspended = { note ->
                scope.launch {
                    diagnostics.log("Camera2", note, level = "INFO")
                }
            },
            onRawDngSaved = { dngName ->
                scope.launch {
                    diagnostics.log("Capture", "Archived native Camera2 RAW_SENSOR DNG alongside JPEG develop: $dngName")
                }
            },
            onRawFallbackBanner = { msg ->
                scope.launch {
                    diagnostics.log("Camera2", msg, level = "WARN")
                    postBanner(PlataL10n.tr(msg, appLanguage))
                }
            },
            onCapabilitiesDetected = { rawCap, minDiopters ->
                scope.launch {
                    isRawSensorSupported = rawCap
                    diagnostics.log("Camera2", "Capabilities: RAW_SENSOR=$rawCap, minFocusDiopters=${"%.2f".format(minDiopters)}")
                }
            },
            onFocalCapabilitiesDetected = { nativeList, classicList, summary ->
                scope.launch {
                    if (classicList.any { it.mm in 20..50 }) {
                        quickSnapRearStops = classicList
                        val detectedWide = QuickSnapFocalState.detectWideMainMm(nativeList.ifEmpty { classicList })
                        quickSnapWideMainMm = detectedWide
                        uiPrefs.edit().putInt("quickSnapWideMainMm", detectedWide).apply()
                        if (quickSnapFocal.lastRearFocal in 20..30 && quickSnapFocal.lastRearFocal != detectedWide) {
                            quickSnapFocal = quickSnapFocal.copy(lastRearFocal = detectedWide)
                            uiPrefs.edit().putInt("quickSnapLastRearFocal", detectedWide).apply()
                        }
                    }
                    if (!showQuickSnap && nativeList.isNotEmpty()) nativeFocalStops = nativeList
                    if (!showQuickSnap && classicList.isNotEmpty()) classicFocalStops = classicList
                    detectedLensSummary = summary
                    val currentList = if (focalLengthMode == com.plata.darkroom.model.FocalLengthMode.NATIVE) nativeList else classicList
                    val isDetectedFront = currentList.size == 1 && currentList.first().id == "front_24"
                    if (!showQuickSnap && currentList.isNotEmpty()) {
                        val resolved = com.plata.darkroom.model.AdaptiveFocalStop.resolveDetectedStop(
                            detectedStops = currentList,
                            currentStop = activeFocalStop,
                            hasInitializedRearFocal = hasInitializedRearFocal || restoreQuickSnapFocalPending,
                            isFrontCamera = isFrontCamera || isDetectedFront,
                            savedRearStop = lastRearFocalStopBeforeFront
                        )
                        if (resolved != null) {
                            activeFocalStop = resolved
                            if (!isFrontCamera && !isDetectedFront) {
                                hasInitializedRearFocal = true
                                lastRearFocalStopBeforeFront = null
                            }
                        }
                        restoreQuickSnapFocalPending = false
                    }
                    diagnostics.log("Camera2", "Adaptive lenses detected: $summary")
                }
            },
            onDiagnosticsLog = { line ->
                scope.launch {
                    diagnostics.log("Camera2", line)
                }
            },
            onCameraTelemetryCaptured = { pw, ph, cw, ch, rawSup, rawCfg, logicalMulti, physCount, stops, tierName ->
                diagnostics.recordCameraTelemetry(
                    previewWidth = pw,
                    previewHeight = ph,
                    captureWidth = cw,
                    captureHeight = ch,
                    rawSupported = rawSup,
                    rawConfigured = rawCfg,
                    logicalMultiCam = logicalMulti,
                    physicalLensCount = physCount,
                    focalStops = stops,
                    hardwareTier = tierName
                )
            },
        ).also {
            it.updateFlashMode(flashMode)
            it.updateCaptureSourceMode(captureSourceMode, saveRawDngEnabled)
        }
    }

    fun applyQuickSnapFocal(focal: QuickSnapFocalState) {
        val rear = quickSnapRearStops.ifEmpty { classicFocalStops }
        val targetMm = if (focal.lastRearFocal in 20..30) quickSnapWideMainMm else focal.lastRearFocal
        val matched = QuickSnapFocalState.resolveRearStop(targetMm, rear, quickSnapWideMainMm)
        val baseMm = quickSnapWideMainMm.coerceAtLeast(20)
        val ratio = matched?.zoomRatio ?: (targetMm.toFloat() / baseMm)
        cameraController.setQuickSnap(true, if (focal.front) 1f else ratio)
    }

    LaunchedEffect(activeFocalStop, showQuickSnap, quickSnapFocal, quickSnapRearStops) {
        if (showQuickSnap) applyQuickSnapFocal(quickSnapFocal)
        else cameraController.updateFocalStop(activeFocalStop)
    }

    fun openQuickSnap() {
        if (showQuickSnap) return
        selfTimerJob?.cancel()
        selfTimerJob = null
        selfTimerRemaining = 0
        beforeQuickSnapFront = isFrontCamera
        applyQuickSnapFocal(quickSnapFocal)
        showQuickSnap = true
        if (isFrontCamera != quickSnapFocal.front) isFrontCamera = cameraController.toggleCameraPosition()
        uiPrefs.edit().putBoolean("quickSnapMode", true).apply()
    }

    fun closeQuickSnap() {
        quickSnapLensJob?.cancel()
        quickSnapLensFlash = false
        quickSnapExposureFlash = false
        showQuickSnap = false
        uiPrefs.edit().putBoolean("quickSnapMode", false).apply()
        cameraController.setQuickSnap(false)
        if (isFrontCamera != beforeQuickSnapFront) {
            restoreQuickSnapFocalPending = true
            isFrontCamera = cameraController.toggleCameraPosition()
        }
        cameraController.updateShutterSpeedMode(shutterSpeedMode)
        cameraController.updateZoomRatio(activeFocalStop.zoomRatio)
    }

    fun selectQuickSnapFocal(next: QuickSnapFocalState) {
        if (next == quickSnapFocal || quickSnapLensFlash) return
        val switching = next.front != quickSnapFocal.front
        if (!switching) {
            quickSnapFocal = next
            uiPrefs.edit().putInt("quickSnapLastRearFocal", next.lastRearFocal).apply()
            audio.playDetentTick()
            return
        }
        quickSnapLensFlash = true
        audio.playSwitchSnap()
        quickSnapLensJob = scope.launch {
            delay(30)
            audio.playDetentTick()
            applyQuickSnapFocal(next)
            quickSnapFocal = next
            isFrontCamera = cameraController.toggleCameraPosition()
            uiPrefs.edit().putInt("quickSnapLastRearFocal", next.lastRearFocal).apply()
            delay(30)
            quickSnapLensFlash = false
        }
    }

    var quickReviewJob by remember { mutableStateOf<Job?>(null) }
    val lifecycleOwner = LocalLifecycleOwner.current
    var isActivityResumed by remember(lifecycleOwner) {
        mutableStateOf(lifecycleOwner.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED))
    }
    var cameraRestartNonce by remember { mutableIntStateOf(0) }
    fun cancelSelfTimer() {
        selfTimerJob?.cancel()
        selfTimerJob = null
        selfTimerRemaining = 0
    }
    fun cameraCovered() = feedback.origin != null || showFilmCatalog || showDiagnostics || activeContactSheetRoll != null ||
        showRecipeImportSheet || showRecipeShareSheet || showCalibrationLab || showRawPipelineGuide ||
        showLicenseActivationSheet || paywallContext != null

    fun shouldRunCamera() = isActivityResumed &&
        (surfaceMode == AppSurfaceMode.CAMERA || showSuperSnap) &&
        !cameraCovered() && isLiveCameraActive && hasCameraPermission

    fun syncCamera() {
        if (!shouldRunCamera()) {
            cameraController.stop()
            return
        }
        // While waiting for the first surface, keep the pending lookup.
        // Each destroyed surface already stops its own session below.
        cameraSurfaceTexture?.let { cameraController.start(it) }
    }

    fun previewSurfaceReady(texture: SurfaceTexture) {
        if (texture.isReleased) return
        cameraSurfaceTexture = texture
        // The surface is delivered on the main thread. Start here so a new
        // surface does not have to recompose the entire root before discovery.
        // The lifecycle effect below still handles permission and visibility.
        syncCamera()
    }

    fun currentShutterRoute() = ShutterRoute.resolve(
        resumed = isActivityResumed, cameraVisible = surfaceMode == AppSurfaceMode.CAMERA || showSuperSnap,
        covered = cameraCovered(), superSnap = showSuperSnap, quickSnap = showQuickSnap,
        cameraMenuOpen = cameraMenuOpen
    )
    fun reviewQuickSnap() {
        if (currentShutterRoute() != ShutterRoute.QUICK || quickSnapLensFlash || quickReviewJob?.isActive == true) return
        val ticket = beginNegativeSelection()
        val requested = quickSnapLedger
        audio.playSwitchSnap()
        quickReviewJob = scope.launch {
            val (files, index, latest) = withContext(Dispatchers.IO) {
                val ordered = negativeStorage.listCommittedNegativeFiles()
                val target = requested.reviewIndex(ordered.map { it.lastModified() })
                Triple(ordered, target, target?.let { negativeStorage.loadNegativeFile(ordered[it]) })
            }
            if (!selection.isLatest(ticket) || currentShutterRoute() != ShutterRoute.QUICK ||
                requested != quickSnapLedger || quickSnapLensFlash) {
                latest?.let(::recycleIfUnreferenced)
                return@launch
            }
            if (latest == null && (files.isNotEmpty() || requested.unreviewedQuickSnapCount > 0)) {
                postBanner(PlataL10n.tr("底片读取失败或文件超限", appLanguage))
                return@launch
            }
            if (!selection.accept(ticket)) {
                latest?.let(::recycleIfUnreferenced)
                return@launch
            }
            if (cameraAspectRatioBeforeEditor == null) cameraAspectRatioBeforeEditor = params.aspectRatio
            updateNegativeFiles(files)
            if (latest != null && index != null) {
                activeNegativeIndex = index
                displayedNegativeFile = files[index]
                currentNegative = latest
                params = params.copy(
                    aspectRatio = params.aspectRatio.orientedForDimensions(latest.width, latest.height),
                    zoom = 1f, panX = 0f, panY = 0f, dodgeBurnPrimitives = emptyList(), showDodgeBurnMask = false
                )
                printCropTransform = com.plata.darkroom.model.PrintCropTransform()
                exportResult = null
                printExportCache.invalidate()
                persistQuickSnapLedger(requested.openReview())
            }
            // Preserve the original starter-photo path on a fresh installation.
            surfaceMode = AppSurfaceMode.DARKROOM
        }
    }

    val shutterRoute = currentShutterRoute()
    LaunchedEffect(shutterRoute, volumeShutterEnabled) {
        activity.volumePresses.clear()
        if (shutterRoute != ShutterRoute.STANDARD) cancelSelfTimer()
        if (shutterRoute != ShutterRoute.QUICK) quickReviewJob?.cancel()
    }
    DisposableEffect(lifecycleOwner) {
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_RESUME -> {
                    isActivityResumed = true
                    audio.setForeground(true)
                    reviewPrompter.recordActiveDay()
                    pendingShareFailure?.let { (origin, message) ->
                        pendingShareFailure = null
                        feedback.open(origin, message)
                    }
                    pendingShareReviewSignature?.let { sig ->
                        pendingShareReviewSignature = null
                        reviewPrompter.recordPrintExportedAndMaybePrompt(
                            dedupToken = "print-$sig",
                            activityProvider = { activity },
                            isBusyProvider = { isReviewBusyProvider() }
                        )
                    }
                    val grantedNow = ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) ==
                        PackageManager.PERMISSION_GRANTED
                    if (grantedNow != hasCameraPermission) {
                        hasCameraPermission = grantedNow
                    }
                    if (grantedNow) {
                        isLiveCameraActive = true
                        cameraRestartNonce += 1
                    } else {
                        isLiveCameraActive = false
                        cameraController.stop()
                    }
                    if (BuildConfig.ENABLE_LICENSE_CODE) {
                        val fresh = licenseManager.evaluateOffline()
                        if (fresh != licenseSnapshot) {
                            proStateNonce += 1
                        }
                        if ((fresh.isLicensed && fresh.needsSilentRenewal) ||
                            (!fresh.isLicensed && fresh.errorCode == VerificationErrorCode.GRACE_EXPIRED)
                        ) {
                            scope.launch {
                                runCatching {
                                    val renewed = licenseManager.silentRenewIfNeeded()
                                    val afterLicensed = licenseManager.isLicensedOffline()
                                    if (renewed || afterLicensed != fresh.isLicensed) {
                                        proStateNonce += 1
                                    }
                                }
                            }
                        }
                    }
                    // Throttled silent foreground OTA re-check (>=10 min cooldown) so users see new
                    // updates without force-closing and cold-relaunching the app.
                    if (BuildConfig.ENABLE_SELF_UPDATER && availableUpdate == null && !isCheckingUpdate) {
                        val nowMs = android.os.SystemClock.elapsedRealtime()
                        if (lastOtaCheckElapsedMs > 0L && (nowMs - lastOtaCheckElapsedMs) >= 10 * 60 * 1000L) {
                            lastOtaCheckElapsedMs = nowMs
                            scope.launch {
                                runCatching {
                                    when (val res = PlataAppUpdater.checkForUpdate(currentVersionCode)) {
                                        is UpdateCheckResult.UpdateAvailable -> {
                                            availableUpdate = res.release
                                            updateStatusText = PlataL10n.trf(
                                                "发现新版本 v%@ (Build %@)",
                                                appLanguage,
                                                res.release.versionName,
                                                res.release.versionCode
                                            )
                                            diagnostics.log("Updater", "Resume check found update: v${res.release.versionName} (b${res.release.versionCode})")
                                        }
                                        else -> Unit
                                    }
                                }
                            }
                        }
                    }
                }
                Lifecycle.Event.ON_PAUSE -> {
                    isActivityResumed = false
                    audio.setForeground(false)
                    activity.volumePresses.clear()
                    if (params.showOriginal) params = params.copy(showOriginal = false)
                    cancelSelfTimer()
                    cameraController.stop()
                }
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    // Start the metadata lookup after this camera page commits. A real
    // camera can only open later, with a usable surface and a live permission.
    val cameraVisible = shouldRunCamera()
    DisposableEffect(cameraVisible, showSuperSnap, showQuickSnap) {
        if (cameraVisible && cameraSurfaceTexture == null) cameraController.prepareLensInfo()
        onDispose { cameraController.cancelLensPreparation() }
    }

    LaunchedEffect(
        isActivityResumed,
        surfaceMode,
        showSuperSnap,
        cameraCovered(),
        isLiveCameraActive,
        hasCameraPermission,
        cameraRestartNonce
    ) {
        syncCamera()
    }

    LaunchedEffect(showSuperSnap) {
        if (showSuperSnap) {
            activeSuperSnapRoll = superSnapRollStore.syncEmptyRollStock(selectedRecipe, params.colorFilter)
            latestDevelopedRoll = superSnapRollStore.developedRolls.firstOrNull()
            savedEvBeforeSuperSnap = evBias
            if (evBias > -0.5f) {
                evBias = -0.5f
                cameraController.updateExposureBias(-0.5f)
            }
            cameraController.setSuperSnapFocusDiopters(superSnapFocusStop.diopters)
            diagnostics.log("SuperSnap", "Entered Super-Snap dark-field console (${superSnapFocusStop.label}, -0.5 EV highlight protection)")
        } else {
            cameraController.setSuperSnapFocusDiopters(null)
            savedEvBeforeSuperSnap?.let { prev ->
                evBias = prev
                cameraController.updateExposureBias(prev)
                savedEvBeforeSuperSnap = null
            }
        }
    }

    fun syncDisplayRotationNow() {
        val rot = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            context.display?.rotation ?: Surface.ROTATION_0
        } else {
            @Suppress("DEPRECATION")
            (context.getSystemService(android.content.Context.WINDOW_SERVICE) as? WindowManager)?.defaultDisplay?.rotation ?: Surface.ROTATION_0
        }
        val deg = when (rot) {
            Surface.ROTATION_90 -> 90
            Surface.ROTATION_180 -> 180
            Surface.ROTATION_270 -> 270
            else -> 0
        }
        cameraController.displayRotationDegrees = deg
        glRendererRef?.setDisplayRotationDegrees(deg)
    }

    LaunchedEffect(
        isActivityResumed,
        configuration.orientation,
        configuration.screenWidthDp,
        configuration.screenHeightDp,
        cameraRestartNonce,
        glRendererRef
    ) {
        syncDisplayRotationNow()
    }

    var physicalCaptureRotationDeg by remember { mutableStateOf<Int?>(null) }

    // Physical gravity OrientationEventListener in STANDARD and AUTO modes: keeps saved JPEG/DNG
    // orientation upright even when the portrait skeleton stays locked (STANDARD) or OEM blocks rotation.
    DisposableEffect(isActivityResumed, screenOrientationMode) {
        if (!isActivityResumed || screenOrientationMode == ScreenOrientationMode.PORTRAIT) {
            physicalCaptureRotationDeg = null
            cameraController.physicalCaptureRotationDegrees = null
            return@DisposableEffect onDispose {}
        }
        val listener = object : android.view.OrientationEventListener(context) {
            override fun onOrientationChanged(orientation: Int) {
                val next = Camera2Controller.stabilizePhysicalDisplayRotationDegrees(
                    rawOrientationCw = orientation,
                    previousDisplayRotationDegrees = physicalCaptureRotationDeg
                )
                if (next != null && next != physicalCaptureRotationDeg) {
                    physicalCaptureRotationDeg = next
                    cameraController.physicalCaptureRotationDegrees = next
                }
            }
        }
        if (listener.canDetectOrientation()) {
            listener.enable()
        }
        onDispose {
            listener.disable()
        }
    }

    // Native DisplayManager listener catches 100% of 90° <-> 270° landscape flips & Fold 8 fold/unfold transitions!
    DisposableEffect(glRendererRef) {
        val dm = context.getSystemService(android.content.Context.DISPLAY_SERVICE) as? DisplayManager
        val listener = object : DisplayManager.DisplayListener {
            override fun onDisplayAdded(displayId: Int) = Unit
            override fun onDisplayRemoved(displayId: Int) = Unit
            override fun onDisplayChanged(displayId: Int) {
                syncDisplayRotationNow()
            }
        }
        dm?.registerDisplayListener(listener, Handler(Looper.getMainLooper()))
        syncDisplayRotationNow()
        onDispose {
            dm?.unregisterDisplayListener(listener)
        }
    }

    DisposableEffect(
        surfaceMode,
        isActivityResumed,
        horizonLevelEnabled,
        showQuickSnap,
        isCoatedFinderEnabled,
        showSuperSnap,
        cameraCovered()
    ) {
        val monitor = HorizonLevelMonitor(
            context = context,
            onStateUpdate = { deg, lvl, flat ->
                horizonRollDegrees = deg
                horizonIsLevel = lvl
                horizonIsFlat = flat
                val next = !flat && CoatedOpticsMath.levelLock(coatedFinderLevel, deg, flat)
                if (next && !coatedFinderLevel && !showSuperSnap && (showQuickSnap || isCoatedFinderEnabled)) audio.playVernierZero()
                coatedFinderLevel = next
            },
            onLevelLockDetent = {
                if (!showQuickSnap && (showSuperSnap || (horizonLevelEnabled && !isCoatedFinderEnabled))) audio.playVernierZero()
            }
        )
        val shouldMonitor = (
            (showSuperSnap && activeContactSheetRoll == null) ||
            (surfaceMode == AppSurfaceMode.CAMERA && (horizonLevelEnabled || showQuickSnap || isCoatedFinderEnabled))
        ) &&
            isActivityResumed && !cameraCovered()
        if (shouldMonitor) monitor.start()
        onDispose { monitor.stop() }
    }

    DisposableEffect(Unit) {
        onDispose {
            selfTimerJob?.cancel()
            cameraController.stop()
            audio.release()
        }
    }

    val qrImagePickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.PickVisualMedia()
    ) { uri ->
        if (uri != null) {
            scope.launch {
                val decoded = withContext(Dispatchers.IO) {
                    runCatching {
                        // A recipe QR is not a new negative. It must not advance
                        // the roll or evict an existing photo, even on failure.
                        val bmp = negativeStorage.decodeGalleryUriWithoutPersisting(uri, maxEdge = 1600)
                            ?: error(PlataL10n.tr("图片读取失败", appLanguage))
                        try {
                            RecipeShareCodec.decodeFromBitmap(bmp)
                        } finally {
                            bmp.recycle()
                        }
                    }
                }
                decoded.onSuccess { payload ->
                    pendingImportPayload = payload
                    audio.playSwitchSnap()
                    postBanner(PlataL10n.trf("已识别配方二维码 · %@", appLanguage, payload.displayTitle()))
                }.onFailure { err ->
                    postBanner(err.message ?: PlataL10n.tr("未检测到有效的 Ag47 配方卡（光学条或旧版 QR）", appLanguage))
                }
            }
        }
    }

    var cameraPermissionPending by remember { mutableStateOf(false) }
    val cameraPermissionLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { granted ->
        cameraPermissionPending = false
        hasCameraPermission = granted
        isLiveCameraActive = granted
        // Permission results can arrive while another activity is still on top.
        if (granted) cameraRestartNonce += 1
        diagnostics.log("Camera2", "Camera permission result: $granted (st=${cameraSurfaceTexture != null})")
        if (granted) postBanner(PlataL10n.tr("已开启实时黑白取景", appLanguage)) else postBanner(PlataL10n.tr("未授予相机权限，保持样片模式", appLanguage))
    }

    fun requestCameraPermission() {
        if (hasCameraPermission || cameraPermissionPending || !isActivityResumed) return
        cameraPermissionPending = true
        cameraPermissionLauncher.launch(Manifest.permission.CAMERA)
    }

    // Only legacy public shared storage requires a runtime write permission.
    val legacyStorage = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { allowed ->
        if (!allowed) feedback.open(FeedbackOrigin.PHOTO, PlataL10n.tr("导出失败：请开启相册写入权限", appLanguage))
    }
    LaunchedEffect(hasCameraPermission, surfaceMode) {
        if (android.os.Build.VERSION.SDK_INT <= 28 && (hasCameraPermission || surfaceMode != AppSurfaceMode.CAMERA) &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED &&
            !uiPrefs.getBoolean("legacy_write_requested", false)) {
            uiPrefs.edit().putBoolean("legacy_write_requested", true).apply()
            legacyStorage.launch(Manifest.permission.WRITE_EXTERNAL_STORAGE)
        }
    }

    var importJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }

    val galleryPickerLauncher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.PickVisualMedia()
    ) { uri ->
        if (uri != null) {
            // Wait-free generation advancement on Main thread; barriers + commits run in FIFO order on NegativeStorage's background serial queue.
            val ticket = beginNegativeSelection()
            val gen = negativeStorage.beginImportGeneration()
            importJob?.cancel()
            isImportingNegative = true
            importJob = scope.launch {
                try {
                    val staged = withContext(Dispatchers.IO) {
                        negativeStorage.stageGalleryUriWithoutPersisting(uri)
                    }
                    if (negativeStorage.currentImportGeneration() != gen) {
                        staged?.let {
                            it.cleanupStagedFile()
                            recycleIfUnreferenced(it.preview)
                        }
                        return@launch
                    }
                    if (staged != null) {
                        val imported = staged.preview
                        val commit = withContext(Dispatchers.IO) {
                            negativeStorage.commitStagedGalleryImport(staged, expectedImportGeneration = gen)
                                ?.let { it to negativeStorage.listCommittedNegativeFiles() }
                        }
                        if (negativeStorage.currentImportGeneration() != gen) {
                            recycleIfUnreferenced(imported)
                            return@launch
                        }
                        if (commit == null) {
                            recycleIfUnreferenced(imported)
                            feedback.open(FeedbackOrigin.CAPTURE, PlataL10n.tr("底片保存失败，请重试", appLanguage))
                            return@launch
                        }
                        if (!selection.accept(ticket)) {
                            recycleIfUnreferenced(imported)
                            return@launch
                        }
                        currentNegative = imported
                        val (file, updatedFiles) = commit
                        updateNegativeFiles(updatedFiles)
                        activeNegativeIndex = updatedFiles.indexOf(file).coerceAtLeast(0)
                        displayedNegativeFile = file
                        printCropTransform = com.plata.darkroom.model.PrintCropTransform()
                        exportResult = null
                        printExportCache.invalidate()
                        params = params.copy(
                            aspectRatio = com.plata.darkroom.model.EaselAspectRatio.closestToDimensions(imported.width, imported.height),
                            zoom = 1.0f,
                            panX = 0f,
                            panY = 0f,
                            grainSeed = Random.nextFloat() * 900f + 10f,
                            dodgeBurnPrimitives = emptyList(),
                            showDodgeBurnMask = false
                        )
                        audio.playFilmLoad()
                        diagnostics.log("Darkroom", "Imported gallery negative ${imported.width}x${imported.height}")
                        postBanner(PlataL10n.tr("已载入相册底片", appLanguage))
                    } else {
                        postBanner(PlataL10n.tr("底片读取失败或文件超限", appLanguage))
                    }
                } finally {
                    if (negativeStorage.currentImportGeneration() == gen) {
                        isImportingNegative = false
                    }
                }
            }
        }
    }

    // Keep at most one decoded capture waiting behind an active print. Additional
    // shutter events wait with compressed bytes, without blocking the camera thread.
    val captureSlots = remember { Semaphore(2) }

    fun requestStill(blind: Pair<SuperSnapFocusStop, Boolean>? = null, quickSnap: Boolean = false): Boolean {
        val expected = when {
            blind != null -> ShutterRoute.SUPER
            quickSnap -> ShutterRoute.QUICK
            else -> ShutterRoute.STANDARD
        }
        if (currentShutterRoute() != expected || !isLiveCameraActive || !hasCameraPermission ||
            (blind != null && activeSuperSnapRoll.isAtCapacity)) return false
        val ticket = beginNegativeSelection()
        val capturedAtMs = System.currentTimeMillis()
        val capturedRecipe = if (quickSnap) com.plata.darkroom.model.BuiltInFilms.STREET_400 else selectedRecipe
        val usesGravityOrientation =
            screenOrientationMode == ScreenOrientationMode.AUTO ||
                screenOrientationMode == ScreenOrientationMode.STANDARD
        val isCaptureLandscape = if (usesGravityOrientation && physicalCaptureRotationDeg != null) {
            (physicalCaptureRotationDeg!! % 180) == 90
        } else {
            isUiTrueLandscape
        }
        val captureAspect = if (quickSnap) {
            if (isCaptureLandscape) {
                com.plata.darkroom.model.EaselAspectRatio.RATIO_3_2
            } else {
                com.plata.darkroom.model.EaselAspectRatio.RATIO_2_3
            }
        } else {
            params.aspectRatio.orientedForLandscape(isCaptureLandscape)
        }
        val shot = (if (quickSnap) quickSnapParams else params).copy(
            aspectRatio = captureAspect,
            grainSeed = Random.nextFloat() * 900f + 10f,
            showOriginal = false,
            showHighlightZebra = false,
            showZoneMap = false,
            showDodgeBurnMask = false,
            dodgeBurnPrimitives = emptyList(),
            matStyle = PrintMatStyle.FULL_BLEED,
            paperBorder = false,
            zoom = 1.0f,
            panX = 0f,
            panY = 0f
        )
        val targetRoll = activeSuperSnapRoll.id
        val shutter = liveShutterLabel
        val iso = liveIso
        val bias = evBias
        val tilt = horizonRollDegrees
        return cameraController.captureStillNegative { bytes, archive ->
            scope.launch {
                if (archive.await()) {
                    val archived = withContext(Dispatchers.IO) { PlataOffscreenExporter.archiveCameraJpeg(context, bytes) }
                    if (!archived) postBanner(PlataL10n.tr("彩色原片归档失败", appLanguage))
                }
            }
            scope.launch {
                captureSlots.withPermit {
                    val committed = withContext(Dispatchers.IO) {
                        runCatching { negativeStorage.saveRawJpegNegative(bytes, capturedAtMs) }.getOrNull()
                    }
                    if (committed == null) {
                        feedback.open(FeedbackOrigin.CAPTURE, PlataL10n.tr("底片保存失败，请重试", appLanguage))
                        return@launch
                    }
                    val bmp = committed.image
                    persistQuickSnapLedger(quickSnapLedger.shutterCommitted(quickSnap, capturedAtMs))
                    var accepted = false
                    try {
                        val files = withContext(Dispatchers.IO) { negativeStorage.listCommittedNegativeFiles() }
                        updateNegativeFiles(files)
                        accepted = selection.accept(ticket)
                        if (accepted) {
                            currentNegative = bmp
                            activeNegativeIndex = files.indexOf(committed.file).coerceAtLeast(0)
                            displayedNegativeFile = committed.file
                            params = params.copy(
                                zoom = 1.0f,
                                panX = 0f,
                                panY = 0f,
                                dodgeBurnPrimitives = emptyList(),
                                showDodgeBurnMask = false
                            )
                            printCropTransform = com.plata.darkroom.model.PrintCropTransform()
                            exportResult = null
                            printExportCache.invalidate()
                        }
                        if (blind != null) {
                            val saved = withContext(Dispatchers.IO) {
                                superSnapRollStore.appendShot(bmp, capturedRecipe, shot.colorFilter, blind.first,
                                    shutter, iso, bias, tilt, blind.second, targetRoll, committed.file.name)
                            }
                            activeSuperSnapRoll = superSnapRollStore.activeRoll
                            latestDevelopedRoll = superSnapRollStore.developedRolls.firstOrNull()
                            if (saved == null) {
                                postBanner(PlataL10n.tr("底片已入库，胶卷写入失败", appLanguage))
                                return@launch
                            }
                            delay(85)
                            if (blind.second) audio.playSuperSnapBlurWarning() else audio.playSuperSnapDiskConfirm()
                            saved.developed?.let {
                                audio.playSuperSnapRollRewind()
                                activeContactSheetRoll = it
                                runContactSheetRitual = true
                            }
                            return@launch
                        }
                        if (!quickSnap) {
                            rollFrameCounter = (rollFrameCounter % 36) + 1
                            uiPrefs.edit().putInt("roll_frame_counter", rollFrameCounter).apply()
                        }
                        val result = withContext(Dispatchers.IO) {
                            runCatching {
                                val fullResBmp = negativeStorage.loadNegativeFileForExport(
                                    committed.file,
                                    maxEdge = com.plata.darkroom.model.PrintExportPreset.ARCHIVE_FULL.longEdge
                                )
                                val exportInput = fullResBmp ?: bmp
                                val srcW = exportInput.width
                                val srcH = exportInput.height
                                try {
                                    val exported = PlataOffscreenExporter.renderAndExportPrint(
                                        context = context,
                                        sourceBitmap = exportInput,
                                        params = shot,
                                        exportPreset = com.plata.darkroom.model.PrintExportPreset.ARCHIVE_FULL,
                                        onFallbackDownscale = { edge ->
                                            diagnostics.log("Export", "Direct capture OOM fallback downscale to ${edge}px", level = "WARN")
                                        }
                                    )
                                    Triple(exported, srcW, srcH)
                                } finally {
                                    if (fullResBmp != null && fullResBmp !== bmp) fullResBmp.recycle()
                                }
                            }
                        }
                        result.onSuccess { (exported, srcW, srcH) ->
                            diagnostics.recordExportTelemetry(
                                route = if (quickSnap) "QUICK_SNAP" else "DIRECT_SHUTTER",
                                preset = com.plata.darkroom.model.PrintExportPreset.ARCHIVE_FULL.name,
                                sourceWidth = srcW,
                                sourceHeight = srcH,
                                outputWidth = exported.width,
                                outputHeight = exported.height,
                                jpegQuality = com.plata.darkroom.model.PrintExportPreset.ARCHIVE_FULL.jpegQuality,
                                aspect = shot.aspectRatio.name,
                                matStyle = shot.effectiveMatStyle.name
                            )
                            diagnostics.log("Capture", "Saved monochrome print ${shot.baseRecipeName} (${shot.colorFilter.code}, src=${srcW}x${srcH}, out=${exported.width}x${exported.height})")
                            reviewPrompter.recordCameraCaptureSaved(dedupToken = "capture-$capturedAtMs-${committed.file.name}")
                            if (!quickSnap) postBanner(PlataL10n.trf("已保存 · %@", appLanguage, shot.baseRecipeName))
                        }.onFailure {
                            diagnostics.log("Capture", "Negative saved, print failed: ${it.message}", level = "ERROR")
                            feedback.open(FeedbackOrigin.CAPTURE, PlataL10n.tr("底片已入库，但成片渲染失败，请在暗房重冲", appLanguage))
                        }
                    } finally {
                        // Rejected UI selection still owns this bitmap during print/roll work.
                        if (!accepted) recycleIfUnreferenced(bmp)
                    }
                }
            }
        }
    }

    fun fireImmediateShutter() {
        if (currentShutterRoute() != ShutterRoute.STANDARD) return
        val freshLicensed = refreshEntitlementForAction()
        resolveLockedCameraContext(freshLicensed)?.let { lockedCtx ->
            audio.playFilterClick()
            paywallContext = lockedCtx
            return
        }
        if (!requestStill()) {
            postBanner(PlataL10n.tr("快门就绪中，请稍候", appLanguage))
            return
        }
        audio.playShutterRelease(isSlowShutter = cameraController.isSlowShutter)
        shutterFlashCounter += 1
    }

    fun handleShutterTrigger() {
        if (currentShutterRoute() != ShutterRoute.STANDARD) return
        if (!hasCameraPermission) return requestCameraPermission()
        if (selfTimerRemaining > 0) {
            cancelSelfTimer()
            audio.playFilterClick()
            postBanner(PlataL10n.tr("已取消自拍倒计时", appLanguage))
            return
        }
        if (selfTimerMode == SelfTimerMode.OFF) {
            fireImmediateShutter()
            return
        }
        val secs = selfTimerMode.seconds
        selfTimerRemaining = secs
        audio.playSwitchSnap()
        selfTimerJob?.cancel()
        selfTimerJob = scope.launch {
            var rem = secs
            while (rem > 0) {
                delay(1000)
                rem -= 1
                selfTimerRemaining = rem
                if (rem > 0) audio.playDetentTick()
            }
            selfTimerRemaining = 0
            selfTimerJob = null
            fireImmediateShutter()
        }
    }

    fun fireSuperSnapShot(stop: SuperSnapFocusStop, isBlurWarning: Boolean): Boolean {
        if (!hasCameraPermission) {
            requestCameraPermission()
            return false
        }
        if (superSnapRollStore.needsRecovery) {
            postBanner(PlataL10n.tr("底片读取失败或文件超限", appLanguage))
            return false
        }
        if (!requestStill(stop to isBlurWarning)) {
            postBanner(PlataL10n.tr("快门就绪中，请稍候", appLanguage))
            return false
        }
        return true
    }

    fun fireQuickSnapShutter() {
        if (quickSnapLensFlash) return
        if (!hasCameraPermission) return requestCameraPermission()
        if (!requestStill(quickSnap = true)) {
            postBanner(PlataL10n.tr("快门就绪中，请稍候", appLanguage))
            return
        }
        if (quickSnapCapOn) audio.playSuperSnapFrontCurtain() else audio.playShutterRelease()
        quickSnapExposureFlash = true
        scope.launch {
            delay(55)
            quickSnapExposureFlash = false
        }
    }

    val latestVolumeAction by rememberUpdatedState<(ShutterRoute) -> Unit> { route ->
        when (route) {
            ShutterRoute.SUPER -> superSnapHardware?.invoke()
            ShutterRoute.QUICK -> fireQuickSnapShutter()
            ShutterRoute.STANDARD -> handleShutterTrigger()
            ShutterRoute.BLOCKED -> Unit
        }
    }
    DisposableEffect(activity, lifecycleOwner) {
        activity.volumeRoute = {
            if (volumeShutterEnabled && isLiveCameraActive && hasCameraPermission) currentShutterRoute()
            else ShutterRoute.BLOCKED
        }
        activity.onVolumeShutterKey = { latestVolumeAction(it) }
        onDispose {
            activity.volumePresses.clear()
            activity.onVolumeShutterKey = null
            activity.volumeRoute = null
        }
    }

    // Lock physical camera/darkroom hardware chassis to LTR even under Arabic system/app locale (Arabic BiDi text renders natively inside Text)
    CompositionLocalProvider(
        LocalFeedback provides feedback,
        LocalAppLanguage provides appLanguage,
        LocalLayoutDirection provides LayoutDirection.Ltr
    ) {
    FeedbackDialog(feedback, audio)
    Box(modifier = Modifier.fillMaxSize()) {
        when {
            showLicenseActivationSheet -> {
                Ag47LicenseActivationSheet(
                    licenseManager = licenseManager,
                    initialSnapshot = licenseSnapshot,
                    audio = audio,
                    onLicenseChanged = { updated, bannerMsg, isFreshActivation ->
                        proStateNonce += 1
                        if (updated.isLicensed) {
                            showLicenseActivationSheet = false
                            if (isFreshActivation) {
                                showUnlockCelebration = true
                                paywallContext = Ag47PaywallContext.General
                            } else {
                                paywallContext = null
                                if (!bannerMsg.isNullOrBlank()) {
                                    postBanner(bannerMsg)
                                }
                            }
                        } else if (!bannerMsg.isNullOrBlank()) {
                            postBanner(bannerMsg)
                        }
                    },
                    onDismiss = { showLicenseActivationSheet = false }
                )
            }

            paywallContext != null -> {
                Ag47PaywallSheet(
                    context = paywallContext!!,
                    remainingFreePrints = remainingFreePrints,
                    isSimulatedFreeTier = simulateFreeTier,
                    audio = audio,
                    onActivate = { if (BuildConfig.ENABLE_LICENSE_CODE) showLicenseActivationSheet = true },
                    onDismiss = {
                        showUnlockCelebration = false
                        paywallContext = null
                    },
                    isUnlocked = hasProAccess,
                    showCelebrationWelcome = showUnlockCelebration,
                    activeLicenseId = licenseSnapshot.payload?.licId,
                    onOpenLicenseManage = if (BuildConfig.ENABLE_LICENSE_CODE) {
                        {
                            showUnlockCelebration = false
                            paywallContext = null
                            showLicenseActivationSheet = true
                        }
                    } else null
                )
            }

            showRecipeImportSheet -> {
                RecipeImportSheet(
                    initialPayload = pendingImportPayload,
                    audio = audio,
                    onPickQrImage = {
                        qrImagePickerLauncher.launch(
                            PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
                        )
                    },
                    onConfirmImport = { payload ->
                        val imported = recipeRepo.importSharedRecipe(payload)
                        recipes = recipeRepo.loadAllRecipes()
                        pinnedToningCardSlots = recipeRepo.loadPinnedToningCardSlots()
                        activeToningCardId = imported.id
                        val inferredBase = payload.resolvedBaseStock()
                        val physicalBase = recipes.firstOrNull { it.id == inferredBase.id && !it.isCustom } ?: inferredBase
                        selectedRecipe = physicalBase
                        recipeRepo.saveSelectedRecipeId(physicalBase.id)
                        params = DarkroomParams.fromRecipe(
                            recipe = imported,
                            activeFilter = imported.defaultFilter,
                            aspectRatio = params.aspectRatio,
                            paperBorder = params.paperBorder,
                            grainSeed = params.grainSeed,
                            maxAutoGain = maxAutoGain,
                            useSpectralLUT = spectralEngineEnabled
                        ).copy(
                            baseRecipeId = inferredBase.id,
                            baseRecipeName = inferredBase.name,
                            // Preserve imported recipe's chemistry mode in Darkroom (Print Room normalizes explicitly)
                            chemistryMode = payload.resolvedChemistry(),
                            matStyle = payload.resolvedMatStyle(),
                            paperBorder = (payload.resolvedMatStyle() != PrintMatStyle.FULL_BLEED)
                        )
                        pendingImportPayload = null
                        diagnostics.log("Recipe", "Imported shared darkroom toning card (base=${payload.b})")
                        postBanner(PlataL10n.trf("已导入暗房调色卡 · %@", appLanguage, imported.displayNameZh))
                    },
                    onDismiss = {
                        pendingImportPayload = null
                        showRecipeImportSheet = false
                    }
                )
            }

            showRecipeShareSheet -> {
                var developedCardPreview by remember { mutableStateOf<Bitmap?>(null) }
                var developedCardPreviewReady by remember { mutableStateOf(currentNegative == null) }
                LaunchedEffect(showRecipeShareSheet, currentNegative, params) {
                    val src = currentNegative
                    if (src == null) {
                        developedCardPreview = null
                        developedCardPreviewReady = true
                        return@LaunchedEffect
                    }
                    developedCardPreviewReady = false
                    val snapParams = params
                    val rendered = withContext(Dispatchers.IO) {
                        PlataOffscreenExporter.renderDevelopedPreviewBitmap(context, src, snapParams, maxLongEdge = 640)
                    }
                    // Never manually recycle prev here: child RecipeShareSheet may still read it on Dispatchers.Default.
                    // ART NativeAllocationRegistry releases unreferenced Bitmaps safely once all readers finish.
                    developedCardPreview = rendered
                    developedCardPreviewReady = true
                }
                DisposableEffect(Unit) {
                    onDispose {
                        developedCardPreview = null
                    }
                }
                RecipeShareSheet(
                    baseRecipe = selectedRecipe,
                    params = params,
                    previewPrint = if (developedCardPreviewReady) developedCardPreview else null,
                    isPreviewLoading = !developedCardPreviewReady,
                    audio = audio,
                    onSaveToCamera = { customName ->
                        val freshLicensed = refreshEntitlementForAction()
                        if (!recipeRepo.canSaveCustomRecipe(freshLicensed)) {
                            showRecipeShareSheet = false
                            paywallContext = Ag47PaywallContext.CustomRecipe
                            return@RecipeShareSheet
                        }
                        val saved = recipeRepo.saveCustomRecipe(customName, selectedRecipe.iso, params)
                        recipes = recipeRepo.loadAllRecipes()
                        pinnedToningCardSlots = recipeRepo.loadPinnedToningCardSlots()
                        activeToningCardId = saved.id
                        diagnostics.log("Darkroom", "Saved custom darkroom toning card ${saved.name}")
                        postBanner(PlataL10n.trf("已存入暗房调色卡「%@」", appLanguage, saved.displayNameZh))
                        reviewPrompter.recordCustomRecipeSavedAndMaybePrompt(
                            activityProvider = { activity },
                            isBusyProvider = { isReviewBusyProvider() }
                        )
                    },
                    onSaveCardToGallery = { payload, onComplete -> exportCard(payload, onComplete) },
                    onShareCard = { payload -> exportCard(payload) },
                    onDismiss = { showRecipeShareSheet = false }
                )
            }

            showRawPipelineGuide -> {
                RawPipelineGuideSheet(
                    currentMode = captureSourceMode,
                    saveRawDngEnabled = saveRawDngEnabled,
                    isRawSensorSupported = isRawSensorSupported,
                    audio = audio,
                    onSelectMode = { mode ->
                        captureSourceMode = mode
                        recipeRepo.saveCaptureSourceMode(mode)
                        cameraController.updateCaptureSourceMode(mode, saveRawDngEnabled)
                        diagnostics.log("Settings", "Capture source mode selected from guide: ${mode.code}")
                    },
                    onToggleSaveRawDng = { enabled ->
                        saveRawDngEnabled = enabled
                        recipeRepo.setSaveRawDngEnabled(enabled)
                        cameraController.updateCaptureSourceMode(captureSourceMode, enabled)
                        diagnostics.log("Settings", "Save native DNG to gallery: $enabled")
                    },
                    onDismiss = { showRawPipelineGuide = false }
                )
            }

            showCalibrationLab -> {
                ProCalibrationLabSheet(
                    recipes = recipes,
                    modifiedIds = calibrationOverrides.keys,
                    sampleBitmap = currentNegative ?: samplePhoto,
                    spectralEngineEnabled = spectralEngineEnabled,
                    maxAutoGain = maxAutoGain,
                    audio = audio,
                    onUpdateRecipe = { updated ->
                        recipeRepo.saveBuiltInCalibration(updated)
                        calibrationOverrides = recipeRepo.loadCalibrationOverrides()
                        recipes = recipeRepo.loadAllRecipes()
                        if (selectedRecipe.id == updated.id) {
                            selectedRecipe = updated
                            params = DarkroomParams.fromRecipe(
                                recipe = updated,
                                activeFilter = params.colorFilter,
                                aspectRatio = params.aspectRatio,
                                paperBorder = params.paperBorder,
                                grainSeed = params.grainSeed,
                                maxAutoGain = maxAutoGain,
                                useSpectralLUT = spectralEngineEnabled
                            )
                        }
                    },
                    onResetRecipe = { stockId ->
                        recipeRepo.resetBuiltInCalibration(stockId)
                        calibrationOverrides = recipeRepo.loadCalibrationOverrides()
                        recipes = recipeRepo.loadAllRecipes()
                        recipes.firstOrNull { it.id == selectedRecipe.id }?.let { refreshed ->
                            selectedRecipe = refreshed
                            params = DarkroomParams.fromRecipe(
                                recipe = refreshed,
                                activeFilter = params.colorFilter,
                                aspectRatio = params.aspectRatio,
                                paperBorder = params.paperBorder,
                                grainSeed = params.grainSeed,
                                maxAutoGain = maxAutoGain,
                                useSpectralLUT = spectralEngineEnabled
                            )
                        }
                    },
                    onToggleSpectralEngine = { enabled ->
                        spectralEngineEnabled = enabled
                        recipeRepo.setSpectralEngineEnabled(enabled)
                        params = params.copy(useSpectralLUT = enabled)
                        diagnostics.log("Calibration", "81-wavelength spectral atlas: $enabled")
                    },
                    onExportJson = {
                        runCatching {
                            val json = recipeRepo.exportCalibrationJson(appVersion = currentVersionName)
                            val dir = File(context.cacheDir, "diagnostics").apply { if (!exists()) mkdirs() }
                            val file = File(dir, "Ag47_Calibration_v$currentVersionName.json")
                            file.writeText(json, Charsets.UTF_8)
                            val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", file)
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = "application/json"
                                putExtra(Intent.EXTRA_STREAM, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            context.startActivity(Intent.createChooser(intent, PlataL10n.tr("导出 Ag47 专业校准 JSON", appLanguage)))
                        }.onFailure {
                            postBanner(PlataL10n.tr("导出校准 JSON 失败", appLanguage))
                        }
                    },
                    onImportJson = { rawJson ->
                        runCatching {
                            val count = recipeRepo.importCalibrationJson(rawJson)
                            calibrationOverrides = recipeRepo.loadCalibrationOverrides()
                            recipes = recipeRepo.loadAllRecipes()
                            recipes.firstOrNull { it.id == selectedRecipe.id }?.let { refreshed ->
                                selectedRecipe = refreshed
                                params = DarkroomParams.fromRecipe(
                                    recipe = refreshed,
                                    activeFilter = params.colorFilter,
                                    aspectRatio = params.aspectRatio,
                                    paperBorder = params.paperBorder,
                                    grainSeed = params.grainSeed,
                                    maxAutoGain = maxAutoGain,
                                    useSpectralLUT = spectralEngineEnabled
                                )
                            }
                            diagnostics.log("Calibration", "Imported Pro JSON calibration for $count stocks")
                            count
                        }
                    },
                    onDismiss = { showCalibrationLab = false }
                )
            }

            activeContactSheetRoll != null -> {
                val sheetRoll = activeContactSheetRoll!!
                ContactSheetScreen(
                    roll = sheetRoll,
                    rollStore = superSnapRollStore,
                    runDevelopingRitual = runContactSheetRitual,
                    audio = audio,
                    onUpdateMark = { frameId, mark ->
                        val updated = superSnapRollStore.updateMark(sheetRoll.id, frameId, mark)
                        if (updated != null) {
                            activeContactSheetRoll = updated
                            latestDevelopedRoll = superSnapRollStore.developedRolls.firstOrNull()
                        } else {
                            feedback.open(FeedbackOrigin.CAPTURE, PlataL10n.tr("底片保存失败，请重试", appLanguage))
                        }
                    },
                    onSendFrameToDarkroom = { frame, bitmap ->
                        selection.accept(beginNegativeSelection())
                        val (pages, position) = contactSheetPosition(
                            negativeFiles, frame.negativeName, superSnapRollStore.fullFile(frame)
                        )
                        updateNegativeFiles(pages)
                        activeNegativeIndex = position
                        displayedNegativeFile = pages[position]
                        currentNegative = bitmap
                        printCropTransform = com.plata.darkroom.model.PrintCropTransform()
                        exportResult = null
                        printExportCache.invalidate()
                        recipes.firstOrNull { it.id == sheetRoll.stockId }?.let { rec ->
                            selectedRecipe = rec
                        }
                        val sheetFilter = OpticalColorFilter.entries.firstOrNull { it.code == sheetRoll.filterCode } ?: params.colorFilter
                        params = DarkroomParams.fromRecipe(
                            recipe = selectedRecipe,
                            activeFilter = sheetFilter,
                            aspectRatio = params.aspectRatio.orientedForDimensions(bitmap.width, bitmap.height),
                            paperBorder = params.paperBorder,
                            grainSeed = Random.nextFloat() * 900f + 10f,
                            maxAutoGain = maxAutoGain,
                            useSpectralLUT = spectralEngineEnabled
                        )
                        activeContactSheetRoll = null
                        runContactSheetRitual = false
                        showSuperSnap = false
                        surfaceMode = AppSurfaceMode.DARKROOM
                        diagnostics.log("ContactSheet", "Sent ${frame.frameCode} to Darkroom")
                        postBanner(PlataL10n.trf("已将 %@ 送入银盐暗房", appLanguage, frame.frameCode))
                    },
                    onPosterExported = {
                        reviewPrompter.recordPrintExportedAndMaybePrompt(
                            dedupToken = "contact-sheet-${sheetRoll.id}",
                            activityProvider = { activity },
                            isBusyProvider = { isExposing || isPreparingShare || showDiagnostics || paywallContext != null }
                        )
                    },
                    onDismiss = {
                        reviewPrompter.cancelPendingPrompt()
                        activeContactSheetRoll = null
                        runContactSheetRitual = false
                    }
                )
            }

            showSuperSnap -> SurfaceContent {
                SuperSnapScreen(
                    selectedRecipe = selectedRecipe,
                    params = params.copy(
                        dodgeBurnPrimitives = emptyList(),
                        showDodgeBurnMask = false,
                        opticalApertureMode = opticalApertureMode,
                        isoNoiseFactor = liveIsoNoiseFactor
                    ),
                    activeRoll = activeSuperSnapRoll,
                    latestDevelopedRoll = latestDevelopedRoll,
                    currentNegative = currentNegative,
                    isLiveCameraActive = isLiveCameraActive,
                    hasCameraPermission = hasCameraPermission,
                    liveIso = liveIso,
                    liveShutterLabel = liveShutterLabel,
                    evBias = evBias,
                    horizonRollDegrees = { horizonRollDegrees },
                    horizonIsLevel = horizonIsLevel,
                    resumed = isActivityResumed,
                    onHardwareShutterChange = { superSnapHardware = it },
                    audio = audio,
                    onFocusStopChanged = { stop ->
                        superSnapFocusStop = stop
                        cameraController.setSuperSnapFocusDiopters(stop.diopters)
                    },
                    onCycleRollFormat = {
                        activeSuperSnapRoll = superSnapRollStore.updateActiveFormat(activeSuperSnapRoll.format.next())
                    },
                    onBlindShutterTriggered = { stop, isBlur ->
                        superSnapFocusStop = stop
                        fireSuperSnapShot(stop, isBlur)
                    },
                    onRewindAndDevelop = {
                        val developed = superSnapRollStore.developActiveRoll(selectedRecipe, params.colorFilter)
                        activeSuperSnapRoll = superSnapRollStore.activeRoll
                        latestDevelopedRoll = superSnapRollStore.developedRolls.firstOrNull()
                        if (developed != null) {
                            audio.playSuperSnapRollRewind()
                            activeContactSheetRoll = developed
                            runContactSheetRitual = true
                            diagnostics.log("SuperSnap", "Developed roll (${developed.frames.size} frames)")
                            reviewPrompter.recordSuperSnapRollDevelopedAndMaybePrompt(
                                frameCount = developed.frames.size,
                                activityProvider = { activity },
                                isBusyProvider = { showDiagnostics || paywallContext != null }
                            )
                        } else {
                            feedback.open(FeedbackOrigin.CAPTURE, PlataL10n.tr("底片保存失败，请重试", appLanguage))
                        }
                    },
                    onOpenLatestContactSheet = { roll ->
                        activeContactSheetRoll = roll
                        runContactSheetRitual = false
                    },
                    onExit = {
                        showSuperSnap = false
                    },
                    onSurfaceTextureReady = ::previewSurfaceReady,
                    onSurfaceTextureDestroyed = { destroyedSt ->
                        if (destroyedSt == null || cameraSurfaceTexture === destroyedSt) {
                            cameraController.stop()
                            cameraSurfaceTexture = null
                        }
                    },
                    onRendererCreated = { renderer ->
                        glRendererRef = renderer
                    }
                )
            }

            showFilmCatalog -> SurfaceContent {
                FilmCatalogSheet(
                    recipes = recipes,
                    currentLoadedRecipe = selectedRecipe,
                    activeFilter = params.colorFilter,
                    samplePhoto = samplePhoto,
                    userLatestPhoto = currentNegative,
                    maxAutoGain = maxAutoGain,
                    audio = audio,
                    initialFocus = catalogInitialFocus,
                    defaultToUserPhoto = (surfaceMode != AppSurfaceMode.CAMERA),
                    isStockUnlocked = { stockId -> hasProAccess || recipeRepo.isStockUnlocked(stockId) },
                    isFilterUnlocked = { filter -> hasProAccess || recipeRepo.isFilterUnlocked(filter.code) },
                    onRequirePro = { ctx ->
                        showFilmCatalog = false
                        paywallContext = ctx
                    },
                    onSelectRecipe = { chosen ->
                        selectedRecipe = chosen
                        recipeRepo.saveSelectedRecipeId(chosen.id)
                        val resolvedFilter = if (chosen.defaultFilter != OpticalColorFilter.OFF) {
                            chosen.defaultFilter
                        } else {
                            params.colorFilter
                        }
                        params = DarkroomParams.fromRecipe(
                            recipe = chosen,
                            activeFilter = resolvedFilter,
                            aspectRatio = params.aspectRatio,
                            paperBorder = params.paperBorder,
                            grainSeed = params.grainSeed,
                            maxAutoGain = maxAutoGain,
                            useSpectralLUT = spectralEngineEnabled
                        ).copy(
                            matStyle = params.effectiveMatStyle,
                            showHighlightZebra = params.showHighlightZebra
                        )
                        activeMemorySlot = null
                        activeToningCardId = null
                        diagnostics.log("Emulsion", "Loaded silver preset ${chosen.name} (filter=${resolvedFilter.code})")
                        postBanner(PlataL10n.trf("已装入 · %@", appLanguage, chosen.name))
                    },
                    onSelectFilter = { chosenFilter ->
                        params = params.copy(colorFilter = chosenFilter)
                        diagnostics.log("Filter", "Mounted optical filter ${chosenFilter.code} from cabinet")
                        postBanner(PlataL10n.tr(chosenFilter.labelZh, appLanguage))
                    },
                    onDeleteCustomRecipe = { id ->
                        recipeRepo.deleteCustomRecipe(id)
                        recipes = recipeRepo.loadAllRecipes()
                        if (selectedRecipe.id == id) {
                            selectedRecipe = recipes[2]
                        }
                    },
                    onOpenRecipeImport = {
                        showFilmCatalog = false
                        pendingImportPayload = null
                        showRecipeImportSheet = true
                    },
                    onDismiss = { showFilmCatalog = false }
                )
            }

            showDiagnostics -> {
                DiagnosticsQuickSnapHost(showQuickSnap, appLanguage, onSelect = { quick ->
                    if (quick) openQuickSnap() else if (showQuickSnap) closeQuickSnap()
                    cameraAspectRatioBeforeEditor?.let { saved ->
                        if (params.aspectRatio != saved) params = params.copy(aspectRatio = saved)
                        cameraAspectRatioBeforeEditor = null
                    }
                    surfaceMode = AppSurfaceMode.CAMERA
                    showDiagnostics = false
                }) {
                DiagnosticsSheet(
                    appVersion = currentVersionName,
                    buildNumber = "$currentVersionCode",
                    gpuRenderer = gpuRenderer,
                    firstLaunchSnapshot = diagnostics.loadFirstLaunchSnapshot(),
                    soundEnabled = soundEnabled,
                    hapticsEnabled = hapticsEnabled,
                    volumeShutterEnabled = volumeShutterEnabled,
                    horizonLevelEnabled = horizonLevelEnabled,
                    orthoSoftProtection = orthoSoftProtection,
                    spectralEngineEnabled = spectralEngineEnabled,
                    captureSourceMode = captureSourceMode,
                    saveRawDngEnabled = saveRawDngEnabled,
                    isRawSensorSupported = isRawSensorSupported,
                    screenOrientationMode = screenOrientationMode,
                    focalLengthMode = focalLengthMode,
                    detectedLensSummary = detectedLensSummary,
                    hardwarePipelineTier = cameraController.hardwareTier,
                    appLanguage = appLanguage,
                    hasCalibrationOverrides = calibrationOverrides.isNotEmpty(),
                    sessions = diagnostics.recentSessions(),
                    isCheckingUpdate = isCheckingUpdate,
                    availableUpdate = availableUpdate,
                    updateStatusText = effectiveUpdateStatusText,
                    downloadProgress = effectiveDownloadProgress,
                    autoUploadDiagnosticsEnabled = autoUploadDiagnosticsEnabled,
                    isUploadingDiagnostics = isUploadingDiagnostics,
                    diagnosticsUploadReportId = diagnosticsUploadReportId,
                    diagnosticsUploadError = diagnosticsUploadError,
                    audio = audio,
                    onOpenCalibrationLab = {
                        showDiagnostics = false
                        showCalibrationLab = true
                    },
                    onCheckForUpdate = {
                        if (!BuildConfig.ENABLE_SELF_UPDATER) return@DiagnosticsSheet
                        isCheckingUpdate = true
                        updateStatusText = PlataL10n.tr("正在检查更新...", appLanguage)
                        scope.launch {
                            when (val res = PlataAppUpdater.checkForUpdate(currentVersionCode)) {
                                is UpdateCheckResult.UpdateAvailable -> {
                                    availableUpdate = res.release
                                    updateStatusText = PlataL10n.trf("发现新版本 v%@ (Build %@)", appLanguage, res.release.versionName, res.release.versionCode)
                                    diagnostics.log("Updater", "Manual check found v${res.release.versionName} (b${res.release.versionCode})")
                                }
                                is UpdateCheckResult.UpToDate -> {
                                    availableUpdate = null
                                    updateStatusText = PlataL10n.trf("已是最新版本（线上最新 v%@ Build %@）", appLanguage, res.latestVersionName, res.latestVersionCode)
                                    diagnostics.log("Updater", "Up to date at v$currentVersionName (b$currentVersionCode)")
                                }
                                is UpdateCheckResult.Error -> {
                                    updateStatusText = res.message
                                    diagnostics.log("Updater", "Update check failed: ${res.message}", level = "WARN")
                                }
                            }
                            isCheckingUpdate = false
                        }
                    },
                    onInstallUpdate = { release ->
                        if (!BuildConfig.ENABLE_SELF_UPDATER) return@DiagnosticsSheet
                        if (!PlataAppUpdater.canRequestPackageInstalls(context)) {
                            updateStatusText = PlataL10n.tr("请在系统设置中允许 Ag47 安装更新包后返回重试", appLanguage)
                            diagnostics.log("Updater", "Requesting unknown-sources install permission")
                            runCatching { context.startActivity(PlataAppUpdater.buildInstallPermissionIntent(context)) }
                            return@DiagnosticsSheet
                        }
                        diagnostics.log("Updater", "Starting Foreground Service OTA download for v${release.versionName} (b${release.versionCode})")
                        PlataOtaDownloadService.startDownload(context, release, currentVersionCode)
                    },
                    onCancelUpdate = {
                        PlataOtaDownloadService.requestPause(context)
                        diagnostics.log("Updater", "User paused Foreground Service OTA download (chunks preserved)")
                    },
                    onToggleSound = { enabled ->
                        soundEnabled = enabled
                        audio.isSoundEnabled = enabled
                        if (enabled) audio.playSwitchSnap()
                        diagnostics.log("Settings", "Sound effects: $enabled")
                    },
                    onToggleHaptics = { enabled ->
                        hapticsEnabled = enabled
                        audio.isHapticsEnabled = enabled
                        if (enabled) audio.playSwitchSnap()
                        diagnostics.log("Settings", "Haptics: $enabled")
                    },
                    onToggleVolumeShutter = { enabled ->
                        volumeShutterEnabled = enabled
                        recipeRepo.setVolumeShutterEnabled(enabled)
                        audio.playSwitchSnap()
                        diagnostics.log("Settings", "Volume shutter: $enabled")
                    },
                    onToggleHorizonLevel = { enabled ->
                        horizonLevelEnabled = enabled
                        recipeRepo.setHorizonLevelEnabled(enabled)
                        audio.playSwitchSnap()
                        diagnostics.log("Settings", "Horizon level: $enabled")
                    },
                    onToggleOrthoSoftProtection = { enabled ->
                        orthoSoftProtection = enabled
                        recipeRepo.setOrthoSoftProtectionEnabled(enabled)
                        params = params.copy(maxAutoGain = if (enabled) 12.0f else 1.0f)
                        audio.playSwitchSnap()
                        diagnostics.log("Settings", "Ortho R25 soft gain ceiling: ${if (enabled) "12x" else "1x raw"}")
                    },
                    onCycleCaptureSourceMode = {
                        val next = captureSourceMode.next()
                        captureSourceMode = next
                        recipeRepo.saveCaptureSourceMode(next)
                        cameraController.updateCaptureSourceMode(next, saveRawDngEnabled)
                        diagnostics.log("Settings", "Capture source mode: ${next.code}")
                    },
                    onOpenRawPipelineGuide = {
                        showRawPipelineGuide = true
                    },
                    onCycleAppLanguage = {
                        val next = appLanguage.next()
                        appLanguage = next
                        recipeRepo.saveAppLanguage(next)
                        diagnostics.log("Settings", "Interface language: ${next.code}")
                        postBanner(PlataL10n.trf("语言 · %@", next, next.nativeLabel))
                    },
                    onSelectAppLanguage = { chosen ->
                        appLanguage = chosen
                        recipeRepo.saveAppLanguage(chosen)
                        diagnostics.log("Settings", "Interface language: ${chosen.code}")
                        postBanner(PlataL10n.trf("语言 · %@", chosen, chosen.nativeLabel))
                    },
                    onToggleSaveRawDng = { enabled ->
                        saveRawDngEnabled = enabled
                        recipeRepo.setSaveRawDngEnabled(enabled)
                        cameraController.updateCaptureSourceMode(captureSourceMode, enabled)
                        audio.playSwitchSnap()
                        diagnostics.log("Settings", "Save native DNG to gallery: $enabled")
                    },
                    onToggleAutoUploadDiagnostics = { enabled ->
                        autoUploadDiagnosticsEnabled = enabled
                        recipeRepo.setAutoUploadDiagnosticsEnabled(enabled)
                        audio.playSwitchSnap()
                        diagnostics.log("Settings", "Auto-upload anonymous error diagnostics: $enabled")
                    },
                    onSelectScreenOrientationMode = { selected ->
                        if (screenOrientationMode != selected) {
                            screenOrientationMode = selected
                            recipeRepo.saveScreenOrientationMode(selected)
                            diagnostics.log("Settings", "Screen orientation mode selected: ${selected.code}")
                            postBanner(PlataL10n.trf("界面方向 · %@", appLanguage, PlataL10n.tr(selected.shortBadge, appLanguage)))
                        }
                    },
                    onSelectFocalLengthMode = { nextFocalMode ->
                        if (focalLengthMode != nextFocalMode) {
                            focalLengthMode = nextFocalMode
                            uiPrefs.edit().putString("focal_length_mode", nextFocalMode.code).apply()
                            val list = if (nextFocalMode == com.plata.darkroom.model.FocalLengthMode.NATIVE) nativeFocalStops else classicFocalStops
                            val nearest = list.minByOrNull { kotlin.math.abs(it.mm - activeFocalStop.mm) } ?: list.firstOrNull()
                            if (nearest != null) {
                                activeFocalStop = nearest
                                cameraController.updateZoomRatio(nearest.zoomRatio)
                            }
                            diagnostics.log("Settings", "Focal length preset mode changed to ${nextFocalMode.code}")
                            postBanner(PlataL10n.trf("焦段模式 · %@", appLanguage, PlataL10n.tr(nextFocalMode.shortBadge, appLanguage)))
                        }
                    },
                    onUploadDiagnostics = {
                        if (isUploadingDiagnostics) return@DiagnosticsSheet
                        isUploadingDiagnostics = true
                        diagnosticsUploadReportId = null
                        diagnosticsUploadError = null
                        scope.launch {
                            val result = withContext(Dispatchers.IO) {
                                diagnostics.uploadLastTenLaunchesReport(triggerKind = "manual")
                            }
                            isUploadingDiagnostics = false
                            result.onSuccess { reportId ->
                                diagnosticsUploadReportId = reportId
                                audio.playFilmLoad()
                            }.onFailure { err ->
                                diagnosticsUploadError = PlataL10n.tr("上报失败，请检查网络或改用本地导出", appLanguage)
                                diagnostics.log("Diagnostics", "Manual cloud upload failed: ${err.message}", level = "WARN")
                            }
                        }
                    },
                    onExportFullReport = {
                        runCatching {
                            val uri = diagnostics.exportReportUri(context, errorsOnly = false)
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_STREAM, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            context.startActivity(Intent.createChooser(intent, PlataL10n.tr("导出 Ag47 首次+近10次完整诊断日志", appLanguage)))
                        }.onFailure {
                            feedback.open(FeedbackOrigin.EXPORT, PlataL10n.tr("诊断日志导出失败", appLanguage))
                        }
                    },
                    onExportErrorReport = {
                        runCatching {
                            val uri = diagnostics.exportReportUri(context, errorsOnly = true)
                            val intent = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_STREAM, uri)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            }
                            context.startActivity(Intent.createChooser(intent, PlataL10n.tr("导出 Ag47 错误与崩溃报告", appLanguage)))
                        }.onFailure {
                            feedback.open(FeedbackOrigin.EXPORT, PlataL10n.tr("错误报告导出失败", appLanguage))
                        }
                    },
                    hasProAccess = hasProAccess,
                    remainingFreePrints = remainingFreePrints,
                    simulateFreeTierEnabled = simulateFreeTier,
                    licenseSnapshot = licenseSnapshot,
                    onToggleSimulateFreeTier = { enabled ->
                        recipeRepo.setSimulateFreeTierEnabled(enabled)
                        simulateFreeTier = enabled
                        proStateNonce += 1
                        postBanner(
                            PlataL10n.tr(
                                if (enabled) "已开启免费版视角模拟（可体验 Ag+ 标记与弹窗）" else "已关闭免费版模拟 · 恢复 Beta 全解锁",
                                appLanguage
                            )
                        )
                    },
                    onOpenPaywallPreview = {
                        showDiagnostics = false
                        showUnlockCelebration = false
                        paywallContext = Ag47PaywallContext.General
                    },
                    onOpenLicenseActivation = {
                        showDiagnostics = false
                        showLicenseActivationSheet = true
                    },
                    onDismiss = { showDiagnostics = false }
                )
                }
            }

            showQuickSnap && surfaceMode == AppSurfaceMode.CAMERA -> SurfaceContent {
                QuickSnapScreen(
                    bitmap = currentNegative, params = quickSnapParams, live = isLiveCameraActive,
                    hasCameraPermission = hasCameraPermission, focal = quickSnapFocal,
                    wideMainMm = quickSnapWideMainMm, ledger = quickSnapLedger,
                    capOn = quickSnapCapOn, blackout = quickSnapExposureFlash || quickSnapLensFlash, serial = quickSnapSerial,
                    statusBanner = statusBanner,
                    roll = { horizonRollDegrees }, isPreciseLevel = { coatedFinderLevel }, exposureValue = { meteredEv },
                    onExit = ::closeQuickSnap, onSettings = { showDiagnostics = true },
                    onReview = ::reviewQuickSnap, onShutter = ::fireQuickSnapShutter,
                    onRotateTooth = audio::playDetentTick,
                    onToggleCap = {
                        quickSnapCapOn = !quickSnapCapOn
                        uiPrefs.edit().putBoolean("quickSnapCapOn", quickSnapCapOn).apply()
                        audio.playSwitchSnap()
                    },
                    onSelectFocal = ::selectQuickSnapFocal,
                    onPermission = ::requestCameraPermission,
                    onSurfaceReady = ::previewSurfaceReady,
                    onSurfaceDestroyed = { texture ->
                        if (texture == null || cameraSurfaceTexture === texture) {
                            cameraController.stop()
                            cameraSurfaceTexture = null
                        }
                    },
                    onRendererCreated = {
                        glRendererRef = it
                        syncDisplayRotationNow()
                    }
                )
            }

            surfaceMode == AppSurfaceMode.CAMERA -> SurfaceContent {
                fun currentPreset() = CameraMemoryPreset(
                    selectedRecipe.id, params.colorFilter, params.aspectRatio, evBias, activeFocalStop.mm, snapFocusMode
                )

                fun applyPreset(preset: CameraMemoryPreset) {
                    val stock = recipes.firstOrNull { it.id == preset.recipeId } ?: selectedRecipe
                    selectedRecipe = stock
                    recipeRepo.saveSelectedRecipeId(stock.id)
                    params = DarkroomParams.fromRecipe(
                        recipe = stock,
                        activeFilter = preset.filter,
                        aspectRatio = preset.aspect,
                        paperBorder = params.paperBorder,
                        grainSeed = params.grainSeed,
                        maxAutoGain = maxAutoGain,
                        useSpectralLUT = spectralEngineEnabled
                    ).copy(matStyle = params.effectiveMatStyle)
                    evBias = preset.exposure
                    cameraController.updateExposureBias(preset.exposure)
                    snapFocusMode = preset.focus
                    cameraController.updateSnapFocusMode(preset.focus)
                    activeToningCardId = null
                    if (!isFrontCamera) {
                        val stops = classicFocalStops.ifEmpty { nativeFocalStops }
                        stops.minByOrNull { kotlin.math.abs(it.mm - preset.focalMm) }?.let { closest ->
                            activeFocalStop = closest
                            cameraController.updateZoomRatio(closest.zoomRatio)
                        }
                    }
                }

                fun canUseSlot(index: Int): Boolean {
                    val freshLicensed = refreshEntitlementForAction()
                    if (recipeRepo.isMemorySlotUnlocked(index + 1, freshLicensed)) return true
                    audio.playFilterClick()
                    paywallContext = Ag47PaywallContext.MemorySlot("M${index + 1}")
                    return false
                }

                fun recallPreset(index: Int, showHint: Boolean) {
                    if (!canUseSlot(index)) return
                    val preset = cameraMemory.slots[index]
                    cameraMemory = cameraMemory.select(index, currentPreset())
                    applyPreset(preset)
                    val hint = if (showHint) " · ${PlataL10n.tr("长按M设定", appLanguage)}" else ""
                    postBanner("M${index + 1} · ${selectedRecipe.name} · ${preset.focalMm}mm$hint")
                }

                fun savePreset(index: Int) {
                    if (!canUseSlot(index)) return
                    val preset = currentPreset()
                    recipeRepo.saveCameraMemorySlot(index, preset)
                    cameraMemory = cameraMemory.save(index, preset)
                    postBanner(PlataL10n.trf("已存至 M%d · %@", appLanguage, index + 1, selectedRecipe.name))
                }

                fun restoreFreeMode() {
                    cameraMemory.free?.let { applyPreset(it) }
                    cameraMemory = cameraMemory.reset()
                    postBanner(PlataL10n.tr("自由模式 · M", appLanguage))
                }

                val gravityIconRotationDeg = if (
                    screenOrientationMode == ScreenOrientationMode.STANDARD && !isUiTrueLandscape
                ) {
                    com.plata.darkroom.model.iconRotationFromPhysicalDisplayDeg(physicalCaptureRotationDeg)
                } else {
                    0f
                }

                CameraScreen(
                    recipes = recipes,
                    selectedRecipe = selectedRecipe,
                    params = params.copy(
                        dodgeBurnPrimitives = emptyList(),
                        showDodgeBurnMask = false,
                        opticalApertureMode = opticalApertureMode,
                        isoNoiseFactor = liveIsoNoiseFactor
                    ),
                    currentNegative = currentNegative,
                    negativeCount = negativeFiles.size,
                    isLiveCameraActive = isLiveCameraActive,
                    hasCameraPermission = hasCameraPermission,
                    flashMode = flashMode,
                    selfTimerMode = selfTimerMode,
                    selfTimerRemaining = selfTimerRemaining,
                    iconRotationDeg = gravityIconRotationDeg,
                    horizonLevelEnabled = horizonLevelEnabled,
                    // Read the continuous angle in the reticle's graphics layer.
                    horizonRollDegrees = { horizonRollDegrees },
                    onCameraMenuChange = { cameraMenuOpen = it },
                    horizonIsLevel = horizonLevelEnabled && horizonIsLevel,
                    horizonIsFlat = !horizonLevelEnabled || horizonIsFlat,
                    framelineFocal = framelineFocal,
                    shutterSpeedMode = shutterSpeedMode,
                    adaptiveFocalStops = if (focalLengthMode == com.plata.darkroom.model.FocalLengthMode.NATIVE) {
                        nativeFocalStops.ifEmpty { classicFocalStops }
                    } else {
                        classicFocalStops.ifEmpty { nativeFocalStops }
                    },
                    activeFocalStop = activeFocalStop,
                    opticalApertureMode = OpticalApertureMode.BALANCED,
                    rollFrameCounter = rollFrameCounter,
                    snapFocusMode = snapFocusMode,
                    captureSourceMode = captureSourceMode,
                    isAeLocked = isAeLocked,
                    evBias = evBias,
                    liveIso = liveIso,
                    liveShutterLabel = liveShutterLabel,
                    shutterFlashCounter = shutterFlashCounter,
                    hasUpdateAvailable = availableUpdate != null,
                    statusBanner = statusBanner,
                    audio = audio,
                    isFrontCamera = isFrontCamera,
                    activeMemorySlotLabel = cameraMemory.active?.let { "M${it + 1}" } ?: "M",
                    cameraMemorySummaries = remember(cameraMemory.slots, recipes) {
                        cameraMemory.slots.map { preset ->
                            val name = recipes.firstOrNull { it.id == preset.recipeId }?.name ?: preset.recipeId.uppercase()
                            val ev = if (kotlin.math.abs(preset.exposure) < 0.05f) "0EV"
                                else String.format(java.util.Locale.US, "%+.1fEV", preset.exposure)
                            val focus = if (preset.focus == SnapFocusMode.AF) "AF" else "MF"
                            "$name · ${preset.focalMm}mm · ${preset.filter.code} · ${preset.aspect.label} · $ev · $focus"
                        }
                    },
                    initialWaistbandOpen = (launchScreenExtra == "waistband"),
                    lockedPreviewLabel = resolveLockedCameraContext()?.let { ctx ->
                        when (ctx) {
                            is Ag47PaywallContext.ProFilm -> PlataL10n.trf("%@ 实时试看", appLanguage, ctx.code)
                            is Ag47PaywallContext.ProFilter -> PlataL10n.trf("%@ 实时试看", appLanguage, ctx.title)
                            else -> PlataL10n.tr("Ag47+ 实时试看", appLanguage)
                        }
                    },
                    isMemorySlotUnlocked = { slotOneBased -> hasProAccess || recipeRepo.isMemorySlotUnlocked(slotOneBased) },
                    onTapLockedPreview = {
                        resolveLockedCameraContext()?.let { paywallContext = it }
                    },
                    onToggleCameraPosition = {
                        if (!isFrontCamera && hasInitializedRearFocal && activeFocalStop.id != "front_24") {
                            lastRearFocalStopBeforeFront = activeFocalStop
                        }
                        val nextFront = cameraController.toggleCameraPosition()
                        isFrontCamera = nextFront
                        isAeLocked = false
                        shutterSpeedMode = com.plata.darkroom.model.ShutterSpeedMode.AUTO
                        diagnostics.log("Camera", "Switched camera -> ${if (nextFront) "FRONT" else "BACK"}")
                        postBanner(PlataL10n.tr(if (nextFront) "前置自拍镜头" else "后置光学镜头", appLanguage))
                    },
                    onCycleCameraMemory = {
                        val next = (cameraMemory.active ?: -1) + 1
                        val last = if (hasProAccess) cameraMemory.slots.lastIndex else 0
                        if (next <= last) recallPreset(next, showHint = true) else restoreFreeMode()
                    },
                    onSaveCameraMemory = { savePreset(cameraMemory.active ?: 0) },
                    onRecallCameraMemorySlot = { index -> recallPreset(index, showHint = false) },
                    onSaveCameraMemorySlot = { index -> savePreset(index) },
                    onResetCameraMemoryFreeMode = { restoreFreeMode() },
                    onSelectRecipe = { recipe ->
                        selectedRecipe = recipe
                        recipeRepo.saveSelectedRecipeId(recipe.id)
                        recipeRepo.setCameraOpticalFilter(recipe.defaultFilter)
                        params = DarkroomParams.fromRecipe(
                            recipe = recipe,
                            activeFilter = recipe.defaultFilter,
                            aspectRatio = params.aspectRatio,
                            paperBorder = params.paperBorder,
                            grainSeed = params.grainSeed,
                            maxAutoGain = maxAutoGain,
                            useSpectralLUT = spectralEngineEnabled
                        ).copy(
                            matStyle = params.effectiveMatStyle,
                            showHighlightZebra = params.showHighlightZebra,
                            showZoneMap = params.showZoneMap,
                            opticalApertureMode = opticalApertureMode,
                            opticalFocusX = params.opticalFocusX,
                            opticalFocusY = params.opticalFocusY
                        )
                        activeMemorySlot = null
                        activeToningCardId = null
                        postBanner("${recipe.name} · ${PlataL10n.tr(recipe.displayNameZh, appLanguage)}")
                    },
                    onSelectFilter = { filter ->
                        params = params.copy(colorFilter = filter)
                        recipeRepo.setCameraOpticalFilter(filter)
                        postBanner(PlataL10n.trf("滤色镜 · %@", appLanguage, PlataL10n.tr(filter.labelZh, appLanguage)))
                    },
                    onCycleFormat = {
                        val next = params.aspectRatio.nextForOrientation(isUiTrueLandscape)
                        params = params.copy(aspectRatio = next)
                        recipeRepo.setCameraAspectRatio(next)
                        val displayLabel = next.orientedForLandscape(isUiTrueLandscape).label
                        postBanner(PlataL10n.trf("画幅 · %@", appLanguage, displayLabel))
                    },
                    onSelectFormat = { chosen ->
                        if (params.aspectRatio != chosen) {
                            params = params.copy(aspectRatio = chosen)
                            recipeRepo.setCameraAspectRatio(chosen)
                            postBanner(PlataL10n.trf("画幅 · %@", appLanguage, chosen.label))
                        }
                    },
                    onSelectFrameline = { focal ->
                        framelineFocal = focal
                        postBanner(PlataL10n.trf("焦段 · %@", appLanguage, focal.code))
                    },
                    onSelectShutterSpeedMode = { nextShutter ->
                        shutterSpeedMode = nextShutter
                        cameraController.updateShutterSpeedMode(nextShutter)
                        diagnostics.log("Camera", "Shutter Priority (Tv) set to ${nextShutter.code}")
                        postBanner(PlataL10n.tr(nextShutter.labelZh, appLanguage))
                    },
                    onSelectAdaptiveFocalStop = { nextStop ->
                        activeFocalStop = nextStop
                        cameraController.updateFocalStop(nextStop)
                        diagnostics.log("Camera", "Adaptive focal stop set to ${nextStop.fullLabel} (${nextStop.zoomRatio}x)")
                        postBanner(
                            if (nextStop.isNativeOptical) {
                                PlataL10n.trf("原生镜头 · %@ (%@)", appLanguage, nextStop.fullLabel, nextStop.lensTag)
                            } else {
                                PlataL10n.trf("焦段 · %@", appLanguage, nextStop.fullLabel)
                            }
                        )
                    },
                    onSelectOpticalApertureMode = { nextMode ->
                        opticalApertureMode = nextMode
                        uiPrefs.edit().putString("optical_aperture_mode", nextMode.code).apply()
                        params = params.copy(opticalApertureMode = nextMode)
                        when (nextMode) {
                            OpticalApertureMode.SHALLOW, OpticalApertureMode.BALANCED -> {
                                if (snapFocusMode != SnapFocusMode.AF) {
                                    snapFocusMode = SnapFocusMode.AF
                                    cameraController.updateSnapFocusMode(SnapFocusMode.AF)
                                }
                            }
                            OpticalApertureMode.DEEP -> {
                                snapFocusMode = SnapFocusMode.M3_0
                                cameraController.updateSnapFocusMode(SnapFocusMode.M3_0)
                            }
                        }
                        postBanner("${nextMode.code} · ${PlataL10n.tr(nextMode.labelZh, appLanguage)}")
                    },
                    onTapFrameCounter = {
                        postBanner(PlataL10n.trf("胶卷计数 · %@ / 36（长按归零新卷）", appLanguage, "$rollFrameCounter"))
                    },
                    onResetFrameCounter = {
                        rollFrameCounter = 0
                        uiPrefs.edit().putInt("roll_frame_counter", 0).apply()
                        postBanner(PlataL10n.tr("新卷装入 · 计数器归零 0 / 36", appLanguage))
                    },
                    onCycleSnapFocus = {
                        val next = if (snapFocusMode == SnapFocusMode.AF) SnapFocusMode.M3_0 else SnapFocusMode.AF
                        snapFocusMode = next
                        cameraController.updateSnapFocusMode(next)
                        postBanner(PlataL10n.tr(if (next == SnapFocusMode.AF) "自动对焦 · AF" else "手动锁焦 · MF", appLanguage))
                    },
                    onCycleCaptureSource = {
                        val next = captureSourceMode.next()
                        captureSourceMode = next
                        recipeRepo.saveCaptureSourceMode(next)
                        cameraController.updateCaptureSourceMode(next, saveRawDngEnabled)
                        postBanner(PlataL10n.tr(next.labelZh, appLanguage))
                    },
                    onToggleAeLock = {
                        val locked = cameraController.toggleAeLock()
                        isAeLocked = locked
                        postBanner(PlataL10n.tr(if (locked) "AE 已锁定测光" else "AE 自动测光", appLanguage))
                    },
                    onToggleZebra = {
                        val next = meterOverlay.next()
                        meterOverlay = next
                        recipeRepo.setCameraMeterOverlay(next)
                        params = params.copy(
                            showHighlightZebra = (next == ViewfinderMeterOverlay.ZEBRA),
                            showZoneMap = (next == ViewfinderMeterOverlay.ZONE_MAP)
                        )
                        postBanner(PlataL10n.tr(next.labelZh, appLanguage))
                    },
                    onCycleFlash = {
                        val next = flashMode.next()
                        flashMode = next
                        recipeRepo.saveFlashMode(next)
                        cameraController.updateFlashMode(next)
                        postBanner(PlataL10n.trf("闪光灯 · %@", appLanguage, PlataL10n.tr(next.labelZh, appLanguage)))
                    },
                    onCycleSelfTimer = {
                        selfTimerJob?.cancel()
                        selfTimerJob = null
                        selfTimerRemaining = 0
                        val next = selfTimerMode.next()
                        selfTimerMode = next
                        postBanner(PlataL10n.tr(next.labelZh, appLanguage))
                    },
                    onEvChange = { ev ->
                        evBias = ev
                        cameraController.updateExposureBias(ev)
                    },
                    onOpenFilmCatalog = {
                        catalogInitialFocus = CatalogInitialFocus.FILM
                        showFilmCatalog = true
                    },
                    onOpenFilterCatalog = {
                        catalogInitialFocus = CatalogInitialFocus.FILTER
                        showFilmCatalog = true
                    },
                    onOpenSuperSnap = {
                        cancelSelfTimer()
                        val locked = resolveLockedCameraContext()
                        if (locked != null) paywallContext = locked else showSuperSnap = true
                    },
                    onOpenQuickSnap = ::openQuickSnap,
                    coatedFinderEnabled = isCoatedFinderEnabled,
                    onToggleCoatedFinder = {
                        isCoatedFinderEnabled = !isCoatedFinderEnabled
                        uiPrefs.edit().putBoolean("coatedFinderEnabled", isCoatedFinderEnabled).apply()
                    },
                    coatedFinderSerial = quickSnapSerial,
                    coatedFinderShutterCount = quickSnapLedger.totalShutterCount,
                    coatedFinderRoll = { horizonRollDegrees },
                    coatedFinderExposureValue = { meteredEv },
                    coatedFinderLevel = { coatedFinderLevel },
                    onOpenDiagnostics = { showDiagnostics = true },
                    onRequestCameraPermission = ::requestCameraPermission,
                    onShutterPressed = {
                        handleShutterTrigger()
                    },
                    onOriginalHoldChange = { hold ->
                        params = params.copy(showOriginal = hold)
                    },
                    onTapFocusAndMeter = { nx, ny ->
                        params = params.copy(opticalFocusX = nx, opticalFocusY = ny)
                        cameraController.focusAndMeterAt(nx, ny)
                    },
                    onResetCenterFocus = {
                        params = params.copy(opticalFocusX = 0.5f, opticalFocusY = 0.5f)
                        cameraController.resetCenterFocusAndMeter()
                        postBanner(
                            PlataL10n.tr(
                                if (snapFocusMode == SnapFocusMode.AF) "已恢复中心连续对焦" else "已恢复中心测光 · MF",
                                appLanguage
                            )
                        )
                    },
                    onOpenDarkroom = {
                        if (cameraAspectRatioBeforeEditor == null) {
                            cameraAspectRatioBeforeEditor = params.aspectRatio
                        }
                        currentNegative?.let { neg ->
                            val aligned = params.aspectRatio.orientedForDimensions(neg.width, neg.height)
                            if (aligned != params.aspectRatio) {
                                params = params.copy(aspectRatio = aligned)
                            }
                        }
                        surfaceMode = AppSurfaceMode.DARKROOM
                    },
                    onOpenPrintRoom = {
                        if (cameraAspectRatioBeforeEditor == null) {
                            cameraAspectRatioBeforeEditor = params.aspectRatio
                        }
                        currentNegative?.let { neg ->
                            val aligned = params.aspectRatio.orientedForDimensions(neg.width, neg.height)
                            if (aligned != params.aspectRatio) {
                                params = params.copy(aspectRatio = aligned)
                            }
                        }
                        enteredPrintRoomFromDarkroom = false
                        surfaceMode = AppSurfaceMode.PRINT_ROOM
                    },
                    onSurfaceTextureReady = ::previewSurfaceReady,
                    onSurfaceTextureDestroyed = { destroyedSt ->
                        if (destroyedSt == null || cameraSurfaceTexture === destroyedSt) {
                            cameraController.stop()
                            cameraSurfaceTexture = null
                        }
                    },
                    onRendererCreated = { renderer ->
                        glRendererRef = renderer
                        syncDisplayRotationNow()
                    },
                    onGpuRendererDetected = { name ->
                        gpuRenderer = name
                        diagnostics.updateGpuRenderer(name)
                    }
                )
            }

            surfaceMode == AppSurfaceMode.DARKROOM -> SurfaceContent {
                DarkroomScreen(
                    currentNegative = currentNegative,
                    params = params,
                    selectedParameter = selectedDarkroomParam,
                    exportPreset = exportPreset,
                    dualCardExportEnabled = dualCardExportEnabled && hasProAccess,
                    memorySlots = memorySlots,
                    activeMemorySlot = activeMemorySlot,
                    isExposing = isExposing,
                    exportResult = exportResult,
                    statusBanner = statusBanner,
                    audio = audio,
                    onBackToCamera = {
                        cameraAspectRatioBeforeEditor?.let { saved ->
                            if (params.aspectRatio != saved) params = params.copy(aspectRatio = saved)
                            cameraAspectRatioBeforeEditor = null
                        }
                        surfaceMode = AppSurfaceMode.CAMERA
                    },
                    onSelectParameter = { param ->
                        selectedDarkroomParam = param
                    },
                    onParameterValueChange = { newVal ->
                        activeMemorySlot = null
                        params = params.withParameter(selectedDarkroomParam, newVal)
                    },
                    onSelectPaperTone = { tone ->
                        activeMemorySlot = null
                        params = params.copy(paperTone = tone)
                    },
                    onSelectAspectRatio = { ratio ->
                        val changed = params.aspectRatio != ratio
                        val imgAspect = currentNegative?.let {
                            it.width.toFloat() / it.height.coerceAtLeast(1).toFloat()
                        } ?: ratio.ratio
                        val bounds = com.plata.darkroom.model.EaselPanBounds.compute(
                            imageAspect = imgAspect,
                            viewAspect = ratio.ratio,
                            zoom = params.zoom
                        )
                        val (clampedX, clampedY) = bounds.clamp(params.panX, params.panY)
                        params = params.copy(
                            aspectRatio = ratio,
                            panX = clampedX,
                            panY = clampedY
                        )
                        if (changed && bounds.canPan) {
                            postBanner("${ratio.label} · ${PlataL10n.tr("可单指拖拽构图", appLanguage)}")
                        }
                    },
                    onTogglePaperBorder = {
                        val nextMat = params.effectiveMatStyle.next()
                        params = params.copy(
                            matStyle = nextMat,
                            paperBorder = (nextMat != PrintMatStyle.FULL_BLEED)
                        )
                        recipeRepo.setSavedPrintMatStyle(nextMat)
                        postBanner(PlataL10n.trf("装裱 · %@", appLanguage, PlataL10n.tr(nextMat.labelZh, appLanguage)))
                    },
                    onToggleZoneMap = {
                        val next = !params.showZoneMap
                        params = params.copy(showZoneMap = next)
                        postBanner(PlataL10n.tr(if (next) "亚当斯 Zone 0–X 六阶区域透视 · ON" else "区域透视 · OFF", appLanguage))
                    },
                    onCycleChemistryMode = {
                        activeMemorySlot = null
                        params = params.copy(chemistryMode = com.plata.darkroom.model.DarkroomChemistryMode.STANDARD)
                        postBanner(PlataL10n.tr(com.plata.darkroom.model.DarkroomChemistryMode.STANDARD.labelZh, appLanguage))
                    },
                    onCycleExportPreset = {
                        val next = exportPreset.next()
                        exportPreset = next
                        recipeRepo.setPrintExportPreset(next)
                        postBanner(PlataL10n.trf("冲印预设 · %@ (%@px Q%@)", appLanguage, PlataL10n.tr(next.labelZh, appLanguage), next.longEdge, next.jpegQuality))
                    },
                    onToggleDualCardExport = {
                        val freshPro = recipeRepo.isDarkroomProUnlocked(refreshEntitlementForAction())
                        if (!freshPro) {
                            audio.playFilterClick()
                            paywallContext = Ag47PaywallContext.RecipeCard
                        } else {
                            val next = !dualCardExportEnabled
                            dualCardExportEnabled = next
                            recipeRepo.setDualCardExportEnabled(next)
                            postBanner(PlataL10n.tr(if (next) "双图流已开启 · 冲印将附带离线暗房配方卡" else "纯单图模式 · 仅导出零水印洁净成片", appLanguage))
                        }
                    },
                    onOpenRecipeShareSheet = {
                        val freshLicensed = refreshEntitlementForAction()
                        if (!recipeRepo.canExportRecipeCard(freshLicensed)) {
                            audio.playFilterClick()
                            paywallContext = Ag47PaywallContext.RecipeCard
                        } else {
                            showRecipeShareSheet = true
                        }
                    },
                    onOpenFilmCatalog = {
                        catalogInitialFocus = CatalogInitialFocus.FILM
                        showFilmCatalog = true
                    },
                    onOpenFilterCatalog = {
                        catalogInitialFocus = CatalogInitialFocus.FILTER
                        showFilmCatalog = true
                    },
                    onSelectQuickRecipe = { chosen ->
                        selectedRecipe = chosen
                        recipeRepo.saveSelectedRecipeId(chosen.id)
                        val resolvedFilter = if (chosen.defaultFilter != OpticalColorFilter.OFF) {
                            chosen.defaultFilter
                        } else {
                            params.colorFilter
                        }
                        params = DarkroomParams.fromRecipe(
                            recipe = chosen,
                            activeFilter = resolvedFilter,
                            aspectRatio = params.aspectRatio,
                            paperBorder = params.paperBorder,
                            grainSeed = params.grainSeed,
                            maxAutoGain = maxAutoGain,
                            useSpectralLUT = spectralEngineEnabled
                        ).copy(
                            matStyle = params.effectiveMatStyle,
                            showHighlightZebra = params.showHighlightZebra
                        )
                        activeMemorySlot = null
                        activeToningCardId = null
                        diagnostics.log("Darkroom", "Quick-switched darkroom preset to ${chosen.name} (filter=${resolvedFilter.code})")
                        postBanner(PlataL10n.trf("已换卷重洗 · %@", appLanguage, chosen.name))
                    },
                    onResetToPureNegative = {
                        activeMemorySlot = null
                        val isPureNow = params.baseRecipeId == "neutral_ref"
                        if (isPureNow) {
                            val prev = savedLookBeforePure
                            if (prev != null) {
                                selectedRecipe = prev.first
                                params = prev.second.copy(
                                    aspectRatio = params.aspectRatio,
                                    matStyle = params.effectiveMatStyle,
                                    paperBorder = params.paperBorder,
                                    grainSeed = params.grainSeed,
                                    maxAutoGain = maxAutoGain
                                )
                                savedLookBeforePure = null
                                diagnostics.log("Darkroom", "Restored previous film/filter module from pure negative (${prev.first.name}, ${prev.second.colorFilter.code})")
                                postBanner(PlataL10n.trf("已恢复 · %@ (%@)", appLanguage, prev.first.name, prev.second.colorFilter.code))
                            } else {
                                params = DarkroomParams.fromRecipe(
                                    recipe = selectedRecipe,
                                    activeFilter = selectedRecipe.defaultFilter,
                                    aspectRatio = params.aspectRatio,
                                    paperBorder = params.paperBorder,
                                    grainSeed = params.grainSeed,
                                    maxAutoGain = maxAutoGain,
                                    useSpectralLUT = spectralEngineEnabled
                                ).copy(matStyle = params.effectiveMatStyle)
                                postBanner(PlataL10n.trf("已恢复 · %@ (%@)", appLanguage, selectedRecipe.name, selectedRecipe.defaultFilter.code))
                            }
                        } else {
                            savedLookBeforePure = selectedRecipe to params
                            params = DarkroomParams.NEUTRAL_DIGITAL_REFERENCE.copy(
                                aspectRatio = params.aspectRatio,
                                matStyle = params.effectiveMatStyle,
                                paperBorder = params.paperBorder,
                                grainSeed = params.grainSeed,
                                maxAutoGain = maxAutoGain
                            )
                            diagnostics.log("Darkroom", "Loaded pure neutral negative base")
                            postBanner(PlataL10n.tr("已切至纯净底片 · 再点一次恢复原滤镜胶卷", appLanguage))
                        }
                    },
                    onCycleColorFilter = {
                        val next = params.colorFilter.next()
                        activeMemorySlot = null
                        params = params.copy(colorFilter = next)
                        postBanner(PlataL10n.trf("滤色镜 · %@", appLanguage, PlataL10n.tr(next.labelZh, appLanguage)))
                    },
                    onQuickFixOpticalBlock = {
                        activeMemorySlot = null
                        params = params.copy(colorFilter = OpticalColorFilter.Y2)
                        postBanner(PlataL10n.tr("已切至 Y2 黄镜 · 适配正色乳剂", appLanguage))
                    },
                    onMemorySlotTap = { slotIdx ->
                        val saved = memorySlots[slotIdx]
                        if (saved != null) {
                            audio.playFilmLoad()
                            if (activeMemorySlot == null && savedFreeDarkroomSnapshot == null) {
                                savedFreeDarkroomSnapshot = selectedRecipe to params
                            }
                            recipes.firstOrNull { it.id == saved.recipeId }?.let { selectedRecipe = it }
                            params = saved.params.copy(
                                aspectRatio = params.aspectRatio,
                                matStyle = params.effectiveMatStyle,
                                paperBorder = params.paperBorder,
                                grainSeed = params.grainSeed,
                                zoom = params.zoom,
                                panX = params.panX,
                                panY = params.panY,
                                maxAutoGain = maxAutoGain,
                                useSpectralLUT = spectralEngineEnabled
                            )
                            activeMemorySlot = slotIdx
                            val stockTitle = resolveRecipeTitle(saved.recipeId, saved.recipeName)
                            val filterTitle = PlataL10n.tr(saved.params.colorFilter.labelZh, appLanguage)
                            diagnostics.log("Darkroom", "Recalled R$slotIdx (${saved.recipeName})")
                            postBanner("R$slotIdx · $stockTitle · $filterTitle · ${PlataL10n.tr("长按R设定", appLanguage)}")
                        } else {
                            audio.playFilmLoad()
                            memorySlots = recipeRepo.saveMemorySlot(slotIdx, params)
                            activeMemorySlot = slotIdx
                            val stockTitle = resolveRecipeTitle(params.baseRecipeId, params.baseRecipeName)
                            val filterTitle = PlataL10n.tr(params.colorFilter.labelZh, appLanguage)
                            diagnostics.log("Darkroom", "Saved R$slotIdx (${params.baseRecipeName})")
                            postBanner(PlataL10n.trf("已存入 R%@ · %@", appLanguage, slotIdx, "$stockTitle · $filterTitle"))
                        }
                    },
                    onMemorySlotOverwrite = { slotIdx ->
                        audio.playFilmLoad()
                        memorySlots = recipeRepo.saveMemorySlot(slotIdx, params)
                        activeMemorySlot = slotIdx
                        val stockTitle = resolveRecipeTitle(params.baseRecipeId, params.baseRecipeName)
                        val filterTitle = PlataL10n.tr(params.colorFilter.labelZh, appLanguage)
                        diagnostics.log("Darkroom", "Saved R$slotIdx (${params.baseRecipeName})")
                        postBanner(PlataL10n.trf("已存入 R%@ · %@", appLanguage, slotIdx, "$stockTitle · $filterTitle"))
                    },
                    onMemorySlotClear = { slotIdx ->
                        audio.playSwitchSnap()
                        memorySlots = recipeRepo.clearMemorySlot(slotIdx)
                        if (activeMemorySlot == slotIdx) activeMemorySlot = null
                        diagnostics.log("Darkroom", "Cleared R$slotIdx")
                        postBanner(PlataL10n.trf("已清空 R%@ 配方槽", appLanguage, slotIdx))
                    },
                    onCycleRecipeSlot = {
                        when (activeMemorySlot) {
                            null -> {
                                savedFreeDarkroomSnapshot = selectedRecipe to params
                                val saved = memorySlots[1]
                                if (saved != null) {
                                    audio.playFilmLoad()
                                    recipes.firstOrNull { it.id == saved.recipeId }?.let { selectedRecipe = it }
                                    params = saved.params.copy(
                                        aspectRatio = params.aspectRatio,
                                        matStyle = params.effectiveMatStyle,
                                        paperBorder = params.paperBorder,
                                        grainSeed = params.grainSeed,
                                        zoom = params.zoom,
                                        panX = params.panX,
                                        panY = params.panY,
                                        maxAutoGain = maxAutoGain,
                                        useSpectralLUT = spectralEngineEnabled
                                    )
                                    activeMemorySlot = 1
                                    val stockTitle = resolveRecipeTitle(saved.recipeId, saved.recipeName)
                                    val filterTitle = PlataL10n.tr(saved.params.colorFilter.labelZh, appLanguage)
                                    postBanner("R1 · $stockTitle · $filterTitle · ${PlataL10n.tr("长按R设定", appLanguage)}")
                                }
                            }
                            1 -> {
                                val saved = memorySlots[2]
                                if (saved != null) {
                                    audio.playFilmLoad()
                                    recipes.firstOrNull { it.id == saved.recipeId }?.let { selectedRecipe = it }
                                    params = saved.params.copy(
                                        aspectRatio = params.aspectRatio,
                                        matStyle = params.effectiveMatStyle,
                                        paperBorder = params.paperBorder,
                                        grainSeed = params.grainSeed,
                                        zoom = params.zoom,
                                        panX = params.panX,
                                        panY = params.panY,
                                        maxAutoGain = maxAutoGain,
                                        useSpectralLUT = spectralEngineEnabled
                                    )
                                    activeMemorySlot = 2
                                    val stockTitle = resolveRecipeTitle(saved.recipeId, saved.recipeName)
                                    val filterTitle = PlataL10n.tr(saved.params.colorFilter.labelZh, appLanguage)
                                    postBanner("R2 · $stockTitle · $filterTitle · ${PlataL10n.tr("长按R设定", appLanguage)}")
                                }
                            }
                            2 -> {
                                val saved = memorySlots[3]
                                if (saved != null) {
                                    audio.playFilmLoad()
                                    recipes.firstOrNull { it.id == saved.recipeId }?.let { selectedRecipe = it }
                                    params = saved.params.copy(
                                        aspectRatio = params.aspectRatio,
                                        matStyle = params.effectiveMatStyle,
                                        paperBorder = params.paperBorder,
                                        grainSeed = params.grainSeed,
                                        zoom = params.zoom,
                                        panX = params.panX,
                                        panY = params.panY,
                                        maxAutoGain = maxAutoGain,
                                        useSpectralLUT = spectralEngineEnabled
                                    )
                                    activeMemorySlot = 3
                                    val stockTitle = resolveRecipeTitle(saved.recipeId, saved.recipeName)
                                    val filterTitle = PlataL10n.tr(saved.params.colorFilter.labelZh, appLanguage)
                                    postBanner("R3 · $stockTitle · $filterTitle · ${PlataL10n.tr("长按R设定", appLanguage)}")
                                }
                            }
                            else -> {
                                audio.playSwitchSnap()
                                savedFreeDarkroomSnapshot?.let { (rec, savedP) ->
                                    selectedRecipe = rec
                                    params = savedP.copy(
                                        grainSeed = params.grainSeed,
                                        zoom = params.zoom,
                                        panX = params.panX,
                                        panY = params.panY,
                                        maxAutoGain = maxAutoGain,
                                        useSpectralLUT = spectralEngineEnabled
                                    )
                                }
                                savedFreeDarkroomSnapshot = null
                                activeMemorySlot = null
                                postBanner(PlataL10n.tr("自由修图 · R", appLanguage))
                            }
                        }
                    },
                    onResetRecipeFreeMode = {
                        audio.playSwitchSnap()
                        savedFreeDarkroomSnapshot?.let { (rec, savedP) ->
                            selectedRecipe = rec
                            params = savedP.copy(
                                grainSeed = params.grainSeed,
                                zoom = params.zoom,
                                panX = params.panX,
                                panY = params.panY,
                                maxAutoGain = maxAutoGain,
                                useSpectralLUT = spectralEngineEnabled
                            )
                        }
                        savedFreeDarkroomSnapshot = null
                        activeMemorySlot = null
                        postBanner(PlataL10n.tr("自由修图 · R", appLanguage))
                    },
                    onZoomPanChange = { z, px, py ->
                        params = params.copy(zoom = z, panX = px, panY = py)
                    },
                    onResetZoomPan = {
                        params = params.copy(zoom = 1.0f, panX = 0f, panY = 0f)
                        postBanner(PlataL10n.tr("已复位构图", appLanguage))
                    },
                    onPickFromGallery = {
                        if (isExposing || isPreparingShare || isBusyLoadingNegative) return@DarkroomScreen
                        galleryPickerLauncher.launch(
                            PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
                        )
                    },
                    onOriginalHoldChange = { hold ->
                        params = params.copy(showOriginal = hold)
                    },
                    onDodgeBurnChange = { prims, showMask ->
                        params = params.copy(
                            dodgeBurnPrimitives = prims,
                            showDodgeBurnMask = showMask
                        )
                    },
                    onSaveCustomRecipe = { customName ->
                        val freshLicensed = refreshEntitlementForAction()
                        if (!recipeRepo.canSaveCustomRecipe(freshLicensed)) {
                            audio.playFilterClick()
                            paywallContext = Ag47PaywallContext.CustomRecipe
                            return@DarkroomScreen
                        }
                        val saved = recipeRepo.saveCustomRecipe(customName, selectedRecipe.iso, params)
                        recipes = recipeRepo.loadAllRecipes()
                        pinnedToningCardSlots = recipeRepo.loadPinnedToningCardSlots()
                        activeToningCardId = saved.id
                        diagnostics.log("Darkroom", "Saved custom darkroom toning card ${saved.name}")
                        postBanner(PlataL10n.trf("已存入暗房调色卡「%@」", appLanguage, saved.displayNameZh))
                        reviewPrompter.recordCustomRecipeSavedAndMaybePrompt(
                            activityProvider = { activity },
                            isBusyProvider = { isReviewBusyProvider() }
                        )
                    },
                    onOpenPrintRoom = {
                        if (!hasOpenedPrintRoomOnce && recipeRepo.loadSavedPrintMatStyle() == null && params.effectiveMatStyle == PrintMatStyle.FULL_BLEED) {
                            hasOpenedPrintRoomOnce = true
                            params = params.copy(matStyle = PrintMatStyle.MUSEUM_MAT, paperBorder = true)
                        }
                        if (printCropTransform.aspect == com.plata.darkroom.model.PrintCropAspect.ORIGINAL &&
                            printCropTransform.normalizedQuarterTurns == 0 &&
                            !printCropTransform.isFlippedHorizontal &&
                            kotlin.math.abs(printCropTransform.straightenDegrees) < 0.05f
                        ) {
                            val imgAspect = currentNegative?.let {
                                it.width.toFloat() / it.height.coerceAtLeast(1).toFloat()
                            } ?: params.aspectRatio.ratio
                            val bounds = com.plata.darkroom.model.EaselPanBounds.compute(
                                imageAspect = imgAspect,
                                viewAspect = params.aspectRatio.ratio,
                                zoom = params.zoom
                            )
                            val (cpx, cpy) = bounds.toPrintCropPan(params.panX, params.panY, params.zoom)
                            printCropTransform = printCropTransform.copy(
                                cropZoom = params.zoom,
                                cropPanX = cpx,
                                cropPanY = cpy
                            )
                        }
                        exportResult = null
                        enteredPrintRoomFromDarkroom = true
                        surfaceMode = AppSurfaceMode.PRINT_ROOM
                    },
                    onDismissExportResult = { exportResult = null },
                    onShareExportResult = { result ->
                        sharePrint(result, "分享 Ag47 银盐冲印")
                    },
                    stockDisplayName = resolveRecipeTitle(params.baseRecipeId, params.baseRecipeName),
                    recipes = recipes,
                    activeNegativeIndex = activeNegativeIndex,
                    negativeCount = negativeFiles.size,
                    onStepNegative = { delta -> stepNegative(delta) },
                    hasProAccess = hasProAccess,
                    activeToningCardId = activeToningCardId,
                    pinnedToningCardSlots = pinnedToningCardSlots,
                    onApplyToningCard = { card ->
                        val cardParams = DarkroomParams.fromRecipe(
                            recipe = card,
                            activeFilter = card.defaultFilter,
                            aspectRatio = params.aspectRatio,
                            paperBorder = params.paperBorder,
                            grainSeed = params.grainSeed,
                            maxAutoGain = maxAutoGain,
                            useSpectralLUT = spectralEngineEnabled
                        ).copy(
                            matStyle = params.effectiveMatStyle,
                            zoom = params.zoom,
                            panX = params.panX,
                            panY = params.panY,
                            showHighlightZebra = params.showHighlightZebra
                        )
                        val inferredBaseId = PlataRecipePayload.inferBaseStockId(cardParams)
                        val physicalBase = recipes.firstOrNull { it.id == inferredBaseId && !it.isCustom } ?: selectedRecipe
                        selectedRecipe = physicalBase
                        recipeRepo.saveSelectedRecipeId(physicalBase.id)
                        params = cardParams.copy(
                            baseRecipeId = physicalBase.id,
                            baseRecipeName = physicalBase.name
                        )
                        activeMemorySlot = null
                        activeToningCardId = card.id
                        diagnostics.log("Darkroom", "Applied darkroom toning card ${card.displayNameZh}")
                        postBanner(PlataL10n.trf("已套用暗房调色卡 · %@", appLanguage, card.displayNameZh))
                    },
                    onDeleteCustomRecipe = { id ->
                        recipeRepo.deleteCustomRecipe(id)
                        recipes = recipeRepo.loadAllRecipes()
                        pinnedToningCardSlots = recipeRepo.loadPinnedToningCardSlots()
                        if (activeToningCardId == id) activeToningCardId = null
                    },
                    onToggleQuickPinToningCard = { cardId, preferredSlot ->
                        val (nextMap, assignedSlot) = recipeRepo.toggleQuickPin(cardId, preferredSlot)
                        pinnedToningCardSlots = nextMap
                        if (assignedSlot != null) {
                            val title = recipes.firstOrNull { it.id == cardId }?.displayNameZh ?: cardId
                            postBanner(PlataL10n.trf("已设为快捷位 R%d · %@", appLanguage, assignedSlot, title))
                        }
                    },
                    onPinToningCardToSlot = { cardId, slot ->
                        pinnedToningCardSlots = recipeRepo.pinToningCard(cardId, slot)
                        val title = recipes.firstOrNull { it.id == cardId }?.displayNameZh ?: cardId
                        postBanner(PlataL10n.trf("已设为快捷位 R%d · %@", appLanguage, slot, title))
                    },
                    onRenameCustomRecipe = { cardId, newName ->
                        val updated = recipeRepo.renameCustomRecipe(cardId, newName)
                        if (updated != null) {
                            recipes = recipeRepo.loadAllRecipes()
                            postBanner(PlataL10n.trf("已重命名为「%@」", appLanguage, updated.displayNameZh))
                        }
                    },
                    onResetDarkroomSliders = {
                        val physicalBase = recipes.firstOrNull { it.id == params.baseRecipeId && !it.isCustom } ?: selectedRecipe
                        params = DarkroomParams.fromRecipe(
                            recipe = physicalBase,
                            activeFilter = params.colorFilter,
                            aspectRatio = params.aspectRatio,
                            paperBorder = params.paperBorder,
                            grainSeed = params.grainSeed,
                            maxAutoGain = maxAutoGain,
                            useSpectralLUT = spectralEngineEnabled
                        ).copy(
                            matStyle = params.effectiveMatStyle,
                            zoom = params.zoom,
                            panX = params.panX,
                            panY = params.panY,
                            showHighlightZebra = params.showHighlightZebra
                        )
                        activeMemorySlot = null
                        activeToningCardId = null
                        postBanner(PlataL10n.trf("已复位暗房参数 · %@", appLanguage, physicalBase.name))
                    },
                    onOpenRecipeImportSheet = {
                        showRecipeImportSheet = true
                    },
                    onRequireCustomRecipePro = {
                        paywallContext = Ag47PaywallContext.CustomRecipe
                    }
                )
            }

            surfaceMode == AppSurfaceMode.PRINT_ROOM -> SurfaceContent {
                fun runUnifiedPrintExport(
                    trigger: com.plata.darkroom.model.PrintExportTriggerSource,
                    orientedSource: OrientedPrintSource<Bitmap>?
                ) {
                    val source = currentNegative ?: return
                    val cleanParams = params.copy(
                        chemistryMode = com.plata.darkroom.model.DarkroomChemistryMode.STANDARD,
                        dodgeBurnPrimitives = emptyList(),
                        showHighlightZebra = false,
                        showZoneMap = false,
                        showDodgeBurnMask = false,
                        zoom = 1.0f,
                        panX = 0f,
                        panY = 0f
                    )
                    val snapshotCrop = printCropTransform
                    val dateStamp = java.text.SimpleDateFormat("yyyy.MM.dd", java.util.Locale.US).format(java.util.Date())
                    val plaque = ExhibitionPlaqueSpec(
                        showFilmInfo = showFilmInfoOnPrint,
                        showTonalSwatches = showSwatchesOnPrint,
                        showBrandStamp = showBrandOnPrint,
                        artistNote = if (showArtistNoteOnPrint) artistExhibitionNote else "",
                        stockCode = cleanParams.baseRecipeName,
                        filterCode = cleanParams.colorFilter.code,
                        toningCode = cleanParams.paperTone.code,
                        paramsReadout = "",
                        dateStamp = dateStamp
                    )
                    val sharing = trigger == com.plata.darkroom.model.PrintExportTriggerSource.SHARE
                    val effectivePreset = exportPreset.resolvedForTrigger(trigger)
                    val autoCompressedShareOnly = sharing && exportPreset == com.plata.darkroom.model.PrintExportPreset.ARCHIVE_FULL
                    val shouldSaveToGallery = !autoCompressedShareOnly
                    val negIdentity = "$sourceID:${source.generationId}"
                    val activeStock = effectivePhysicalRecipe()
                    val effectivePlaqueDescriptor = when (cleanParams.effectiveMatStyle) {
                        PrintMatStyle.FULL_BLEED -> "none"
                        PrintMatStyle.FILM_STRIP -> "strip:${plaque.stockCode}"
                        else -> {
                            val dateKey = if (plaque.showFilmInfo) plaque.dateStamp else ""
                            "info=${plaque.showFilmInfo}|sw=${plaque.showTonalSwatches}|br=${plaque.showBrandStamp}|n=${plaque.trimmedNote}|s=${plaque.stockCode}|f=${plaque.filterCode}|t=${plaque.toningCode}|d=$dateKey"
                        }
                    }
                    val currentSignature = com.plata.darkroom.model.PrintExportSignatureBuilder.build(
                        negativeIdentity = negIdentity,
                        recipeId = activeStock.id,
                        filterCode = cleanParams.colorFilter.code,
                        aspectCode = cleanParams.aspectRatio.name,
                        presetCode = effectivePreset.name,
                        grainSeed = cleanParams.grainSeed,
                        maxAutoGain = maxAutoGain,
                        useSpectralLUT = spectralEngineEnabled,
                        paramsDescriptor = cleanParams.toString(),
                        cropDescriptor = snapshotCrop.toString(),
                        plaqueDescriptor = effectivePlaqueDescriptor
                    )

                    if (isExposing || isPreparingShare || isBusyLoadingNegative) return
                    val freshLicensed = refreshEntitlementForAction()
                    val freshPro = recipeRepo.isDarkroomProUnlocked(freshLicensed)
                    val freshLock = resolveLockedPrintContext(freshLicensed)
                    val fileValid: (com.plata.darkroom.gl.PrintExportResult) -> Boolean = {
                        File(File(context.cacheDir, "prints"), it.fileName).length() > 0L
                    }
                    val cached = if (autoCompressedShareOnly) {
                        printExportCache.reusableShareOnly(currentSignature, fileValid)
                    } else {
                        printExportCache.reusableForShare(currentSignature, fileValid)
                    }
                    val effectiveDualCard = dualCardExportEnabled && freshPro
                    val cardSignature = currentSignature + activeStock.displayNameZh
                    val retryCard = shouldSaveToGallery && effectiveDualCard && cached != null && savedRecipeCard != cardSignature &&
                        (sharing || pendingRecipeCard == currentSignature) && freshLock == null
                    if (sharing && !retryCard) {
                        if (cached != null) {
                            audio.playFilterClick()
                            diagnostics.log("PrintRoom", "Reused already-exposed print for share without duplicate expose/gallery write (${cached.fileName})")
                            sharePrint(cached, "分享 Ag47 银盐成片")
                            return
                        }
                    }

                    freshLock?.let { lockedCtx ->
                        audio.playFilterClick()
                        paywallContext = lockedCtx
                        return
                    }
                    audio.playDarkroomExpose()
                    isExposing = true
                    if (sharing) {
                        isPreparingShare = true
                    }
                    val snapshotDualCard = effectiveDualCard && shouldSaveToGallery
                    val snapshotPreset = effectivePreset
                    val snapshotRecipe = activeStock
                    val snapshotNegativeFile = displayedNegativeFile
                    val startedSourceId = sourceID
                    val startedBmp = source
                    scope.launch {
                        // Start rendering while the exposure feedback is visible.
                        val result = withContext(Dispatchers.IO) {
                            runCatching {
                                val fullResFromDisk = if (!retryCard && snapshotNegativeFile != null && snapshotNegativeFile.isFile) {
                                    negativeStorage.loadNegativeFileForExport(
                                        snapshotNegativeFile,
                                        maxEdge = snapshotPreset.longEdge
                                    )
                                } else {
                                    null
                                }
                                val exportInput = fullResFromDisk ?: source
                                val srcW = exportInput.width
                                val srcH = exportInput.height
                                val res = try {
                                    if (retryCard) checkNotNull(cached) else PlataOffscreenExporter.renderAndExportPrint(
                                        context = context,
                                        sourceBitmap = exportInput,
                                        params = cleanParams,
                                        exportPreset = snapshotPreset,
                                        plaque = plaque,
                                        cropTransform = snapshotCrop,
                                        orientedSource = if (fullResFromDisk != null) null else orientedSource,
                                        saveToGallery = shouldSaveToGallery,
                                        allowShareOnGalleryFailure = sharing,
                                        onFallbackDownscale = { edge ->
                                            diagnostics.log("Export", "PrintRoom OOM fallback downscale to ${edge}px", level = "WARN")
                                        }
                                    )
                                } finally {
                                    if (fullResFromDisk != null && fullResFromDisk !== source) fullResFromDisk.recycle()
                                }
                                val cardSavedOk = !snapshotDualCard || (res.galleryUri != null && runCatching {
                                    val payload = PlataRecipePayload.fromParams(
                                        name = snapshotRecipe.displayNameZh,
                                        baseStockId = if (snapshotRecipe.isCustom) "" else snapshotRecipe.id,
                                        params = cleanParams
                                    )
                                    val thumb = android.graphics.BitmapFactory.decodeFile(
                                        File(File(context.cacheDir, "prints"), res.fileName).absolutePath
                                    )
                                        ?: error("Cannot read exported print for recipe card")
                                    val card = try { DarkroomRecipeCardRenderer.renderCard(payload, thumb) }
                                               finally { thumb.recycle() }
                                    try {
                                        PlataOffscreenExporter.saveStandaloneBitmapToGallery(
                                            context, card, "Ag47_CARD_${snapshotRecipe.name}", saveToGallery = true
                                        )
                                    } finally { card.recycle() }
                                }.onFailure {
                                    diagnostics.log("Export", "Recipe card failed: ${it.message}", level = "ERROR")
                                }.isSuccess)
                                Triple(res, cardSavedOk, srcW to srcH)
                            }.getOrNull()
                        }
                        isExposing = false
                        if (sharing) {
                            isPreparingShare = false
                        }
                        if (result != null) {
                            val (printRes, cardOk, srcDims) = result
                            val didSavePrint = (printRes.galleryUri != null)
                            val stillSameNegative = (sourceID == startedSourceId &&
                                displayedNegativeFile == snapshotNegativeFile &&
                                currentNegative === startedBmp)
                            if (stillSameNegative) {
                                if (autoCompressedShareOnly && !didSavePrint) {
                                    printExportCache.recordShareOnly(currentSignature, printRes)
                                } else {
                                    printExportCache.recordExport(currentSignature, printRes, didSaveToGallery = didSavePrint)
                                }
                            }
                            diagnostics.recordExportTelemetry(
                                route = if (sharing) "PRINT_SHARE" else "PRINT_SAVE",
                                preset = snapshotPreset.name,
                                sourceWidth = srcDims.first,
                                sourceHeight = srcDims.second,
                                outputWidth = printRes.width,
                                outputHeight = printRes.height,
                                jpegQuality = snapshotPreset.jpegQuality,
                                aspect = snapshotCrop.aspect.name,
                                matStyle = cleanParams.effectiveMatStyle.name
                            )
                            val triggerLabel = if (sharing) "share" else "expose"
                            if (didSavePrint) {
                                if (!retryCard) {
                                    recipeRepo.consumeFreePrintIfNeeded(freshLicensed)
                                    proStateNonce += 1
                                }
                                audio.playDarkroomDone()
                                diagnostics.log("PrintRoom", "Exposed gallery print (trigger=$triggerLabel, preset=${snapshotPreset.name}, src=${srcDims.first}x${srcDims.second}, out=${printRes.width}x${printRes.height}, ${printRes.fileName}, mat=${cleanParams.effectiveMatStyle.name}, aspect=${snapshotCrop.aspect.code}, plaque=${plaque.hasAnyContent}, dualCard=$snapshotDualCard, cardOk=$cardOk)")
                                if (stillSameNegative) {
                                    pendingRecipeCard = currentSignature.takeIf { snapshotDualCard && !cardOk }
                                    savedRecipeCard = cardSignature.takeIf { snapshotDualCard && cardOk }
                                    exportResult = printRes
                                    when {
                                        snapshotDualCard && !cardOk -> {
                                            val message = PlataL10n.tr("主成片已存相册，但配方卡保存失败", appLanguage)
                                            if (sharing) pendingShareFailure = FeedbackOrigin.RECIPE to message
                                            else feedback.open(FeedbackOrigin.RECIPE, message)
                                        }
                                        snapshotDualCard -> postBanner(PlataL10n.tr("双图流已存相册（成片 + 配方卡）", appLanguage),
                                            tone = com.plata.darkroom.ui.print.PrintBannerTone.SUCCESS)
                                        else -> postBanner("${PlataL10n.tr("已冲印保存至相册", appLanguage)} · ${printRes.width}×${printRes.height}",
                                            tone = com.plata.darkroom.ui.print.PrintBannerTone.SUCCESS)
                                    }
                                }
                            } else if (autoCompressedShareOnly) {
                                diagnostics.log("PrintRoom", "Prepared social-optimized share print (${snapshotPreset.name}, ${printRes.width}x${printRes.height}, ${printRes.fileName})")
                            } else {
                                diagnostics.log("PrintRoom", "Share print local gallery save skipped; launching share sheet directly (${printRes.fileName})", level = "WARN")
                            }
                            if (sharing && stillSameNegative) {
                                if (!didSavePrint && !autoCompressedShareOnly) {
                                    pendingShareFailure = FeedbackOrigin.PHOTO to PlataL10n.tr("成片未写入相册", appLanguage)
                                }
                                pendingShareReviewSignature = currentSignature
                                sharePrint(printRes, "分享 Ag47 银盐成片")
                            } else if (didSavePrint && !sharing) {
                                reviewPrompter.recordPrintExportedAndMaybePrompt(
                                    dedupToken = "print-$currentSignature",
                                    activityProvider = { activity },
                                    isBusyProvider = { isReviewBusyProvider() }
                                )
                            }
                        } else {
                            if (trigger == com.plata.darkroom.model.PrintExportTriggerSource.SHARE) {
                                feedback.open(FeedbackOrigin.EXPORT, PlataL10n.tr("分享渲染失败，请重试", appLanguage))
                            } else {
                                diagnostics.log("PrintRoom", "Offscreen gallery print export failed", level = "ERROR")
                                feedback.open(FeedbackOrigin.EXPORT, PlataL10n.tr("离屏银盐冲印失败，请重试", appLanguage))
                            }
                        }
                    }
                }
                PrintRoomScreen(
                    currentNegative = currentNegative,
                    params = params,
                    exportPreset = exportPreset,
                    cropTransform = printCropTransform,
                    dualCardExportEnabled = dualCardExportEnabled && hasProAccess,
                    showFilmInfo = showFilmInfoOnPrint,
                    showTonalSwatches = showSwatchesOnPrint,
                    showBrandStamp = showBrandOnPrint,
                    hasProAccess = hasProAccess,
                    isMatStyleUnlocked = { style -> hasProAccess || recipeRepo.isMatStyleUnlocked(style) },
                    isPrintLocked = (resolveLockedPrintContext() != null),
                    lockedExportButtonLabel = resolveLockedPrintContext()?.let { ctx ->
                        when (ctx) {
                            is Ag47PaywallContext.ProFilm -> PlataL10n.trf("解锁 %@ 并导出", appLanguage, ctx.code)
                            is Ag47PaywallContext.ProFilter -> PlataL10n.trf("解锁 %@ 并导出", appLanguage, ctx.title)
                            is Ag47PaywallContext.ProMount -> PlataL10n.trf("解锁「%@」并导出", appLanguage, ctx.name)
                            Ag47PaywallContext.BrandStamp -> PlataL10n.tr("解锁隐藏落款并导出", appLanguage)
                            Ag47PaywallContext.RecipeCard -> PlataL10n.tr("解锁配方卡并导出", appLanguage)
                            Ag47PaywallContext.DarkroomPrints -> PlataL10n.tr("试印用完 · 解锁无限冲印", appLanguage)
                            else -> PlataL10n.tr("解锁 Ag47+ 并导出", appLanguage)
                        }
                    },
                    lockedEmulsionSummary = if (!hasProAccess) {
                        val activeStock = effectivePhysicalRecipe()
                        buildList {
                            if (!activeStock.isCustom && !recipeRepo.isStockUnlocked(activeStock.id)) {
                                add(activeStock.name)
                            }
                            if (!recipeRepo.isFilterUnlocked(params.colorFilter.code)) {
                                add(params.colorFilter.code)
                            }
                        }.takeIf { it.isNotEmpty() }?.joinToString(" · ")
                    } else null,
                    onSwitchToFreeEmulsion = {
                        val freeStock = recipes.firstOrNull { it.id == "street_400" }
                            ?: recipes.firstOrNull { recipeRepo.isStockUnlocked(it.id) }
                            ?: selectedRecipe
                        selectedRecipe = freeStock
                        recipeRepo.saveSelectedRecipeId(freeStock.id)
                        activeMemorySlot = null
                        activeToningCardId = null
                        val nextFilter = if (recipeRepo.isFilterUnlocked(params.colorFilter.code)) params.colorFilter else OpticalColorFilter.OFF
                        params = DarkroomParams.fromRecipe(
                            recipe = freeStock,
                            activeFilter = nextFilter,
                            aspectRatio = params.aspectRatio,
                            paperBorder = params.paperBorder,
                            grainSeed = params.grainSeed,
                            maxAutoGain = maxAutoGain,
                            useSpectralLUT = spectralEngineEnabled
                        ).copy(
                            matStyle = params.effectiveMatStyle,
                            showHighlightZebra = params.showHighlightZebra
                        )
                        if (freeStock.id == "street_400" && nextFilter == OpticalColorFilter.OFF) {
                            postBanner(PlataL10n.tr("已切换至免费胶卷 STREET 400 · 无滤镜", appLanguage))
                        } else {
                            postBanner(PlataL10n.trf("已换卷重洗 · %@", appLanguage, "${freeStock.name} · ${if (nextFilter == OpticalColorFilter.OFF) "UV" else nextFilter.code}"))
                        }
                    },
                    artistNote = artistExhibitionNote,
                    showArtistNote = showArtistNoteOnPrint,
                    isExposing = isExposing,
                    isPreparingShare = isPreparingShare,
                    exportResult = exportResult,
                    statusBanner = statusBanner,
                    statusBannerTone = statusBannerTone,
                    audio = audio,
                    activeNegativeIndex = activeNegativeIndex,
                    negativeCount = negativeFiles.size,
                    isCurrentNegativeStarred = remember(displayedNegativeFile, starredNegativeNames) {
                        val target = displayedNegativeFile
                        target != null && target.name in starredNegativeNames
                    },
                    canToggleStarNegative = remember(displayedNegativeFile, isExposing, isPreparingShare, isBusyLoadingNegative) {
                        !isExposing && !isPreparingShare && !isBusyLoadingNegative && run {
                            val target = displayedNegativeFile
                            target != null && negativeStorage.isManagedNegativeFile(target)
                        }
                    },
                    canDeleteNegative = remember(displayedNegativeFile, isExposing, isPreparingShare, isBusyLoadingNegative) {
                        !isExposing && !isPreparingShare && !isBusyLoadingNegative && run {
                            val target = displayedNegativeFile
                            target != null && negativeStorage.isManagedNegativeFile(target)
                        }
                    },
                    currentNegativeIdentity = displayedNegativeFile?.absolutePath,
                    isBusyLoadingNegative = isBusyLoadingNegative,
                    preferBackToDarkroom = enteredPrintRoomFromDarkroom,
                    onStepNegative = { delta -> stepNegative(delta) },
                    onToggleStarNegative = { toggleCurrentNegativeStar() },
                    onDeleteCurrentNegative = { expectedPath -> deleteCurrentNegative(expectedPath) },
                    onPickFromGallery = {
                        if (isExposing || isPreparingShare || isBusyLoadingNegative) return@PrintRoomScreen
                        galleryPickerLauncher.launch(
                            PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
                        )
                    },
                    onSelectMatStyle = { style ->
                        params = params.copy(
                            matStyle = style,
                            paperBorder = (style != PrintMatStyle.FULL_BLEED)
                        )
                        recipeRepo.setSavedPrintMatStyle(style)
                    },
                    onCropTransformChange = { nextCrop -> printCropTransform = nextCrop },
                    onToggleFilmAndSwatches = { enabled ->
                        showFilmInfoOnPrint = enabled
                        showSwatchesOnPrint = enabled
                        recipeRepo.setPrintShowFilmInfoEnabled(enabled)
                        recipeRepo.setPrintShowSwatchesEnabled(enabled)
                    },
                    onToggleBrandStamp = {
                        val next = !showBrandOnPrint
                        if (!next && !recipeRepo.canHideBrandStamp(refreshEntitlementForAction())) {
                            audio.playFilterClick()
                            paywallContext = Ag47PaywallContext.BrandStamp
                            return@PrintRoomScreen
                        }
                        showBrandOnPrint = next
                        recipeRepo.setPrintShowBrandStampEnabled(next)
                    },
                    onToggleArtistNote = { visible ->
                        if (visible && !recipeRepo.canHideBrandStamp(refreshEntitlementForAction())) {
                            audio.playFilterClick()
                            paywallContext = Ag47PaywallContext.BrandStamp
                            return@PrintRoomScreen false
                        }
                        showArtistNoteOnPrint = visible
                        recipeRepo.setPrintArtistNoteVisible(visible)
                        true
                    },
                    onArtistNoteChange = {
                        artistExhibitionNote = it
                        recipeRepo.setPrintArtistNote(it)
                        if (it.trim().isNotEmpty() && !showArtistNoteOnPrint &&
                            recipeRepo.canHideBrandStamp(refreshEntitlementForAction())
                        ) {
                            showArtistNoteOnPrint = true
                            recipeRepo.setPrintArtistNoteVisible(true)
                        }
                    },
                    onSelectExportPreset = { preset ->
                        exportPreset = preset
                        recipeRepo.setPrintExportPreset(preset)
                    },
                    onToggleDualCardExport = {
                        val freshPro = recipeRepo.isDarkroomProUnlocked(refreshEntitlementForAction())
                        if (!freshPro) {
                            audio.playFilterClick()
                            paywallContext = Ag47PaywallContext.RecipeCard
                        } else {
                            val next = !dualCardExportEnabled
                            dualCardExportEnabled = next
                            recipeRepo.setDualCardExportEnabled(next)
                        }
                    },
                    onExposePrint = {
                        runUnifiedPrintExport(com.plata.darkroom.model.PrintExportTriggerSource.EXPOSE_SAVE, it)
                    },
                    onShareCurrentPrint = {
                        runUnifiedPrintExport(com.plata.darkroom.model.PrintExportTriggerSource.SHARE, it)
                    },
                    onBackToDarkroom = {
                        if (printCropTransform.aspect == com.plata.darkroom.model.PrintCropAspect.ORIGINAL &&
                            printCropTransform.normalizedQuarterTurns == 0 &&
                            !printCropTransform.isFlippedHorizontal &&
                            kotlin.math.abs(printCropTransform.straightenDegrees) < 0.05f
                        ) {
                            val nextZoom = printCropTransform.cropZoom.coerceIn(1.0f, 3.0f)
                            val imgAspect = currentNegative?.let {
                                it.width.toFloat() / it.height.coerceAtLeast(1).toFloat()
                            } ?: params.aspectRatio.ratio
                            val bounds = com.plata.darkroom.model.EaselPanBounds.compute(
                                imageAspect = imgAspect,
                                viewAspect = params.aspectRatio.ratio,
                                zoom = nextZoom
                            )
                            val (px, py) = bounds.fromPrintCropPan(
                                printCropTransform.cropPanX,
                                printCropTransform.cropPanY,
                                nextZoom
                            )
                            params = params.copy(zoom = nextZoom, panX = px, panY = py)
                        }
                        enteredPrintRoomFromDarkroom = false
                        surfaceMode = AppSurfaceMode.DARKROOM
                    },
                    onBackToCamera = {
                        enteredPrintRoomFromDarkroom = false
                        cameraAspectRatioBeforeEditor?.let { saved ->
                            if (params.aspectRatio != saved) params = params.copy(aspectRatio = saved)
                            cameraAspectRatioBeforeEditor = null
                        }
                        surfaceMode = AppSurfaceMode.CAMERA
                    }
                )
            }
        }
    }
    }
}


// Non-inline on purpose. Each screen gets its own restart scope and generated
// method, without adding a layout node or changing the lifetime of its state.
@Composable
private fun SurfaceContent(content: @Composable () -> Unit) {
    content()
}

@Composable
private fun DiagnosticsQuickSnapHost(
    currentMode: Boolean,
    language: com.plata.darkroom.model.AppLanguage,
    onSelect: (Boolean) -> Unit,
    diagnostics: @Composable () -> Unit
) {
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f)) { diagnostics() }
        QuickSnapModeSettings(currentMode, language, onSelect)
    }
}

@Composable
private fun QuickSnapModeSettings(
    quickSnapSelected: Boolean,
    language: com.plata.darkroom.model.AppLanguage,
    onSelect: (Boolean) -> Unit
) {
    Column(
        Modifier
            .fillMaxWidth()
            .background(Color(0xFF14161A))
            .navigationBarsPadding()
    ) {
        Box(
            Modifier
                .fillMaxWidth()
                .height(1.dp)
                .background(Color(0xFF2A2D35))
        )
        Row(
            Modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween
        ) {
            Text(
                PlataL10n.tr("拍摄模式", language),
                color = Color(0xFFDCE0E6),
                fontSize = 14.sp,
                fontWeight = FontWeight.SemiBold
            )
            Row(
                Modifier
                    .background(Color(0xFF0A0B0E), RoundedCornerShape(9.dp))
                    .border(1.dp, Color(0xFF2A2D35), RoundedCornerShape(9.dp))
                    .padding(3.dp),
                horizontalArrangement = Arrangement.spacedBy(3.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                listOf(false, true).forEach { quick ->
                    val selected = quickSnapSelected == quick
                    Row(
                        Modifier
                            .heightIn(min = 36.dp)
                            .clip(RoundedCornerShape(6.5.dp))
                            .background(if (selected) Color(0xFF282B33) else Color.Transparent)
                            .then(
                                if (selected) {
                                    Modifier.border(
                                        1.dp,
                                        if (quick) Color(0x99C8232C) else Color(0x33FFFFFF),
                                        RoundedCornerShape(6.5.dp)
                                    )
                                } else Modifier
                            )
                            .selectable(selected = selected, role = Role.RadioButton) { onSelect(quick) }
                            .padding(horizontal = 14.dp, vertical = 7.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        if (selected && quick) {
                            Box(
                                Modifier
                                    .size(5.dp)
                                    .clip(androidx.compose.foundation.shape.CircleShape)
                                    .background(Color(0xFFC8232C))
                            )
                        }
                        Text(
                            PlataL10n.tr(if (quick) "快拍模式" else "标准模式", language),
                            color = if (selected) Color(0xFFF2F4F8) else Color(0xFF8C929D),
                            fontSize = 12.5.sp,
                            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium
                        )
                    }
                }
            }
        }
    }
}
