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
    @EnvironmentObject private var storeManager: StoreManager
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared
    @State private var paywallContext: Ag47PaywallContext? = nil

    var isCameraFrontmost: Bool = true

    @StateObject private var camera = CameraSessionManager()
    @StateObject private var horizonMonitor = HorizonLevelMonitor()
    @ObservedObject private var rollStore = SuperSnapRollStore.shared
    @ObservedObject private var cameraMemory = CameraMemoryStore.shared
    @Namespace private var filterRingNS

    private static let serialPrintQueue = DispatchQueue(label: "com.ag47.print.serial", qos: .userInitiated)
    @State private var activeFilter: OpticalColorFilter = .off
    @State private var activeFormat: EaselFormat = .threeFour
    @State private var framelineFocal: FramelineFocal = .mm28
    @State private var opticalFocusPoint: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    @AppStorage("ag47_roll_frame_counter") private var rollFrameCounter: Int = 14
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
    @State private var latestMiniThumb: UIImage?
    @State private var isLandscapeLayout: Bool = false

    // Reversed Exposure Compensation (EV) physical diamond-knurled roller states
    @State private var evDragStartBias: Float?
    @State private var evWheelOffset: CGFloat = 0
    @State private var evLastDetentIndex: Int = 0
    @State private var evWasAtZero: Bool = true

    // Collapsible Film & Optical Filter drawer + Expandable Horizontal EV Vernier + Long-press Film Catalog states
    @State private var isFilmFilterDrawerOpen: Bool = false
    @State private var isEVVernierOpen: Bool = false
    @State private var savedFreeMemorySnapshot: CameraMemoryPreset? = nil
    @State private var printQuickPulseActive: Bool = false
    @State private var printPulseTask: Task<Void, Never>?
    @State private var isChargingCatalog: Bool = false
    @State private var catalogChargeProgress: CGFloat = 0
    @State private var catalogChargeTask: Task<Void, Never>?
    @State private var showFilmCatalog: Bool = false
    @State private var catalogInitialFocus: CatalogInitialFocus = .film
    @State private var filterCatalogInitial: OpticalColorFilter? = nil
    @State private var showDiagnosticsSheet: Bool = false
    @State private var showMemoryConfigurator: Bool = false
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
    var onOpenPrintRoom: ((UIImage?, FilmStock, OpticalColorFilter, EaselFormat) -> Void)? = nil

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
        let applyNow = {
            let iface = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first?.interfaceOrientation ?? .portrait
            camera.updateInterfaceOrientation(iface)
            if iface.isLandscape != isLandscapeLayout {
                isLandscapeLayout = iface.isLandscape
            }
        }
        applyNow()
        // Re-check after UIKit's rotation animation commits (fixes 90° <-> 270° & AUTO rotation race!)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { applyNow() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { applyNow() }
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
                UIDevice.current.beginGeneratingDeviceOrientationNotifications()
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
                    let loaded = negativeVault.loadImage(for: latest)
                    latestThumb = loaded
                    if let loaded {
                        latestMiniThumb = Self.makeFastMiniThumb(loaded, maxEdge: 220)
                    }
                }
                #if DEBUG
                let args = ProcessInfo.processInfo.arguments
                let env = ProcessInfo.processInfo.environment
                if args.contains("-PLATA_PREVIEW_CATALOG") || env["PLATA_LAUNCH_CATALOG"] == "1" {
                    if let fCode = env["PLATA_LAUNCH_FILTER_CODE"], let parsed = OpticalColorFilter(rawValue: fCode) {
                        activeFilter = parsed
                    }
                    catalogInitialFocus = .film
                    filterCatalogInitial = nil
                    showFilmCatalog = true
                } else if env["PLATA_LAUNCH_FILTER_CATALOG"] == "1" {
                    if let fCode = env["PLATA_LAUNCH_FILTER_CODE"], let parsed = OpticalColorFilter(rawValue: fCode) {
                        filterCatalogInitial = parsed
                    }
                    catalogInitialFocus = .filter
                    showFilmCatalog = true
                } else if env["PLATA_LAUNCH_PAYWALL"] == "1" {
                    let ctxCode = env["PLATA_PAYWALL_CONTEXT"] ?? "general"
                    if ctxCode == "infra" {
                        paywallContext = .proFilm(code: "INFRA 400")
                    } else if ctxCode == "r25" {
                        paywallContext = .proFilter(title: OpticalColorFilter.r25.localizedTitle)
                    } else {
                        paywallContext = .general
                    }
                } else if env["PLATA_LAUNCH_STOCK_ID"] != nil {
                    if let sid = env["PLATA_LAUNCH_STOCK_ID"], recipeStore.stocks.contains(where: { $0.id == sid }) {
                        recipeStore.selectStock(sid)
                    }
                    if let fCode = env["PLATA_LAUNCH_FILTER_CODE"], let parsed = OpticalColorFilter(rawValue: fCode) {
                        activeFilter = parsed
                    }
                } else if args.contains("-PLATA_PREVIEW_DRAWER") || env["PLATA_LAUNCH_WAISTBAND"] == "1" {
                    isEVVernierOpen = true
                } else if env["PLATA_LAUNCH_SETTINGS"] == "1" {
                    showDiagnosticsSheet = true
                } else if args.contains("-PLATA_PREVIEW_DARKROOM") {
                    onOpenDarkroom(latestThumb ?? resolvedFallbackImage(), recipeStore.selectedStock, activeFilter, effectiveFormat)
                }
                #endif
            }
            .onChange(of: shouldRunHorizonMonitor) { _, _ in
                syncHorizonMonitorState()
            }
            .onChange(of: opticalPrefs.focalLengthMode) { _, nextMode in
                let stops = camera.activeFocalStops(for: nextMode)
                if let nearest = stops.min(by: { abs($0.mm - camera.activeFocalStop.mm) < abs($1.mm - camera.activeFocalStop.mm) }) {
                    camera.setAdaptiveFocalStop(nearest)
                }
            }
            .onChange(of: showDiagnosticsSheet) { _, isOpen in
                if !isOpen {
                    camera.ensureRunning()
                    OrientationController.shared.apply(opticalPrefs.screenOrientationMode, snapAutoToDevice: false)
                    syncCameraOrientation()
                }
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
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .active {
                    syncCameraOrientation()
                    if isCameraFrontmost {
                        camera.ensureRunning()
                    }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .ag47RouteToCameraAction)) { note in
                guard let link = note.object as? Ag47DeepLink else { return }
                isEVVernierOpen = false
                isFilmFilterDrawerOpen = false
                showFilmCatalog = false
                showDiagnosticsSheet = false
                switch link {
                case .shoot(let slot):
                    showSuperSnap = false
                    if let slot, cameraMemory.slots.indices.contains(slot) {
                        let preset = cameraMemory.slots[slot]
                        if storeManager.isMemorySlotUnlocked(slot + 1) {
                            cameraMemory.activeSlotIndex = slot
                            applyCameraMemoryPreset(preset, announceLabel: preset.label)
                        } else {
                            paywallContext = .memorySlot(label: preset.label)
                        }
                    }
                case .superSnap:
                    showSuperSnap = true
                case .darkroomLatest, .printRoom:
                    break
                }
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
                        isEnabled: !showFilmCatalog && !showDiagnosticsSheet
                    ) {
                        handleShutterTap()
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .ignoresSafeArea(edges: isLandscapeLayout ? [.horizontal, .bottom] : [])
        .fullScreenCover(isPresented: $showFilmCatalog) {
            FilmCatalogSheet(
                userLatestPhoto: latestThumb,
                initialStockId: recipeStore.selectedStockId,
                activeFilter: activeFilter,
                initialFocus: catalogInitialFocus,
                initialFilter: catalogInitialFocus == .filter ? filterCatalogInitial : nil,
                onSelectStock: { chosen in
                    recipeStore.selectStock(chosen.id)
                    if chosen.params.defaultFilter != .off {
                        activeFilter = chosen.params.defaultFilter
                    }
                    LaunchDiagnosticsLogger.shared.log(category: "Camera", "Loaded preset from catalog: \(chosen.code) (filter=\(activeFilter.rawValue))")
                    showStatus(l10n.trf("已装入 · %@", chosen.code))
                },
                onSelectFilter: { chosenFilter in
                    withAnimation(PlataMotion.resolve(PlataMotion.detentSlide, reduceMotion: reduceMotion)) {
                        activeFilter = chosenFilter
                    }
                    triggerFilterEdgeFeedback()
                    LaunchDiagnosticsLogger.shared.log(category: "Camera", "Mounted optical filter from cabinet: \(chosenFilter.rawValue)")
                    showStatus(chosenFilter.localizedTitle)
                }
            )
            .environmentObject(recipeStore)
            .environmentObject(storeManager)
        }
        .sheet(isPresented: $showDiagnosticsSheet) {
            DiagnosticsAboutSheet(detectedLensSummary: camera.detectedLensSummary)
                .environmentObject(recipeStore)
                .environmentObject(storeManager)
        }
        .sheet(item: $paywallContext) { ctx in
            DarkroomPaywallSheet(context: ctx)
                .environmentObject(storeManager)
        }
        .sheet(isPresented: $showMemoryConfigurator) {
            cameraMemoryConfiguratorSheet
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(22)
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
            // Titanium-silver top plate (3 calm anchors: Ag47 | 35mm Film Canister Window | Telemetry + Drawer + Info)
            pureTopTelemetryBar
                .opacity(camera.isCameraControlsFullscreen ? 0.0 : 1.0)
                .animation(.easeInOut(duration: 0.18), value: camera.isCameraControlsFullscreen)

            // v2.7.0 Variant 1: Ultra-slim 5-plate translucent optical glass filter carousel directly ABOVE viewfinder
            OpticalFilterGlassStrip(
                activeFilter: activeFilter,
                onSelectFilter: { nextFilter in
                    withAnimation(PlataMotion.resolve(PlataMotion.detentSlide, reduceMotion: reduceMotion)) {
                        activeFilter = nextFilter
                    }
                    triggerFilterEdgeFeedback()
                    LaunchDiagnosticsLogger.shared.log(category: "Camera", "Top glass filter strip set to \(nextFilter.rawValue)")
                    showStatus(nextFilter.localizedTitle)
                },
                onOpenCatalog: {
                    catalogInitialFocus = .filter
                    filterCatalogInitial = activeFilter == .off ? .r25 : activeFilter
                    showFilmCatalog = true
                }
            )
            .opacity(camera.isCameraControlsFullscreen ? 0.0 : 1.0)
            .animation(.easeInOut(duration: 0.18), value: camera.isCameraControlsFullscreen)

            // Massive edge-to-edge monochrome live viewfinder (100% unobstructed — silver controls swap in-place in the lower focal slot!)
            viewfinderSection
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Photo-realistic sculpted matte-black anodized aluminum camera deck
            cameraControlDeck
                .opacity(camera.isCameraControlsFullscreen ? 0.12 : 1.0)
                .animation(.easeInOut(duration: 0.18), value: camera.isCameraControlsFullscreen)
        }
    }

    // MARK: - v2.9.6 Dual-Grip Balanced Rangefinder Landscape Layout (Approved Proposal B)
    // Left Ergonomic Rail (82–94pt Anodized Deck): ● Ag47 + Vertical Focal Stop Ladder + Large Left-Thumb [PRINT]
    // Center Optical Stage: Brushed Titanium Top Bar [Optical Filter Strip | Selfie · Sliders · Info]
    //          + Enlarged Full-Height Unobstructed Monochrome Viewfinder (optional overlay Brushed-Silver Waistband)
    // Right Matte-Black Vulcanite Grip (198–236pt):
    //          Top: Twin Complete Circular Knurled Camera Dials Side-by-Side (Shutter Speed + EV Compensation, readouts above)
    //          Middle: Centered 82–94pt Concentric Lathe-Turned Silver Shutter
    //          Bottom: Full-Width Machined-Steel 35mm Film-Back Memo Window (STREET 400 · ISO 400 · 36 EXP)

    private var landscapeCameraBody: some View {
        let activeStops = camera.activeFocalStops(for: opticalPrefs.focalLengthMode)
        return GeometryReader { geo in
            let isCompactLandscape = geo.size.width < 760
            let leftRailWidth: CGFloat = isCompactLandscape ? 82 : 94
            let gripWidth = min(236.0, max(198.0, geo.size.width * 0.27))
            HStack(spacing: 0) {
                // LEFT ERGONOMIC RAIL: Brand + Vertical Focal Ladder + Large Left-Thumb [PRINT]
                landscapeLeftControlRail(width: leftRailWidth, isCompact: isCompactLandscape, activeStops: activeStops)
                    .opacity(camera.isCameraControlsFullscreen ? 0.12 : 1.0)
                    .animation(.easeInOut(duration: 0.18), value: camera.isCameraControlsFullscreen)

                // CENTER OPTICAL STAGE: Titanium Top Plate + Enlarged Full-Height Unobstructed Viewfinder
                VStack(spacing: 0) {
                    landscapeTopTitaniumPlate
                        .opacity(camera.isCameraControlsFullscreen ? 0.0 : 1.0)
                        .animation(.easeInOut(duration: 0.18), value: camera.isCameraControlsFullscreen)

                    ZStack(alignment: .bottom) {
                        viewfinderSection
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.vertical, 6)

                        if isEVVernierOpen {
                            brushedSilverControlWaistband
                                .frame(height: 54)
                                .padding(.bottom, 10)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    .animation(PlataMotion.resolve(PlataMotion.drawerOpen, reduceMotion: reduceMotion), value: isEVVernierOpen)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)

                // RIGHT MATTE-BLACK VULCANITE CAMERA GRIP: Twin Circular Dials + Centered Hero Shutter + Full-Width 35mm Film Window
                landscapeRightVulcaniteGrip(width: gripWidth)
                    .opacity(camera.isCameraControlsFullscreen ? 0.12 : 1.0)
                    .animation(.easeInOut(duration: 0.18), value: camera.isCameraControlsFullscreen)
            }
        }
        .ignoresSafeArea(edges: [.horizontal, .bottom])
    }

    private func landscapeLeftControlRail(width railWidth: CGFloat, isCompact: Bool, activeStops: [AdaptiveFocalStop]) -> some View {
        let printButtonSize: CGFloat = isCompact ? 46 : 52
        return ZStack {
            AnodizedDeckBackground(topHairline: false)
            VStack(spacing: 0) {
                // Top Brand Anchor level with the 44pt center titanium top plate
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    showDiagnosticsSheet = true
                } label: {
                    HStack(spacing: 4.5) {
                        CrimsonPilotDot(size: 7.0, glow: false, concave: true)
                        Text("Ag47")
                            .font(.system(size: 14.5, weight: .bold))
                            .tracking(-0.4)
                            .foregroundStyle(PlataColors.engravedLabel)
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ag47，点按打开机身设置与诊断")

                Spacer(minLength: 6)

                // Vertical CNC-Milled Focal Stop Ladder (Left-thumb selector)
                VStack(spacing: isCompact ? 3 : 4) {
                    ForEach(activeStops) { stop in
                        let isSelected = stop.id == camera.activeFocalStop.id
                        Button {
                            HapticEngine.shared.keyClick()
                            SoundEngine.shared.playFilterClick()
                            camera.setAdaptiveFocalStop(stop)
                            showStatus(
                                stop.isNativeOptical
                                    ? l10n.trf("原生镜头 · %@ (%@)", stop.fullLabel, stop.lensTag)
                                    : l10n.trf("焦段 · %@", stop.fullLabel)
                            )
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(
                                        isSelected
                                            ? PlataColors.crimsonAccent
                                            : (stop.isNativeOptical
                                                ? PlataColors.crimsonAccent.opacity(0.45)
                                                : Color.white.opacity(0.20))
                                    )
                                    .frame(width: isSelected ? 5.5 : 3.5, height: isSelected ? 5.5 : 3.5)
                                Text(isSelected ? "\(stop.shortLabel)mm" : stop.shortLabel)
                                    .font(.system(size: isSelected ? 12.5 : 10.5, weight: isSelected ? .bold : .medium, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(isSelected ? Color.white : PlataColors.dimEngraving)
                                    .lineLimit(1)
                            }
                            .frame(width: isCompact ? 58 : 68, height: isCompact ? 29 : 32)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSelected ? Color.white.opacity(0.11) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(isSelected ? Color.white.opacity(0.24) : Color.clear, lineWidth: 0.7)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(stop.fullLabel)
                    }
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 4)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.black.opacity(0.55))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 0.7)
                )

                Spacer(minLength: 6)

                // Large Left-Thumb Print Room / Darkroom Switch
                UnifiedPrintLabSwitch(
                    thumbImage: latestMiniThumb ?? latestThumb,
                    fallbackImage: starterPreview,
                    negativeCount: negativeVault.negatives.count,
                    pulseActive: printQuickPulseActive,
                    outerSize: printButtonSize,
                    onOpenPrintRoom: {
                        let img = latestThumb ?? resolvedFallbackImage()
                        LaunchDiagnosticsLogger.shared.log(category: "Navigation", "Opening Print Room from landscape camera")
                        if let onOpenPrintRoom {
                            onOpenPrintRoom(img, recipeStore.selectedStock, activeFilter, effectiveFormat)
                        } else {
                            onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, effectiveFormat)
                        }
                    },
                    onOpenDarkroom: {
                        let img = latestThumb ?? resolvedFallbackImage()
                        LaunchDiagnosticsLogger.shared.log(category: "Navigation", "Opening standalone Darkroom from landscape camera")
                        onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, effectiveFormat)
                    }
                )
                .padding(.bottom, 18)
            }
            .padding(.leading, 14)
        }
        .frame(width: railWidth)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Color.white.opacity(0.14)).frame(width: 0.8)
        }
    }

    private var landscapeTopTitaniumPlate: some View {
        let darkEngraving = Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0)
        return HStack(spacing: 10) {
            Spacer(minLength: 6)

            // 5-Plate Optical Glass Filter Carousel inlaid directly into the brushed titanium top deck
            OpticalFilterGlassStrip(
                activeFilter: activeFilter,
                onSelectFilter: { nextFilter in
                    withAnimation(PlataMotion.resolve(PlataMotion.detentSlide, reduceMotion: reduceMotion)) {
                        activeFilter = nextFilter
                    }
                    triggerFilterEdgeFeedback()
                    LaunchDiagnosticsLogger.shared.log(category: "Camera", "Landscape glass filter strip set to \(nextFilter.rawValue)")
                    showStatus(nextFilter.localizedTitle)
                },
                onOpenCatalog: {
                    catalogInitialFocus = .filter
                    filterCatalogInitial = activeFilter == .off ? .r25 : activeFilter
                    showFilmCatalog = true
                }
            )
            .frame(maxWidth: 360)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.black.opacity(0.45), lineWidth: 0.8)
            )

            Spacer(minLength: 6)

            // Pure minimalist 3-icon engraved utility cluster ([Selfie] [Sliders] [Info]) with >=44pt ergonomic hit targets
            HStack(spacing: 2) {
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    camera.toggleCameraPosition()
                    showStatus(camera.isFrontCamera ? l10n.tr("前置自拍镜头") : l10n.tr("后置光学镜头"))
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(camera.isFrontCamera ? PlataColors.crimsonAccent : darkEngraving)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                .fill(camera.isFrontCamera ? Color.black.opacity(0.12) : Color.clear)
                        )
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(camera.isFrontCamera ? l10n.tr("切换至后置光学镜头") : l10n.tr("切换至前置自拍镜头"))

                Button {
                    toggleEVVernierDrawer()
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(
                                (isEVVernierOpen || hasActiveProToolOverride)
                                    ? PlataColors.crimsonAccent
                                    : darkEngraving
                            )
                            .frame(width: 34, height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(isEVVernierOpen ? Color.black.opacity(0.12) : Color.clear)
                            )
                        if hasActiveProToolOverride && !isEVVernierOpen {
                            Circle()
                                .fill(PlataColors.crimsonAccent)
                                .frame(width: 5.5, height: 5.5)
                                .offset(x: -4, y: 4)
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("展开或收起拉丝钛银副控制条"))

                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    showDiagnosticsSheet = true
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(darkEngraving.opacity(0.88))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("机身设置与诊断"))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(
            SilverChromeTopPlateBackground()
                .ignoresSafeArea(edges: .top)
        )
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.85)).frame(height: 1.0)
        }
    }

    private func landscapeRightVulcaniteGrip(width gripWidth: CGFloat) -> some View {
        let isCompactGrip = gripWidth < 220
        let dialDiameter: CGFloat = isCompactGrip ? 68 : 78
        let shutterDiameter: CGFloat = isCompactGrip ? 82 : 94
        return ZStack {
            VulcaniteLeatheretteBackground(topSeam: false)

            VStack(spacing: 0) {
                // TOP ROW: Twin Complete Circular Knurled Camera Top-Deck Dials Side-by-Side (Shutter Speed + EV)
                HStack(spacing: isCompactGrip ? 10 : 14) {
                    FullRotaryShutterDial(
                        activeMode: camera.shutterSpeedMode,
                        liveShutterLabel: camera.shutterLabel,
                        isVirtualNDActive: camera.isVirtualNDActive,
                        diameter: dialDiameter,
                        onSelectMode: { nextShutter in
                            camera.setShutterSpeedMode(nextShutter)
                            showStatus(nextShutter.localizedTitle)
                        }
                    )

                    FullRotaryEVDial(
                        evBias: camera.evBias,
                        diameter: dialDiameter,
                        onEVChange: { nextEV, isZero in
                            setEV(nextEV, isZeroSnap: isZero)
                            if isZero {
                                showStatus(l10n.tr("曝光补偿归零 · 0.0 EV"))
                            }
                        }
                    )
                }
                .padding(.top, 16)

                Spacer(minLength: 10)

                // MIDDLE HERO ROW: Centered Lathe-Turned Silver Shutter aligned on right grip's vertical axis
                Button {
                    handleShutterTap()
                } label: {
                    LatheTurnedShutterAssembly(outerDiameter: shutterDiameter)
                }
                .buttonStyle(MachinedShutterButtonStyle())
                .accessibilityLabel(selfTimerRemaining > 0 ? l10n.tr("取消自拍倒计时") : l10n.tr("拍摄黑白照片"))

                Spacer(minLength: 10)

                // BOTTOM ROW: Full-Width Machined-Steel 35mm Film Memo Window
                VintageFilmMemoWindow(
                    stockCode: recipeStore.selectedStock.code,
                    iso: recipeStore.selectedStock.iso,
                    filter: activeFilter,
                    isDrawerOpen: showFilmCatalog,
                    windowSize: CGSize(width: gripWidth - 42, height: 46),
                    onDarkVulcanite: true
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playFilmLoad()
                    isFilmFilterDrawerOpen = false
                    isEVVernierOpen = false
                    catalogInitialFocus = .film
                    filterCatalogInitial = nil
                    showFilmCatalog = true
                }
                .accessibilityLabel("\(recipeStore.selectedStock.code)，轻点打开实体胶卷陈列柜")
                .padding(.bottom, 18)
            }
            .padding(.trailing, 14)
        }
        .frame(width: gripWidth)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .leading) {
            Rectangle().fill(Color.white.opacity(0.14)).frame(width: 0.8)
        }
    }

    // MARK: - Pure Pitch-Black Minimalist Leica Top Plate (3 Calm Anchors)

    private var hasActiveProToolOverride: Bool {
        camera.flashMode == .on
            || selfTimerMode != .off
            || camera.snapFocusMode != .af
    }

    private var activeProToolSummary: String? {
        var parts: [String] = []
        if camera.flashMode == .on { parts.append("FLASH ON") }
        if selfTimerMode != .off { parts.append("TIMER \(selfTimerMode.shortLabel)") }
        if camera.snapFocusMode != .af { parts.append("MF") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var pureTopTelemetryBar: some View {
        let darkEngraving = Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0)
        return HStack(spacing: 8) {
            // Left: Recessed glossy crimson enamel dot + laser-engraved black Ag47 on brushed titanium-silver top plate
            Button {
                HapticEngine.shared.keyClick()
                SoundEngine.shared.playFilterClick()
                showDiagnosticsSheet = true
            } label: {
                HStack(spacing: 5.5) {
                    CrimsonPilotDot(size: 7.5, glow: false, concave: true)
                    Text("Ag47")
                        .font(.system(size: 15.5, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(darkEngraving)
                        .shadow(color: Color.white.opacity(0.45), radius: 0.3, y: 0.7)
                }
                .frame(minHeight: 46, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Ag47，点按打开机身设置与诊断")

            Spacer(minLength: 16)

            // Right: Pure clean 2-icon engraved utility pair ([Sliders] [Info] — >=44pt ergonomic hit targets)
            HStack(spacing: 2) {
                Button {
                    toggleEVVernierDrawer()
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(
                                (isEVVernierOpen || hasActiveProToolOverride)
                                    ? PlataColors.crimsonAccent
                                    : darkEngraving
                            )
                            .frame(width: 34, height: 34)
                            .background(
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .fill(isEVVernierOpen ? Color.black.opacity(0.12) : Color.clear)
                            )
                        if hasActiveProToolOverride && !isEVVernierOpen {
                            Circle()
                                .fill(PlataColors.crimsonAccent)
                                .frame(width: 5.5, height: 5.5)
                                .offset(x: -4, y: 4)
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("展开或收起拉丝钛银副控制条"))

                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    showDiagnosticsSheet = true
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(darkEngraving.opacity(0.88))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("机身设置与诊断"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .frame(height: 54)
        .background(SilverChromeTopPlateBackground())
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
                            showZoneMap: meterOverlay == .zoneMap,
                            opticalApertureMode: .balanced,
                            opticalFocusPoint: opticalFocusPoint
                        )
                    )

                    // Crisp classic rangefinder corner L-guides
                    ViewfinderCornerGuides()

                    // Non-intrusive live-preview indicator when previewing a PRO film or PRO optical glass filter
                    if let lockedCtx = storeManager.lockedCameraComboContext(stock: recipeStore.selectedStock, filter: activeFilter) {
                        let previewName: String = {
                            switch lockedCtx {
                            case .proFilm(let c):   return l10n.trf("%@ 实时试看", c)
                            case .proFilter(let t): return l10n.trf("%@ 实时试看", t)
                            default:                return l10n.tr("Ag47+ 实时试看")
                            }
                        }()
                        VStack {
                            Ag47ProPreviewFloatingPill(label: previewName) {
                                paywallContext = lockedCtx
                            }
                            .padding(.top, 10)
                            Spacer(minLength: 0)
                        }
                        .zIndex(12)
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
                                        if isFilmFilterDrawerOpen || isEVVernierOpen {
                                            closeAllDrawers()
                                            return
                                        }
                                        triggerCenterFocusReset()
                                    }
                                    .exclusively(
                                        before: SpatialTapGesture(count: 1)
                                            .onEnded { value in
                                                if isFilmFilterDrawerOpen || isEVVernierOpen {
                                                    closeAllDrawers()
                                                    return
                                                }
                                                let nx = min(max(value.location.x / max(vfGeo.size.width, 1), 0.04), 0.96)
                                                let ny = min(max(value.location.y / max(vfGeo.size.height, 1), 0.04), 0.96)
                                                triggerSpotFocusAndMeter(at: CGPoint(x: nx, y: ny))
                                            }
                                    )
                            )

                        if let normPt = focusReticleNormPoint, focusReticleOpacity > 0.01 {
                            let isMF = (camera.snapFocusMode != .af)
                            RangefinderFocusReticle(
                                label: focusReticleIsCenterReset
                                    ? (isMF ? "MF · CENTER" : "AF · CENTER")
                                    : (isMF ? "MF · METER" : (camera.isAELocked ? "AF · AE-L" : "AF · SPOT")),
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

                    // Whisper-quiet active overrides micro-pill (100% hidden when at defaults -> pure unobstructed glass!)
                    if let overrideSummary = activeProToolSummary, statusBanner == nil, !isEVVernierOpen {
                        VStack {
                            Button {
                                toggleEVVernierDrawer()
                            } label: {
                                Text(overrideSummary)
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.62), in: Capsule())
                                    .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.7))
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 10)
                            Spacer(minLength: 0)
                        }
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
                    catalogInitialFocus = .filter
                    filterCatalogInitial = activeFilter == .off ? .r25 : activeFilter
                    showFilmCatalog = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "camera.filters")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(l10n.tr("滤镜对比"))
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .padding(.horizontal, 9)
                    .frame(height: 30)
                    .background(SculptedKeyBackground(cornerRadius: 7))
                }
                .buttonStyle(MachinedButtonStyle())

                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    isFilmFilterDrawerOpen = false
                    catalogInitialFocus = .film
                    filterCatalogInitial = nil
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
                        .simultaneousGesture(
                            LongPressGesture(minimumDuration: 0.35)
                                .onEnded { _ in
                                    HapticEngine.shared.longPressEngage()
                                    SoundEngine.shared.playFilterClick()
                                    isFilmFilterDrawerOpen = false
                                    catalogInitialFocus = .filter
                                    filterCatalogInitial = f
                                    showFilmCatalog = true
                                }
                        )
                        .accessibilityLabel("光学滤色镜 \(f.localizedTitle)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .cncRecessedWell(cornerRadius: 23)
            }

            // Quick horizontal film emulsion chips (strictly 8 physical built-in films; custom darkroom recipes stay inside Darkroom only)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(recipeStore.stocks.filter { !$0.isCustom }) { stock in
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

    // MARK: - v2.7.0 Variant 1 Mechanical Camera Deck (Adaptive Multi-Cam Barrel + True Shutter Priority & EV Dials + Serene Negative Space)

    private var cameraControlDeck: some View {
        let activeStops = camera.activeFocalStops(for: .classic)
        return VStack(spacing: 0) {
            // v2.9.0 In-Place Dual-Mode Waistband Slot (fixed 66pt height — ZERO layout shift!):
            // Closed: Luxury Dark-Gunmetal Fluted Lens Barrel Focal Wheel
            // Open:   Brushed Silver-Chrome 5-Instrument Titanium Waistband ([3:4] [⚡] [⏱] [AF•MF] [M1]) flush above black vulcanite!
            ZStack {
                if isEVVernierOpen {
                    brushedSilverControlWaistband
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                } else {
                    AdaptiveLensBarrelFocalWheel(
                        stops: activeStops,
                        selectedStop: camera.activeFocalStop,
                        onSelectStop: { nextStop in
                            camera.setAdaptiveFocalStop(nextStop)
                            showStatus(
                                nextStop.isNativeOptical
                                    ? l10n.trf("原生镜头 · %@ (%@)", nextStop.fullLabel, nextStop.lensTag)
                                    : l10n.trf("焦段 · %@", nextStop.fullLabel)
                            )
                        }
                    )
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
                    .background(AnodizedDeckBackground(topHairline: true))
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
                }
            }
            .frame(height: 64)
            .animation(PlataMotion.resolve(PlataMotion.drawerOpen, reduceMotion: reduceMotion), value: isEVVernierOpen)

            // Lower Matte-Black Vulcanite Leatherette Body:
            // Symmetrical Twin Half-Moon Dials + Pure 96pt Concentric Shutter;
            // Bottom Row: Left [PRINT] | Center 100% Pure Matte Vulcanite Negative Space | Right Circular [Selfie Flip]!
            ZStack(alignment: .top) {
                VulcaniteLeatheretteBackground(topSeam: true)

                // MAIN ROW: Left Shutter Speed Half-Moon Dial | Centered Pure 96pt Knurled Shutter | Right EV Half-Moon Dial
                ZStack(alignment: .top) {
                    HStack(alignment: .top) {
                        HalfMoonShutterDial(
                            activeMode: camera.shutterSpeedMode,
                            liveShutterLabel: camera.shutterLabel,
                            isVirtualNDActive: camera.isVirtualNDActive,
                            onSelectMode: { nextShutter in
                                camera.setShutterSpeedMode(nextShutter)
                                showStatus(nextShutter.localizedTitle)
                            }
                        )
                        Spacer(minLength: 0)
                        HalfMoonEVDial(
                            evBias: camera.evBias,
                            onEVChange: { nextEV, isZero in
                                setEV(nextEV, isZeroSnap: isZero)
                                if isZero {
                                    showStatus(l10n.tr("曝光补偿归零 · 0.0 EV"))
                                }
                            }
                        )
                    }
                    .padding(.top, 2)

                    // CENTERED: Pure Unobstructed 96pt Knurled-Rim Brushed-Silver Concentric Shutter Button
                    Button {
                        handleShutterTap()
                    } label: {
                        LatheTurnedShutterAssembly(outerDiameter: 96)
                    }
                    .buttonStyle(MachinedShutterButtonStyle())
                    .padding(.top, 22)
                    .accessibilityLabel(selfTimerRemaining > 0 ? l10n.tr("取消自拍倒计时") : l10n.tr("拍摄黑白照片"))
                }
                .padding(.top, 4)

                // BOTTOM ROW: True-center ZStack keeps 35mm Film-Back Memo Window on exact 0.0pt axis beneath Hero Shutter.
                // Computes real side-control budget (2 * (55pt side control + 12pt safe gap) = 134pt);
                // when available center width < 104pt (ultra-narrow viewport), cleanly reflows into 2 stacked rows.
                GeometryReader { rowGeo in
                    let sideBudget: CGFloat = 134.0
                    let availableCenter = rowGeo.size.width - sideBudget
                    let shouldStack = availableCenter < 104.0
                    let memoW: CGFloat = shouldStack
                        ? min(148.0, max(104.0, rowGeo.size.width - 16.0))
                        : min(148.0, availableCenter)

                    let printSwitch = UnifiedPrintLabSwitch(
                        thumbImage: latestThumb,
                        fallbackImage: starterPreview,
                        negativeCount: negativeVault.negatives.count,
                        pulseActive: printQuickPulseActive,
                        onOpenPrintRoom: {
                            let img = latestThumb ?? resolvedFallbackImage()
                            LaunchDiagnosticsLogger.shared.log(category: "Navigation", "Opening Print Room from unified switch")
                            if let onOpenPrintRoom {
                                onOpenPrintRoom(img, recipeStore.selectedStock, activeFilter, effectiveFormat)
                            } else {
                                onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, effectiveFormat)
                            }
                        },
                        onOpenDarkroom: {
                            let img = latestThumb ?? resolvedFallbackImage()
                            LaunchDiagnosticsLogger.shared.log(category: "Navigation", "Opening standalone Darkroom from unified switch")
                            onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, effectiveFormat)
                        }
                    )

                    let selfieButton = CameraSelfieFlipButton(isFrontCamera: camera.isFrontCamera) {
                        camera.toggleCameraPosition()
                        showStatus(camera.isFrontCamera ? l10n.tr("前置自拍镜头") : l10n.tr("后置光学镜头"))
                    }

                    let memoWindow = VintageFilmMemoWindow(
                        stockCode: recipeStore.selectedStock.code,
                        iso: recipeStore.selectedStock.iso,
                        filter: activeFilter,
                        isDrawerOpen: showFilmCatalog,
                        windowSize: CGSize(width: memoW, height: 44),
                        onDarkVulcanite: true
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playFilmLoad()
                        isFilmFilterDrawerOpen = false
                        isEVVernierOpen = false
                        showFilmCatalog = true
                    }
                    .accessibilityLabel("\(recipeStore.selectedStock.code)，轻点打开实体胶卷陈列柜")

                    if shouldStack {
                        VStack(spacing: 6) {
                            memoWindow
                            HStack(alignment: .center) {
                                printSwitch
                                Spacer(minLength: 8)
                                selfieButton
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    } else {
                        ZStack(alignment: .center) {
                            HStack(alignment: .center) {
                                printSwitch
                                Spacer(minLength: 0)
                                selfieButton
                            }
                            memoWindow
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(height: 56)
                .padding(.horizontal, 20)
                .padding(.top, 148)
                .padding(.bottom, 10)
            }
            .frame(height: 214)
        }
    }

    // MARK: - v2.9.0 Unified Brushed Silver-Chrome 5-Instrument Waistband ([3:4] [⚡] [⏱] [AF•MF] [M1])

    private var brushedSilverControlWaistband: some View {
        let isMF = (camera.snapFocusMode != .af)
        let isMemoryActive = (cameraMemory.activeSlotIndex != nil)
        let memoryLabel = cameraMemory.buttonLabel
        return HStack(spacing: 8) {
            MachinedSlottedScrew(diameter: 8.5, angleDegrees: -28)

            // 1. Single-Key Aspect Ratio Cycle ([3:4] in portrait, [4:3] in landscape)
            Button {
                HapticEngine.shared.switchSnap()
                SoundEngine.shared.playSwitchSnap()
                withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                    var next = activeFormat.next()
                    if isLandscapeLayout && next == .threeFour {
                        next = next.next()
                    }
                    activeFormat = next
                }
                LaunchDiagnosticsLogger.shared.log(category: "Camera", "Aspect format cycled to \(effectiveFormat.rawValue)")
                showStatus(l10n.trf("画幅 · %@", effectiveFormat.rawValue))
            } label: {
                let defaultFormat: EaselFormat = isLandscapeLayout ? .fourThree : .threeFour
                BrushedSilverWaistbandKey(isActive: effectiveFormat != defaultFormat, showCrimsonDot: false, size: 42) {
                    Text(effectiveFormat.rawValue)
                        .font(.system(size: 11.5, weight: .black, design: .monospaced))
                        .monospacedDigit()
                }
            }
            .buttonStyle(MachinedButtonStyle(pressedScale: 0.94, pressTravelY: 0.7))
            .accessibilityLabel(l10n.trf("画幅 · %@", effectiveFormat.rawValue))

            // 2. Pure Symbol Flash Cycle ([⚡])
            Button {
                guard camera.isFlashSupported else {
                    showStatus(l10n.tr("当前镜头不支持闪光灯"))
                    return
                }
                HapticEngine.shared.switchSnap()
                SoundEngine.shared.playSwitchSnap()
                camera.cycleFlashMode()
                showStatus(l10n.trf("闪光灯 · %@", camera.flashMode.localizedTitle))
            } label: {
                BrushedSilverWaistbandKey(
                    isActive: camera.flashMode != .off && camera.isFlashSupported,
                    showCrimsonDot: camera.flashMode == .on && camera.isFlashSupported,
                    size: 40
                ) {
                    ZStack(alignment: .bottomTrailing) {
                        Image(systemName: camera.isFlashSupported ? camera.flashMode.sfSymbolName : "bolt.slash.fill")
                            .font(.system(size: 14.5, weight: .bold))
                            .opacity(camera.isFlashSupported ? (camera.flashMode == .off ? 0.55 : 0.96) : 0.32)
                    }
                }
            }
            .buttonStyle(MachinedButtonStyle(pressedScale: 0.94, pressTravelY: 0.7))
            .accessibilityLabel(l10n.trf("闪光灯 · %@", camera.flashMode.localizedTitle))

            // 3. Pure Symbol Self-Timer Cycle ([⏱])
            Button {
                HapticEngine.shared.switchSnap()
                SoundEngine.shared.playSwitchSnap()
                selfTimerMode = selfTimerMode.next()
                if selfTimerMode == .off {
                    cancelSelfTimer(silent: true)
                }
                showStatus(selfTimerMode.localizedTitle)
            } label: {
                BrushedSilverWaistbandKey(
                    isActive: selfTimerMode != .off,
                    showCrimsonDot: selfTimerMode != .off,
                    size: 40
                ) {
                    if selfTimerMode == .off {
                        Image(systemName: "timer")
                            .font(.system(size: 14.5, weight: .bold))
                            .opacity(0.65)
                    } else {
                        VStack(spacing: 0.5) {
                            Image(systemName: "timer")
                                .font(.system(size: 11.0, weight: .bold))
                            Text(selfTimerMode.shortLabel)
                                .font(.system(size: 8.2, weight: .black, design: .monospaced))
                                .monospacedDigit()
                        }
                    }
                }
            }
            .buttonStyle(MachinedButtonStyle(pressedScale: 0.94, pressTravelY: 0.7))
            .accessibilityLabel(selfTimerMode.localizedTitle)

            Spacer(minLength: 2)

            // 4. Physical Knurled AF / MF Sliding Toggle Switch
            BrushedSilverAFMFSlider(isManualFocus: isMF) {
                let nextMode: SnapFocusMode = isMF ? .af : .m3_0
                camera.setSnapFocus(nextMode)
                showStatus(nextMode == .af ? l10n.tr("自动对焦 · AF") : l10n.tr("手动锁焦 · MF"))
            }

            Spacer(minLength: 2)

            // 5. Camera Body Memory Preset Key ([M] neutral free mode -> M1 -> M2 -> M3 -> M reset; Long-Press saves!)
            BrushedSilverWaistbandKey(isActive: isMemoryActive, showCrimsonDot: isMemoryActive, size: 42) {
                Text(memoryLabel)
                    .font(.system(size: 12.0, weight: .black, design: .monospaced))
                    .monospacedDigit()
                    .opacity(isMemoryActive ? 1.0 : 0.62)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                HapticEngine.shared.switchSnap()
                SoundEngine.shared.playFilmLoad()
                // Save user's free-shooting configuration before entering M1 so cycling M3 -> M restores it!
                if cameraMemory.activeSlotIndex == nil {
                    savedFreeMemorySnapshot = captureCurrentMemorySnapshot(slotIndex: -1)
                }
                if let nextPreset = cameraMemory.cycleNext() {
                    let slotOneBased = nextPreset.slotIndex + 1
                    if !storeManager.isMemorySlotUnlocked(slotOneBased) {
                        cameraMemory.activeSlotIndex = nil
                        if let restored = savedFreeMemorySnapshot {
                            applyCameraMemoryPreset(restored, announceLabel: nil)
                            savedFreeMemorySnapshot = nil
                        }
                        paywallContext = .memorySlot(label: nextPreset.label)
                    } else {
                        applyCameraMemoryPreset(nextPreset)
                    }
                } else {
                    // Clean reset back to neutral Free Mode ("M")
                    if let restored = savedFreeMemorySnapshot {
                        applyCameraMemoryPreset(restored, announceLabel: nil)
                        savedFreeMemorySnapshot = nil
                    }
                    LaunchDiagnosticsLogger.shared.log(category: "Camera", "Memory preset reset to Free Mode (M)")
                    showStatus(l10n.tr("自由模式 · M"))
                }
            }
            .onLongPressGesture(minimumDuration: 0.42) {
                HapticEngine.shared.longPressEngage()
                SoundEngine.shared.playSwitchSnap()
                showMemoryConfigurator = true
            }
            .accessibilityLabel(l10n.trf("机身记忆预设 %@，轻点切换，长按覆盖保存", memoryLabel))

            MachinedSlottedScrew(diameter: 8.5, angleDegrees: 42)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SilverChromeTopPlateBackground())
        .overlay(alignment: .top) {
            Rectangle().fill(Color.black.opacity(0.85)).frame(height: 1.0)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.95)).frame(height: 1.5)
        }
    }

    private func captureCurrentMemorySnapshot(slotIndex: Int) -> CameraMemoryPreset {
        CameraMemoryPreset(
            slotIndex: slotIndex,
            stockId: recipeStore.selectedStockId,
            filterRaw: activeFilter.rawValue,
            formatRaw: activeFormat.rawValue,
            evBias: camera.evBias,
            focalMM: camera.activeFocalStop.mm,
            flashModeRaw: camera.flashMode.rawValue,
            timerSec: selfTimerMode.rawValue,
            isManualFocus: camera.snapFocusMode != .af
        )
    }

    private func applyCameraMemoryPreset(_ preset: CameraMemoryPreset, announceLabel: String? = "__AUTO__") {
        if recipeStore.stocks.contains(where: { $0.id == preset.stockId }) {
            recipeStore.selectStock(preset.stockId)
        }
        activeFilter = preset.resolvedFilter
        activeFormat = preset.resolvedFormat
        setEV(preset.evBias, isZeroSnap: abs(preset.evBias) < 0.05)
        if !camera.isFrontCamera {
            camera.selectFocalStopClosest(to: preset.focalMM)
        }
        if let fMode = CameraFlashMode(rawValue: preset.flashModeRaw) {
            camera.setFlashMode(fMode)
        }
        selfTimerMode = preset.resolvedTimer
        camera.setSnapFocus(preset.isManualFocus ? .m3_0 : .af)
        if let announce = announceLabel {
            let label = (announce == "__AUTO__") ? preset.label : announce
            LaunchDiagnosticsLogger.shared.log(category: "Camera", "Recalled memory preset \(label): \(preset.stockId), \(preset.filterRaw), \(preset.focalMM)mm")
            showStatus("\(label) · \(recipeStore.selectedStock.code) · \(preset.focalMM)mm · \(l10n.tr("长按M设定"))")
        }
    }

    private func saveCurrentIntoActiveMemorySlot() {
        let targetIdx = cameraMemory.activeSlotIndex ?? 0
        let snapshot = captureCurrentMemorySnapshot(slotIndex: targetIdx)
        cameraMemory.saveCurrent(snapshot)
        LaunchDiagnosticsLogger.shared.log(category: "Camera", "Saved current setup into \(snapshot.label): \(snapshot.stockId), \(snapshot.focalMM)mm")
        showStatus(l10n.trf("已存至 %@ · %@", snapshot.label, recipeStore.selectedStock.code))
    }

    private var cameraMemoryConfiguratorSheet: some View {
        ZStack {
            VulcaniteLeatheretteBackground().ignoresSafeArea()

            VStack(spacing: 12) {
                // Brushed Titanium Header Bar
                HStack(spacing: 8) {
                    MachinedSlottedScrew(diameter: 9, angleDegrees: -30)
                    CrimsonPilotDot(size: 7, glow: false, concave: true)
                    Text("Ag47 · \(l10n.tr("机身记忆档"))")
                        .font(.system(size: 13.5, weight: .bold))
                        .tracking(-0.35)
                        .foregroundStyle(Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0))
                    Spacer()
                    Button {
                        showMemoryConfigurator = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0))
                            .frame(width: 28, height: 28)
                            .background(Color.black.opacity(0.10), in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(l10n.tr("关闭"))
                    MachinedSlottedScrew(diameter: 9, angleDegrees: 42)
                }
                .padding(.horizontal, 14)
                .frame(height: 48)
                .background(SilverChromeTopPlateBackground())
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.black.opacity(0.92)).frame(height: 1.4)
                }

                // 3 Configurable Camera Memory Slots (M1 / M2 / M3)
                VStack(spacing: 9) {
                    ForEach(0..<3, id: \.self) { idx in
                        let slot = cameraMemory.slots[idx]
                        let isActive = cameraMemory.activeSlotIndex == idx
                        let isSlotLocked = !storeManager.isMemorySlotUnlocked(idx + 1)
                        let stockCode = recipeStore.stocks.first(where: { $0.id == slot.stockId })?.code ?? slot.stockId.uppercased()
                        let focusTag = slot.isManualFocus ? "MF" : "AF"
                        let evStr = abs(slot.evBias) < 0.05 ? "0EV" : String(format: "%+.1fEV", slot.evBias)

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    if isActive {
                                        CrimsonPilotDot(size: 6)
                                    }
                                    Text(slot.label)
                                        .font(.system(size: 13, weight: .black, design: .monospaced))
                                        .foregroundStyle(.white)
                                    if isSlotLocked {
                                        Ag47ProMicroBadge(compact: true, showLock: true)
                                    }
                                    Text(stockCode)
                                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(PlataColors.satinSilverLight)
                                }
                                Text("\(slot.focalMM)mm · \(slot.filterRaw) · \(slot.formatRaw) · \(evStr) · \(focusTag)")
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundStyle(PlataColors.dimEngraving)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 4)

                            Button {
                                HapticEngine.shared.switchSnap()
                                SoundEngine.shared.playFilmLoad()
                                if isSlotLocked {
                                    showMemoryConfigurator = false
                                    paywallContext = .memorySlot(label: slot.label)
                                    return
                                }
                                if cameraMemory.activeSlotIndex == nil {
                                    savedFreeMemorySnapshot = captureCurrentMemorySnapshot(slotIndex: -1)
                                }
                                cameraMemory.activeSlotIndex = idx
                                applyCameraMemoryPreset(slot)
                                showMemoryConfigurator = false
                            } label: {
                                Text(isSlotLocked ? l10n.tr("解锁") : l10n.tr("调用"))
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 11)
                                    .frame(height: 32)
                                    .background(SculptedKeyBackground(cornerRadius: 7, isDepressed: isActive, isCrimsonAccented: isActive || isSlotLocked))
                            }
                            .buttonStyle(MachinedButtonStyle())

                            Button {
                                if isSlotLocked {
                                    HapticEngine.shared.keyClick()
                                    showMemoryConfigurator = false
                                    paywallContext = .memorySlot(label: slot.label)
                                    return
                                }
                                HapticEngine.shared.filmLoadConfirm()
                                SoundEngine.shared.playSwitchSnap()
                                let snap = captureCurrentMemorySnapshot(slotIndex: idx)
                                cameraMemory.saveCurrent(snap)
                                showStatus(l10n.trf("已存至 %@ · %@", snap.label, recipeStore.selectedStock.code))
                            } label: {
                                Text(l10n.tr("存入当前"))
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0))
                                    .padding(.horizontal, 11)
                                    .frame(height: 32)
                                    .background(
                                        LinearGradient(
                                            colors: [Color(white: 0.90), Color(white: 0.72)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ),
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )
                            }
                            .buttonStyle(MachinedButtonStyle())
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color(white: 0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(isActive ? PlataColors.crimsonAccent.opacity(0.75) : Color.white.opacity(0.12), lineWidth: isActive ? 1.1 : 0.7)
                        )
                    }
                }
                .padding(.horizontal, 14)

                // Reset to Free Mode ("M")
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playFilterClick()
                    cameraMemory.activeSlotIndex = nil
                    if let restored = savedFreeMemorySnapshot {
                        applyCameraMemoryPreset(restored, announceLabel: nil)
                        savedFreeMemorySnapshot = nil
                    }
                    showStatus(l10n.tr("自由模式 · M"))
                    showMemoryConfigurator = false
                } label: {
                    Text(l10n.tr("复位至自由模式 · M"))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PlataColors.satinSilverLight)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(SculptedKeyBackground(cornerRadius: 9))
                }
                .buttonStyle(MachinedButtonStyle())
                .padding(.horizontal, 14)

                Spacer(minLength: 4)
            }
        }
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
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(MachinedButtonStyle(pressedScale: 0.96, pressTravelY: 0.6))
                .accessibilityLabel("焦段 \(focal.rawValue)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 3.5)
        .frame(height: 44)
        .cncRecessedWell(cornerRadius: 10)
    }

    // MARK: - Machined CNC Aspect Format Key (3:4 / 4:3 / 3:2 / 1:1 / 16:9)

    private var machinedFormatSelector: some View {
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

                Text(activeFormat.rawValue)
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .contentTransition(.numericText())
            }
            .padding(.horizontal, 14)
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

    // MARK: - Precision Stepped EV Control ([ - ] | EV Window | [ + ]) + Expandable Horizontal Vernier

    private var reversedExposureCompensationControl: some View {
        let isOffset = abs(camera.evBias) > 0.05
        return HStack(spacing: 3) {
            Button {
                stepEV(by: -0.3)
            } label: {
                Text("−")
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(camera.evBias <= -1.95 ? PlataColors.dimEngraving.opacity(0.38) : PlataColors.satinSilverLight)
                    .frame(width: 44, height: 48)
                    .background(SculptedKeyBackground(cornerRadius: 7))
                    .contentShape(Rectangle())
            }
            .buttonStyle(MachinedButtonStyle(pressedScale: 0.93, pressTravelY: 0.8))
            .accessibilityLabel("降低曝光补偿 -0.3 EV")

            VStack(alignment: .center, spacing: 2) {
                HStack(spacing: 3) {
                    Text("EV")
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .tracking(1.1)
                        .foregroundStyle(isEVVernierOpen ? PlataColors.crimsonReadout : PlataColors.dimEngraving)
                    Image(systemName: isEVVernierOpen ? "chevron.down" : "chevron.up")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(isEVVernierOpen ? PlataColors.crimsonReadout : PlataColors.dimEngraving.opacity(0.7))
                }

                Text(String(format: "%+.1f", camera.evBias))
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isOffset ? PlataColors.crimsonReadout : PlataColors.engravedLabel)
                    .contentTransition(.numericText())

                HStack(spacing: 3.5) {
                    ForEach(-2...2, id: \.self) { stop in
                        let active = Int((camera.evBias).rounded()) == stop
                        RoundedRectangle(cornerRadius: 0.6)
                            .fill(
                                stop == 0
                                    ? PlataColors.crimsonAccent
                                    : (active ? PlataColors.satinSilverLight : Color.white.opacity(0.24))
                            )
                            .frame(width: stop == 0 ? 2.0 : 1.2, height: stop == 0 ? 5.0 : 3.2)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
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
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                setEV(0.0, isZeroSnap: true)
                showStatus(l10n.tr("曝光补偿归零 · 0.0 EV"))
            }
            .onTapGesture(count: 1) {
                toggleEVVernierDrawer()
            }

            Button {
                stepEV(by: 0.3)
            } label: {
                Text("+")
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(camera.evBias >= 1.95 ? PlataColors.dimEngraving.opacity(0.38) : PlataColors.satinSilverLight)
                    .frame(width: 44, height: 48)
                    .background(SculptedKeyBackground(cornerRadius: 7))
                    .contentShape(Rectangle())
            }
            .buttonStyle(MachinedButtonStyle(pressedScale: 0.93, pressTravelY: 0.8))
            .accessibilityLabel("增加曝光补偿 +0.3 EV")
        }
        .padding(4)
        .frame(width: 168, height: 56)
        .cncRecessedWell(
            cornerRadius: 10,
            strokeColor: isEVVernierOpen
                ? PlataColors.satinSilverLight.opacity(0.55)
                : (isOffset ? PlataColors.crimsonAccent.opacity(0.55) : Color.white.opacity(0.08))
        )
        .accessibilityElement(children: .contain)
    }

    // MARK: - v2.7.0 Slimmed-Down Secondary Controls Drawer (ZERO Duplicate EV — Aspect Format + 6 Keys + 36 EXP Footer)

    private var collapsibleEVVernierDrawer: some View {
        let formats: [EaselFormat] = [.threeFour, .fourThree, .threeTwo, .square, .cinemaWide]
        return VStack(spacing: 10) {
            // Row 1: Low-frequency Aspect Ratio machined 5-key selector strip (moved off left wheel to prevent accidental swaps!)
            HStack(spacing: 5) {
                Text(l10n.tr("画幅"))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.dimEngraving)
                    .padding(.trailing, 3)

                ForEach(formats) { fmt in
                    let isSelected = activeFormat == fmt
                    Button {
                        guard activeFormat != fmt else { return }
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                            activeFormat = fmt
                        }
                        LaunchDiagnosticsLogger.shared.log(category: "Camera", "Aspect format set from drawer to \(fmt.rawValue)")
                        showStatus(l10n.trf("画幅 · %@", fmt.rawValue))
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Text(fmt.rawValue)
                                .font(.system(size: 11.5, weight: isSelected ? .bold : .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(isSelected ? Color.white : PlataColors.engravedLabel.opacity(0.76))
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                                .background(
                                    SculptedKeyBackground(
                                        cornerRadius: 7,
                                        isDepressed: isSelected,
                                        isCrimsonAccented: false
                                    )
                                )
                            if isSelected {
                                Circle()
                                    .fill(PlataColors.crimsonAccent)
                                    .frame(width: 4.5, height: 4.5)
                                    .padding(.top, 4.5)
                                    .padding(.trailing, 5)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(MachinedButtonStyle(pressedScale: 0.96, pressTravelY: 0.6))
                }
            }

            // Row 2–3: 6 Folded Low-Frequency & Pro Camera Tools (2 clean rows of 3)
            VStack(spacing: 7) {
                HStack(spacing: 7) {
                    proDrawerToolKey(
                        icon: camera.flashMode.sfSymbolName,
                        label: "\(l10n.tr("闪光灯")) \(camera.flashMode.rawValue)",
                        isHighlighted: camera.flashMode == .on,
                        isAccentCrimson: camera.flashMode == .on
                    ) {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        camera.cycleFlashMode()
                        showStatus(l10n.trf("闪光灯 · %@", camera.flashMode.localizedTitle))
                    }
                    .disabled(!camera.isFlashSupported && !camera.isUsingSimulatorFallback)
                    .opacity((camera.isFlashSupported || camera.isUsingSimulatorFallback) ? 1.0 : 0.40)

                    proDrawerToolKey(
                        icon: selfTimerMode == .off ? "timer" : "timer.circle.fill",
                        label: selfTimerMode == .off ? l10n.tr("倒计时") : "\(l10n.tr("倒计时")) \(selfTimerMode.shortLabel)",
                        isHighlighted: selfTimerMode != .off
                    ) {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        cancelSelfTimer(silent: true)
                        selfTimerMode = selfTimerMode.next()
                        showStatus(selfTimerMode.localizedTitle)
                    }

                    proDrawerToolKey(
                        icon: "viewfinder",
                        label: "\(l10n.tr("对焦")) \(camera.snapFocusMode.shortLabel)",
                        isHighlighted: camera.snapFocusMode != .af
                    ) {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        camera.cycleSnapFocusMode()
                        showStatus(l10n.trf("对焦 · %@", camera.snapFocusMode.localizedTitle))
                    }
                }

                HStack(spacing: 7) {
                    proDrawerToolKey(
                        icon: camera.isAELocked ? "lock.fill" : "lock.open",
                        label: camera.isAELocked ? "AE·L" : l10n.tr("测光锁定"),
                        isHighlighted: camera.isAELocked
                    ) {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        camera.toggleAELock()
                        showStatus(camera.isAELocked ? l10n.tr("曝光已锁定 · AE-L") : l10n.tr("已恢复自动测光"))
                    }

                    proDrawerToolKey(
                        icon: "sun.max.trianglebadge.exclamationmark",
                        label: meterOverlay == .zoneMap ? "ZONE" : (meterOverlay == .zebra ? "ZEBRA" : l10n.tr("测光斑马")),
                        isHighlighted: meterOverlay != .off,
                        isAccentCrimson: meterOverlay == .zebra
                    ) {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        meterOverlay = meterOverlay.next()
                        showStatus(meterOverlay.localizedTitle)
                    }

                    proDrawerToolKey(
                        icon: "scope",
                        label: "SNAP · \(l10n.tr("盲拍"))",
                        isHighlighted: false
                    ) {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        isEVVernierOpen = false
                        isFilmFilterDrawerOpen = false
                        showSuperSnap = true
                    }
                }
            }

            // Slim Footer Strip: Classic 36-EXP Roll Counter Readout + 1-Tap New Roll Reset
            HStack {
                HStack(spacing: 4) {
                    Text("\(rollFrameCounter)")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text("/ 36 EXP")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(PlataColors.dimEngraving)
                }

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        isEVVernierOpen = false
                        let img = latestThumb ?? resolvedFallbackImage()
                        LaunchDiagnosticsLogger.shared.log(category: "Navigation", "Opening Darkroom from slim drawer footer")
                        onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, effectiveFormat)
                    } label: {
                        HStack(spacing: 4) {
                            DarkroomEnlargerGlyph(size: 11.5)
                            Text(l10n.tr("暗房 · LAB"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(Color(red: 255.0 / 255.0, green: 212.0 / 255.0, blue: 204.0 / 255.0))
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(SculptedKeyBackground(cornerRadius: 6, isCrimsonAccented: true))
                    }
                    .buttonStyle(MachinedButtonStyle())

                    Button {
                        HapticEngine.shared.longPressEngage()
                        SoundEngine.shared.playFilmLoad()
                        rollFrameCounter = 0
                        showStatus(l10n.tr("新卷装入 · 计数器归零 0 / 36"))
                    } label: {
                        Text(l10n.tr("新卷归零"))
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(PlataColors.satinSilverLight)
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(SculptedKeyBackground(cornerRadius: 6))
                    }
                    .buttonStyle(MachinedButtonStyle())
                }
            }
            .padding(.top, 2)
        }
        .padding(12)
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
        .shadow(color: .black.opacity(0.88), radius: 20, y: 8)
    }

    private func proDrawerToolKey(
        icon: String,
        label: String,
        isHighlighted: Bool,
        isAccentCrimson: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let activeColor: Color = isAccentCrimson
            ? PlataColors.crimsonReadout
            : Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0)
        return Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: isHighlighted ? .bold : .medium))
                Text(label)
                    .font(.system(size: 10, weight: isHighlighted ? .bold : .medium, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
            }
            .foregroundStyle(isHighlighted ? activeColor : PlataColors.engravedLabel.opacity(0.84))
            .frame(maxWidth: .infinity)
            .frame(height: 34)
            .padding(.horizontal, 6)
            .background(
                SculptedKeyBackground(
                    cornerRadius: 8,
                    isDepressed: isHighlighted,
                    isCrimsonAccented: isHighlighted && isAccentCrimson
                )
            )
            .overlay {
                if isHighlighted && !isAccentCrimson {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(activeColor.opacity(0.55), lineWidth: 0.9)
                }
            }
        }
        .buttonStyle(MachinedButtonStyle(pressedScale: 0.96, pressTravelY: 0.6))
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

    private func stepEV(by delta: Float) {
        let raw = min(max(camera.evBias + delta, -2.0), 2.0)
        let quantized = (raw * 10).rounded() / 10
        let snapped: Float = abs(quantized) < 0.15 ? 0.0 : quantized
        setEV(snapped, isZeroSnap: snapped == 0.0)
    }

    private func toggleEVVernierDrawer() {
        HapticEngine.shared.keyClick()
        SoundEngine.shared.playFilterClick()
        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
            if !isEVVernierOpen { isFilmFilterDrawerOpen = false }
            isEVVernierOpen.toggle()
        }
    }

    private func closeAllDrawers() {
        HapticEngine.shared.keyClick()
        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
            isFilmFilterDrawerOpen = false
            isEVVernierOpen = false
        }
    }

    private func triggerPrintQuickPulse() {
        printPulseTask?.cancel()
        withAnimation(.easeOut(duration: 0.20)) {
            printQuickPulseActive = true
        }
        printPulseTask = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.45)) {
                printQuickPulseActive = false
            }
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
        catalogInitialFocus = .film
        filterCatalogInitial = nil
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
        opticalFocusPoint = SIMD2<Float>(Float(normPoint.x), Float(normPoint.y))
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
        opticalFocusPoint = SIMD2<Float>(0.5, 0.5)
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
        if let lockedCtx = storeManager.lockedCameraComboContext(stock: recipeStore.selectedStock, filter: activeFilter) {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playFilterClick()
            paywallContext = lockedCtx
            return
        }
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
        let keepColorOriginal = opticalPrefs.saveRawDNGToPhotos
        let saveDNG = (camera.hardwareTier == .flagshipAdaptive) && keepColorOriginal
        let activeFocusPt = opticalFocusPoint

        // Advance classic 36-frame mechanical counter
        rollFrameCounter = (rollFrameCounter >= 36) ? 1 : (rollFrameCounter + 1)

        Task {
            let started = CFAbsoluteTimeGetCurrent()
            guard let bundle = await camera.captureFullResolutionNegative(mode: captureMode) else { return }
            let rawNegative = bundle.negativeImage
            latestThumb = rawNegative
            triggerPrintQuickPulse()

            // #899 Optimization 4: Generate lightweight 220px UI thumbnail & save full-res negative to Darkroom vault
            // IN PARALLEL with Metal monochrome print rendering (eliminates ~250-450ms serial disk-write latency!).
            Task.detached(priority: .userInitiated) {
                let mini = Self.makeFastMiniThumb(rawNegative, maxEdge: 220)
                await MainActor.run {
                    self.latestMiniThumb = mini
                }
            }
            async let savedNegativeTask = negativeVault.saveNegativeAsync(image: rawNegative, stockId: stock.id, filter: filter, format: format)

            let config = MonochromeRenderConfig(
                params: stock.params,
                filter: filter,
                grainSeed: Float.random(in: 1.0...999.0),
                maxAutoGain: maxAutoGain,
                useSpectralLUT: useSpectral,
                isRawOpticalSource: bundle.usedRawPipeline,
                opticalApertureMode: .balanced,
                opticalFocusPoint: activeFocusPt
            )
            // Strict serial 1-at-a-time Metal print queue + autoreleasepool prevents Jetsam OOM on rapid bursts!
            let printImage: UIImage? = await withCheckedContinuation { cont in
                Self.serialPrintQueue.async {
                    let rendered: UIImage? = autoreleasepool {
                        MonochromeEngine.shared.renderFinalPrint(source: rawNegative, format: format, config: config)
                    }
                    cont.resume(returning: rendered)
                }
            }

            let savedNegative = await savedNegativeTask
            let vaultOk = (savedNegative != nil && negativeVault.lastPersistenceError == nil)

            if let printImage {
                do {
                    let meta = PrintExportMetadata(
                        stockCode: stock.code,
                        filterCode: filter.rawValue,
                        toningCode: stock.params.toning.rawValue,
                        preset: .archiveFull
                    )
                    let rawDNGToSave = saveDNG ? bundle.rawDNGData : nil
                    let colorOriginalToSave: UIImage? = (keepColorOriginal && rawDNGToSave == nil) ? rawNegative : nil
                    try await MonochromeEngine.shared.saveToPhotoLibrary(
                        printImage,
                        metadata: meta,
                        pairedRawDNG: rawDNGToSave,
                        pairedColorOriginal: colorOriginalToSave
                    )
                    let ms = Int(((CFAbsoluteTimeGetCurrent() - started) * 1000).rounded())
                    LaunchDiagnosticsLogger.shared.log(category: "Capture", "Saved monochrome print \(stock.code) [\(bundle.pipelineTag)] (\(filter.rawValue), \(format.rawValue)) in \(ms)ms")
                    if !vaultOk {
                        showStatus(l10n.tr("成片已存相册 · 暗房底片入库失败"))
                    } else if let fb = bundle.fallbackReason {
                        showStatus("\(l10n.trf("已保存 · %@", stock.code)) (\(l10n.tr(fb)))")
                    } else {
                        let suffix = bundle.usedRawPipeline ? " · \(bundle.pipelineTag)" : ""
                        showStatus(l10n.trf("已保存 · %@", "\(stock.code)\(suffix)"))
                    }
                } catch {
                    LaunchDiagnosticsLogger.shared.log(category: "Capture", level: .error, "Photo library save failed: \(error.localizedDescription)")
                    if vaultOk {
                        showStatus(l10n.tr("底片已存暗房 · 请允许相册权限"))
                    } else {
                        showStatus(l10n.tr("底片保存失败，请重试"))
                    }
                }
            } else {
                LaunchDiagnosticsLogger.shared.log(category: "Capture", level: .error, "Metal offscreen renderFinalPrint returned nil")
                if vaultOk {
                    showStatus(l10n.tr("底片已入库，但成片渲染失败，请在暗房重冲"))
                } else {
                    showStatus(l10n.tr("底片保存失败，请重试"))
                }
            }
        }
    }

    private nonisolated static func makeFastMiniThumb(_ source: UIImage, maxEdge: CGFloat) -> UIImage {
        let w = source.size.width * source.scale
        let h = source.size.height * source.scale
        let longest = max(w, h)
        guard longest > maxEdge, longest > 0 else { return source }
        let ratio = maxEdge / longest
        let target = CGSize(width: max(1, (w * ratio).rounded()), height: max(1, (h * ratio).rounded()))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        return UIGraphicsImageRenderer(size: target, format: fmt).image { _ in
            source.draw(in: CGRect(origin: .zero, size: target))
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
