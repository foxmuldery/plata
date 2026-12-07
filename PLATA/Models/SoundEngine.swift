import AVFoundation
import Foundation
import UIKit

/// Precision mechanical foley audio engine for PLATA.
/// Plays preloaded, real-recorded mechanical camera and darkroom WAV cues using
/// rotating AVAudioPlayer pools so rapid dial/vernier detents never clip or allocate
/// on gesture hot paths. Configures AVAudioSession with `.ambient` + `.mixWithOthers`
/// to respect the hardware mute switch and never interrupt background audio.
@MainActor
final class SoundEngine: ObservableObject {
    static let shared = SoundEngine()

    private static let soundEnabledKey = "plata_sound_enabled_v1"

    enum Cue: String, CaseIterable {
        case shutterRelease = "shutter_release"
        case detentTick = "detent_tick"
        case vernierZero = "vernier_zero"
        case filterClick = "filter_click"
        case switchSnap = "switch_snap"
        case filmLoad = "film_load"
        case darkroomExpose = "darkroom_expose"
        case darkroomDone = "darkroom_done"

        /// Rotating player pool size tuned per cue's peak firing rate.
        var poolSize: Int {
            switch self {
            case .detentTick:
                return 6
            case .vernierZero, .filterClick, .switchSnap, .shutterRelease:
                return 3
            case .filmLoad, .darkroomExpose, .darkroomDone:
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
            }
        }
    }

    private struct PlayerPool {
        let players: [AVAudioPlayer]
        var nextIndex: Int = 0

        mutating func playNext(microPitchVariance: Bool = false) {
            guard !players.isEmpty else { return }
            let player = players[nextIndex]
            nextIndex = (nextIndex + 1) % players.count
            if microPitchVariance {
                player.enableRate = true
                player.rate = Float.random(in: 0.985...1.015)
            }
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
            if isSoundEnabled {
                configureAudioSession()
                if pools.isEmpty {
                    preloadAllCues()
                }
            }
        }
    }

    private var pools: [Cue: PlayerPool] = [:]
    private var lifecycleTask: Task<Void, Never>?

    private init() {
        let stored = UserDefaults.standard.object(forKey: Self.soundEnabledKey) as? Bool
        self.isSoundEnabled = stored ?? true

        configureAudioSession()
        preloadAllCues()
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

    // MARK: - Private Audio Session & Preloaded Pools

    private func play(_ cue: Cue, microPitchVariance: Bool = false) {
        guard isSoundEnabled else { return }
        if pools[cue] == nil {
            loadPool(for: cue)
        }
        pools[cue]?.playNext(microPitchVariance: microPitchVariance)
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

    private func preloadAllCues() {
        for cue in Cue.allCases {
            loadPool(for: cue)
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
            pools[cue] = PlayerPool(players: players)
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

    private func observeLifecycle() {
        lifecycleTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(
                named: UIApplication.willEnterForegroundNotification
            ) {
                guard let self else { break }
                if self.isSoundEnabled {
                    self.configureAudioSession()
                    for pool in self.pools.values {
                        pool.prepareAll()
                    }
                }
            }
        }
    }
}
