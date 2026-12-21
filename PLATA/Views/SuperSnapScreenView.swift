import AVFoundation
import SwiftUI
import UIKit

/// Report #7 Dual-State Optical Dark-Field Console ("Super-Snap").
/// - Pure OLED #000000 dark-field instrument deck (APL < 4%) with 60s +/-2px pixel-shift anti-burn-in.
/// - Explicit compliance architecture: keeps system green privacy indicator visible,
///   permanent brushed-silver [× EXIT] button, SUPER-SNAP · 24MM nameplate, and 6pt signal-red (#D93025)
///   ACTIVE tally lamp that pulses 120ms on every shot.
/// - Middle instrument deck: 1px electronic horizon level (±1.5° haptic lock) + 6-stop focus vernier
///   (default 2.5m with live thin-lens DOF) + metering row + hold-150ms Peek-to-Frame 38% B&W preview window.
/// - Bottom 38% full-width ambidextrous blind touch shutter plate (Touch-Down instant release + horizontal focus swipe).
struct SuperSnapScreenView: View {
    @ObservedObject var camera: CameraSessionManager
    let horizonMonitor: HorizonLevelMonitor
    @ObservedObject var rollStore: SuperSnapRollStore
    @EnvironmentObject private var recipeStore: RecipeStore
    @ObservedObject private var l10n = PlataL10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared

    let activeFilter: OpticalColorFilter
    let onExit: () -> Void
    let onOpenContactSheet: (SuperSnapRoll) -> Void

    @State private var focusStop: SuperSnapFocusStop = .defaultStop
    @State private var isPeeking: Bool = false
    @State private var tallyPulse: Bool = false
    @State private var isStandbyDimmed: Bool = false
    @State private var savingFrame = false
    @State private var isPocketLocked: Bool = false
    @State private var pixelShiftOffset: CGSize = .zero
    @State private var lastActivityAt: Date = Date()
    @State private var swipeAccumulatedX: CGFloat = 0
    @State private var didSlideDuringTouch: Bool = false
    @State private var isTouchDownCaptured: Bool = false
    @GestureState private var plateTouched = false
    @State private var statusLine: String? = nil
    @State private var savedEVBeforeSnap: Float = 0.0
    @State private var savedFocusBeforeSnap: SnapFocusMode = .af

    private let signalRed = Color(red: 217.0 / 255.0, green: 48.0 / 255.0, blue: 37.0 / 255.0) // #D93025 functional tally red
    private let instrumentSilver = Color(red: 224.0 / 255.0, green: 224.0 / 255.0, blue: 224.0 / 255.0) // #E0E0E0
    private let mutedScale = Color(red: 142.0 / 255.0, green: 146.0 / 255.0, blue: 153.0 / 255.0) // #8E9299
    private let shutterPlateBg = Color(red: 13.0 / 255.0, green: 14.0 / 255.0, blue: 16.0 / 255.0) // #0D0E10
    private let silverHairline = Color(red: 44.0 / 255.0, green: 47.0 / 255.0, blue: 51.0 / 255.0) // #2C2F33

    private var dofRange: ThinLensDOFRange {
        ThinLensDOFSolver.compute(distanceMeters: focusStop.distanceMeters)
    }

    private var shutterTier: SuperSnapShutterTier {
        SuperSnapExposurePolicy.tier(forShutterSeconds: camera.currentExposureSeconds)
    }

    var body: some View {
        GeometryReader { geo in
            let shutterH = max(geo.size.height * 0.38, 260)
            ZStack {
                Color.black.ignoresSafeArea()

                VStack(spacing: 0) {
                    // 1. TOP COMPLIANCE & MECHANICAL TELEMETRY PLATE (never obscures iOS green camera dot)
                    topMechanicalPlate
                        .padding(.top, 6)

                    // 2. MIDDLE OPTICAL DARK-FIELD INSTRUMENT & PEEK-TO-FRAME DECK
                    middleInstrumentDeck(totalWidth: geo.size.width)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // 3. BOTTOM 38% FULL-WIDTH AMBIDEXTROUS BLIND TOUCH SHUTTER PLATE
                    bottomBlindShutterPlate(height: shutterH)
                }
                .offset(pixelShiftOffset)
                .opacity(isStandbyDimmed ? 0.25 : 1.0)
                .animation(.easeOut(duration: 0.22), value: isStandbyDimmed)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .background {
            if !ProcessInfo.processInfo.isiOSAppOnMac {
                VolumeShutterBridgeView(
                    isEnabled: scenePhase == .active && opticalPrefs.volumeShutterEnabled && !isPocketLocked
                ) {
                    registerActivity()
                    fireBlindShutter()
                }
                .allowsHitTesting(false)
            }
        }
        .statusBarHidden(false)
        .onAppear {
            savedEVBeforeSnap = camera.evBias
            savedFocusBeforeSnap = camera.snapFocusMode
            camera.setExposureBias(SuperSnapExposurePolicy.defaultHighlightProtectionEV)
            camera.setCustomLensPositionWithAntiHysteresis(focusStop.baselineLensPosition)
            rollStore.syncActiveRollStock(stock: recipeStore.selectedStock, filter: activeFilter)
            LaunchDiagnosticsLogger.shared.log(category: "SuperSnap", "Entered Super-Snap Dark-Field Console (focus=\(focusStop.rawValue), ev=-0.5)")
        }
        .onDisappear {
            AppReviewPrompter.shared.cancelPendingPrompt()
            camera.setExposureBias(savedEVBeforeSnap)
            camera.setSnapFocus(savedFocusBeforeSnap)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                camera.ensureRunning()
                horizonMonitor.start()
            } else {
                horizonMonitor.stop()
                isPeeking = false
                resetTouch()
                if phase == .background { camera.stop() }
            }
        }
        .task {
            // 60s ±2px OLED burn-in shift & 45s idle standby dimmer
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                let idle = Date().timeIntervalSince(lastActivityAt)
                if idle >= 45 && !isStandbyDimmed {
                    isStandbyDimmed = true
                }
                if Int(idle) % 60 < 15 {
                    let dx = CGFloat([-2, -1, 0, 1, 2].randomElement() ?? 0)
                    let dy = CGFloat([-2, -1, 0, 1, 2].randomElement() ?? 0)
                    pixelShiftOffset = CGSize(width: dx, height: dy)
                }
            }
        }
        .iosEdgeSwipeBack(isEnabled: !isPocketLocked) {
            onExit()
        }
    }

    // MARK: - Top Compliance Plate

    private var topMechanicalPlate: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    onExit()
                } label: {
                    HStack(spacing: 4) {
                        Text("×")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                        Text("EXIT")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .tracking(1.0)
                    }
                    .foregroundStyle(instrumentSilver)
                    .padding(.horizontal, 10)
                    .frame(minWidth: 62, minHeight: 44)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(silverHairline, lineWidth: 1.0)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("退出超级快拍模式")

                Spacer()

                VStack(spacing: 2) {
                    Text("SUPER-SNAP · 24MM")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .tracking(1.6)
                        .foregroundStyle(instrumentSilver)
                    Text(recipeStore.selectedStock.code)
                        .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                        .tracking(1.0)
                        .foregroundStyle(mutedScale)
                }

                Spacer()

                // Explicit 6pt signal-red ACTIVE tally lamp + monospaced mechanical film counter
                HStack(spacing: 8) {
                    HStack(spacing: 4) {
                        ZStack {
                            Circle()
                                .stroke(instrumentSilver.opacity(0.45), lineWidth: 0.9)
                                .frame(width: 9, height: 9)
                            Circle()
                                .fill(signalRed)
                                .frame(width: 6, height: 6)
                                .scaleEffect(tallyPulse ? 1.45 : 1.0)
                                .shadow(color: signalRed.opacity(tallyPulse ? 1.0 : 0.65), radius: tallyPulse ? 8 : 3)
                        }
                        Text("ACTIVE")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .tracking(0.8)
                            .foregroundStyle(signalRed)
                    }

                    Text(rollStore.activeRoll.counterLabel)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(instrumentSilver)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 50)

            Rectangle()
                .fill(silverHairline)
                .frame(height: 1.0)
        }
    }

    // MARK: - Middle Optical Dark-Field Instrument Cluster + Peek-to-Frame

    private func middleInstrumentDeck(totalWidth: CGFloat) -> some View {
        ZStack {
            VStack(spacing: 20) {
                // 1. 1px Precision Electronic Horizon Level
                HorizonLayer(monitor: horizonMonitor) { monitor in
                    horizonInstrumentBar
                        .onChange(of: monitor.isLevel) { _, isLevel in
                            if isLevel { HapticEngine.shared.superSnapLevelLock() }
                        }
                        .onChange(of: monitor.isPocketInverted, initial: true) { _, inverted in
                            isPocketLocked = inverted
                        }
                }

                // 2. 6-Stop Mechanical Zone-Focus Vernier Ruler + Red Index Hairline + Live Thin-Lens DOF
                focusVernierCluster

                // 3. Bottom Metering Telemetry + Roll Capacity / Early Rewind Controls
                meteringAndRollRow
            }
            .padding(.horizontal, 18)
            .opacity(isPeeking ? 0.14 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isPeeking)

            // Dual-State "Peek-to-Frame" 38%-width low-brightness high-contrast B&W Rangefinder Window
            if isPeeking {
                let peekW = max(totalWidth * 0.42, 160)
                let peekH = peekW * (4.0 / 3.0)
                VStack(spacing: 6) {
                    ZStack {
                        MonochromeMetalView(
                            sourceImage: nil,
                            frameBridge: camera.frameBridge,
                            config: MonochromeRenderConfig(
                                params: recipeStore.selectedStock.params,
                                filter: activeFilter,
                                bypassRaw: false,
                                zoom: 1.0,
                                pan: .zero,
                                grainSeed: 19.0,
                                maxAutoGain: OpticalPreferences.shared.activeMaxAutoGain,
                                useSpectralLUT: OpticalPreferences.shared.spectralEngineEnabled,
                                isoNoiseFactor: MonochromeRenderConfig.normalizedLiveISO(camera.currentISO)
                            )
                        )
                        .opacity(0.82)
                        .overlay {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(instrumentSilver.opacity(0.65), lineWidth: 1.0)
                        }
                    }
                    .frame(width: peekW, height: peekH)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                    Text(l10n.tr("PEEK · 松手即灭"))
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .tracking(1.2)
                        .foregroundStyle(mutedScale)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .allowsHitTesting(false)
            }

            if let statusLine {
                Text(statusLine)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(instrumentSilver)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(shutterPlateBg, in: Capsule())
                    .overlay(Capsule().stroke(silverHairline, lineWidth: 0.9))
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 10)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.15, maximumDistance: 24, pressing: { pressing in
            registerActivity()
            withAnimation(.easeOut(duration: 0.14)) {
                isPeeking = pressing
            }
        }, perform: {})
    }

    private var horizonInstrumentBar: some View {
        let isLevel = horizonMonitor.isLevel
        return VStack(spacing: 6) {
            ZStack {
                HStack(spacing: 56) {
                    Rectangle().fill(mutedScale.opacity(0.45)).frame(width: 28, height: 1)
                    Rectangle().fill(mutedScale.opacity(0.45)).frame(width: 28, height: 1)
                }
                Rectangle()
                    .fill(isLevel ? instrumentSilver : mutedScale.opacity(0.75))
                    .frame(width: 44, height: isLevel ? 1.8 : 1.0)
                    .rotationEffect(.degrees(isLevel ? 0 : -horizonMonitor.rollDegrees))
                if isLevel {
                    Rectangle()
                        .fill(signalRed)
                        .frame(width: 5, height: 5)
                        .rotationEffect(.degrees(45))
                }
            }
            .frame(height: 18)

            Text(isLevel ? "LEVEL LOCK · 0.0°" : String(format: "ROLL %+.1f°", horizonMonitor.rollDegrees))
                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .tracking(1.1)
                .foregroundStyle(isLevel ? instrumentSilver : mutedScale)
        }
    }

    private var focusVernierCluster: some View {
        VStack(spacing: 8) {
            // Focus distance scale with 1.5px signal-red index hairline centered over active stop
            HStack(spacing: 0) {
                ForEach(SuperSnapFocusStop.allCases) { stop in
                    let active = stop == focusStop
                    Button {
                        selectFocusStop(stop)
                    } label: {
                        VStack(spacing: 5) {
                            Rectangle()
                                .fill(active ? signalRed : mutedScale.opacity(0.28))
                                .frame(width: active ? 1.8 : 0.8, height: active ? 14 : 7)
                            Text(stop.rawValue)
                                .font(.system(size: active ? 13 : 10.5, weight: active ? .bold : .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(active ? instrumentSilver : mutedScale)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Live calibrated thin-lens DOF range readout
            HStack(spacing: 8) {
                Text("DOF \(dofRange.formattedStandard)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(instrumentSilver.opacity(0.92))
                Text("·")
                    .foregroundStyle(mutedScale)
                Text("4K \(dofRange.formattedStrict4K)")
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(mutedScale)
            }
        }
    }

    private var meteringAndRollRow: some View {
        VStack(spacing: 12) {
            // Metering line (1/500 · ISO 125 · -0.5 EV) — amber warning when slow shutter
            HStack(spacing: 10) {
                Text(camera.shutterLabel)
                    .foregroundStyle(shutterTier.isBlurRisk ? Color(red: 0.96, green: 0.64, blue: 0.14) : instrumentSilver)
                Text("·").foregroundStyle(mutedScale)
                Text("ISO \(camera.currentISO)")
                    .foregroundStyle(instrumentSilver)
                Text("·").foregroundStyle(mutedScale)
                Text(String(format: "%+.1f EV", camera.evBias))
                    .foregroundStyle(mutedScale)
            }
            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            .monospacedDigit()

            // Roll format selector & Elastic Early Rewind / Contact Sheet Entry
            HStack(spacing: 10) {
                Button {
                    registerActivity()
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    guard !savingFrame, rollStore.updateActiveRollFormat(rollStore.activeRoll.format.next()) else {
                        showTransient(l10n.tr("底片保存失败，请重试"))
                        return
                    }
                    showTransient(l10n.trf("卷规 · %@", rollStore.activeRoll.format.shortLabel))
                } label: {
                    Text(rollStore.activeRoll.format.shortLabel)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(instrumentSilver)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(silverHairline, lineWidth: 0.9))
                }
                .buttonStyle(.plain)

                if !rollStore.activeRoll.frames.isEmpty {
                    Button {
                        triggerRewindAndDevelop()
                    } label: {
                        HStack(spacing: 5) {
                            Circle().fill(signalRed).frame(width: 5, height: 5)
                            Text(l10n.trf("收卷显影 (%@)", "\(rollStore.activeRoll.frames.count)"))
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(instrumentSilver)
                        }
                        .padding(.horizontal, 11)
                        .frame(height: 32)
                        .background(shutterPlateBg, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(signalRed.opacity(0.65), lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                } else if let latestRoll = rollStore.developedRolls.first {
                    Button {
                        HapticEngine.shared.keyClick()
                        onOpenContactSheet(latestRoll)
                    } label: {
                        Text(l10n.trf("最近印相表 (%@)", "\(latestRoll.frames.count)"))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundStyle(mutedScale)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(silverHairline, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Bottom 38% Full-Width Ambidextrous Blind Touch Shutter Plate

    private func bottomBlindShutterPlate(height: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(shutterPlateBg)
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(isPocketLocked ? Color.orange.opacity(0.45) : silverHairline, lineWidth: 1.0)
                }

            VStack(spacing: 10) {
                if isPocketLocked {
                    Text(l10n.tr("POCKET GUARD · 机身倒置已防误触"))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .tracking(1.0)
                        .foregroundStyle(Color(red: 0.96, green: 0.64, blue: 0.14))
                } else {
                    // Subtle tactile center alignment bar + blind instruction engraving
                    Capsule()
                        .fill(tallyPulse ? signalRed : silverHairline)
                        .frame(width: 44, height: 3)
                    Text("TOUCH-DOWN SHUTTER")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .tracking(2.0)
                        .foregroundStyle(instrumentSilver.opacity(0.70))
                    Text(l10n.tr("触即击发 · 左右横滑盲切估焦 · 长按上方瞥视"))
                        .font(.system(size: 9.5, weight: .regular))
                        .foregroundStyle(mutedScale.opacity(0.80))
                }
            }
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($plateTouched) { _, touched, _ in touched = true }
                .onChanged { value in
                    registerActivity()
                    guard !isPocketLocked else { return }
                    let dx = value.translation.width
                    if abs(dx) >= 18 {
                        didSlideDuringTouch = true
                        let stepDelta = Int(((dx - swipeAccumulatedX) / 48.0).rounded(.towardZero))
                        if stepDelta != 0 {
                            swipeAccumulatedX += CGFloat(stepDelta) * 48.0
                            stepFocusStop(by: stepDelta)
                        }
                    } else if !isTouchDownCaptured && !didSlideDuringTouch && abs(value.translation.height) < 10 {
                        // Touch-Down instant shutter release (eliminates 40–70ms finger-lift latency)
                        isTouchDownCaptured = true
                        fireBlindShutter()
                    }
                }
                .onEnded { _ in resetTouch() }
        )
        .onChange(of: plateTouched) { _, touched in
            if !touched { resetTouch() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("全宽盲触快门板")
        .accessibilityHint("轻触立即拍摄，左右滑动盲切估焦距离")
        .accessibilityAction { registerActivity(); fireBlindShutter() }
    }

    private func resetTouch() {
        isTouchDownCaptured = false
        didSlideDuringTouch = false
        swipeAccumulatedX = 0
    }

    // MARK: - Actions

    private func registerActivity() {
        lastActivityAt = Date()
        if isStandbyDimmed { isStandbyDimmed = false }
    }

    private func selectFocusStop(_ stop: SuperSnapFocusStop) {
        registerActivity()
        guard stop != focusStop else { return }
        focusStop = stop
        camera.setCustomLensPositionWithAntiHysteresis(stop.baselineLensPosition)
        HapticEngine.shared.superSnapFocusStep(stop: stop)
        SoundEngine.shared.playDetentTick()
        showTransient(l10n.trf("估焦 %@ · DOF %@", stop.rawValue, dofRange.formattedStandard))
    }

    private func stepFocusStop(by delta: Int) {
        let all = SuperSnapFocusStop.allCases
        guard let idx = all.firstIndex(of: focusStop) else { return }
        let nextIdx = min(max(idx + delta, 0), all.count - 1)
        if nextIdx != idx {
            selectFocusStop(all[nextIdx])
        }
    }

    private func fireBlindShutter() {
        guard scenePhase == .active, !isPocketLocked, !horizonMonitor.isPocketInverted else { return }
        guard !savingFrame else { showTransient(l10n.tr("快门就绪中，请稍候")); return }
        guard !rollStore.needsRecovery, !rollStore.activeRoll.isAtCapacity else {
            showTransient(l10n.tr("底片保存失败，请重试"))
            return
        }
        savingFrame = true
        let target = rollStore.activeRoll.id, focus = focusStop
        let shutterLabel = camera.shutterLabel
        let iso = camera.currentISO
        let ev = camera.evBias
        let rollDeg = horizonMonitor.rollDegrees
        let blurRisk = shutterTier.isBlurRisk

        // Visual 120ms tally lamp pulse + t=0ms front-curtain haptic
        withAnimation(.easeOut(duration: 0.06)) { tallyPulse = true }
        Task {
            try? await Task.sleep(nanoseconds: 120_000_000)
            await MainActor.run {
                withAnimation(.easeOut(duration: 0.14)) { tallyPulse = false }
            }
        }
        HapticEngine.shared.superSnapShutterFrontCurtain()
        SoundEngine.shared.playShutter(systemEnforcesShutterSound: camera.systemEnforcesShutterSound)

        let currentStock = recipeStore.selectedStock
        let currentFilter = activeFilter

        Task { @MainActor in
            let bundle = await camera.captureFullResolutionNegative(mode: .bayerRAW, suppressSystemSound: true)
            guard let image = bundle?.negativeImage,
                  let saved = await rollStore.appendShot(image: image, stock: currentStock, filter: currentFilter,
                      focusStop: focus, shutterLabel: shutterLabel, iso: iso, evBias: ev, rollDegrees: rollDeg,
                      isBlurWarning: blurRisk, expectedRoll: target) else {
                savingFrame = false
                showTransient(l10n.tr("底片保存失败，请重试"))
                return
            }
            savingFrame = false
            HapticEngine.shared.superSnapShutterDiskConfirm()
            if blurRisk {
                HapticEngine.shared.superSnapBlurWarning()
                showTransient(l10n.trf("慢快门警告 · %@", shutterLabel))
            }
            if let finished = saved.developed {
                showDeveloped(finished)
            } else if !blurRisk, let cap = rollStore.activeRoll.format.capacity {
                let rem = cap - saved.frame.frameIndex
                if rem <= 3 {
                    HapticEngine.shared.dialTick()
                    showTransient(l10n.trf("本卷余 %@ 张 · %@", "\(rem)", saved.frame.frameCode))
                }
            }
        }
    }

    private func triggerRewindAndDevelop() {
        registerActivity()
        guard !savingFrame, let roll = rollStore.developActiveRoll(nextStock: recipeStore.selectedStock, nextFilter: activeFilter) else {
            showTransient(l10n.tr("底片保存失败，请重试"))
            return
        }
        showDeveloped(roll)
    }

    private func showDeveloped(_ roll: SuperSnapRoll) {
        HapticEngine.shared.superSnapRollRewindComplete()
        SoundEngine.shared.playFilmLoad()
        onOpenContactSheet(roll)
        AppReviewPrompter.shared.recordSuperSnapRollDevelopedAndMaybePrompt(frameCount: roll.frames.count) {
            isPocketLocked
        }
    }

    private func showTransient(_ text: String) {
        statusLine = text
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            await MainActor.run {
                if statusLine == text { statusLine = nil }
            }
        }
    }
}
