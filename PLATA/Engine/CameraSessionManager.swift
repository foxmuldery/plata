import AVFoundation
import CoreImage
import Foundation
import UIKit

/// Captured full-resolution negative paired with optional untouched DNG bytes when RAW/ProRAW was used.
struct CapturedNegativeBundle: @unchecked Sendable {
    let negativeImage: UIImage
    let rawDNGData: Data?
    let cameraJPEG: CameraJPEGVaultPayload?
    let usedRawPipeline: Bool
    let pipelineTag: String
    let fallbackReason: String?

    init(
        negativeImage: UIImage,
        rawDNGData: Data?,
        usedRawPipeline: Bool,
        pipelineTag: String,
        fallbackReason: String? = nil,
        cameraJPEG: CameraJPEGVaultPayload? = nil
    ) {
        self.negativeImage = negativeImage
        self.rawDNGData = rawDNGData
        self.cameraJPEG = usedRawPipeline || rawDNGData != nil ? nil : cameraJPEG
        self.usedRawPipeline = usedRawPipeline
        self.pipelineTag = pipelineTag
        self.fallbackReason = fallbackReason
    }
}

/// Hardware flash control mode for monochrome still capture.
enum CameraFlashMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "AUTO"
    case on   = "ON"
    case off  = "OFF"

    var id: String { rawValue }

    var shortLabel: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .auto: return PlataL10n.translate("自动")
        case .on:   return PlataL10n.translate("开启")
        case .off:  return PlataL10n.translate("已关闭")
        }
    }

    var sfSymbolName: String {
        switch self {
        case .auto: return "bolt.badge.automatic.fill"
        case .on:   return "bolt.fill"
        case .off:  return "bolt.slash.fill"
        }
    }

    func next() -> CameraFlashMode {
        switch self {
        case .auto: return .on
        case .on:   return .off
        case .off:  return .auto
        }
    }

    var avFlashMode: AVCaptureDevice.FlashMode {
        switch self {
        case .auto: return .auto
        case .on:   return .on
        case .off:  return .off
        }
    }
}

/// Fast-boot AVFoundation monochrome camera pipeline.
/// Streams live BGRA frames directly into Metal via LiveFrameBridge (zero SwiftUI body churn per frame),
/// and captures full-resolution color negatives while rendering monochrome prints.
@MainActor
final class CameraSessionManager: NSObject, ObservableObject {
    private static let flashModeDefaultsKey = "plata_flash_mode_v1"

    let frameBridge = LiveFrameBridge()

    @Published var isAuthorized: Bool = false
    @Published var authorizationDenied: Bool = false
    @Published var isUsingSimulatorFallback: Bool = false
    @Published var currentISO: Int = 400
    @Published private(set) var opticalMeterEV100: Double?
    @Published var shutterLabel: String = "1/500s"
    @Published var currentExposureSeconds: Double = 1.0 / 500.0
    @Published var evBias: Float = 0.0
    @Published var isAELocked: Bool = false
    @Published var systemEnforcesShutterSound: Bool = false
    @Published var snapFocusMode: SnapFocusMode = .af
    @Published var isBayerRAWSupported: Bool = false
    @Published var isProRAWSupported: Bool = false
    @Published var activePipelineLabel: String = HardwarePipelineTier.current == .highSpeedOptical ? "OPTICAL" : "SMART"
    @Published var isCameraControlsFullscreen: Bool = false
    @Published var shutterSpeedMode: ShutterSpeedMode = .auto
    @Published var isVirtualNDActive: Bool = false
    @Published var nativeFocalStops: [AdaptiveFocalStop] = [
        AdaptiveFocalStop(id: "native_13", mm: 13, zoomFactor: 1.0, lensTag: "0.5×", isNativeOptical: true),
        AdaptiveFocalStop(id: "native_24", mm: 24, zoomFactor: 2.0, lensTag: "1×", isNativeOptical: true),
        AdaptiveFocalStop(id: "native_77", mm: 77, zoomFactor: 6.4, lensTag: "3×", isNativeOptical: true)
    ]
    @Published var classicFocalStops: [AdaptiveFocalStop] = [
        AdaptiveFocalStop(id: "classic_13", mm: 13, zoomFactor: 1.0, lensTag: "0.5×", isNativeOptical: true),
        AdaptiveFocalStop(id: "classic_24", mm: 24, zoomFactor: 2.0, lensTag: "1×", isNativeOptical: true),
        AdaptiveFocalStop(id: "classic_28", mm: 28, zoomFactor: 2.33, lensTag: "1.2×", isNativeOptical: false),
        AdaptiveFocalStop(id: "classic_35", mm: 35, zoomFactor: 2.92, lensTag: "1.5×", isNativeOptical: false),
        AdaptiveFocalStop(id: "classic_50", mm: 50, zoomFactor: 4.17, lensTag: "2×", isNativeOptical: false)
    ]
    @Published var activeFocalStop: AdaptiveFocalStop = AdaptiveFocalStop(
        id: "classic_28", mm: 28, zoomFactor: 2.33, lensTag: "1.2×", isNativeOptical: false
    )
    @Published var detectedLensSummary: String = "13mm · 24mm · 77mm"
    @Published var isFrontCamera: Bool = false
    let hardwareTier: HardwarePipelineTier = HardwarePipelineTier.current
    /// Invoked on MainActor when the iPhone 16+ hardware Camera Control dial picks a built-in film stock index (0..5).
    var onHardwareFilmIndexSelected: ((Int) -> Void)?
    @Published var flashMode: CameraFlashMode = .auto {
        didSet {
            guard flashMode != oldValue else { return }
            UserDefaults.standard.set(flashMode.rawValue, forKey: Self.flashModeDefaultsKey)
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .info,
                "Flash mode changed: \(oldValue.rawValue) -> \(flashMode.rawValue)"
            )
        }
    }
    @Published var isFlashSupported: Bool = true

    private struct PendingPhotoCapture {
        let isRaw: Bool
        let isProRaw: Bool
        let iso: Int
        let pipelineTag: String
        let fallbackReason: String?
        let continuation: CheckedContinuation<CapturedNegativeBundle?, Never>
    }

    private nonisolated(unsafe) let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.plata.camera.session")
    private let framesQueue = DispatchQueue(label: "com.plata.camera.frames")
    private let rawDecodeQueue = DispatchQueue(label: "com.plata.camera.rawdecode", qos: .userInitiated)
    private nonisolated(unsafe) let videoOutput = AVCaptureVideoDataOutput()
    private nonisolated(unsafe) let photoOutput = AVCapturePhotoOutput()
    private nonisolated(unsafe) var videoDevice: AVCaptureDevice?
    private nonisolated(unsafe) var isConfigured: Bool = false
    /// Explicit session intent tracked strictly on `sessionQueue` so interruptions/foregrounding
    /// never restart the camera after the user paused or entered Darkroom/Print Room.
    private nonisolated(unsafe) var desiredRunning: Bool = false
    private nonisolated(unsafe) var isFrontCameraUnsafe: Bool = false
    private nonisolated(unsafe) var activeInterfaceOrientation: UIInterfaceOrientation = .portrait
    private nonisolated(unsafe) var activeRotationAngle: CGFloat = 90
    private nonisolated(unsafe) var lastTelemetryTimestamp: CFTimeInterval = 0
    private nonisolated(unsafe) var lastTvMeterTimestamp: CFTimeInterval = 0
    private nonisolated(unsafe) var activeShutterModeUnsafe: ShutterSpeedMode = .auto
    private nonisolated(unsafe) var targetEVBiasUnsafe: Float = 0.0
    private nonisolated(unsafe) var needsVirtualNDUnsafe: Bool = false
    /// Latched on `sessionQueue` if hardware custom exposure throws an Objective-C `NSException`
    /// on the current `AVCaptureDevice` (e.g. virtual multi-cam / variable-aperture constraint).
    /// Reset when switching rear/front camera devices.
    private nonisolated(unsafe) var hardwareCustomExposureBlockedUnsafe: Bool = false
    /// True when iOS 27+ native hardware Shutter Priority (`autoLensAperture` + locked `duration` + `autoISO`)
    /// is actively managing ISO/aperture and hardware `exposureTargetBias` directly.
    private nonisolated(unsafe) var nativeShutterPriorityActiveUnsafe: Bool = false
    private nonisolated(unsafe) var lastCaptureTriggerTime: CFTimeInterval = 0
    private nonisolated(unsafe) var lastMemoryWarningTime: CFTimeInterval = 0
    private let vndLock = NSLock()
    private nonisolated(unsafe) var vndCollectingFrames: Bool = false
    private nonisolated(unsafe) var vndTargetCount: Int = 0
    private nonisolated(unsafe) var vndCollectedImages: [CIImage] = []
    private nonisolated(unsafe) var vndContinuation: CheckedContinuation<UIImage?, Never>?
    private let pendingLock = NSLock()
    private nonisolated(unsafe) var pendingCaptures: [Int64: PendingPhotoCapture] = [:]
    private nonisolated(unsafe) var decoding: Set<Int64> = []

    nonisolated private func finishPhoto(_ id: Int64, _ value: CapturedNegativeBundle?, waitingOnly: Bool = false) {
        let item = pendingLock.withLock { () -> PendingPhotoCapture? in
            if waitingOnly && decoding.contains(id) { return nil }
            decoding.remove(id)
            return pendingCaptures.removeValue(forKey: id)
        }
        item?.continuation.resume(returning: value)
    }

    private let rawDecodeContext: CIContext = {
        let isHighRAM = ProcessInfo.processInfo.physicalMemory > 5_000_000_000
        return CIContext(options: [
            .workingFormat: isHighRAM ? CIFormat.RGBAh : CIFormat.RGBA8,
            .useSoftwareRenderer: false,
            .cacheIntermediates: false
        ])
    }()

    override init() {
        if let savedRaw = UserDefaults.standard.string(forKey: Self.flashModeDefaultsKey),
           let savedMode = CameraFlashMode(rawValue: savedRaw) {
            self.flashMode = savedMode
        }
        super.init()
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.lastMemoryWarningTime = CFAbsoluteTimeGetCurrent()
            self?.rawDecodeContext.clearCaches()
        }
        NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification,
            object: session,
            queue: nil
        ) { [weak self] note in
            let errDesc = (note.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.localizedDescription ?? "unknown"
            LaunchDiagnosticsLogger.shared.log(category: "Camera", level: .warning, "AVCaptureSession runtime error: \(errDesc) — auto-recovering")
            self?.sessionQueue.async { [weak self] in
                guard let self, self.isConfigured, self.desiredRunning else { return }
                if !self.session.isRunning {
                    self.session.startRunning()
                }
            }
        }
        NotificationCenter.default.addObserver(
            forName: AVCaptureSession.interruptionEndedNotification,
            object: session,
            queue: nil
        ) { [weak self] _ in
            LaunchDiagnosticsLogger.shared.log(category: "Camera", level: .info, "AVCaptureSession interruption ended — checking desiredRunning")
            self?.sessionQueue.async { [weak self] in
                guard let self, self.isConfigured, self.desiredRunning else { return }
                if !self.session.isRunning {
                    self.session.startRunning()
                }
            }
        }
    }

    func activeFocalStops(for mode: FocalLengthMode) -> [AdaptiveFocalStop] {
        if isFrontCamera {
            return [AdaptiveFocalStop(id: "front_24", mm: 24, zoomFactor: 1.0, lensTag: "1×", isNativeOptical: true)]
        }
        // v2.9.0: Default unified classic focal range with native optical crimson dots.
        let list = classicFocalStops.isEmpty ? nativeFocalStops : classicFocalStops
        return list.isEmpty ? [activeFocalStop] : list
    }

    func selectFocalStopClosest(to mm: Int) {
        let candidates = activeFocalStops(for: .classic)
        if let closest = candidates.min(by: { abs($0.mm - mm) < abs($1.mm - mm) }) {
            setAdaptiveFocalStop(closest)
        }
    }

    private var savedRearFocalStopBeforeFront: AdaptiveFocalStop? = nil

    /// Switches seamlessly between Rear multi-cam and Front selfie camera with proper mirror preview & upright capture.
    func toggleCameraPosition(completion: (@MainActor @Sendable () -> Void)? = nil) {
        let targetFront = !isFrontCamera
        if targetFront && activeFocalStop.id != "front_24" {
            savedRearFocalStopBeforeFront = activeFocalStop
        }
        let preservedRearStop = savedRearFocalStopBeforeFront
        isFrontCamera = targetFront
        isFrontCameraUnsafe = targetFront
        isAELocked = false
        LaunchDiagnosticsLogger.shared.log(category: "Camera", "Camera lens switched -> \(targetFront ? "FRONT (Selfie)" : "BACK")")

        #if targetEnvironment(simulator)
        if targetFront {
            isFlashSupported = false
            activeFocalStop = AdaptiveFocalStop(id: "front_24", mm: 24, zoomFactor: 1.0, lensTag: "1×", isNativeOptical: true)
        } else {
            isFlashSupported = true
            let restored = preservedRearStop.flatMap { saved in
                classicFocalStops.first(where: { $0.id == saved.id })
                    ?? nativeFocalStops.first(where: { $0.id == saved.id })
                    ?? classicFocalStops.first(where: { $0.mm == saved.mm })
            }
            activeFocalStop = restored ?? classicFocalStops.first(where: { $0.mm == 28 }) ?? classicFocalStops.first ?? activeFocalStop
            savedRearFocalStopBeforeFront = nil
        }
        completion?()
        return
        #else
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let captureSession = self.session
            let vOut = self.videoOutput
            let pOut = self.photoOutput

            let newDevice: AVCaptureDevice?
            if targetFront {
                // Prefer standard 2D wide front camera FIRST (avoids TrueDepth IR dot-projector stall/freeze on A12/XS Max!)
                let frontTypes: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera, .builtInTrueDepthCamera]
                newDevice = frontTypes.compactMap { AVCaptureDevice.default($0, for: .video, position: .front) }.first
            } else {
                let backTypes: [AVCaptureDevice.DeviceType] = [
                    .builtInTripleCamera,
                    .builtInDualWideCamera,
                    .builtInDualCamera,
                    .builtInWideAngleCamera
                ]
                newDevice = backTypes.compactMap { AVCaptureDevice.default($0, for: .video, position: .back) }.first
            }

            guard let device = newDevice,
                  let newInput = try? AVCaptureDeviceInput(device: device) else {
                LaunchDiagnosticsLogger.shared.log(category: "Camera", level: .warning, "Unable to open \(targetFront ? "front" : "back") camera device")
                Task { @MainActor [weak self] in
                    self?.isFrontCamera = !targetFront
                    self?.isFrontCameraUnsafe = !targetFront
                    completion?()
                }
                return
            }

            let previousInputs = captureSession.inputs
            captureSession.beginConfiguration()
            if captureSession.canSetSessionPreset(.photo) {
                captureSession.sessionPreset = .photo
            }
            for existing in previousInputs {
                captureSession.removeInput(existing)
            }
            if captureSession.canAddInput(newInput) {
                captureSession.addInput(newInput)
                self.videoDevice = device
            } else {
                // Roll back cleanly so session NEVER ends up with zero inputs (frozen preview!)
                for prev in previousInputs where captureSession.canAddInput(prev) {
                    captureSession.addInput(prev)
                }
                captureSession.commitConfiguration()
                LaunchDiagnosticsLogger.shared.log(category: "Camera", level: .warning, "canAddInput failed for \(targetFront ? "front" : "back") — rolled back to previous camera")
                Task { @MainActor [weak self] in
                    self?.isFrontCamera = !targetFront
                    self?.isFrontCameraUnsafe = !targetFront
                    completion?()
                }
                return
            }

            let angle = Self.videoRotationAngle(for: self.activeInterfaceOrientation, isFrontCamera: targetFront)
            self.activeRotationAngle = angle
            if let vConn = vOut.connection(with: .video) {
                vConn.isEnabled = true
                if vConn.isVideoRotationAngleSupported(angle) {
                    vConn.videoRotationAngle = angle
                }
                if vConn.isVideoMirroringSupported {
                    vConn.automaticallyAdjustsVideoMirroring = false
                    vConn.isVideoMirrored = targetFront
                }
            }
            if let pConn = pOut.connection(with: .video) {
                pConn.isEnabled = true
                if pConn.isVideoRotationAngleSupported(angle) {
                    pConn.videoRotationAngle = angle
                }
                if pConn.isVideoMirroringSupported {
                    pConn.automaticallyAdjustsVideoMirroring = false
                    pConn.isVideoMirrored = false
                }
            }
            captureSession.commitConfiguration()

            // Crucial: guarantee live frame delivery resumes if iOS paused/interrupted session during backgrounding or rapid flip!
            if !captureSession.isRunning {
                captureSession.startRunning()
                LaunchDiagnosticsLogger.shared.log(category: "Camera", level: .info, "AVCaptureSession restarted after lens switch -> \(targetFront ? "FRONT" : "BACK")")
            }

            let supportedFlashModes = pOut.supportedFlashModes
            let flashAvailable = device.hasFlash && (supportedFlashModes.contains(.on) || supportedFlashModes.contains(.auto))

            if targetFront {
                let frontStop = AdaptiveFocalStop(id: "front_24", mm: 24, zoomFactor: 1.0, lensTag: "1×", isNativeOptical: true)
                self.activeShutterModeUnsafe = .auto
                self.needsVirtualNDUnsafe = false
                self.hardwareCustomExposureBlockedUnsafe = false
                self.nativeShutterPriorityActiveUnsafe = false
                Self.withLockedDevice(device, actionLabel: "front lens switch") { dev in
                    dev.videoZoomFactor = dev.minAvailableVideoZoomFactor
                    Self.applySafeExposureMode(device: dev, mode: .continuousAutoExposure)
                    Self.applySafeExposureTargetBias(device: dev, bias: self.targetEVBiasUnsafe)
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isFlashSupported = flashAvailable
                    self.activeFocalStop = frontStop
                    self.shutterSpeedMode = .auto
                    self.isVirtualNDActive = false
                    completion?()
                }
            } else {
                let (builtNative, builtClassic, wideZoomFactor, lensSummary) = Self.buildAdaptiveFocalStops(for: device)
                let fallbackInitial = builtClassic.first(where: { $0.mm == 28 })
                    ?? builtClassic.first(where: { $0.mm == 26 })
                    ?? builtClassic.first(where: { $0.mm == 24 })
                    ?? builtNative.first
                    ?? AdaptiveFocalStop(id: "native_26", mm: 26, zoomFactor: 1.0, lensTag: "1×", isNativeOptical: true)
                let restoredStop = preservedRearStop.flatMap { saved in
                    builtClassic.first(where: { $0.id == saved.id })
                        ?? builtNative.first(where: { $0.id == saved.id })
                        ?? builtClassic.first(where: { $0.mm == saved.mm })
                        ?? builtNative.first(where: { $0.mm == saved.mm })
                }
                let targetStop = restoredStop ?? fallbackInitial
                let desiredZoom = restoredStop?.zoomFactor ?? wideZoomFactor
                self.hardwareCustomExposureBlockedUnsafe = false
                self.nativeShutterPriorityActiveUnsafe = false
                Self.withLockedDevice(device, actionLabel: "back lens switch") { dev in
                    let initZoom = min(max(desiredZoom, dev.minAvailableVideoZoomFactor), min(dev.maxAvailableVideoZoomFactor, 12.0))
                    dev.videoZoomFactor = initZoom
                    Self.applySafeExposureMode(device: dev, mode: .continuousAutoExposure)
                    Self.applySafeExposureTargetBias(device: dev, bias: self.targetEVBiasUnsafe)
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isFlashSupported = flashAvailable
                    self.nativeFocalStops = builtNative
                    self.classicFocalStops = builtClassic
                    self.detectedLensSummary = lensSummary
                    self.activeFocalStop = targetStop
                    self.savedRearFocalStopBeforeFront = nil
                    completion?()
                }
            }
        }
        #endif
    }

    private var quickSnapCaptureActive = false

    func configureQuickSnapCapture() {
        quickSnapCaptureActive = true
        setFlashMode(.off)
        if isAELocked { toggleAELock() }
        setShutterSpeedMode(.auto)
        setExposureBias(0)
        setSnapFocus(.af)
        resetCenterAutoFocusAndMeter()
    }

    func endQuickSnapCapture() { quickSnapCaptureActive = false }

    var quickSnapWideMainMM: Int {
        Self.detectWideMainMM(nativeStops: nativeFocalStops)
    }

    /// Detects the rear 1× native physical wide main lens (20–30mm, e.g. 24mm on modern Pro/flagships, 26mm on XS–13; fallback 24mm).
    nonisolated static func detectWideMainMM(nativeStops: [AdaptiveFocalStop]) -> Int {
        let wideOpticals = nativeStops.filter { $0.isNativeOptical && (20...30).contains($0.mm) }
        if let oneX = wideOpticals.first(where: { $0.lensTag == "1×" || $0.lensTag == "1x" }) {
            return oneX.mm
        }
        if let nearest = wideOpticals.min(by: { abs($0.mm - 24) < abs($1.mm - 24) }) {
            return nearest.mm
        }
        return QuickSnapFocalSelection.defaultWideMainMM
    }

    /// Pure testable rear-lens resolver for QuickSnap's universal 5-slot rail (`👤 | <wideMain> · 35 · 50 · 75`):
    /// - Wide main stop (`wideMainMM` or legacy `20...30mm`): routes directly to the device's native 1× physical main lens.
    /// - `35` / `50`: snaps to a physical optical lens within ±3mm (e.g. 52mm 2× → 50) when unique closest owner, else exact classic zoom.
    /// - `75`: snaps to the closest physical optical telephoto in `56...85mm` (e.g. 70/72/77mm 3×), else exact 75mm crop zoom (never falls back to 50mm or 120mm).
    nonisolated static func resolveQuickSnapRearStop(
        targetMM: Int,
        nativeStops: [AdaptiveFocalStop],
        classicStops: [AdaptiveFocalStop]
    ) -> AdaptiveFocalStop? {
        let wideMM = detectWideMainMM(nativeStops: nativeStops)
        let available = [wideMM, 35, 50, 75]
        let effectiveTarget = (20...30).contains(targetMM) ? wideMM : targetMM
        let opticals = nativeStops.filter(\.isNativeOptical)
        let wideOptical = opticals.first(where: { $0.mm == wideMM && ($0.lensTag == "1×" || $0.lensTag == "1x") })
            ?? opticals.first(where: { $0.mm == wideMM })

        if effectiveTarget == wideMM, let wideOptical {
            return wideOptical
        }

        if effectiveTarget == 75 {
            if let teleOptical = opticals
                .filter({ (56...85).contains($0.mm) })
                .min(by: { abs($0.mm - 75) < abs($1.mm - 75) }) {
                return teleOptical
            }
            if let exactClassic = (classicStops + nativeStops)
                .filter({ abs($0.mm - 75) <= 5 })
                .min(by: { abs($0.mm - 75) < abs($1.mm - 75) }) {
                return exactClassic
            }
            let baseZoom = wideOptical?.zoomFactor ?? 1.0
            let cropZoom = baseZoom * (75.0 / CGFloat(max(wideMM, 20)))
            return AdaptiveFocalStop(
                id: "classic_75",
                mm: 75,
                zoomFactor: cropZoom,
                lensTag: "75mm",
                isNativeOptical: false
            )
        } else {
            if let snapped = opticals
                .filter({ abs($0.mm - effectiveTarget) <= 3 })
                .filter({ opt in
                    let owner = available.min(by: { abs(opt.mm - $0) < abs(opt.mm - $1) })
                    return owner == effectiveTarget
                })
                .min(by: { abs($0.mm - effectiveTarget) < abs($1.mm - effectiveTarget) }) {
                return snapped
            }
        }

        if let closeClassic = (classicStops + nativeStops)
            .filter({ abs($0.mm - effectiveTarget) <= 3 })
            .min(by: {
                let d0 = abs($0.mm - effectiveTarget)
                let d1 = abs($1.mm - effectiveTarget)
                if d0 != d1 { return d0 < d1 }
                return $0.isNativeOptical && !$1.isNativeOptical
            }) {
            return closeClassic
        }

        let baseZoom = wideOptical?.zoomFactor ?? 1.0
        let cropZoom = baseZoom * (CGFloat(effectiveTarget) / CGFloat(max(wideMM, 20)))
        return AdaptiveFocalStop(
            id: "classic_\(effectiveTarget)",
            mm: effectiveTarget,
            zoomFactor: cropZoom,
            lensTag: "\(effectiveTarget)mm",
            isNativeOptical: false
        )
    }

    func selectQuickSnapRearFocal(_ mm: Int) {
        guard !isFrontCamera,
              let stop = Self.resolveQuickSnapRearStop(
                targetMM: mm,
                nativeStops: nativeFocalStops,
                classicStops: classicFocalStops
              ) else { return }
        setAdaptiveFocalStop(stop)
    }

    func setAdaptiveFocalStop(_ stop: AdaptiveFocalStop) {
        activeFocalStop = stop
        LaunchDiagnosticsLogger.shared.log(
            category: "Camera",
            "Adaptive focal stop set to \(stop.fullLabel) (zoom=\(String(format: "%.2f", stop.zoomFactor))x, native=\(stop.isNativeOptical))"
        )
        sessionQueue.async { [weak self] in
            guard let dev = self?.videoDevice else { return }
            Self.withLockedDevice(dev, actionLabel: "zoom factor update") { lockedDev in
                let minZ = lockedDev.minAvailableVideoZoomFactor
                let maxZ = min(lockedDev.maxAvailableVideoZoomFactor, 12.0)
                guard minZ.isFinite, maxZ.isFinite, maxZ >= minZ else { return }
                let clampedZoom = min(max(stop.zoomFactor, minZ), maxZ)
                lockedDev.videoZoomFactor = clampedZoom
            }
        }
    }

    /// Strategy resolved for applying hardware Shutter Speed Priority (`Tv`) on a given device/format.
    enum CustomExposureStrategy: Equatable, Sendable {
        /// iOS 27+ native hardware Shutter Priority (`autoLensAperture` + locked `duration` + `autoISO`).
        case nativeShutterPriority
        /// Classic locked `duration` + `ISO` driven by damped auto-ISO metering.
        case manualDurationAndISO
        /// Unsupported on active device/format or latched after runtime ObjC exception; use Virtual ND + AE.
        case virtualNDAndAutoExposure
    }

    private enum CustomExposureApplyOutcome: Equatable, Sendable {
        case appliedNativeShutterPriority
        case appliedManualDurationAndISO
        case unsupported
        case failedObjCException(String)
    }

    /// Pure testable decision helper choosing the safest hardware exposure strategy across iOS 17–27+.
    nonisolated static func resolveCustomExposureStrategy(
        supportsCustomMode: Bool,
        isBlockedByRuntimeException: Bool,
        preferNativeShutterPriority: Bool,
        supportsNativeShutterPriority: Bool,
        supportsManualDurationAndISO: Bool
    ) -> CustomExposureStrategy {
        guard supportsCustomMode, !isBlockedByRuntimeException else {
            return .virtualNDAndAutoExposure
        }
        if preferNativeShutterPriority && supportsNativeShutterPriority {
            return .nativeShutterPriority
        }
        if supportsManualDurationAndISO {
            return .manualDurationAndISO
        }
        if supportsNativeShutterPriority {
            return .nativeShutterPriority
        }
        return .virtualNDAndAutoExposure
    }

    /// Acquires `lockForConfiguration()`, always unlocks via `defer`, and shields Objective-C
    /// `NSException`s (e.g. `NSInvalidArgumentException` / `NSRangeException` / `NSGenericException`)
    /// from terminating the process.
    @discardableResult
    private nonisolated static func withLockedDevice(
        _ device: AVCaptureDevice,
        category: String = "Camera",
        actionLabel: String,
        _ body: (AVCaptureDevice) -> Void
    ) -> Bool {
        do {
            try device.lockForConfiguration()
        } catch {
            LaunchDiagnosticsLogger.shared.log(
                category: category,
                level: .warning,
                "\(actionLabel) lock failed: \(error.localizedDescription)"
            )
            return false
        }
        defer { device.unlockForConfiguration() }
        do {
            try PlataObjCExceptionGuard.perform {
                body(device)
            }
            return true
        } catch {
            LaunchDiagnosticsLogger.shared.log(
                category: category,
                level: .warning,
                "\(actionLabel) caught ObjC exception: \(error.localizedDescription)"
            )
            return false
        }
    }

    /// Safely sets `exposureMode` only when supported and inside an Objective-C `@try / @catch` guard.
    private nonisolated static func applySafeExposureMode(
        device: AVCaptureDevice,
        mode: AVCaptureDevice.ExposureMode
    ) {
        guard device.isExposureModeSupported(mode) else { return }
        do {
            try PlataObjCExceptionGuard.perform {
                device.exposureMode = mode
            }
        } catch {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .warning,
                "setExposureMode(\(mode.rawValue)) caught ObjC exception: \(error.localizedDescription)"
            )
        }
    }

    /// Clamps EV bias strictly within `[minExposureTargetBias, maxExposureTargetBias]` and guards ObjC exceptions.
    private nonisolated static func applySafeExposureTargetBias(
        device: AVCaptureDevice,
        bias: Float
    ) {
        let minB = device.minExposureTargetBias
        let maxB = device.maxExposureTargetBias
        guard minB.isFinite, maxB.isFinite, maxB >= minB else { return }
        let safeBias = min(max(bias.isFinite ? bias : 0, minB), maxB)
        do {
            try PlataObjCExceptionGuard.perform {
                device.setExposureTargetBias(safeBias, completionHandler: nil)
            }
        } catch {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .warning,
                "setExposureTargetBias(\(safeBias)) caught ObjC exception: \(error.localizedDescription)"
            )
        }
    }

    /// Hardware-safe custom exposure setter:
    /// - Verifies `isExposureModeSupported(.custom)` and clamps BOTH `CMTime` (via exact
    ///   `CMTimeMaximum`/`CMTimeMinimum`, avoiding float-rounding `NSRangeException`) and `ISO`
    ///   strictly inside `activeFormat` bounds.
    /// - On iOS 27+ (including variable-aperture devices like iPhone 18 Pro), queries
    ///   `activeFormat.supportsExposureModeCustom(lensAperture:duration:iso:)` BEFORE calling
    ///   `setExposureModeCustom(...)` and prefers native Shutter Priority (`autoLensAperture` +
    ///   locked `duration` + `autoISO`), avoiding `NSInvalidArgumentException` on virtual multi-cams.
    /// - Always executes inside `PlataObjCExceptionGuard.perform` so no hardware/OS edge case can crash.
    /// Must be called on `sessionQueue` while `device` is locked for configuration.
    @discardableResult
    private nonisolated static func applySafeCustomExposure(
        device: AVCaptureDevice,
        targetSeconds: Double,
        targetISO: Float,
        preferNativeShutterPriority: Bool = true
    ) -> CustomExposureApplyOutcome {
        guard device.isExposureModeSupported(.custom),
              targetSeconds.isFinite, targetSeconds > 0,
              targetISO.isFinite else {
            return .unsupported
        }
        let format = device.activeFormat
        let minCM = format.minExposureDuration
        let maxCM = format.maxExposureDuration
        guard minCM.isNumeric, maxCM.isNumeric,
              CMTimeCompare(maxCM, minCM) >= 0 else {
            return .unsupported
        }
        let minISO = format.minISO
        let maxISO = format.maxISO
        guard minISO.isFinite, maxISO.isFinite, minISO > 0, maxISO >= minISO else {
            return .unsupported
        }
        let rawCM = CMTimeMakeWithSeconds(targetSeconds, preferredTimescale: 1_000_000)
        guard rawCM.isNumeric else { return .unsupported }
        let safeCM = CMTimeMaximum(minCM, CMTimeMinimum(rawCM, maxCM))
        let safeISO = min(max(targetISO, minISO), maxISO)

        if #available(iOS 27.0, *) {
            let supportsNativeTv = format.supportsExposureModeCustom(
                lensAperture: AVCaptureDevice.autoLensAperture,
                duration: safeCM,
                iso: AVCaptureDevice.autoISO
            )
            let supportsManualLocked = format.supportsExposureModeCustom(
                lensAperture: AVCaptureDevice.currentLensAperture,
                duration: safeCM,
                iso: safeISO
            )
            let strategy = resolveCustomExposureStrategy(
                supportsCustomMode: true,
                isBlockedByRuntimeException: false,
                preferNativeShutterPriority: preferNativeShutterPriority,
                supportsNativeShutterPriority: supportsNativeTv,
                supportsManualDurationAndISO: supportsManualLocked
            )
            switch strategy {
            case .nativeShutterPriority:
                do {
                    try PlataObjCExceptionGuard.perform {
                        device.setExposureModeCustom(
                            lensAperture: AVCaptureDevice.autoLensAperture,
                            duration: safeCM,
                            iso: AVCaptureDevice.autoISO,
                            completionHandler: nil
                        )
                    }
                    return .appliedNativeShutterPriority
                } catch {
                    return .failedObjCException(error.localizedDescription)
                }
            case .manualDurationAndISO:
                do {
                    try PlataObjCExceptionGuard.perform {
                        device.setExposureModeCustom(duration: safeCM, iso: safeISO, completionHandler: nil)
                    }
                    return .appliedManualDurationAndISO
                } catch {
                    return .failedObjCException(error.localizedDescription)
                }
            case .virtualNDAndAutoExposure:
                return .unsupported
            }
        } else {
            do {
                try PlataObjCExceptionGuard.perform {
                    device.setExposureModeCustom(duration: safeCM, iso: safeISO, completionHandler: nil)
                }
                return .appliedManualDurationAndISO
            } catch {
                return .failedObjCException(error.localizedDescription)
            }
        }
    }

    /// True physical Shutter Speed Priority (Tv) selector:
    /// - `A`: Continuous Auto Exposure with EV bias
    /// - `1/1000`, `1/250`, `1/15`, `1/4`: On iOS 27+ uses native hardware Shutter Priority
    ///   (`autoLensAperture` + locked `duration` + `autoISO`) when supported by `activeFormat`;
    ///   otherwise uses locked hardware exposure duration + live damped auto-ISO metering;
    ///   safely falls back to Virtual ND temporal motion-blur stacking (for `1/15` & `1/4`) +
    ///   continuous AE on virtual multi-cameras or formats that disallow `.custom` exposure.
    func setShutterSpeedMode(_ mode: ShutterSpeedMode) {
        let prev = shutterSpeedMode
        shutterSpeedMode = mode
        activeShutterModeUnsafe = mode
        if prev != mode {
            LaunchDiagnosticsLogger.shared.log(category: "Camera", "Shutter Priority (Tv) mode set to \(mode.rawValue)")
        }
        sessionQueue.async { [weak self] in
            guard let self, let dev = self.videoDevice else { return }
            Self.withLockedDevice(dev, actionLabel: "Shutter priority \(mode.rawValue)") { lockedDev in
                if let targetSec = mode.targetDurationSeconds {
                    if lockedDev.isExposureModeSupported(.custom) && !self.hardwareCustomExposureBlockedUnsafe {
                        let minDur = max(CMTimeGetSeconds(lockedDev.activeFormat.minExposureDuration), 1e-6)
                        let maxDur = max(CMTimeGetSeconds(lockedDev.activeFormat.maxExposureDuration), minDur)
                        let clampedSec = min(max(targetSec, minDur), maxDur)
                        let rawCurSec = CMTimeGetSeconds(lockedDev.exposureDuration)
                        let curSec = (rawCurSec.isFinite && rawCurSec > 0) ? max(rawCurSec, minDur) : minDur
                        let minISO = lockedDev.activeFormat.minISO
                        let maxISO = lockedDev.activeFormat.maxISO
                        let rawCurISO = lockedDev.iso
                        let curISO = (rawCurISO.isFinite && rawCurISO > 0) ? max(rawCurISO, minISO) : minISO
                        let evScale = pow(2.0, Double(self.targetEVBiasUnsafe))
                        let estimatedISO = Float((Double(curISO) * (curSec / clampedSec)) * evScale)
                        let clampedISO = min(max(estimatedISO.isFinite ? estimatedISO : minISO, minISO), maxISO)
                        let overexposed = mode.isMotionBlurStop && (estimatedISO < minISO * 0.45)
                        self.needsVirtualNDUnsafe = overexposed
                        let appliedDur: Double
                        if overexposed {
                            let rawApplied = (Double(curISO) * curSec / Double(max(minISO, 1))) * evScale
                            appliedDur = rawApplied.isFinite ? min(max(rawApplied, minDur), clampedSec) : clampedSec
                        } else {
                            appliedDur = clampedSec
                        }
                        let outcome = Self.applySafeCustomExposure(
                            device: lockedDev,
                            targetSeconds: appliedDur,
                            targetISO: clampedISO,
                            preferNativeShutterPriority: true
                        )
                        switch outcome {
                        case .appliedNativeShutterPriority:
                            self.nativeShutterPriorityActiveUnsafe = true
                            Self.applySafeExposureTargetBias(device: lockedDev, bias: self.targetEVBiasUnsafe)
                            Task { @MainActor [weak self] in
                                self?.isVirtualNDActive = overexposed
                            }
                        case .appliedManualDurationAndISO:
                            self.nativeShutterPriorityActiveUnsafe = false
                            Task { @MainActor [weak self] in
                                self?.isVirtualNDActive = overexposed
                            }
                        case .unsupported, .failedObjCException:
                            self.nativeShutterPriorityActiveUnsafe = false
                            if case .failedObjCException(let reason) = outcome {
                                self.hardwareCustomExposureBlockedUnsafe = true
                                LaunchDiagnosticsLogger.shared.log(
                                    category: "Camera",
                                    level: .warning,
                                    "Shutter \(mode.rawValue) caught ObjC exception — latching safe Virtual ND fallback: \(reason)"
                                )
                            } else {
                                LaunchDiagnosticsLogger.shared.log(
                                    category: "Camera",
                                    "Shutter \(mode.rawValue) unsupported by active format — safe-routed to Virtual ND + AE"
                                )
                            }
                            let useVirtualND = mode.isMotionBlurStop
                            self.needsVirtualNDUnsafe = useVirtualND
                            Self.applySafeExposureMode(device: lockedDev, mode: .continuousAutoExposure)
                            Self.applySafeExposureTargetBias(device: lockedDev, bias: self.targetEVBiasUnsafe)
                            Task { @MainActor [weak self] in
                                self?.isVirtualNDActive = useVirtualND
                            }
                        }
                    } else {
                        // Virtual multi-cam / blocked device: engage Virtual ND for slow shutter stops (`1/15`, `1/4`)
                        // and keep continuous AE active so shooting works smoothly with zero crashes.
                        self.nativeShutterPriorityActiveUnsafe = false
                        let useVirtualND = mode.isMotionBlurStop
                        self.needsVirtualNDUnsafe = useVirtualND
                        Self.applySafeExposureMode(device: lockedDev, mode: .continuousAutoExposure)
                        Self.applySafeExposureTargetBias(device: lockedDev, bias: self.targetEVBiasUnsafe)
                        LaunchDiagnosticsLogger.shared.log(
                            category: "Camera",
                            "Shutter \(mode.rawValue) safe-routed on virtual multi-cam (customExp=\(lockedDev.isExposureModeSupported(.custom)), blocked=\(self.hardwareCustomExposureBlockedUnsafe), virtualND=\(useVirtualND))"
                        )
                        Task { @MainActor [weak self] in
                            self?.isVirtualNDActive = useVirtualND
                        }
                    }
                } else {
                    self.needsVirtualNDUnsafe = false
                    self.nativeShutterPriorityActiveUnsafe = false
                    Self.applySafeExposureMode(device: lockedDev, mode: .continuousAutoExposure)
                    Self.applySafeExposureTargetBias(device: lockedDev, bias: self.targetEVBiasUnsafe)
                    Task { @MainActor [weak self] in
                        self?.isVirtualNDActive = false
                    }
                }
            }
        }
    }

    var isSlowShutter: Bool {
        currentExposureSeconds > (1.0 / 30.0)
    }

    func toggleAELock() {
        let nextLocked = !isAELocked
        isAELocked = nextLocked
        LaunchDiagnosticsLogger.shared.log(category: "Camera", "AE Lock toggled: \(nextLocked ? "LOCKED" : "AUTO")")
        sessionQueue.async { [weak self] in
            guard let dev = self?.videoDevice else { return }
            let targetMode: AVCaptureDevice.ExposureMode = nextLocked ? .locked : .continuousAutoExposure
            guard dev.isExposureModeSupported(targetMode) else { return }
            Self.withLockedDevice(dev, actionLabel: "AE Lock") { lockedDev in
                Self.applySafeExposureMode(device: lockedDev, mode: targetMode)
            }
        }
    }

    func setFlashMode(_ mode: CameraFlashMode) {
        flashMode = mode
    }

    func cycleFlashMode() {
        flashMode = flashMode.next()
    }

    func cycleSnapFocusMode() {
        setSnapFocus(snapFocusMode.next())
    }

    /// Computes the exact AVFoundation `videoRotationAngle` for a given `UIInterfaceOrientation` and lens position.
    /// Rear camera sensor `0°` aligns with `.landscapeRight` (notch on left), whereas the opposing front-facing
    /// sensor requires a 180° opposite angle in landscape (`.landscapeRight -> 180°`, `.landscapeLeft -> 0°`) so
    /// both live viewfinder preview and captured stills stay 100% upright.
    nonisolated static func videoRotationAngle(
        for orientation: UIInterfaceOrientation,
        isFrontCamera: Bool
    ) -> CGFloat {
        switch orientation {
        case .portrait:
            return 90
        case .portraitUpsideDown:
            return 270
        case .landscapeRight:
            return isFrontCamera ? 180 : 0
        case .landscapeLeft:
            return isFrontCamera ? 0 : 180
        default:
            return 90
        }
    }

    /// Resolves the final print aspect ratio for a shutter press strictly matching the active UI
    /// orientation so system Portrait Lock and in-app orientation locks are always respected 1:1.
    nonisolated static func resolveCaptureFormat(
        baseFormat: EaselFormat,
        isQuickSnap: Bool,
        interfaceIsLandscape: Bool
    ) -> EaselFormat {
        if isQuickSnap {
            return interfaceIsLandscape ? .threeTwo : .twoThree
        }
        return baseFormat.orientedForLandscape(interfaceIsLandscape)
    }

    /// Synchronizes both live Metal video feed and still photo output rotation with the active UI orientation
    /// for both rear and front cameras so Portrait and Landscape orientations stay 100% upright.
    func updateInterfaceOrientation(_ orientation: UIInterfaceOrientation) {
        switch orientation {
        case .portrait, .portraitUpsideDown, .landscapeRight, .landscapeLeft:
            break
        default:
            return
        }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.activeInterfaceOrientation = orientation
            let targetAngle = Self.videoRotationAngle(for: orientation, isFrontCamera: self.isFrontCameraUnsafe)
            self.activeRotationAngle = targetAngle
            if let vConn = self.videoOutput.connection(with: .video),
               vConn.isVideoRotationAngleSupported(targetAngle) {
                if vConn.videoRotationAngle != targetAngle {
                    vConn.videoRotationAngle = targetAngle
                }
                if vConn.isVideoMirroringSupported {
                    vConn.automaticallyAdjustsVideoMirroring = false
                    vConn.isVideoMirrored = self.isFrontCameraUnsafe
                }
            }
            if let pConn = self.photoOutput.connection(with: .video),
               pConn.isVideoRotationAngleSupported(targetAngle),
               pConn.videoRotationAngle != targetAngle {
                pConn.videoRotationAngle = targetAngle
            }
        }
    }

    /// Street-photography Snap Focus (AF / 1.5m / 3m / ∞): locks hardware lensPosition on the physical
    /// primary wide lens so shutter release skips AF hunting latency completely.
    /// Super-Snap precision zone-focus lock with single-direction VCM anti-hysteresis sweep (-2% near-side preload).
    func setCustomLensPositionWithAntiHysteresis(_ targetPos: Float) {
        let clamped = min(max(targetPos, 0.0), 1.0)
        sessionQueue.async { [weak self] in
            guard let dev = self?.videoDevice else { return }
            Self.withLockedDevice(dev, category: "SuperSnap", actionLabel: "Custom lensPosition lock") { lockedDev in
                if lockedDev.isLockingFocusWithCustomLensPositionSupported {
                    let prePos = max(0.0, clamped - 0.02)
                    if abs(prePos - clamped) > 0.005 {
                        lockedDev.setFocusModeLocked(lensPosition: prePos, completionHandler: nil)
                    }
                    lockedDev.setFocusModeLocked(lensPosition: clamped, completionHandler: nil)
                } else if lockedDev.isFocusModeSupported(.locked) {
                    lockedDev.focusMode = .locked
                }
            }
        }
    }

    func setSnapFocus(_ mode: SnapFocusMode) {
        snapFocusMode = mode
        LaunchDiagnosticsLogger.shared.log(category: "Camera", "Snap Focus set to \(mode.rawValue)")
        sessionQueue.async { [weak self] in
            guard let dev = self?.videoDevice else { return }
            Self.withLockedDevice(dev, actionLabel: "Snap Focus hardware lock") { lockedDev in
                if let targetPos = mode.targetLensPosition {
                    if lockedDev.isLockingFocusWithCustomLensPositionSupported {
                        let clampedPos = min(max(targetPos, 0.0), 1.0)
                        lockedDev.setFocusModeLocked(lensPosition: clampedPos, completionHandler: nil)
                    } else if lockedDev.isFocusModeSupported(.locked) {
                        lockedDev.focusMode = .locked
                    }
                } else if lockedDev.isFocusModeSupported(.continuousAutoFocus) {
                    lockedDev.focusMode = .continuousAutoFocus
                }
            }
        }
    }

    /// Maps normalized viewfinder coordinates `(u, v) in [0, 1] x [0, 1]` to AVFoundation
    /// sensor-oriented device coordinates respecting the active `videoRotationAngle`.
    nonisolated static func mapViewPointToDevicePoint(_ viewPoint: CGPoint, rotationAngle: CGFloat) -> CGPoint {
        let u = min(max(viewPoint.x, 0.0), 1.0)
        let v = min(max(viewPoint.y, 0.0), 1.0)
        let normalizedAngle = ((Int(rotationAngle.rounded()) % 360) + 360) % 360
        switch normalizedAngle {
        case 90:
            return CGPoint(x: v, y: 1.0 - u)
        case 180:
            return CGPoint(x: 1.0 - u, y: 1.0 - v)
        case 270:
            return CGPoint(x: 1.0 - v, y: u)
        default:
            return CGPoint(x: u, y: v)
        }
    }

    /// Hardware spot focus & exposure metering at a normalized viewfinder point `(0...1, 0...1)`.
    /// Respects explicit Manual Focus (MF) lock — when MF is active, tapping updates spot exposure metering ONLY without resetting focus back to AF!
    func focusAndMeter(at normalizedViewPoint: CGPoint) {
        let keepManualFocus = (snapFocusMode != .af)
        let preserveAELock = isAELocked
        sessionQueue.async { [weak self] in
            guard let self, let dev = self.videoDevice else { return }
            let devicePt = Self.mapViewPointToDevicePoint(normalizedViewPoint, rotationAngle: self.activeRotationAngle)
            let preserveCustomTv = (self.activeShutterModeUnsafe != .auto) &&
                !self.hardwareCustomExposureBlockedUnsafe &&
                dev.exposureMode == .custom
            Self.withLockedDevice(dev, actionLabel: "Spot focus/meter") { lockedDev in
                if !keepManualFocus {
                    if lockedDev.isFocusPointOfInterestSupported {
                        lockedDev.focusPointOfInterest = devicePt
                    }
                    if lockedDev.isFocusModeSupported(.autoFocus) {
                        lockedDev.focusMode = .autoFocus
                    } else if lockedDev.isFocusModeSupported(.continuousAutoFocus) {
                        lockedDev.focusMode = .continuousAutoFocus
                    }
                }
                if !preserveAELock {
                    if lockedDev.isExposurePointOfInterestSupported {
                        lockedDev.exposurePointOfInterest = devicePt
                    }
                    if !preserveCustomTv {
                        if lockedDev.isExposureModeSupported(.continuousAutoExposure) {
                            lockedDev.exposureMode = .continuousAutoExposure
                        } else if lockedDev.isExposureModeSupported(.autoExpose) {
                            lockedDev.exposureMode = .autoExpose
                        }
                    }
                }
                lockedDev.isSubjectAreaChangeMonitoringEnabled = !keepManualFocus
            }
        }
    }

    /// Resets exposure metering (and AF when in AF mode) back to center; preserves explicit MF lock.
    func resetCenterAutoFocusAndMeter() {
        let keepManualFocus = (snapFocusMode != .af)
        let preserveAELock = isAELocked
        sessionQueue.async { [weak self] in
            guard let self, let dev = self.videoDevice else { return }
            let center = CGPoint(x: 0.5, y: 0.5)
            let preserveCustomTv = (self.activeShutterModeUnsafe != .auto) &&
                !self.hardwareCustomExposureBlockedUnsafe &&
                dev.exposureMode == .custom
            Self.withLockedDevice(dev, actionLabel: "Center AF/AE reset") { lockedDev in
                if !keepManualFocus {
                    if lockedDev.isFocusPointOfInterestSupported {
                        lockedDev.focusPointOfInterest = center
                    }
                    if lockedDev.isFocusModeSupported(.continuousAutoFocus) {
                        lockedDev.focusMode = .continuousAutoFocus
                    }
                }
                if !preserveAELock {
                    if lockedDev.isExposurePointOfInterestSupported {
                        lockedDev.exposurePointOfInterest = center
                    }
                    if !preserveCustomTv && lockedDev.isExposureModeSupported(.continuousAutoExposure) {
                        lockedDev.exposureMode = .continuousAutoExposure
                    }
                }
                lockedDev.isSubjectAreaChangeMonitoringEnabled = false
            }
        }
    }

    func start() {
        #if targetEnvironment(simulator)
        isUsingSimulatorFallback = true
        isAuthorized = true
        authorizationDenied = false
        LaunchDiagnosticsLogger.shared.log(
            category: "Camera",
            level: .info,
            "Simulator environment detected; running starter preview fallback (flash=\(flashMode.rawValue))"
        )
        return
        #else
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            isAuthorized = true
            authorizationDenied = false
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .info,
                "Camera authorization status: authorized (flash=\(flashMode.rawValue))"
            )
            configureAndRunIfNeeded()
        case .notDetermined:
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .info,
                "Camera authorization status: notDetermined; requesting video access"
            )
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: granted ? .info : .warning,
                    "Camera authorization request completed: granted=\(granted)"
                )
                Task { @MainActor in
                    self?.isAuthorized = granted
                    self?.authorizationDenied = !granted
                    if granted { self?.configureAndRunIfNeeded() }
                }
            }
        default:
            isAuthorized = false
            authorizationDenied = true
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .warning,
                "Camera authorization denied or restricted (rawStatus=\(status.rawValue))"
            )
        }
        #endif
    }

    func ensureRunning() {
        #if targetEnvironment(simulator)
        return
        #else
        guard isAuthorized else { return }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.desiredRunning = true
            if self.isConfigured && !self.session.isRunning {
                self.session.startRunning()
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .info,
                    "AVCaptureSession auto-resumed on view return"
                )
            }
        }
        #endif
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.desiredRunning = false
            let waiting = self.pendingLock.withLock { Array(self.pendingCaptures.keys) }
            for id in waiting { self.finishPhoto(id, nil, waitingOnly: true) }
            if self.session.isRunning {
                self.session.stopRunning()
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .info,
                    "AVCaptureSession stopped"
                )
            }
        }
    }

    func setExposureBias(_ bias: Float) {
        let clamped = max(-2.0, min(2.0, bias))
        let previous = evBias
        let lockedNow = isAELocked
        evBias = clamped
        targetEVBiasUnsafe = clamped
        if abs(clamped - previous) > 0.001 {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .info,
                String(format: "Exposure bias changed: %+.1f EV -> %+.1f EV", previous, clamped)
            )
        }
        sessionQueue.async { [weak self] in
            guard let self, let dev = self.videoDevice else { return }
            Self.withLockedDevice(dev, actionLabel: String(format: "EV bias %+.1f", clamped)) { lockedDev in
                let supportsCustomTv = lockedDev.isExposureModeSupported(.custom) && !self.hardwareCustomExposureBlockedUnsafe
                if self.activeShutterModeUnsafe == .auto || !supportsCustomTv {
                    // In Auto mode or on devices without custom Tv, apply EV bias directly to hardware AE.
                    if !lockedNow && lockedDev.exposureMode != .continuousAutoExposure {
                        Self.applySafeExposureMode(device: lockedDev, mode: .continuousAutoExposure)
                    }
                    Self.applySafeExposureTargetBias(device: lockedDev, bias: clamped)
                } else if self.nativeShutterPriorityActiveUnsafe {
                    // iOS 27+ native Shutter Priority: hardware exposureTargetBias directly adjusts
                    // auto-ISO & variable lens aperture while keeping shutter duration locked.
                    Self.applySafeExposureTargetBias(device: lockedDev, bias: clamped)
                } else if let targetSec = self.activeShutterModeUnsafe.targetDurationSeconds {
                    // Immediate responsive ISO/duration step when classic manual Tv mode is active
                    let deltaEV = Double(clamped - previous)
                    if abs(deltaEV) > 0.01 {
                        let minISO = lockedDev.activeFormat.minISO
                        let maxISO = lockedDev.activeFormat.maxISO
                        let minDur = max(CMTimeGetSeconds(lockedDev.activeFormat.minExposureDuration), 1e-6)
                        let maxDur = max(CMTimeGetSeconds(lockedDev.activeFormat.maxExposureDuration), minDur)
                        let clampedTargetDur = min(max(targetSec, minDur), maxDur)
                        let rawCurDur = CMTimeGetSeconds(lockedDev.exposureDuration)
                        let curDur = (rawCurDur.isFinite && rawCurDur > 0) ? max(rawCurDur, minDur) : minDur
                        let rawCurISO = lockedDev.iso
                        let curISO = (rawCurISO.isFinite && rawCurISO > 0) ? max(rawCurISO, minISO) : minISO
                        let factor = pow(2.0, deltaEV)
                        let rawNextISO = Float(Double(curISO) * factor)
                        let nextISO = min(max(rawNextISO.isFinite ? rawNextISO : minISO, minISO), maxISO)
                        let nextDur = self.needsVirtualNDUnsafe ? min(max(curDur * factor, minDur), clampedTargetDur) : clampedTargetDur
                        let outcome = Self.applySafeCustomExposure(
                            device: lockedDev,
                            targetSeconds: nextDur,
                            targetISO: nextISO,
                            preferNativeShutterPriority: false
                        )
                        if case .failedObjCException(let reason) = outcome {
                            self.hardwareCustomExposureBlockedUnsafe = true
                            self.nativeShutterPriorityActiveUnsafe = false
                            LaunchDiagnosticsLogger.shared.log(
                                category: "Camera",
                                level: .warning,
                                "EV bias custom Tv caught ObjC exception — latching safe AE fallback: \(reason)"
                            )
                            Self.applySafeExposureMode(device: lockedDev, mode: .continuousAutoExposure)
                            Self.applySafeExposureTargetBias(device: lockedDev, bias: clamped)
                        }
                    }
                }
            }
        }
    }

    /// Captures a linear-light multi-frame Virtual ND motion-blur composite when daylight slow shutter (`1/15s` or `1/4s`)
    /// would exceed hardware min-ISO highlight headroom. Uses zero idle RAM (allocates strictly during the ~200ms burst).
    private func captureVirtualNDMotionComposite(frameCount: Int) async -> UIImage? {
        await withCheckedContinuation { continuation in
            vndLock.lock()
            vndCollectedImages.removeAll(keepingCapacity: false)
            vndTargetCount = max(2, min(frameCount, 8))
            vndContinuation = continuation
            vndCollectingFrames = true
            vndLock.unlock()

            // Safety timeout (700ms) so shutter never hangs if session stops mid-burst
            rawDecodeQueue.asyncAfter(deadline: .now() + 0.70) { [weak self] in
                guard let self else { return }
                self.finalizeVirtualNDBurstIfNeeded(force: true)
            }
        }
    }

    private nonisolated func finalizeVirtualNDBurstIfNeeded(force: Bool) {
        vndLock.lock()
        guard vndCollectingFrames else {
            vndLock.unlock()
            return
        }
        if !force && vndCollectedImages.count < vndTargetCount {
            vndLock.unlock()
            return
        }
        let frames = vndCollectedImages
        vndCollectedImages.removeAll(keepingCapacity: false)
        vndCollectingFrames = false
        let cont = vndContinuation
        vndContinuation = nil
        vndLock.unlock()

        guard let cont else { return }
        guard !frames.isEmpty else {
            cont.resume(returning: nil)
            return
        }

        rawDecodeQueue.async { [weak self] in
            guard let self else {
                cont.resume(returning: nil)
                return
            }
            let merged: UIImage? = autoreleasepool {
                var accum = frames[0]
                for i in 1..<frames.count {
                    let weight = 1.0 / Float(i + 1)
                    // Progressive equal-weight average in CoreImage pipeline -> silky genuine optical motion trails
                    let faded = frames[i].applyingFilter("CIColorMatrix", parameters: [
                        "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(weight))
                    ])
                    accum = faded.composited(over: accum)
                }
                guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
                      let cg = self.rawDecodeContext.createCGImage(accum, from: accum.extent, format: .RGBA8, colorSpace: srgb) else {
                    return nil
                }
                self.rawDecodeContext.clearCaches()
                return UIImage(cgImage: cg, scale: 1.0, orientation: .up)
            }
            cont.resume(returning: merged)
        }
    }

    func captureFullResolutionNegative(
        mode: CaptureSourceMode = .autoRAW,
        suppressSystemSound: Bool = false,
        quickSnap: Bool = false
    ) async -> CapturedNegativeBundle? {
        let requestedFlash: CameraFlashMode = quickSnap ? .off : flashMode
        let desiredAVFlashMode = requestedFlash.avFlashMode
        let currentEV: Float = quickSnap ? 0 : evBias
        let liveISO = currentISO
        let activeTvMode: ShutterSpeedMode = quickSnap ? .auto : shutterSpeedMode
        let useVirtualND = !quickSnap && activeTvMode.isMotionBlurStop && needsVirtualNDUnsafe

        #if targetEnvironment(simulator)
        LaunchDiagnosticsLogger.shared.log(
            category: "Camera",
            level: .info,
            String(format: "Simulator photo capture triggered (tier=%@, tv=%@, flash=%@, ev=%+.1f)", hardwareTier.rawValue, activeTvMode.rawValue, requestedFlash.rawValue, currentEV)
        )
        return CapturedNegativeBundle(
            negativeImage: PlataStarterPhoto.create(),
            rawDNGData: nil,
            usedRawPipeline: false,
            pipelineTag: "SIM"
        )
        #else
        // Daylight Virtual ND slow-shutter motion-blur capture (silky trails with zero highlight blowout)
        if useVirtualND {
            if let vndImg = await captureVirtualNDMotionComposite(frameCount: activeTvMode.virtualNDFrameCount) {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .info,
                    "Virtual ND motion-blur capture completed (\(activeTvMode.rawValue), \(activeTvMode.virtualNDFrameCount) frames, \(Int(vndImg.size.width))x\(Int(vndImg.size.height)))"
                )
                return CapturedNegativeBundle(
                    negativeImage: vndImg,
                    rawDNGData: nil,
                    usedRawPipeline: false,
                    pipelineTag: "V-ND \(activeTvMode.rawValue)"
                )
            }
        }

        let perfTier = DevicePerformanceTier.currentThermalAware
        let maxConcurrent = perfTier.maxConcurrentCaptures
        let activeCount = pendingLock.withLock { pendingCaptures.count }
        guard activeCount < maxConcurrent else {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .warning,
                "Photo capture throttled: \(activeCount)/\(maxConcurrent) captures already in flight (tier=\(perfTier.rawValue))"
            )
            return nil
        }

        let nowSec = CFAbsoluteTimeGetCurrent()
        let isRapidBurst = (nowSec - lastCaptureTriggerTime) < 1.25 || activeCount >= 1
        lastCaptureTriggerTime = nowSec
        let recentMemoryWarning = (nowSec - lastMemoryWarningTime) < 60.0

        return await withCheckedContinuation { continuation in
            sessionQueue.async { [weak self] in
                guard let self, self.session.isRunning else {
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Camera",
                        level: .warning,
                        "Photo capture aborted: AVCaptureSession is not running"
                    )
                    continuation.resume(returning: nil)
                    return
                }

                let output = self.photoOutput
                let thermal = ProcessInfo.processInfo.thermalState
                let rawTypes = output.availableRawPhotoPixelFormatTypes
                let bayerFormat = rawTypes.first { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }
                let proRawFormat = output.isAppleProRAWEnabled
                    ? rawTypes.first { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }
                    : nil

                // CaptureSourceMode-driven routing WITH thermal/memory/burst/hardware safety guards
                // AND explicit user-visible fallbackReason whenever RAW degrades to standard optical flow:
                let selectedRawFormat: OSType?
                let selectedIsProRaw: Bool
                let pipelineTag: String
                var fallbackReason: String? = nil
                let thermalOrMemSafeGuard = (thermal == .serious || thermal == .critical || recentMemoryWarning)

                switch mode {
                case .processed:
                    selectedRawFormat = nil
                    selectedIsProRaw = false
                    pipelineTag = "STANDARD"
                case .bayerRAW:
                    if self.hardwareTier == .highSpeedOptical || thermalOrMemSafeGuard || isRapidBurst {
                        selectedRawFormat = nil
                        selectedIsProRaw = false
                        pipelineTag = isRapidBurst ? "OPTICAL-BURST" : "OPTICAL-SAFE"
                        fallbackReason = isRapidBurst ? "连拍护稳，本帧切回标准光学" : "机身温控/内存护稳，已降级标准光学"
                    } else if let bf = bayerFormat {
                        selectedRawFormat = bf
                        selectedIsProRaw = false
                        pipelineTag = "BAYER RAW"
                    } else {
                        selectedRawFormat = nil
                        selectedIsProRaw = false
                        pipelineTag = "STANDARD-FALLBACK"
                        fallbackReason = "当前镜头不支持 Bayer RAW，已降级标准光学"
                    }
                case .proRAW:
                    if self.hardwareTier == .highSpeedOptical || thermalOrMemSafeGuard || isRapidBurst {
                        selectedRawFormat = nil
                        selectedIsProRaw = false
                        pipelineTag = isRapidBurst ? "OPTICAL-BURST" : "OPTICAL-SAFE"
                        fallbackReason = isRapidBurst ? "连拍护稳，本帧切回标准光学" : "机身温控/内存护稳，已降级标准光学"
                    } else if let pf = proRawFormat {
                        selectedRawFormat = pf
                        selectedIsProRaw = true
                        pipelineTag = "ProRAW"
                    } else if let bf = bayerFormat {
                        selectedRawFormat = bf
                        selectedIsProRaw = false
                        pipelineTag = "BAYER RAW-FALLBACK"
                        fallbackReason = "当前镜头不支持 ProRAW，已改用 Bayer RAW"
                    } else {
                        selectedRawFormat = nil
                        selectedIsProRaw = false
                        pipelineTag = "STANDARD-FALLBACK"
                        fallbackReason = "当前镜头不支持 ProRAW，已降级标准光学"
                    }
                case .autoRAW:
                    if self.hardwareTier == .highSpeedOptical {
                        selectedRawFormat = nil
                        selectedIsProRaw = false
                        pipelineTag = "OPTICAL"
                        fallbackReason = "高速光学档，本帧采用标准光学"
                    } else if thermalOrMemSafeGuard || isRapidBurst {
                        selectedRawFormat = nil
                        selectedIsProRaw = false
                        pipelineTag = isRapidBurst ? "OPTICAL-BURST" : "OPTICAL-SAFE"
                        fallbackReason = isRapidBurst ? "连拍护稳，本帧切回标准光学" : "机身温控/内存护稳，已降级标准光学"
                    } else if liveISO < 1200, let bf = bayerFormat {
                        selectedRawFormat = bf
                        selectedIsProRaw = false
                        pipelineTag = "BAYER RAW"
                    } else if let pf = proRawFormat {
                        selectedRawFormat = pf
                        selectedIsProRaw = true
                        pipelineTag = "ProRAW"
                    } else {
                        selectedRawFormat = nil
                        selectedIsProRaw = false
                        pipelineTag = "OPTICAL"
                        fallbackReason = (liveISO >= 1200 && bayerFormat != nil)
                            ? "高感光自动护稳，本帧采用标准光学"
                            : "当前镜头不支持 Bayer RAW，已降级标准光学"
                    }
                }
                if let reason = fallbackReason {
                    LaunchDiagnosticsLogger.shared.log(category: "Camera", level: .warning, "RAW fallback (\(mode.rawValue)): \(reason)")
                }

                let settings: AVCapturePhotoSettings
                if let rawFormat = selectedRawFormat {
                    settings = AVCapturePhotoSettings(rawPixelFormatType: rawFormat)
                    // Prioritize snappy ~50-100ms street capture responsiveness (avoid 1.5s multi-frame stalls)
                    settings.photoQualityPrioritization = .speed
                } else {
                    settings = AVCapturePhotoSettings()
                    settings.photoQualityPrioritization = .speed
                }

                let supportedModes = output.supportedFlashModes
                let appliedFlashMode: AVCaptureDevice.FlashMode
                if supportedModes.contains(desiredAVFlashMode) {
                    settings.flashMode = desiredAVFlashMode
                    appliedFlashMode = desiredAVFlashMode
                } else {
                    if supportedModes.contains(.off) {
                        settings.flashMode = .off
                    }
                    appliedFlashMode = .off
                    if desiredAVFlashMode != .off {
                        LaunchDiagnosticsLogger.shared.log(
                            category: "Camera",
                            level: .warning,
                            "Requested flash mode \(requestedFlash.rawValue) unsupported by output; falling back to OFF"
                        )
                    }
                }

                // iOS 18+ Official JP/KR Regional Shutter Sound Compliance:
                // Only suppress system shutter sound when Apple's output explicitly permits suppression.
                if #available(iOS 18.0, *) {
                    let suppressionAllowed = output.isShutterSoundSuppressionSupported
                    if suppressSystemSound && suppressionAllowed {
                        settings.isShutterSoundSuppressionEnabled = true
                    }
                    Task { @MainActor [weak self] in
                        self?.systemEnforcesShutterSound = !suppressionAllowed
                    }
                }

                let captureAngle = self.activeRotationAngle
                if let conn = output.connection(with: .video), conn.isVideoRotationAngleSupported(captureAngle) {
                    conn.videoRotationAngle = captureAngle
                }

                let pending = PendingPhotoCapture(
                    isRaw: (selectedRawFormat != nil),
                    isProRaw: selectedIsProRaw,
                    iso: liveISO,
                    pipelineTag: pipelineTag,
                    fallbackReason: fallbackReason,
                    continuation: continuation
                )
                let id = settings.uniqueID
                let reserved = self.pendingLock.withLock {
                    guard self.pendingCaptures.count < maxConcurrent else { return false }
                    self.pendingCaptures[id] = pending
                    return true
                }
                guard reserved else { continuation.resume(returning: nil); return }
                self.sessionQueue.asyncAfter(deadline: .now() + 45) { [weak self] in
                    self?.finishPhoto(id, nil)
                }

                Task { @MainActor [weak self] in
                    self?.activePipelineLabel = pipelineTag
                }

                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .info,
                    String(
                        format: "Photo capture started #%lld (pipeline=%@, requestedMode=%@, iso=%d, flash=%@, ev=%+.1f)",
                        settings.uniqueID,
                        pipelineTag,
                        mode.rawValue,
                        liveISO,
                        Self.avFlashModeLabel(appliedFlashMode),
                        currentEV
                    )
                )
                do {
                    try PlataObjCExceptionGuard.perform {
                        output.capturePhoto(with: settings, delegate: self)
                    }
                } catch {
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Camera",
                        level: .warning,
                        "capturePhoto(#\(id), raw=\(selectedRawFormat != nil)) caught ObjC exception: \(error.localizedDescription)"
                    )
                    if selectedRawFormat != nil {
                        // Retry once with clean processed settings so RAW format transition never crashes or drops the shot.
                        let fallbackSettings = AVCapturePhotoSettings()
                        fallbackSettings.photoQualityPrioritization = .speed
                        if supportedModes.contains(appliedFlashMode) {
                            fallbackSettings.flashMode = appliedFlashMode
                        }
                        if #available(iOS 18.0, *), suppressSystemSound, output.isShutterSoundSuppressionSupported {
                            fallbackSettings.isShutterSoundSuppressionEnabled = true
                        }
                        let fallbackID = fallbackSettings.uniqueID
                        let fallbackPending = PendingPhotoCapture(
                            isRaw: false,
                            isProRaw: false,
                            iso: liveISO,
                            pipelineTag: "OPTICAL-SAFE",
                            fallbackReason: "RAW 管道硬件冲突，本帧自动安全切回标准光学",
                            continuation: continuation
                        )
                        self.pendingLock.withLock {
                            self.pendingCaptures.removeValue(forKey: id)
                            self.pendingCaptures[fallbackID] = fallbackPending
                        }
                        self.sessionQueue.asyncAfter(deadline: .now() + 45) { [weak self] in
                            self?.finishPhoto(fallbackID, nil)
                        }
                        do {
                            try PlataObjCExceptionGuard.perform {
                                output.capturePhoto(with: fallbackSettings, delegate: self)
                            }
                        } catch {
                            LaunchDiagnosticsLogger.shared.log(
                                category: "Camera",
                                level: .error,
                                "capturePhoto fallback(#\(fallbackID)) caught ObjC exception: \(error.localizedDescription)"
                            )
                            self.finishPhoto(fallbackID, nil)
                        }
                    } else {
                        self.finishPhoto(id, nil)
                    }
                }
            }
        }
        #endif
    }

    private func configureAndRunIfNeeded() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let captureSession = self.session
            let vOut = self.videoOutput
            let pOut = self.photoOutput
            let fQueue = self.framesQueue

            self.desiredRunning = true
            if self.isConfigured {
                if !captureSession.isRunning {
                    captureSession.startRunning()
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Camera",
                        level: .info,
                        "AVCaptureSession resumed"
                    )
                }
                return
            }

            captureSession.beginConfiguration()
            let desiredPreset: AVCaptureSession.Preset = ProcessInfo.processInfo.isiOSAppOnMac ? .hd1280x720 : .photo
            if captureSession.canSetSessionPreset(desiredPreset) {
                captureSession.sessionPreset = desiredPreset
            }

            // True Multi-Camera Virtual Device Discovery (v2.7.0):
            // Prefer Triple -> DualWide -> Dual -> Wide so sliding the focal wheel seamlessly switches real physical lenses!
            let preferredTypes: [AVCaptureDevice.DeviceType] = [
                .builtInTripleCamera,
                .builtInDualWideCamera,
                .builtInDualCamera,
                .builtInWideAngleCamera
            ]
            let discoveredDevice = preferredTypes.compactMap {
                AVCaptureDevice.default($0, for: .video, position: .back)
            }.first

            guard let device = discoveredDevice,
                  let input = try? AVCaptureDeviceInput(device: device),
                  captureSession.canAddInput(input) else {
                captureSession.commitConfiguration()
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .error,
                    "Camera configuration failed: unable to open back camera input; enabling preview fallback"
                )
                Task { @MainActor [weak self] in
                    self?.isUsingSimulatorFallback = true
                    self?.isFlashSupported = false
                }
                return
            }

            self.videoDevice = device
            captureSession.addInput(input)

            // Build exact hardware-calibrated Native & Classic adaptive focal stops from virtual switchover zoom factors
            let (builtNative, builtClassic, wideZoomFactor, lensSummary) = Self.buildAdaptiveFocalStops(for: device)
            Self.withLockedDevice(device, actionLabel: "initial zoom setup") { lockedDev in
                let initZoom = min(max(wideZoomFactor, lockedDev.minAvailableVideoZoomFactor), lockedDev.maxAvailableVideoZoomFactor)
                lockedDev.videoZoomFactor = initZoom
            }

            vOut.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
            ]
            vOut.alwaysDiscardsLateVideoFrames = true
            vOut.setSampleBufferDelegate(self, queue: fQueue)
            if captureSession.canAddOutput(vOut) {
                captureSession.addOutput(vOut)
                let angle = self.activeRotationAngle
                if let conn = vOut.connection(with: .video), conn.isVideoRotationAngleSupported(angle) {
                    conn.videoRotationAngle = angle
                }
            } else {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .warning,
                    "Unable to attach AVCaptureVideoDataOutput to session"
                )
            }

            if captureSession.canAddOutput(pOut) {
                captureSession.addOutput(pOut)
                // Preserve native .photo 4:3 full-sensor format (do NOT overwrite device.activeFormat with
                // 16:9 video formats, which strips Bayer RAW support!).
                // Hardcoded Hardware Tier: only enable ProRAW / ZSL on >=6GB Flagship devices to guarantee zero Jetsam OOM.
                let hasHighRAM = self.hardwareTier == .flagshipAdaptive
                if hasHighRAM && pOut.isAppleProRAWSupported {
                    pOut.isAppleProRAWEnabled = true
                }

                pOut.maxPhotoQualityPrioritization = .balanced
                if pOut.isZeroShutterLagSupported {
                    pOut.isZeroShutterLagEnabled = hasHighRAM
                }
                if pOut.isResponsiveCaptureSupported {
                    pOut.isResponsiveCaptureEnabled = true
                }
                if pOut.isFastCapturePrioritizationSupported {
                    pOut.isFastCapturePrioritizationEnabled = true
                }
                let angle = self.activeRotationAngle
                if let conn = pOut.connection(with: .video), conn.isVideoRotationAngleSupported(angle) {
                    conn.videoRotationAngle = angle
                }
            } else {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .warning,
                    "Unable to attach AVCapturePhotoOutput to session"
                )
            }

            captureSession.commitConfiguration()

            if #available(iOS 18.0, *) {
                self.configureHardwareCameraControlsIfSupported(session: captureSession, device: device)
            }

            let rawTypes = pOut.availableRawPhotoPixelFormatTypes
            let bayerAvail = rawTypes.contains { AVCapturePhotoOutput.isBayerRAWPixelFormat($0) }
            let proRawAvail = pOut.isAppleProRAWEnabled && rawTypes.contains { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }
            let supportedFlashModes = pOut.supportedFlashModes
            let flashAvailable = device.hasFlash && (supportedFlashModes.contains(.on) || supportedFlashModes.contains(.auto))
            let supportedModeNames = supportedFlashModes.map { Self.avFlashModeLabel($0) }.joined(separator: ",")
            var enforcesShutterAudio = false
            if #available(iOS 18.0, *) {
                enforcesShutterAudio = !pOut.isShutterSoundSuppressionSupported
            }

            self.isConfigured = true
            self.desiredRunning = true
            captureSession.startRunning()

            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .info,
                "AVCaptureSession configured & started (device=\(device.localizedName), tier=\(self.hardwareTier.rawValue), customExp=\(device.isExposureModeSupported(.custom)), lenses=[\(lensSummary)], bayerRAW=\(bayerAvail), proRAW=\(proRawAvail), zsl=\(pOut.isZeroShutterLagEnabled), responsive=\(pOut.isResponsiveCaptureEnabled), hasFlash=\(device.hasFlash), supportedFlash=[\(supportedModeNames)], thermal=\(ProcessInfo.processInfo.thermalState.rawValue))"
            )

            let initialStop = builtClassic.first(where: { $0.mm == 28 })
                ?? builtClassic.first(where: { $0.mm == 26 })
                ?? builtClassic.first(where: { $0.mm == 24 })
                ?? builtNative.first
                ?? AdaptiveFocalStop(id: "native_26", mm: 26, zoomFactor: 1.0, lensTag: "1×", isNativeOptical: true)

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isFlashSupported = flashAvailable
                self.systemEnforcesShutterSound = enforcesShutterAudio
                self.isBayerRAWSupported = bayerAvail
                self.isProRAWSupported = proRawAvail
                self.nativeFocalStops = builtNative
                self.classicFocalStops = builtClassic
                self.detectedLensSummary = lensSummary
                self.activeFocalStop = initialStop
                self.activePipelineLabel = self.hardwareTier == .highSpeedOptical
                    ? "OPTICAL"
                    : (bayerAvail ? "BAYER RAW" : (proRawAvail ? "ProRAW" : "OPTICAL"))
            }
        }
    }

    /// Computes exact 35mm-equivalent Native optical lens stops AND Classic street focal stops
    /// from the active virtual multi-camera device's physical lenses and switchOverVideoZoomFactors.
    private nonisolated static func buildAdaptiveFocalStops(
        for device: AVCaptureDevice
    ) -> (native: [AdaptiveFocalStop], classic: [AdaptiveFocalStop], wideZoom: CGFloat, summary: String) {
        let constituents = device.constituentDevices
        let switchFactors = device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }
        let hasUltraWide = constituents.contains { $0.deviceType == .builtInUltraWideCamera }
        let hasTele = constituents.contains { $0.deviceType == .builtInTelephotoCamera }

        // Determine native 1x main wide 35mm-equivalent focal length:
        // iPhone 14 Pro / 15 / 16 / 17 main cameras are 24mm eq; XS / 11 / 12 / 13 are 26mm eq.
        let wideBaseMM: Int = {
            let model = LaunchDiagnosticsLogger.deviceModel // e.g. "iPhone11,6" or "iPhone16,2"
            if model.hasPrefix("iPhone") {
                let majorStr = model.dropFirst(6).split(separator: ",").first ?? ""
                if let major = Int(majorStr), major >= 15 {
                    return 24
                }
            }
            return 26
        }()

        return buildAdaptiveFocalStops(
            hasUltraWide: hasUltraWide,
            hasTele: hasTele,
            wideBaseMM: wideBaseMM,
            switchFactors: switchFactors,
            minZoom: device.minAvailableVideoZoomFactor,
            maxZoom: device.maxAvailableVideoZoomFactor
        )
    }

    /// Pure testable focal-stop builder enforcing a strict 1-to-1 invariant:
    /// EVERY physical rear optical lens produces EXACTLY ONE red-dot stop (at its exact hardware zoomFactor),
    /// so a 2-lens phone (e.g. iPhone XS Max: 26mm + 52mm) NEVER lights up 3 red dots!
    nonisolated static func buildAdaptiveFocalStops(
        hasUltraWide: Bool,
        hasTele: Bool,
        wideBaseMM: Int,
        switchFactors: [CGFloat],
        minZoom: CGFloat,
        maxZoom: CGFloat
    ) -> (native: [AdaptiveFocalStop], classic: [AdaptiveFocalStop], wideZoom: CGFloat, summary: String) {
        // On Triple / DualWide devices, zoomFactor 1.0 = UltraWide (0.5x = 13mm), and switchFactors[0] (~2.0) = Wide 1x!
        // On Dual (XS Max Wide+Tele) or single Wide, zoomFactor 1.0 = Wide 1x!
        let wideZoom: CGFloat = (hasUltraWide && !switchFactors.isEmpty) ? switchFactors[0] : 1.0
        let teleZoom: CGFloat? = {
            if hasUltraWide && hasTele && switchFactors.count >= 2 {
                return switchFactors[1]
            } else if !hasUltraWide && hasTele && !switchFactors.isEmpty {
                return switchFactors[0]
            }
            return nil
        }()

        var nativeStops: [AdaptiveFocalStop] = []
        if hasUltraWide {
            nativeStops.append(
                AdaptiveFocalStop(id: "native_13", mm: 13, zoomFactor: 1.0, lensTag: "0.5×", isNativeOptical: true)
            )
        }
        nativeStops.append(
            AdaptiveFocalStop(id: "native_\(wideBaseMM)", mm: wideBaseMM, zoomFactor: wideZoom, lensTag: "1×", isNativeOptical: true)
        )
        var teleOpticalMM: Int? = nil
        if let tz = teleZoom {
            let mult = tz / wideZoom
            let teleMM = Int((Double(wideBaseMM) * Double(mult)).rounded())
            teleOpticalMM = teleMM
            let tag = String(format: "%.0f×", mult.rounded())
            nativeStops.append(
                AdaptiveFocalStop(id: "native_\(teleMM)", mm: teleMM, zoomFactor: tz, lensTag: tag, isNativeOptical: true)
            )
        }

        // Start classic wheel with ALL exact physical native stops (1 red dot per physical lens, exact hardware switchover zoom!)
        let maxUsableZoom = min(maxZoom, wideZoom * 5.2)
        var classicStops: [AdaptiveFocalStop] = nativeStops.map {
            AdaptiveFocalStop(
                id: "classic_\($0.mm)",
                mm: $0.mm,
                zoomFactor: $0.zoomFactor,
                lensTag: $0.lensTag,
                isNativeOptical: true
            )
        }

        // Add unmarked digital classic street focal stops (NEVER marked isNativeOptical!)
        for mm in [28, 35, 50, 75] {
            // Do not duplicate exact native focal length, or shadow a physical telephoto within ±3mm
            // (e.g. XS Max 52mm optical tele replaces digital 50mm; 15 Pro 77mm optical tele replaces digital 75mm)
            if mm == wideBaseMM { continue }
            if let teleMM = teleOpticalMM, abs(mm - teleMM) <= 3 { continue }
            let ratio = CGFloat(mm) / CGFloat(wideBaseMM)
            let z = wideZoom * ratio
            guard z >= minZoom && z <= maxUsableZoom else { continue }
            if mm >= 75 && teleZoom == nil { continue }
            let tag = String(format: "%.1f×", Double(ratio))
            classicStops.append(
                AdaptiveFocalStop(id: "classic_\(mm)", mm: mm, zoomFactor: z, lensTag: tag, isNativeOptical: false)
            )
        }
        classicStops.sort { $0.mm < $1.mm }

        let summary = nativeStops.map { "\($0.mm)mm (\($0.lensTag))" }.joined(separator: " · ")
        return (nativeStops, classicStops, wideZoom, summary)
    }

    /// Zero-sharpen linear DNG decoder via CoreImage CIRAWFilter:
    /// strips Apple local tone-mapping, detail enhancement, and sharpening while clamping anomalous
    /// ProRAW BaselineExposure spikes so Metal receives an authentic optical negative.
    /// Wrapped in autoreleasepool + cache flush to prevent 4 GB RAM (A12/A13) memory warnings & swap thrash.
    private nonisolated func decodeZeroSharpenRAW(dngData: Data, isProRAW: Bool, iso: Int) -> UIImage? {
        defer { rawDecodeContext.clearCaches() }
        return autoreleasepool {
            guard let rawFilter = CIRAWFilter(imageData: dngData, identifierHint: "com.adobe.raw-image") else {
                return UIImage(data: dngData)
            }
            rawFilter.localToneMapAmount = 0.0
            rawFilter.sharpnessAmount = 0.0
            rawFilter.detailAmount = 0.0
            rawFilter.boostAmount = 0.0
            rawFilter.boostShadowAmount = 0.0
            rawFilter.luminanceNoiseReductionAmount = (isProRAW || iso < 1200) ? 0.0 : 0.14
            rawFilter.colorNoiseReductionAmount = 0.15
            rawFilter.isGamutMappingEnabled = false
            rawFilter.isDraftModeEnabled = false
            // Guard against Apple ProRAW DNG BaselineExposure (+2.32 EV) highlight blowout anomaly
            if isProRAW && rawFilter.baselineExposure > 1.25 {
                rawFilter.baselineExposure = 1.25
            }
            guard let outputCI = rawFilter.outputImage,
                  let srgb = CGColorSpace(name: CGColorSpace.sRGB),
                  let cgImage = rawDecodeContext.createCGImage(outputCI, from: outputCI.extent, format: .RGBA8, colorSpace: srgb) else {
                return UIImage(data: dngData)
            }
            return UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)
        }
    }

    // MARK: - iOS 18+ Hardware Camera Control (Side Capacitive Dial for Film Stock & EV Bias)

    /// Dynamic 8-stock list aligned 1:1 with `FilmStock.builtInStocks` so iPhone 16/17 Camera Control
    /// indices never drift from the viewfinder's active film catalog.
    nonisolated static var hardwareFilmStockTitles: [String] {
        FilmStock.builtInStocks.map(\.code)
    }

    @available(iOS 18.0, *)
    private nonisolated func configureHardwareCameraControlsIfSupported(
        session captureSession: AVCaptureSession,
        device: AVCaptureDevice
    ) {
        guard captureSession.supportsControls else { return }
        do {
            try PlataObjCExceptionGuard.perform {
                captureSession.beginConfiguration()
                defer { captureSession.commitConfiguration() }
                for existing in captureSession.controls {
                    captureSession.removeControl(existing)
                }

                let stockTitles = Self.hardwareFilmStockTitles
                let filmPicker = AVCaptureIndexPicker("Film Stock", symbolName: "film", localizedIndexTitles: stockTitles)
                filmPicker.setActionQueue(DispatchQueue.main) { [weak self] index in
                    Task { @MainActor [weak self] in
                        guard let self, !self.quickSnapCaptureActive else { return }
                        HapticEngine.shared.filmLoadConfirm()
                        SoundEngine.shared.playFilmLoad()
                        self.onHardwareFilmIndexSelected?(index)
                    }
                }
                if captureSession.canAddControl(filmPicker) {
                    captureSession.addControl(filmPicker)
                }

                let minEV = max(device.minExposureTargetBias, -2.0)
                let maxEV = min(device.maxExposureTargetBias, 2.0)
                if minEV.isFinite, maxEV.isFinite, maxEV > minEV {
                    let evSlider = AVCaptureSlider("Exposure EV", symbolName: "plusminus", in: minEV...maxEV)
                    evSlider.setActionQueue(DispatchQueue.main) { [weak self] value in
                        Task { @MainActor [weak self] in
                            guard let self, !self.quickSnapCaptureActive else { return }
                            let snapped = ((value * 3.0).rounded() / 3.0)
                            self.setExposureBias(snapped)
                        }
                    }
                    if captureSession.canAddControl(evSlider) {
                        captureSession.addControl(evSlider)
                    }
                }

                captureSession.setControlsDelegate(self, queue: DispatchQueue.main)
            }
            LaunchDiagnosticsLogger.shared.log(category: "Camera", "Attached iOS 18+ hardware Camera Control (Film Picker + EV Slider)")
        } catch {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .warning,
                "Hardware Camera Control setup caught ObjC exception: \(error.localizedDescription)"
            )
        }
    }

    private nonisolated static func avFlashModeLabel(_ mode: AVCaptureDevice.FlashMode) -> String {
        switch mode {
        case .auto: return "AUTO"
        case .on:   return "ON"
        case .off:  return "OFF"
        @unknown default: return "UNKNOWN"
        }
    }
}

@available(iOS 18.0, *)
extension CameraSessionManager: AVCaptureSessionControlsDelegate {
    nonisolated func sessionControlsDidBecomeActive(_ session: AVCaptureSession) {}

    nonisolated func sessionControlsWillEnterFullscreenAppearance(_ session: AVCaptureSession) {
        Task { @MainActor [weak self] in
            self?.isCameraControlsFullscreen = true
        }
    }

    nonisolated func sessionControlsWillExitFullscreenAppearance(_ session: AVCaptureSession) {
        Task { @MainActor [weak self] in
            self?.isCameraControlsFullscreen = false
        }
    }

    nonisolated func sessionControlsDidBecomeInactive(_ session: AVCaptureSession) {
        Task { @MainActor [weak self] in
            self?.isCameraControlsFullscreen = false
        }
    }
}

extension CameraSessionManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        frameBridge.publish(pb)

        // On-demand Virtual ND linear frame collector (0 bytes idle RAM; active only during ~200ms daylight slow-shutter press)
        var shouldCollectVND = false
        vndLock.lock()
        if vndCollectingFrames && vndCollectedImages.count < vndTargetCount {
            shouldCollectVND = true
        }
        vndLock.unlock()
        if shouldCollectVND {
            // Materialize frame immediately into a detached CGImage so AVFoundation's CVPixelBuffer pool never starves!
            let detachedCI: CIImage? = autoreleasepool {
                let rawCI = CIImage(cvPixelBuffer: pb)
                guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
                      let cg = rawDecodeContext.createCGImage(rawCI, from: rawCI.extent, format: .RGBA8, colorSpace: srgb) else {
                    return nil
                }
                return CIImage(cgImage: cg)
            }
            if let snap = detachedCI {
                vndLock.lock()
                if vndCollectingFrames && vndCollectedImages.count < vndTargetCount {
                    vndCollectedImages.append(snap)
                }
                let reached = vndCollectedImages.count >= vndTargetCount
                vndLock.unlock()
                if reached {
                    finalizeVirtualNDBurstIfNeeded(force: false)
                }
            }
        }

        let now = CFAbsoluteTimeGetCurrent()

        // Live damped auto-ISO metering loop when classic manual Shutter Speed Priority (Tv != A) is engaged (6 Hz).
        // Skipped whenever iOS 27+ native Shutter Priority manages ISO/aperture directly, or if custom exposure
        // was latched as unsupported/blocked on this device.
        let tvMode = activeShutterModeUnsafe
        if let targetSec = tvMode.targetDurationSeconds,
           !hardwareCustomExposureBlockedUnsafe,
           !nativeShutterPriorityActiveUnsafe,
           now - lastTvMeterTimestamp >= 0.16,
           let dev = self.videoDevice,
           dev.isExposureModeSupported(.custom) {
            lastTvMeterTimestamp = now
            let offset = dev.exposureTargetOffset
            let desiredError = targetEVBiasUnsafe - offset
            if offset.isFinite && abs(desiredError) > 0.08 {
                let minISO = dev.activeFormat.minISO
                let maxISO = dev.activeFormat.maxISO
                let minDur = max(CMTimeGetSeconds(dev.activeFormat.minExposureDuration), 1e-6)
                let maxDur = max(CMTimeGetSeconds(dev.activeFormat.maxExposureDuration), minDur)
                let clampedTargetDur = min(max(targetSec, minDur), maxDur)
                let rawCurDur = CMTimeGetSeconds(dev.exposureDuration)
                let curDur = (rawCurDur.isFinite && rawCurDur > 0) ? max(rawCurDur, minDur) : minDur
                let rawCurISO = dev.iso
                let curISO = (rawCurISO.isFinite && rawCurISO > 0) ? max(rawCurISO, minISO) : minISO
                let factor = pow(2.0, Double(max(-1.2, min(1.2, desiredError * 0.45))))
                let idealISOAtTargetDur = Float(Double(curISO) * (curDur / clampedTargetDur) * factor)
                let overexposed = tvMode.isMotionBlurStop && (idealISOAtTargetDur < minISO * 0.72)
                needsVirtualNDUnsafe = overexposed
                let nextISO = min(max(idealISOAtTargetDur.isFinite ? idealISOAtTargetDur : minISO, minISO), maxISO)
                let nextDur: Double = overexposed
                    ? min(max(curDur * factor, minDur), clampedTargetDur)
                    : clampedTargetDur
                sessionQueue.async { [weak self] in
                    guard let self, let liveDev = self.videoDevice,
                          self.activeShutterModeUnsafe == tvMode,
                          !self.hardwareCustomExposureBlockedUnsafe,
                          !self.nativeShutterPriorityActiveUnsafe,
                          liveDev.isExposureModeSupported(.custom) else { return }
                    Self.withLockedDevice(liveDev, actionLabel: "Tv auto-ISO loop") { lockedDev in
                        let outcome = Self.applySafeCustomExposure(
                            device: lockedDev,
                            targetSeconds: nextDur,
                            targetISO: nextISO,
                            preferNativeShutterPriority: false
                        )
                        switch outcome {
                        case .appliedNativeShutterPriority:
                            self.nativeShutterPriorityActiveUnsafe = true
                            Self.applySafeExposureTargetBias(device: lockedDev, bias: self.targetEVBiasUnsafe)
                        case .appliedManualDurationAndISO:
                            break
                        case .unsupported, .failedObjCException:
                            if case .failedObjCException(let reason) = outcome {
                                self.hardwareCustomExposureBlockedUnsafe = true
                                LaunchDiagnosticsLogger.shared.log(
                                    category: "Camera",
                                    level: .warning,
                                    "Tv metering loop caught ObjC exception — latching safe AE fallback: \(reason)"
                                )
                            }
                            let useVirtualND = tvMode.isMotionBlurStop
                            self.needsVirtualNDUnsafe = useVirtualND
                            Self.applySafeExposureMode(device: lockedDev, mode: .continuousAutoExposure)
                            Self.applySafeExposureTargetBias(device: lockedDev, bias: self.targetEVBiasUnsafe)
                            Task { @MainActor [weak self] in
                                self?.isVirtualNDActive = useVirtualND
                            }
                        }
                    }
                }
                Task { @MainActor [weak self] in
                    if self?.isVirtualNDActive != overexposed {
                        self?.isVirtualNDActive = overexposed
                    }
                }
            }
        }

        // Throttle telemetry updates to 4 Hz so SwiftUI never churns at camera framerate
        guard now - lastTelemetryTimestamp >= 0.25 else { return }
        lastTelemetryTimestamp = now

        let isoVal: Int?
        let shutterText: String?
        let exposureSec: Double?
        let meter: Double?
        if let dev = self.videoDevice {
            let rawISO = dev.iso
            isoVal = (rawISO.isFinite && rawISO > 0 && rawISO < Float(Int.max / 2)) ? Int(rawISO.rounded()) : nil
            let sec = CMTimeGetSeconds(dev.exposureDuration)
            let validSec = sec.isFinite && sec > 1e-6
            exposureSec = validSec ? sec : nil
            let aperture = Double(dev.lensAperture)
            let illumination = (validSec && rawISO.isFinite && rawISO > 0 && aperture.isFinite && aperture > 0)
                ? (aperture * aperture * 100.0 / (sec * Double(rawISO)))
                : .nan
            // Quantize at the existing telemetry cadence; never drive SwiftUI at camera-frame speed.
            meter = illumination.isFinite && illumination > 0 ? (log2(illumination) * 8).rounded() / 8 : nil
            if validSec && sec < 1.0 {
                let denom = min(max(1.0, (1.0 / sec).rounded()), 100_000.0)
                shutterText = "1/\(Int(denom))s"
            } else if validSec && sec >= 1.0 {
                shutterText = String(format: "%.1fs", min(sec, 60.0))
            } else {
                shutterText = nil
            }
        } else {
            isoVal = nil
            shutterText = nil
            exposureSec = nil
            meter = nil
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            if let isoVal, self.currentISO != isoVal { self.currentISO = isoVal }
            if let shutterText, self.shutterLabel != shutterText { self.shutterLabel = shutterText }
            if let exposureSec, self.currentExposureSeconds != exposureSec { self.currentExposureSeconds = exposureSec }
            if self.opticalMeterEV100 != meter { self.opticalMeterEV100 = meter }
        }
    }
}

extension CameraSessionManager: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(_ output: AVCapturePhotoOutput,
                                 didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        // A final callback without a processing callback still terminates the request.
        finishPhoto(resolvedSettings.uniqueID, nil, waitingOnly: true)
    }

    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let captureID = photo.resolvedSettings.uniqueID
        guard let pending = pendingLock.withLock({ () -> PendingPhotoCapture? in
            guard let item = pendingCaptures[captureID], decoding.insert(captureID).inserted else { return nil }
            return item
        }) else { return }

        if let error {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .error,
                "Photo capture error #\(captureID): \(error.localizedDescription)"
            )
            finishPhoto(captureID, nil)
            return
        }

        // Extract raw bytes immediately on AVFoundation callback queue (<2ms),
        // then offload heavy CIRAWFilter demosaic + UIImage decoding to rawDecodeQueue
        // so the camera hardware can immediately accept the next shot with zero stall!
        let data = photo.fileDataRepresentation()
        let byteCount = data?.count ?? 0
        let wasRaw = pending.isRaw || photo.isRawPhoto
        let wasProRaw = pending.isProRaw
        let capturedISO = pending.iso
        let tag = pending.pipelineTag
        let fbReason = pending.fallbackReason

        rawDecodeQueue.async { [self] in
            let decodedImage: UIImage?
            if let data {
                if wasRaw {
                    decodedImage = self.decodeZeroSharpenRAW(dngData: data, isProRAW: wasProRaw, iso: capturedISO)
                } else {
                    decodedImage = UIImage(data: data)
                }
            } else {
                decodedImage = nil
            }

            let bundle: CapturedNegativeBundle? = decodedImage.map { img in
                CapturedNegativeBundle(
                    negativeImage: img,
                    rawDNGData: wasRaw ? data : nil,
                    usedRawPipeline: wasRaw,
                    pipelineTag: tag,
                    fallbackReason: fbReason,
                    cameraJPEG: wasRaw ? nil : data.flatMap { CameraJPEGVaultPayload(validating: $0) }
                )
            }

            if let bundle {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .info,
                    "Photo capture completed #\(captureID) [\(bundle.pipelineTag)] (\(byteCount) bytes, \(Int(bundle.negativeImage.size.width))x\(Int(bundle.negativeImage.size.height)), rawDNG=\(bundle.rawDNGData != nil), vaultJPEG=\(bundle.cameraJPEG != nil))"
                )
            } else {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .error,
                    "Photo capture #\(captureID) completed with unreadable image data (\(byteCount) bytes)"
                )
            }
            self.finishPhoto(captureID, bundle)
        }
    }
}
