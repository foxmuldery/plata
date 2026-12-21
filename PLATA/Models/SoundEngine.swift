import AVFoundation
import Foundation
import os
import UIKit

/// Precision mechanical foley audio engine for PLATA.
/// Creates one rotating AVAudioPlayer pool per cue on first use and reuses it
/// for repeated dial/vernier detents. Reading the sound preference in QuickSnap
/// must not prepare all 26 players. Configures AVAudioSession with `.ambient` + `.mixWithOthers`
/// to respect the hardware mute switch and never interrupt background audio.
@MainActor
final class SoundEngine: ObservableObject {
    static let shared = SoundEngine()

    private static let soundEnabledKey = "plata_sound_enabled_v1"

    enum Cue: String, CaseIterable, Sendable {
        case shutterRelease = "shutter_release"
        case detentTick = "detent_tick"
        case vernierZero = "vernier_zero"
        case filterClick = "filter_click"
        case switchSnap = "switch_snap"
        case filmLoad = "film_load"
        case darkroomExpose = "darkroom_expose"
        case darkroomDone = "darkroom_done"
        case celebrationPopper = "celebration_popper"

        /// Rotating player pool size tuned per cue's peak firing rate.
        var poolSize: Int {
            switch self {
            case .detentTick:
                return 6
            case .vernierZero, .filterClick, .switchSnap, .shutterRelease:
                return 3
            case .filmLoad, .darkroomExpose, .darkroomDone, .celebrationPopper:
                return 2
            }
        }

        /// Relative playback gain so mechanical cues feel balanced as one cohesive instrument.
        var volume: Float {
            switch self {
            case .shutterRelease:
                return 0.95
            case .detentTick:
                return 0.56
            case .vernierZero:
                return 0.78
            case .filterClick:
                return 0.76
            case .switchSnap:
                return 0.78
            case .filmLoad:
                return 0.86
            case .darkroomExpose:
                return 0.82
            case .darkroomDone:
                return 0.85
            case .celebrationPopper:
                return 0.92
            }
        }
    }

    private struct PlayerPool {
        let players: [AVAudioPlayer]
        let baseVolume: Float
        var nextIndex: Int = 0

        mutating func playNext(
            microPitchVariance: Bool = false,
            rateOverride: Float? = nil,
            volumeScale: Float = 1.0
        ) {
            guard !players.isEmpty else { return }
            let player = players[nextIndex]
            nextIndex = (nextIndex + 1) % players.count
            player.enableRate = true
            if let rateOverride {
                player.rate = min(max(rateOverride, 0.5), 2.0)
            } else if microPitchVariance {
                player.rate = Float.random(in: 0.985...1.015)
            } else {
                player.rate = 1.0
            }
            player.volume = min(max(baseVolume * volumeScale, 0.0), 1.0)
            player.currentTime = 0
            player.play()
        }

        func prepareAll() {
            for player in players {
                player.prepareToPlay()
            }
        }
    }

    @Published var isSoundEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSoundEnabled, forKey: Self.soundEnabledKey)
            playback.setEnabled(isSoundEnabled)
        }
    }

    private let playback = Playback()
    private var lifecycleTask: Task<Void, Never>?

    private init() {
        let stored = UserDefaults.standard.object(forKey: Self.soundEnabledKey) as? Bool
        self.isSoundEnabled = stored ?? true

        playback.setEnabled(isSoundEnabled)
        observeLifecycle()
    }

    deinit {
        lifecycleTask?.cancel()
    }

    // MARK: - Public Mechanical Cue Triggers

    /// Crisp mechanical shutter release click (skips custom audio if system enforces regional shutter sound).
    func playShutter(systemEnforcesShutterSound: Bool = false) {
        guard !systemEnforcesShutterSound else { return }
        play(.shutterRelease, microPitchVariance: true)
    }

    func prepareQuickShutter() {
        if isSoundEnabled { playback.prewarm(.shutterRelease) }
    }

    func playQuickShutter(capped: Bool, systemEnforcesShutterSound: Bool) {
        guard !systemEnforcesShutterSound else { return }
        // Preserve the two cap sounds, including their original absolute gains.
        play(.shutterRelease, rateOverride: capped ? 0.96 : 1.055,
             volumeScale: capped ? 0.79 / Cue.shutterRelease.volume : 1)
    }

    /// Ultra-short precision mechanical knurl / vernier step tick.
    func playDetentTick() {
        play(.detentTick, microPitchVariance: true)
    }

    /// Slightly firmer metallic click when crossing the 0.0 center detent.
    func playVernierZero() {
        play(.vernierZero)
    }

    /// Crisp metallic snap when selecting an optical glass filter.
    func playFilterClick() {
        play(.filterClick)
    }

    /// Tactile mechanical toggle switch snap (Flash mode, Paper toning, Format).
    func playSwitchSnap() {
        play(.switchSnap)
    }

    /// Mechanical film-counter spring-flyback ratchet + brass stop-pin clack when resetting to `00`.
    func playCounterReset(fromCount: Int) {
        guard isSoundEnabled else { return }
        let clicks = min(max(fromCount, 0), 4)
        if clicks > 0 {
            for i in 0..<clicks {
                let delay = Double(i) * 0.023
                let rate: Float = 1.30 + Float(i) * 0.055
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.play(.detentTick, rateOverride: rate, volumeScale: 0.72)
                }
            }
            let stopDelay = Double(clicks) * 0.023 + 0.014
            DispatchQueue.main.asyncAfter(deadline: .now() + stopDelay) { [weak self] in
                self?.play(.vernierZero, rateOverride: 1.24, volumeScale: 1.0)
                self?.play(.switchSnap, rateOverride: 1.15, volumeScale: 0.90)
            }
        } else {
            play(.vernierZero, rateOverride: 1.22, volumeScale: 0.84)
            play(.switchSnap, rateOverride: 1.14, volumeScale: 0.78)
        }
    }

    /// Ultra-fine M3 metallic screw-thread micro-click synchronized with rotary cap twisting.
    func playScrewThreadTick(progress: Float, tightening: Bool) {
        guard isSoundEnabled else { return }
        let p = min(max(progress, 0.0), 1.0)
        let rate: Float = tightening ? (1.36 + p * 0.16) : (1.50 - p * 0.16)
        let vol: Float = tightening ? (0.44 + p * 0.20) : (0.60 - p * 0.18)
        play(.detentTick, rateOverride: rate, volumeScale: vol)
    }

    /// Distinct mechanical release pop (unscrewed) vs authoritative bottom-out lock (tightened).
    func playScrewCapToggle(installed: Bool) {
        guard isSoundEnabled else { return }
        if installed {
            play(.vernierZero, rateOverride: 0.94, volumeScale: 1.0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.032) { [weak self] in
                self?.play(.switchSnap, rateOverride: 0.92, volumeScale: 0.96)
            }
        } else {
            play(.filterClick, rateOverride: 1.20, volumeScale: 0.88)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.036) { [weak self] in
                self?.play(.switchSnap, rateOverride: 1.16, volumeScale: 0.82)
            }
        }
    }

    /// Solid mechanical cassette / latch click when loading a film stock.
    /// Authentic 35mm film-loading latch thud + 4-tooth mechanical film-advance lever wind & spring return clack.
    func playFilmLoad() {
        play(.filmLoad)
        guard isSoundEnabled else { return }
        let ratchetDelays: [TimeInterval] = [0.115, 0.170, 0.225, 0.280]
        for delay in ratchetDelays {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.play(.detentTick, microPitchVariance: true)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.355) { [weak self] in
            self?.play(.switchSnap)
        }
    }

    /// Mechanical darkroom enlarger timer relay click & ticking start.
    func playDarkroomExpose() {
        play(.darkroomExpose)
    }

    /// Subtle crisp mechanical darkroom timer completion ping/click.
    func playDarkroomComplete() {
        play(.darkroomDone)
    }

    /// Real-recorded party-popper burst + paper confetti shimmer for Ag47+ activation celebration.
    func playCelebrationPopper() {
        play(.celebrationPopper)
    }

    // MARK: - Private Audio Session & Player Pools

    private func play(
        _ cue: Cue,
        microPitchVariance: Bool = false,
        rateOverride: Float? = nil,
        volumeScale: Float = 1.0
    ) {
        guard isSoundEnabled else { return }
        playback.enqueue(cue, microPitchVariance: microPitchVariance,
                         rateOverride: rateOverride, volumeScale: volumeScale)
    }

    /// Only the serial queue accesses the audio session and mutable players.
    /// Muting can invalidate a pending cue while a cold pool is still being prepared.
    private final class Playback: @unchecked Sendable {
        private let queue = DispatchQueue(label: "com.plata.darkroom.audio", qos: .userInitiated)
        private let enabled = OSAllocatedUnfairLock(initialState: false)
        private var pools: [Cue: PlayerPool] = [:]

        func setEnabled(_ value: Bool) {
            enabled.withLock { $0 = value }
            if value { prepare() }
        }

        func prepare() {
            queue.async { [self] in
                guard enabled.withLock({ $0 }) else { return }
                configureAudioSession()
                for pool in pools.values { pool.prepareAll() }
            }
        }

        func prewarm(_ cue: Cue) {
            queue.async { [self] in
                guard enabled.withLock({ $0 }), pools[cue] == nil else { return }
                loadPool(for: cue)
            }
        }

        func enqueue(_ cue: Cue, microPitchVariance: Bool, rateOverride: Float?, volumeScale: Float) {
            queue.async { [self] in
                guard enabled.withLock({ $0 }) else { return }
                if pools[cue] == nil { loadPool(for: cue) }
                guard enabled.withLock({ $0 }) else { return }
                pools[cue]?.playNext(microPitchVariance: microPitchVariance,
                                    rateOverride: rateOverride, volumeScale: volumeScale)
            }
        }

        private func configureAudioSession() {
            let session = AVAudioSession.sharedInstance()
            do {
                try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
                try session.setActive(true, options: [])
            } catch {
                // Non-fatal: camera and darkroom UX remain fully functional even if audio session is busy.
            }
        }

        private func loadPool(for cue: Cue) {
            guard let url = resolveURL(for: cue) else { return }
            var players: [AVAudioPlayer] = []
            players.reserveCapacity(cue.poolSize)

            for _ in 0..<cue.poolSize {
                if let player = try? AVAudioPlayer(contentsOf: url) {
                    player.volume = cue.volume
                    player.prepareToPlay()
                    players.append(player)
                }
            }

            if !players.isEmpty {
                pools[cue] = PlayerPool(players: players, baseVolume: cue.volume)
            }
        }

        private func resolveURL(for cue: Cue) -> URL? {
            if let subdirURL = Bundle.main.url(
                forResource: cue.rawValue,
                withExtension: "wav",
                subdirectory: "Sounds"
            ) {
                return subdirURL
            }
            return Bundle.main.url(forResource: cue.rawValue, withExtension: "wav")
        }
    }

    private func observeLifecycle() {
        lifecycleTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: UIApplication.willEnterForegroundNotification
            ) {
                guard let self else { break }
                if self.isSoundEnabled {
                    self.playback.prepare()
                }
            }
        }
    }
}
