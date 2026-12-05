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
    @StateObject private var recipeStore = RecipeStore()
    @StateObject private var negativeVault = NegativeVault()
    @StateObject private var storeManager = StoreManager()

    @State private var activeDarkroomSession: DarkroomSessionPayload?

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
        }
    }
}
