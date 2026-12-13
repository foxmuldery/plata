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
    @AppStorage("ag47_rangefinder_viewfinder_v1") private var rangefinderEnabled = false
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
    @State private var previewSequence: UInt64 = 0
    @State private var latestMiniThumb: UIImage?
    @State private var isLandscapeLayout: Bool = false

    @State private var isEVVernierOpen: Bool = false
    @State private var savedFreeMemorySnapshot: CameraMemoryPreset? = nil
    @State private var printQuickPulseActive: Bool = false
    @State private var printPulseTask: Task<Void, Never>?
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
            && (opticalPrefs.horizonLevelEnabled || (rangefinderEnabled && !camera.isFrontCamera))
            && !showDiagnosticsSheet
            && !showFilmCatalog
            && activeContactSheetRoll == nil
    }

    private var wantsLevelFeedback: Bool { opticalPrefs.horizonLevelEnabled || showSuperSnap }

    private func syncHorizonMonitorState() {
        horizonMonitor.levelFeedbackEnabled = wantsLevelFeedback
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
                    if let loaded = negativeVault.loadImage(for: latest) {
                        latestThumb = loaded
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
            .onChange(of: rangefinderEnabled && !showSuperSnap, initial: true) { _, enabled in
                let changed = camera.rangefinderEnabled != enabled
                camera.rangefinderEnabled = enabled
                if changed {
                    camera.setAdaptiveFocalStop(camera.activeFocalStop)
                }
            }
            .onChange(of: shouldRunHorizonMonitor) { _, _ in
                syncHorizonMonitorState()
            }
            .onChange(of: wantsLevelFeedback) { _, enabled in
                horizonMonitor.levelFeedbackEnabled = enabled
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
        .task {
            if ProcessInfo.processInfo.environment["PLATA_LAUNCH_SUPERSNAP"] == "1" {
                showSuperSnap = true
            } else if ProcessInfo.processInfo.environment["PLATA_LAUNCH_CONTACTSHEET"] == "1" {
                if rollStore.developedRolls.isEmpty {
                    let sample = PlataStarterPhoto.create()
                    for idx in 0..<6 {
                        _ = await rollStore.appendShot(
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
                    if rangefinderEnabled && !camera.isFrontCamera {
                        RangefinderOpticalWindow(outputRatio: effectiveFormat.ratio, fraction: camera.rangefinderFraction,
                                                horizon: horizonMonitor, ev100: camera.viewfinderEV100)
                    } else {
                        ViewfinderCornerGuides()
                    }

                    VStack {
                        HStack {
                            Spacer()
                            Menu {
                                Button(l10n.tr("单反模式")) { rangefinderEnabled = false }
                                Button(l10n.tr("旁轴模式")) { rangefinderEnabled = true }
                            } label: {
                                Text(rangefinderEnabled ? "RF" : "SLR")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.8), radius: 2)
                                    .offset(y: rangefinderEnabled && !camera.isFrontCamera ? -12 : 0)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .background(Color.black.opacity(rangefinderEnabled && !camera.isFrontCamera ? 0 : 0.42),
                                                in: RoundedRectangle(cornerRadius: 5))
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel(l10n.tr("取景模式"))
                            .accessibilityValue(l10n.tr(rangefinderEnabled ? "旁轴模式" : "单反模式"))
                        }
                        Spacer()
                    }
                    .padding(6)
                    .zIndex(13)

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
                                        if isEVVernierOpen {
                                            closeAllDrawers()
                                            return
                                        }
                                        triggerCenterFocusReset()
                                    }
                                    .exclusively(
                                        before: SpatialTapGesture(count: 1)
                                            .onEnded { value in
                                                if isEVVernierOpen {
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
                .aspectRatio(rangefinderEnabled && !camera.isFrontCamera
                    ? (isLandscapeLayout ? 4.0 / 3.0 : 3.0 / 4.0)
                    : effectiveFormat.ratio, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: rangefinderEnabled && !camera.isFrontCamera ? 24 : 8,
                                            style: rangefinderEnabled && !camera.isFrontCamera ? .circular : .continuous))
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

    private func toggleEVVernierDrawer() {
        HapticEngine.shared.keyClick()
        SoundEngine.shared.playFilterClick()
        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
            isEVVernierOpen.toggle()
        }
    }

    private func closeAllDrawers() {
        HapticEngine.shared.keyClick()
        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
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

    private nonisolated static func makeRangefinderCrop(
        _ image: UIImage, previewRatio: CGFloat, outputRatio: CGFloat, fraction: CGFloat
    ) -> UIImage? {
        let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let preview = RangefinderFraming.frame(in: size, outputRatio: previewRatio, fraction: 1)
        let frame = RangefinderFraming.frame(in: preview.size, outputRatio: outputRatio, fraction: fraction)
            .offsetBy(dx: preview.minX, dy: preview.minY)
        let width = floor(frame.width)
        let height = floor(frame.height)
        guard width >= 1, height >= 1 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            image.draw(in: CGRect(origin: CGPoint(x: -frame.minX, y: -frame.minY), size: size))
        }
    }

    private func triggerShutter() {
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
        let isRangefinderShot = rangefinderEnabled && !camera.isFrontCamera
        let expectedRangefinderZoom = camera.rangefinderLens?.zoomFactor
        guard !isRangefinderShot || expectedRangefinderZoom != nil else { return }
        let fraction = camera.rangefinderFraction
        let previewRatio: CGFloat = isLandscapeLayout ? 4.0 / 3.0 : 3.0 / 4.0
        let capture = negativeVault.beginCapture()
        let activeFocusPt = opticalFocusPoint

        Task {
            let started = CFAbsoluteTimeGetCurrent()
            guard let bundle = await camera.captureFullResolutionNegative(
                mode: captureMode, expectedRangefinderZoom: expectedRangefinderZoom
            ) else {
                showStatus(l10n.tr("底片保存失败，请重试"))
                return
            }
            let source = bundle.negativeImage
            let rawNegative: UIImage
            if isRangefinderShot {
                guard let framed = await Task.detached(priority: .userInitiated, operation: {
                    Self.makeRangefinderCrop(source, previewRatio: previewRatio,
                                             outputRatio: format.ratio, fraction: fraction)
                }).value else {
                    showStatus(l10n.tr("底片保存失败，请重试"))
                    return
                }
                rawNegative = framed
            } else {
                rawNegative = source
            }
            // Keep the live preview usable for manual recovery even if both destinations fail.
            if capture.sequence > previewSequence {
                previewSequence = capture.sequence
                latestThumb = rawNegative
                latestMiniThumb = nil
                Task {
                    let mini = await Task.detached(priority: .userInitiated) {
                        Self.makeFastMiniThumb(rawNegative, maxEdge: 220)
                    }.value
                    if previewSequence == capture.sequence && latestThumb === rawNegative { latestMiniThumb = mini }
                }
            }
            async let savedNegativeTask = negativeVault.saveNegativeAsync(
                image: rawNegative, stockId: stock.id, filter: filter, format: format, capture: capture
            )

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

            let vaultOk = await savedNegativeTask != nil
            if vaultOk { confirmCapture(capture) }
            let meta = PrintExportMetadata(stockCode: stock.code, filterCode: filter.rawValue,
                                           toningCode: stock.params.toning.rawValue, preset: .archiveFull)
            let result = await MonochromeEngine.shared.saveCameraCapture(
                printImage, metadata: meta,
                colorOriginal: keepColorOriginal ? source : nil,
                rawDNG: keepColorOriginal ? bundle.rawDNGData : nil
            )
            if !vaultOk && result.print == .saved { confirmCapture(capture) }
            let ms = Int(((CFAbsoluteTimeGetCurrent() - started) * 1000).rounded())
            LaunchDiagnosticsLogger.shared.log(category: "Capture",
                level: result.print == .saved && vaultOk && result.original != .failed ? .info : .warning,
                "Capture \(stock.code) [\(bundle.pipelineTag)] vault=\(vaultOk) print=\(result.print) original=\(result.original) in \(ms)ms")
            if result.print == .saved {
                let status: String
                if !vaultOk {
                    status = l10n.tr("成片已存相册 · 暗房底片入库失败")
                } else if result.original == .failed {
                    status = l10n.tr("成片已同步保存至相册")
                } else if let fb = bundle.fallbackReason {
                    status = "\(l10n.trf("已保存 · %@", stock.code)) (\(l10n.tr(fb)))"
                } else {
                    let suffix = bundle.usedRawPipeline ? " · \(bundle.pipelineTag)" : ""
                    status = l10n.trf("已保存 · %@", "\(stock.code)\(suffix)")
                }
                if !vaultOk || result.original == .failed || previewSequence == capture.sequence {
                    showStatus(result.original == .failed ? "\(status) · \(l10n.tr("彩色原片归档失败"))" : status)
                }
            } else if vaultOk {
                switch result.print {
                case .denied: showStatus(l10n.tr("底片已存暗房 · 请允许相册权限"))
                case .renderFailed: showStatus(l10n.tr("底片已入库，但成片渲染失败，请在暗房重冲"))
                default: showStatus(l10n.tr("底片已存暗房 · 成片未写入相册"))
                }
            } else if result.originalRetained {
                showStatus(l10n.tr("仅保留了彩色原片，黑白成片未保存"))
            } else {
                showStatus(l10n.tr("底片保存失败，请重试"))
            }
        }
    }

    private func confirmCapture(_ capture: NegativeVault.Capture) {
        rollFrameCounter = rollFrameCounter % 36 + 1
        if previewSequence == capture.sequence { triggerPrintQuickPulse() }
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

// Presentation only: this does not feed Metal, focus coordinates, or developed framing.
enum RangefinderOptics {
    static func reflectionGain(ev100: Double?) -> Double {
        guard let ev100, ev100.isFinite else { return 1 }
        return 0.5 + 0.5 * min(1, max(0, (ev100 - 3) / 5))
    }

    static func tiltUnit(_ degrees: Double) -> Double {
        degrees.isFinite ? min(1, max(-1, degrees / 8)) : 0
    }
}

private struct RangefinderOpticalWindow: View {
    let outputRatio: CGFloat
    let fraction: CGFloat
    @ObservedObject var horizon: HorizonLevelMonitor
    let ev100: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let tilt = reduceMotion || horizon.isFlatOrInactive ? 0 : RangefinderOptics.tiltUnit(horizon.rollDegrees)
        let light = RangefinderOptics.reflectionGain(ev100: ev100)
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            let frame = RangefinderFraming.frame(in: size, outputRatio: outputRatio, fraction: fraction)
            guard min(size.width, size.height) > 24, !frame.isEmpty else { return }
            let pitch = min(5.5, min(size.width, size.height) * 0.026)
            let pixel = 1 / max(1, displayScale)
            let glass = bounds.insetBy(dx: pitch * 3, dy: pitch * 3)
            let glassPath = Path(roundedRect: glass, cornerRadius: 14)
            let lensEdge = Path(roundedRect: glass.insetBy(dx: 0.75, dy: 0.75), cornerRadius: 13.25)

            var outside = Path()
            outside.addRect(bounds)
            outside.addRect(frame)
            context.fill(outside, with: .color(.black.opacity(0.22)), style: FillStyle(eoFill: true))

            var lens = context
            lens.clip(to: glassPath)
            for (x, y) in [(glass.minX, glass.minY), (glass.maxX, glass.minY),
                           (glass.minX, glass.maxY), (glass.maxX, glass.maxY)] {
                let center = CGPoint(x: x, y: y)
                lens.fill(glassPath, with: .radialGradient(
                    Gradient(stops: [.init(color: .black.opacity(0.16), location: 0),
                                     .init(color: .black.opacity(0.08), location: 0.5),
                                     .init(color: .clear, location: 1)]),
                    center: center, startRadius: 0, endRadius: min(glass.width, glass.height) * 0.48
                ))
            }
            for (edge, inner) in [(glass.minY, glass.minY + 14), (glass.maxY, glass.maxY - 14)] {
                lens.fill(glassPath, with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.27), .clear]),
                    startPoint: CGPoint(x: 0, y: edge), endPoint: CGPoint(x: 0, y: inner)
                ))
            }
            for (edge, inner) in [(glass.minX, glass.minX + 14), (glass.maxX, glass.maxX - 14)] {
                lens.fill(glassPath, with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.27), .clear]),
                    startPoint: CGPoint(x: edge, y: 0), endPoint: CGPoint(x: inner, y: 0)
                ))
            }
            lens.blendMode = .screen
            var sweep = lens
            sweep.translateBy(x: -10 * tilt, y: 4 * tilt)
            let w = glass.width, h = glass.height
            let x = glass.minX, y = glass.minY
            // Nested vector ribbons feather across the glass, not just along the diagonal.
            for (spread, alpha) in [(1.0, 0.007), (0.82, 0.012), (0.64, 0.018),
                                    (0.46, 0.017), (0.28, 0.013), (0.12, 0.008)] {
                let edge = min(15, 0.047 * h) * spread
                var ribbon = Path()
                ribbon.move(to: CGPoint(x: x - 9, y: y + 0.34 * h - edge))
                ribbon.addQuadCurve(to: CGPoint(x: x + 0.76 * w, y: y - 8 - edge * 0.5),
                                    control: CGPoint(x: x + 0.27 * w, y: y + 0.05 * h - edge))
                ribbon.addQuadCurve(to: CGPoint(x: x - 9, y: y + 0.34 * h + edge),
                                    control: CGPoint(x: x + 0.27 * w, y: y + 0.05 * h + edge))
                ribbon.closeSubpath()
                sweep.fill(ribbon, with: .linearGradient(
                    Gradient(stops: [.init(color: .clear, location: 0),
                                     .init(color: .white.opacity(alpha * light), location: 0.43),
                                     .init(color: .clear, location: 1)]),
                    startPoint: CGPoint(x: x, y: y + 0.34 * h), endPoint: CGPoint(x: x + 0.76 * w, y: y)
                ))
            }

            var coating = lens
            coating.translateBy(x: 10 * tilt, y: -5 * tilt)
            let radius = min(w, h) * 0.14
            let colors = [Color(red: 1, green: 94.0/255, blue: 158.0/255),
                          Color(red: 1, green: 179.0/255, blue: 92.0/255),
                          Color(red: 76.0/255, green: 224.0/255, blue: 179.0/255)]
            for (x, y, flip) in [(glass.minX, glass.minY, 1.0), (glass.maxX, glass.maxY, -1.0)] {
                let center = CGPoint(x: x - flip * radius * 0.20, y: y - flip * radius * 0.20)
                var arc = Path()
                arc.addArc(center: center, radius: radius * 0.82,
                           startAngle: .degrees(flip > 0 ? 6 : 186),
                           endAngle: .degrees(flip > 0 ? 88 : 268), clockwise: false)
                coating.stroke(arc, with: .linearGradient(
                    Gradient(stops: [.init(color: colors[0].opacity(0), location: 0),
                                     .init(color: colors[0].opacity(0.10 * light), location: 0.24),
                                     .init(color: colors[1].opacity(0.096 * light), location: 0.5),
                                     .init(color: colors[2].opacity(0.10 * light), location: 0.76),
                                     .init(color: colors[2].opacity(0), location: 1)]),
                    startPoint: CGPoint(x: x + flip * radius * 0.7, y: y),
                    endPoint: CGPoint(x: x, y: y + flip * radius * 0.7)
                ), style: StrokeStyle(lineWidth: max(1, radius * 0.29), lineCap: .round))
            }

            let baffle = [Color(red: 35.0/255, green: 38.0/255, blue: 43.0/255),
                          Color(red: 21.0/255, green: 24.0/255, blue: 29.0/255),
                          Color(red: 9.0/255, green: 11.0/255, blue: 14.0/255)]
            for i in 0..<3 {
                let o = bounds.insetBy(dx: CGFloat(i) * pitch, dy: CGFloat(i) * pitch)
                let inner = o.insetBy(dx: pitch, dy: pitch)
                let r = [CGFloat(24), 19, 14][i]
                var ring = Path(roundedRect: o, cornerRadius: r)
                ring.addPath(Path(roundedRect: inner, cornerRadius: [CGFloat(19), 14, 14][i]))
                context.fill(ring, with: .linearGradient(Gradient(stops: [
                    .init(color: baffle[i], location: 0),
                    .init(color: baffle[i], location: 0.24),
                    .init(color: baffle[i], location: 0.48),
                    .init(color: .black, location: 1)
                ]), startPoint: CGPoint(x: o.midX, y: o.minY), endPoint: CGPoint(x: o.midX, y: o.maxY)),
                             style: FillStyle(eoFill: true))
                context.stroke(Path(roundedRect: o.insetBy(dx: pixel / 2, dy: pixel / 2), cornerRadius: r),
                               with: .linearGradient(Gradient(stops: [
                                .init(color: .white.opacity([0.16, 0.12, 0.09][i]), location: 0),
                                .init(color: .clear, location: 0.48), .init(color: .clear, location: 1)
                               ]), startPoint: CGPoint(x: 0, y: o.minY), endPoint: CGPoint(x: 0, y: o.maxY)),
                               lineWidth: pixel)
            }
            context.stroke(lensEdge, with: .color(Color(red: 0.88, green: 0.92, blue: 0.97).opacity(0.21)), lineWidth: 1.5)

            // Projected marks taper optically rather than reading as a white vector outline.
            // Only the diffuse ghost has parallax; the projected crop itself never shifts.
            let stroke: CGFloat = 1.15
            let f = frame.insetBy(dx: stroke / 2, dy: stroke / 2)
            guard f.width > stroke, f.height > stroke else { return }
            let leg = min(23, min(f.width, f.height) * 0.20)
            let r = min(3.2, leg * 0.35)
            let silver = Color(red: 0.79, green: 0.83, blue: 0.87)
            var ghost = context
            ghost.translateBy(x: tilt * 1.5, y: -tilt * 0.5)
            for (x, y, sx, sy) in [(f.minX, f.minY, 1.0, 1.0), (f.maxX, f.minY, -1.0, 1.0),
                                    (f.minX, f.maxY, 1.0, -1.0), (f.maxX, f.maxY, -1.0, -1.0)] {
                var mark = Path()
                mark.move(to: CGPoint(x: x, y: y + sy * leg))
                mark.addLine(to: CGPoint(x: x, y: y + sy * r))
                mark.addQuadCurve(to: CGPoint(x: x + sx * r, y: y), control: CGPoint(x: x, y: y))
                mark.addLine(to: CGPoint(x: x + sx * leg, y: y))
                let begin = CGPoint(x: x, y: y)
                let end = CGPoint(x: x + sx * leg * 0.5, y: y + sy * leg * 0.5)
                ghost.stroke(mark, with: .linearGradient(Gradient(colors: [silver.opacity(0.18), .clear]),
                    startPoint: begin, endPoint: end), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                context.stroke(mark, with: .linearGradient(Gradient(stops: [
                    .init(color: silver.opacity(0.67), location: 0),
                    .init(color: silver.opacity(0.55), location: 0.40),
                    .init(color: silver.opacity(0.10), location: 0.84),
                    .init(color: silver.opacity(0), location: 1)
                ]), startPoint: begin, endPoint: end), style: StrokeStyle(lineWidth: stroke, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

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
