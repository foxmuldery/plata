import SwiftUI
import UIKit

@MainActor
final class OrientationController {
    static let shared = OrientationController()

    private(set) var supportedMask: UIInterfaceOrientationMask = OpticalPreferences.shared.screenOrientationMode.interfaceOrientationMask

    func apply(_ mode: ScreenOrientationMode, snapAutoToDevice: Bool = false) {
        supportedMask = mode.interfaceOrientationMask
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                var vc = window.rootViewController
                while let current = vc {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    vc = current.presentedViewController
                }
            }
            let targetMask: UIInterfaceOrientationMask?
            switch mode {
            case .portrait:
                targetMask = .portrait
            case .landscape:
                targetMask = .landscapeRight
            case .auto:
                if snapAutoToDevice {
                    // When switching back to AUTO (e.g., from LANDSCAPE lock), immediately snap to how the phone is held
                    switch UIDevice.current.orientation {
                    case .landscapeLeft:
                        targetMask = .landscapeRight
                    case .landscapeRight:
                        targetMask = .landscapeLeft
                    case .portrait:
                        targetMask = .portrait
                    default:
                        targetMask = windowScene.interfaceOrientation.isLandscape ? .portrait : nil
                    }
                } else {
                    targetMask = nil
                }
            }
            if let mask = targetMask {
                let targetPrefs = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
                windowScene.requestGeometryUpdate(targetPrefs) { error in
                    LaunchDiagnosticsLogger.shared.log(
                        category: "UI",
                        level: .warning,
                        "Orientation geometry update note: \(error.localizedDescription)"
                    )
                }
            }
        }
    }
}

final class PLATAAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated {
            OrientationController.shared.supportedMask
        }
    }
}

extension Notification.Name {
    static let ag47RouteToCameraAction = Notification.Name("com.plata.darkroom.ag47RouteToCameraAction")
}

struct DarkroomSessionPayload: Identifiable {
    let id = UUID()
    let image: UIImage
    let stock: FilmStock
    let filter: OpticalColorFilter
    let format: EaselFormat
    var openInPrintRoom: Bool = false
    var negativeID: String? = nil
    var negativeIndex: Int = 0
}

@main
struct PLATAApp: App {
    @UIApplicationDelegateAdaptor(PLATAAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var recipeStore = RecipeStore()
    @StateObject private var negativeVault = NegativeVault()
    @StateObject private var storeManager = StoreManager()

    @State private var activeDarkroomSession: DarkroomSessionPayload?
    @State private var missingNegative = false
    @State private var incomingRecipePayload: PlataRecipePayload?

    init() {
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        // Getting the engine just for its name used to synchronously load the LUT
        // and compile all four pipelines before SwiftUI could start the camera.
        LaunchDiagnosticsLogger.shared.startNewLaunchSession()
        Task.detached(priority: .userInitiated) {
            let started = CFAbsoluteTimeGetCurrent()
            let engine = MonochromeEngine.shared
            let ms = Int(((CFAbsoluteTimeGetCurrent() - started) * 1000).rounded())
            LaunchDiagnosticsLogger.shared.log(category: "Metal",
                "Engine initialized in \(ms)ms, composite=\(engine.compositePipeline != nil)")
        }
        LaunchDiagnosticsLogger.shared.log(category: "App", "PLATAApp initialized (orientation=\(OpticalPreferences.shared.screenOrientationMode.rawValue))")
        AppReviewPrompter.shared.recordActiveDay()
    }

    var body: some Scene {
        WindowGroup {
            CameraScreenView(
                isCameraFrontmost: activeDarkroomSession == nil && incomingRecipePayload == nil,
                onOpenDarkroom: { image, stock, filter, format in
                    activeDarkroomSession = DarkroomSessionPayload(
                        image: image ?? PlataStarterPhoto.create(),
                        stock: stock,
                        filter: filter,
                        format: format,
                        openInPrintRoom: false
                    )
                },
                onOpenPrintRoom: { image, stock, filter, format in
                    activeDarkroomSession = DarkroomSessionPayload(
                        image: image ?? PlataStarterPhoto.create(),
                        stock: stock,
                        filter: filter,
                        format: format,
                        openInPrintRoom: true
                    )
                }
            )
            .environmentObject(recipeStore)
            .environmentObject(negativeVault)
            .environmentObject(storeManager)
            // Lock physical camera/darkroom mechanical instrument layout to LTR even on Arabic (RTL text still renders natively via CoreText BiDi)
            .environment(\.layoutDirection, .leftToRight)
            .fullScreenCover(item: $activeDarkroomSession) { session in
                DarkroomScreenView(
                    initialImage: session.image,
                    stock: session.stock,
                    filter: session.filter,
                    format: session.format,
                    initialOpenPrintRoom: session.openInPrintRoom,
                    initialNegativeID: session.negativeID,
                    initialNegativeIndex: session.negativeIndex,
                    onBackToCamera: { activeDarkroomSession = nil }
                )
                .environmentObject(recipeStore)
                .environmentObject(negativeVault)
                .environmentObject(storeManager)
                .environment(\.layoutDirection, .leftToRight)
            }
            .sheet(item: $incomingRecipePayload) { payload in
                RecipeImportSheet(initialPayload: payload) { imported in
                    LaunchDiagnosticsLogger.shared.log(category: "Recipe", "Loaded deep-linked recipe: \(imported.code)")
                }
                .environmentObject(recipeStore)
            }
            .alert(PlataL10n.translate("底片读取失败或文件超限"), isPresented: $missingNegative) {
                Button("OK", role: .cancel) {}
            }
            .onOpenURL { url in
                if let deepLink = Ag47DeepLink.parse(url) {
                    handleDeepLink(deepLink)
                    return
                }
                if let payload = try? RecipeShareCodec.decode(from: url.absoluteString) {
                    incomingRecipePayload = payload
                    LaunchDiagnosticsLogger.shared.log(category: "Recipe", "Opened plata:// recipe link (\(payload.displayTitle))")
                }
            }
            .preferredColorScheme(.dark)
            .task(id: scenePhase) {
                if scenePhase == .active { await MonochromeEngine.shared.resumePendingOriginals() }
            }
            .onChange(of: scenePhase) { _, newPhase in
                switch newPhase {
                case .active:
                    #if DEBUG
                    if ProcessInfo.processInfo.environment["PLATA_LAUNCH_LANDSCAPE"] == "1" {
                        OrientationController.shared.apply(.landscape)
                    } else if ProcessInfo.processInfo.environment["PLATA_LAUNCH_PORTRAIT"] == "1" {
                        OrientationController.shared.apply(.portrait)
                    } else {
                        OrientationController.shared.apply(OpticalPreferences.shared.screenOrientationMode)
                    }
                    #else
                    OrientationController.shared.apply(OpticalPreferences.shared.screenOrientationMode)
                    #endif
                    if let pending = Ag47PendingActionStore.consume() {
                        handleDeepLink(pending)
                    }
                    AppReviewPrompter.shared.recordActiveDay()
                    syncEcosystemBridge(immediate: false)
                    LaunchDiagnosticsLogger.shared.log(category: "Lifecycle", "Scene became active")
                case .inactive:
                    LaunchDiagnosticsLogger.shared.log(category: "Lifecycle", "Scene became inactive")
                case .background:
                    syncEcosystemBridge(immediate: true)
                    LaunchDiagnosticsLogger.shared.log(category: "Lifecycle", "Scene entered background")
                @unknown default:
                    break
                }
            }
            .onChange(of: negativeVault.negatives) { _, _ in
                syncEcosystemBridge(immediate: false)
            }
            .onChange(of: storeManager.isDarkroomUnlocked) { _, _ in
                syncEcosystemBridge(immediate: true)
            }
            .onChange(of: storeManager.simulateFreeTierPreview) { _, _ in
                syncEcosystemBridge(immediate: true)
            }
            .onReceive(SuperSnapRollStore.shared.$activeRoll) { _ in
                syncEcosystemBridge(immediate: false)
            }
            .onReceive(CameraMemoryStore.shared.$slots) { _ in
                syncEcosystemBridge(immediate: false)
            }
            .onReceive(CameraMemoryStore.shared.$activeSlotIndex) { _ in
                syncEcosystemBridge(immediate: false)
            }
            .onReceive(PlataL10n.shared.$language) { _ in
                syncEcosystemBridge(immediate: true)
            }
            .onReceive(NotificationCenter.default.publisher(for: OpticalPreferences.orientationModeDidChangeNotification)) { _ in
                OrientationController.shared.apply(OpticalPreferences.shared.screenOrientationMode, snapAutoToDevice: true)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                MonochromeEngine.shared.flushMemoryCaches()
                LaunchDiagnosticsLogger.shared.log(category: "System", level: .warning, "Received iOS memory warning (flushed Metal texture cache)")
            }
            .task {
                if let pending = Ag47PendingActionStore.consume() {
                    handleDeepLink(pending)
                }
                syncEcosystemBridge(immediate: false)
                // Delay opt-in auto-upload check so cold start & camera preview remain zero-overhead.
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                await LaunchDiagnosticsLogger.shared.autoUploadPreviousSessionIfNeeded()
            }
            #if DEBUG
            .onAppear {
                if let langRaw = ProcessInfo.processInfo.environment["PLATA_LAUNCH_LANGUAGE"],
                   let lang = AppLanguage(rawValue: langRaw) {
                    PlataL10n.shared.language = lang
                }
                if ProcessInfo.processInfo.environment["PLATA_LAUNCH_LANDSCAPE"] == "1" {
                    OrientationController.shared.apply(.landscape)
                } else if ProcessInfo.processInfo.environment["PLATA_LAUNCH_PORTRAIT"] == "1" {
                    OrientationController.shared.apply(.portrait)
                }
                if ProcessInfo.processInfo.environment["PLATA_SEED_BATCH"] == "1", negativeVault.negatives.count < 3 {
                    let seedImg = PlataStarterPhoto.create()
                    for _ in negativeVault.negatives.count..<3 {
                        _ = negativeVault.saveNegative(image: seedImg, stockId: recipeStore.selectedStock.id, filter: .off, format: .threeFour)
                    }
                }
                if ProcessInfo.processInfo.environment["PLATA_SEED_10_DARKROOM_RECIPES"] == "1" {
                    let existingCustom = recipeStore.stocks.filter { $0.isCustom }
                    if existingCustom.count < 10 || ProcessInfo.processInfo.environment["PLATA_RESEED_DARKROOM_RECIPES"] == "1" {
                        for old in existingCustom {
                            recipeStore.deleteCustomRecipe(id: old.id)
                        }
                        let baseStreet = FilmStock.builtInStocks.first(where: { $0.id == "street_400" }) ?? FilmStock.builtInStocks[0]
                        let baseMono   = FilmStock.builtInStocks.first(where: { $0.id == "mono_m" }) ?? baseStreet
                        let baseHiCon  = FilmStock.builtInStocks.first(where: { $0.id == "hicon_400" }) ?? baseStreet
                        let baseCine   = FilmStock.builtInStocks.first(where: { $0.id == "cine_250" }) ?? baseStreet
                        let baseInfra  = FilmStock.builtInStocks.first(where: { $0.id == "infra_400" }) ?? baseStreet
                        let baseGrit   = FilmStock.builtInStocks.first(where: { $0.id == "grit_3200" }) ?? baseStreet
                        let seeds: [(String, FilmStock, OpticalColorFilter, Float, Float, Float, Float, PaperToning)] = [
                            ("TOKYO RAIN",    baseStreet, .off,  0.8, -1.6,  1.8,  0.6, .selenium),
                            ("WARM PORTRAIT", baseMono,   .o2,   1.2,  1.0, -0.6, -0.8, .warm),
                            ("SELENIUM NOIR", baseHiCon,  .r25, -0.4, -2.4,  2.5,  1.4, .selenium),
                            ("SNOW HIGH-KEY", baseInfra,  .r25,  2.2,  1.8, -1.0, -1.2, .silver),
                            ("SUBWAY 3200",   baseGrit,   .off,  0.5, -1.8,  2.0,  2.2, .silver),
                            ("KYOTO TEMPLE",  baseMono,   .y2,   0.4, -0.8,  1.0,  0.2, .warm),
                            ("HARBOR FOG",    baseCine,   .g11, -0.6,  1.4, -1.4,  0.4, .silver),
                            ("MIDNIGHT JAZZ", baseGrit,   .bm,   1.0, -2.2,  2.2,  1.8, .selenium),
                            ("SILVER MIST",   baseCine,   .off,  1.6,  0.8, -0.8, -0.5, .silver),
                            ("GALLERY ARCH",  baseStreet, .y2,   0.6, -1.2,  1.5, -0.4, .warm),
                        ]
                        for (name, base, flt, h, s, g, gr, tone) in seeds {
                            var p = base.params
                            p.highlights = h; p.shadows = s; p.grade = g; p.grain = gr; p.toning = tone; p.defaultFilter = flt
                            _ = recipeStore.saveCustomRecipe(name: name, basedOn: base, params: p)
                        }
                    }
                }
                if ProcessInfo.processInfo.environment["PLATA_LAUNCH_DARKROOM"] == "1", activeDarkroomSession == nil {
                    let darkFormat: EaselFormat = (ProcessInfo.processInfo.environment["PLATA_LAUNCH_LANDSCAPE"] == "1") ? .threeTwo : .threeFour
                    let requestedStock = ProcessInfo.processInfo.environment["PLATA_LAUNCH_STOCK_ID"].flatMap { sid in
                        recipeStore.stocks.first(where: { $0.id == sid })
                    } ?? recipeStore.selectedStock
                    let requestedFilter = ProcessInfo.processInfo.environment["PLATA_LAUNCH_FILTER_CODE"].flatMap { OpticalColorFilter(rawValue: $0) } ?? .off
                    activeDarkroomSession = DarkroomSessionPayload(
                        image: PlataStarterPhoto.create(),
                        stock: requestedStock,
                        filter: requestedFilter,
                        format: darkFormat
                    )
                }
            }
            #endif
        }
    }

    private func syncEcosystemBridge(immediate: Bool) {
        Ag47EcosystemBridge.shared.scheduleSync(
            recipeStore: recipeStore,
            negativeVault: negativeVault,
            storeManager: storeManager,
            immediate: immediate
        )
    }

    private func handleDeepLink(_ link: Ag47DeepLink) {
        LaunchDiagnosticsLogger.shared.log(category: "Ecosystem", "Handling deep link: \(link.url.absoluteString)")
        switch link {
        case .shoot, .superSnap:
            activeDarkroomSession = nil
            incomingRecipePayload = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                NotificationCenter.default.post(name: .ag47RouteToCameraAction, object: link)
            }
        case .darkroomLatest:
            openNegative(nil, printRoom: false)
        case .printRoom(let negId):
            openNegative(negId, printRoom: true)
        }
    }

    private func openNegative(_ negId: String?, printRoom: Bool) {
        incomingRecipePayload = nil
        let negatives = negativeVault.negatives
        let targetIndex: Int?
        let target: DarkroomNegative?
        if let negId {
            targetIndex = DarkroomNegativeSelection.index(of: negId, in: negatives)
            target = targetIndex.map { negatives[$0] }
        } else {
            target = negativeVault.latestNegative
            targetIndex = target == nil ? nil : 0
        }
        let image: UIImage
        if let saved = target.flatMap({ negativeVault.loadImage(for: $0) }) {
            image = saved
        } else if negId == "starter_exhibition" || (negId == nil && target == nil) {
            image = PlataStarterPhoto.create()
        } else {
            missingNegative = true
            return
        }
        let stock = target.flatMap { neg in recipeStore.stocks.first(where: { $0.id == neg.capturedStockId }) } ?? recipeStore.selectedStock
        let filter = target?.capturedFilter ?? .off
        let format = target?.capturedFormat ?? .threeFour
        activeDarkroomSession = DarkroomSessionPayload(
            image: image,
            stock: stock,
            filter: filter,
            format: format,
            openInPrintRoom: printRoom,
            negativeID: target?.id,
            negativeIndex: targetIndex ?? 0
        )
    }
}
