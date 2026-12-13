import AVKit
import CoreMotion
import Foundation
import SwiftUI
import UIKit

/// Precision CoreMotion optical horizon level monitor for rangefinder framing.
/// Samples gravity at 30 Hz, computes smooth roll angle relative to the active cardinal axis
/// (Portrait or Landscape), triggers a crisp mechanical haptic detent when crossing ±1.0° true level,
/// and announces level lock cleanly via VoiceOver with debounce.
@MainActor
final class HorizonLevelMonitor: ObservableObject {
    @Published private(set) var rollDegrees: Double = 0.0
    @Published private(set) var isLevel: Bool = true
    @Published private(set) var isFlatOrInactive: Bool = true
    /// IMU downward-pitch pocket guard (top edge pointing >70° down -> prevents pocket touch-down misfire without hijacking proximity blackout).
    @Published private(set) var isPocketInverted: Bool = false

    var levelFeedbackEnabled = true
    private let motionManager = CMMotionManager()
    private var isRunning = false
    private var filteredDegrees: Double = 0.0
    private var wasLevel: Bool = false
    private var lastLevelHapticTime: CFTimeInterval = 0
    private var lastVoiceOverAnnounceTime: CFTimeInterval = 0

    func start() {
        guard !isRunning else { return }
        guard motionManager.isDeviceMotionAvailable else {
            // Simulator or unsupported device: show clean level reticle inactive
            isFlatOrInactive = true
            return
        }
        isRunning = true
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let g = motion?.gravity else { return }
            Task { @MainActor in
                self.processGravity(x: g.x, y: g.y, z: g.z)
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        motionManager.stopDeviceMotionUpdates()
        isFlatOrInactive = true
        wasLevel = false
    }

    private func processGravity(x: Double, y: Double, z: Double) {
        guard isRunning else { return }
        // Upside-down in pocket: top of phone pointing strongly downward (gravity +y > 0.94 => >70° inverted)
        let inverted = y > 0.94 && abs(x) < 0.34
        if inverted != isPocketInverted {
            isPocketInverted = inverted
        }

        // Hide horizon reticle when pointing nearly straight down (flat-lay) or straight up
        if abs(z) > 0.86 {
            isFlatOrInactive = true
            wasLevel = false
            return
        }
        isFlatOrInactive = false

        // Angle of gravity projected on screen plane; measure deviation from nearest 90° cardinal axis
        let rawAngleDeg = atan2(x, -y) * 180.0 / .pi
        let nearestCardinal = (rawAngleDeg / 90.0).rounded() * 90.0
        let delta = max(-35.0, min(35.0, rawAngleDeg - nearestCardinal))

        // Exponential low-pass filter for buttery fluid reticle motion without micro-jitter
        filteredDegrees = filteredDegrees * 0.76 + delta * 0.24
        rollDegrees = filteredDegrees

        let nowLevel = abs(filteredDegrees) <= 1.05
        isLevel = nowLevel

        if levelFeedbackEnabled && nowLevel && !wasLevel {
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastLevelHapticTime > 0.65 {
                lastLevelHapticTime = now
                HapticEngine.shared.vernierZeroDetent()
            }
            if UIAccessibility.isVoiceOverRunning && (now - lastVoiceOverAnnounceTime > 3.5) {
                lastVoiceOverAnnounceTime = now
                UIAccessibility.post(notification: .announcement, argument: PlataL10n.translate("画面已水平"))
            }
        }
        wasLevel = nowLevel
    }
}

/// Official iOS 17.2+ hardware volume-button blind shutter bridge (`AVCaptureEventInteraction`).
/// Captures Volume Up / Volume Down presses without hijacking system audio or showing volume HUD.
struct VolumeShutterBridgeView: UIViewRepresentable {
    var isEnabled: Bool
    var onShutterTrigger: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onShutterTrigger: onShutterTrigger)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        if #available(iOS 17.2, *) {
            let interaction = AVCaptureEventInteraction { [weak coordinator = context.coordinator] event in
                if event.phase == .began {
                    Task { @MainActor in
                        coordinator?.fireIfEnabled()
                    }
                }
            }
            interaction.isEnabled = isEnabled
            view.addInteraction(interaction)
            context.coordinator.interactionObj = interaction
        }
        context.coordinator.isEnabled = isEnabled
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onShutterTrigger = onShutterTrigger
        context.coordinator.isEnabled = isEnabled
        if #available(iOS 17.2, *),
           let interaction = context.coordinator.interactionObj as? AVCaptureEventInteraction {
            interaction.isEnabled = isEnabled
        }
    }

    final class Coordinator {
        var onShutterTrigger: () -> Void
        var isEnabled: Bool = true
        var interactionObj: AnyObject?

        init(onShutterTrigger: @escaping () -> Void) {
            self.onShutterTrigger = onShutterTrigger
        }

        @MainActor
        func fireIfEnabled() {
            guard isEnabled else { return }
            onShutterTrigger()
        }
    }
}
