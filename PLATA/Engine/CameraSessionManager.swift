import AVFoundation
import CoreImage
import Foundation
import os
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

    // The system permission sheet may outlive the screen that presented it.
    // Keep UI intent on MainActor, separate from desiredRunning on sessionQueue.
    private var wantsCamera = false
    private var requestingVideoAccess = false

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
    private struct UncheckedDeviceBox: @unchecked Sendable {
        var device: AVCaptureDevice?
    }

    /// Active camera device — mutated EXCLUSIVELY on `sessionQueue`, atomically snapshotted by `framesQueue`.
    private let videoDeviceLock = OSAllocatedUnfairLock<UncheckedDeviceBox>(initialState: UncheckedDeviceBox(device: nil))
    private nonisolated(unsafe) var isConfigured: Bool = false
    /// Explicit session intent tracked strictly on `sessionQueue` so interruptions/foregrounding
    /// never restart the camera after the user paused or entered Darkroom/Print Room.
    private nonisolated(unsafe) var desiredRunning: Bool = false
    private nonisolated(unsafe) var isFrontCameraUnsafe: Bool = false
    private nonisolated(unsafe) var activeInterfaceOrientation: UIInterfaceOrientation = .portrait
    private nonisolated(unsafe) var activeRotationAngle: CGFloat = 90
    private nonisolated(unsafe) var physicalCaptureOrientation: UIInterfaceOrientation? = nil
    private nonisolated(unsafe) var lastTelemetryTimestamp: CFTimeInterval = 0
    private nonisolated(unsafe) var lastTvMeterTimestamp: CFTimeInterval = 0
    /// Single-writer exposure control state: mutated EXCLUSIVELY on `sessionQueue`, read via atomic snapshot
    /// on `framesQueue` / `MainActor`. Every device switch, shutter-mode change, or EV change bumps `epoch`.
    private let exposureStateLock = OSAllocatedUnfairLock<ExposureControlState>(initialState: ExposureControlState())
    /// Highest exposure epoch published to `@MainActor` (`isVirtualNDActive`) so out-of-order UI tasks are ignored.
    private var latestPublishedExposureEpoch: UInt64 = 0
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
                newDevice = backTypes.lazy.compactMap { AVCaptureDevice.default($0, for: .video, position: .back) }.first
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
            var switchedInputOK = false
            do {
                try PlataObjCExceptionGuard.performTransaction(
                    begin: { captureSession.beginConfiguration() },
                    body: {
                        if captureSession.canSetSessionPreset(.photo) {
                            captureSession.sessionPreset = .photo
                        }
                        for existing in previousInputs {
                            captureSession.removeInput(existing)
                        }
                        if captureSession.canAddInput(newInput) {
                            captureSession.addInput(newInput)
                            self.setVideoDeviceOnSessionQueue(device)
                            switchedInputOK = true
                        } else {
                            // Roll back cleanly so session NEVER ends up with zero inputs (frozen preview!)
                            for prev in previousInputs where captureSession.canAddInput(prev) {
                                captureSession.addInput(prev)
                            }
                            return
                        }

                        let angle = Self.videoRotationAngle(for: self.activeInterfaceOrientation, isFrontCamera: targetFront)
                        self.activeRotationAngle = angle
                        if let vConn = vOut.connection(with: .video) {
                            vConn.isEnabled = true
                            _ = try? PlataObjCExceptionGuard.setVideoRotationAngle(angle, on: vConn)
                            _ = try? PlataObjCExceptionGuard.setVideoMirrored(targetFront, on: vConn)
                        }
                        if let pConn = pOut.connection(with: .video) {
                            pConn.isEnabled = true
                            _ = try? PlataObjCExceptionGuard.setVideoRotationAngle(angle, on: pConn)
                            _ = try? PlataObjCExceptionGuard.setVideoMirrored(false, on: pConn)
                        }
                    },
                    commit: { captureSession.commitConfiguration() }
                )
            } catch {
                switchedInputOK = false
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .warning,
                    "toggleCameraPosition transaction caught ObjC exception: \(error.localizedDescription)"
                )
            }
            if !switchedInputOK {
                LaunchDiagnosticsLogger.shared.log(category: "Camera", level: .warning, "canAddInput failed for \(targetFront ? "front" : "back") — rolled back to previous camera")
                Task { @MainActor [weak self] in
                    self?.isFrontCamera = !targetFront
                    self?.isFrontCameraUnsafe = !targetFront
                    completion?()
                }
                return
            }

            // Crucial: guarantee live frame delivery resumes if iOS paused/interrupted session during backgrounding or rapid flip!
            if self.desiredRunning && !captureSession.isRunning {
                captureSession.startRunning()
                LaunchDiagnosticsLogger.shared.log(category: "Camera", level: .info, "AVCaptureSession restarted after lens switch -> \(targetFront ? "FRONT" : "BACK")")
            }

            let supportedFlashModes = pOut.supportedFlashModes
            let flashAvailable = device.hasFlash && (supportedFlashModes.contains(.on) || supportedFlashModes.contains(.auto))

            if targetFront {
                let frontStop = AdaptiveFocalStop(id: "front_24", mm: 24, zoomFactor: 1.0, lensTag: "1×", isNativeOptical: true)
                let switchedDeviceID = device.uniqueID
                let (evBias, switchEpoch) = self.exposureStateLock.withLock { state -> (Float, UInt64) in
                    state.resetForDeviceSwitch(deviceUniqueID: switchedDeviceID, resetShutterToAuto: true)
                    return (state.evBias, state.epoch)
                }
                Self.withLockedDevice(device, actionLabel: "front lens switch") { dev in
                    Self.applySafeZoomFactor(device: dev, zoomFactor: dev.minAvailableVideoZoomFactor)
                    Self.applySafeExposureMode(device: dev, mode: .continuousAutoExposure)
                    Self.applySafeExposureTargetBias(device: dev, bias: evBias)
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isFlashSupported = flashAvailable
                    self.activeFocalStop = frontStop
                    self.shutterSpeedMode = .auto
                    self.publishVirtualNDIfCurrent(false, epoch: switchEpoch, deviceUniqueID: switchedDeviceID)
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
                let switchedDeviceID = device.uniqueID
                let (evBias, switchEpoch) = self.exposureStateLock.withLock { state -> (Float, UInt64) in
                    state.resetForDeviceSwitch(deviceUniqueID: switchedDeviceID, resetShutterToAuto: true)
                    return (state.evBias, state.epoch)
                }
                Self.withLockedDevice(device, actionLabel: "back lens switch") { dev in
                    let initZoom = min(max(desiredZoom, dev.minAvailableVideoZoomFactor), min(dev.maxAvailableVideoZoomFactor, 12.0))
                    Self.applySafeZoomFactor(device: dev, zoomFactor: initZoom)
                    Self.applySafeExposureMode(device: dev, mode: .continuousAutoExposure)
                    Self.applySafeExposureTargetBias(device: dev, bias: evBias)
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isFlashSupported = flashAvailable
                    self.nativeFocalStops = builtNative
                    self.classicFocalStops = builtClassic
                    self.detectedLensSummary = lensSummary
                    self.activeFocalStop = targetStop
                    self.shutterSpeedMode = .auto
                    self.publishVirtualNDIfCurrent(false, epoch: switchEpoch, deviceUniqueID: switchedDeviceID)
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

    private nonisolated func setVideoDeviceOnSessionQueue(_ device: AVCaptureDevice?) {
        let box = UncheckedDeviceBox(device: device)
        videoDeviceLock.withLock { $0 = box }
    }

    private nonisolated func currentVideoDevice() -> AVCaptureDevice? {
        videoDeviceLock.withLock { $0 }.device
    }

    @discardableResult
    func publishVirtualNDIfCurrent(_ active: Bool, epoch: UInt64, deviceUniqueID: String) -> Bool {
        let current = exposureStateLock.withLock { $0 }
        guard current.epoch == epoch,
              current.deviceUniqueID == deviceUniqueID,
              epoch >= latestPublishedExposureEpoch else {
            return false
        }
        latestPublishedExposureEpoch = epoch
        if isVirtualNDActive != active {
            isVirtualNDActive = active
        }
        return true
    }

    @discardableResult
    func publishTelemetryIfCurrent(
        isoVal: Int?,
        shutterText: String?,
        exposureSec: Double?,
        meter: Double?,
        epoch: UInt64,
        deviceUniqueID: String
    ) -> Bool {
        let current = exposureStateLock.withLock { $0 }
        guard current.epoch == epoch,
              current.deviceUniqueID == deviceUniqueID else {
            return false
        }
        if let isoVal, currentISO != isoVal { currentISO = isoVal }
        if let shutterText, shutterLabel != shutterText { shutterLabel = shutterText }
        if let exposureSec, currentExposureSeconds != exposureSec { currentExposureSeconds = exposureSec }
        if opticalMeterEV100 != meter { opticalMeterEV100 = meter }
        return true
    }

    /// Deterministic test hook allowing unit tests to advance `ExposureControlState` and verify MainActor gating.
    @discardableResult
    nonisolated func mutateExposureStateForTesting<R: Sendable>(
        _ mutate: @Sendable (inout ExposureControlState) -> R
    ) -> R {
        exposureStateLock.withLock { state in
            mutate(&state)
        }
    }

    func setAdaptiveFocalStop(_ stop: AdaptiveFocalStop) {
        activeFocalStop = stop
        LaunchDiagnosticsLogger.shared.log(
            category: "Camera",
            "Adaptive focal stop set to \(stop.fullLabel) (zoom=\(String(format: "%.2f", stop.zoomFactor))x, native=\(stop.isNativeOptical))"
        )
        sessionQueue.async { [weak self] in
            guard let dev = self?.currentVideoDevice() else { return }
            Self.withLockedDevice(dev, actionLabel: "zoom factor update") { lockedDev in
                let minZ = lockedDev.minAvailableVideoZoomFactor
                let maxZ = min(lockedDev.maxAvailableVideoZoomFactor, 12.0)
                guard minZ.isFinite, maxZ.isFinite, maxZ >= minZ else { return }
                let clampedZoom = min(max(stop.zoomFactor, minZ), maxZ)
                Self.applySafeZoomFactor(device: lockedDev, zoomFactor: clampedZoom)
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

    /// Unified outcome returned by `applySafeCustomExposure` and consumed by all three paths
    /// (`setShutterSpeedMode`, `setExposureBias`, and the 6 Hz metering loop).
    enum CustomExposureApplyOutcome: Equatable, Sendable {
        case appliedNativeShutterPriority
        case appliedManualDurationAndISO
        case unsupported
        case failedObjCException(String)
    }

    /// Hardware and UI side effects prescribed by `ExposureControlState.reduceCustomExposureOutcome`.
    struct ExposureOutcomeResolution: Equatable, Sendable {
        let shouldApplyContinuousAutoExposure: Bool
        let shouldApplyExposureTargetBias: Bool
        let virtualNDActive: Bool
        let exceptionWarningReason: String?
        let shouldLogUnsupportedInfo: Bool
    }

    /// Immutable metering intent generated on `framesQueue` and validated on `sessionQueue`
    /// against both monotonic `epoch` and `deviceUniqueID` before any hardware or UI write.
    struct TvMeteringTicket: Equatable, Sendable {
        let deviceUniqueID: String
        let shutterMode: ShutterSpeedMode
        let epoch: UInt64
        let targetSeconds: Double
        let targetISO: Float
        let overexposed: Bool
    }

    /// Single-writer exposure state owned exclusively by `sessionQueue`.
    /// `framesQueue` and `MainActor` only read atomic snapshots; every device switch,
    /// shutter-mode change, or EV change bumps `epoch` to invalidate in-flight metering tickets.
    struct ExposureControlState: Equatable, Sendable {
        var deviceUniqueID: String = ""
        var shutterMode: ShutterSpeedMode = .auto
        var evBias: Float = 0.0
        var needsVirtualND: Bool = false
        var hardwareCustomExposureBlocked: Bool = false
        var nativeShutterPriorityActive: Bool = false
        var epoch: UInt64 = 0

        mutating func resetForDeviceSwitch(deviceUniqueID: String, resetShutterToAuto: Bool) {
            self.deviceUniqueID = deviceUniqueID
            if resetShutterToAuto {
                self.shutterMode = .auto
            }
            self.needsVirtualND = false
            self.hardwareCustomExposureBlocked = false
            self.nativeShutterPriorityActive = false
            self.epoch &+= 1
        }

        mutating func setShutterMode(_ mode: ShutterSpeedMode) -> UInt64 {
            self.shutterMode = mode
            if mode == .auto {
                self.needsVirtualND = false
                self.nativeShutterPriorityActive = false
            }
            self.epoch &+= 1
            return self.epoch
        }

        mutating func setEVBias(_ bias: Float) -> UInt64 {
            self.evBias = bias
            self.epoch &+= 1
            return self.epoch
        }

        func shouldAcceptMeteringTicket(_ ticket: TvMeteringTicket, currentDeviceUniqueID: String) -> Bool {
            guard !hardwareCustomExposureBlocked,
                  !nativeShutterPriorityActive,
                  !deviceUniqueID.isEmpty,
                  epoch == ticket.epoch,
                  deviceUniqueID == ticket.deviceUniqueID,
                  currentDeviceUniqueID == ticket.deviceUniqueID,
                  shutterMode == ticket.shutterMode,
                  shutterMode != .auto else {
                return false
            }
            return true
        }

        mutating func reduceCustomExposureOutcome(
            _ outcome: CustomExposureApplyOutcome,
            mode: ShutterSpeedMode,
            overexposed: Bool
        ) -> ExposureOutcomeResolution {
            switch outcome {
            case .appliedNativeShutterPriority:
                self.nativeShutterPriorityActive = true
                self.needsVirtualND = overexposed
                return ExposureOutcomeResolution(
                    shouldApplyContinuousAutoExposure: false,
                    shouldApplyExposureTargetBias: true,
                    virtualNDActive: overexposed,
                    exceptionWarningReason: nil,
                    shouldLogUnsupportedInfo: false
                )
            case .appliedManualDurationAndISO:
                self.nativeShutterPriorityActive = false
                self.needsVirtualND = overexposed
                return ExposureOutcomeResolution(
                    shouldApplyContinuousAutoExposure: false,
                    shouldApplyExposureTargetBias: false,
                    virtualNDActive: overexposed,
                    exceptionWarningReason: nil,
                    shouldLogUnsupportedInfo: false
                )
            case .unsupported:
                self.nativeShutterPriorityActive = false
                let useVirtualND = mode.isMotionBlurStop
                self.needsVirtualND = useVirtualND
                return ExposureOutcomeResolution(
                    shouldApplyContinuousAutoExposure: true,
                    shouldApplyExposureTargetBias: true,
                    virtualNDActive: useVirtualND,
                    exceptionWarningReason: nil,
                    shouldLogUnsupportedInfo: true
                )
            case .failedObjCException(let reason):
                self.hardwareCustomExposureBlocked = true
                self.nativeShutterPriorityActive = false
                let useVirtualND = mode.isMotionBlurStop
                self.needsVirtualND = useVirtualND
                return ExposureOutcomeResolution(
                    shouldApplyContinuousAutoExposure: true,
                    shouldApplyExposureTargetBias: true,
                    virtualNDActive: useVirtualND,
                    exceptionWarningReason: reason,
                    shouldLogUnsupportedInfo: false
                )
            }
        }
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

    /// Acquires `lockForConfiguration()` via pure ObjC guard and always unlocks via `defer`.
    /// All AVFoundation hardware mutations inside `body` must invoke pure ObjC `PlataObjCExceptionGuard`
    /// methods so Objective-C `NSException`s never unwind across Swift frames.
    @discardableResult
    private nonisolated static func withLockedDevice(
        _ device: AVCaptureDevice,
        category: String = "Camera",
        actionLabel: String,
        _ body: (AVCaptureDevice) -> Void
    ) -> Bool {
        do {
            try PlataObjCExceptionGuard.lockDevice(forConfiguration: device)
        } catch {
            LaunchDiagnosticsLogger.shared.log(
                category: category,
                level: .warning,
                "\(actionLabel) lock failed: \(error.localizedDescription)"
            )
            return false
        }
        defer { PlataObjCExceptionGuard.unlockDevice(forConfiguration: device) }
        body(device)
        return true
    }

    private nonisolated static func applySafeZoomFactor(
        device: AVCaptureDevice,
        zoomFactor: CGFloat
    ) {
        let minZ = device.minAvailableVideoZoomFactor
        let maxZ = device.maxAvailableVideoZoomFactor
        guard minZ.isFinite, maxZ.isFinite, maxZ >= minZ else { return }
        let safeZoom = min(max(zoomFactor.isFinite ? zoomFactor : minZ, minZ), maxZ)
        do {
            try PlataObjCExceptionGuard.setVideoZoomFactor(safeZoom, on: device)
        } catch {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .warning,
                "setVideoZoomFactor(\(safeZoom)) caught ObjC exception: \(error.localizedDescription)"
            )
        }
    }

    /// Safely sets `exposureMode` only when supported, via pure ObjC `@try / @catch`.
    private nonisolated static func applySafeExposureMode(
        device: AVCaptureDevice,
        mode: AVCaptureDevice.ExposureMode
    ) {
        guard device.isExposureModeSupported(mode) else { return }
        do {
            try PlataObjCExceptionGuard.setExposureMode(mode, on: device)
        } catch {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .warning,
                "setExposureMode(\(mode.rawValue)) caught ObjC exception: \(error.localizedDescription)"
            )
        }
    }

    /// Clamps EV bias strictly within `[minExposureTargetBias, maxExposureTargetBias]` via pure ObjC `@try / @catch`.
    private nonisolated static func applySafeExposureTargetBias(
        device: AVCaptureDevice,
        bias: Float
    ) {
        let minB = device.minExposureTargetBias
        let maxB = device.maxExposureTargetBias
        guard minB.isFinite, maxB.isFinite, maxB >= minB else { return }
        let safeBias = min(max(bias.isFinite ? bias : 0, minB), maxB)
        do {
            try PlataObjCExceptionGuard.setExposureTargetBias(safeBias, on: device)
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
    ///   `activeFormat.supportsExposureModeCustom(lensAperture:duration:iso:)` through pure ObjC `@try/@catch`
    ///   BEFORE calling `setExposureModeCustom(...)` and prefers native Shutter Priority
    ///   (`autoLensAperture` + locked `duration` + `autoISO`), avoiding `NSInvalidArgumentException` on virtual multi-cams.
    /// - All AVFoundation calls run directly inside pure ObjC `@try/@catch` so no exception ever unwinds Swift.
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
            var supportsNativeTvObjC: ObjCBool = false
            do {
                try PlataObjCExceptionGuard.querySupportsCustomExposure(
                    on: format,
                    lensAperture: AVCaptureDevice.autoLensAperture,
                    duration: safeCM,
                    iso: AVCaptureDevice.autoISO,
                    outSupported: &supportsNativeTvObjC
                )
            } catch {
                return .failedObjCException(error.localizedDescription)
            }
            var supportsManualLockedObjC: ObjCBool = false
            do {
                try PlataObjCExceptionGuard.querySupportsCustomExposure(
                    on: format,
                    lensAperture: AVCaptureDevice.currentLensAperture,
                    duration: safeCM,
                    iso: safeISO,
                    outSupported: &supportsManualLockedObjC
                )
            } catch {
                return .failedObjCException(error.localizedDescription)
            }
            let strategy = resolveCustomExposureStrategy(
                supportsCustomMode: true,
                isBlockedByRuntimeException: false,
                preferNativeShutterPriority: preferNativeShutterPriority,
                supportsNativeShutterPriority: supportsNativeTvObjC.boolValue,
                supportsManualDurationAndISO: supportsManualLockedObjC.boolValue
            )
            switch strategy {
            case .nativeShutterPriority:
                do {
                    try PlataObjCExceptionGuard.setCustomExposureLensAperture(
                        AVCaptureDevice.autoLensAperture,
                        duration: safeCM,
                        iso: AVCaptureDevice.autoISO,
                        on: device
                    )
                    return .appliedNativeShutterPriority
                } catch {
                    return .failedObjCException(error.localizedDescription)
                }
            case .manualDurationAndISO:
                do {
                    try PlataObjCExceptionGuard.setCustomExposureDuration(safeCM, iso: safeISO, on: device)
                    return .appliedManualDurationAndISO
                } catch {
                    return .failedObjCException(error.localizedDescription)
                }
            case .virtualNDAndAutoExposure:
                return .unsupported
            }
        } else {
            do {
                try PlataObjCExceptionGuard.setCustomExposureDuration(safeCM, iso: safeISO, on: device)
                return .appliedManualDurationAndISO
            } catch {
                return .failedObjCException(error.localizedDescription)
            }
        }
    }

    /// Unified sessionQueue reducer shared by `setShutterSpeedMode`, `setExposureBias`, and the 6 Hz metering loop.
    private nonisolated func applyCustomExposureOutcomeOnSessionQueue(
        _ outcome: CustomExposureApplyOutcome,
        device: AVCaptureDevice,
        mode: ShutterSpeedMode,
        overexposed: Bool,
        epoch: UInt64,
        sourceLabel: String
    ) {
        let (resolution, evBias) = exposureStateLock.withLock { state -> (ExposureOutcomeResolution, Float) in
            let res = state.reduceCustomExposureOutcome(outcome, mode: mode, overexposed: overexposed)
            return (res, state.evBias)
        }
        if let reason = resolution.exceptionWarningReason {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .warning,
                "\(sourceLabel) caught ObjC exception — latching safe AE/Virtual ND fallback: \(reason)"
            )
        } else if resolution.shouldLogUnsupportedInfo {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                "\(sourceLabel) unsupported by active format — safe-routed to AE/Virtual ND"
            )
        }
        if resolution.shouldApplyContinuousAutoExposure {
            Self.applySafeExposureMode(device: device, mode: .continuousAutoExposure)
        }
        if resolution.shouldApplyExposureTargetBias {
            Self.applySafeExposureTargetBias(device: device, bias: evBias)
        }
        let nextVirtualND = resolution.virtualNDActive
        let deviceID = device.uniqueID
        Task { @MainActor [weak self] in
            self?.publishVirtualNDIfCurrent(nextVirtualND, epoch: epoch, deviceUniqueID: deviceID)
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
        if prev != mode {
            LaunchDiagnosticsLogger.shared.log(category: "Camera", "Shutter Priority (Tv) mode set to \(mode.rawValue)")
        }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let snapshot = self.exposureStateLock.withLock { state -> ExposureControlState in
                _ = state.setShutterMode(mode)
                return state
            }
            guard let dev = self.currentVideoDevice() else {
                Task { @MainActor [weak self] in
                    self?.publishVirtualNDIfCurrent(false, epoch: snapshot.epoch, deviceUniqueID: snapshot.deviceUniqueID)
                }
                return
            }
            Self.withLockedDevice(dev, actionLabel: "Shutter priority \(mode.rawValue)") { lockedDev in
                if let targetSec = mode.targetDurationSeconds {
                    if lockedDev.isExposureModeSupported(.custom) && !snapshot.hardwareCustomExposureBlocked {
                        let minDur = max(CMTimeGetSeconds(lockedDev.activeFormat.minExposureDuration), 1e-6)
                        let maxDur = max(CMTimeGetSeconds(lockedDev.activeFormat.maxExposureDuration), minDur)
                        let clampedSec = min(max(targetSec, minDur), maxDur)
                        let rawCurSec = CMTimeGetSeconds(lockedDev.exposureDuration)
                        let curSec = (rawCurSec.isFinite && rawCurSec > 0) ? max(rawCurSec, minDur) : minDur
                        let minISO = lockedDev.activeFormat.minISO
                        let maxISO = lockedDev.activeFormat.maxISO
                        let rawCurISO = lockedDev.iso
                        let curISO = (rawCurISO.isFinite && rawCurISO > 0) ? max(rawCurISO, minISO) : minISO
                        let evScale = pow(2.0, Double(snapshot.evBias))
                        let estimatedISO = Float((Double(curISO) * (curSec / clampedSec)) * evScale)
                        let clampedISO = min(max(estimatedISO.isFinite ? estimatedISO : minISO, minISO), maxISO)
                        let overexposed = mode.isMotionBlurStop && (estimatedISO < minISO * 0.45)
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
                        self.applyCustomExposureOutcomeOnSessionQueue(
                            outcome,
                            device: lockedDev,
                            mode: mode,
                            overexposed: overexposed,
                            epoch: snapshot.epoch,
                            sourceLabel: "Shutter \(mode.rawValue)"
                        )
                    } else {
                        // Virtual multi-cam / blocked device: route via unified unsupported reducer.
                        self.applyCustomExposureOutcomeOnSessionQueue(
                            .unsupported,
                            device: lockedDev,
                            mode: mode,
                            overexposed: mode.isMotionBlurStop,
                            epoch: snapshot.epoch,
                            sourceLabel: "Shutter \(mode.rawValue) (customExp=\(lockedDev.isExposureModeSupported(.custom)), blocked=\(snapshot.hardwareCustomExposureBlocked))"
                        )
                    }
                } else {
                    Self.applySafeExposureMode(device: lockedDev, mode: .continuousAutoExposure)
                    Self.applySafeExposureTargetBias(device: lockedDev, bias: snapshot.evBias)
                    let deviceID = lockedDev.uniqueID
                    Task { @MainActor [weak self] in
                        self?.publishVirtualNDIfCurrent(false, epoch: snapshot.epoch, deviceUniqueID: deviceID)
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
            guard let dev = self?.currentVideoDevice() else { return }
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
    /// Records physical gravity orientation for `photoOutput` ONLY in Standard (portrait-skeleton) mode,
    /// leaving `videoOutput` preview locked to portrait while keeping saved JPEG/DNG upright.
    func setPhysicalCaptureOrientation(_ orientation: UIInterfaceOrientation?) {
        sessionQueue.async { [weak self] in
            self?.physicalCaptureOrientation = orientation
        }
    }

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
            if let vConn = self.videoOutput.connection(with: .video) {
                if let rotErr = { () -> Error? in
                    do { try PlataObjCExceptionGuard.setVideoRotationAngle(targetAngle, on: vConn); return nil } catch { return error }
                }() {
                    LaunchDiagnosticsLogger.shared.log(category: "Camera", level: .warning, "videoOutput videoRotationAngle(\(targetAngle)) caught ObjC exception: \(rotErr.localizedDescription)")
                }
                _ = try? PlataObjCExceptionGuard.setVideoMirrored(self.isFrontCameraUnsafe, on: vConn)
            }
            if let pConn = self.photoOutput.connection(with: .video) {
                if let rotErr = { () -> Error? in
                    do { try PlataObjCExceptionGuard.setVideoRotationAngle(targetAngle, on: pConn); return nil } catch { return error }
                }() {
                    LaunchDiagnosticsLogger.shared.log(category: "Camera", level: .warning, "photoOutput videoRotationAngle(\(targetAngle)) caught ObjC exception: \(rotErr.localizedDescription)")
                }
            }
        }
    }

    /// Street-photography Snap Focus (AF / 1.5m / 3m / ∞): locks hardware lensPosition on the physical
    /// primary wide lens so shutter release skips AF hunting latency completely.
    /// Super-Snap precision zone-focus lock with single-direction VCM anti-hysteresis sweep (-2% near-side preload).
    func setCustomLensPositionWithAntiHysteresis(_ targetPos: Float) {
        let clamped = min(max(targetPos, 0.0), 1.0)
        sessionQueue.async { [weak self] in
            guard let dev = self?.currentVideoDevice() else { return }
            Self.withLockedDevice(dev, category: "SuperSnap", actionLabel: "Custom lensPosition lock") { lockedDev in
                if lockedDev.isLockingFocusWithCustomLensPositionSupported {
                    let prePos = max(0.0, clamped - 0.02)
                    if abs(prePos - clamped) > 0.005 {
                        _ = try? PlataObjCExceptionGuard.setFocusModeLockedWithLensPosition(prePos, on: lockedDev)
                    }
                    do {
                        try PlataObjCExceptionGuard.setFocusModeLockedWithLensPosition(clamped, on: lockedDev)
                    } catch {
                        LaunchDiagnosticsLogger.shared.log(
                            category: "SuperSnap",
                            level: .warning,
                            "setFocusModeLocked(\(clamped)) caught ObjC exception: \(error.localizedDescription)"
                        )
                    }
                } else if lockedDev.isFocusModeSupported(.locked) {
                    _ = try? PlataObjCExceptionGuard.setFocusMode(.locked, on: lockedDev)
                }
            }
        }
    }

    func setSnapFocus(_ mode: SnapFocusMode) {
        snapFocusMode = mode
        LaunchDiagnosticsLogger.shared.log(category: "Camera", "Snap Focus set to \(mode.rawValue)")
        sessionQueue.async { [weak self] in
            guard let dev = self?.currentVideoDevice() else { return }
            Self.withLockedDevice(dev, actionLabel: "Snap Focus hardware lock") { lockedDev in
                if let targetPos = mode.targetLensPosition {
                    if lockedDev.isLockingFocusWithCustomLensPositionSupported {
                        let clampedPos = min(max(targetPos, 0.0), 1.0)
                        do {
                            try PlataObjCExceptionGuard.setFocusModeLockedWithLensPosition(clampedPos, on: lockedDev)
                        } catch {
                            LaunchDiagnosticsLogger.shared.log(
                                category: "Camera",
                                level: .warning,
                                "Snap Focus setFocusModeLocked caught ObjC exception: \(error.localizedDescription)"
                            )
                        }
                    } else if lockedDev.isFocusModeSupported(.locked) {
                        _ = try? PlataObjCExceptionGuard.setFocusMode(.locked, on: lockedDev)
                    }
                } else if lockedDev.isFocusModeSupported(.continuousAutoFocus) {
                    _ = try? PlataObjCExceptionGuard.setFocusMode(.continuousAutoFocus, on: lockedDev)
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
            guard let self, let dev = self.currentVideoDevice() else { return }
            let devicePt = Self.mapViewPointToDevicePoint(normalizedViewPoint, rotationAngle: self.activeRotationAngle)
            let snap = self.exposureStateLock.withLock { $0 }
            let preserveCustomTv = (snap.shutterMode != .auto) &&
                !snap.hardwareCustomExposureBlocked &&
                dev.exposureMode == .custom
            Self.withLockedDevice(dev, actionLabel: "Spot focus/meter") { lockedDev in
                if !keepManualFocus {
                    if lockedDev.isFocusPointOfInterestSupported {
                        _ = try? PlataObjCExceptionGuard.setFocusPointOfInterest(devicePt, on: lockedDev)
                    }
                    if lockedDev.isFocusModeSupported(.autoFocus) {
                        _ = try? PlataObjCExceptionGuard.setFocusMode(.autoFocus, on: lockedDev)
                    } else if lockedDev.isFocusModeSupported(.continuousAutoFocus) {
                        _ = try? PlataObjCExceptionGuard.setFocusMode(.continuousAutoFocus, on: lockedDev)
                    }
                }
                if !preserveAELock {
                    if lockedDev.isExposurePointOfInterestSupported {
                        _ = try? PlataObjCExceptionGuard.setExposurePointOfInterest(devicePt, on: lockedDev)
                    }
                    if !preserveCustomTv {
                        if lockedDev.isExposureModeSupported(.continuousAutoExposure) {
                            Self.applySafeExposureMode(device: lockedDev, mode: .continuousAutoExposure)
                        } else if lockedDev.isExposureModeSupported(.autoExpose) {
                            Self.applySafeExposureMode(device: lockedDev, mode: .autoExpose)
                        }
                    }
                }
                _ = try? PlataObjCExceptionGuard.setSubjectAreaChangeMonitoringEnabled(!keepManualFocus, on: lockedDev)
            }
        }
    }

    /// Resets exposure metering (and AF when in AF mode) back to center; preserves explicit MF lock.
    func resetCenterAutoFocusAndMeter() {
        let keepManualFocus = (snapFocusMode != .af)
        let preserveAELock = isAELocked
        sessionQueue.async { [weak self] in
            guard let self, let dev = self.currentVideoDevice() else { return }
            let center = CGPoint(x: 0.5, y: 0.5)
            let snap = self.exposureStateLock.withLock { $0 }
            let preserveCustomTv = (snap.shutterMode != .auto) &&
                !snap.hardwareCustomExposureBlocked &&
                dev.exposureMode == .custom
            Self.withLockedDevice(dev, actionLabel: "Center AF/AE reset") { lockedDev in
                if !keepManualFocus {
                    if lockedDev.isFocusPointOfInterestSupported {
                        _ = try? PlataObjCExceptionGuard.setFocusPointOfInterest(center, on: lockedDev)
                    }
                    if lockedDev.isFocusModeSupported(.continuousAutoFocus) {
                        _ = try? PlataObjCExceptionGuard.setFocusMode(.continuousAutoFocus, on: lockedDev)
                    }
                }
                if !preserveAELock {
                    if lockedDev.isExposurePointOfInterestSupported {
                        _ = try? PlataObjCExceptionGuard.setExposurePointOfInterest(center, on: lockedDev)
                    }
                    if !preserveCustomTv && lockedDev.isExposureModeSupported(.continuousAutoExposure) {
                        Self.applySafeExposureMode(device: lockedDev, mode: .continuousAutoExposure)
                    }
                }
                _ = try? PlataObjCExceptionGuard.setSubjectAreaChangeMonitoringEnabled(false, on: lockedDev)
            }
        }
    }

    func start() {
        wantsCamera = true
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
            guard !requestingVideoAccess else { return }
            requestingVideoAccess = true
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
                    guard let self else { return }
                    self.requestingVideoAccess = false
                    self.isAuthorized = granted
                    self.authorizationDenied = !granted
                    if granted && self.wantsCamera { self.configureAndRunIfNeeded() }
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
        wantsCamera = true
        #if targetEnvironment(simulator)
        return
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            if !isAuthorized { isAuthorized = true }
            if authorizationDenied { authorizationDenied = false }
            // Also retry configuration if a previous attempt had no available input.
            configureAndRunIfNeeded()
        case .notDetermined:
            start()
        default:
            if isAuthorized {
                isAuthorized = false
                stop()
            }
            if !authorizationDenied { authorizationDenied = true }
        }
        #endif
    }

    func stop() {
        wantsCamera = false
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
        if abs(clamped - previous) > 0.001 {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .info,
                String(format: "Exposure bias changed: %+.1f EV -> %+.1f EV", previous, clamped)
            )
        }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let (previousSessionEV, snapshot) = self.exposureStateLock.withLock { state -> (Float, ExposureControlState) in
                let oldEV = state.evBias
                _ = state.setEVBias(clamped)
                return (oldEV, state)
            }
            guard let dev = self.currentVideoDevice() else { return }
            Self.withLockedDevice(dev, actionLabel: String(format: "EV bias %+.1f", clamped)) { lockedDev in
                let supportsCustomTv = lockedDev.isExposureModeSupported(.custom) && !snapshot.hardwareCustomExposureBlocked
                if snapshot.shutterMode == .auto || !supportsCustomTv {
                    // In Auto mode or on devices without custom Tv, apply EV bias directly to hardware AE.
                    if !lockedNow && lockedDev.exposureMode != .continuousAutoExposure {
                        Self.applySafeExposureMode(device: lockedDev, mode: .continuousAutoExposure)
                    }
                    Self.applySafeExposureTargetBias(device: lockedDev, bias: clamped)
                } else if snapshot.nativeShutterPriorityActive {
                    // iOS 27+ native Shutter Priority: hardware exposureTargetBias directly adjusts
                    // auto-ISO & variable lens aperture while keeping shutter duration locked.
                    Self.applySafeExposureTargetBias(device: lockedDev, bias: clamped)
                } else if let targetSec = snapshot.shutterMode.targetDurationSeconds {
                    // Immediate responsive ISO/duration step when classic manual Tv mode is active
                    let deltaEV = Double(clamped - previousSessionEV)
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
                        let overexposed = snapshot.shutterMode.isMotionBlurStop && (rawNextISO < minISO * 0.72)
                        let nextISO = min(max(rawNextISO.isFinite ? rawNextISO : minISO, minISO), maxISO)
                        let nextDur = (snapshot.needsVirtualND || overexposed)
                            ? min(max(curDur * factor, minDur), clampedTargetDur)
                            : clampedTargetDur
                        let outcome = Self.applySafeCustomExposure(
                            device: lockedDev,
                            targetSeconds: nextDur,
                            targetISO: nextISO,
                            preferNativeShutterPriority: false
                        )
                        self.applyCustomExposureOutcomeOnSessionQueue(
                            outcome,
                            device: lockedDev,
                            mode: snapshot.shutterMode,
                            overexposed: overexposed,
                            epoch: snapshot.epoch,
                            sourceLabel: String(format: "EV bias %+.1f custom Tv", clamped)
                        )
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
        let needsVirtualNDNow = exposureStateLock.withLock { $0.needsVirtualND }
        let useVirtualND = !quickSnap && activeTvMode.isMotionBlurStop && needsVirtualNDNow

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
                var effectiveIsRaw = false
                var effectiveIsProRaw = false
                var effectivePipelineTag = pipelineTag
                var effectiveFallbackReason = fallbackReason
                if let rawFormat = selectedRawFormat {
                    do {
                        settings = try PlataObjCExceptionGuard.createRawPhotoSettings(withPixelFormat: rawFormat)
                        effectiveIsRaw = true
                        effectiveIsProRaw = selectedIsProRaw
                    } catch {
                        LaunchDiagnosticsLogger.shared.log(
                            category: "Camera",
                            level: .warning,
                            "createRawPhotoSettings(\(rawFormat)) caught ObjC exception — falling back to processed capture: \(error.localizedDescription)"
                        )
                        settings = AVCapturePhotoSettings()
                        effectivePipelineTag = "OPTICAL-SAFE"
                        effectiveFallbackReason = "RAW 管道硬件冲突，本帧自动安全切回标准光学"
                    }
                } else {
                    settings = AVCapturePhotoSettings()
                }

                let supportedModes = output.supportedFlashModes
                let appliedFlashMode: AVCaptureDevice.FlashMode
                let shouldApplyFlash: Bool
                if supportedModes.contains(desiredAVFlashMode) {
                    appliedFlashMode = desiredAVFlashMode
                    shouldApplyFlash = true
                } else {
                    appliedFlashMode = .off
                    shouldApplyFlash = supportedModes.contains(.off)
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
                var shouldSuppressShutter = false
                if #available(iOS 18.0, *) {
                    let suppressionAllowed = output.isShutterSoundSuppressionSupported
                    shouldSuppressShutter = suppressSystemSound && suppressionAllowed
                    Task { @MainActor [weak self] in
                        self?.systemEnforcesShutterSound = !suppressionAllowed
                    }
                }
                do {
                    try PlataObjCExceptionGuard.configurePhotoSettings(
                        settings,
                        qualityPrioritization: .speed,
                        applyFlash: shouldApplyFlash,
                        flashMode: appliedFlashMode,
                        suppressShutterSound: shouldSuppressShutter
                    )
                } catch {
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Camera",
                        level: .warning,
                        "configurePhotoSettings caught ObjC exception: \(error.localizedDescription)"
                    )
                }

                guard let conn = output.connection(with: .video), conn.isEnabled, conn.isActive else {
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Camera",
                        level: .warning,
                        "Photo capture aborted: photoOutput video connection missing, disabled, or inactive"
                    )
                    continuation.resume(returning: nil)
                    return
                }
                let captureAngle = self.physicalCaptureOrientation.map {
                    Self.videoRotationAngle(for: $0, isFrontCamera: self.isFrontCameraUnsafe)
                } ?? self.activeRotationAngle
                do {
                    try PlataObjCExceptionGuard.setVideoRotationAngle(captureAngle, on: conn)
                } catch {
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Camera",
                        level: .warning,
                        "capturePhoto photoOutput videoRotationAngle(\(captureAngle)) caught ObjC exception: \(error.localizedDescription)"
                    )
                }

                let pending = PendingPhotoCapture(
                    isRaw: effectiveIsRaw,
                    isProRaw: effectiveIsProRaw,
                    iso: liveISO,
                    pipelineTag: effectivePipelineTag,
                    fallbackReason: effectiveFallbackReason,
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
                    self?.activePipelineLabel = effectivePipelineTag
                }

                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .info,
                    String(
                        format: "Photo capture started #%lld (pipeline=%@, requestedMode=%@, iso=%d, flash=%@, ev=%+.1f)",
                        settings.uniqueID,
                        effectivePipelineTag,
                        mode.rawValue,
                        liveISO,
                        Self.avFlashModeLabel(appliedFlashMode),
                        currentEV
                    )
                )
                do {
                    try PlataObjCExceptionGuard.capturePhoto(with: output, settings: settings, delegate: self)
                } catch {
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Camera",
                        level: .warning,
                        "capturePhoto(#\(id), raw=\(effectiveIsRaw), angle=\(captureAngle), flash=\(Self.avFlashModeLabel(appliedFlashMode))) caught ObjC exception: \(error.localizedDescription)"
                    )
                    // Unconditional single minimal processed retry (no RAW, flash OFF, no shutter-suppression mutation)
                    // so iOS 27 / iPhone Air hardware parameter conflicts NEVER crash or silently drop the shot.
                    let fallbackSettings = AVCapturePhotoSettings()
                    _ = try? PlataObjCExceptionGuard.configurePhotoSettings(
                        fallbackSettings,
                        qualityPrioritization: .speed,
                        applyFlash: supportedModes.contains(.off),
                        flashMode: .off,
                        suppressShutterSound: false
                    )
                    let fallbackID = fallbackSettings.uniqueID
                    let fallbackPending = PendingPhotoCapture(
                        isRaw: false,
                        isProRaw: false,
                        iso: liveISO,
                        pipelineTag: "OPTICAL-SAFE",
                        fallbackReason: effectiveIsRaw
                            ? "RAW 管道硬件冲突，本帧自动安全切回标准光学"
                            : "底层拍照参数硬件冲突，本帧已安全降级拍摄",
                        continuation: continuation
                    )
                    self.pendingLock.withLock {
                        self.pendingCaptures.removeValue(forKey: id)
                        self.pendingCaptures[fallbackID] = fallbackPending
                    }
                    self.sessionQueue.asyncAfter(deadline: .now() + 45) { [weak self] in
                        self?.finishPhoto(fallbackID, nil)
                    }
                    Task { @MainActor [weak self] in
                        self?.activePipelineLabel = "OPTICAL-SAFE"
                    }
                    do {
                        try PlataObjCExceptionGuard.capturePhoto(with: output, settings: fallbackSettings, delegate: self)
                    } catch {
                        LaunchDiagnosticsLogger.shared.log(
                            category: "Camera",
                            level: .error,
                            "capturePhoto minimal fallback(#\(fallbackID)) caught ObjC exception: \(error.localizedDescription)"
                        )
                        self.finishPhoto(fallbackID, nil)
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
            let discoveredDevice = preferredTypes.lazy.compactMap {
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

            self.setVideoDeviceOnSessionQueue(device)
            let initialDeviceID = device.uniqueID
            self.exposureStateLock.withLock { state in
                state.resetForDeviceSwitch(deviceUniqueID: initialDeviceID, resetShutterToAuto: false)
            }
            captureSession.addInput(input)

            // Build exact hardware-calibrated Native & Classic adaptive focal stops from virtual switchover zoom factors
            let (builtNative, builtClassic, wideZoomFactor, lensSummary) = Self.buildAdaptiveFocalStops(for: device)
            Self.withLockedDevice(device, actionLabel: "initial zoom setup") { lockedDev in
                let initZoom = min(max(wideZoomFactor, lockedDev.minAvailableVideoZoomFactor), lockedDev.maxAvailableVideoZoomFactor)
                Self.applySafeZoomFactor(device: lockedDev, zoomFactor: initZoom)
            }

            vOut.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
            ]
            vOut.alwaysDiscardsLateVideoFrames = true
            vOut.setSampleBufferDelegate(self, queue: fQueue)
            if captureSession.canAddOutput(vOut) {
                captureSession.addOutput(vOut)
                let angle = self.activeRotationAngle
                if let conn = vOut.connection(with: .video) {
                    _ = try? PlataObjCExceptionGuard.setVideoRotationAngle(angle, on: conn)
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
                if let conn = pOut.connection(with: .video) {
                    _ = try? PlataObjCExceptionGuard.setVideoRotationAngle(angle, on: conn)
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
                if self.isUsingSimulatorFallback { self.isUsingSimulatorFallback = false }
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
    private nonisolated func decodeZeroSharpenRAW(dngData: Data, isProRAW: Bool, iso: Int) -> (image: UIImage?, decodedViaCIRAW: Bool) {
        defer { rawDecodeContext.clearCaches() }
        return autoreleasepool {
            guard let rawFilter = CIRAWFilter(imageData: dngData, identifierHint: "com.adobe.raw-image") else {
                return (UIImage(data: dngData), false)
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
                return (UIImage(data: dngData), false)
            }
            return (UIImage(cgImage: cgImage, scale: 1.0, orientation: .up), true)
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
        var controls: [AVCaptureControl] = []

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
        controls.append(filmPicker)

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
            controls.append(evSlider)
        }

        // Pure Objective-C @try/@catch/@finally beginConfiguration/commitConfiguration transaction:
        // guarantees commitConfiguration() runs exactly once without crossing Swift frames.
        do {
            try PlataObjCExceptionGuard.replace(
                controls,
                on: captureSession,
                delegate: self,
                delegateQueue: DispatchQueue.main
            )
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
        // `framesQueue` ONLY reads an atomic snapshot of `ExposureControlState` + `videoDevice`, computes an
        // immutable `TvMeteringTicket` tagged with `(deviceUniqueID, epoch, shutterMode)`, and hands it to
        // `sessionQueue` — zero direct state/UI mutations from `framesQueue`!
        let expSnap = exposureStateLock.withLock { $0 }
        if let targetSec = expSnap.shutterMode.targetDurationSeconds,
           !expSnap.hardwareCustomExposureBlocked,
           !expSnap.nativeShutterPriorityActive,
           !expSnap.deviceUniqueID.isEmpty,
           now - lastTvMeterTimestamp >= 0.16,
           let dev = self.currentVideoDevice(),
           dev.uniqueID == expSnap.deviceUniqueID,
           dev.isExposureModeSupported(.custom) {
            lastTvMeterTimestamp = now
            let offset = dev.exposureTargetOffset
            let desiredError = expSnap.evBias - offset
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
                let overexposed = expSnap.shutterMode.isMotionBlurStop && (idealISOAtTargetDur < minISO * 0.72)
                let nextISO = min(max(idealISOAtTargetDur.isFinite ? idealISOAtTargetDur : minISO, minISO), maxISO)
                let nextDur: Double = overexposed
                    ? min(max(curDur * factor, minDur), clampedTargetDur)
                    : clampedTargetDur
                let ticket = TvMeteringTicket(
                    deviceUniqueID: expSnap.deviceUniqueID,
                    shutterMode: expSnap.shutterMode,
                    epoch: expSnap.epoch,
                    targetSeconds: nextDur,
                    targetISO: nextISO,
                    overexposed: overexposed
                )
                sessionQueue.async { [weak self] in
                    guard let self, let liveDev = self.currentVideoDevice(),
                          liveDev.isExposureModeSupported(.custom) else { return }
                    let currentState = self.exposureStateLock.withLock { $0 }
                    guard currentState.shouldAcceptMeteringTicket(ticket, currentDeviceUniqueID: liveDev.uniqueID) else {
                        return
                    }
                    Self.withLockedDevice(liveDev, actionLabel: "Tv auto-ISO loop") { lockedDev in
                        // Re-verify epoch/device right before hardware write in case state changed.
                        let latestState = self.exposureStateLock.withLock { $0 }
                        guard latestState.shouldAcceptMeteringTicket(ticket, currentDeviceUniqueID: lockedDev.uniqueID) else {
                            return
                        }
                        let outcome = Self.applySafeCustomExposure(
                            device: lockedDev,
                            targetSeconds: ticket.targetSeconds,
                            targetISO: ticket.targetISO,
                            preferNativeShutterPriority: false
                        )
                        self.applyCustomExposureOutcomeOnSessionQueue(
                            outcome,
                            device: lockedDev,
                            mode: ticket.shutterMode,
                            overexposed: ticket.overexposed,
                            epoch: ticket.epoch,
                            sourceLabel: "Tv metering loop"
                        )
                    }
                }
            }
        }

        // Throttle telemetry updates to 4 Hz so SwiftUI never churns at camera framerate
        guard now - lastTelemetryTimestamp >= 0.25 else { return }
        lastTelemetryTimestamp = now

        let telemetrySnap = exposureStateLock.withLock { $0 }
        let isoVal: Int?
        let shutterText: String?
        let exposureSec: Double?
        let meter: Double?
        let telemetryDeviceID: String
        if let dev = self.currentVideoDevice(),
           dev.uniqueID == telemetrySnap.deviceUniqueID {
            telemetryDeviceID = dev.uniqueID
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
            return
        }

        let telemetryEpoch = telemetrySnap.epoch
        Task { @MainActor [weak self] in
            self?.publishTelemetryIfCurrent(
                isoVal: isoVal,
                shutterText: shutterText,
                exposureSec: exposureSec,
                meter: meter,
                epoch: telemetryEpoch,
                deviceUniqueID: telemetryDeviceID
            )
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
            var effectiveUsedRaw = wasRaw
            var effectiveTag = tag
            var effectiveFallbackReason = fbReason
            if let data {
                if wasRaw {
                    let res = self.decodeZeroSharpenRAW(dngData: data, isProRAW: wasProRaw, iso: capturedISO)
                    decodedImage = res.image
                    if !res.decodedViaCIRAW {
                        effectiveUsedRaw = false
                        effectiveTag = "OPTICAL-FALLBACK"
                        effectiveFallbackReason = fbReason ?? "CIRAWFilter 解码不可用，本帧回退系统图像解码"
                    }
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
                    usedRawPipeline: effectiveUsedRaw,
                    pipelineTag: effectiveTag,
                    fallbackReason: effectiveFallbackReason,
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
