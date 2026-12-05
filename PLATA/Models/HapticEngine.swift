import CoreHaptics
import Foundation
import UIKit

/// Precision mechanical instrument haptic feedback engine for PLATA.
/// Uses CoreHaptics custom transient & continuous waveforms for authentic tactile physics
/// (knurled dials, center-zero detents, optical filter clicks, two-stage shutter, darkroom timer),
/// with automatic lifecycle recovery and graceful UIKit feedback fallback.
@MainActor
final class HapticEngine: ObservableObject {
    static let shared = HapticEngine()

    private static let hapticsEnabledKey = "plata_haptics_enabled_v1"

    private enum PatternID: CaseIterable {
        case dialTick
        case vernierZeroDetent
        case keyClick
        case switchSnap
        case longPressEngage
        case filmLoadConfirm
        case shutterRelease
        case darkroomExposeStart
        case darkroomExposeComplete
    }

    @Published var isHapticsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isHapticsEnabled, forKey: Self.hapticsEnabledKey)
            if isHapticsEnabled {
                startEngineIfNeeded()
                prepareFallbackGenerators()
            } else {
                stopEngine()
            }
        }
    }

    private let supportsCoreHaptics: Bool
    private var engine: CHHapticEngine?
    private var isEngineRunning: Bool = false
    private var patterns: [PatternID: CHHapticPattern] = [:]

    // Graceful UIKit fallback generators (used on unsupported hardware or transient CoreHaptics failure)
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private let selectionGen = UISelectionFeedbackGenerator()
    private let notificationGen = UINotificationFeedbackGenerator()

    private var foregroundTask: Task<Void, Never>?
    private var activeTask: Task<Void, Never>?

    private init() {
        let stored = UserDefaults.standard.object(forKey: Self.hapticsEnabledKey) as? Bool
        self.isHapticsEnabled = stored ?? true
        self.supportsCoreHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics

        prepareFallbackGenerators()
        buildPatterns()

        if isHapticsEnabled {
            createAndStartEngine()
        }
        observeAppLifecycle()
    }

    deinit {
        foregroundTask?.cancel()
        activeTask?.cancel()
    }

    // MARK: - Precision Mechanical Waveforms

    /// Razor-sharp mechanical knurl tick for vernier steps and film wheel detents.
    func dialTick() {
        guard isHapticsEnabled else { return }
        if !playPattern(.dialTick) {
            selectionGen.selectionChanged()
            selectionGen.prepare()
        }
    }

    /// Unmistakable double-notch mechanical snap when crossing the 0.0 vernier center detent.
    func vernierZeroDetent() {
        guard isHapticsEnabled else { return }
        if !playPattern(.vernierZeroDetent) {
            mediumImpact.impactOccurred(intensity: 0.80)
            mediumImpact.prepare()
        }
    }

    /// Crisp optical filter bayonet or recessed key click.
    func keyClick() {
        guard isHapticsEnabled else { return }
        if !playPattern(.keyClick) {
            lightImpact.impactOccurred(intensity: 0.72)
            lightImpact.prepare()
        }
    }

    /// Positive mechanical toggle switch throw (Flash, Paper Toning, Format).
    func switchSnap() {
        guard isHapticsEnabled else { return }
        if !playPattern(.switchSnap) {
            mediumImpact.impactOccurred(intensity: 0.85)
            mediumImpact.prepare()
        }
    }

    /// Firm charge confirmation when long-pressing the film wheel to open the catalog.
    func longPressEngage() {
        guard isHapticsEnabled else { return }
        if !playPattern(.longPressEngage) {
            mediumImpact.impactOccurred(intensity: 0.92)
            mediumImpact.prepare()
        }
    }

    /// Satisfying two-beat mechanical cassette lock-in when loading a film stock.
    func filmLoadConfirm() {
        guard isHapticsEnabled else { return }
        if !playPattern(.filmLoadConfirm) {
            rigidImpact.impactOccurred(intensity: 0.92)
            rigidImpact.prepare()
        }
    }

    /// Authentic two-stage mechanical shutter (18ms pre-travel -> crisp curtain release transient).
    func shutterRelease() {
        guard isHapticsEnabled else { return }
        if !playPattern(.shutterRelease) {
            rigidImpact.impactOccurred(intensity: 1.0)
            rigidImpact.prepare()
        }
    }

    /// Tactile exposure relay click followed by subtle rhythmic mechanical clockwork pulses (~0.55s).
    func darkroomExposeStart() {
        guard isHapticsEnabled else { return }
        if !playPattern(.darkroomExposeStart) {
            mediumImpact.impactOccurred(intensity: 0.85)
            mediumImpact.prepare()
        }
    }

    /// Clean double-tap completion confirmation when darkroom exposure finishes.
    func darkroomExposeComplete() {
        guard isHapticsEnabled else { return }
        if !playPattern(.darkroomExposeComplete) {
            notificationGen.notificationOccurred(.success)
            notificationGen.prepare()
        }
    }

    // MARK: - CoreHaptics Engine Lifecycle

    private func createAndStartEngine() {
        guard supportsCoreHaptics else { return }

        do {
            let newEngine = try CHHapticEngine()
            // Keep CoreHaptics purely tactile so it never ducks or interrupts audio playback.
            newEngine.playsHapticsOnly = true
            newEngine.isAutoShutdownEnabled = true

            newEngine.resetHandler = { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isEngineRunning = false
                    if self.isHapticsEnabled {
                        self.startEngineIfNeeded()
                    }
                }
            }

            newEngine.stoppedHandler = { [weak self] reason in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isEngineRunning = false
                    if reason == .engineDestroyed {
                        self.engine = nil
                    }
                }
            }

            self.engine = newEngine
            try newEngine.start()
            self.isEngineRunning = true
        } catch {
            self.engine = nil
            self.isEngineRunning = false
        }
    }

    private func startEngineIfNeeded() {
        guard supportsCoreHaptics, isHapticsEnabled else { return }

        if engine == nil {
            createAndStartEngine()
            return
        }

        guard !isEngineRunning else { return }
        do {
            try engine?.start()
            isEngineRunning = true
        } catch {
            // Recreate engine cleanly if restart fails after audio/system reset.
            engine = nil
            isEngineRunning = false
            createAndStartEngine()
        }
    }

    private func stopEngine() {
        guard let engine else { return }
        isEngineRunning = false
        engine.stop(completionHandler: nil)
    }

    private func playPattern(_ id: PatternID) -> Bool {
        guard supportsCoreHaptics, let pattern = patterns[id] else {
            return false
        }

        if !isEngineRunning || engine == nil {
            startEngineIfNeeded()
        }
        guard let engine, isEngineRunning else {
            return false
        }

        do {
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            // Engine may have auto-shutdown cleanly while idle; attempt one immediate restart.
            isEngineRunning = false
            startEngineIfNeeded()
            guard let recoveredEngine = self.engine, isEngineRunning else {
                return false
            }
            do {
                let player = try recoveredEngine.makePlayer(with: pattern)
                try player.start(atTime: CHHapticTimeImmediate)
                return true
            } catch {
                return false
            }
        }
    }

    private func prepareFallbackGenerators() {
        lightImpact.prepare()
        mediumImpact.prepare()
        rigidImpact.prepare()
        selectionGen.prepare()
        notificationGen.prepare()
    }

    private func observeAppLifecycle() {
        foregroundTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: UIApplication.willEnterForegroundNotification
            ) {
                guard let self else { break }
                if self.isHapticsEnabled {
                    self.startEngineIfNeeded()
                    self.prepareFallbackGenerators()
                }
            }
        }

        activeTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: UIApplication.didBecomeActiveNotification
            ) {
                guard let self else { break }
                if self.isHapticsEnabled {
                    self.startEngineIfNeeded()
                }
            }
        }
    }

    // MARK: - Precision Pattern Library

    private func buildPatterns() {
        guard supportsCoreHaptics else { return }

        // 1. Razor-sharp mechanical knurl tick
        patterns[.dialTick] = makePattern([
            transient(at: 0.0, intensity: 0.52, sharpness: 0.92)
        ])

        // 2. Unmistakable double-notch mechanical center-zero snap
        patterns[.vernierZeroDetent] = makePattern([
            transient(at: 0.0, intensity: 0.82, sharpness: 0.88),
            transient(at: 0.028, intensity: 0.50, sharpness: 0.95)
        ])

        // 3. Crisp optical filter / recessed key click
        patterns[.keyClick] = makePattern([
            transient(at: 0.0, intensity: 0.68, sharpness: 0.86),
            transient(at: 0.015, intensity: 0.26, sharpness: 0.72)
        ])

        // 4. Positive mechanical toggle switch throw
        patterns[.switchSnap] = makePattern([
            transient(at: 0.0, intensity: 0.52, sharpness: 0.58),
            transient(at: 0.022, intensity: 0.90, sharpness: 0.86)
        ])

        // 5. Firm charge confirmation when long-pressing film wheel to open catalog
        patterns[.longPressEngage] = makePattern([
            continuous(at: 0.0, duration: 0.055, intensity: 0.44, sharpness: 0.38),
            transient(at: 0.055, intensity: 0.88, sharpness: 0.80)
        ])

        // 6. Satisfying two-beat mechanical cassette lock-in
        patterns[.filmLoadConfirm] = makePattern([
            transient(at: 0.0, intensity: 0.72, sharpness: 0.52),
            transient(at: 0.115, intensity: 0.96, sharpness: 0.88)
        ])

        // 7. Authentic two-stage mechanical shutter (18ms pre-travel -> crisp curtain release)
        patterns[.shutterRelease] = makePattern([
            transient(at: 0.0, intensity: 0.42, sharpness: 0.72),
            transient(at: 0.018, intensity: 1.00, sharpness: 0.94),
            transient(at: 0.048, intensity: 0.30, sharpness: 0.56)
        ])

        // 8. Tactile exposure relay click + subtle rhythmic mechanical clockwork pulses (~0.55s)
        patterns[.darkroomExposeStart] = makePattern([
            transient(at: 0.0, intensity: 0.86, sharpness: 0.84),
            transient(at: 0.140, intensity: 0.30, sharpness: 0.88),
            transient(at: 0.275, intensity: 0.32, sharpness: 0.88),
            transient(at: 0.410, intensity: 0.30, sharpness: 0.88),
            transient(at: 0.545, intensity: 0.34, sharpness: 0.90)
        ])

        // 9. Clean double-tap completion confirmation
        patterns[.darkroomExposeComplete] = makePattern([
            transient(at: 0.0, intensity: 0.78, sharpness: 0.86),
            transient(at: 0.095, intensity: 0.92, sharpness: 0.92)
        ])
    }

    private func transient(at time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ],
            relativeTime: time
        )
    }

    private func continuous(
        at time: TimeInterval,
        duration: TimeInterval,
        intensity: Float,
        sharpness: Float
    ) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ],
            relativeTime: time,
            duration: duration
        )
    }

    private func makePattern(_ events: [CHHapticEvent]) -> CHHapticPattern? {
        try? CHHapticPattern(events: events, parameters: [])
    }
}
