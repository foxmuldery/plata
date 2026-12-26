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
        case shutterReleaseFast
        case shutterReleaseSlow
        case darkroomExposeStart
        case darkroomExposeComplete
        case superSnapLevelLock
        case superSnapFocusStep
        case superSnapFocusHome
        case superSnapFocusInf
        case superSnapFrontCurtain
        case superSnapDiskConfirm
        case superSnapBlurWarning
        case superSnapRollRewind
        case counterResetSnap
        case screwCapPopOff
        case screwCapSeatLock
        case celebrationBurst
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
    /// Angular-velocity throttle (>= 22ms) to prevent Pacinian corpuscle numbness during fast 120Hz wheel spins.
    private var lastDialTickTime: CFTimeInterval = 0
    private var lastScrewTickTime: CFTimeInterval = 0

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

    /// Razor-sharp mechanical knurl tick for vernier steps and film wheel detents (22ms anti-fatigue throttle).
    func dialTick() {
        guard isHapticsEnabled else { return }
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastDialTickTime >= 0.022 else { return }
        lastDialTickTime = now
        if !playPattern(.dialTick) {
            lightImpact.impactOccurred(intensity: 0.68)
            lightImpact.prepare()
        }
    }

    /// Unmistakable double-notch mechanical snap when crossing the 0.0 vernier center detent.
    func vernierZeroDetent() {
        guard isHapticsEnabled else { return }
        if !playPattern(.vernierZeroDetent) {
            rigidImpact.impactOccurred(intensity: 0.95)
            rigidImpact.prepare()
        }
    }

    /// Crisp optical filter bayonet or recessed key click.
    func keyClick() {
        guard isHapticsEnabled else { return }
        if !playPattern(.keyClick) {
            mediumImpact.impactOccurred(intensity: 0.86)
            mediumImpact.prepare()
        }
    }

    /// Positive mechanical toggle switch throw (Flash, Paper Toning, Format).
    func switchSnap() {
        guard isHapticsEnabled else { return }
        if !playPattern(.switchSnap) {
            rigidImpact.impactOccurred(intensity: 0.98)
            rigidImpact.prepare()
        }
    }

    /// Firm charge confirmation when long-pressing the film wheel to open the catalog.
    func longPressEngage() {
        guard isHapticsEnabled else { return }
        if !playPattern(.longPressEngage) {
            rigidImpact.impactOccurred(intensity: 1.00)
            rigidImpact.prepare()
        }
    }

    /// Satisfying two-beat mechanical cassette lock-in when loading a film stock.
    func filmLoadConfirm() {
        guard isHapticsEnabled else { return }
        if !playPattern(.filmLoadConfirm) {
            rigidImpact.impactOccurred(intensity: 1.00)
            rigidImpact.prepare()
        }
    }

    /// Authentic zero-latency mechanical leaf shutter:
    /// - Fast shutter (<= 1/30s): instant t=0ms front curtain + t=52ms muted rear curtain
    /// - Slow shutter (> 1/30s): single t=0ms release pulse (omits 2nd curtain to protect optical stabilization)
    func shutterRelease(isSlowShutter: Bool = false) {
        guard isHapticsEnabled else { return }
        let patternId: PatternID = isSlowShutter ? .shutterReleaseSlow : .shutterReleaseFast
        if !playPattern(patternId) {
            rigidImpact.impactOccurred(intensity: 1.00)
            rigidImpact.prepare()
        }
    }

    /// Tactile exposure relay click followed by subtle rhythmic mechanical clockwork pulses (~0.55s).
    func darkroomExposeStart() {
        guard isHapticsEnabled else { return }
        if !playPattern(.darkroomExposeStart) {
            rigidImpact.impactOccurred(intensity: 0.96)
            rigidImpact.prepare()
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

    /// Celebratory party-popper burst + sparkling tactile decay for Ag47+ activation.
    func celebrationBurst() {
        guard isHapticsEnabled else { return }
        if !playPattern(.celebrationBurst) {
            notificationGen.notificationOccurred(.success)
            notificationGen.prepare()
        }
    }

    // MARK: - Super-Snap Blind Haptic Language Dictionary (80–90ms inter-pulse > 61ms human threshold)

    func superSnapLevelLock() {
        guard isHapticsEnabled else { return }
        if !playPattern(.superSnapLevelLock) {
            lightImpact.impactOccurred(intensity: 0.75)
        }
    }

    func superSnapFocusStep(stop: SuperSnapFocusStop) {
        guard isHapticsEnabled else { return }
        let patternId: PatternID
        switch stop {
        case .m2_5: patternId = .superSnapFocusHome
        case .inf:  patternId = .superSnapFocusInf
        default:    patternId = .superSnapFocusStep
        }
        if !playPattern(patternId) {
            if stop == .m2_5 {
                rigidImpact.impactOccurred(intensity: 0.96)
            } else {
                lightImpact.impactOccurred(intensity: 0.72)
            }
        }
    }

    func superSnapShutterFrontCurtain() {
        guard isHapticsEnabled else { return }
        if !playPattern(.superSnapFrontCurtain) {
            rigidImpact.impactOccurred(intensity: 1.00)
        }
    }

    func superSnapShutterDiskConfirm() {
        guard isHapticsEnabled else { return }
        if !playPattern(.superSnapDiskConfirm) {
            mediumImpact.impactOccurred(intensity: 0.82)
        }
    }

    func superSnapBlurWarning() {
        guard isHapticsEnabled else { return }
        if !playPattern(.superSnapBlurWarning) {
            notificationGen.notificationOccurred(.warning)
        }
    }

    func superSnapRollRewindComplete() {
        guard isHapticsEnabled else { return }
        if !playPattern(.superSnapRollRewind) {
            notificationGen.notificationOccurred(.success)
        }
    }

    // MARK: - QuickSnap Mechanical Counter Reset & M3 Helical Screw-Thread Haptics

    /// Crisp spring-flyback odometer teeth + brass stop-pin snap when QuickSnap counter resets to `00`.
    func counterReset(fromCount: Int) {
        guard isHapticsEnabled else { return }
        if fromCount > 0 {
            if !playPattern(.counterResetSnap) {
                rigidImpact.impactOccurred(intensity: 1.00)
                rigidImpact.prepare()
            }
        } else {
            if !playPattern(.vernierZeroDetent) {
                rigidImpact.impactOccurred(intensity: 0.95)
                rigidImpact.prepare()
            }
        }
    }

    /// Tactile M3 helical metal screw-thread step: short textured micro-friction buzz + sharp metallic thread ridge
    /// with realistic torque curve (breakaway resistance when unscrewing; seating torque ramp when tightening).
    func screwThreadStep(progress: Float, tightening: Bool) {
        guard isHapticsEnabled else { return }
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastScrewTickTime >= 0.024 else { return }
        lastScrewTickTime = now

        let p = min(max(progress, 0.0), 1.0)
        // Torque curve: unscrewing starts snug then eases; tightening glides then ramps snug on final turn.
        let ridgeIntensity: Float = min(1.0, tightening
            ? (0.62 + 0.36 * p * p)
            : (0.88 - 0.26 * p))
        let frictionIntensity: Float = min(1.0, tightening
            ? (0.36 + 0.24 * p)
            : (0.54 - 0.18 * p))
        let sharpness: Float = tightening ? (0.88 + 0.08 * p) : (0.94 - 0.08 * p)

        if supportsCoreHaptics {
            if !isEngineRunning || engine == nil { startEngineIfNeeded() }
            if let engine, isEngineRunning,
               let pattern = makePattern([
                   continuous(at: 0.0, duration: 0.026, intensity: frictionIntensity, sharpness: 0.90),
                   transient(at: 0.004, intensity: ridgeIntensity, sharpness: sharpness)
               ]) {
                do {
                    let player = try engine.makePlayer(with: pattern)
                    try player.start(atTime: CHHapticTimeImmediate)
                    return
                } catch {
                    isEngineRunning = false
                }
            }
        }
        rigidImpact.impactOccurred(intensity: CGFloat(ridgeIntensity))
        rigidImpact.prepare()
    }

    /// Clean thread-exit release pop when soft-shutter cap finishes unscrewing.
    func screwCapPopOff() {
        guard isHapticsEnabled else { return }
        if !playPattern(.screwCapPopOff) {
            rigidImpact.impactOccurred(intensity: 0.96)
            rigidImpact.prepare()
        }
    }

    /// Authoritative metal bottom-out & final snug torque lock when screwing soft-shutter cap back on.
    func screwCapSeatLock() {
        guard isHapticsEnabled else { return }
        if !playPattern(.screwCapSeatLock) {
            rigidImpact.impactOccurred(intensity: 1.00)
            rigidImpact.prepare()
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

        // 1. Calibrated mechanical knurl 1/3 EV detent (boosted one tier, crisp without harsh clipping)
        patterns[.dialTick] = makePattern([
            transient(at: 0.0, intensity: 0.65, sharpness: 0.84)
        ])

        // 2. Unmistakable center-zero detent slot
        patterns[.vernierZeroDetent] = makePattern([
            transient(at: 0.0, intensity: 0.98, sharpness: 0.65),
            transient(at: 0.032, intensity: 0.70, sharpness: 0.78)
        ])

        // 3. Crisp optical filter bayonet / recessed key click
        patterns[.keyClick] = makePattern([
            transient(at: 0.0, intensity: 0.96, sharpness: 0.72)
        ])

        // 4. Positive mechanical toggle switch throw
        patterns[.switchSnap] = makePattern([
            transient(at: 0.0, intensity: 0.72, sharpness: 0.58),
            transient(at: 0.024, intensity: 1.00, sharpness: 0.80)
        ])

        // 5. Heavy mechanical charge confirmation with 10ms anti-cancellation isolation gap before snap
        patterns[.longPressEngage] = makePattern([
            continuous(at: 0.0, duration: 0.045, intensity: 0.66, sharpness: 0.36),
            transient(at: 0.055, intensity: 1.00, sharpness: 0.80)
        ])

        // 6. Satisfying two-beat mechanical cassette lock-in
        patterns[.filmLoadConfirm] = makePattern([
            transient(at: 0.0, intensity: 0.92, sharpness: 0.52),
            transient(at: 0.115, intensity: 1.00, sharpness: 0.86)
        ])

        // 7a. Zero-latency dual-curtain mechanical leaf shutter (t=0ms front + t=52ms rear curtain)
        patterns[.shutterReleaseFast] = makePattern([
            transient(at: 0.0, intensity: 1.00, sharpness: 0.90),
            transient(at: 0.052, intensity: 0.78, sharpness: 0.40)
        ])

        // 7b. OIS-safe slow-shutter release (single front-curtain pulse, zero mid-exposure shake)
        patterns[.shutterReleaseSlow] = makePattern([
            transient(at: 0.0, intensity: 1.00, sharpness: 0.86)
        ])

        // 8. Weighted darkroom expose plunger (45ms rising continuous + 10ms gap + crisp relay click)
        patterns[.darkroomExposeStart] = makePattern([
            continuous(at: 0.0, duration: 0.045, intensity: 0.70, sharpness: 0.35),
            transient(at: 0.055, intensity: 1.00, sharpness: 0.82),
            transient(at: 0.200, intensity: 0.50, sharpness: 0.85),
            transient(at: 0.340, intensity: 0.52, sharpness: 0.85),
            transient(at: 0.480, intensity: 0.50, sharpness: 0.85)
        ])

        // 9. Clean double-tap completion confirmation
        patterns[.darkroomExposeComplete] = makePattern([
            transient(at: 0.0, intensity: 0.96, sharpness: 0.86),
            transient(at: 0.095, intensity: 1.00, sharpness: 0.92)
        ])

        // 10. Super-Snap Blind Haptic Dictionary (strict 80–90ms spacing > 61ms human temporal threshold)
        patterns[.superSnapLevelLock] = makePattern([
            transient(at: 0.0, intensity: 0.60, sharpness: 0.80)
        ])
        patterns[.superSnapFocusStep] = makePattern([
            transient(at: 0.0, intensity: 0.70, sharpness: 0.80)
        ])
        patterns[.superSnapFocusHome] = makePattern([
            transient(at: 0.0, intensity: 0.75, sharpness: 0.85),
            transient(at: 0.082, intensity: 0.92, sharpness: 0.90)
        ])
        patterns[.superSnapFocusInf] = makePattern([
            transient(at: 0.0, intensity: 0.95, sharpness: 0.25)
        ])
        patterns[.superSnapFrontCurtain] = makePattern([
            transient(at: 0.0, intensity: 1.00, sharpness: 0.90)
        ])
        patterns[.superSnapDiskConfirm] = makePattern([
            transient(at: 0.0, intensity: 0.80, sharpness: 0.35)
        ])
        patterns[.superSnapBlurWarning] = makePattern([
            transient(at: 0.0, intensity: 0.96, sharpness: 0.20),
            transient(at: 0.090, intensity: 0.96, sharpness: 0.20),
            transient(at: 0.180, intensity: 1.00, sharpness: 0.15)
        ])
        patterns[.superSnapRollRewind] = makePattern([
            continuous(at: 0.0, duration: 0.180, intensity: 0.88, sharpness: 0.30),
            transient(at: 0.260, intensity: 1.00, sharpness: 0.25)
        ])

        // 11. QuickSnap mechanical odometer spring-flyback reset + brass stop-pin clack
        patterns[.counterResetSnap] = makePattern([
            transient(at: 0.000, intensity: 0.66, sharpness: 0.92),
            transient(at: 0.023, intensity: 0.72, sharpness: 0.93),
            transient(at: 0.046, intensity: 0.78, sharpness: 0.94),
            transient(at: 0.080, intensity: 1.00, sharpness: 0.84)
        ])

        // 12. QuickSnap M3 cap thread-exit release pop vs solid bottom-out seat lock
        patterns[.screwCapPopOff] = makePattern([
            transient(at: 0.000, intensity: 0.94, sharpness: 0.88),
            transient(at: 0.044, intensity: 0.68, sharpness: 0.68)
        ])
        patterns[.screwCapSeatLock] = makePattern([
            transient(at: 0.000, intensity: 0.85, sharpness: 0.86),
            transient(at: 0.036, intensity: 1.00, sharpness: 0.92),
            continuous(at: 0.052, duration: 0.034, intensity: 0.56, sharpness: 0.62)
        ])

        // 13. Celebratory party-popper pop + rising micro-confetti sparkle ticks
        patterns[.celebrationBurst] = makePattern([
            transient(at: 0.000, intensity: 1.00, sharpness: 0.92),
            transient(at: 0.085, intensity: 0.96, sharpness: 0.80),
            transient(at: 0.175, intensity: 0.68, sharpness: 0.90),
            transient(at: 0.255, intensity: 0.74, sharpness: 0.92),
            transient(at: 0.340, intensity: 0.56, sharpness: 0.88)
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
