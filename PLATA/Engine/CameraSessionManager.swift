import AVFoundation
import Foundation
import UIKit

private struct SendablePixelBuffer: @unchecked Sendable {
    let buffer: CVPixelBuffer
}

/// Fast-boot AVFoundation monochrome camera pipeline.
/// Streams live BGRA frames directly into Metal for WYSIWYG optical filter preview,
/// and captures full-resolution color negatives while rendering monochrome prints.
@MainActor
final class CameraSessionManager: NSObject, ObservableObject {
    @Published var livePixelBuffer: CVPixelBuffer?
    @Published var isAuthorized: Bool = false
    @Published var isUsingSimulatorFallback: Bool = false
    @Published var currentISO: Int = 400
    @Published var shutterLabel: String = "1/500s"
    @Published var evBias: Float = 0.0

    private nonisolated(unsafe) let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.plata.camera.session")
    private let framesQueue = DispatchQueue(label: "com.plata.camera.frames")
    private nonisolated(unsafe) let videoOutput = AVCaptureVideoDataOutput()
    private nonisolated(unsafe) let photoOutput = AVCapturePhotoOutput()
    private nonisolated(unsafe) var videoDevice: AVCaptureDevice?
    private var captureContinuation: CheckedContinuation<UIImage?, Never>?

    func start() {
        #if targetEnvironment(simulator)
        isUsingSimulatorFallback = true
        isAuthorized = true
        return
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            isAuthorized = true
            configureAndRun()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    self?.isAuthorized = granted
                    if granted { self?.configureAndRun() }
                }
            }
        default:
            isAuthorized = false
        }
        #endif
    }

    func stop() {
        let captureSession = session
        sessionQueue.async {
            if captureSession.isRunning { captureSession.stopRunning() }
        }
    }

    func setExposureBias(_ bias: Float) {
        let clamped = max(-2.0, min(2.0, bias))
        evBias = clamped
        guard let dev = videoDevice else { return }
        sessionQueue.async {
            try? dev.lockForConfiguration()
            dev.setExposureTargetBias(clamped, completionHandler: nil)
            dev.unlockForConfiguration()
        }
    }

    func captureFullResolutionNegative() async -> UIImage? {
        #if targetEnvironment(simulator)
        return PlataStarterPhoto.create()
        #else
        return await withCheckedContinuation { continuation in
            self.captureContinuation = continuation
            let settings = AVCapturePhotoSettings()
            settings.photoQualityPrioritization = .quality
            let output = self.photoOutput
            sessionQueue.async { [weak self] in
                guard let self else { return }
                output.capturePhoto(with: settings, delegate: self)
            }
        }
        #endif
    }

    private func configureAndRun() {
        let captureSession = session
        let vOut = videoOutput
        let pOut = photoOutput
        let fQueue = framesQueue

        sessionQueue.async { [weak self] in
            guard let self else { return }
            captureSession.beginConfiguration()
            captureSession.sessionPreset = .photo

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: device),
                  captureSession.canAddInput(input) else {
                captureSession.commitConfiguration()
                Task { @MainActor [weak self] in
                    self?.isUsingSimulatorFallback = true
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
                vOut.connection(with: .video)?.videoRotationAngle = 90
            }

            if captureSession.canAddOutput(pOut) {
                captureSession.addOutput(pOut)
                pOut.maxPhotoQualityPrioritization = .quality
            }

            captureSession.commitConfiguration()
            captureSession.startRunning()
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
        let boxed = SendablePixelBuffer(buffer: pb)
        let isoVal: Int?
        let shutterText: String?
        if let dev = self.videoDevice {
            isoVal = Int(dev.iso.rounded())
            let sec = CMTimeGetSeconds(dev.exposureDuration)
            if sec > 0 && sec < 1 {
                shutterText = "1/\(Int((1.0 / sec).rounded()))s"
            } else if sec >= 1 {
                shutterText = String(format: "%.1fs", sec)
            } else {
                shutterText = nil
            }
        } else {
            isoVal = nil
            shutterText = nil
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            self.livePixelBuffer = boxed.buffer
            if let isoVal { self.currentISO = isoVal }
            if let shutterText { self.shutterLabel = shutterText }
        }
    }
}

extension CameraSessionManager: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let data = photo.fileDataRepresentation()
        Task { @MainActor [weak self] in
            let image = data.flatMap { UIImage(data: $0) }
            self?.captureContinuation?.resume(returning: image)
            self?.captureContinuation = nil
        }
    }
}
