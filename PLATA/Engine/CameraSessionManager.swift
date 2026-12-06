import AVFoundation
import CoreImage
import Foundation
import UIKit

/// Captured full-resolution negative paired with optional untouched DNG bytes when RAW/ProRAW was used.
struct CapturedNegativeBundle: @unchecked Sendable {
    let negativeImage: UIImage
    let rawDNGData: Data?
    let usedRawPipeline: Bool
    let pipelineTag: String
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
    @Published var shutterLabel: String = "1/500s"
    @Published var currentExposureSeconds: Double = 1.0 / 500.0
    @Published var evBias: Float = 0.0
    @Published var isAELocked: Bool = false
    @Published var systemEnforcesShutterSound: Bool = false
    @Published var snapFocusMode: SnapFocusMode = .af
    @Published var isBayerRAWSupported: Bool = false
    @Published var isProRAWSupported: Bool = false
    @Published var activePipelineLabel: String = "OPTICAL"
    @Published var isCameraControlsFullscreen: Bool = false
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
    private nonisolated(unsafe) var activeRotationAngle: CGFloat = 90
    private nonisolated(unsafe) var lastTelemetryTimestamp: CFTimeInterval = 0
    private let pendingLock = NSLock()
    private nonisolated(unsafe) var pendingCaptures: [Int64: PendingPhotoCapture] = [:]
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
            do {
                try dev.lockForConfiguration()
                dev.exposureMode = targetMode
                dev.unlockForConfiguration()
            } catch {
                LaunchDiagnosticsLogger.shared.log(category: "Camera", level: .warning, "AE Lock failed: \(error.localizedDescription)")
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

    /// Synchronizes both live Metal video feed and still photo output rotation with the active UI orientation
    /// so Portrait (90°), Landscape Right (0° — natural right-hand shutter), and Landscape Left (180°) stay 100% upright.
    func updateInterfaceOrientation(_ orientation: UIInterfaceOrientation) {
        let targetAngle: CGFloat
        switch orientation {
        case .landscapeRight:     targetAngle = 0
        case .landscapeLeft:      targetAngle = 180
        case .portraitUpsideDown: targetAngle = 270
        case .portrait:           targetAngle = 90
        default:                  return
        }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            guard self.activeRotationAngle != targetAngle else { return }
            self.activeRotationAngle = targetAngle
            if let vConn = self.videoOutput.connection(with: .video),
               vConn.isVideoRotationAngleSupported(targetAngle),
               vConn.videoRotationAngle != targetAngle {
                vConn.videoRotationAngle = targetAngle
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
            do {
                try dev.lockForConfiguration()
                if dev.isLockingFocusWithCustomLensPositionSupported {
                    let prePos = max(0.0, clamped - 0.02)
                    if abs(prePos - clamped) > 0.005 {
                        dev.setFocusModeLocked(lensPosition: prePos, completionHandler: nil)
                    }
                    dev.setFocusModeLocked(lensPosition: clamped, completionHandler: nil)
                } else if dev.isFocusModeSupported(.locked) {
                    dev.focusMode = .locked
                }
                dev.unlockForConfiguration()
            } catch {
                LaunchDiagnosticsLogger.shared.log(
                    category: "SuperSnap",
                    level: .warning,
                    "Custom lensPosition lock failed: \(error.localizedDescription)"
                )
            }
        }
    }

    func setSnapFocus(_ mode: SnapFocusMode) {
        snapFocusMode = mode
        LaunchDiagnosticsLogger.shared.log(category: "Camera", "Snap Focus set to \(mode.rawValue)")
        sessionQueue.async { [weak self] in
            guard let dev = self?.videoDevice else { return }
            do {
                try dev.lockForConfiguration()
                if let targetPos = mode.targetLensPosition {
                    if dev.isLockingFocusWithCustomLensPositionSupported {
                        dev.setFocusModeLocked(lensPosition: targetPos, completionHandler: nil)
                    } else if dev.isFocusModeSupported(.locked) {
                        dev.focusMode = .locked
                    }
                } else if dev.isFocusModeSupported(.continuousAutoFocus) {
                    dev.focusMode = .continuousAutoFocus
                }
                dev.unlockForConfiguration()
            } catch {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .warning,
                    "Snap Focus hardware lock failed: \(error.localizedDescription)"
                )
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
    /// Automatically switches fixed Snap Focus back to AF while respecting AE-Lock if engaged.
    func focusAndMeter(at normalizedViewPoint: CGPoint) {
        if snapFocusMode != .af {
            snapFocusMode = .af
        }
        let preserveAELock = isAELocked
        sessionQueue.async { [weak self] in
            guard let self, let dev = self.videoDevice else { return }
            let devicePt = Self.mapViewPointToDevicePoint(normalizedViewPoint, rotationAngle: self.activeRotationAngle)
            do {
                try dev.lockForConfiguration()
                if dev.isFocusPointOfInterestSupported {
                    dev.focusPointOfInterest = devicePt
                }
                if dev.isFocusModeSupported(.autoFocus) {
                    dev.focusMode = .autoFocus
                } else if dev.isFocusModeSupported(.continuousAutoFocus) {
                    dev.focusMode = .continuousAutoFocus
                }
                if !preserveAELock {
                    if dev.isExposurePointOfInterestSupported {
                        dev.exposurePointOfInterest = devicePt
                    }
                    if dev.isExposureModeSupported(.continuousAutoExposure) {
                        dev.exposureMode = .continuousAutoExposure
                    } else if dev.isExposureModeSupported(.autoExpose) {
                        dev.exposureMode = .autoExpose
                    }
                }
                dev.isSubjectAreaChangeMonitoringEnabled = true
                dev.unlockForConfiguration()
            } catch {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .warning,
                    "Spot focus/meter failed: \(error.localizedDescription)"
                )
            }
        }
    }

    /// Resets focus & exposure metering back to centered continuous AF/AE.
    func resetCenterAutoFocusAndMeter() {
        if snapFocusMode != .af {
            snapFocusMode = .af
        }
        let preserveAELock = isAELocked
        sessionQueue.async { [weak self] in
            guard let dev = self?.videoDevice else { return }
            let center = CGPoint(x: 0.5, y: 0.5)
            do {
                try dev.lockForConfiguration()
                if dev.isFocusPointOfInterestSupported {
                    dev.focusPointOfInterest = center
                }
                if dev.isFocusModeSupported(.continuousAutoFocus) {
                    dev.focusMode = .continuousAutoFocus
                }
                if !preserveAELock {
                    if dev.isExposurePointOfInterestSupported {
                        dev.exposurePointOfInterest = center
                    }
                    if dev.isExposureModeSupported(.continuousAutoExposure) {
                        dev.exposureMode = .continuousAutoExposure
                    }
                }
                dev.isSubjectAreaChangeMonitoringEnabled = false
                dev.unlockForConfiguration()
            } catch {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .warning,
                    "Center AF/AE reset failed: \(error.localizedDescription)"
                )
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
        evBias = clamped
        if abs(clamped - previous) > 0.001 {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .info,
                String(format: "Exposure bias changed: %+.1f EV -> %+.1f EV", previous, clamped)
            )
        }
        sessionQueue.async { [weak self] in
            guard let dev = self?.videoDevice else { return }
            do {
                try dev.lockForConfiguration()
                dev.setExposureTargetBias(clamped, completionHandler: nil)
                dev.unlockForConfiguration()
            } catch {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .warning,
                    String(format: "Failed to apply EV bias %+.1f: %@", clamped, error.localizedDescription)
                )
            }
        }
    }

    func captureFullResolutionNegative(
        mode: CaptureSourceMode = .autoRAW,
        suppressSystemSound: Bool = false
    ) async -> CapturedNegativeBundle? {
        let requestedFlash = flashMode
        let desiredAVFlashMode = requestedFlash.avFlashMode
        let currentEV = evBias
        let liveISO = currentISO

        #if targetEnvironment(simulator)
        LaunchDiagnosticsLogger.shared.log(
            category: "Camera",
            level: .info,
            String(format: "Simulator photo capture triggered (mode=%@, flash=%@, ev=%+.1f)", mode.rawValue, requestedFlash.rawValue, currentEV)
        )
        return CapturedNegativeBundle(
            negativeImage: PlataStarterPhoto.create(),
            rawDNGData: nil,
            usedRawPipeline: false,
            pipelineTag: "SIM"
        )
        #else
        let activeCount = pendingLock.withLock { pendingCaptures.count }
        guard activeCount < 4 else {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .warning,
                "Photo capture throttled: 4 captures already in flight"
            )
            return nil
        }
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

                // Resolve zero-sharpen RAW vs processed pipeline (respecting thermal throttling & low-light SNR)
                let selectedRawFormat: OSType?
                let selectedIsProRaw: Bool
                let pipelineTag: String
                if thermal == .critical {
                    selectedRawFormat = nil
                    selectedIsProRaw = false
                    pipelineTag = "OPTICAL-THERMAL"
                } else {
                    switch mode {
                    case .autoRAW:
                        if liveISO < 1200, let bf = bayerFormat {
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
                        }
                    case .bayerRAW:
                        if let bf = bayerFormat {
                            selectedRawFormat = bf
                            selectedIsProRaw = false
                            pipelineTag = "BAYER RAW"
                        } else {
                            selectedRawFormat = nil
                            selectedIsProRaw = false
                            pipelineTag = "OPTICAL"
                        }
                    case .proRAW:
                        if let pf = proRawFormat {
                            selectedRawFormat = pf
                            selectedIsProRaw = true
                            pipelineTag = "ProRAW"
                        } else if liveISO < 1200, let bf = bayerFormat {
                            selectedRawFormat = bf
                            selectedIsProRaw = false
                            pipelineTag = "BAYER RAW"
                        } else {
                            selectedRawFormat = nil
                            selectedIsProRaw = false
                            pipelineTag = "OPTICAL"
                        }
                    case .processed:
                        selectedRawFormat = nil
                        selectedIsProRaw = false
                        pipelineTag = "OPTICAL"
                    }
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
                    continuation: continuation
                )
                self.pendingLock.lock()
                self.pendingCaptures[settings.uniqueID] = pending
                self.pendingLock.unlock()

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
                output.capturePhoto(with: settings, delegate: self)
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
            captureSession.sessionPreset = ProcessInfo.processInfo.isiOSAppOnMac ? .hd1280x720 : .photo

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: device),
                  captureSession.canAddInput(input) else {
                captureSession.commitConfiguration()
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .error,
                    "Camera configuration failed: unable to open builtInWideAngleCamera back input; enabling preview fallback"
                )
                Task { @MainActor [weak self] in
                    self?.isUsingSimulatorFallback = true
                    self?.isFlashSupported = false
                }
                return
            }

            self.videoDevice = device
            captureSession.addInput(input)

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
                // 16:9 video formats, which strips Bayer RAW support on iPhone XS/11/12/13/14/15/16!).
                // Must enable Apple ProRAW BEFORE captureSession.startRunning()
                if pOut.isAppleProRAWSupported {
                    pOut.isAppleProRAWEnabled = true
                }

                // Explicitly disable Zero-Shutter-Lag on <=4.5 GB RAM devices (e.g. iPhone XS/XS Max/11 A12/A13)
                // because iOS 18 defaults ZSL ON and its ring buffer consumes ~200 MB, causing memory warnings!
                let hasHighRAM = ProcessInfo.processInfo.physicalMemory > 4_500_000_000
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
            captureSession.startRunning()

            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .info,
                "AVCaptureSession configured & started (device=\(device.localizedName), bayerRAW=\(bayerAvail), proRAW=\(proRawAvail), zsl=\(pOut.isZeroShutterLagEnabled), responsive=\(pOut.isResponsiveCaptureEnabled), hasFlash=\(device.hasFlash), supportedFlash=[\(supportedModeNames)], thermal=\(ProcessInfo.processInfo.thermalState.rawValue))"
            )

            Task { @MainActor [weak self] in
                self?.isFlashSupported = flashAvailable
                self?.systemEnforcesShutterSound = enforcesShutterAudio
                self?.isBayerRAWSupported = bayerAvail
                self?.isProRAWSupported = proRawAvail
                self?.activePipelineLabel = bayerAvail ? "BAYER RAW" : (proRawAvail ? "ProRAW" : "OPTICAL")
            }
        }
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

    @available(iOS 18.0, *)
    private nonisolated func configureHardwareCameraControlsIfSupported(
        session captureSession: AVCaptureSession,
        device: AVCaptureDevice
    ) {
        guard captureSession.supportsControls else { return }
        captureSession.beginConfiguration()
        for existing in captureSession.controls {
            captureSession.removeControl(existing)
        }

        let stockTitles = ["PAN 50", "ORTHO 100", "STREET 400", "CINE 250", "NOIR 1600", "GRIT 3200"]
        let filmPicker = AVCaptureIndexPicker("Film Stock", symbolName: "film", localizedIndexTitles: stockTitles)
        filmPicker.setActionQueue(DispatchQueue.main) { [weak self] index in
            Task { @MainActor [weak self] in
                HapticEngine.shared.filmLoadConfirm()
                SoundEngine.shared.playFilmLoad()
                self?.onHardwareFilmIndexSelected?(index)
            }
        }
        if captureSession.canAddControl(filmPicker) {
            captureSession.addControl(filmPicker)
        }

        let minEV = max(device.minExposureTargetBias, -2.0)
        let maxEV = min(device.maxExposureTargetBias, 2.0)
        if maxEV > minEV {
            let evSlider = AVCaptureSlider("Exposure EV", symbolName: "plusminus", in: minEV...maxEV)
            evSlider.setActionQueue(DispatchQueue.main) { [weak self] value in
                Task { @MainActor [weak self] in
                    let snapped = ((value * 3.0).rounded() / 3.0)
                    self?.setExposureBias(snapped)
                }
            }
            if captureSession.canAddControl(evSlider) {
                captureSession.addControl(evSlider)
            }
        }

        captureSession.setControlsDelegate(self, queue: DispatchQueue.main)
        captureSession.commitConfiguration()
        LaunchDiagnosticsLogger.shared.log(category: "Camera", "Attached iOS 18+ hardware Camera Control (Film Picker + EV Slider)")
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

        // Throttle telemetry updates to 4 Hz so SwiftUI never churns at camera framerate
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastTelemetryTimestamp >= 0.25 else { return }
        lastTelemetryTimestamp = now

        let isoVal: Int?
        let shutterText: String?
        let exposureSec: Double?
        if let dev = self.videoDevice {
            isoVal = Int(dev.iso.rounded())
            let sec = CMTimeGetSeconds(dev.exposureDuration)
            exposureSec = sec > 0 ? sec : nil
            if sec > 0 && sec < 1 {
                shutterText = "1/\(max(1, Int((1.0 / sec).rounded())))s"
            } else if sec >= 1 {
                shutterText = String(format: "%.1fs", sec)
            } else {
                shutterText = nil
            }
        } else {
            isoVal = nil
            shutterText = nil
            exposureSec = nil
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            if let isoVal, self.currentISO != isoVal { self.currentISO = isoVal }
            if let shutterText, self.shutterLabel != shutterText { self.shutterLabel = shutterText }
            if let exposureSec { self.currentExposureSeconds = exposureSec }
        }
    }
}

extension CameraSessionManager: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let captureID = photo.resolvedSettings.uniqueID
        pendingLock.lock()
        let pending = pendingCaptures.removeValue(forKey: captureID)
        pendingLock.unlock()

        if let error {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .error,
                "Photo capture error #\(captureID): \(error.localizedDescription)"
            )
            pending?.continuation.resume(returning: nil)
            return
        }

        // Extract raw bytes immediately on AVFoundation callback queue (<2ms),
        // then offload heavy CIRAWFilter demosaic + UIImage decoding to rawDecodeQueue
        // so the camera hardware can immediately accept the next shot with zero stall!
        let data = photo.fileDataRepresentation()
        let byteCount = data?.count ?? 0
        let wasRaw = (pending?.isRaw ?? false) || photo.isRawPhoto
        let wasProRaw = pending?.isProRaw ?? false
        let capturedISO = pending?.iso ?? 400
        let tag = pending?.pipelineTag ?? "OPTICAL"

        rawDecodeQueue.async { [weak self] in
            guard let self else {
                pending?.continuation.resume(returning: nil)
                return
            }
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
                    pipelineTag: tag
                )
            }

            if let bundle {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .info,
                    "Photo capture completed #\(captureID) [\(bundle.pipelineTag)] (\(byteCount) bytes, \(Int(bundle.negativeImage.size.width))x\(Int(bundle.negativeImage.size.height)), rawDNG=\(bundle.rawDNGData != nil))"
                )
            } else {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .error,
                    "Photo capture #\(captureID) completed with unreadable image data (\(byteCount) bytes)"
                )
            }
            pending?.continuation.resume(returning: bundle)
        }
    }
}
