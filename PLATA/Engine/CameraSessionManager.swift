import AVFoundation
import Foundation
import UIKit

/// Hardware flash control mode for monochrome still capture.
enum CameraFlashMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "AUTO"
    case on   = "ON"
    case off  = "OFF"

    var id: String { rawValue }

    var shortLabel: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .auto: return "自动"
        case .on:   return "开启"
        case .off:  return "关闭"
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

    private nonisolated(unsafe) let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.plata.camera.session")
    private let framesQueue = DispatchQueue(label: "com.plata.camera.frames")
    private nonisolated(unsafe) let videoOutput = AVCaptureVideoDataOutput()
    private nonisolated(unsafe) let photoOutput = AVCapturePhotoOutput()
    private nonisolated(unsafe) var videoDevice: AVCaptureDevice?
    private nonisolated(unsafe) var isConfigured: Bool = false
    private nonisolated(unsafe) var lastTelemetryTimestamp: CFTimeInterval = 0
    private var captureContinuation: CheckedContinuation<UIImage?, Never>?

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

    func captureFullResolutionNegative() async -> UIImage? {
        let requestedFlash = flashMode
        let desiredAVFlashMode = requestedFlash.avFlashMode
        let currentEV = evBias

        #if targetEnvironment(simulator)
        LaunchDiagnosticsLogger.shared.log(
            category: "Camera",
            level: .info,
            String(format: "Simulator photo capture triggered (flash=%@, ev=%+.1f)", requestedFlash.rawValue, currentEV)
        )
        return PlataStarterPhoto.create()
        #else
        guard captureContinuation == nil else {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .warning,
                "Photo capture ignored: previous capture still in progress"
            )
            return nil
        }
        return await withCheckedContinuation { continuation in
            self.captureContinuation = continuation
            sessionQueue.async { [weak self] in
                guard let self, self.session.isRunning else {
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Camera",
                        level: .warning,
                        "Photo capture aborted: AVCaptureSession is not running"
                    )
                    Task { @MainActor [weak self] in
                        self?.captureContinuation?.resume(returning: nil)
                        self?.captureContinuation = nil
                    }
                    return
                }

                let output = self.photoOutput
                let settings = AVCapturePhotoSettings()
                // Prefer zero-shutter-lag balanced/speed prioritization to keep street-shooting latency < 50ms
                if output.maxPhotoQualityPrioritization == .speed {
                    settings.photoQualityPrioritization = .speed
                } else {
                    settings.photoQualityPrioritization = .balanced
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

                if let conn = output.connection(with: .video), conn.isVideoRotationAngleSupported(90) {
                    conn.videoRotationAngle = 90
                }

                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .info,
                    String(
                        format: "Photo capture started (requestedFlash=%@, appliedFlash=%@, ev=%+.1f)",
                        requestedFlash.rawValue,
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
            captureSession.sessionPreset = .photo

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
                if let conn = vOut.connection(with: .video), conn.isVideoRotationAngleSupported(90) {
                    conn.videoRotationAngle = 90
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
                // Enable iOS 17+ Zero-Shutter-Lag & Responsive Capture for instant street photography
                pOut.maxPhotoQualityPrioritization = .balanced
                if pOut.isZeroShutterLagSupported {
                    pOut.isZeroShutterLagEnabled = true
                }
                if pOut.isResponsiveCaptureSupported {
                    pOut.isResponsiveCaptureEnabled = true
                }
                if pOut.isFastCapturePrioritizationSupported {
                    pOut.isFastCapturePrioritizationEnabled = true
                }
                if let conn = pOut.connection(with: .video), conn.isVideoRotationAngleSupported(90) {
                    conn.videoRotationAngle = 90
                }
            } else {
                LaunchDiagnosticsLogger.shared.log(
                    category: "Camera",
                    level: .warning,
                    "Unable to attach AVCapturePhotoOutput to session"
                )
            }

            captureSession.commitConfiguration()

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
                "AVCaptureSession configured & started (device=\(device.localizedName), zsl=\(pOut.isZeroShutterLagEnabled), responsive=\(pOut.isResponsiveCaptureEnabled), hasFlash=\(device.hasFlash), supportedFlash=[\(supportedModeNames)], thermal=\(ProcessInfo.processInfo.thermalState.rawValue))"
            )

            Task { @MainActor [weak self] in
                self?.isFlashSupported = flashAvailable
                self?.systemEnforcesShutterSound = enforcesShutterAudio
            }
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
        if let error {
            LaunchDiagnosticsLogger.shared.log(
                category: "Camera",
                level: .error,
                "Photo capture error: \(error.localizedDescription)"
            )
        }
        let data = (error == nil) ? photo.fileDataRepresentation() : nil
        let byteCount = data?.count ?? 0
        Task { @MainActor [weak self] in
            let image = data.flatMap { UIImage(data: $0) }
            if error == nil {
                if let image {
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Camera",
                        level: .info,
                        "Photo capture completed (\(byteCount) bytes, \(Int(image.size.width))x\(Int(image.size.height)))"
                    )
                } else {
                    LaunchDiagnosticsLogger.shared.log(
                        category: "Camera",
                        level: .error,
                        "Photo capture completed with unreadable image data (\(byteCount) bytes)"
                    )
                }
            }
            self?.captureContinuation?.resume(returning: image)
            self?.captureContinuation = nil
        }
    }
}
