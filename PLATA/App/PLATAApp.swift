import SwiftUI

struct DarkroomSessionPayload: Identifiable {
    let id = UUID()
    let image: UIImage
    let stock: FilmStock
    let filter: OpticalColorFilter
    let format: EaselFormat
}

@main
struct PLATAApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var recipeStore = RecipeStore()
    @StateObject private var negativeVault = NegativeVault()
    @StateObject private var storeManager = StoreManager()

    @State private var activeDarkroomSession: DarkroomSessionPayload?

    init() {
        LaunchDiagnosticsLogger.shared.startNewLaunchSession(
            metalDeviceName: MonochromeEngine.shared.device?.name
        )
        LaunchDiagnosticsLogger.shared.log(category: "App", "PLATAApp initialized")
    }

    var body: some Scene {
        WindowGroup {
            CameraScreenView { image, stock, filter, format in
                activeDarkroomSession = DarkroomSessionPayload(
                    image: image ?? PlataStarterPhoto.create(),
                    stock: stock,
                    filter: filter,
                    format: format
                )
            }
            .environmentObject(recipeStore)
            .environmentObject(negativeVault)
            .environmentObject(storeManager)
            .fullScreenCover(item: $activeDarkroomSession) { session in
                DarkroomScreenView(
                    initialImage: session.image,
                    stock: session.stock,
                    filter: session.filter,
                    format: session.format,
                    onBackToCamera: { activeDarkroomSession = nil }
                )
                .environmentObject(recipeStore)
                .environmentObject(storeManager)
            }
            .preferredColorScheme(.dark)
            .onChange(of: scenePhase) { _, newPhase in
                switch newPhase {
                case .active:
                    LaunchDiagnosticsLogger.shared.log(category: "Lifecycle", "Scene became active")
                case .inactive:
                    LaunchDiagnosticsLogger.shared.log(category: "Lifecycle", "Scene became inactive")
                case .background:
                    LaunchDiagnosticsLogger.shared.log(category: "Lifecycle", "Scene entered background")
                @unknown default:
                    break
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                LaunchDiagnosticsLogger.shared.log(category: "System", level: .warning, "Received iOS memory warning")
            }
            #if DEBUG
            .onAppear {
                if ProcessInfo.processInfo.environment["PLATA_LAUNCH_DARKROOM"] == "1", activeDarkroomSession == nil {
                    activeDarkroomSession = DarkroomSessionPayload(
                        image: PlataStarterPhoto.create(),
                        stock: recipeStore.selectedStock,
                        filter: .off,
                        format: .threeFour
                    )
                }
            }
            #endif
        }
    }
}
