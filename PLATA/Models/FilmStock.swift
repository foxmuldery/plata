import Foundation
import SwiftUI

/// Physical optical glass contrast filters placed in front of a monochrome lens.
/// Mixed in linear RGB BEFORE grayscale luminance conversion so R25 truly darkens blue skies.
enum OpticalColorFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case off = "OFF"
    case y2  = "Y2"
    case o2  = "O2"
    case r25 = "R25"
    case g11 = "G11"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .off: return "无滤镜"
        case .y2:  return "Y2 黄镜"
        case .o2:  return "O2 橙镜"
        case .r25: return "R25 红镜"
        case .g11: return "G11 绿镜"
        }
    }

    /// Normalized linear RGB channel weights (sum = 1.0)
    var channelWeights: SIMD3<Float> {
        switch self {
        case .off: return SIMD3<Float>(0.2126, 0.7152, 0.0722) // Rec.709 neutral luminance
        case .y2:  return SIMD3<Float>(0.42,   0.52,   0.06)   // Subtle sky darken, crisp street contrast
        case .o2:  return SIMD3<Float>(0.64,   0.33,   0.03)   // Sculpted clouds & bright luminous skin
        case .r25: return SIMD3<Float>(0.84,   0.15,   0.01)   // Dramatic jet-black sky, stark architectural punch
        case .g11: return SIMD3<Float>(0.18,   0.74,   0.08)   // Natural foliage separation & rich portrait skin tone
        }
    }

    var glassColor: Color {
        switch self {
        case .off: return Color(red: 0.14, green: 0.15, blue: 0.17)
        case .y2:  return Color(red: 0.88, green: 0.72, blue: 0.14)
        case .o2:  return Color(red: 0.86, green: 0.45, blue: 0.12)
        case .r25: return Color(red: 0.78, green: 0.15, blue: 0.15)
        case .g11: return Color(red: 0.16, green: 0.56, blue: 0.28)
        }
    }
}

/// Classic darkroom silver-gelatin paper toning options.
enum PaperToning: String, CaseIterable, Identifiable, Codable, Sendable {
    case silver   = "SILVER"
    case selenium = "SELENIUM"
    case warm     = "WARM"

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .silver:   return "纯银"
        case .selenium: return "硒调"
        case .warm:     return "暖调"
        }
    }

    /// Subtle shadow tint & highlight tint RGB offsets in display space
    var shadowTint: SIMD3<Float> {
        switch self {
        case .silver:   return SIMD3<Float>(0.0, 0.0, 0.0)
        case .selenium: return SIMD3<Float>(0.018, -0.008, 0.026) // Deep eggplant-cool silver blacks
        case .warm:     return SIMD3<Float>(0.022, 0.008, -0.014) // Warm chlorobromide charcoal
        }
    }

    var highlightTint: SIMD3<Float> {
        switch self {
        case .silver:   return SIMD3<Float>(0.0, 0.0, 0.0)
        case .selenium: return SIMD3<Float>(0.006, 0.002, 0.004)
        case .warm:     return SIMD3<Float>(0.028, 0.018, -0.016) // Creamy museum baryta paper base
        }
    }
}

/// Darkroom 4-blade steel easel aspect ratios & print borders.
enum EaselFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case fourThree  = "4:3"
    case threeTwo   = "3:2"
    case square     = "1:1"
    case cinemaWide = "16:9"

    var id: String { rawValue }

    var ratio: CGFloat {
        switch self {
        case .fourThree:  return 4.0 / 3.0
        case .threeTwo:   return 3.0 / 2.0
        case .square:     return 1.0
        case .cinemaWide: return 16.0 / 9.0
        }
    }

    func next() -> EaselFormat {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Precision parameters editable in the standalone mechanical darkroom
/// and savable back into the camera's film wheel as a custom default recipe.
struct DarkroomRecipeParams: Codable, Equatable, Sendable {
    /// Vernier scale: -5.0 ... +5.0
    var highlights: Float = 0.0
    var shadows: Float = 0.0
    var grade: Float = 0.0      // Contrast / multigrade paper grade (-5 soft .. +5 hard)
    var grain: Float = 0.0      // Grain intensity offset (-5 fine .. +5 heavy)
    var grainSize: Float = 1.15 // Base organic emulsion particle size
    var halationGlow: Float = 0.14
    var toning: PaperToning = .silver
    var defaultFilter: OpticalColorFilter = .off
    var addDarkroomBorder: Bool = false
}

/// Represents either one of the 6 built-in classic monochrome film stocks
/// or a user-created custom recipe saved from the standalone darkroom.
struct FilmStock: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var code: String           // Short engraving shown in the camera film window (e.g. "STREET 400")
    var displayName: String    // Subtitle / Chinese-friendly label
    var iso: Int
    var summary: String
    var isCustom: Bool
    var params: DarkroomRecipeParams

    static let builtInStocks: [FilmStock] = [
        FilmStock(
            id: "pan_50",
            code: "PAN 50",
            displayName: "极细银盐 50",
            iso: 50,
            summary: "超细微粒与丝滑灰阶，适合建筑几何与静物。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: -0.6, shadows: 0.4, grade: 0.8, grain: -3.5,
                grainSize: 0.72, halationGlow: 0.06, toning: .silver, defaultFilter: .off
            )
        ),
        FilmStock(
            id: "ortho_100",
            code: "ORTHO 100",
            displayName: "正色人像 100",
            iso: 100,
            summary: "细腻微粒与柔和中间调，保留通透肤质层次。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: -0.8, shadows: 1.0, grade: -0.4, grain: -2.0,
                grainSize: 0.88, halationGlow: 0.12, toning: .warm, defaultFilter: .g11
            )
        ),
        FilmStock(
            id: "street_400",
            code: "STREET 400",
            displayName: "经典街拍 400",
            iso: 400,
            summary: "扎实黑位与经典银盐颗粒，全天候扫街主力。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.2, shadows: -0.5, grade: 1.2, grain: 0.5,
                grainSize: 1.15, halationGlow: 0.14, toning: .silver, defaultFilter: .y2
            )
        ),
        FilmStock(
            id: "cine_250",
            code: "CINE 250",
            displayName: "电影黑白 250",
            iso: 250,
            summary: "醇厚中灰与柔和高光滚落，自带银幕故事感。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: -1.2, shadows: 0.8, grade: 0.6, grain: 0.0,
                grainSize: 1.08, halationGlow: 0.24, toning: .selenium, defaultFilter: .off
            )
        ),
        FilmStock(
            id: "noir_1600",
            code: "NOIR 1600",
            displayName: "迫冲暗光 1600",
            iso: 1600,
            summary: "硬朗高反差与显著颗粒，专为夜景与强光比打造。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 0.9, shadows: -1.8, grade: 2.6, grain: 2.6,
                grainSize: 1.48, halationGlow: 0.28, toning: .selenium, defaultFilter: .o2
            )
        ),
        FilmStock(
            id: "grit_3200",
            code: "GRIT 3200",
            displayName: "粗粒挑衅 3200",
            iso: 3200,
            summary: "极粗银粒与强烈黑白张力，街头情绪直出。",
            isCustom: false,
            params: DarkroomRecipeParams(
                highlights: 1.4, shadows: -2.6, grade: 3.8, grain: 4.2,
                grainSize: 1.92, halationGlow: 0.34, toning: .silver, defaultFilter: .r25
            )
        )
    ]
}

/// Manages built-in film stocks plus user-saved custom darkroom recipes.
@MainActor
final class RecipeStore: ObservableObject {
    @Published private(set) var stocks: [FilmStock] = []
    @Published var selectedStockId: String = "street_400"

    private let customKey = "plata_custom_recipes_v1"
    private let selectedKey = "plata_selected_stock_id_v1"

    init() {
        load()
    }

    var selectedStock: FilmStock {
        stocks.first(where: { $0.id == selectedStockId }) ?? stocks.first ?? FilmStock.builtInStocks[2]
    }

    func selectStock(_ id: String) {
        selectedStockId = id
        UserDefaults.standard.set(id, forKey: selectedKey)
    }

    func saveCustomRecipe(name: String, basedOn stock: FilmStock, params: DarkroomRecipeParams) -> FilmStock {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = trimmed.isEmpty ? "MY \(customRecipes().count + 1)" : String(trimmed.prefix(12)).uppercased()
        let newStock = FilmStock(
            id: "custom_\(UUID().uuidString.prefix(8))",
            code: code,
            displayName: trimmed.isEmpty ? "自定义配方 \(customRecipes().count + 1)" : trimmed,
            iso: stock.iso,
            summary: "保存自独立银盐暗房的个人默认配方。",
            isCustom: true,
            params: params
        )
        var customs = customRecipes()
        customs.insert(newStock, at: 0)
        persistCustomRecipes(customs)
        load()
        selectStock(newStock.id)
        return newStock
    }

    func deleteCustomRecipe(id: String) {
        let customs = customRecipes().filter { $0.id != id }
        persistCustomRecipes(customs)
        load()
        if selectedStockId == id {
            selectStock("street_400")
        }
    }

    private func customRecipes() -> [FilmStock] {
        guard let data = UserDefaults.standard.data(forKey: customKey),
              let decoded = try? JSONDecoder().decode([FilmStock].self, from: data) else {
            return []
        }
        return decoded
    }

    private func persistCustomRecipes(_ list: [FilmStock]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: customKey)
        }
    }

    private func load() {
        stocks = FilmStock.builtInStocks + customRecipes()
        if let saved = UserDefaults.standard.string(forKey: selectedKey),
           stocks.contains(where: { $0.id == saved }) {
            selectedStockId = saved
        } else {
            selectedStockId = "street_400"
        }
    }
}
