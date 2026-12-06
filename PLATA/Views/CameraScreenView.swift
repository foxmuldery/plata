import SwiftUI

/// Screen A — Photo-Realistic Classical German Monochrome Rangefinder Camera (100% Free Forever).
/// Faithfully embodies the sculpted anodized aluminum reference architecture:
/// - Pure pitch-black frameless top telemetry bar (`ISO · SHUTTER · EV` + silent frameless micro-triggers)
/// - Massive edge-to-edge 3:4 portrait monochrome live viewfinder with crisp corner L-guides
/// - Sculpted top-lit matte black anodized aluminum deck:
///   * Upper-left: Reversed 3D Diamond-Knurled EV Thumbwheel (roller on LEFT, EV window on RIGHT -> left thumb never blocks readout)
///   * Upper-right: Collapsible Recessed Film + Optical Glass Filter Plaque (Tap: 5-marble optical rack + film drawer / Long-press: Film Catalog)
///   * Lower golden triangle: Recessed Crimson Safelight Darkroom Button | Massive 94pt Lathe-Turned Brushed Silver Shutter | Recessed Square Negative Pocket
struct CameraScreenView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var recipeStore: RecipeStore
    @EnvironmentObject private var negativeVault: NegativeVault
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared

    var isCameraFrontmost: Bool = true

    @StateObject private var camera = CameraSessionManager()
    @StateObject private var horizonMonitor = HorizonLevelMonitor()
    @ObservedObject private var rollStore = SuperSnapRollStore.shared
    @Namespace private var filterRingNS

    @State private var activeFilter: OpticalColorFilter = .off
    @State private var activeFormat: EaselFormat = .threeFour
    @State private var framelineFocal: FramelineFocal = .mm28
    @State private var meterOverlay: ViewfinderMeterOverlay = .off
    @State private var selfTimerMode: SelfTimerMode = .off
    @State private var selfTimerRemaining: Int = 0
    @State private var selfTimerTask: Task<Void, Never>?
    @State private var shutterCurtainProgress: CGFloat = 0
    @State private var shutterVeilOpacity: Double = 0
    @State private var filterEdgeFlashOpacity: Double = 0
    @State private var statusBanner: String?
    @State private var starterPreview: UIImage? = {
        #if targetEnvironment(simulator)
        return PlataStarterPhoto.create()
        #else
        return nil
        #endif
    }()
    @State private var latestThumb: UIImage?
    @State private var isLandscapeLayout: Bool = false

    // Reversed Exposure Compensation (EV) physical diamond-knurled roller states
    @State private var evDragStartBias: Float?
    @State private var evWheelOffset: CGFloat = 0
    @State private var evLastDetentIndex: Int = 0
    @State private var evWasAtZero: Bool = true

    // Collapsible Film & Optical Filter drawer + Long-press Film Catalog states
    @State private var isFilmFilterDrawerOpen: Bool = false
    @State private var isChargingCatalog: Bool = false
    @State private var catalogChargeProgress: CGFloat = 0
    @State private var catalogChargeTask: Task<Void, Never>?
    @State private var showFilmCatalog: Bool = false
    @State private var showDiagnosticsSheet: Bool = false
    @State private var showSuperSnap: Bool = false
    @State private var activeContactSheetRoll: SuperSnapRoll? = nil
    @State private var runContactDevelopingRitual: Bool = true

    // Tap-to-Focus & Spot Exposure Metering rangefinder reticle state
    @State private var focusReticleNormPoint: CGPoint? = nil
    @State private var focusReticleId: Int = 0
    @State private var focusReticleIsCenterReset: Bool = false
    @State private var focusReticleScale: CGFloat = 1.0
    @State private var focusReticleOpacity: Double = 0.0
    @State private var focusReticleDismissTask: Task<Void, Never>?

    let onOpenDarkroom: (UIImage?, FilmStock, OpticalColorFilter, EaselFormat) -> Void

    private var effectiveFormat: EaselFormat {
        (isLandscapeLayout && activeFormat == .threeFour) ? .fourThree : activeFormat
    }

    private func resolvedFallbackImage() -> UIImage {
        if let existing = starterPreview { return existing }
        let created = PlataStarterPhoto.create()
        starterPreview = created
        return created
    }

    private var shouldRunHorizonMonitor: Bool {
        guard scenePhase == .active else { return false }
        if showSuperSnap && activeContactSheetRoll == nil {
            return true
        }
        return isCameraFrontmost
            && opticalPrefs.horizonLevelEnabled
            && !showDiagnosticsSheet
            && !showFilmCatalog
            && activeContactSheetRoll == nil
    }

    private func syncHorizonMonitorState() {
        if shouldRunHorizonMonitor {
            horizonMonitor.start()
        } else {
            horizonMonitor.stop()
        }
    }

    private func syncCameraOrientation() {
        let iface = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.interfaceOrientation ?? .portrait
        camera.updateInterfaceOrientation(iface)
    }

    var body: some View {
        GeometryReader { rootGeo in
            let isLandscape = rootGeo.size.width > rootGeo.size.height

            Group {
                if isLandscape {
                    landscapeCameraBody
                } else {
                    portraitCameraBody
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.ignoresSafeArea())
            .onAppear {
                isLandscapeLayout = isLandscape
                syncCameraOrientation()
                camera.onHardwareFilmIndexSelected = { idx in
                    let builtIns = FilmStock.builtInStocks
                    guard idx >= 0, idx < builtIns.count else { return }
                    let chosen = builtIns[idx]
                    recipeStore.selectStock(chosen.id)
                    activeFilter = chosen.params.defaultFilter
                    showStatus(l10n.trf("胶卷 · %@", chosen.code))
                }
                camera.start()
                syncHorizonMonitorState()
                if let latest = negativeVault.latestNegative {
                    latestThumb = negativeVault.loadImage(for: latest)
                }
                #if DEBUG
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-PLATA_PREVIEW_CATALOG") {
                    showFilmCatalog = true
                } else if args.contains("-PLATA_PREVIEW_DRAWER") {
                    isFilmFilterDrawerOpen = true
                } else if args.contains("-PLATA_PREVIEW_DARKROOM") {
                    onOpenDarkroom(latestThumb ?? resolvedFallbackImage(), recipeStore.selectedStock, activeFilter, effectiveFormat)
                }
                #endif
            }
            .onChange(of: shouldRunHorizonMonitor) { _, _ in
                syncHorizonMonitorState()
            }
            .onChange(of: showDiagnosticsSheet) { _, isOpen in
                if !isOpen { camera.ensureRunning() }
            }
            .onChange(of: showFilmCatalog) { _, isOpen in
                if !isOpen { camera.ensureRunning() }
            }
            .onChange(of: showSuperSnap) { _, isOpen in
                if !isOpen { camera.ensureRunning() }
            }
            .onChange(of: isCameraFrontmost) { _, front in
                if front { camera.ensureRunning() }
            }
            .onChange(of: rootGeo.size) { _, newSize in
                let nextLandscape = newSize.width > newSize.height
                if nextLandscape != isLandscapeLayout {
                    isLandscapeLayout = nextLandscape
                }
                syncCameraOrientation()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                syncCameraOrientation()
            }
            .onDisappear {
                cancelCatalogCharge()
                cancelSelfTimer(silent: true)
                horizonMonitor.stop()
                camera.stop()
            }
            .background {
                if !ProcessInfo.processInfo.isiOSAppOnMac {
                    VolumeShutterBridgeView(
                        isEnabled: opticalPrefs.volumeShutterEnabled && !showFilmCatalog && !showDiagnosticsSheet
                    ) {
                        handleShutterTap()
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .sheet(isPresented: $showFilmCatalog) {
            FilmCatalogSheet(
                userLatestPhoto: latestThumb,
                initialStockId: recipeStore.selectedStockId,
                activeFilter: activeFilter,
                onSelectStock: { chosen in
                    recipeStore.selectStock(chosen.id)
                    activeFilter = chosen.params.defaultFilter
                    LaunchDiagnosticsLogger.shared.log(category: "Camera", "Loaded preset from catalog: \(chosen.code) (filter=\(chosen.params.defaultFilter.rawValue))")
                    showStatus(l10n.trf("已装入 · %@", chosen.code))
                }
            )
            .environmentObject(recipeStore)
        }
        .sheet(isPresented: $showDiagnosticsSheet) {
            DiagnosticsAboutSheet()
                .environmentObject(recipeStore)
        }
        .fullScreenCover(isPresented: $showSuperSnap) {
            SuperSnapScreenView(
                camera: camera,
                horizonMonitor: horizonMonitor,
                rollStore: rollStore,
                activeFilter: activeFilter,
                onExit: {
                    showSuperSnap = false
                },
                onOpenContactSheet: { developedRoll in
                    showSuperSnap = false
                    runContactDevelopingRitual = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        activeContactSheetRoll = developedRoll
                    }
                }
            )
            .environmentObject(recipeStore)
        }
        .fullScreenCover(item: $activeContactSheetRoll) { roll in
            ContactSheetView(
                rollStore: rollStore,
                rollId: roll.id,
                runDevelopingRitual: runContactDevelopingRitual,
                onSendToDarkroom: { img, stock, filter in
                    activeContactSheetRoll = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.30) {
                        onOpenDarkroom(img, stock, filter, effectiveFormat)
                    }
                },
                onDismiss: {
                    activeContactSheetRoll = nil
                }
            )
            .environmentObject(recipeStore)
        }
        #if DEBUG
        .onAppear {
            if ProcessInfo.processInfo.environment["PLATA_LAUNCH_SUPERSNAP"] == "1" {
                showSuperSnap = true
            } else if ProcessInfo.processInfo.environment["PLATA_LAUNCH_CONTACTSHEET"] == "1" {
                if rollStore.developedRolls.isEmpty {
                    let sample = PlataStarterPhoto.create()
                    for idx in 0..<6 {
                        _ = rollStore.appendShot(
                            image: sample,
                            stock: recipeStore.selectedStock,
                            filter: .off,
                            focusStop: SuperSnapFocusStop.allCases[idx % SuperSnapFocusStop.allCases.count],
                            shutterLabel: "1/500s",
                            iso: 400,
                            evBias: -0.5,
                            rollDegrees: 0.3,
                            isBlurWarning: false
                        )
                    }
                    if let dev = rollStore.developActiveRoll(nextStock: recipeStore.selectedStock, nextFilter: .off) {
                        if dev.frames.count >= 3 {
                            rollStore.updateMark(rollId: dev.id, frameId: dev.frames[0].id, mark: .keeper)
                            rollStore.updateMark(rollId: dev.id, frameId: dev.frames[1].id, mark: .print)
                            rollStore.updateMark(rollId: dev.id, frameId: dev.frames[2].id, mark: .reject)
                        }
                        runContactDevelopingRitual = false
                        activeContactSheetRoll = dev
                    }
                } else if let first = rollStore.developedRolls.first {
                    runContactDevelopingRitual = false
                    activeContactSheetRoll = first
                }
            }
        }
        #endif
    }

    private var portraitCameraBody: some View {
        VStack(spacing: 0) {
            // Pure pitch-black frameless rangefinder telemetry bar (hides smoothly during iOS 18+ Camera Control fullscreen slide)
            pureTopTelemetryBar
                .opacity(camera.isCameraControlsFullscreen ? 0.0 : 1.0)
                .animation(.easeInOut(duration: 0.18), value: camera.isCameraControlsFullscreen)

            // Massive edge-to-edge monochrome live viewfinder + optional floating Film/Filter drawer
            ZStack(alignment: .bottom) {
                viewfinderSection
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if isFilmFilterDrawerOpen {
                    collapsibleFilmFilterDrawer
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity),
                                    removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .bottom))
                                )
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Photo-realistic sculpted matte-black anodized aluminum camera deck
            cameraControlDeck
                .opacity(camera.isCameraControlsFullscreen ? 0.12 : 1.0)
                .animation(.easeInOut(duration: 0.18), value: camera.isCameraControlsFullscreen)
        }
    }

    // MARK: - Bespoke Landscape Rangefinder Camera Layout (Two-Handed Horizontal Instrument)

    private var landscapeCameraBody: some View {
        HStack(spacing: 0) {
            // Left Vertical Optical Telemetry Rail (ISO / Shutter / AE / Zebra-Zone / Flash)
            landscapeLeftTelemetryRail

            // Center Massive Horizontal Monochrome Rangefinder Viewfinder
            ZStack(alignment: .bottom) {
                viewfinderSection
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if isFilmFilterDrawerOpen {
                    collapsibleFilmFilterDrawer
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                        .transition(
                            reduceMotion
                                ? .opacity
                                : .asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity),
                                    removal: .opacity.combined(with: .scale(scale: 0.97, anchor: .bottom))
                                )
                        )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right Sculpted Anodized Aluminum Thumb-Grip Control Deck
            landscapeRightGripDeck
        }
    }

    private var landscapeLeftTelemetryRail: some View {
        VStack(spacing: 6) {
            // ISO & Diagnostics / Settings
            Button {
                HapticEngine.shared.keyClick()
                SoundEngine.shared.playFilterClick()
                showDiagnosticsSheet = true
            } label: {
                VStack(spacing: 1) {
                    Text("ISO")
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PlataColors.dimEngraving)
                    Text("\(recipeStore.selectedStock.iso)")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(PlataColors.engravedLabel)
                }
                .frame(width: 58, height: 42)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("感光度 ISO \(recipeStore.selectedStock.iso)，点按打开设置与横屏开关")

            Text(camera.shutterLabel)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(PlataColors.engravedLabel.opacity(0.86))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 58)

            Spacer(minLength: 4)

            // AE Lock (shape + text dual-coded for Differentiate Without Color Alone)
            Button {
                HapticEngine.shared.switchSnap()
                SoundEngine.shared.playSwitchSnap()
                camera.toggleAELock()
                showStatus(camera.isAELocked ? l10n.tr("曝光已锁定 · AE-L") : l10n.tr("已恢复自动测光"))
            } label: {
                Text(camera.isAELocked ? "AE·L" : "AE")
                    .font(.system(size: 10, weight: camera.isAELocked ? .bold : .medium, design: .monospaced))
                    .foregroundStyle(camera.isAELocked ? Color(red: 1.0, green: 0.84, blue: 0.04) : PlataColors.dimEngraving)
                    .frame(width: 44, height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(camera.isAELocked ? Color(red: 1.0, green: 0.84, blue: 0.04).opacity(0.14) : Color.white.opacity(0.04))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(camera.isAELocked ? Color(red: 1.0, green: 0.84, blue: 0.04).opacity(0.6) : Color.white.opacity(0.08), lineWidth: 0.8)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.tr("自动曝光锁定"))
            .accessibilityValue(camera.isAELocked ? l10n.tr("已锁定") : l10n.tr("自动测光"))

            // Self-Timer (OFF / 3s / 10s / 30s Accessibility Long Timer)
            Button {
                HapticEngine.shared.switchSnap()
                SoundEngine.shared.playSwitchSnap()
                cancelSelfTimer(silent: true)
                selfTimerMode = selfTimerMode.next()
                showStatus(selfTimerMode.localizedTitle)
            } label: {
                VStack(spacing: 1) {
                    Image(systemName: selfTimerMode == .off ? "timer" : "timer.circle.fill")
                        .font(.system(size: 11, weight: .medium))
                    Text(selfTimerMode.shortLabel)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                }
                .foregroundStyle(selfTimerMode == .off ? PlataColors.dimEngraving : Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                .frame(width: 44, height: 36)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(selfTimerMode == .off ? Color.white.opacity(0.08) : Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0).opacity(0.45), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.tr("自拍倒计时"))
            .accessibilityValue(selfTimerMode.localizedTitle)

            // Zebra / Zone Map Meter Overlay
            Button {
                HapticEngine.shared.keyClick()
                SoundEngine.shared.playFilterClick()
                meterOverlay = meterOverlay.next()
                showStatus(meterOverlay.localizedTitle)
            } label: {
                Group {
                    if meterOverlay == .zoneMap {
                        Text("Z·M")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.04))
                    } else {
                        Image(systemName: "sun.max.trianglebadge.exclamationmark")
                            .font(.system(size: 12.5, weight: meterOverlay == .zebra ? .bold : .regular))
                            .foregroundStyle(meterOverlay == .zebra ? PlataColors.crimsonReadout : PlataColors.dimEngraving)
                    }
                }
                .frame(width: 44, height: 38)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 0.8))
            }
            .buttonStyle(.plain)

            // Flash Cycler
            Button {
                HapticEngine.shared.switchSnap()
                SoundEngine.shared.playSwitchSnap()
                camera.cycleFlashMode()
                showStatus(l10n.trf("闪光灯 · %@", camera.flashMode.localizedTitle))
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: camera.flashMode.sfSymbolName)
                        .font(.system(size: 11.5, weight: .medium))
                    Text(camera.flashMode.rawValue)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                }
                .foregroundStyle(camera.flashMode == .on ? PlataColors.crimsonReadout : PlataColors.engravedLabel.opacity(0.84))
                .frame(width: 44, height: 40)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.white.opacity(0.08), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .disabled(!camera.isFlashSupported && !camera.isUsingSimulatorFallback)
            .opacity((camera.isFlashSupported || camera.isUsingSimulatorFallback) ? 1.0 : 0.40)
        }
        .padding(.vertical, 10)
        .frame(width: 66)
        .frame(maxHeight: .infinity)
        .background(Color.black)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(width: 0.8)
        }
    }

    private var landscapeRightGripDeck: some View {
        VStack(spacing: 8) {
            // Top: 3-position CNC Focal Length Selector (28 / 35 / 50mm)
            machinedFocalSelector

            // Row 2: Aspect Format Rocker + Compact Diamond-Knurled EV Control
            HStack(spacing: 6) {
                landscapeCompactFormatKey
                landscapeCompactEVControl
            }

            // Row 3: Sculpted Film Emulsion & Optical Glass Filter Plaque
            filmFilterCollapsibleCapsule

            Spacer(minLength: 6)

            // Row 4: Right-Hand Ergonomic Thumb Zone — LEFT vertical column (Gallery + Darkroom) | RIGHT massive 102pt Silver Shutter pushed toward thumb edge
            HStack(alignment: .center, spacing: 0) {
                // Vertical Column: Negative Pocket (Top) + Crimson Safelight Darkroom (Bottom)
                VStack(spacing: 12) {
                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        let img = latestThumb ?? resolvedFallbackImage()
                        onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, effectiveFormat)
                    } label: {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(PlataColors.recessedWell)
                                .frame(width: 50, height: 50)
                            if let thumb = latestThumb ?? starterPreview {
                                Image(uiImage: thumb)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .saturation(0)
                                    .opacity(latestThumb == nil ? 0.55 : 1.0)
                            } else {
                                Image(systemName: "photo")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(PlataColors.dimEngraving)
                            }
                        }
                        .cncRecessedWell(cornerRadius: 10)
                    }
                    .buttonStyle(MachinedButtonStyle(pressedScale: 0.95, pressTravelY: 1.0))
                    .accessibilityLabel(l10n.tr("查看最新底片与相册"))

                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        let img = latestThumb ?? resolvedFallbackImage()
                        LaunchDiagnosticsLogger.shared.log(category: "Navigation", "Opening standalone Darkroom from landscape camera")
                        onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, effectiveFormat)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color(white: 0.04))
                                .frame(width: 52, height: 52)
                                .overlay(Circle().stroke(Color.white.opacity(0.22), lineWidth: 1.2))
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [Color(white: 0.21), Color(white: 0.11), Color(white: 0.06)],
                                        center: UnitPoint(x: 0.38, y: 0.30),
                                        startRadius: 2,
                                        endRadius: 24
                                    )
                                )
                                .frame(width: 45, height: 45)
                            Image(systemName: "light.beacon.max.fill")
                                .font(.system(size: 17.5, weight: .medium))
                                .foregroundStyle(Color(red: 236.0 / 255.0, green: 56.0 / 255.0, blue: 52.0 / 255.0))
                                .shadow(color: PlataColors.crimsonAccent.opacity(0.85), radius: 6)
                        }
                    }
                    .buttonStyle(MachinedButtonStyle(pressedScale: 0.94, pressTravelY: 1.5))
                    .accessibilityLabel(l10n.tr("进入独立银盐放大机暗房"))
                }

                Spacer(minLength: 10)

                // Hero 102pt Concentric Lathe-Turned Brushed Silver Shutter pushed toward right thumb edge
                Button {
                    handleShutterTap()
                } label: {
                    LatheTurnedShutterAssembly(outerDiameter: 102)
                }
                .buttonStyle(MachinedShutterButtonStyle())
                .accessibilityLabel(selfTimerRemaining > 0 ? l10n.tr("取消自拍倒计时") : l10n.tr("拍摄黑白照片"))
            }
            .padding(.leading, 4)
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 10)
        .frame(width: 218)
        .frame(maxHeight: .infinity)
        .background(
            AnodizedDeckBackground(topHairline: false)
                .ignoresSafeArea(edges: [.trailing, .top, .bottom])
        )
        .overlay(alignment: .leading) {
            Rectangle().fill(Color.white.opacity(0.14)).frame(width: 0.8)
        }
    }

    private var landscapeCompactFormatKey: some View {
        let fmt = effectiveFormat
        return Button {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                var next = activeFormat.next()
                if isLandscapeLayout && next == .threeFour {
                    next = next.next()
                }
                activeFormat = next
            }
            LaunchDiagnosticsLogger.shared.log(category: "Camera", "Aspect format changed to \(activeFormat.rawValue)")
            showStatus(l10n.trf("画幅 · %@", effectiveFormat.rawValue))
        } label: {
            VStack(spacing: 2) {
                Text(fmt.rawValue)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(l10n.tr("画幅"))
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(PlataColors.dimEngraving)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(SculptedKeyBackground(cornerRadius: 7))
            .padding(3)
            .frame(height: 42)
            .cncRecessedWell(cornerRadius: 9)
        }
        .buttonStyle(MachinedButtonStyle(pressedScale: 0.96, pressTravelY: 0.6))
    }

    private var landscapeCompactEVControl: some View {
        let isOffset = abs(camera.evBias) > 0.05
        return HStack(spacing: 4) {
            DiamondKnurledRoller(scrollOffset: evWheelOffset)
                .frame(width: 18, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.white.opacity(0.24), lineWidth: 0.7))

            VStack(spacing: 1) {
                Text("EV")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(PlataColors.dimEngraving)
                Text(String(format: "%+.1f", camera.evBias))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isOffset ? PlataColors.crimsonReadout : .white)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity)
        .frame(height: 42)
        .cncRecessedWell(cornerRadius: 9)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 3)
                .onChanged { val in
                    if evDragStartBias == nil {
                        evDragStartBias = camera.evBias
                        evLastDetentIndex = Int((camera.evBias / 0.3).rounded())
                    }
                    let delta = Float(-val.translation.height + val.translation.width) / 48.0
                    var next = min(max((evDragStartBias ?? 0) + delta, -2.0), 2.0)
                    evWheelOffset = CGFloat(-val.translation.height + val.translation.width) * 0.6
                    if abs(next) < 0.14 {
                        next = 0.0
                        if !evWasAtZero {
                            evWasAtZero = true
                            evLastDetentIndex = 0
                            setEV(0.0, isZeroSnap: true)
                        }
                    } else {
                        evWasAtZero = false
                        let snapped = (next / 0.3).rounded() * 0.3
                        let detent = Int((snapped / 0.3).rounded())
                        if detent != evLastDetentIndex {
                            evLastDetentIndex = detent
                            setEV(min(max(snapped, -2.0), 2.0), isZeroSnap: false)
                        }
                    }
                }
                .onEnded { _ in
                    evDragStartBias = nil
                }
        )
        .onTapGesture(count: 2) {
            evWasAtZero = true
            evLastDetentIndex = 0
            setEV(0.0, isZeroSnap: true)
            showStatus(l10n.tr("曝光补偿归零 · 0.0 EV"))
        }
    }

    // MARK: - Pure Pitch-Black Frameless Rangefinder Telemetry Strip

    private var pureTopTelemetryBar: some View {
        HStack(spacing: 0) {
            // Left: ISO readout (tapping opens Diagnostics / Version / Logs) + explicit SNAP toggle (App Store 2.5.19 compliant)
            HStack(spacing: 6) {
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    showDiagnosticsSheet = true
                } label: {
                    HStack(spacing: 4.5) {
                        Circle()
                            .fill(PlataColors.crimsonAccent)
                            .frame(width: 5, height: 5)
                            .shadow(color: PlataColors.crimsonAccent.opacity(0.65), radius: 2.5)
                        Text("AG47")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .tracking(1.3)
                            .foregroundStyle(PlataColors.engravedLabel)
                        Text("· \(recipeStore.selectedStock.iso)")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(PlataColors.dimEngraving)
                    }
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("AG47 感光度 ISO \(recipeStore.selectedStock.iso)，点按打开机身设置与诊断")

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    isFilmFilterDrawerOpen = false
                    showSuperSnap = true
                } label: {
                    HStack(spacing: 3.5) {
                        Circle()
                            .fill(Color(red: 217.0 / 255.0, green: 48.0 / 255.0, blue: 37.0 / 255.0))
                            .frame(width: 4.5, height: 4.5)
                        Text("SNAP")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .tracking(0.6)
                            .foregroundStyle(PlataColors.engravedLabel)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 4)
                    .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 0.7)
                    )
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("进入 Super-Snap 光学暗场街头快拍模式"))
            }

            Spacer()

            // Center: Pure live shutter speed telemetry (Focal & Format moved to lower CNC deck)
            Text(camera.shutterLabel)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(PlataColors.engravedLabel.opacity(0.90))
                .frame(minHeight: 44)
                .accessibilityLabel("快门速度 \(camera.shutterLabel)")

            Spacer()

            // Right: Self-Timer + AE-L lock + Highlight Zebra/Zone + Flash (AUTO/ON/OFF)
            HStack(spacing: 5) {
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    cancelSelfTimer(silent: true)
                    selfTimerMode = selfTimerMode.next()
                    showStatus(selfTimerMode.localizedTitle)
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: selfTimerMode == .off ? "timer" : "timer.circle.fill")
                            .font(.system(size: 11, weight: .medium))
                        if selfTimerMode != .off {
                            Text(selfTimerMode.shortLabel)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                        }
                    }
                    .foregroundStyle(selfTimerMode == .off ? PlataColors.dimEngraving : Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                    .frame(minWidth: 26, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("自拍倒计时"))
                .accessibilityValue(selfTimerMode.localizedTitle)

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    camera.toggleAELock()
                    showStatus(camera.isAELocked ? l10n.tr("曝光已锁定 · AE-L") : l10n.tr("已恢复自动测光"))
                } label: {
                    Text(camera.isAELocked ? "AE·L" : "AE")
                        .font(.system(size: 10, weight: camera.isAELocked ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(camera.isAELocked ? Color(red: 1.0, green: 0.84, blue: 0.04) : PlataColors.dimEngraving)
                        .frame(minWidth: 26, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("自动曝光锁定"))
                .accessibilityValue(camera.isAELocked ? l10n.tr("已锁定") : l10n.tr("自动测光"))

                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    meterOverlay = meterOverlay.next()
                    showStatus(meterOverlay.localizedTitle)
                } label: {
                    Group {
                        if meterOverlay == .zoneMap {
                            Text("Z·M")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.04))
                        } else if meterOverlay == .zebra {
                            Text("ZEB")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(PlataColors.crimsonReadout)
                        } else {
                            Image(systemName: "sun.max.trianglebadge.exclamationmark")
                                .font(.system(size: 11.5, weight: .regular))
                                .foregroundStyle(PlataColors.dimEngraving)
                        }
                    }
                    .frame(minWidth: 28, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("测光叠层切换")
                .accessibilityValue(meterOverlay.localizedTitle)

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    camera.cycleFlashMode()
                    showStatus(l10n.trf("闪光灯 · %@", camera.flashMode.localizedTitle))
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: camera.flashMode.sfSymbolName)
                            .font(.system(size: 11, weight: .medium))
                        Text(camera.flashMode.rawValue)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(camera.flashMode == .on ? PlataColors.crimsonReadout : PlataColors.engravedLabel.opacity(0.84))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!camera.isFlashSupported && !camera.isUsingSimulatorFallback)
                .opacity((camera.isFlashSupported || camera.isUsingSimulatorFallback) ? 1.0 : 0.40)
                .accessibilityLabel(l10n.tr("闪光灯"))
                .accessibilityValue(camera.flashMode.localizedTitle)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 2)
        .padding(.bottom, 2)
        .background(Color.black)
    }

    // MARK: - Massive Edge-to-Edge Monochrome Live Viewfinder

    private var viewfinderSection: some View {
        GeometryReader { geo in
            ZStack {
                ZStack {
                    MonochromeMetalView(
                        sourceImage: camera.isUsingSimulatorFallback ? starterPreview : nil,
                        frameBridge: camera.isUsingSimulatorFallback ? nil : camera.frameBridge,
                        config: MonochromeRenderConfig(
                            params: recipeStore.selectedStock.params,
                            filter: activeFilter,
                            bypassRaw: false,
                            zoom: 1.0,
                            pan: .zero,
                            maxAutoGain: opticalPrefs.activeMaxAutoGain,
                            useSpectralLUT: opticalPrefs.spectralEngineEnabled,
                            showHighlightZebra: meterOverlay == .zebra,
                            showZoneMap: meterOverlay == .zoneMap
                        )
                    )

                    // Crisp classic rangefinder corner L-guides
                    ViewfinderCornerGuides()

                    // Rangefinder optical bright-line framelines (35mm / 50mm semi-transparent outside preview)
                    if framelineFocal != .mm28 {
                        RangefinderBrightlineOverlay(focal: framelineFocal)
                            .allowsHitTesting(false)
                    }

                    // Precision Gyroscope Optical Horizon Level Reticle (hides cleanly when pointing flat down)
                    if opticalPrefs.horizonLevelEnabled && !horizonMonitor.isFlatOrInactive {
                        OpticalHorizonReticle(
                            rollDegrees: horizonMonitor.rollDegrees,
                            isLevel: horizonMonitor.isLevel
                        )
                        .allowsHitTesting(false)
                    }

                    // Tap-to-Focus & Spot Exposure Metering Rangefinder Split-Bracket Reticle
                    GeometryReader { vfGeo in
                        Color.clear
                            .contentShape(Rectangle())
                            .gesture(
                                SpatialTapGesture(count: 2)
                                    .onEnded { _ in
                                        if isFilmFilterDrawerOpen {
                                            closeFilmFilterDrawer()
                                            return
                                        }
                                        triggerCenterFocusReset()
                                    }
                                    .exclusively(
                                        before: SpatialTapGesture(count: 1)
                                            .onEnded { value in
                                                if isFilmFilterDrawerOpen {
                                                    closeFilmFilterDrawer()
                                                    return
                                                }
                                                let nx = min(max(value.location.x / max(vfGeo.size.width, 1), 0.04), 0.96)
                                                let ny = min(max(value.location.y / max(vfGeo.size.height, 1), 0.04), 0.96)
                                                triggerSpotFocusAndMeter(at: CGPoint(x: nx, y: ny))
                                            }
                                    )
                            )

                        if let normPt = focusReticleNormPoint, focusReticleOpacity > 0.01 {
                            RangefinderFocusReticle(
                                label: focusReticleIsCenterReset
                                    ? "AF · CENTER"
                                    : (camera.isAELocked ? "AF · AE-L" : "AF · SPOT"),
                                isAELocked: camera.isAELocked,
                                isCenterReset: focusReticleIsCenterReset
                            )
                            .scaleEffect(focusReticleScale)
                            .opacity(focusReticleOpacity)
                            .position(
                                x: normPt.x * vfGeo.size.width,
                                y: normPt.y * vfGeo.size.height
                            )
                            .allowsHitTesting(false)
                        }
                    }

                    // Active Self-Timer Countdown Overlay (tap shutter again to cancel)
                    if selfTimerRemaining > 0 {
                        ZStack {
                            Circle()
                                .fill(Color.black.opacity(0.62))
                                .frame(width: 94, height: 94)
                                .overlay(
                                    Circle()
                                        .stroke(PlataColors.crimsonAccent, lineWidth: 2.0)
                                )
                            VStack(spacing: 2) {
                                Text("\(selfTimerRemaining)")
                                    .font(.system(size: 38, weight: .bold, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                Text("TAP TO CANCEL")
                                    .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(PlataColors.satinSilverMid)
                            }
                        }
                        .allowsHitTesting(false)
                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                    }

                    // 1px low-contrast neutral gray viewfinder border so dark gray shadows never vanish into black bezel
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 1.0)
                        .allowsHitTesting(false)

                    // Brief optical glass rim sheen on filter change
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(activeFilter.glassColor.opacity(filterEdgeFlashOpacity), lineWidth: 2.5)
                        .allowsHitTesting(false)

                    // Dual focal-plane mechanical shutter curtains
                    if reduceMotion {
                        Color.black
                            .opacity(shutterVeilOpacity)
                            .allowsHitTesting(false)
                    } else {
                        FocalPlaneShutterCurtain(progress: shutterCurtainProgress)
                            .allowsHitTesting(false)
                    }

                    // Street-shooting thumb-zone bottom viewfinder HUD: Snap Focus (AF/1.5m/3m/∞) ONLY (RAW pipeline moved to Settings + Guide)
                    VStack {
                        Spacer(minLength: 0)
                        HStack {
                            Button {
                                HapticEngine.shared.switchSnap()
                                SoundEngine.shared.playSwitchSnap()
                                camera.cycleSnapFocusMode()
                                showStatus(l10n.trf("对焦 · %@", camera.snapFocusMode.localizedTitle))
                            } label: {
                                Text(camera.snapFocusMode.shortLabel)
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(
                                        camera.snapFocusMode == .af
                                            ? PlataColors.engravedLabel.opacity(0.84)
                                            : Color(red: 1.0, green: 0.84, blue: 0.04)
                                    )
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.62), in: Capsule())
                                    .overlay(
                                        Capsule().stroke(
                                            camera.snapFocusMode == .af
                                                ? Color.white.opacity(0.18)
                                                : Color(red: 1.0, green: 0.84, blue: 0.04).opacity(0.65),
                                            lineWidth: 0.8
                                        )
                                    )
                                    .frame(minWidth: 44, minHeight: 44, alignment: .bottomLeading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("街头估焦切换")
                            .accessibilityValue(camera.snapFocusMode.localizedTitle)

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 20)
                        .opacity(camera.isCameraControlsFullscreen ? 0.0 : 1.0)
                    }

                    // Camera authorization denied prompt
                    if camera.authorizationDenied {
                        VStack(spacing: 10) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 22))
                                .foregroundStyle(PlataColors.satinSilverMid)
                            Text(l10n.tr("请开启相机权限以启用黑白实时取景"))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(PlataColors.engravedLabel)
                            Button {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Text(l10n.tr("前往系统设置"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 40)
                                    .background(PlataColors.crimsonAccent, in: Capsule())
                            }
                        }
                        .padding(18)
                        .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                .aspectRatio(effectiveFormat.ratio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(maxWidth: geo.size.width - 14, maxHeight: geo.size.height - 10)

                // Physical optical collision warning (e.g. ORTHO 100 red-blind emulsion x R25 deep red filter)
                if recipeStore.selectedStock.params.triggersOpticalBlock(with: activeFilter) {
                    Button {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playFilterClick()
                        activeFilter = .y2
                        triggerFilterEdgeFeedback()
                        showStatus(l10n.tr("已切换至 Y2 黄镜 · 适配正色乳剂"))
                    } label: {
                        HStack(spacing: 7) {
                            Circle()
                                .fill(Color(red: 0.96, green: 0.64, blue: 0.14))
                                .frame(width: 6, height: 6)
                                .shadow(color: Color(red: 0.96, green: 0.64, blue: 0.14).opacity(0.85), radius: 3)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("OPTICAL BLOCK · -6 EV")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .tracking(0.6)
                                    .foregroundStyle(Color(red: 0.98, green: 0.78, blue: 0.36))
                                Text(l10n.tr("正色乳剂不感红光 · 轻点切至 Y2"))
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.90))
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color(red: 0.96, green: 0.64, blue: 0.14).opacity(0.55), lineWidth: 1.0)
                        }
                    }
                    .buttonStyle(MachinedButtonStyle())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 16)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }

                // Floating mechanical status pill
                if let statusBanner {
                    Text(statusBanner)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(SculptedKeyBackground(cornerRadius: 16))
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 14)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Collapsible High-Level Drawer (Exact Reference 5-Marble Optical Glass Trough + Film Strip)

    private var collapsibleFilmFilterDrawer: some View {
        VStack(spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    CrimsonPilotDot(size: 5.5, glow: false)
                    Text("OPTICAL FILTER & EMULSION")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(PlataColors.satinSilverLight)
                }
                Spacer()

                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    isFilmFilterDrawerOpen = false
                    showFilmCatalog = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(l10n.tr("胶卷盒与对比图"))
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(SculptedKeyBackground(cornerRadius: 7, isCrimsonAccented: true))
                }
                .buttonStyle(MachinedButtonStyle())
            }

            // Reference-faithful recessed capsule trough with 5 glossy optical glass marbles & brushed silver collar
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(OpticalColorFilter.allCases) { f in
                        Text(f.rawValue)
                            .font(.system(size: 11, weight: activeFilter == f ? .bold : .regular, design: .monospaced))
                            .foregroundStyle(activeFilter == f ? Color.white : PlataColors.dimEngraving)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 10)

                HStack(spacing: 0) {
                    ForEach(OpticalColorFilter.allCases) { f in
                        let isSelected = activeFilter == f
                        Button {
                            HapticEngine.shared.keyClick()
                            SoundEngine.shared.playFilterClick()
                            withAnimation(PlataMotion.resolve(PlataMotion.detentSlide, reduceMotion: reduceMotion)) {
                                activeFilter = f
                            }
                            triggerFilterEdgeFeedback()
                            LaunchDiagnosticsLogger.shared.log(category: "Camera", "Optical filter switched to \(f.rawValue)")
                            showStatus(f.localizedTitle)
                        } label: {
                            ZStack {
                                if isSelected {
                                    BrushedSilverFilterRing(diameter: 32)
                                        .matchedGeometryEffect(id: "activeFilterRing", in: filterRingNS)
                                }
                                OpticalGlassLensBead(filter: f, diameter: 24)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("光学滤色镜 \(f.localizedTitle)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .cncRecessedWell(cornerRadius: 23)
            }

            // Quick horizontal film emulsion chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(recipeStore.stocks) { stock in
                        let isSelected = stock.id == recipeStore.selectedStockId
                        Button {
                            HapticEngine.shared.dialTick()
                            SoundEngine.shared.playDetentTick()
                            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                recipeStore.selectStock(stock.id)
                                activeFilter = stock.params.defaultFilter
                            }
                            LaunchDiagnosticsLogger.shared.log(category: "Camera", "Selected film stock from drawer: \(stock.code)")
                            showStatus("\(stock.code) · \(stock.displayName)")
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(stock.code)
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(isSelected ? Color.white : PlataColors.engravedLabel)
                                    if isSelected {
                                        CrimsonPilotDot(size: 4.5, glow: false)
                                    }
                                }
                                Text(stock.isCustom ? l10n.tr("暗房配方") : stock.displayName)
                                    .font(.system(size: 10))
                                    .foregroundStyle(PlataColors.dimEngraving)
                            }
                            .padding(.horizontal, 10)
                            .frame(minWidth: 92, minHeight: 44, alignment: .leading)
                            .background(
                                SculptedKeyBackground(
                                    cornerRadius: 8,
                                    isDepressed: isSelected,
                                    isCrimsonAccented: false
                                )
                            )
                        }
                        .buttonStyle(MachinedButtonStyle(pressedScale: 0.97, pressTravelY: 0.5))
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(14)
        .background(
            AnodizedDeckBackground(topHairline: true)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.28), Color.white.opacity(0.06), Color.black.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        }
        .shadow(color: .black.opacity(0.90), radius: 22, y: 10)
    }

    // MARK: - Photo-Realistic Sculpted Anodized Aluminum Control Deck

    private var cameraControlDeck: some View {
        VStack(spacing: 12) {
            // Row 1 (Thumb-zone Machined Tactile Strip):
            // LEFT: 3-position CNC Milled Focal Length Switch (28 / 35 / 50mm)
            // RIGHT: Machined Aspect Format Rocker Key (3:4 / 4:3 / 3:2 / 1:1 / 16:9) with aspect reticle & 5 step pips
            HStack(alignment: .center, spacing: 12) {
                machinedFocalSelector
                machinedFormatSelector
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)

            // Row 2:
            // LEFT: Reversed 3D Diamond-Knurled EV Control (Knurled roller on LEFT, EV readout window on RIGHT!)
            // RIGHT: Collapsible Sculpted Film + Optical Glass Filter Capsule
            HStack(alignment: .center, spacing: 14) {
                reversedExposureCompensationControl
                filmFilterCollapsibleCapsule
            }
            .padding(.horizontal, 18)

            // Row 3 (Swapped Ergonomic Golden Triangle):
            // LEFT: Deeply Milled Square Negative Pocket (Gallery) | CENTER: 90pt Lathe-Turned Silver Shutter | RIGHT: Glowing Crimson Safelight Darkroom Key
            HStack(alignment: .center) {
                // LEFT: Deeply milled square recessed negative thumbnail pocket (Gallery / Latest Negative)
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    let img = latestThumb ?? resolvedFallbackImage()
                    onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, effectiveFormat)
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(PlataColors.recessedWell)
                            .frame(width: 54, height: 54)

                        if let thumb = latestThumb {
                            Image(uiImage: thumb)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                .saturation(0)
                        } else if let preview = starterPreview {
                            Image(uiImage: preview)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                                .saturation(0)
                                .opacity(0.55)
                        } else {
                            Image(systemName: "photo")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(PlataColors.dimEngraving)
                        }
                    }
                    .cncRecessedWell(cornerRadius: 10)
                    .shadow(color: .black.opacity(0.55), radius: 3, y: 1.5)
                }
                .buttonStyle(MachinedButtonStyle(pressedScale: 0.95, pressTravelY: 1.0))
                .accessibilityLabel(l10n.tr("查看最新底片与相册"))

                Spacer()

                // CENTER: Massive 90pt Concentric Lathe-Turned Brushed Silver Shutter Button
                Button {
                    handleShutterTap()
                } label: {
                    LatheTurnedShutterAssembly(outerDiameter: 90)
                }
                .buttonStyle(MachinedShutterButtonStyle())
                .accessibilityLabel(selfTimerRemaining > 0 ? l10n.tr("取消自拍倒计时") : l10n.tr("拍摄黑白照片"))

                Spacer()

                // RIGHT: Pure circular sculpted crimson safelight Darkroom entry button
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    let img = latestThumb ?? resolvedFallbackImage()
                    LaunchDiagnosticsLogger.shared.log(category: "Navigation", "Opening standalone Darkroom from camera")
                    onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, effectiveFormat)
                } label: {
                    ZStack {
                        // Deep circular milled pocket
                        Circle()
                            .fill(Color(white: 0.04))
                            .frame(width: 58, height: 58)
                            .overlay {
                                Circle()
                                    .stroke(
                                        LinearGradient(
                                            colors: [Color.black.opacity(0.95), Color.white.opacity(0.26)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1.4
                                    )
                            }

                        // Domed matte-black machined cap
                        Circle()
                            .fill(
                                RadialGradient(
                                    colors: [Color(white: 0.21), Color(white: 0.11), Color(white: 0.06)],
                                    center: UnitPoint(x: 0.38, y: 0.30),
                                    startRadius: 2,
                                    endRadius: 28
                                )
                            )
                            .frame(width: 50, height: 50)
                            .overlay {
                                Circle()
                                    .stroke(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.22), Color.black.opacity(0.75)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 0.9
                                    )
                            }
                            .shadow(color: .black.opacity(0.75), radius: 3, y: 2)

                        // Glowing crimson darkroom safelight beacon icon
                        Image(systemName: "light.beacon.max.fill")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(Color(red: 236.0 / 255.0, green: 56.0 / 255.0, blue: 52.0 / 255.0))
                            .shadow(color: PlataColors.crimsonAccent.opacity(0.85), radius: 7)
                    }
                }
                .buttonStyle(MachinedButtonStyle(pressedScale: 0.94, pressTravelY: 1.5))
                .accessibilityLabel(l10n.tr("进入独立银盐放大机暗房"))
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 12)
        }
        .background(AnodizedDeckBackground(topHairline: true))
    }

    // MARK: - Machined CNC Focal Length Switch (28 / 35 / 50mm)

    private var machinedFocalSelector: some View {
        HStack(spacing: 4) {
            ForEach(FramelineFocal.allCases) { focal in
                let isSelected = framelineFocal == focal
                Button {
                    guard framelineFocal != focal else { return }
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playFilterClick()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        framelineFocal = focal
                    }
                    LaunchDiagnosticsLogger.shared.log(category: "Camera", "Focal frameline set to \(focal.rawValue)")
                    showStatus(l10n.trf("焦段 · %@", focal.rawValue))
                } label: {
                    VStack(spacing: 2.5) {
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text(focal.shortLabel)
                                .font(.system(size: 12.5, weight: isSelected ? .bold : .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? Color.white : PlataColors.dimEngraving)
                            Text("mm")
                                .font(.system(size: 7.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(isSelected ? PlataColors.satinSilverMid : PlataColors.dimEngraving.opacity(0.75))
                        }
                        Capsule()
                            .fill(
                                isSelected
                                    ? (focal == .mm28 ? PlataColors.satinSilverLight : Color(red: 1.0, green: 0.84, blue: 0.04))
                                    : Color.white.opacity(0.10)
                            )
                            .frame(width: isSelected ? 14 : 6, height: 2.0)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(
                        SculptedKeyBackground(
                            cornerRadius: 7,
                            isDepressed: isSelected,
                            isCrimsonAccented: false
                        )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(MachinedButtonStyle(pressedScale: 0.96, pressTravelY: 0.6))
                .accessibilityLabel("焦段 \(focal.rawValue)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3.5)
        .frame(height: 44)
        .cncRecessedWell(cornerRadius: 10)
    }

    // MARK: - Machined CNC Aspect Format Key (3:4 / 4:3 / 3:2 / 1:1 / 16:9)

    private var machinedFormatSelector: some View {
        let allFormats = EaselFormat.allCases
        let ratio = activeFormat.ratio
        let iconW: CGFloat = ratio >= 1.0 ? 15.0 : max(9.5, 14.0 * ratio)
        let iconH: CGFloat = ratio >= 1.0 ? max(8.5, 15.0 / ratio) : 14.0

        return Button {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                activeFormat = activeFormat.next()
            }
            LaunchDiagnosticsLogger.shared.log(category: "Camera", "Aspect format changed to \(activeFormat.rawValue)")
            showStatus(l10n.trf("画幅 · %@", activeFormat.rawValue))
        } label: {
            HStack(spacing: 8) {
                // Engraved optical aspect reticle icon
                ZStack {
                    RoundedRectangle(cornerRadius: 1.8, style: .continuous)
                        .stroke(PlataColors.satinSilverLight.opacity(0.90), lineWidth: 1.15)
                        .frame(width: iconW, height: iconH)
                }
                .frame(width: 18, height: 16)

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 4) {
                        Text(activeFormat.rawValue)
                            .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .contentTransition(.numericText())
                        Text(l10n.tr("画幅"))
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(PlataColors.dimEngraving)
                            .lineLimit(1)
                    }

                    // 5-stop engraved format position indicator
                    HStack(spacing: 3.5) {
                        ForEach(allFormats) { fmt in
                            let active = fmt == activeFormat
                            Capsule()
                                .fill(active ? PlataColors.crimsonReadout : Color.white.opacity(0.18))
                                .frame(width: active ? 10 : 4, height: 2.0)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(
                SculptedKeyBackground(
                    cornerRadius: 7,
                    isDepressed: false,
                    isCrimsonAccented: false
                )
            )
            .padding(3.5)
            .frame(height: 44)
            .cncRecessedWell(cornerRadius: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(MachinedButtonStyle(pressedScale: 0.96, pressTravelY: 0.8))
        .accessibilityLabel("画幅切换")
        .accessibilityValue(activeFormat.rawValue)
        .accessibilityHint("轻点在 3:4、4:3、3:2、1:1、16:9 画幅间循环切换")
    }

    // MARK: - Reversed 3D Diamond-Knurled Exposure Compensation Control (Roller LEFT, Window RIGHT)

    private var reversedExposureCompensationControl: some View {
        let isOffset = abs(camera.evBias) > 0.05
        return HStack(spacing: 0) {
            // LEFT SIDE: Protruding 3D Diamond-Crosshatch Machined Steel Roller (left thumb never covers EV window!)
            DiamondKnurledRoller(scrollOffset: evWheelOffset)
                .frame(width: 28, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.32), Color.black.opacity(0.85)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                }
                .padding(.leading, 3)

            // Center machined pointer triangle pointing right into EV window
            Image(systemName: "arrowtriangle.right.fill")
                .font(.system(size: 7))
                .foregroundStyle(isOffset ? PlataColors.crimsonReadout : Color.white.opacity(0.75))
                .padding(.horizontal, 4)

            // RIGHT SIDE: Deeply milled EV numeric readout window (always unobstructed!)
            VStack(alignment: .center, spacing: 2) {
                Text("EV")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(1.4)
                    .foregroundStyle(PlataColors.dimEngraving)

                Text(String(format: "%+.1f", camera.evBias))
                    .font(.system(size: 14.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isOffset ? PlataColors.crimsonReadout : PlataColors.engravedLabel)
                    .contentTransition(.numericText())

                // Subtle 5-step engraved micro-indicator under value
                HStack(spacing: 4) {
                    ForEach(-2...2, id: \.self) { stop in
                        let active = Int((camera.evBias).rounded()) == stop
                        RoundedRectangle(cornerRadius: 0.6)
                            .fill(
                                stop == 0
                                    ? PlataColors.crimsonAccent
                                    : (active ? PlataColors.satinSilverLight : Color.white.opacity(0.24))
                            )
                            .frame(width: stop == 0 ? 2.0 : 1.3, height: stop == 0 ? 5.5 : 3.5)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color(white: 0.09))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.95), Color.white.opacity(0.18)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.9
                            )
                    )
            )
            .padding(.trailing, 4)
        }
        .frame(width: 146, height: 56)
        .cncRecessedWell(cornerRadius: 10, strokeColor: isOffset ? PlataColors.crimsonAccent.opacity(0.55) : Color.white.opacity(0.08))
        .onTapGesture(count: 2) {
            setEV(0.0, isZeroSnap: true)
            showStatus(l10n.tr("曝光补偿归零 · 0.0 EV"))
        }
        .onTapGesture(count: 1) {
            let stepped = camera.evBias >= 1.8 ? -1.8 : ((camera.evBias + 0.3) * 10).rounded() / 10
            let snapped = abs(stepped) < 0.15 ? 0.0 : stepped
            setEV(snapped, isZeroSnap: snapped == 0.0)
        }
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { value in
                    if evDragStartBias == nil {
                        evDragStartBias = camera.evBias
                        evLastDetentIndex = Int((camera.evBias / 0.3).rounded())
                        evWasAtZero = abs(camera.evBias) < 0.05
                    }
                    evWheelOffset = value.translation.height
                    let deltaEV = Float(-value.translation.height / 54.0)
                    var next = min(max((evDragStartBias ?? 0) + deltaEV, -2.0), 2.0)

                    if abs(next) <= 0.12 {
                        next = 0.0
                        if !evWasAtZero {
                            evWasAtZero = true
                            evLastDetentIndex = 0
                            setEV(0.0, isZeroSnap: true)
                        }
                    } else {
                        evWasAtZero = false
                        let detent = Int((next / 0.3).rounded())
                        let quantized = min(max(Float(detent) * 0.3, -2.0), 2.0)
                        if detent != evLastDetentIndex {
                            evLastDetentIndex = detent
                            setEV(quantized, isZeroSnap: false)
                        }
                    }
                }
                .onEnded { _ in
                    evDragStartBias = nil
                }
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("曝光补偿滚轮")
        .accessibilityValue(String(format: "EV %+.1f", camera.evBias))
        .accessibilityHint("左侧滚花轮上下滑动调节曝光补偿，双击归零")
        .accessibilityAdjustableAction { direction in
            let step: Float = direction == .increment ? 0.3 : -0.3
            let next = min(max(((camera.evBias + step) * 10).rounded() / 10, -2.0), 2.0)
            setEV(abs(next) < 0.1 ? 0.0 : next, isZeroSnap: abs(next) < 0.1)
        }
    }

    // MARK: - Right Collapsible Sculpted Film + Optical Filter Recessed Capsule

    private var filmFilterCollapsibleCapsule: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 4) {
                    Text(recipeStore.selectedStock.code)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(PlataColors.engravedLabel)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(.numericText())

                    Image(systemName: isFilmFilterDrawerOpen ? "chevron.down" : "chevron.up")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(PlataColors.dimEngraving)
                }

                Text(l10n.trf("滤镜 %@", activeFilter.rawValue))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(PlataColors.dimEngraving)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            // Recessed 3D optical glass filter marble inside brushed metallic bezel ring
            ZStack {
                BrushedSilverFilterRing(diameter: 30)
                OpticalGlassLensBead(filter: activeFilter, diameter: 23)
            }
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .frame(height: 56)
        .cncRecessedWell(
            cornerRadius: 28,
            strokeColor: isFilmFilterDrawerOpen ? PlataColors.satinSilverLight.opacity(0.55) : Color.white.opacity(0.08)
        )
        .overlay {
            if catalogChargeProgress > 0.01 {
                Capsule()
                    .trim(from: 0, to: catalogChargeProgress)
                    .stroke(PlataColors.crimsonAccent, style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
            }
        }
        .scaleEffect(isChargingCatalog ? (reduceMotion ? 0.99 : 0.965) : 1.0)
        .animation(PlataMotion.resolve(PlataMotion.pressDown, reduceMotion: reduceMotion), value: isChargingCatalog)
        .onTapGesture {
            cancelCatalogCharge()
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            withAnimation(PlataMotion.resolve(PlataMotion.drawerOpen, reduceMotion: reduceMotion)) {
                isFilmFilterDrawerOpen.toggle()
            }
        }
        .onLongPressGesture(minimumDuration: 0.35, maximumDistance: 18, pressing: { pressing in
            if pressing {
                beginCatalogCharge()
            } else {
                cancelCatalogCharge()
            }
        }, perform: {
            triggerCatalogOpen()
        })
        .accessibilityElement(children: .combine)
        .accessibilityLabel("胶卷与光学滤色镜")
        .accessibilityValue("\(recipeStore.selectedStock.code)，\(activeFilter.localizedTitle)")
        .accessibilityHint("轻点展开或收起胶卷与光学滤色镜，长按直接打开实体胶卷盒清单与实时对比图")
    }

    // MARK: - Actions & Tactile Choreography

    private func setEV(_ value: Float, isZeroSnap: Bool) {
        let rounded = (value * 10).rounded() / 10
        camera.setExposureBias(rounded)
        if isZeroSnap {
            HapticEngine.shared.vernierZeroDetent()
            SoundEngine.shared.playVernierZero()
        } else {
            HapticEngine.shared.dialTick()
            SoundEngine.shared.playDetentTick()
        }
    }

    private func closeFilmFilterDrawer() {
        HapticEngine.shared.keyClick()
        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
            isFilmFilterDrawerOpen = false
        }
    }

    private func beginCatalogCharge() {
        cancelCatalogCharge()
        isChargingCatalog = true
        withAnimation(.linear(duration: 0.35)) {
            catalogChargeProgress = 1.0
        }
        catalogChargeTask = Task {
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard !Task.isCancelled else { return }
            HapticEngine.shared.dialTick()
        }
    }

    private func cancelCatalogCharge() {
        catalogChargeTask?.cancel()
        catalogChargeTask = nil
        isChargingCatalog = false
        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
            catalogChargeProgress = 0
        }
    }

    private func triggerCatalogOpen() {
        cancelCatalogCharge()
        isFilmFilterDrawerOpen = false
        HapticEngine.shared.longPressEngage()
        SoundEngine.shared.playFilmLoad()
        showFilmCatalog = true
    }

    private func triggerFilterEdgeFeedback() {
        guard !reduceMotion else { return }
        filterEdgeFlashOpacity = 0.50
        withAnimation(.easeOut(duration: 0.24)) {
            filterEdgeFlashOpacity = 0
        }
    }

    private func triggerSpotFocusAndMeter(at normPoint: CGPoint) {
        HapticEngine.shared.dialTick()
        SoundEngine.shared.playDetentTick()
        camera.focusAndMeter(at: normPoint)
        focusReticleDismissTask?.cancel()
        focusReticleId += 1
        let activeId = focusReticleId
        focusReticleNormPoint = normPoint
        focusReticleIsCenterReset = false
        focusReticleScale = reduceMotion ? 1.0 : 1.34
        focusReticleOpacity = 1.0
        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.28, dampingFraction: 0.80)) {
            focusReticleScale = 1.0
        }
        focusReticleDismissTask = Task {
            try? await Task.sleep(for: .milliseconds(1750))
            guard !Task.isCancelled, focusReticleId == activeId else { return }
            withAnimation(.easeOut(duration: 0.35)) {
                focusReticleOpacity = 0.0
            }
        }
    }

    private func triggerCenterFocusReset() {
        HapticEngine.shared.vernierZeroDetent()
        SoundEngine.shared.playVernierZero()
        camera.resetCenterAutoFocusAndMeter()
        focusReticleDismissTask?.cancel()
        focusReticleId += 1
        let activeId = focusReticleId
        focusReticleNormPoint = CGPoint(x: 0.5, y: 0.5)
        focusReticleIsCenterReset = true
        focusReticleScale = reduceMotion ? 1.0 : 1.24
        focusReticleOpacity = 1.0
        withAnimation(reduceMotion ? .easeOut(duration: 0.14) : .spring(response: 0.26, dampingFraction: 0.84)) {
            focusReticleScale = 1.0
        }
        showStatus(l10n.tr("已恢复中心连续对焦"))
        focusReticleDismissTask = Task {
            try? await Task.sleep(for: .milliseconds(1350))
            guard !Task.isCancelled, focusReticleId == activeId else { return }
            withAnimation(.easeOut(duration: 0.30)) {
                focusReticleOpacity = 0.0
            }
        }
    }

    private func handleShutterTap() {
        if selfTimerRemaining > 0 {
            cancelSelfTimer(silent: false)
            return
        }
        guard selfTimerMode != .off else {
            triggerShutter()
            return
        }
        startSelfTimer(seconds: selfTimerMode.rawValue)
    }

    private func startSelfTimer(seconds: Int) {
        cancelSelfTimer(silent: true)
        selfTimerRemaining = seconds
        HapticEngine.shared.switchSnap()
        SoundEngine.shared.playDetentTick()
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: l10n.trf("开始 %@ 秒自拍倒计时", "\(seconds)"))
        }
        selfTimerTask = Task { @MainActor in
            var remaining = seconds
            while remaining > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                remaining -= 1
                selfTimerRemaining = remaining
                if remaining > 0 {
                    HapticEngine.shared.dialTick()
                    SoundEngine.shared.playDetentTick()
                    if UIAccessibility.isVoiceOverRunning && (remaining <= 5 || remaining == 10 || remaining == 20) {
                        UIAccessibility.post(notification: .announcement, argument: "\(remaining)")
                    }
                }
            }
            guard !Task.isCancelled else { return }
            selfTimerRemaining = 0
            selfTimerTask = nil
            triggerShutter()
        }
    }

    private func cancelSelfTimer(silent: Bool) {
        let wasActive = selfTimerRemaining > 0 || selfTimerTask != nil
        selfTimerTask?.cancel()
        selfTimerTask = nil
        selfTimerRemaining = 0
        if wasActive && !silent {
            HapticEngine.shared.keyClick()
            SoundEngine.shared.playFilterClick()
            showStatus(l10n.tr("已取消自拍倒计时"))
        }
    }

    private func triggerShutter() {
        if isFilmFilterDrawerOpen {
            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                isFilmFilterDrawerOpen = false
            }
        }

        HapticEngine.shared.shutterRelease(isSlowShutter: camera.isSlowShutter)
        SoundEngine.shared.playShutter(systemEnforcesShutterSound: camera.systemEnforcesShutterSound)

        // Asymmetric 58ms mechanical viewfinder blackout curtain (8ms snap black + 28ms hold + 24ms recovery)
        if reduceMotion {
            shutterVeilOpacity = 0.36
            withAnimation(.easeOut(duration: 0.16)) {
                shutterVeilOpacity = 0
            }
        } else {
            withAnimation(.linear(duration: 0.008)) {
                shutterCurtainProgress = 1.0
            }
            Task {
                try? await Task.sleep(nanoseconds: 34_000_000)
                withAnimation(.linear(duration: 0.024)) {
                    shutterCurtainProgress = 0.0
                }
            }
        }

        let stock = recipeStore.selectedStock
        let filter = activeFilter
        let format = effectiveFormat
        let maxAutoGain = opticalPrefs.activeMaxAutoGain
        let useSpectral = opticalPrefs.spectralEngineEnabled
        let captureMode = opticalPrefs.captureSourceMode
        let saveDNG = opticalPrefs.saveRawDNGToPhotos

        Task {
            let started = CFAbsoluteTimeGetCurrent()
            guard let bundle = await camera.captureFullResolutionNegative(mode: captureMode) else { return }
            let rawNegative = bundle.negativeImage
            latestThumb = rawNegative

            let config = MonochromeRenderConfig(
                params: stock.params,
                filter: filter,
                grainSeed: Float.random(in: 1.0...999.0),
                maxAutoGain: maxAutoGain,
                useSpectralLUT: useSpectral,
                isRawOpticalSource: bundle.usedRawPipeline
            )
            let printImage = await Task.detached(priority: .userInitiated) {
                MonochromeEngine.shared.renderFinalPrint(source: rawNegative, format: format, config: config)
            }.value

            _ = await negativeVault.saveNegativeAsync(image: rawNegative, stockId: stock.id, filter: filter, format: format)

            if let printImage {
                do {
                    let meta = PrintExportMetadata(
                        stockCode: stock.code,
                        filterCode: filter.rawValue,
                        toningCode: stock.params.toning.rawValue,
                        preset: .archiveFull
                    )
                    try await MonochromeEngine.shared.saveToPhotoLibrary(
                        printImage,
                        metadata: meta,
                        pairedRawDNG: saveDNG ? bundle.rawDNGData : nil
                    )
                    let ms = Int(((CFAbsoluteTimeGetCurrent() - started) * 1000).rounded())
                    LaunchDiagnosticsLogger.shared.log(category: "Capture", "Saved monochrome print \(stock.code) [\(bundle.pipelineTag)] (\(filter.rawValue), \(format.rawValue)) in \(ms)ms")
                    let suffix = bundle.usedRawPipeline ? " · \(bundle.pipelineTag)" : ""
                    showStatus(l10n.trf("已保存 · %@", "\(stock.code)\(suffix)"))
                } catch {
                    LaunchDiagnosticsLogger.shared.log(category: "Capture", level: .error, "Photo library save failed: \(error.localizedDescription)")
                    showStatus(l10n.tr("底片已存暗房 · 请允许相册权限"))
                }
            } else {
                LaunchDiagnosticsLogger.shared.log(category: "Capture", level: .error, "Metal offscreen renderFinalPrint returned nil")
            }
        }
    }

    private func showStatus(_ msg: String) {
        withAnimation(PlataMotion.resolve(PlataMotion.toastEnter, reduceMotion: reduceMotion)) {
            statusBanner = msg
        }
        Task {
            try? await Task.sleep(nanoseconds: 1_550_000_000)
            await MainActor.run {
                withAnimation(PlataMotion.resolve(PlataMotion.toastExit, reduceMotion: reduceMotion)) {
                    if statusBanner == msg { statusBanner = nil }
                }
            }
        }
    }
}

/// Dual-blade vertical focal-plane shutter blackout animation.
private struct FocalPlaneShutterCurtain: View {
    var progress: CGFloat

    var body: some View {
        GeometryReader { geo in
            let bladeH = (geo.size.height * 0.52) * min(max(progress, 0), 1)
            VStack(spacing: 0) {
                Color.black
                    .frame(height: bladeH)
                Spacer(minLength: 0)
                Color.black
                    .frame(height: bladeH)
            }
        }
    }
}

/// Crisp classic rangefinder corner frame lines matching reference proportions.
private struct ViewfinderCornerGuides: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let len: CGFloat = 24
            let pad: CGFloat = 14
            Path { p in
                p.move(to: CGPoint(x: pad, y: pad + len)); p.addLine(to: CGPoint(x: pad, y: pad)); p.addLine(to: CGPoint(x: pad + len, y: pad))
                p.move(to: CGPoint(x: w - pad - len, y: pad)); p.addLine(to: CGPoint(x: w - pad, y: pad)); p.addLine(to: CGPoint(x: w - pad, y: pad + len))
                p.move(to: CGPoint(x: pad, y: h - pad - len)); p.addLine(to: CGPoint(x: pad, y: h - pad)); p.addLine(to: CGPoint(x: pad + len, y: h - pad))
                p.move(to: CGPoint(x: w - pad - len, y: h - pad)); p.addLine(to: CGPoint(x: w - pad, y: h - pad)); p.addLine(to: CGPoint(x: w - pad, y: h - pad - len))
            }
            .stroke(Color.white.opacity(0.62), lineWidth: 1.0)
        }
        .allowsHitTesting(false)
    }
}

/// Classical rangefinder bright-line frameline overlay (35mm / 50mm) with semi-transparent
/// outer area so street photographers can anticipate subjects entering the frame while saving full-frame negatives.
private struct RangefinderBrightlineOverlay: View {
    let focal: FramelineFocal

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let s = focal.frameScale
            let fw = w * s
            let fh = h * s
            let x0 = (w - fw) * 0.5
            let y0 = (h - fh) * 0.5
            let rect = CGRect(x: x0, y: y0, width: fw, height: fh)

            ZStack {
                // Subtle darkening outside bright-line frame (lets street subjects stay visible outside)
                Path { p in
                    p.addRect(CGRect(origin: .zero, size: geo.size))
                    p.addRect(rect)
                }
                .fill(Color.black.opacity(0.32), style: FillStyle(eoFill: true))

                // Fine bright-line frame border + corner ticks with soft shadow for bright-sky legibility
                Rectangle()
                    .stroke(Color.white.opacity(0.78), lineWidth: 1.0)
                    .frame(width: fw, height: fh)
                    .shadow(color: .black.opacity(0.65), radius: 2, y: 1)

                Text(focal.rawValue)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.88))
                    .shadow(color: .black.opacity(0.85), radius: 2, y: 1)
                    .position(x: x0 + fw - 22, y: y0 + 12)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Classical German rangefinder spot focus & metering split-bracket reticle.
/// Cold satin-silver corner brackets with a 2.5pt crimson center dot and micro monospace badge.
private struct RangefinderFocusReticle: View {
    let label: String
    let isAELocked: Bool
    let isCenterReset: Bool

    var body: some View {
        let accent: Color = isAELocked
            ? Color(red: 1.0, green: 0.84, blue: 0.04)
            : Color(white: 0.94)
        VStack(spacing: 5) {
            ZStack {
                Path { p in
                    let s: CGFloat = 56
                    let arm: CGFloat = 11
                    // Top-Left
                    p.move(to: CGPoint(x: 0, y: arm)); p.addLine(to: .zero); p.addLine(to: CGPoint(x: arm, y: 0))
                    // Top-Right
                    p.move(to: CGPoint(x: s - arm, y: 0)); p.addLine(to: CGPoint(x: s, y: 0)); p.addLine(to: CGPoint(x: s, y: arm))
                    // Bottom-Left
                    p.move(to: CGPoint(x: 0, y: s - arm)); p.addLine(to: CGPoint(x: 0, y: s)); p.addLine(to: CGPoint(x: arm, y: s))
                    // Bottom-Right
                    p.move(to: CGPoint(x: s - arm, y: s)); p.addLine(to: CGPoint(x: s, y: s)); p.addLine(to: CGPoint(x: s, y: s - arm))
                    // Mid-edge precision ticks
                    let mid = s * 0.5
                    let tick: CGFloat = 4
                    p.move(to: CGPoint(x: mid, y: 0)); p.addLine(to: CGPoint(x: mid, y: tick))
                    p.move(to: CGPoint(x: mid, y: s - tick)); p.addLine(to: CGPoint(x: mid, y: s))
                    p.move(to: CGPoint(x: 0, y: mid)); p.addLine(to: CGPoint(x: tick, y: mid))
                    p.move(to: CGPoint(x: s - tick, y: mid)); p.addLine(to: CGPoint(x: s, y: mid))
                }
                .stroke(accent.opacity(0.92), lineWidth: 1.15)
                .frame(width: 56, height: 56)
                .shadow(color: .black.opacity(0.82), radius: 2, y: 0.5)

                Circle()
                    .fill(isCenterReset ? accent : PlataColors.crimsonAccent)
                    .frame(width: 3.5, height: 3.5)
                    .shadow(color: .black.opacity(0.85), radius: 1.5)
            }

            Text(label)
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(accent)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.black.opacity(0.68), in: Capsule())
                .overlay(
                    Capsule().stroke(accent.opacity(0.28), lineWidth: 0.6)
                )
        }
        .accessibilityHidden(true)
    }
}

/// Ultra-minimal German optical rangefinder horizon level reticle.
/// Fixed left/right reference hairlines + rotating center bar; locks warm-gold with center diamond within ±1.0°.
private struct OpticalHorizonReticle: View {
    let rollDegrees: Double
    let isLevel: Bool

    var body: some View {
        ZStack {
            // Fixed left & right horizon reference ticks
            HStack(spacing: 48) {
                Rectangle()
                    .fill(Color.white.opacity(isLevel ? 0.85 : 0.42))
                    .frame(width: 14, height: 1.0)
                Rectangle()
                    .fill(Color.white.opacity(isLevel ? 0.85 : 0.42))
                    .frame(width: 14, height: 1.0)
            }
            .shadow(color: .black.opacity(0.75), radius: 1.5)

            // Rotating live tilt bar (snaps warm-gold + diamond when level for Differentiate Without Color Alone)
            ZStack {
                Rectangle()
                    .fill(isLevel ? Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0) : Color.white.opacity(0.78))
                    .frame(width: 34, height: isLevel ? 1.6 : 1.1)
                if isLevel {
                    Rectangle()
                        .fill(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                        .frame(width: 5.5, height: 5.5)
                        .rotationEffect(.degrees(45))
                }
            }
            .rotationEffect(.degrees(isLevel ? 0 : -rollDegrees))
            .shadow(color: .black.opacity(0.80), radius: 2)
        }
        .accessibilityHidden(true)
    }
}
