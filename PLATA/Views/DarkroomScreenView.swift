import Combine
import ImageIO
import PhotosUI
import StoreKit
import SwiftUI
import UniformTypeIdentifiers

/// Streams picked PhotosPicker image directly to a strictly bounded temporary file
/// (64 KB chunked copy, hard-aborts and cleans up as soon as cumulative bytes exceed 50 MB).
private struct StreamedPickedPhotoFile: Transferable {
    static let maxImportBytes = 50 * 1024 * 1024
    static let copyChunkSize = 64 * 1024

    enum ImportStreamError: Error {
        case fileTooLarge
        case emptyFile
    }

    let fileURL: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let ext = received.file.pathExtension.isEmpty ? "img" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("ag47_import_\(UUID().uuidString).\(ext)")
            let fm = FileManager.default
            if let attrs = try? fm.attributesOfItem(atPath: received.file.path),
               let declaredSize = attrs[.size] as? Int,
               declaredSize > maxImportBytes {
                throw ImportStreamError.fileTooLarge
            }
            fm.createFile(atPath: dest.path, contents: nil)
            do {
                let reader = try FileHandle(forReadingFrom: received.file)
                defer { try? reader.close() }
                let writer = try FileHandle(forWritingTo: dest)
                defer { try? writer.close() }

                var totalBytes = 0
                while true {
                    let chunk = try autoreleasepool {
                        try reader.read(upToCount: copyChunkSize) ?? Data()
                    }
                    if chunk.isEmpty { break }
                    totalBytes += chunk.count
                    if totalBytes > maxImportBytes {
                        throw ImportStreamError.fileTooLarge
                    }
                    try writer.write(contentsOf: chunk)
                }
                guard totalBytes > 0 else {
                    throw ImportStreamError.emptyFile
                }
                return StreamedPickedPhotoFile(fileURL: dest)
            } catch {
                try? fm.removeItem(at: dest)
                throw error
            }
        }
    }
}

enum DarkroomDialKey: String, CaseIterable, Identifiable {
    case highlights = "HIGHLIGHTS"
    case shadows    = "SHADOWS"
    case grade      = "GRADE"
    case grain      = "GRAIN"

    var id: String { rawValue }

    var chineseLabel: String {
        switch self {
        case .highlights: return PlataL10n.translate("高光")
        case .shadows:    return PlataL10n.translate("低光")
        case .grade:      return PlataL10n.translate("反差")
        case .grain:      return PlataL10n.translate("颗粒")
        }
    }

    var localizedHeader: String {
        switch self {
        case .highlights: return PlataL10n.translate("高光细节")
        case .shadows:    return PlataL10n.translate("暗部层次")
        case .grade:      return PlataL10n.translate("相纸反差")
        case .grain:      return PlataL10n.translate("银盐颗粒")
        }
    }
}

/// Persisted custom darkroom memory preset slot (M1 / M2 / M3).
struct DarkroomMemorySlot: Codable, Equatable, Sendable {
    var slotIndex: Int
    var stockId: String
    var stockCode: String
    var filter: OpticalColorFilter
    var params: DarkroomRecipeParams
}

@MainActor
final class DarkroomMemoryStore: ObservableObject {
    static let shared = DarkroomMemoryStore()

    @Published private(set) var slots: [Int: DarkroomMemorySlot] = [:]
    private let storageKey = "plata_darkroom_memory_slots_v1"

    private init() {
        load()
    }

    func slot(_ index: Int) -> DarkroomMemorySlot? {
        slots[index]
    }

    func save(slotIndex: Int, stock: FilmStock, filter: OpticalColorFilter, params: DarkroomRecipeParams) {
        let entry = DarkroomMemorySlot(
            slotIndex: slotIndex,
            stockId: stock.id,
            stockCode: stock.code,
            filter: filter,
            params: params
        )
        slots[slotIndex] = entry
        persist()
    }

    func clear(_ slotIndex: Int) {
        slots.removeValue(forKey: slotIndex)
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey) else {
            seedDefaultStarterSlots()
            return
        }
        guard let decoded = try? JSONDecoder().decode([DarkroomMemorySlot].self, from: data) else {
            return
        }
        slots = Dictionary(uniqueKeysWithValues: decoded.map { ($0.slotIndex, $0) })
    }

    private func seedDefaultStarterSlots() {
        let mono = FilmStock.builtInStocks.first(where: { $0.id == "mono_m" }) ?? FilmStock.builtInStocks[0]
        let street = FilmStock.builtInStocks.first(where: { $0.id == "street_400" }) ?? FilmStock.builtInStocks[min(4, FilmStock.builtInStocks.count - 1)]
        let hiCon = FilmStock.builtInStocks.first(where: { $0.id == "street_hc" }) ?? FilmStock.builtInStocks[min(1, FilmStock.builtInStocks.count - 1)]

        var r1Params = street.params
        r1Params.highlights = 0.6
        r1Params.shadows = -0.8
        r1Params.grade = 1.2
        r1Params.grain = 0.4
        r1Params.toning = .silver

        var r2Params = mono.params
        r2Params.highlights = -0.5
        r2Params.shadows = 0.8
        r2Params.grade = -0.3
        r2Params.grain = -0.3
        r2Params.toning = .selenium

        var r3Params = hiCon.params
        r3Params.highlights = 1.0
        r3Params.shadows = -1.4
        r3Params.grade = 1.8
        r3Params.grain = 0.9
        r3Params.toning = .warm

        slots = [
            1: DarkroomMemorySlot(slotIndex: 1, stockId: street.id, stockCode: street.code, filter: .off, params: r1Params),
            2: DarkroomMemorySlot(slotIndex: 2, stockId: mono.id, stockCode: mono.code, filter: .off, params: r2Params),
            3: DarkroomMemorySlot(slotIndex: 3, stockId: hiCon.id, stockCode: hiCon.code, filter: .off, params: r3Params)
        ]
        persist()
    }

    private func persist() {
        let list = slots.values.sorted { $0.slotIndex < $1.slotIndex }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}

enum DarkroomNegativeSelection {
    /// A contact sheet lives outside the negative vault. Reference the existing
    /// file for this editing session only, so page two is the actual latest shot.
    struct ContactPage {
        let file: URL
        let negative: DarkroomNegative

        init(file: URL, capturedAt: Date, stockID: String, filter: OpticalColorFilter, format: EaselFormat) {
            self.file = file
            negative = DarkroomNegative(
                id: "contact-" + file.lastPathComponent, createdAt: capturedAt, filename: file.lastPathComponent,
                capturedStockId: stockID, capturedFilter: filter, capturedFormat: format
            )
        }

        func pages(with vault: [DarkroomNegative]) -> [DarkroomNegative] { [negative] + vault }
    }

    struct Step: Equatable {
        let target: DarkroomNegative
        let direction: Int
    }

    static func index(of negativeID: String?, in negatives: [DarkroomNegative]) -> Int? {
        guard let negativeID else { return nil }
        return negatives.firstIndex { $0.id == negativeID }
    }

    static func destination(activeIndex: Int, pending: Step?, delta: Int, in negatives: [DarkroomNegative]) -> Int {
        // Accumulate rapid swipes from the last requested photo. New captures
        // can move that photo in the vault while a decode is still in flight.
        let base = index(of: pending?.target.id, in: negatives) ?? activeIndex
        return base + delta
    }
}

/// Screen B — Standalone Classical German Mechanical Silver-Halide Column Enlarger Darkroom.
/// - Top: Cylindrical column enlarger head descending from top edge, brushed steel carrier, right-side focus rod & dual diamond-knurled wheels,
///   pleated matte-black bellows, glowing luminous ring lens aperture & volumetric projection beam.
/// - Center: Cross-lapped 4-blade brushed-steel darkroom easel with protruding ruler blades, 8 slotted steel screws & millimeter ticks.
/// - Bottom: Sculpted top-lit matte-black anodized aluminum bench console with:
///   * Top machined utility bar: Film Stock cartridge selector + Optical Glass Filter cycler + 3 custom memory presets (M1 / M2 / M3)
///   * Full-width 1×4 milled mechanical selector keys (HIGHLIGHTS / SHADOWS / GRADE / GRAIN)
///   * Full-width diamond-knurled horizontal vernier slider (-5..+5)
///   * 3-position physical sliding silver toning toggle (SILVER / SELENIUM / WARM), recessed SAVE RECIPE pill, and glowing crimson-ringed silver EXPOSE plunger.
/// Three-tier portrait viewport adaptive layout metrics for Darkroom (SE / Mini / Pro / Air / Pro Max).
/// Guarantees a Photo-First stage (~2.8x–12.2x larger photo area across all iPhones) and zero easel aspect distortion.
struct DarkroomAdaptiveLayoutMetrics: Equatable {
    enum Tier: Equatable {
        case compact   // safeHeight < 710pt (iPhone SE 2/3, Display Zoom compact)
        case standard  // 710pt <= safeHeight < 795pt (iPhone mini, 13/14/15/15 Pro/16/16 Pro/17 Pro)
        case tall      // safeHeight >= 795pt (iPhone Air, 14+/15+/15 Pro Max/16+/16 Pro Max/17 Pro Max)
    }

    let tier: Tier
    let enlargerHeight: CGFloat
    let enlargerScale: CGFloat
    let bladeThickness: CGFloat
    let overhang: CGFloat
    let aspectStripHeight: CGFloat
    let deckSpacing: CGFloat
    let deckTopPad: CGFloat
    let deckBottomPad: CGFloat
    let filmButtonHeight: CGFloat
    let dialKeyHeight: CGFloat
    let sliderTrackHeight: CGFloat
    let printPlungerDiameter: CGFloat

    var frameInset: CGFloat { bladeThickness + overhang }

    static func forViewportHeight(_ safeHeight: CGFloat) -> DarkroomAdaptiveLayoutMetrics {
        if safeHeight < 710 {
            return DarkroomAdaptiveLayoutMetrics(
                tier: .compact,
                enlargerHeight: 46,
                enlargerScale: 0.44,
                bladeThickness: 8.0,
                overhang: 4.0,
                aspectStripHeight: 26,
                deckSpacing: 6,
                deckTopPad: 5,
                deckBottomPad: 4,
                filmButtonHeight: 32,
                dialKeyHeight: 36,
                sliderTrackHeight: 30,
                printPlungerDiameter: 52
            )
        } else if safeHeight < 795 {
            return DarkroomAdaptiveLayoutMetrics(
                tier: .standard,
                enlargerHeight: 52,
                enlargerScale: 0.50,
                bladeThickness: 9.0,
                overhang: 4.5,
                aspectStripHeight: 28,
                deckSpacing: 7,
                deckTopPad: 6,
                deckBottomPad: 4,
                filmButtonHeight: 34,
                dialKeyHeight: 38,
                sliderTrackHeight: 32,
                printPlungerDiameter: 56
            )
        } else {
            return DarkroomAdaptiveLayoutMetrics(
                tier: .tall,
                enlargerHeight: 58,
                enlargerScale: 0.56,
                bladeThickness: 9.5,
                overhang: 5.0,
                aspectStripHeight: 30,
                deckSpacing: 7,
                deckTopPad: 7,
                deckBottomPad: 5,
                filmButtonHeight: 36,
                dialKeyHeight: 40,
                sliderTrackHeight: 34,
                printPlungerDiameter: 58
            )
        }
    }

    /// Computes exact inner photograph dimensions matching `formatRatio` (zero frame-inset aspect distortion)
    /// and returns both the inner photo size and the outer steel easel size wrapped around it.
    static func computeEaselPhotoSize(
        stageSize: CGSize,
        formatRatio: CGFloat,
        frameInset: CGFloat
    ) -> (photo: CGSize, outer: CGSize) {
        let safeRatio = max(0.1, formatRatio)
        let insetTotal = max(0, frameInset) * 2
        let availW = max(60, stageSize.width - 10 - insetTotal)
        let availH = max(60, stageSize.height - 4 - insetTotal)
        let photoW = min(availW, availH * safeRatio)
        let photoH = photoW / safeRatio
        return (
            photo: CGSize(width: photoW, height: photoH),
            outer: CGSize(width: photoW + insetTotal, height: photoH + insetTotal)
        )
    }
}

struct DarkroomScreenView: View {
    private enum RecipeCardPreviewAccess: Equatable {
        case saveCustomRecipe
        case exportCard

        @MainActor func isAllowed(by storeManager: StoreManager) -> Bool {
            switch self {
            case .saveCustomRecipe: return storeManager.canSaveCustomRecipe
            case .exportCard: return storeManager.canExportRecipeCard
            }
        }

        var paywallContext: Ag47PaywallContext {
            switch self {
            case .saveCustomRecipe: return .customRecipe
            case .exportCard: return .recipeCard
            }
        }
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var recipeStore: RecipeStore
    @EnvironmentObject private var storeManager: StoreManager
    @EnvironmentObject private var negativeVault: NegativeVault
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared
    @ObservedObject private var memoryStore = DarkroomMemoryStore.shared

    @State var sourceImage: UIImage
    @State private var sourceID = UUID()
    @State var baseStock: FilmStock
    @State var filter: OpticalColorFilter
    @State var format: EaselFormat
    @State private var params: DarkroomRecipeParams
    @State private var activeNegativeIndex: Int = 0
    @State private var activeNegativeID: String? = nil
    @State private var contactPage: DarkroomNegativeSelection.ContactPage?

    private var browsableNegatives: [DarkroomNegative] {
        contactPage?.pages(with: negativeVault.negatives) ?? negativeVault.negatives
    }

    private var pageCount: Int { negativeVault.negatives.count + (contactPage == nil ? 0 : 1) }

    private func pageURL(for negative: DarkroomNegative) -> URL {
        if let contactPage, negative.id == contactPage.negative.id { return contactPage.file }
        return negativeVault.imageFileURL(for: negative)
    }

    @State private var navigationCache = NegativeNavigationCache()
    @State private var previewTextures = SourceTextureCache()

    @Environment(\.scenePhase) private var scenePhase
    @State private var navigationDirection = 1
    @State private var pendingStep: DarkroomNegativeSelection.Step?

    private var nextPreview: NegativeNavigationCache.Request? {
        guard scenePhase == .active, pendingStep == nil else { return nil }
        let entries = browsableNegatives
        let current = activeNegativeIndex
        let next = current + navigationDirection
        let index = entries.indices.contains(next) ? next : current - navigationDirection
        guard entries.indices.contains(index) else { return nil }
        let tier = opticalPrefs.effectivePerformanceTier
        let allowTexture = tier != .classic && DevicePerformanceTier.detectedHardwareTier != .classic
            && NegativeNavigationCache.canPrepareTexture
        return .init(file: pageURL(for: entries[index]),
                     previewEdge: allowTexture ? tier.darkroomPreviewMaxEdge : nil)
    }
    @State private var negativeRevision: Int = 0

    @State private var activeKey: DarkroomDialKey = .shadows
    @State private var activeMemorySlot: Int? = nil
    @State private var activeToningCardId: String? = nil
    @State private var assigningQuickSlot: Int? = nil
    private struct ToningDragSession: Equatable {
        let cardId: String
        let globalLocation: CGPoint?
    }
    @GestureState private var activeToningDrag: ToningDragSession? = nil

    private var draggingToningCard: FilmStock? {
        guard let id = activeToningDrag?.cardId else { return nil }
        return recipeStore.stocks.first(where: { $0.id == id })
    }

    private var dragToningPoint: CGPoint {
        guard let g = activeToningDrag?.globalLocation else { return .zero }
        return CGPoint(x: g.x - toningSheetRootFrame.minX, y: g.y - toningSheetRootFrame.minY)
    }

    private var hoveredQuickSlot: Int? {
        guard let g = activeToningDrag?.globalLocation else { return nil }
        return (1...3).first { slot in
            guard let rect = quickSlotFrames[slot] else { return false }
            return rect.insetBy(dx: -6, dy: -18).contains(g)
        }
    }
    @State private var toningSheetRootFrame: CGRect = .zero
    @State private var quickSlotFrames: [Int: CGRect] = [:]
    @State private var renamingToningCardId: String? = nil
    @State private var renameToningCardInput: String = ""
    @State private var inspectingMemorySlot: Int? = nil
    @State private var showRecipeSlotsConfigurator: Bool = false
    @State private var showInlineSaveToningCard: Bool = false
    @State private var inlineToningCardName: String = ""
    @State private var showRecipeImportSheet: Bool = false
    @State private var savedFreeDarkroomSnapshot: (stock: FilmStock, filter: OpticalColorFilter, params: DarkroomRecipeParams)? = nil
    @State private var savedLookBeforePure: (stock: FilmStock, filter: OpticalColorFilter, params: DarkroomRecipeParams)? = nil
    @State private var negativeGrainSeed: Float = Float.random(in: 1.0...999.0)
    @State private var zoom: Float = 1.0
    @State private var pinchStartZoom: Float?
    @State private var pan: SIMD2<Float> = .zero
    @State private var dragStartPan: SIMD2<Float>?
    @State private var isDraggingEasel: Bool = false
    @State private var rawHoldTask: Task<Void, Never>? = nil
    @State private var bypassRaw: Bool = false

    @State private var isPrintRoomActive: Bool = false
    @State private var enteredPrintRoomFromDarkroom: Bool = false
    @State private var catalogInitialFocus: CatalogInitialFocus = .film
    @State private var toningDragStartX: CGFloat? = nil
    @State private var toningLiveDragX: CGFloat? = nil
    @State private var isExposing: Bool = false
    @State private var isPreparingShare: Bool = false
    @State private var lastShareExportSignature: String? = nil
    @State private var shareFailure: FeedbackFailure?
    @State private var lastShareSavedToGallery: Bool = false
    @State private var exportPreset: PrintExportPreset = .social1440
    @State private var cropTransform: PrintCropTransform = PrintCropTransform()
    @State private var enlargerLampFlare: Double = 0.28
    @State private var developingVeilOpacity: Double = 0.0
    @State private var pendingRecipeCard: String?
    @State private var savedRecipeCard: String?
    @State private var printExportCache = PrintExportIdempotencyCache<UIImage>()
    @State private var printSavedBanner: String? = nil
    @State private var showFilmInfoOnPrint: Bool = true
    @State private var showSwatchesOnPrint: Bool = true
    @State private var showBrandOnPrint: Bool = true
    @State private var artistExhibitionNote: String = ""
    @State private var showArtistNoteOnPrint: Bool = false
    @State private var statusBanner: String?
    @State private var statusBannerTone: PrintBannerTone = .info
    @State private var statusTask: Task<Void, Never>?

    @State private var pickerItem: PhotosPickerItem?
    @State private var importTask: Task<Void, Never>? = nil
    @State private var importGeneration: UInt64 = 0
    @State private var feedbackFailure: FeedbackFailure?
    @State private var showFilmCatalog: Bool = false
    @State private var showInlineFilmStrip: Bool = false
    @State private var showRecipeShareSheet: Bool = false
    @State private var recipeCardPreviewImage: UIImage?
    @State private var previewRequest: RecipeCardPreviewAccess?
    @State private var paywallContext: Ag47PaywallContext? = nil

    let onBackToCamera: () -> Void

    init(
        initialImage: UIImage,
        stock: FilmStock,
        filter: OpticalColorFilter,
        format: EaselFormat,
        initialOpenPrintRoom: Bool = false,
        initialNegativeID: String? = nil,
        initialNegativeIndex: Int = 0,
        initialContactPage: DarkroomNegativeSelection.ContactPage? = nil,
        onBackToCamera: @escaping () -> Void
    ) {
        var cleanParams = stock.params
        cleanParams.chemistryMode = .standard
        let prefs = OpticalPreferences.shared
        if let savedMat = prefs.printMatStyle {
            cleanParams.matStyle = savedMat
            cleanParams.addDarkroomBorder = (savedMat != .fullBleed)
        }
        var openPrint = initialOpenPrintRoom
        #if DEBUG
        if ProcessInfo.processInfo.environment["PLATA_LAUNCH_PRINTROOM"] == "1" {
            openPrint = true
        }
        if ProcessInfo.processInfo.environment["PLATA_LAUNCH_MAT"] == "museum" {
            cleanParams.matStyle = .museumMat
            cleanParams.addDarkroomBorder = true
        } else if ProcessInfo.processInfo.environment["PLATA_LAUNCH_MAT"] == "instant" {
            cleanParams.matStyle = .instantPlate
            cleanParams.addDarkroomBorder = true
        }
        #endif
        _sourceImage = State(initialValue: initialImage)
        _baseStock = State(initialValue: stock)
        _filter = State(initialValue: filter)
        _format = State(initialValue: format.orientedForDimensions(width: initialImage.size.width, height: initialImage.size.height))
        _params = State(initialValue: cleanParams)
        _exportPreset = State(initialValue: prefs.printExportPreset)
        _showFilmInfoOnPrint = State(initialValue: prefs.printShowFilmInfo)
        _showSwatchesOnPrint = State(initialValue: prefs.printShowSwatches)
        _showBrandOnPrint = State(initialValue: prefs.printShowBrandStamp)
        _artistExhibitionNote = State(initialValue: prefs.printArtistNote)
        _showArtistNoteOnPrint = State(initialValue: prefs.printShowArtistNote)
        _contactPage = State(initialValue: initialContactPage)
        _activeNegativeID = State(initialValue: initialContactPage?.negative.id ?? initialNegativeID)
        _activeNegativeIndex = State(initialValue: max(0, initialNegativeIndex))
        _isPrintRoomActive = State(initialValue: openPrint)
        #if DEBUG
        if ProcessInfo.processInfo.environment["PLATA_DARKROOM_INLINE_STRIP"] == "1" {
            _showInlineFilmStrip = State(initialValue: true)
        }
        if ProcessInfo.processInfo.environment["PLATA_DARKROOM_OPEN_CATALOG"] == "1" {
            _showFilmCatalog = State(initialValue: true)
        }
        if ProcessInfo.processInfo.environment["PLATA_DARKROOM_OPEN_RECIPE_BOX"] == "1" {
            _showRecipeSlotsConfigurator = State(initialValue: true)
        }
        #endif
        self.onBackToCamera = onBackToCamera
    }

    var body: some View {
        GeometryReader { rootGeo in
            let isLandscape = rootGeo.size.width > rootGeo.size.height

            Group {
                if isPrintRoomActive {
                    PrintRoomScreenView(
                        sourceImage: sourceImage,
                        previewTextures: previewTextures,
                        baseStock: baseStock,
                        filter: filter,
                        format: format,
                        params: $params,
                        exportPreset: $exportPreset,
                        cropTransform: $cropTransform,
                        showFilmInfo: $showFilmInfoOnPrint,
                        showTonalSwatches: $showSwatchesOnPrint,
                        showBrandStamp: $showBrandOnPrint,
                        artistNote: $artistExhibitionNote,
                        showArtistNote: $showArtistNoteOnPrint,
                        zoom: zoom,
                        pan: pan,
                        negativeGrainSeed: negativeGrainSeed,
                        isExposing: isExposing,
                        isPreparingShare: isPreparingShare,
                        developingVeilOpacity: developingVeilOpacity,
                        printSavedBanner: printSavedBanner ?? statusBanner,
                        printSavedBannerTone: statusBannerTone,
                        isLandscape: isLandscape,
                        negativeIndex: activeNegativeIndex,
                        negativeCount: pageCount,
                        negativeRevision: negativeRevision,
                        isCurrentNegativeStarred: isCurrentNegativeStarred,
                        canToggleStarNegative: canDeleteCurrentNegative,
                        canDeleteNegative: canDeleteCurrentNegative,
                        activeNegativeID: activeNegativeID,
                        isBusyLoadingNegative: pendingStep != nil || importTask != nil,
                        pickerItem: $pickerItem,
                        onStepNegative: { delta in stepNegative(delta: delta) },
                        onToggleStarNegative: { toggleCurrentNegativeStar() },
                        onDeleteCurrentNegative: { targetID in deleteCurrentNegative(expectedID: targetID) },
                        onBackToDarkroom: {
                            HapticEngine.shared.keyClick()
                            SoundEngine.shared.playFilterClick()
                            if cropTransform.aspect == .original &&
                                cropTransform.normalizedQuarterTurns == 0 &&
                                !cropTransform.isFlippedHorizontal &&
                                abs(cropTransform.straightenDegrees) < 0.05 {
                                let nextZoom = max(1.0, min(3.0, cropTransform.cropZoom))
                                let bounds = EaselPanGeometry.compute(
                                    imageAspect: sourceImageAspect,
                                    viewAspect: Float(format.ratio),
                                    zoom: nextZoom
                                )
                                zoom = nextZoom
                                pan = bounds.fromPrintCropPan(
                                    cropPanX: cropTransform.cropPanX,
                                    cropPanY: cropTransform.cropPanY,
                                    zoom: nextZoom
                                )
                            }
                            enteredPrintRoomFromDarkroom = false
                            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                isPrintRoomActive = false
                            }
                        },
                        onBackToCamera: onBackToCamera,
                        onExposePrint: { oriented in
                            Task { _ = await performUnifiedPrintExport(trigger: .exposeSave, oriented: oriented) }
                        },
                        onRenderForShare: { await performUnifiedPrintExport(trigger: .share, oriented: $0) },
                        onShareSheetDismissed: { completed in
                            if let issue = shareFailure {
                                feedbackFailure = issue
                                shareFailure = nil
                            }
                            guard let sig = lastShareExportSignature else { return }
                            let savedToGallery = lastShareSavedToGallery
                            lastShareExportSignature = nil
                            lastShareSavedToGallery = false
                            guard completed || savedToGallery else { return }
                            AppReviewPrompter.shared.recordPrintExportedAndMaybePrompt(
                                dedupToken: "print-\(sig)"
                            ) {
                                isExposing || isPreparingShare || showRecipeShareSheet || showRecipeImportSheet || paywallContext != nil || showFilmCatalog || showRecipeSlotsConfigurator || pendingStep != nil || importTask != nil
                            }
                        },
                        onRequirePro: { ctx in paywallContext = ctx },
                        onSwitchToFreeEmulsion: {
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playFilmLoad()
                            let savedMat = params.effectiveMatStyle
                            let savedBorder = params.addDarkroomBorder
                            if let freeStock = recipeStore.stocks.first(where: { $0.id == "street_400" })
                                ?? recipeStore.stocks.first(where: { storeManager.isStockUnlocked($0.id) }) {
                                baseStock = freeStock
                                var nextParams = freeStock.params
                                nextParams.matStyle = savedMat
                                nextParams.addDarkroomBorder = savedBorder
                                params = nextParams
                            }
                            if !storeManager.isFilterUnlocked(filter) {
                                filter = .off
                            }
                            activeMemorySlot = nil
                            activeToningCardId = nil
                            if baseStock.id == "street_400" && filter == .off {
                                showStatus(l10n.tr("已切换至免费胶卷 STREET 400 · 无滤镜"))
                            } else {
                                showStatus(l10n.trf("已换卷重洗 · %@", "\(baseStock.code) · \(filter == .off ? "UV" : filter.rawValue)"))
                            }
                        }
                    )
                    .environmentObject(storeManager)
                    .transition(.opacity)
                } else if isLandscape {
                    landscapeDarkroomBody(totalWidth: rootGeo.size.width, totalHeight: rootGeo.size.height)
                } else {
                    let metrics = DarkroomAdaptiveLayoutMetrics.forViewportHeight(rootGeo.size.height)
                    VStack(spacing: 0) {
                        // Top section: Quiet frameless corner controls (Dynamic Island acts as the enlarger lamp!)
                        compactDarkroomTopBar

                        // Middle section: Photo-First Cross-lapped 4-blade brushed-steel darkroom easel
                        fourBladeSteelEaselSection(metrics: metrics)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        // Bottom section: Sculpted top-lit matte-black anodized aluminum darkroom bench console
                        mechanicalControlDeck(isLandscape: false, metrics: metrics)
                    }
                    .background(alignment: .top) {
                        DynamicIslandLampOverlay(
                            mode: .darkroom(toning: params.toning),
                            topSafeArea: rootGeo.safeAreaInsets.top
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // APCA zero-hue deep charcoal (#111111) prevents astigmatism halation & simultaneous-contrast shadow crush
            .background(Color(white: 0.067).ignoresSafeArea())
            .overlay {
                if !isPrintRoomActive, let slotIdx = inspectingMemorySlot {
                    memorySlotModalOverlay(slotIdx: slotIdx)
                }
            }
            .iosEdgeSwipeBack(isEnabled: inspectingMemorySlot == nil) {
                if isPrintRoomActive && enteredPrintRoomFromDarkroom {
                    if cropTransform.aspect == .original &&
                        cropTransform.normalizedQuarterTurns == 0 &&
                        !cropTransform.isFlippedHorizontal &&
                        abs(cropTransform.straightenDegrees) < 0.05 {
                        let nextZoom = max(1.0, min(3.0, cropTransform.cropZoom))
                        let bounds = EaselPanGeometry.compute(
                            imageAspect: sourceImageAspect,
                            viewAspect: Float(format.ratio),
                            zoom: nextZoom
                        )
                        zoom = nextZoom
                        pan = bounds.fromPrintCropPan(
                            cropPanX: cropTransform.cropPanX,
                            cropPanY: cropTransform.cropPanY,
                            zoom: nextZoom
                        )
                    }
                    enteredPrintRoomFromDarkroom = false
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        isPrintRoomActive = false
                    }
                } else {
                    onBackToCamera()
                }
            }
        }
        .feedbackOnFailure($feedbackFailure)
        .onAppear {
            synchronizeActiveNegativeSelection()
            AppReviewPrompter.shared.maybePromptAfterCameraCapturesIfIdle {
                isExposing || isPreparingShare || showRecipeShareSheet || showRecipeImportSheet || paywallContext != nil || showFilmCatalog || showRecipeSlotsConfigurator || pendingStep != nil || importTask != nil
            }
        }
        .onChange(of: negativeVault.negatives) { _, _ in
            synchronizeActiveNegativeSelection()
        }
        .onChange(of: exportPreset) { _, next in
            if opticalPrefs.printExportPreset != next {
                opticalPrefs.printExportPreset = next
            }
        }
        .onChange(of: showFilmInfoOnPrint) { _, next in
            if opticalPrefs.printShowFilmInfo != next {
                opticalPrefs.printShowFilmInfo = next
            }
        }
        .onChange(of: showSwatchesOnPrint) { _, next in
            if opticalPrefs.printShowSwatches != next {
                opticalPrefs.printShowSwatches = next
            }
        }
        .onChange(of: showBrandOnPrint) { _, next in
            if opticalPrefs.printShowBrandStamp != next {
                opticalPrefs.printShowBrandStamp = next
            }
        }
        .onChange(of: artistExhibitionNote) { _, next in
            if next.count > 42 {
                artistExhibitionNote = String(next.prefix(42))
                return
            }
            if opticalPrefs.printArtistNote != next {
                opticalPrefs.printArtistNote = next
            }
            if !next.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !showArtistNoteOnPrint {
                showArtistNoteOnPrint = true
            }
        }
        .onChange(of: showArtistNoteOnPrint) { _, next in
            if opticalPrefs.printShowArtistNote != next {
                opticalPrefs.printShowArtistNote = next
            }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            if isExposing || isPreparingShare {
                pickerItem = nil
                return
            }
            pendingStep = nil
            importTask?.cancel()
            importGeneration &+= 1
            let capturedGeneration = importGeneration
            importTask = Task {
                defer {
                    if importGeneration == capturedGeneration {
                        pickerItem = nil
                        importTask = nil
                    }
                }
                guard let streamed = try? await item.loadTransferable(type: StreamedPickedPhotoFile.self) else {
                    await MainActor.run {
                        if !Task.isCancelled, self.importGeneration == capturedGeneration {
                            showStatus(l10n.tr("底片读取失败或文件超限"))
                        }
                    }
                    return
                }
                let tempURL = streamed.fileURL
                if Task.isCancelled {
                    try? FileManager.default.removeItem(at: tempURL)
                    return
                }
                let decoded: UIImage? = await Task.detached(priority: .userInitiated) {
                    defer { try? FileManager.default.removeItem(at: tempURL) }
                    return autoreleasepool {
                        // Enforce 50 MB file cap + 4096px bounded ImageIO thumbnail decode (NO unbounded UIImage(data:) fallback)
                        let fileSize = (try? tempURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                        guard fileSize > 0, fileSize <= 50 * 1024 * 1024 else { return nil }
                        guard let src = CGImageSourceCreateWithURL(tempURL as CFURL, nil) else { return nil }
                        let opts: [CFString: Any] = [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceCreateThumbnailWithTransform: true,
                            kCGImageSourceShouldCacheImmediately: true,
                            kCGImageSourceThumbnailMaxPixelSize: 4096
                        ]
                        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
                            return nil
                        }
                        return UIImage(cgImage: cg, scale: 1.0, orientation: .up)
                    }
                }.value
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard self.importGeneration == capturedGeneration else { return }
                    guard let img = decoded else {
                        showStatus(l10n.tr("底片读取失败或文件超限"))
                        return
                    }
                    let importedFormat = EaselFormat.closestToDimensions(width: img.size.width, height: img.size.height)
                    sourceID = UUID()
                    sourceImage = img
                    format = importedFormat
                    negativeGrainSeed = Float.random(in: 1.0...999.0)
                    negativeRevision &+= 1
                    contactPage = nil
                    activeNegativeID = nil
                    activeNegativeIndex = 0
                    zoom = 1.0
                    pan = .zero
                    cropTransform = PrintCropTransform()
                    printExportCache.invalidate()
                    printSavedBanner = nil
                    HapticEngine.shared.filmLoadConfirm()
                    SoundEngine.shared.playFilmLoad()
                    LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Imported external negative into darkroom (\(Int(img.size.width))x\(Int(img.size.height)), format=\(importedFormat.rawValue))")
                    showStatus(l10n.tr("已载入新底片"))
                    let snapStockId = baseStock.id
                    let snapFilter = filter
                    let snapFormat = importedFormat
                    Task {
                        let saved = await negativeVault.saveNegativeAsync(
                            image: img,
                            stockId: snapStockId,
                            filter: snapFilter,
                            format: snapFormat
                        )
                        if importGeneration == capturedGeneration, sourceImage === img {
                            if let saved {
                                activeNegativeID = saved.id
                                synchronizeActiveNegativeSelection()
                            } else {
                                showStatus(l10n.tr("底片保存失败，请重试"))
                            }
                        }
                    }
                }
            }
        }
        .task(id: nextPreview, priority: .utility) { [nextPreview] in
            await navigationCache.warm(nextPreview)
        }
        .task(id: pendingStep, priority: .userInitiated) { [pendingStep] in
            if let pendingStep { await loadStep(pendingStep) }
        }
        .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification)
            .merge(with: NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange))) { _ in
            if !NegativeNavigationCache.canPrepareTexture { navigationCache.clear() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            navigationCache.clear()
            previewTextures.clear()
        }
        .onDisappear {
            pendingStep = nil
            statusTask?.cancel()
            statusBanner = nil
            navigationCache.clear()
            previewTextures.clear()
            AppReviewPrompter.shared.cancelPendingPrompt()
            previewRequest = nil
            importTask?.cancel()
            importTask = nil
        }
        .task(id: previewRequest) { [previewRequest] in
            if let previewRequest { await prepareRecipeCard(for: previewRequest) }
        }
        .sheet(isPresented: $showRecipeShareSheet) {
            RecipeShareSheet(
                baseStock: baseStock,
                activeFilter: filter,
                params: params,
                previewPrint: recipeCardPreviewImage,
                onRecipeSaved: { created in
                    activeToningCardId = created.id
                    LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Saved custom darkroom toning card: \(created.code)")
                    showStatus(l10n.trf("已存入暗房调色卡「%@」", created.code))
                    AppReviewPrompter.shared.recordCustomRecipeSavedAndMaybePrompt {
                        isExposing || showRecipeShareSheet || paywallContext != nil
                    }
                },
                onRequirePro: { ctx in
                    paywallContext = ctx
                }
            )
            .environmentObject(recipeStore)
            .environmentObject(storeManager)
        }
        .sheet(isPresented: $showRecipeImportSheet) {
            RecipeImportSheet(initialPayload: nil) { imported in
                applyDarkroomToningCard(imported)
            }
            .environmentObject(recipeStore)
        }
        .sheet(item: $paywallContext) { ctx in
            DarkroomPaywallSheet(context: ctx)
                .environmentObject(storeManager)
        }
        .sheet(isPresented: $showRecipeSlotsConfigurator) {
            darkroomRecipeSlotsConfiguratorSheet
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showFilmCatalog) {
            FilmCatalogSheet(
                userLatestPhoto: sourceImage,
                initialStockId: baseStock.id,
                activeFilter: filter,
                initialFocus: catalogInitialFocus,
                initialFilter: catalogInitialFocus == .filter ? (filter == .off ? .r25 : filter) : nil,
                defaultToUserPhoto: true,
                onSelectStock: { selected in
                    let keepBorder = params.addDarkroomBorder
                    let keepMat = params.effectiveMatStyle
                    baseStock = selected
                    if selected.params.defaultFilter != .off {
                        filter = selected.params.defaultFilter
                    }
                    var nextParams = selected.params
                    nextParams.chemistryMode = .standard
                    nextParams.matStyle = keepMat
                    nextParams.addDarkroomBorder = keepBorder
                    params = nextParams
                    activeMemorySlot = nil
                    activeToningCardId = nil
                    LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Switched darkroom preset to \(selected.code) (filter=\(filter.rawValue))")
                    showStatus(l10n.trf("已换卷重洗 · %@", selected.code))
                },
                onSelectFilter: { chosenFilter in
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        filter = chosenFilter
                        activeMemorySlot = nil
                    }
                    LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Mounted optical filter from cabinet: \(chosenFilter.rawValue)")
                    showStatus(l10n.trf("滤色镜 · %@", chosenFilter.localizedTitle))
                }
            )
            .environmentObject(recipeStore)
            .environmentObject(storeManager)
        }
    }

    // MARK: - Bespoke Landscape Silver-Gelatin Darkroom Workbench (Left Huge Easel | Right Anodized Bench)

    private func landscapeDarkroomBody(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
        let rightConsoleWidth = min(max(totalWidth * 0.49, 368), 400)
        let metrics = DarkroomAdaptiveLayoutMetrics.forViewportHeight(820)
        return HStack(spacing: 0) {
            // Left Stage: Compact Enlarger Lamp Halo Header + Huge 4-Blade Steel Easel + Single-Line Format/D&B Strip
            VStack(spacing: 0) {
                landscapeCompactEnlargerHeader

                fourBladeSteelEaselSection(metrics: metrics)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right Stage: Sculpted Anodized Aluminum Mechanical Bench Console (vertical-centered, edge-to-edge aluminum bleed)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    mechanicalControlDeck(isLandscape: true, metrics: metrics)
                        .frame(maxWidth: .infinity)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: totalHeight)
            }
            .frame(width: rightConsoleWidth)
            .frame(maxHeight: .infinity)
            .background(
                AnodizedDeckBackground(topHairline: false)
                    .ignoresSafeArea(edges: [.trailing, .top, .bottom])
            )
            .overlay(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.14)).frame(width: 0.8)
            }
        }
    }

    private var landscapeCompactEnlargerHeader: some View {
        HStack {
            Button {
                HapticEngine.shared.keyClick()
                SoundEngine.shared.playFilterClick()
                onBackToCamera()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(l10n.t(.cameraBack))
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                .frame(minWidth: 52, minHeight: 36, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            // Compact machined enlarger aperture & glowing warm-white ring
            HStack(spacing: 8) {
                Capsule()
                    .stroke(
                        Color(red: 252.0 / 255.0, green: 248.0 / 255.0, blue: 238.0 / 255.0),
                        lineWidth: isExposing ? 2.6 : 1.8
                    )
                    .frame(width: 48, height: 7)
                    .shadow(color: Color.white.opacity(isExposing ? 0.95 : 0.55), radius: isExposing ? 9 : 4)

                HStack(spacing: 4.5) {
                    CrimsonPilotDot(size: 5.5, glow: false, concave: true)
                    Text("Ag47")
                        .font(.system(size: 12.0, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(PlataColors.engravedLabel)
                    Text("· 35mm")
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PlataColors.satinSilverMid)
                }
            }

            Spacer()

            let importLabel = l10n.t(.importPhoto)
            PhotosPicker(selection: $pickerItem, matching: .images) {
                HStack(spacing: 4) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 11.5))
                    Text(importLabel)
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                .frame(minWidth: 52, minHeight: 36, alignment: .trailing)
                .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 36)
    }

    // MARK: - Top Sculpted Column Enlarger Head (1:1 Reference Architecture)

    private func columnEnlargerHeadSection(metrics: DarkroomAdaptiveLayoutMetrics) -> some View {
        ZStack(alignment: .top) {
            // Volumetric optical projection light cone falling softly onto the 4-blade easel (overflows downward without stealing layout height)
            TrapezoidCone()
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(enlargerLampFlare), location: 0.0),
                            .init(color: Color.white.opacity(enlargerLampFlare * 0.32), location: 0.55),
                            .init(color: Color.clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 240, height: 48)
                .offset(y: metrics.enlargerHeight - 8)
                .allowsHitTesting(false)

            // Sculpted Enlarger Lamp House + Stainless Carrier + Right-Side Dual-Wheel Focus Rod + Pleated Bellows + Glowing Halo Lens
            ZStack(alignment: .top) {
                VStack(spacing: 0) {
                    // Upper cylindrical matte-black lamp housing emerging seamlessly from top bezel
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: Color(white: 0.09), location: 0.0),
                                    .init(color: Color(white: 0.24), location: 0.30),
                                    .init(color: Color(white: 0.14), location: 0.65),
                                    .init(color: Color(white: 0.06), location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 118, height: 22)

                    // Thin machined calibration scale ring
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.26), Color(white: 0.88), Color(white: 0.58), Color(white: 0.22)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 112, height: 4.5)

                    // Thick brushed stainless-steel negative carrier collar block
                    ZStack {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: Color(white: 0.42), location: 0.0),
                                        .init(color: Color(white: 0.90), location: 0.25),
                                        .init(color: Color(white: 0.72), location: 0.58),
                                        .init(color: Color(white: 0.32), location: 1.0)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 122, height: 15)
                            .overlay {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .stroke(Color.white.opacity(0.35), lineWidth: 0.7)
                            }
                            .shadow(color: .black.opacity(0.85), radius: 3, y: 2)

                        // Recessed tiny engraved specification nameplate on right side of carrier
                        HStack {
                            Spacer()
                            Text("Ag47 · 35mm")
                                .font(.system(size: 6.8, weight: .bold))
                                .tracking(-0.25)
                                .foregroundStyle(Color.black.opacity(0.68))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1.5)
                                .background(Color.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 1.5))
                                .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.black.opacity(0.28), lineWidth: 0.5))
                                .padding(.trailing, 8)
                        }
                        .frame(width: 122)
                    }

                    // 6-fold sculpted matte-black tapered accordion bellows
                    VStack(spacing: 0.8) {
                        ForEach(0..<6, id: \.self) { idx in
                            let w = CGFloat(106 - idx * 3)
                            ZStack {
                                RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(white: 0.06), Color(white: 0.20), Color(white: 0.08), Color(white: 0.04)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: w, height: 5.0)
                                Rectangle()
                                    .fill(Color.white.opacity(0.14))
                                    .frame(width: w - 4, height: 0.6)
                                    .offset(y: -1.8)
                            }
                        }
                    }

                    // Enlarging lens housing collar + glowing warm-white ring aperture
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.08), Color(white: 0.22), Color(white: 0.10)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 108, height: 15)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(Color.white.opacity(0.16), lineWidth: 0.7)
                            )

                        // Iconic glowing luminous oval aperture ring at lens exit
                        Capsule()
                            .stroke(
                                Color(red: 252.0 / 255.0, green: 248.0 / 255.0, blue: 238.0 / 255.0),
                                lineWidth: isExposing ? 3.2 : 2.3
                            )
                            .frame(width: 92, height: 9)
                            .shadow(color: Color.white.opacity(isExposing ? 0.95 : 0.65), radius: isExposing ? 12 : 6)
                            .offset(y: 6.5)
                    }
                }

                // Right-side machined vertical chrome focusing rail + upper & lower diamond-knurled focusing knobs!
                ZStack(alignment: .top) {
                    // Vertical steel guide rod
                    Rectangle()
                        .fill(LinearGradient(colors: [Color(white: 0.35), Color(white: 0.88), Color(white: 0.32)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 4, height: 54)
                        .offset(x: 68, y: 34)

                    // Upper coarse diamond-knurled focusing wheel
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(LinearGradient(colors: [Color(white: 0.82), Color(white: 0.30)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 10, height: 7)
                        DiamondKnurledRoller(scrollOffset: CGFloat(zoom * 22))
                            .frame(width: 16, height: 22)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.32), lineWidth: 0.7))
                            .shadow(color: .black.opacity(0.8), radius: 3, y: 2)
                    }
                    .offset(x: 72, y: 26)

                    // Lower fine diamond-knurled focusing wheel
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(LinearGradient(colors: [Color(white: 0.82), Color(white: 0.30)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 12, height: 5)
                        DiamondKnurledRoller(scrollOffset: CGFloat(zoom * 36))
                            .frame(width: 13, height: 14)
                            .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 2.5).stroke(Color.white.opacity(0.30), lineWidth: 0.6))
                            .shadow(color: .black.opacity(0.8), radius: 2, y: 1.5)
                    }
                    .offset(x: 68, y: 80)
                }
            }
            .scaleEffect(metrics.enlargerScale, anchor: .top)
            .allowsHitTesting(false)

            // Quiet frameless corner actions flanking the enlarger (zero visual fight with the enlarger head)
            HStack {
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    onBackToCamera()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text(l10n.t(.cameraBack))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                    .frame(minWidth: 56, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.t(.cameraBack))

                Spacer()

                HStack(spacing: 14) {
                    // Quiet top-right Recipe Save / QR Share trigger (tucked out of bottom mechanical console)
                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        previewRequest = .saveCustomRecipe
                    } label: {
                        Image(systemName: "qrcode")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                            .frame(width: 34, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(l10n.tr("保存或分享配方"))

                    let importLabel = l10n.t(.importPhoto)
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        HStack(spacing: 4) {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 12))
                            Text(importLabel)
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                        .frame(minWidth: 52, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(l10n.t(.importPhoto))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 1)
        }
        .frame(height: metrics.enlargerHeight, alignment: .top)
    }

    // MARK: - Cross-Lapped 4-Blade Brushed-Steel Darkroom Easel with 8 Slotted Screws

    private var sourceImageAspect: Float {
        let w = max(1.0, sourceImage.size.width * sourceImage.scale)
        let h = max(1.0, sourceImage.size.height * sourceImage.scale)
        return Float(w / h)
    }

    // MARK: - Quiet Single-Row Darkroom Header (Portrait · Replaces Bulky Enlarger Head)

    private var compactDarkroomTopBar: some View {
        HStack {
            Button {
                HapticEngine.shared.keyClick()
                SoundEngine.shared.playFilterClick()
                onBackToCamera()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                    Text(l10n.t(.cameraBack))
                        .font(.system(size: 12.5, weight: .medium))
                }
                .foregroundStyle(PlataColors.engravedLabel.opacity(0.90))
                .frame(minWidth: 56, minHeight: 42, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.t(.cameraBack))

            Spacer()

            HStack(spacing: 14) {
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    previewRequest = .saveCustomRecipe
                } label: {
                    Image(systemName: "barcode")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(PlataColors.engravedLabel.opacity(0.88))
                        .frame(width: 34, height: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("保存或分享配方"))

                let importLabel = l10n.t(.importPhoto)
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 12))
                        Text(importLabel)
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(PlataColors.engravedLabel.opacity(0.90))
                    .frame(minWidth: 52, minHeight: 42, alignment: .trailing)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(importLabel)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 42)
    }

    private func fourBladeSteelEaselSection(metrics: DarkroomAdaptiveLayoutMetrics) -> some View {
        VStack(spacing: 2) {
            GeometryReader { geo in
                let bladeThickness = metrics.bladeThickness
                let overhang = metrics.overhang
                let easelDims = DarkroomAdaptiveLayoutMetrics.computeEaselPhotoSize(
                    stageSize: geo.size,
                    formatRatio: format.ratio,
                    frameInset: metrics.frameInset
                )
                ZStack {
                    ZStack {
                        // Flat 2D Metal monochrome photograph clamped directly under the 4 steel ruler blades
                        GeometryReader { photoGeo in
                            let photoSize = CGSize(
                                width: max(photoGeo.size.width, 1),
                                height: max(photoGeo.size.height, 1)
                            )
                            let viewAspect = Float(photoSize.width / photoSize.height)

                            ZStack {
                                MonochromeMetalView(
                                    sourceImage: sourceImage,
                                    frameBridge: nil,
                                    sourceCache: previewTextures,
                                    config: MonochromeRenderConfig(
                                        params: params,
                                        filter: filter,
                                        bypassRaw: bypassRaw,
                                        zoom: zoom,
                                        pan: pan,
                                        grainSeed: negativeGrainSeed,
                                        maxAutoGain: opticalPrefs.activeMaxAutoGain,
                                        useSpectralLUT: opticalPrefs.spectralEngineEnabled,
                                        showZoneMap: false,
                                        dodgeBurnPrimitives: [],
                                        showDodgeBurnMask: false
                                    )
                                )

                                // Whisper-quiet rule-of-thirds reframing grid while actively dragging or pinching
                                if isDraggingEasel && !bypassRaw {
                                    Canvas { ctx, size in
                                        var p = Path()
                                        for i in 1...2 {
                                            let x = size.width * CGFloat(i) / 3.0
                                            p.move(to: CGPoint(x: x, y: 0))
                                            p.addLine(to: CGPoint(x: x, y: size.height))
                                            let y = size.height * CGFloat(i) / 3.0
                                            p.move(to: CGPoint(x: 0, y: y))
                                            p.addLine(to: CGPoint(x: size.width, y: y))
                                        }
                                        ctx.stroke(p, with: .color(Color.white.opacity(0.36)), lineWidth: 0.7)
                                    }
                                    .allowsHitTesting(false)
                                }

                                // Silver-halide developing veil clearing smoothly after exposure
                                Color(red: 236.0 / 255.0, green: 234.0 / 255.0, blue: 228.0 / 255.0)
                                    .opacity(developingVeilOpacity)
                                    .allowsHitTesting(false)

                                if bypassRaw {
                                    Text(l10n.tr("彩色原底"))
                                        .font(.system(size: 10.5, weight: .bold))
                                        .tracking(0.8)
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Color.white.opacity(0.22), lineWidth: 0.7))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                        .padding(8)
                                        .allowsHitTesting(false)
                                } else if params.triggersOpticalBlock(with: filter) {
                                    Button {
                                        HapticEngine.shared.switchSnap()
                                        SoundEngine.shared.playFilterClick()
                                        filter = .y2
                                        activeMemorySlot = nil
                                        showStatus(l10n.tr("已切至 Y2 黄镜 · 适配正色乳剂"))
                                    } label: {
                                        HStack(spacing: 5) {
                                            Circle()
                                                .fill(Color(red: 0.96, green: 0.64, blue: 0.14))
                                                .frame(width: 5.5, height: 5.5)
                                            Text(l10n.tr("光路阻断 · 切Y2"))
                                                .font(.system(size: 9.5, weight: .bold))
                                                .foregroundStyle(Color(red: 0.98, green: 0.78, blue: 0.36))
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color(red: 0.96, green: 0.64, blue: 0.14).opacity(0.55), lineWidth: 0.8))
                                    }
                                    .buttonStyle(.plain)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                                    .padding(.bottom, 8)
                                }

                                // Precision 1:1 Grain / Reframed Reset Badge (tap to snap back to centered FIT)
                                let isReframed = abs(pan.x) > 0.008 || abs(pan.y) > 0.008
                                if (zoom > 1.05 || isReframed) && !bypassRaw {
                                    Button {
                                        HapticEngine.shared.keyClick()
                                        SoundEngine.shared.playFilterClick()
                                        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                            zoom = 1.0
                                            pan = .zero
                                        }
                                        showStatus(l10n.tr("已复位构图"))
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: zoom > 1.05 ? "scope" : "arrow.uturn.backward")
                                                .font(.system(size: 9.5, weight: .bold))
                                                .foregroundStyle(PlataColors.crimsonAccent)
                                            Text(zoom > 1.05 ? String(format: "1:1 · %.1f×", zoom) : l10n.tr("已构图 · 复位"))
                                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                                .monospacedDigit()
                                                .foregroundStyle(.white)
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(PlataColors.crimsonAccent.opacity(0.65), lineWidth: 0.8))
                                    }
                                    .buttonStyle(.plain)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                    .padding(.top, 8)
                                    .padding(.leading, 8)
                                }
                            }
                            .frame(width: photoSize.width, height: photoSize.height)
                            .contentShape(Rectangle())
                            .simultaneousGesture(
                                MagnificationGesture()
                                    .onChanged { scale in
                                        rawHoldTask?.cancel()
                                        rawHoldTask = nil
                                        if bypassRaw { bypassRaw = false }
                                        isDraggingEasel = true
                                        if pinchStartZoom == nil { pinchStartZoom = zoom }
                                        let nextZoom = max(1.0, min(3.0, (pinchStartZoom ?? 1.0) * Float(scale)))
                                        zoom = nextZoom
                                        let bounds = EaselPanGeometry.compute(
                                            imageAspect: sourceImageAspect,
                                            viewAspect: viewAspect,
                                            zoom: nextZoom
                                        )
                                        pan = bounds.clamp(pan)
                                    }
                                    .onEnded { _ in
                                        pinchStartZoom = nil
                                        if dragStartPan == nil { isDraggingEasel = false }
                                    }
                            )
                            .simultaneousGesture(
                                DragGesture(minimumDistance: 3, coordinateSpace: .global)
                                    .onChanged { value in
                                        if value.startLocation.x <= 28 &&
                                            value.translation.width > 8 &&
                                            value.translation.width > abs(value.translation.height) * 1.25 {
                                            return
                                        }
                                        rawHoldTask?.cancel()
                                        rawHoldTask = nil
                                        if bypassRaw { bypassRaw = false }
                                        let bounds = EaselPanGeometry.compute(
                                            imageAspect: sourceImageAspect,
                                            viewAspect: viewAspect,
                                            zoom: zoom
                                        )
                                        guard bounds.canPan else { return }
                                        if dragStartPan == nil {
                                            dragStartPan = pan
                                            isDraggingEasel = true
                                        }
                                        let start = dragStartPan ?? .zero
                                        let delta = bounds.dragDelta(
                                            translation: value.translation,
                                            viewportSize: photoSize,
                                            zoom: zoom
                                        )
                                        pan = bounds.clamp(start + delta)
                                    }
                                    .onEnded { value in
                                        let wasPanning = (dragStartPan != nil)
                                        dragStartPan = nil
                                        if pinchStartZoom == nil { isDraggingEasel = false }
                                        if !wasPanning && pageCount > 1 && !bypassRaw && value.startLocation.x > 28 {
                                            let bounds = EaselPanGeometry.compute(
                                                imageAspect: sourceImageAspect,
                                                viewAspect: viewAspect,
                                                zoom: zoom
                                            )
                                            if !bounds.canPan {
                                                let dx = value.translation.width
                                                let dy = value.translation.height
                                                if abs(dx) > 48 && abs(dx) > abs(dy) * 1.35 {
                                                    stepNegative(delta: dx < 0 ? 1 : -1)
                                                }
                                            }
                                        }
                                    }
                            )
                            .onTapGesture(count: 2) {
                                rawHoldTask?.cancel()
                                rawHoldTask = nil
                                bypassRaw = false
                                HapticEngine.shared.keyClick()
                                SoundEngine.shared.playFilterClick()
                                if zoom > 1.05 || abs(pan.x) > 0.001 || abs(pan.y) > 0.001 {
                                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                        zoom = 1.0
                                        pan = .zero
                                    }
                                    showStatus(l10n.tr("已复位构图 · FIT"))
                                } else {
                                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                        zoom = 2.2
                                        pan = .zero
                                    }
                                    showStatus("1:1 GRAIN · 2.2×")
                                }
                            }
                            .onLongPressGesture(minimumDuration: 0.28, maximumDistance: 8, pressing: { pressing in
                                if pressing {
                                    rawHoldTask?.cancel()
                                    rawHoldTask = Task {
                                        try? await Task.sleep(nanoseconds: 220_000_000)
                                        guard !Task.isCancelled else { return }
                                        await MainActor.run {
                                            guard !isDraggingEasel, dragStartPan == nil, pinchStartZoom == nil else { return }
                                            if !bypassRaw {
                                                HapticEngine.shared.dialTick()
                                                bypassRaw = true
                                            }
                                        }
                                    }
                                } else {
                                    rawHoldTask?.cancel()
                                    rawHoldTask = nil
                                    if bypassRaw {
                                        HapticEngine.shared.dialTick()
                                        bypassRaw = false
                                    }
                                }
                            }, perform: {})
                        }
                        .padding(bladeThickness + overhang)

                        // Cross-lapped 4-blade brushed-steel ruler frame with protruding ends & 8 slotted steel screws
                        CrossLappedSteelEaselFrame(bladeThickness: bladeThickness, overhang: overhang)
                            .allowsHitTesting(false)
                    }
                    .frame(width: easelDims.outer.width, height: easelDims.outer.height)

                    if let statusBanner {
                        Text(statusBanner)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(SculptedKeyBackground(cornerRadius: 16))
                            .overlay(Capsule().stroke(PlataColors.crimsonAccent.opacity(0.75), lineWidth: 0.9))
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(.top, 4)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Pure centered Easel Aspect Ratio strip + compact negative stepper pill when batch > 1
            HStack(spacing: pageCount > 1 ? 6 : 14) {
                ForEach(EaselFormat.allCases) { f in
                    let isOn = format == f
                    Button {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        let changed = (format != f)
                        let bounds = EaselPanGeometry.compute(
                            imageAspect: sourceImageAspect,
                            viewAspect: Float(f.ratio),
                            zoom: zoom
                        )
                        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                            format = f
                            pan = bounds.clamp(pan)
                        }
                        if changed && bounds.canPan {
                            showStatus("\(f.rawValue) · \(l10n.tr("可单指拖拽构图"))")
                        }
                    } label: {
                        Text(f.rawValue)
                            .font(.system(size: 11, weight: isOn ? .bold : .regular, design: .monospaced))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(isOn ? Color.white : PlataColors.dimEngraving)
                            .padding(.horizontal, pageCount > 1 ? 8 : 10)
                            .frame(minHeight: metrics.aspectStripHeight)
                            .background(
                                isOn
                                    ? RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.08))
                                    : nil
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                if pageCount > 1 {
                    let count = pageCount
                    let clampedIdx = min(max(activeNegativeIndex, 0), max(0, count - 1))
                    HStack(spacing: 4) {
                        Button {
                            stepNegative(delta: -1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(clampedIdx > 0 ? PlataColors.satinSilverLight : PlataColors.dimEngraving.opacity(0.35))
                                .frame(width: 24, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Text("\(clampedIdx + 1)/\(count)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(PlataColors.engravedLabel)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        Button {
                            stepNegative(delta: 1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(clampedIdx < count - 1 ? PlataColors.satinSilverLight : PlataColors.dimEngraving.opacity(0.35))
                                .frame(width: 24, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 4)
                    .background(Color.white.opacity(0.06), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 0.6))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
        }
    }

    // MARK: - Bottom Pure Mechanical Sculpted Anodized Aluminum Bench Console

    private func mechanicalControlDeck(isLandscape: Bool, metrics: DarkroomAdaptiveLayoutMetrics) -> some View {
        let hPad: CGFloat = isLandscape ? 12 : 16
        let hasAnyPinnedToningCard = (1...3).contains { recipeStore.pinnedToningCard(slot: $0) != nil }
        return VStack(spacing: isLandscape ? 10 : metrics.deckSpacing) {
            // Row 0: Unified Master Silver Preset Selector (Tap = Inline Quick Strip, Long-Press = Full Cabinet) + Optical Contrast Filter Override
            HStack(spacing: isLandscape ? 6 : 8) {
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        showInlineFilmStrip.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "film")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(showInlineFilmStrip ? PlataColors.crimsonAccent : PlataColors.satinSilverMid)
                        Text(baseStock.displayName)
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("· \(baseStock.code)")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(PlataColors.dimEngraving)
                            .lineLimit(1)
                        Spacer(minLength: 2)
                        Image(systemName: showInlineFilmStrip ? "chevron.up" : "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(showInlineFilmStrip ? .white : PlataColors.dimEngraving)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: metrics.filmButtonHeight)
                    .background(SculptedKeyBackground(cornerRadius: 9, isDepressed: showInlineFilmStrip))
                    .frame(minHeight: metrics.filmButtonHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(MachinedButtonStyle())
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.35)
                        .onEnded { _ in
                            HapticEngine.shared.longPressEngage()
                            SoundEngine.shared.playFilterClick()
                            catalogInitialFocus = .film
                            showFilmCatalog = true
                        }
                )
                .accessibilityLabel("切换银盐预设 \(baseStock.code)，轻点展开快捷胶卷条，长按进入完整陈列柜")

                // Enlarger Optical Contrast Filter Cycler (OFF / Y2 / O2 / R25 / G11 / BM / ST)
                Button {
                    let all = OpticalColorFilter.allCases
                    let idx = all.firstIndex(of: filter) ?? 0
                    let next = all[(idx + 1) % all.count]
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        filter = next
                        activeMemorySlot = nil
                    }
                    showStatus(l10n.trf("滤色镜 · %@", next.localizedTitle))
                } label: {
                    HStack(spacing: 5) {
                        OpticalGlassLensBead(filter: filter, diameter: 13)
                        Text(filter.localizedTitle)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(filter == .off ? PlataColors.engravedLabel : .white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: metrics.filmButtonHeight)
                    .background(SculptedKeyBackground(cornerRadius: 9))
                    .frame(minHeight: metrics.filmButtonHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(MachinedButtonStyle())
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.35)
                        .onEnded { _ in
                            HapticEngine.shared.longPressEngage()
                            SoundEngine.shared.playFilterClick()
                            catalogInitialFocus = .filter
                            showFilmCatalog = true
                        }
                )
                .accessibilityLabel("切换光学滤色镜，当前 \(filter.localizedTitle)")
            }
            .padding(.horizontal, hPad)
            .padding(.top, isLandscape ? 10 : metrics.deckTopPad)

            // Row 0.5 (#870): Inline Quick Film Emulsion Strip (strictly the 8 physical silver-gelatin films — zero toning cards)
            if showInlineFilmStrip {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(recipeStore.stocks.filter { !$0.isCustom }) { stock in
                            let isCurrent = stock.id == baseStock.id
                            Button {
                                HapticEngine.shared.dialTick()
                                SoundEngine.shared.playDetentTick()
                                let keepBorder = params.addDarkroomBorder
                                let keepMat = params.effectiveMatStyle
                                baseStock = stock
                                if stock.params.defaultFilter != .off {
                                    filter = stock.params.defaultFilter
                                }
                                var nextParams = stock.params
                                nextParams.chemistryMode = .standard
                                nextParams.matStyle = keepMat
                                nextParams.addDarkroomBorder = keepBorder
                                params = nextParams
                                activeMemorySlot = nil
                                activeToningCardId = nil
                                showStatus(l10n.trf("已换卷重洗 · %@", stock.code))
                            } label: {
                                HStack(spacing: 4.5) {
                                    if isCurrent {
                                        CrimsonPilotDot(size: 4.5, glow: false)
                                    }
                                    Text(stock.code)
                                        .font(.system(size: 9.8, weight: isCurrent ? .black : .semibold, design: .monospaced))
                                        .foregroundStyle(isCurrent ? .white : PlataColors.satinSilverLight)
                                        .lineLimit(1)
                                    if !storeManager.isStockUnlocked(stock.id) {
                                        Circle()
                                            .fill(Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0))
                                            .frame(width: 4.5, height: 4.5)
                                    }
                                }
                                .padding(.horizontal, 9)
                                .frame(height: 28)
                                .background(
                                    SculptedKeyBackground(cornerRadius: 7, isDepressed: isCurrent)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(isCurrent ? Color.white.opacity(0.65) : Color.white.opacity(0.10), lineWidth: isCurrent ? 0.9 : 0.6)
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        // Jump straight into full Proposal D Cabinet pre-loaded with this Darkroom photo
                        Button {
                            HapticEngine.shared.keyClick()
                            SoundEngine.shared.playFilterClick()
                            catalogInitialFocus = .film
                            showFilmCatalog = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "square.grid.2x2")
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(l10n.tr("完整柜台"))
                                    .font(.system(size: 9.8, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(PlataColors.crimsonAccent.opacity(0.88), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(Color.white.opacity(0.28), lineWidth: 0.7)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, hPad)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Row 0.75: Darkroom Quick Toning Cards Strip (auto-hidden when all 3 slots are empty to maximize preview height; bottom R key stays 1-tap accessible)
            if hasAnyPinnedToningCard {
                darkroomQuickToningStrip(hPad: hPad)
            }

            // Row 1: Full-Width 1×4 Milled Soft-Touch Selector Keys (HIGHLIGHTS / SHADOWS / GRADE / GRAIN)
            VStack(spacing: 3.5) {
                HStack(spacing: 0) {
                    ForEach(DarkroomDialKey.allCases) { key in
                        let selected = activeKey == key
                        Text(key.localizedHeader)
                            .font(.system(size: 9.0, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.white : PlataColors.dimEngraving)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 4)

                HStack(spacing: 7) {
                    ForEach(DarkroomDialKey.allCases) { key in
                        let selected = activeKey == key
                        let val = valueFor(key)
                        Button {
                            HapticEngine.shared.keyClick()
                            SoundEngine.shared.playFilterClick()
                            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                activeKey = key
                            }
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                VStack(spacing: 1.5) {
                                    Text(key.chineseLabel)
                                        .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? Color.white : PlataColors.dimEngraving)
                                    Text(String(format: "%+.1f", val))
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(selected ? Color(red: 248.0 / 255.0, green: 234.0 / 255.0, blue: 198.0 / 255.0) : PlataColors.satinSilverMid)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                .padding(.vertical, 3)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: metrics.dialKeyHeight)

                                // Subtle 5px amber modified-parameter dot (replaces noisy text badges)
                                if abs(val) > 0.05 {
                                    Circle()
                                        .fill(Color(red: 1.0, green: 0.84, blue: 0.04))
                                        .frame(width: 5, height: 5)
                                        .padding(.top, 5)
                                        .padding(.trailing, 5)
                                }
                            }
                            .background {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: selected
                                                ? [Color(white: 0.08), Color(white: 0.14)]
                                                : [Color(white: 0.22), Color(white: 0.11)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(
                                        selected
                                            ? Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0).opacity(0.92)
                                            : Color.white.opacity(0.14),
                                        lineWidth: selected ? 1.5 : 0.75
                                    )
                            }
                            .shadow(
                                color: selected
                                    ? Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0).opacity(0.32)
                                    : Color.black.opacity(0.70),
                                radius: selected ? 6 : 3,
                                y: selected ? 0 : 2
                            )
                            .offset(y: selected ? 0.8 : 0)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(key.chineseLabel) \(key.rawValue)")
                        .accessibilityValue(String(format: "%+.1f", val))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(4)
                .cncRecessedWell(cornerRadius: 11)
            }
            .padding(.horizontal, 16)

            // Row 2: Full-Width Engraved Scale + Millimeter Sub-Ticks + Deep Track + 3D Diamond-Knurled Silver Thumb
            PrecisionVernierSlider(value: activeBinding, label: activeKey.chineseLabel, trackHeight: metrics.sliderTrackHeight)
                .padding(.horizontal, 16)

            // Row 3: 3-Position Physical Sliding Silver Toning Switch | Centered Sculpted R (R1/R2/R3) Recipe Key | Crimson-Ringed PRINT Room Trigger
            HStack(alignment: .center, spacing: 10) {
                physicalSlidingToningSwitch

                Spacer(minLength: 4)

                // Sculpted Darkroom Recipe Slot Key (short tap cycles R -> R1 -> R2 -> R3 -> R; long press opens 3-slot configurator)
                darkroomRecipeSlotKey

                Spacer(minLength: 4)

                // Sculpted Brushed-Silver Circular PRINT Plunger -> Enters Dedicated 3rd Main Screen (Print Room)
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    if cropTransform.aspect == .original &&
                        cropTransform.normalizedQuarterTurns == 0 &&
                        !cropTransform.isFlippedHorizontal &&
                        abs(cropTransform.straightenDegrees) < 0.05 {
                        let bounds = EaselPanGeometry.compute(
                            imageAspect: sourceImageAspect,
                            viewAspect: Float(format.ratio),
                            zoom: zoom
                        )
                        let mapped = bounds.toPrintCropPan(pan, zoom: zoom)
                        cropTransform.cropZoom = zoom
                        cropTransform.cropPanX = mapped.x
                        cropTransform.cropPanY = mapped.y
                    }
                    printSavedBanner = nil
                    enteredPrintRoomFromDarkroom = true
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        isPrintRoomActive = true
                    }
                } label: {
                    let dOuter = metrics.printPlungerDiameter
                    let dRim = dOuter * (62.0 / 68.0)
                    let dRed = dOuter * (50.0 / 68.0)
                    let dCore = dOuter * (43.0 / 68.0)
                    ZStack {
                        Circle()
                            .fill(Color(white: 0.04))
                            .frame(width: dOuter, height: dOuter)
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

                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.94), Color(white: 0.54), Color(white: 0.80)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: dRim, height: dRim)
                            .shadow(color: .black.opacity(0.85), radius: 4, y: 2.5)

                        Circle()
                            .stroke(
                                Color(red: 235.0 / 255.0, green: 36.0 / 255.0, blue: 44.0 / 255.0),
                                lineWidth: dOuter <= 54 ? 2.6 : 3.0
                            )
                            .frame(width: dRed, height: dRed)
                            .shadow(color: PlataColors.crimsonAccent.opacity(0.72), radius: 4)

                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.84), Color(white: 0.56), Color(white: 0.72)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: dCore, height: dCore)
                            .overlay(Circle().stroke(Color.white.opacity(0.45), lineWidth: 0.8))

                        VStack(spacing: 0.5) {
                            Text(l10n.tr("出片"))
                                .font(.system(size: dOuter <= 54 ? 10.0 : 11.0, weight: .heavy))
                            Text("PRINT")
                                .font(.system(size: dOuter <= 54 ? 5.8 : 6.2, weight: .bold, design: .monospaced))
                                .tracking(0.5)
                                .opacity(0.62)
                        }
                        .foregroundStyle(Color(white: 0.10))
                    }
                }
                .buttonStyle(MachinedShutterButtonStyle())
                .accessibilityLabel(l10n.tr("出片台"))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, isLandscape ? 12 : metrics.deckBottomPad)
        }
        .background {
            if !isLandscape {
                AnodizedDeckBackground(topHairline: true)
            }
        }
    }

    // MARK: - 3-Position Physical Sliding Brushed-Silver Mechanical Toning Switch (Tap + Direct Thumb Slide!)

    private var physicalSlidingToningSwitch: some View {
        let tones = PaperToning.allCases
        let activeIdx = tones.firstIndex(of: params.toning) ?? 0
        let trackW: CGFloat = 112
        let minThumbX: CGFloat = 3
        let stepX: CGFloat = 34
        let maxThumbX: CGFloat = minThumbX + stepX * 2 // 71
        let restingX = minThumbX + CGFloat(activeIdx) * stepX
        let currentThumbX = toningLiveDragX ?? restingX

        func commitToningIndex(_ idx: Int, animated: Bool) {
            let clamped = min(max(idx, 0), tones.count - 1)
            let target = tones[clamped]
            if params.toning != target {
                HapticEngine.shared.switchSnap()
                SoundEngine.shared.playSwitchSnap()
                if animated {
                    withAnimation(PlataMotion.resolve(PlataMotion.detentSlide, reduceMotion: reduceMotion)) {
                        params.toning = target
                        activeMemorySlot = nil
                    }
                } else {
                    params.toning = target
                    activeMemorySlot = nil
                }
            }
        }

        return VStack(spacing: 4) {
            Text(params.toning.localizedTitle)
                .font(.system(size: 10.0, weight: .bold))
                .tracking(1.2)
                .foregroundStyle(PlataColors.engravedLabel)

            // Deep milled horizontal pill trough with chunky brushed-silver sliding thumb lever (supports BOTH tap & horizontal drag!)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.clear)
                    .frame(width: trackW, height: 32)
                    .cncRecessedWell(cornerRadius: 16)

                // Subtle milled detent tick marks inside trough
                HStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { i in
                        Circle()
                            .fill(Color.white.opacity(i == activeIdx ? 0.0 : 0.16))
                            .frame(width: 3, height: 3)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(width: trackW - 12)
                .padding(.leading, 6)
                .allowsHitTesting(false)

                // 3D Sculpted Vertical-Ridged Brushed Silver Sliding Actuator
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.56), Color(white: 0.94), Color(white: 0.68), Color(white: 0.42)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 38, height: 26)
                    .overlay {
                        // Tactile center ridge grip lines
                        HStack(spacing: 3) {
                            ForEach(0..<3, id: \.self) { _ in
                                Rectangle()
                                    .fill(Color.black.opacity(0.42))
                                    .frame(width: 1.1, height: 14)
                                    .overlay(alignment: .trailing) {
                                        Rectangle().fill(Color.white.opacity(0.5)).frame(width: 0.6)
                                    }
                            }
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(toningLiveDragX != nil ? 0.78 : 0.55), lineWidth: 0.85)
                    }
                    .shadow(color: .black.opacity(0.85), radius: 4, y: 2)
                    .offset(x: currentThumbX)
                    .allowsHitTesting(false)
            }
            .frame(width: trackW, height: 40)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if toningDragStartX == nil {
                            toningDragStartX = restingX
                        }
                        guard abs(value.translation.width) >= 3.5 else { return }
                        let startX = toningDragStartX ?? restingX
                        let rawX = startX + value.translation.width
                        let visualX: CGFloat
                        if rawX < minThumbX {
                            visualX = minThumbX + max(-3.0, PlataMotion.rubberBand(overshoot: rawX - minThumbX, dimension: 16))
                        } else if rawX > maxThumbX {
                            visualX = maxThumbX + min(3.0, PlataMotion.rubberBand(overshoot: rawX - maxThumbX, dimension: 16))
                        } else {
                            visualX = rawX
                        }
                        toningLiveDragX = visualX
                        let clampedX = min(max(rawX, minThumbX), maxThumbX)
                        let liveIdx = Int(((clampedX - minThumbX) / stepX).rounded())
                        commitToningIndex(liveIdx, animated: false)
                    }
                    .onEnded { value in
                        let startX = toningDragStartX ?? restingX
                        let wasTap = abs(value.translation.width) < 6.0 && abs(value.translation.height) < 10.0
                        let targetIdx: Int
                        if wasTap {
                            let zone = Int(floor((value.location.x / trackW) * 3.0))
                            targetIdx = min(max(zone, 0), 2)
                        } else {
                            // Factor gentle flick momentum so quick thumb flicks snap cleanly to the intended detent
                            let projectedX = startX + value.translation.width + (value.predictedEndTranslation.width - value.translation.width) * 0.25
                            let clamped = min(max(projectedX, minThumbX), maxThumbX)
                            targetIdx = Int(((clamped - minThumbX) / stepX).rounded())
                        }
                        toningDragStartX = nil
                        withAnimation(PlataMotion.resolve(PlataMotion.detentSlide, reduceMotion: reduceMotion)) {
                            toningLiveDragX = nil
                            commitToningIndex(targetIdx, animated: false)
                        }
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("相纸调色拨钮")
            .accessibilityValue(params.toning.localizedTitle)
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: commitToningIndex(activeIdx + 1, animated: true)
                case .decrement: commitToningIndex(activeIdx - 1, animated: true)
                @unknown default: break
                }
            }

            HStack(spacing: 10) {
                ForEach(Array(tones.enumerated()), id: \.element.id) { idx, tone in
                    Button {
                        commitToningIndex(idx, animated: true)
                    } label: {
                        Text(tone.localizedTitle)
                            .font(.system(size: 9.5, weight: params.toning == tone ? .bold : .regular))
                            .foregroundStyle(params.toning == tone ? PlataColors.satinSilverLight : PlataColors.dimEngraving)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var darkroomToningCards: [FilmStock] {
        recipeStore.stocks.filter { $0.isCustom }
    }

    private var darkroomRecipeSlotKey: some View {
        let isCardActive = activeToningCardId != nil || activeMemorySlot != nil
        let cardCount = darkroomToningCards.count
        return VStack(spacing: 3) {
            ZStack {
                VStack(spacing: 1) {
                    Text("R")
                        .font(.system(size: 13.5, weight: .black, design: .monospaced))
                        .foregroundStyle(isCardActive ? Color.white : PlataColors.satinSilverLight.opacity(0.84))
                    Text(l10n.tr("调色卡"))
                        .font(.system(size: 8.5, weight: .semibold))
                        .tracking(0.3)
                        .foregroundStyle(isCardActive ? PlataColors.satinSilverLight : PlataColors.dimEngraving)
                }
                if isCardActive {
                    CrimsonPilotDot(size: 5.5)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.top, 5)
                        .padding(.trailing, 5)
                } else if cardCount > 0 {
                    Text("\(cardCount)")
                        .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(PlataColors.satinSilverLight.opacity(0.82))
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 1)
                        .background(Color.white.opacity(0.10), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.top, 3.5)
                        .padding(.trailing, 3.5)
                }
            }
            .frame(width: 56, height: 46)
            .background(
                SculptedKeyBackground(
                    cornerRadius: 10,
                    isDepressed: isCardActive,
                    isCrimsonAccented: isCardActive
                )
            )
            .padding(3)
            .cncRecessedWell(cornerRadius: 12)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            assigningQuickSlot = nil
            showInlineSaveToningCard = false
            showRecipeSlotsConfigurator = true
        }
        .onLongPressGesture(minimumDuration: 0.36) {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            assigningQuickSlot = nil
            showInlineSaveToningCard = false
            showRecipeSlotsConfigurator = true
        }
        .accessibilityLabel(l10n.tr("暗房调色卡"))
    }

    private func darkroomQuickToningStrip(hPad: CGFloat) -> some View {
        HStack(spacing: 6) {
            ForEach(1...3, id: \.self) { slot in
                let pinned = recipeStore.pinnedToningCard(slot: slot)
                let isActive = pinned != nil && activeToningCardId == pinned?.id
                let dotColor: Color = {
                    guard let p = pinned else { return PlataColors.dimEngraving.opacity(0.45) }
                    switch p.params.toning {
                    case .silver:   return Color(white: 0.85)
                    case .selenium: return Color(red: 0.65, green: 0.76, blue: 0.96)
                    case .warm:     return Color(red: 0.92, green: 0.78, blue: 0.56)
                    }
                }()

                HStack(spacing: 4.5) {
                    if isActive {
                        CrimsonPilotDot(size: 5, glow: false)
                    } else if pinned != nil {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 4.5, height: 4.5)
                    }
                    Text("R\(slot)")
                        .font(.system(size: 9.5, weight: .black, design: .monospaced))
                        .foregroundStyle(isActive ? .white : (pinned != nil ? PlataColors.satinSilverLight : PlataColors.dimEngraving))
                        .fixedSize(horizontal: true, vertical: false)
                    Text(pinned?.displayName ?? l10n.tr("空位"))
                        .font(.system(size: 9.3, weight: isActive ? .bold : .medium))
                        .foregroundStyle(isActive ? .white : (pinned != nil ? PlataColors.satinSilverLight.opacity(0.86) : PlataColors.dimEngraving.opacity(0.72)))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(
                    SculptedKeyBackground(
                        cornerRadius: 7.5,
                        isDepressed: isActive,
                        isCrimsonAccented: isActive
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .stroke(
                            isActive ? PlataColors.crimsonAccent.opacity(0.85) : Color.white.opacity(pinned != nil ? 0.12 : 0.06),
                            lineWidth: isActive ? 0.95 : 0.6
                        )
                }
                .contentShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                .onTapGesture {
                    if let card = pinned {
                        if activeToningCardId == card.id {
                            resetDarkroomSlidersToBaseFilm()
                        } else {
                            applyDarkroomToningCard(card)
                        }
                    } else {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playFilterClick()
                        assigningQuickSlot = slot
                        showInlineSaveToningCard = darkroomToningCards.isEmpty && storeManager.canSaveCustomRecipe
                        if showInlineSaveToningCard {
                            inlineToningCardName = "\(baseStock.code) LAB"
                        }
                        showRecipeSlotsConfigurator = true
                    }
                }
                .onLongPressGesture(minimumDuration: 0.35) {
                    HapticEngine.shared.longPressEngage()
                    SoundEngine.shared.playSwitchSnap()
                    assigningQuickSlot = slot
                    showInlineSaveToningCard = false
                    showRecipeSlotsConfigurator = true
                }
                .accessibilityLabel("R\(slot) \(pinned?.displayName ?? l10n.tr("空位"))")
            }
        }
        .padding(.horizontal, hPad)
    }

    private func applyDarkroomToningCard(_ card: FilmStock) {
        HapticEngine.shared.filmLoadConfirm()
        SoundEngine.shared.playFilmLoad()
        if activeToningCardId == nil && savedFreeDarkroomSnapshot == nil {
            savedFreeDarkroomSnapshot = (baseStock, filter, params)
        }
        let inferredBaseId = PlataRecipePayload.inferBaseStockId(from: card.params)
        if let physicalBase = recipeStore.stocks.first(where: { $0.id == inferredBaseId && !$0.isCustom }) {
            baseStock = physicalBase
        }
        let keepBorder = params.addDarkroomBorder
        let keepMat = params.effectiveMatStyle
        var nextParams = card.params
        nextParams.chemistryMode = .standard
        nextParams.addDarkroomBorder = keepBorder
        nextParams.matStyle = keepMat
        filter = card.params.defaultFilter
        params = nextParams
        activeMemorySlot = nil
        activeToningCardId = card.id
        LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Applied darkroom toning card '\(card.code)' (base=\(baseStock.code), filter=\(filter.rawValue))")
        showStatus(l10n.trf("已套用暗房调色卡 · %@", card.displayName))
    }

    private func resetDarkroomSlidersToBaseFilm() {
        HapticEngine.shared.switchSnap()
        SoundEngine.shared.playSwitchSnap()
        let keepBorder = params.addDarkroomBorder
        let keepMat = params.effectiveMatStyle
        var clean = baseStock.params
        clean.chemistryMode = .standard
        clean.addDarkroomBorder = keepBorder
        clean.matStyle = keepMat
        params = clean
        activeMemorySlot = nil
        activeToningCardId = nil
        savedFreeDarkroomSnapshot = nil
        showStatus(l10n.trf("已复位暗房参数 · %@", baseStock.code))
    }

    private func toningBadgeTint(for toning: PaperToning) -> (bg: Color, fg: Color, stroke: Color) {
        switch toning {
        case .silver:
            return (
                Color.white.opacity(0.08),
                Color(white: 0.86),
                Color.white.opacity(0.16)
            )
        case .selenium:
            return (
                Color(red: 0.48, green: 0.56, blue: 0.72).opacity(0.22),
                Color(red: 0.80, green: 0.86, blue: 0.98),
                Color(red: 0.58, green: 0.67, blue: 0.86).opacity(0.42)
            )
        case .warm:
            return (
                Color(red: 0.78, green: 0.64, blue: 0.44).opacity(0.22),
                Color(red: 0.96, green: 0.87, blue: 0.70),
                Color(red: 0.86, green: 0.72, blue: 0.50).opacity(0.42)
            )
        }
    }

    private var darkroomRecipeSlotsConfiguratorSheet: some View {
        let cards = darkroomToningCards
        let gridCols = [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10)
        ]

        return ZStack {
            Color(white: 0.067).ignoresSafeArea()

            VStack(spacing: 0) {
                // Anodized Darkroom Header Bar with slotted screws + Save Current Toning CTA
                HStack(spacing: 8) {
                    MachinedSlottedScrew(diameter: 9, angleDegrees: -28)
                    CrimsonPilotDot(size: 6.5, glow: activeToningCardId != nil)
                    Text("Ag47 · \(l10n.tr("暗房调色卡"))")
                        .font(.system(size: 13.5, weight: .bold))
                        .tracking(-0.3)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.74)
                    Text(l10n.trf("%d 张", cards.count))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(PlataColors.satinSilverLight)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(Color.white.opacity(0.09), in: Capsule())

                    Spacer(minLength: 4)

                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        if storeManager.canSaveCustomRecipe {
                            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                renamingToningCardId = nil
                                if !showInlineSaveToningCard {
                                    inlineToningCardName = "\(baseStock.code) LAB"
                                }
                                showInlineSaveToningCard.toggle()
                            }
                        } else {
                            showRecipeSlotsConfigurator = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                paywallContext = .customRecipe
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                            Text(l10n.tr("存当前调色"))
                                .font(.system(size: 10.5, weight: .bold))
                                .lineLimit(1)
                            if !storeManager.hasProAccess {
                                Ag47ProMicroBadge(compact: true)
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9.5)
                        .frame(height: 29)
                        .background(
                            storeManager.hasProAccess ? PlataColors.crimsonAccent : Color(white: 0.18),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Color.white.opacity(storeManager.hasProAccess ? 0.22 : 0.18), lineWidth: 0.7)
                        }
                    }
                    .buttonStyle(MachinedButtonStyle())

                    Button {
                        showRecipeSlotsConfigurator = false
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(PlataColors.satinSilverLight)
                            .frame(width: 28, height: 28)
                            .background(Color.white.opacity(0.08), in: Circle())
                    }
                    .buttonStyle(.plain)
                    MachinedSlottedScrew(diameter: 9, angleDegrees: 40)
                }
                .padding(.horizontal, 12)
                .frame(height: 52)
                .background(AnodizedDeckBackground(topHairline: false))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.8)
                }

                // Collapsible Inline Save Bar (saves directly into Darkroom Toning Card Box — never becomes a film roll)
                if showInlineSaveToningCard {
                    HStack(spacing: 8) {
                        TextField(l10n.tr("输入调色卡名称..."), text: $inlineToningCardName)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .frame(height: 36)
                            .cncRecessedWell(cornerRadius: 8)

                        Button {
                            var savedParams = params
                            savedParams.defaultFilter = filter
                            let created = recipeStore.saveCustomRecipe(
                                name: inlineToningCardName,
                                basedOn: baseStock,
                                params: savedParams
                            )
                            HapticEngine.shared.filmLoadConfirm()
                            SoundEngine.shared.playFilmLoad()
                            activeToningCardId = created.id
                            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                showInlineSaveToningCard = false
                            }
                            showStatus(l10n.trf("已存入暗房调色卡「%@」", created.displayName))
                        } label: {
                            Text(l10n.tr("存入"))
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(height: 36)
                                .background(PlataColors.crimsonAccent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(MachinedButtonStyle())
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(white: 0.085))
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.7)
                    }
                }

                // Collapsible Inline Rename Bar for any existing toning card
                if let targetRenameId = renamingToningCardId {
                    HStack(spacing: 8) {
                        TextField(l10n.tr("输入新名称..."), text: $renameToningCardInput)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11)
                            .frame(height: 36)
                            .cncRecessedWell(cornerRadius: 8)

                        Button {
                            if let updated = recipeStore.renameCustomRecipe(id: targetRenameId, newName: renameToningCardInput) {
                                HapticEngine.shared.filmLoadConfirm()
                                SoundEngine.shared.playDetentTick()
                                showStatus(l10n.trf("已重命名为「%@」", updated.displayName))
                            }
                            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                renamingToningCardId = nil
                            }
                        } label: {
                            Text(l10n.tr("改名"))
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .background(PlataColors.crimsonAccent, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(MachinedButtonStyle())

                        Button {
                            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                renamingToningCardId = nil
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(PlataColors.satinSilverLight)
                                .frame(width: 30, height: 30)
                                .background(Color.white.opacity(0.08), in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(white: 0.085))
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.7)
                    }
                }

                // Pinned Quick Slots Bar (R1 / R2 / R3 — drag any card onto these 3 drop windows, OR tap a slot to assign!)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(l10n.tr("暗房快捷位"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(PlataColors.satinSilverLight)
                        if let hovered = hoveredQuickSlot {
                            Text(l10n.trf("· 松手即放入快捷位 R%d", hovered))
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(PlataColors.crimsonReadout)
                                .lineLimit(1)
                        } else if draggingToningCard != nil {
                            Text(l10n.tr("· 拖入上方 R1–R3 任意窗口松手"))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0))
                                .lineLimit(1)
                        } else if let targetSlot = assigningQuickSlot {
                            Text(l10n.trf("· 点下方卡片指定到 R%d", targetSlot))
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(PlataColors.crimsonReadout)
                                .lineLimit(1)
                        } else {
                            Text(l10n.tr("· 长按卡片拖入 R1–R3 窗口，或点槽位替换"))
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(PlataColors.dimEngraving)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        Spacer(minLength: 0)
                    }

                    HStack(spacing: 7) {
                        ForEach(1...3, id: \.self) { slot in
                            let pinned = recipeStore.pinnedToningCard(slot: slot)
                            let isAssigning = assigningQuickSlot == slot
                            let isHovered = hoveredQuickSlot == slot
                            let isDragTargetReady = draggingToningCard != nil
                            Button {
                                HapticEngine.shared.keyClick()
                                SoundEngine.shared.playDetentTick()
                                withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                    assigningQuickSlot = isAssigning ? nil : slot
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    if isAssigning || isHovered {
                                        CrimsonPilotDot(size: 5, glow: isHovered)
                                    }
                                    Text("R\(slot)")
                                        .font(.system(size: 10, weight: .black, design: .monospaced))
                                        .foregroundStyle((isAssigning || isHovered) ? .white : PlataColors.crimsonReadout)
                                        .fixedSize(horizontal: true, vertical: false)
                                    Text(pinned?.displayName ?? l10n.tr("空位"))
                                        .font(.system(size: 9.5, weight: pinned != nil ? .semibold : .regular))
                                        .foregroundStyle(pinned != nil ? .white : PlataColors.dimEngraving)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                }
                                .padding(.horizontal, 8)
                                .frame(maxWidth: .infinity)
                                .frame(height: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(
                                            isHovered
                                                ? PlataColors.crimsonAccent.opacity(0.42)
                                                : (isAssigning ? PlataColors.crimsonAccent.opacity(0.24) : Color(white: 0.115))
                                        )
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(
                                            isHovered
                                                ? PlataColors.crimsonAccent
                                                : (isAssigning
                                                   ? PlataColors.crimsonAccent
                                                   : (isDragTargetReady ? Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0).opacity(0.55) : Color.white.opacity(pinned != nil ? 0.14 : 0.07))),
                                            lineWidth: (isHovered || isAssigning) ? 1.35 : (isDragTargetReady ? 1.0 : 0.7)
                                        )
                                }
                                .scaleEffect(isHovered ? 1.04 : 1.0)
                                .background(
                                    GeometryReader { slotGeo in
                                        Color.clear
                                            .onAppear {
                                                quickSlotFrames[slot] = slotGeo.frame(in: .global)
                                            }
                                            .onChange(of: slotGeo.frame(in: .global)) { _, newFrame in
                                                quickSlotFrames[slot] = newFrame
                                            }
                                    }
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 9)
                .background(Color(white: 0.078))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.7)
                }

                // 2-Column Tactile Darkroom Toning Index Cards Grid
                if cards.isEmpty {
                    VStack(spacing: 12) {
                        Spacer(minLength: 24)
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(white: 0.105))
                            .frame(width: 148, height: 84)
                            .overlay {
                                VStack(spacing: 8) {
                                    TonalZoneStrip(params: params)
                                        .padding(.horizontal, 14)
                                    Text("Ag47 · TONING INDEX")
                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                        .tracking(1.0)
                                        .foregroundStyle(PlataColors.dimEngraving)
                                }
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.white.opacity(0.12), lineWidth: 0.8)
                            }
                        Text(l10n.tr("暂无已存暗房调色卡"))
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(l10n.tr("在暗房调好参数后点右上角「+ 存当前调色」即可收藏，或扫码导入好友分享卡"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(PlataColors.dimEngraving)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)
                        Spacer(minLength: 24)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVGrid(columns: gridCols, spacing: 10) {
                            ForEach(cards) { card in
                                darkroomToningIndexCardView(card)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 2)
                        .padding(.bottom, 16)
                    }
                }

                // Bottom Pinned Utility Bar: Reset | Scan Import (FREE) | Export Share Card (Ag+)
                HStack(spacing: 8) {
                    Button {
                        resetDarkroomSlidersToBaseFilm()
                        showRecipeSlotsConfigurator = false
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(l10n.tr("复位参数"))
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(PlataColors.satinSilverLight)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(SculptedKeyBackground(cornerRadius: 9))
                    }
                    .buttonStyle(MachinedButtonStyle())

                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        showRecipeSlotsConfigurator = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            showRecipeImportSheet = true
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "qrcode.viewfinder")
                                .font(.system(size: 11, weight: .bold))
                            Text(l10n.tr("扫码导入"))
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(SculptedKeyBackground(cornerRadius: 9))
                    }
                    .buttonStyle(MachinedButtonStyle())

                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        showRecipeSlotsConfigurator = false
                        previewRequest = .exportCard
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 10.5, weight: .bold))
                            Text(l10n.tr("分享卡"))
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                            if !storeManager.hasProAccess {
                                Ag47ProMicroBadge(compact: true)
                            }
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(SculptedKeyBackground(cornerRadius: 9))
                    }
                    .buttonStyle(MachinedButtonStyle())
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 14)
                .background(AnodizedDeckBackground(topHairline: true))
            }

            // Floating Ghost Card while dragging a toning card into R1 / R2 / R3 windows
            if let dragged = draggingToningCard {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        CrimsonPilotDot(size: 5.5, glow: hoveredQuickSlot != nil)
                        Text(dragged.displayName)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    TonalZoneStrip(params: dragged.params)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(width: 158)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(white: 0.15).opacity(0.95))
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(hoveredQuickSlot != nil ? PlataColors.crimsonAccent : Color.white.opacity(0.32), lineWidth: 1.2)
                }
                .shadow(color: .black.opacity(0.75), radius: 14, y: 8)
                .scaleEffect(hoveredQuickSlot != nil ? 1.05 : 1.0)
                .position(x: dragToningPoint.x, y: dragToningPoint.y - 26)
                .allowsHitTesting(false)
                .zIndex(99)
            }
        }
        .background(
            GeometryReader { rootGeo in
                Color.clear
                    .onAppear { toningSheetRootFrame = rootGeo.frame(in: .global) }
                    .onChange(of: rootGeo.frame(in: .global)) { _, f in toningSheetRootFrame = f }
            }
        )
    }

    private func darkroomToningIndexCardView(_ card: FilmStock) -> some View {
        let isActive = activeToningCardId == card.id
        let isDraggingThis = draggingToningCard?.id == card.id
        let pinnedSlotNum = recipeStore.pinnedSlot(for: card.id)
        let isAssignMode = assigningQuickSlot != nil
        let toneStyle = toningBadgeTint(for: card.params.toning)
        let baseId = PlataRecipePayload.inferBaseStockId(from: card.params)
        let baseCode = FilmStock.builtInStocks.first(where: { $0.id == baseId })?.code ?? "ISO \(card.iso)"
        let filterTag = card.params.defaultFilter == .off ? "UV" : card.params.defaultFilter.rawValue
        let readout = String(
            format: "H%+.1f S%+.1f G%+.1f GR%+.1f",
            Double(card.params.highlights),
            Double(card.params.shadows),
            Double(card.params.grade),
            Double(card.params.grain)
        )

        let dragToQuickSlotGesture = LongPressGesture(minimumDuration: 0.38, maximumDistance: 10)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .updating($activeToningDrag) { value, state, _ in
                switch value {
                case .first(true):
                    state = ToningDragSession(cardId: card.id, globalLocation: nil)
                case .second(true, let drag):
                    state = ToningDragSession(cardId: card.id, globalLocation: drag?.location)
                default:
                    state = nil
                }
            }
            .onEnded { value in
                if case .second(true, let drag?) = value,
                   let slot = (1...3).first(where: { s in
                       guard let rect = quickSlotFrames[s] else { return false }
                       return rect.insetBy(dx: -6, dy: -18).contains(drag.location)
                   }) {
                    HapticEngine.shared.filmLoadConfirm()
                    SoundEngine.shared.playFilmLoad()
                    recipeStore.pinToningCard(card.id, toSlot: slot)
                    assigningQuickSlot = nil
                    showStatus(l10n.trf("已设为快捷位 R%d · %@", slot, card.displayName))
                }
            }

        return VStack(alignment: .leading, spacing: 8) {
            // Card Header: Active pilot dot + Card Title + Pinned R1/R2/R3 badge (if pinned) + Rename Pencil + Delete x
            HStack(spacing: 4) {
                if isActive {
                    CrimsonPilotDot(size: 5.5)
                }
                Text(card.displayName)
                    .font(.system(size: 11.2, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                Spacer(minLength: 2)

                if let slotNum = pinnedSlotNum {
                    Button {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playDetentTick()
                        recipeStore.unpinToningCard(slot: slotNum)
                    } label: {
                        Text("R\(slotNum)")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5.5)
                            .frame(height: 19)
                            .background(PlataColors.crimsonAccent.opacity(0.88), in: Capsule())
                            .overlay {
                                Capsule().stroke(Color.white.opacity(0.24), lineWidth: 0.6)
                            }
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playDetentTick()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        showInlineSaveToningCard = false
                        renamingToningCardId = card.id
                        renameToningCardInput = card.displayName
                    }
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(PlataColors.satinSilverLight.opacity(0.75))
                        .frame(width: 19, height: 19)
                        .background(Color.white.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("重命名"))

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playFilterClick()
                    if activeToningCardId == card.id {
                        activeToningCardId = nil
                    }
                    if renamingToningCardId == card.id {
                        renamingToningCardId = nil
                    }
                    recipeStore.deleteCustomRecipe(id: card.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.2, weight: .bold))
                        .foregroundStyle(PlataColors.dimEngraving)
                        .frame(width: 19, height: 19)
                        .background(Color.white.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
            }

            // 9-Step Silver-Gelatin Sensitometric Tonal Zone Swatch Bar
            TonalZoneStrip(params: card.params)
                .scaleEffect(x: 1.0, y: 1.35, anchor: .center)
                .padding(.vertical, 2)

            // Toning Pill + Inferred Base Film & Optical Filter
            HStack(spacing: 5) {
                Text(card.params.toning.localizedTitle)
                    .font(.system(size: 9.0, weight: .bold))
                    .foregroundStyle(toneStyle.fg)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(toneStyle.bg, in: Capsule())
                    .overlay {
                        Capsule().stroke(toneStyle.stroke, lineWidth: 0.6)
                    }
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 2)

                Text("\(baseCode) · \(filterTag)")
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(PlataColors.dimEngraving)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            // Bottom Engraved Parameter Readout
            Text(readout)
                .font(.system(size: 8.6, weight: .semibold, design: .monospaced))
                .foregroundStyle(isActive ? PlataColors.satinSilverLight : PlataColors.dimEngraving.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(white: isActive ? 0.145 : 0.115),
                            Color(white: isActive ? 0.105 : 0.088)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        )
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(
                    isActive
                        ? PlataColors.crimsonAccent.opacity(0.85)
                        : (isAssignMode ? Color.white.opacity(0.24) : Color.white.opacity(0.11)),
                    lineWidth: isActive ? 1.15 : 0.7
                )
        }
        .opacity(isDraggingThis ? 0.30 : 1.0)
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onTapGesture {
            if let targetSlot = assigningQuickSlot {
                HapticEngine.shared.filmLoadConfirm()
                SoundEngine.shared.playDetentTick()
                recipeStore.pinToningCard(card.id, toSlot: targetSlot)
                withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                    assigningQuickSlot = nil
                }
                showStatus(l10n.trf("已设为快捷位 R%d · %@", targetSlot, card.displayName))
            } else {
                applyDarkroomToningCard(card)
                showRecipeSlotsConfigurator = false
            }
        }
        .simultaneousGesture(dragToQuickSlotGesture)
    }

    private func handleMemorySlotTap(_ slotIdx: Int) {
        if let saved = memoryStore.slot(slotIdx) {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playFilmLoad()
            if let matchedStock = recipeStore.stocks.first(where: { $0.id == saved.stockId && !$0.isCustom }) {
                baseStock = matchedStock
            }
            let keepBorder = params.addDarkroomBorder
            let keepMat = params.effectiveMatStyle
            var nextParams = saved.params
            nextParams.addDarkroomBorder = keepBorder
            nextParams.matStyle = keepMat
            filter = saved.filter
            params = nextParams
            activeMemorySlot = slotIdx
            activeToningCardId = nil
            showStatus("R\(slotIdx) · \(resolvedStockName(for: saved))")
        } else {
            handleMemorySlotOverwrite(slotIdx)
        }
    }

    private func resolvedStockName(for saved: DarkroomMemorySlot) -> String {
        recipeStore.stocks.first(where: { $0.id == saved.stockId })?.displayName
            ?? FilmStock.findByIdIncludingLegacy(saved.stockId)?.displayName
            ?? saved.stockCode
    }

    private func synchronizeActiveNegativeSelection() {
        guard let activeNegativeID else { return }
        let negatives = browsableNegatives
        if let index = DarkroomNegativeSelection.index(of: activeNegativeID, in: negatives) {
            activeNegativeIndex = index
        } else {
            self.activeNegativeID = nil
            activeNegativeIndex = min(activeNegativeIndex, max(0, negatives.count - 1))
        }
    }

    private var isCurrentNegativeStarred: Bool {
        guard let id = activeNegativeID else { return false }
        return negativeVault.negatives.first(where: { $0.id == id })?.isStarred ?? false
    }

    private func toggleCurrentNegativeStar() {
        guard canDeleteCurrentNegative, let id = activeNegativeID else { return }
        guard let nextState = negativeVault.toggleStar(id: id) else { return }
        HapticEngine.shared.switchSnap()
        SoundEngine.shared.playFilterClick()
        printSavedBanner = nil
        showStatus(l10n.tr(nextState ? "已加星标 · 不会被自动淘汰" : "已取消星标"))
    }

    private var canDeleteCurrentNegative: Bool {
        guard !isExposing, !isPreparingShare,
              pendingStep == nil, importTask == nil,
              let id = activeNegativeID,
              contactPage?.negative.id != id else { return false }
        return negativeVault.negatives.contains(where: { $0.id == id })
    }

    private func deleteCurrentNegative(expectedID: String) {
        guard canDeleteCurrentNegative, activeNegativeID == expectedID else { return }
        let targetID = expectedID
        let oldPages = browsableNegatives
        let oldIndex = DarkroomNegativeSelection.index(of: targetID, in: oldPages) ?? activeNegativeIndex
        pendingStep = nil
        if importTask != nil {
            importGeneration &+= 1
            importTask?.cancel()
            importTask = nil
            pickerItem = nil
        }
        navigationCache.clear()
        guard negativeVault.deleteNegative(id: targetID) else {
            showStatus(l10n.tr("移除底片失败，请重试"))
            return
        }
        let remaining = browsableNegatives
        if !remaining.isEmpty {
            let nextIdx = min(max(0, oldIndex), remaining.count - 1)
            let nextNeg = remaining[nextIdx]
            if let nextImg = negativeVault.loadImage(for: nextNeg) {
                activeNegativeIndex = nextIdx
                activeNegativeID = nextNeg.id
                sourceImage = nextImg
                format = nextNeg.capturedFormat.orientedForDimensions(width: nextImg.size.width, height: nextImg.size.height)
            } else {
                activeNegativeID = nil
                activeNegativeIndex = 0
                sourceImage = PlataStarterPhoto.create()
            }
        } else {
            activeNegativeID = nil
            activeNegativeIndex = 0
            sourceImage = PlataStarterPhoto.create()
        }
        sourceID = UUID()
        previewTextures = SourceTextureCache()
        negativeGrainSeed = Float.random(in: 1.0...999.0)
        negativeRevision &+= 1
        zoom = 1.0
        pan = .zero
        cropTransform = PrintCropTransform()
        printExportCache.invalidate()
        HapticEngine.shared.switchSnap()
        SoundEngine.shared.playSwitchSnap()
        printSavedBanner = nil
        showStatus(l10n.tr("已从底片库移除"))
    }

    private func stepNegative(delta: Int) {
        guard !isExposing, !isPreparingShare else { return }
        let count = pageCount
        guard count > 1 else {
            HapticEngine.shared.dialTick()
            showStatus(delta > 0 ? l10n.tr("已是最早底片") : l10n.tr("已是最新底片"))
            return
        }
        let pages = browsableNegatives
        let nextIdx = DarkroomNegativeSelection.destination(
            activeIndex: activeNegativeIndex, pending: pendingStep, delta: delta, in: pages
        )
        if nextIdx < 0 {
            HapticEngine.shared.dialTick()
            let msg = l10n.tr("已是最新底片")
            printSavedBanner = nil
            showStatus(msg)
            return
        }
        if nextIdx >= count {
            HapticEngine.shared.dialTick()
            let msg = l10n.tr("已是最早底片")
            printSavedBanner = nil
            showStatus(msg)
            return
        }
        if importTask != nil {
            importGeneration &+= 1
            importTask?.cancel()
            importTask = nil
            pickerItem = nil
        }
        if nextIdx == activeNegativeIndex {
            pendingStep = nil
            return
        }
        let step = DarkroomNegativeSelection.Step(target: pages[nextIdx], direction: delta)
        let file = pageURL(for: step.target)
        if let hit = navigationCache.take(file, into: previewTextures) {
            pendingStep = nil
            applyStep(step, image: hit, index: nextIdx)
        } else {
            pendingStep = step
        }
    }

    private func loadStep(_ step: DarkroomNegativeSelection.Step) async {
        let request = NegativeNavigationCache.Request(
            file: pageURL(for: step.target),
            previewEdge: opticalPrefs.effectivePerformanceTier.darkroomPreviewMaxEdge
        )
        let textures = SourceTextureCache()
        let loaded = await navigationCache.loadSelection(request, into: textures)
        guard !Task.isCancelled, pendingStep == step else { return }
        pendingStep = nil
        guard let loaded, let index = browsableNegatives.firstIndex(of: step.target) else {
            showStatus(l10n.tr("底片读取失败或文件超限"))
            return
        }
        previewTextures = textures
        applyStep(step, image: loaded, index: index)
    }

    private func applyStep(_ step: DarkroomNegativeSelection.Step, image loaded: UIImage, index nextIdx: Int) {
        activeNegativeIndex = nextIdx
        activeNegativeID = step.target.id
        sourceID = UUID()
        navigationDirection = step.direction
        sourceImage = loaded
        format = step.target.capturedFormat.orientedForDimensions(width: loaded.size.width, height: loaded.size.height)
        negativeGrainSeed = Float.random(in: 1.0...999.0)
        negativeRevision &+= 1
        zoom = 1.0
        pan = .zero
        cropTransform = PrintCropTransform()
        printExportCache.invalidate()
        HapticEngine.shared.switchSnap()
        SoundEngine.shared.playFilmLoad()
        let msg = l10n.trf("底片 %@ / %@", "\(nextIdx + 1)", "\(pageCount)")
        printSavedBanner = nil
        showStatus(msg)
    }

    private func handleMemorySlotOverwrite(_ slotIdx: Int) {
        HapticEngine.shared.filmLoadConfirm()
        SoundEngine.shared.playFilmLoad()
        memoryStore.save(slotIndex: slotIdx, stock: baseStock, filter: filter, params: params)
        activeMemorySlot = slotIdx
        LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Saved darkroom recipe R\(slotIdx) (\(baseStock.code), \(filter.rawValue))")
        showStatus(l10n.trf("已存入 R%@ · %@", "\(slotIdx)", "\(baseStock.displayName) · \(filter.localizedTitle)"))
    }

    private func handleMemorySlotClear(_ slotIdx: Int) {
        HapticEngine.shared.switchSnap()
        SoundEngine.shared.playSwitchSnap()
        memoryStore.clear(slotIdx)
        if activeMemorySlot == slotIdx { activeMemorySlot = nil }
        LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Cleared darkroom recipe R\(slotIdx)")
        showStatus(l10n.trf("已清空 R%@ 配方槽", "\(slotIdx)"))
    }

    @ViewBuilder
    private func memorySlotModalOverlay(slotIdx: Int) -> some View {
        let saved = memoryStore.slot(slotIdx)
        ZStack {
            Color.black.opacity(0.68)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        inspectingMemorySlot = nil
                    }
                }

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    HStack(spacing: 6) {
                        CrimsonPilotDot(size: 6, glow: saved != nil)
                        Text(l10n.trf("暗房配方 · R%@", "\(slotIdx)"))
                            .font(.system(size: 13, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Text(saved != nil ? l10n.tr("已存预设") : l10n.tr("空槽"))
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(saved != nil ? Color(red: 248.0 / 255.0, green: 234.0 / 255.0, blue: 198.0 / 255.0) : PlataColors.dimEngraving)
                }

                if let saved {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("\(resolvedStockName(for: saved)) · \(saved.filter.localizedTitle)")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.white)
                            Spacer()
                            Text(saved.params.toning.localizedTitle)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(PlataColors.satinSilverMid)
                        }
                        Text(l10n.trf("高光 %+.1f · 低光 %+.1f · 反差 %+.1f · 颗粒 %+.1f", Double(saved.params.highlights), Double(saved.params.shadows), Double(saved.params.grade), Double(saved.params.grain)))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(PlataColors.dimEngraving)
                        TonalZoneStrip(params: saved.params)
                    }
                    .padding(11)
                    .cncRecessedWell(cornerRadius: 9)

                    VStack(spacing: 8) {
                        Button {
                            handleMemorySlotTap(slotIdx)
                            inspectingMemorySlot = nil
                        } label: {
                            Text(l10n.trf("套用 M%@ 预设参数", "\(slotIdx)"))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(SculptedKeyBackground(cornerRadius: 9, isCrimsonAccented: true))
                        }
                        .buttonStyle(MachinedButtonStyle())

                        HStack(spacing: 8) {
                            Button {
                                handleMemorySlotOverwrite(slotIdx)
                                inspectingMemorySlot = nil
                            } label: {
                                Text(l10n.tr("用当前参数覆盖"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                    .background(SculptedKeyBackground(cornerRadius: 9))
                            }
                            .buttonStyle(MachinedButtonStyle())

                            Button {
                                handleMemorySlotClear(slotIdx)
                                inspectingMemorySlot = nil
                            } label: {
                                Text(l10n.tr("清空"))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(PlataColors.dimEngraving)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.78)
                                    .padding(.horizontal, 10)
                                    .frame(minWidth: 78, minHeight: 40)
                                    .background(SculptedKeyBackground(cornerRadius: 9))
                            }
                            .buttonStyle(MachinedButtonStyle())
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.trf("当前暗房参数将存入 M%@：", "\(slotIdx)"))
                            .font(.system(size: 11))
                            .foregroundStyle(PlataColors.dimEngraving)
                        Text("\(baseStock.displayName) · \(filter.localizedTitle) · \(params.toning.localizedTitle)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                        Text(l10n.trf("高光 %+.1f · 低光 %+.1f · 反差 %+.1f · 颗粒 %+.1f", Double(params.highlights), Double(params.shadows), Double(params.grade), Double(params.grain)))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(PlataColors.satinSilverMid)
                    }
                    .padding(11)
                    .cncRecessedWell(cornerRadius: 9)

                    Button {
                        handleMemorySlotOverwrite(slotIdx)
                        inspectingMemorySlot = nil
                    } label: {
                        Text(l10n.trf("存入当前参数到 M%@", "\(slotIdx)"))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(SculptedKeyBackground(cornerRadius: 9, isCrimsonAccented: true))
                    }
                    .buttonStyle(MachinedButtonStyle())
                }
            }
            .padding(16)
            .frame(maxWidth: 332)
            .background(
                AnodizedDeckBackground(topHairline: true)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.18), lineWidth: 1.0)
            }
            .shadow(color: .black.opacity(0.92), radius: 24, y: 12)
        }
        .transition(.opacity)
    }

    private func valueFor(_ key: DarkroomDialKey) -> Float {
        switch key {
        case .highlights: return params.highlights
        case .shadows:    return params.shadows
        case .grade:      return params.grade
        case .grain:      return params.grain
        }
    }

    private var activeBinding: Binding<Float> {
        Binding(
            get: { valueFor(activeKey) },
            set: { newVal in
                activeMemorySlot = nil
                switch activeKey {
                case .highlights: params.highlights = newVal
                case .shadows:    params.shadows = newVal
                case .grade:      params.grade = newVal
                case .grain:      params.grain = newVal
                }
            }
        )
    }

    private func resolveLockedExportContext() -> Ag47PaywallContext? {
        if let camLock = storeManager.lockedCameraComboContext(stock: baseStock, filter: filter) {
            return camLock
        }
        return storeManager.lockedPrintExportContext(
            matStyle: params.effectiveMatStyle,
            showBrandStamp: showBrandOnPrint,
            dualCardExport: opticalPrefs.dualCardExportEnabled && storeManager.canExportRecipeCard,
            artistNote: showArtistNoteOnPrint ? artistExhibitionNote : ""
        )
    }

    /// Unified Option A Print Room pipeline uniting "冲印保存 · EXPOSE" and "分享":
    /// - If triggered from `.share` and the current parameter signature already matches an exposed &
    ///   saved print in `printExportCache`, returns the cached image in 0ms (zero duplicate render,
    ///   zero duplicate exposure animation, zero duplicate Photos write, zero duplicate trial deduction).
    /// - Otherwise runs the full darkroom exposure ritual (lamp flare + developing veil + haptic/audio),
    ///   renders once, saves 1 copy to Photos (plus dual recipe card if enabled), records into
    ///   `printExportCache`, and returns the image for immediate sharing when triggered from `.share`.
    /// - If Photos write fails when triggered from `.share` (e.g. permission denied), logs a warning
    ///   without setting `savedToGallery = true` and still returns the image so sharing is never blocked.
    @MainActor
    private func performUnifiedPrintExport(trigger: PrintExportTriggerSource, oriented: OrientedPrintSource?) async -> UIImage? {
        // A loupe/print transform is specific to the currently displayed source.
        guard pendingStep == nil, !isExposing, !isPreparingShare else { return nil }
        var snapshotParams = params
        snapshotParams.chemistryMode = .standard
        let snapshotFilter = filter
        let snapshotFormat = format
        let snapshotImg = sourceImage
        let snapshotSeed = negativeGrainSeed
        let snapshotMaxGain = opticalPrefs.activeMaxAutoGain
        let snapshotSpectral = opticalPrefs.spectralEngineEnabled
        let snapshotPreset = exportPreset
        let snapshotStock = baseStock
        let snapshotStockCode = baseStock.code
        let snapshotShouldConsumeTrial = storeManager.isPaywallEnforced && !storeManager.hasProAccess
        let snapshotDualCard = opticalPrefs.dualCardExportEnabled && storeManager.canExportRecipeCard
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy.MM.dd"
        let snapshotCrop = cropTransform
        let snapshotPlaque = ExhibitionPlaqueSpec(
            showFilmInfo: showFilmInfoOnPrint,
            showTonalSwatches: showSwatchesOnPrint,
            showBrandStamp: showBrandOnPrint,
            artistNote: showArtistNoteOnPrint ? artistExhibitionNote : "",
            stockCode: snapshotStockCode,
            filterCode: snapshotFilter.rawValue,
            toningCode: snapshotParams.toning.rawValue,
            paramsReadout: "",
            dateStamp: dateFormatter.string(from: Date())
        )
        let negIdentity = sourceID.uuidString
        let effectivePlaqueDescriptor: String = {
            switch snapshotParams.effectiveMatStyle {
            case .fullBleed:
                return "none"
            case .filmStrip:
                return "strip:\(snapshotPlaque.stockCode)"
            default:
                let dateKey = snapshotPlaque.showFilmInfo ? snapshotPlaque.dateStamp : ""
                return "info=\(snapshotPlaque.showFilmInfo)|sw=\(snapshotPlaque.showTonalSwatches)|br=\(snapshotPlaque.showBrandStamp)|n=\(snapshotPlaque.trimmedNote)|s=\(snapshotPlaque.stockCode)|f=\(snapshotPlaque.filterCode)|t=\(snapshotPlaque.toningCode)|d=\(dateKey)"
            }
        }()
        let currentSignature = PrintExportSignatureBuilder.build(
            negativeIdentity: negIdentity,
            stockId: snapshotStock.id,
            filterCode: snapshotFilter.rawValue,
            formatCode: snapshotFormat.rawValue,
            presetCode: snapshotPreset.rawValue,
            grainSeed: snapshotSeed,
            maxAutoGain: snapshotMaxGain,
            useSpectralLUT: snapshotSpectral,
            paramsDescriptor: "\(snapshotParams)",
            cropDescriptor: "\(snapshotCrop)",
            plaqueDescriptor: effectivePlaqueDescriptor
        )

        let cardTitle = snapshotStock.displayName
        let cardSignature = currentSignature + cardTitle
        @MainActor func saveCard(for printImg: UIImage) async -> Bool {
            let payload = PlataRecipePayload(name: cardTitle,
                baseStockId: snapshotStock.isCustom ? PlataRecipePayload.inferBaseStockId(from: snapshotParams) : snapshotStock.id,
                filter: snapshotFilter, params: snapshotParams)
            let card = await Task.detached(priority: .userInitiated) {
                DarkroomRecipeCardRenderer.renderCard(payload: payload, previewPrint: printImg)
            }.value
            let meta = PrintExportMetadata(stockCode: snapshotStockCode + " RECIPE", filterCode: snapshotFilter.rawValue,
                                           toningCode: snapshotParams.toning.rawValue, preset: .social1440)
            do {
                try await MonochromeEngine.shared.saveToPhotoLibrary(card, metadata: meta)
                savedRecipeCard = cardSignature
                pendingRecipeCard = nil
                return true
            } catch {
                pendingRecipeCard = currentSignature
                let issue = FeedbackFailure(.recipeCard, l10n.tr("主成片已存相册，但配方卡保存失败"))
                if trigger == .share { shareFailure = issue } else { feedbackFailure = issue }
                return false
            }
        }

        let lock = resolveLockedExportContext()
        let retryCard = snapshotDualCard && pendingRecipeCard == currentSignature && lock == nil
        if let cached = printExportCache.reusableForShare(signature: currentSignature), trigger == .share || retryCard {
            if snapshotDualCard && savedRecipeCard != cardSignature && lock == nil {
                isExposing = true
                defer { isExposing = false }
                if await saveCard(for: cached) {
                    showStatus(l10n.tr("双图流已存相册（成片 + 配方卡）"))
                } else if trigger == .exposeSave { return nil }
            }
            SoundEngine.shared.playFilterClick()
            if trigger == .share {
                lastShareExportSignature = currentSignature
                lastShareSavedToGallery = printExportCache.savedToGallery
            }
            LaunchDiagnosticsLogger.shared.log(
                category: "PrintRoom",
                "Reused already-exposed print for share without duplicate expose/Photos write (\(snapshotPreset.rawValue))"
            )
            return cached
        }

        if let lockedCtx = lock {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playFilterClick()
            paywallContext = lockedCtx
            return nil
        }

        isExposing = true
        if trigger == .share {
            isPreparingShare = true
        }
        defer {
            isExposing = false
            if trigger == .share {
                isPreparingShare = false
            }
        }

        HapticEngine.shared.darkroomExposeStart()
        SoundEngine.shared.playDarkroomExpose()
        withAnimation(.easeOut(duration: 0.18)) {
            enlargerLampFlare = 0.82
        }

        let started = CFAbsoluteTimeGetCurrent()
        // Start work with the lamp. Clear the developing veil when the print is ready.
        let config = MonochromeRenderConfig(
            params: snapshotParams,
            filter: snapshotFilter,
            bypassRaw: false,
            zoom: 1.0,
            pan: .zero,
            grainSeed: snapshotSeed,
            maxAutoGain: snapshotMaxGain,
            useSpectralLUT: snapshotSpectral,
            showHighlightZebra: false,
            exportGrainScaleBoost: snapshotPreset.grainScaleBoost,
            dodgeBurnPrimitives: [],
            showDodgeBurnMask: false
        )
        let printImg = await Task.detached(priority: .userInitiated) {
            MonochromeEngine.shared.renderFinalPrint(
                source: snapshotImg,
                format: snapshotFormat,
                config: config,
                longEdge: snapshotPreset.longEdge,
                plaque: snapshotPlaque,
                cropTransform: snapshotCrop,
                orientedSource: oriented
            )
        }.value

        withAnimation(.easeOut(duration: 0.24)) {
            enlargerLampFlare = 0.28
        }
        if !reduceMotion {
            developingVeilOpacity = 0.22
            withAnimation(.easeOut(duration: 0.42)) {
                developingVeilOpacity = 0.0
            }
        }

        guard let printImg else {
            LaunchDiagnosticsLogger.shared.log(category: "Darkroom", level: .error, "Darkroom offscreen renderFinalPrint returned nil")
            feedbackFailure = FeedbackFailure(.export, l10n.tr("导出失败，请重试"))
            return nil
        }

        let meta = PrintExportMetadata(
            stockCode: snapshotStockCode,
            filterCode: snapshotFilter.rawValue,
            toningCode: snapshotParams.toning.rawValue,
            preset: snapshotPreset
        )
        do {
            try await MonochromeEngine.shared.saveToPhotoLibrary(printImg, metadata: meta)
            printExportCache.recordExport(signature: currentSignature, artifact: printImg, savedToGallery: true)
            storeManager.recordDarkroomPrintUsed(consumeFreeTrialOverride: snapshotShouldConsumeTrial)
            pendingRecipeCard = nil
            savedRecipeCard = nil
            if snapshotDualCard, !(await saveCard(for: printImg)) { return trigger == .share ? printImg : nil }
            HapticEngine.shared.darkroomExposeComplete()
            SoundEngine.shared.playDarkroomComplete()
            let ms = Int(((CFAbsoluteTimeGetCurrent() - started) * 1000).rounded())
            let triggerLabel = (trigger == .share) ? "share" : "expose"
            LaunchDiagnosticsLogger.shared.log(category: "PrintRoom", "Exposed and saved gallery print (trigger=\(triggerLabel), \(snapshotPreset.rawValue) \(snapshotFormat.rawValue), mat=\(snapshotParams.effectiveMatStyle.rawValue), plaque=\(snapshotPlaque.hasAnyContent), dualCard=\(snapshotDualCard)) in \(ms)ms")
            let baseMsg = snapshotDualCard
                ? l10n.tr("双图流已存相册（成片 + 配方卡）")
                : l10n.trf("已冲印至相册 · %@", snapshotPreset.localizedLabel)
            let suffix = !snapshotShouldConsumeTrial
                ? baseMsg
                : "\(baseMsg) · PAPER BOX \(storeManager.remainingFreePrints)/\(StoreManager.freeDarkroomTrialLimit)"
            showStatus(suffix, tone: .success)
            if trigger == .exposeSave {
                isExposing = false
                AppReviewPrompter.shared.recordPrintExportedAndMaybePrompt(
                    dedupToken: "print-\(currentSignature)"
                ) {
                    isExposing || isPreparingShare || showRecipeShareSheet || showRecipeImportSheet || paywallContext != nil
                }
            } else if trigger == .share {
                lastShareExportSignature = currentSignature
                lastShareSavedToGallery = true
            }
            return printImg
        } catch {
            if trigger == .share {
                printExportCache.recordExport(signature: currentSignature, artifact: printImg, savedToGallery: false)
                lastShareExportSignature = currentSignature
                lastShareSavedToGallery = false
                shareFailure = FeedbackFailure(.photoWrite, error is MonochromeEngine.PhotoWriteFailure
                    ? l10n.tr("导出失败：请开启相册写入权限") : l10n.tr("成片未写入相册"))
                LaunchDiagnosticsLogger.shared.log(
                    category: "PrintRoom",
                    level: .warning,
                    "Share print local photo save skipped: \(error.localizedDescription)"
                )
                return printImg
            } else {
                LaunchDiagnosticsLogger.shared.log(category: "Darkroom", level: .error, "Darkroom photo library save failed: \(error.localizedDescription)")
                feedbackFailure = FeedbackFailure(.photoWrite, error is MonochromeEngine.PhotoWriteFailure
                    ? l10n.tr("导出失败：请开启相册写入权限") : l10n.tr("导出失败，请重试"))
                return nil
            }
        }
    }

    private var recipePreviewConfig: MonochromeRenderConfig {
        MonochromeRenderConfig(
            params: params, filter: filter, zoom: zoom, pan: pan, grainSeed: negativeGrainSeed,
            maxAutoGain: opticalPrefs.activeMaxAutoGain, useSpectralLUT: opticalPrefs.spectralEngineEnabled
        )
    }

    private func prepareRecipeCard(for access: RecipeCardPreviewAccess) async {
        defer {
            if !Task.isCancelled && previewRequest == access { previewRequest = nil }
        }
        let source = sourceImage
        let stock = baseStock
        let crop = format
        let config = recipePreviewConfig
        if access == .exportCard {
            // Allow the recipe slot sheet to dismiss before presenting another sheet.
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        }
        guard !Task.isCancelled, !isPrintRoomActive, previewRequest == access else { return }
        guard access.isAllowed(by: storeManager) else {
            paywallContext = access.paywallContext
            return
        }
        let preview = await Task.detached(priority: .userInitiated) {
            MonochromeEngine.shared.renderFinalPrint(
                source: source, format: crop, config: config, longEdge: 640
            )
        }.value
        // Metal work can outlive the request. Do not pair an old preview with a new payload.
        guard !Task.isCancelled, previewRequest == access, !isPrintRoomActive,
              !showRecipeSlotsConfigurator, !showFilmCatalog, !showRecipeImportSheet,
              sourceImage === source, baseStock == stock, format == crop,
              recipePreviewConfig == config, access.isAllowed(by: storeManager) else { return }
        recipeCardPreviewImage = preview
        showRecipeShareSheet = true
    }

    private func showStatus(_ msg: String, tone: PrintBannerTone = .info) {
        statusTask?.cancel()
        printSavedBanner = nil
        statusBannerTone = tone
        withAnimation(PlataMotion.resolve(PlataMotion.toastEnter, reduceMotion: reduceMotion)) {
            statusBanner = msg
        }
        statusTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(2400)) } catch { return }
            withAnimation(PlataMotion.resolve(PlataMotion.toastExit, reduceMotion: reduceMotion)) {
                statusBanner = nil
            }
            statusTask = nil
        }
    }
}

// MARK: - Cross-Lapped 4-Blade Brushed-Steel Easel Frame with 8 Slotted Steel Screws

private struct CrossLappedSteelEaselFrame: View {
    let bladeThickness: CGFloat
    let overhang: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let bt = bladeThickness
            let ov = overhang

            // Brushed stainless steel gradients
            let hSteel = Gradient(stops: [
                .init(color: Color(white: 0.72), location: 0.0),
                .init(color: Color(white: 0.86), location: 0.25),
                .init(color: Color(white: 0.62), location: 0.65),
                .init(color: Color(white: 0.50), location: 1.0)
            ])
            let vSteel = Gradient(stops: [
                .init(color: Color(white: 0.68), location: 0.0),
                .init(color: Color(white: 0.82), location: 0.30),
                .init(color: Color(white: 0.56), location: 0.75),
                .init(color: Color(white: 0.46), location: 1.0)
            ])

            // 1. Horizontal Top & Bottom Steel Blades (protruding past vertical blades!)
            let topBlade = CGRect(x: 0, y: ov, width: w, height: bt)
            let botBlade = CGRect(x: 0, y: h - ov - bt, width: w, height: bt)
            for rect in [topBlade, botBlade] {
                let path = Path(roundedRect: rect, cornerRadius: 1.5)
                ctx.fill(path, with: .linearGradient(hSteel, startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
                ctx.stroke(path, with: .color(Color.black.opacity(0.65)), lineWidth: 0.8)
            }

            // 2. Vertical Left & Right Steel Blades (overlapping top/bottom with crisp cast shadows!)
            let leftBlade = CGRect(x: ov, y: 0, width: bt, height: h)
            let rightBlade = CGRect(x: w - ov - bt, y: 0, width: bt, height: h)
            for rect in [leftBlade, rightBlade] {
                // Soft shadow cast onto horizontal blades at intersections
                let shadowRect = rect.offsetBy(dx: 1.5, dy: 1.5)
                ctx.fill(Path(roundedRect: shadowRect, cornerRadius: 1.5), with: .color(Color.black.opacity(0.45)))

                let path = Path(roundedRect: rect, cornerRadius: 1.5)
                ctx.fill(path, with: .linearGradient(vSteel, startPoint: CGPoint(x: rect.minX, y: 0), endPoint: CGPoint(x: rect.maxX, y: 0)))
                ctx.stroke(path, with: .color(Color.black.opacity(0.65)), lineWidth: 0.8)
            }

            // 3. Engraved fine millimeter & 5mm ruler ticks along all 4 inner edges
            let innerL = ov + bt
            let innerR = w - ov - bt
            let innerT = ov + bt
            let innerB = h - ov - bt

            let majorTick = min(7.0, bt * 0.44)
            let minorTick = min(3.8, bt * 0.25)

            var x = innerL + 4
            var idx = 0
            while x < innerR - 4 {
                let len: CGFloat = (idx % 5 == 0) ? majorTick : minorTick
                var p = Path()
                p.move(to: CGPoint(x: x, y: innerT)); p.addLine(to: CGPoint(x: x, y: innerT - len))
                p.move(to: CGPoint(x: x, y: innerB)); p.addLine(to: CGPoint(x: x, y: innerB + len))
                ctx.stroke(p, with: .color(Color.black.opacity(0.60)), lineWidth: idx % 5 == 0 ? 0.85 : 0.6)
                x += 3.5; idx += 1
            }

            var y = innerT + 4
            idx = 0
            while y < innerB - 4 {
                let len: CGFloat = (idx % 5 == 0) ? majorTick : minorTick
                var p = Path()
                p.move(to: CGPoint(x: innerL, y: y)); p.addLine(to: CGPoint(x: innerL - len, y: y))
                p.move(to: CGPoint(x: innerR, y: y)); p.addLine(to: CGPoint(x: innerR + len, y: y))
                ctx.stroke(p, with: .color(Color.black.opacity(0.60)), lineWidth: idx % 5 == 0 ? 0.85 : 0.6)
                y += 3.5; idx += 1
            }

            // 4. Eight recessed machined slotted steel screws (4 corners + 4 blade midpoints)
            let screwPoints: [(CGPoint, Double)] = [
                (CGPoint(x: ov + bt * 0.5, y: ov + bt * 0.5), -35),
                (CGPoint(x: w - ov - bt * 0.5, y: ov + bt * 0.5), 42),
                (CGPoint(x: ov + bt * 0.5, y: h - ov - bt * 0.5), 25),
                (CGPoint(x: w - ov - bt * 0.5, y: h - ov - bt * 0.5), -50),
                (CGPoint(x: w * 0.5, y: ov + bt * 0.46), 15),
                (CGPoint(x: w * 0.5, y: h - ov - bt * 0.46), -20),
                (CGPoint(x: ov + bt * 0.46, y: h * 0.5), 68),
                (CGPoint(x: w - ov - bt * 0.46, y: h * 0.5), -62)
            ]

            for (pt, angleDeg) in screwPoints {
                let r: CGFloat = min(4.2, bt * 0.30)
                let screwRect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                ctx.fill(
                    Path(ellipseIn: screwRect),
                    with: .radialGradient(
                        Gradient(colors: [Color(white: 0.90), Color(white: 0.50), Color(white: 0.25)]),
                        center: CGPoint(x: pt.x - 1.2, y: pt.y - 1.2),
                        startRadius: 0.4,
                        endRadius: r * 1.2
                    )
                )
                ctx.stroke(Path(ellipseIn: screwRect), with: .color(Color.black.opacity(0.75)), lineWidth: 0.8)

                let rad = angleDeg * Double.pi / 180.0
                let dx = cos(rad) * (r * 0.72)
                let dy = sin(rad) * (r * 0.72)
                var slot = Path()
                slot.move(to: CGPoint(x: pt.x - dx, y: pt.y - dy))
                slot.addLine(to: CGPoint(x: pt.x + dx, y: pt.y + dy))
                ctx.stroke(slot, with: .color(Color.black.opacity(0.82)), lineWidth: 1.1)
            }
        }
        .drawingGroup()
    }
}

// MARK: - Full-Width Sculpted Vernier Slider (-5 .. +5) with Fine Sub-Ticks & Curved Diamond-Knurled Silver Thumb

private struct PrecisionVernierSlider: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var value: Float
    let label: String
    var trackHeight: CGFloat = 34

    @State private var dragStartValue: Float?
    @State private var lastTickIndex: Int = 0
    @State private var wasAtZero: Bool = false
    @State private var boundaryRubberOffset: CGFloat = 0

    var body: some View {
        VStack(spacing: 2.5) {
            // Engraved -5 to +5 numbers + fine millimeter sub-ticks right above the milled track
            VStack(spacing: 2) {
                HStack(spacing: 0) {
                    ForEach(-5...5, id: \.self) { num in
                        let isNear = Int(value.rounded()) == num
                        Text(num > 0 ? "+\(num)" : "\(num)")
                            .font(.system(size: 10, weight: (isNear || num == 0) ? .bold : .regular, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(
                                num == 0
                                    ? PlataColors.crimsonReadout
                                    : (isNear ? Color.white : PlataColors.dimEngraving)
                            )
                            .frame(maxWidth: .infinity)
                    }
                }

                // Precision engraved vernier ruler sub-ticks
                Canvas { ctx, size in
                    let total = 50
                    for i in 0...total {
                        let x = 14 + (CGFloat(i) / CGFloat(total)) * (size.width - 28)
                        let isMajor = (i % 5 == 0)
                        let isZero = (i == total / 2)
                        let h: CGFloat = isZero ? 6.5 : (isMajor ? 5.0 : 2.8)
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: size.height - h))
                        p.addLine(to: CGPoint(x: x, y: size.height))
                        ctx.stroke(
                            p,
                            with: .color(isZero ? PlataColors.crimsonAccent : Color.white.opacity(isMajor ? 0.55 : 0.25)),
                            lineWidth: isZero ? 1.3 : (isMajor ? 0.9 : 0.6)
                        )
                    }
                }
                .frame(height: 7)
            }

            GeometryReader { geo in
                let thumbW: CGFloat = 48
                let trackW = max(geo.size.width - thumbW, 1)
                let normalized = CGFloat((value + 5.0) / 10.0)
                let thumbX = normalized * trackW + boundaryRubberOffset
                let isZero = abs(value) < 0.05

                ZStack(alignment: .leading) {
                    // Deeply milled horizontal black channel
                    Capsule()
                        .fill(Color.clear)
                        .frame(height: 11)
                        .cncRecessedWell(cornerRadius: 5.5)

                    // Center zero crimson notch mark inside channel
                    Rectangle()
                        .fill(PlataColors.crimsonAccent.opacity(isZero ? 1.0 : 0.72))
                        .frame(width: isZero ? 2.0 : 1.3, height: 11)
                        .offset(x: geo.size.width * 0.5 - 1.0)

                    // 3D Sculpted Curved Silver Thumb Cap with Diamond-Knurled Center Grip
                    HStack(spacing: 0) {
                        // Left curved satin-silver shoulder
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.58)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 11, height: 24)
                            .offset(x: 4)

                        // Center diamond-knurled machined steel grip
                        DiamondKnurledRoller(scrollOffset: 0)
                            .frame(width: 26, height: 24)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .stroke(Color.black.opacity(0.45), lineWidth: 0.8)
                            )

                        // Right curved satin-silver shoulder
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(LinearGradient(colors: [Color(white: 0.88), Color(white: 0.52)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 11, height: 24)
                            .offset(x: -4)
                    }
                    .frame(width: thumbW, height: 24)
                    .clipShape(Capsule())
                    .overlay {
                        Capsule()
                            .stroke(
                                isZero ? PlataColors.crimsonAccent.opacity(0.85) : Color.white.opacity(0.65),
                                lineWidth: 0.9
                            )
                    }
                    .shadow(color: .black.opacity(0.85), radius: 4, y: 2.5)
                    .offset(x: thumbX)
                }
                .frame(height: trackHeight)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if dragStartValue == nil {
                                dragStartValue = value
                                wasAtZero = abs(value) < 0.05
                                lastTickIndex = Int((value * 2.0).rounded())
                            }
                            let start = dragStartValue ?? value
                            let rawNext = start + Float((gesture.translation.width / trackW) * 10.0)

                            if !reduceMotion {
                                if rawNext < -5.0 {
                                    let overshoot = CGFloat(rawNext + 5.0) * 14
                                    boundaryRubberOffset = max(-5, PlataMotion.rubberBand(overshoot: overshoot, dimension: 24))
                                } else if rawNext > 5.0 {
                                    let overshoot = CGFloat(rawNext - 5.0) * 14
                                    boundaryRubberOffset = min(5, PlataMotion.rubberBand(overshoot: overshoot, dimension: 24))
                                } else {
                                    boundaryRubberOffset = 0
                                }
                            }

                            var clamped = min(max(rawNext, -5.0), 5.0)

                            if abs(clamped) <= 0.18 {
                                clamped = 0.0
                                if !wasAtZero {
                                    wasAtZero = true
                                    lastTickIndex = 0
                                    HapticEngine.shared.vernierZeroDetent()
                                    SoundEngine.shared.playVernierZero()
                                }
                            } else {
                                wasAtZero = false
                                let tick = Int((clamped * 2.0).rounded())
                                if tick != lastTickIndex {
                                    lastTickIndex = tick
                                    HapticEngine.shared.dialTick()
                                    SoundEngine.shared.playDetentTick()
                                }
                            }
                            value = (clamped * 10).rounded() / 10
                        }
                        .onEnded { _ in
                            dragStartValue = nil
                            withAnimation(PlataMotion.resolve(PlataMotion.snapSettle, reduceMotion: reduceMotion)) {
                                boundaryRubberOffset = 0
                            }
                        }
                )
                .onTapGesture(count: 2) {
                    HapticEngine.shared.vernierZeroDetent()
                    SoundEngine.shared.playVernierZero()
                    withAnimation(PlataMotion.resolve(PlataMotion.snapSettle, reduceMotion: reduceMotion)) {
                        value = 0.0
                    }
                }
            }
            .frame(height: trackHeight)
        }
        .accessibilityElement()
        .accessibilityLabel("\(label) 游标调节尺")
        .accessibilityValue(String(format: "%+.1f", value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(5.0, ((value + 0.5) * 10).rounded() / 10)
            case .decrement: value = max(-5.0, ((value - 0.5) * 10).rounded() / 10)
            @unknown default: break
            }
            HapticEngine.shared.dialTick()
        }
    }
}

private struct TrapezoidCone: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.width * 0.31, y: 0))
        p.addLine(to: CGPoint(x: rect.width * 0.69, y: 0))
        p.addLine(to: CGPoint(x: rect.width, y: rect.height))
        p.addLine(to: CGPoint(x: 0, y: rect.height))
        p.closeSubpath()
        return p
    }
}

// MARK: - Screen C — Contemporary Art Gallery Print & Exhibition Finishing Room (出片台)

// MARK: - Screen C: v2.8.0 Architectural Gallery Framing & Mounting Studio (Proposal C · 画廊自然光装裱室)

private enum PrintStudioTab: String {
    case mount = "MOUNT"
    case crop  = "CROP"
}

private enum PrintBannerTone {
    case info
    case success
    case error
}

private struct PrintRoomScreenView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var storeManager: StoreManager
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared

    let sourceImage: UIImage
    let previewTextures: SourceTextureCache
    let baseStock: FilmStock
    let filter: OpticalColorFilter
    let format: EaselFormat
    @Binding var params: DarkroomRecipeParams
    @Binding var exportPreset: PrintExportPreset
    @Binding var cropTransform: PrintCropTransform
    @Binding var showFilmInfo: Bool
    @Binding var showTonalSwatches: Bool
    @Binding var showBrandStamp: Bool
    @Binding var artistNote: String
    @Binding var showArtistNote: Bool
    let zoom: Float
    let pan: SIMD2<Float>
    let negativeGrainSeed: Float
    let isExposing: Bool
    let isPreparingShare: Bool
    let developingVeilOpacity: Double
    let printSavedBanner: String?
    var printSavedBannerTone: PrintBannerTone = .info
    let isLandscape: Bool
    let negativeIndex: Int
    let negativeCount: Int
    let negativeRevision: Int
    var isCurrentNegativeStarred: Bool = false
    var canToggleStarNegative: Bool = false
    var canDeleteNegative: Bool = false
    var activeNegativeID: String? = nil
    var isBusyLoadingNegative: Bool = false
    @Binding var pickerItem: PhotosPickerItem?
    let onStepNegative: (Int) -> Void
    var onToggleStarNegative: () -> Void = {}
    var onDeleteCurrentNegative: (String) -> Void = { _ in }
    let onBackToDarkroom: () -> Void
    let onBackToCamera: () -> Void
    let onExposePrint: (OrientedPrintSource?) -> Void
    let onRenderForShare: (OrientedPrintSource?) async -> UIImage?
    var onShareSheetDismissed: (_ completed: Bool) -> Void = { _ in }
    let onRequirePro: (Ag47PaywallContext) -> Void
    var onSwitchToFreeEmulsion: (() -> Void)? = nil

    @State private var activeTab: PrintStudioTab = .mount
    #if DEBUG
    @State private var isSpecAccordionOpen: Bool = (ProcessInfo.processInfo.environment["PLATA_OPEN_SPEC_DRAWER"] == "1")
    #else
    @State private var isSpecAccordionOpen: Bool = false
    #endif
    @State private var showNoteEditor: Bool = false
    @State private var pendingDeleteNegativeID: String? = nil
    @State private var pendingDeleteWasStarred: Bool = false
    @State private var shareImageItem: PrintRoomShareItem?
    @State private var shareDidComplete: Bool = false
    @State private var isAdjustingCrop: Bool = false
    @State private var dragStartPan: CGPoint? = nil
    @State private var pinchStartZoom: Float? = nil
    @State private var cachedOrientedSource: OrientedPrintSource?
    @State private var miniGrayThumb: UIImage? = nil

    // Gallery Studio Palette (Warm European Gallery Plaster Wall + Smoked Walnut / Espresso-Linen Workbench)
    private let galleryWallTop = Color(red: 49.0 / 255.0, green: 46.0 / 255.0, blue: 42.0 / 255.0)
    private let galleryWallMid = Color(red: 32.0 / 255.0, green: 30.0 / 255.0, blue: 28.0 / 255.0)
    private let galleryWallEdge = Color(red: 21.0 / 255.0, green: 20.0 / 255.0, blue: 18.0 / 255.0)
    private let workbenchBg = Color(red: 22.0 / 255.0, green: 20.0 / 255.0, blue: 18.0 / 255.0)
    private let workbenchWell = Color(red: 15.0 / 255.0, green: 14.0 / 255.0, blue: 13.0 / 255.0)
    private let warmIvory = Color(red: 234.0 / 255.0, green: 228.0 / 255.0, blue: 218.0 / 255.0)
    private let engravedMuted = Color(red: 154.0 / 255.0, green: 147.0 / 255.0, blue: 138.0 / 255.0)
    private let warmHairline = Color(red: 232.0 / 255.0, green: 222.0 / 255.0, blue: 206.0 / 255.0)

    private var activeMat: PrintMatStyle { params.effectiveMatStyle }
    private var resolvedRatio: CGFloat { cropTransform.resolvedRatio(baseFormat: format) }
    private var displaySourceImage: UIImage {
        cachedOrientedSource?.matching(sourceImage, transform: cropTransform) ?? sourceImage
    }

    private var mountPaperColor: Color {
        switch activeMat {
        case .obsidianMat:
            return Color(red: 18.0 / 255.0, green: 18.0 / 255.0, blue: 20.0 / 255.0)
        case .doubleRule:
            return Color(red: 245.0 / 255.0, green: 242.0 / 255.0, blue: 235.0 / 255.0)
        case .instantPlate:
            return Color(red: 244.0 / 255.0, green: 243.0 / 255.0, blue: 239.0 / 255.0)
        default:
            switch params.toning {
            case .silver:   return Color(red: 242.0 / 255.0, green: 242.0 / 255.0, blue: 244.0 / 255.0)
            case .selenium: return Color(red: 242.0 / 255.0, green: 240.0 / 255.0, blue: 239.0 / 255.0)
            case .warm:     return Color(red: 245.0 / 255.0, green: 241.0 / 255.0, blue: 236.0 / 255.0)
            }
        }
    }

    private var dmaxCarrierColor: Color {
        switch params.toning {
        case .silver:   return Color(red: 12.0 / 255.0, green: 12.0 / 255.0, blue: 13.0 / 255.0)
        case .selenium: return Color(red: 13.0 / 255.0, green: 11.0 / 255.0, blue: 15.0 / 255.0)
        case .warm:     return Color(red: 16.0 / 255.0, green: 13.0 / 255.0, blue: 10.0 / 255.0)
        }
    }

    private var todayStamp: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy.MM.dd"
        return df.string(from: Date())
    }

    private var displayedArtistNote: String { showArtistNote ? artistNote : "" }
    private var hasAnyPlaqueContent: Bool {
        activeMat.supportsExhibitionPlaque &&
        (showFilmInfo || showTonalSwatches || showBrandStamp || !displayedArtistNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private var effectiveAspectLabel: String {
        if cropTransform.aspect != .original {
            return cropTransform.aspect.rawValue
        }
        let base = format.rawValue
        if cropTransform.normalizedQuarterTurns % 2 == 1 {
            let parts = base.split(separator: ":")
            if parts.count == 2 { return "\(parts[1]):\(parts[0])" }
        }
        return base
    }

    private var cropSummaryReadout: String {
        let ratioLabel: String
        if cropTransform.aspect == .original {
            ratioLabel = effectiveAspectLabel
        } else {
            ratioLabel = "\(cropTransform.aspect.rawValue) \(cropTransform.aspect.socialHint)"
        }
        let degStr = abs(cropTransform.straightenDegrees) < 0.05
            ? "0°"
            : String(format: "%+.1f°", cropTransform.straightenDegrees)
        let rotPart = cropTransform.normalizedQuarterTurns > 0 ? " · \(cropTransform.normalizedQuarterTurns * 90)°" : ""
        return "\(ratioLabel) · \(degStr)\(rotPart)"
    }

    private var specCollapsedSummary: String {
        let plaquePart: String
        if !activeMat.supportsExhibitionPlaque {
            plaquePart = l10n.tr("无展签")
        } else if showFilmInfo || showTonalSwatches {
            plaquePart = l10n.tr("胶卷色卡")
        } else if showBrandStamp {
            plaquePart = "Ag47"
        } else if !displayedArtistNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            plaquePart = l10n.tr("个人署名")
        } else {
            plaquePart = l10n.tr("展签关")
        }
        let dualPart = (opticalPrefs.dualCardExportEnabled && storeManager.canExportRecipeCard) ? " · \(l10n.tr("配方卡"))" : ""
        return "\(plaquePart) · \(exportPreset.localizedLabel)\(dualPart)"
    }

    var body: some View {
        GeometryReader { rootGeo in
            if isLandscape {
                let rightConsoleWidth = min(max(rootGeo.size.width * 0.44, 364), 404)
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        topBar
                        galleryWallStage
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        LinearGradient(
                            colors: [
                                Color(red: 40.0 / 255.0, green: 37.0 / 255.0, blue: 34.0 / 255.0),
                                Color(red: 28.0 / 255.0, green: 26.0 / 255.0, blue: 24.0 / 255.0),
                                Color(red: 19.0 / 255.0, green: 18.0 / 255.0, blue: 17.0 / 255.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea(edges: [.leading, .top, .bottom])
                    )

                    landscapeFramingWorkbench(consoleWidth: rightConsoleWidth)
                        .frame(width: rightConsoleWidth)
                        .frame(maxHeight: .infinity)
                        .background(
                            LinearGradient(
                                colors: [Color(red: 25.0 / 255.0, green: 23.0 / 255.0, blue: 20.0 / 255.0), workbenchBg],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .ignoresSafeArea(edges: [.trailing, .top, .bottom])
                        )
                        .overlay(alignment: .leading) {
                            Rectangle().fill(warmHairline.opacity(0.14)).frame(width: 0.8)
                        }
                }
            } else {
                VStack(spacing: 0) {
                    topBar
                    galleryWallStage
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    framingWorkbenchConsole(compact: false)
                }
                .background {
                    ZStack(alignment: .top) {
                        LinearGradient(
                            colors: [
                                Color(red: 40.0 / 255.0, green: 37.0 / 255.0, blue: 34.0 / 255.0),
                                Color(red: 28.0 / 255.0, green: 26.0 / 255.0, blue: 24.0 / 255.0),
                                Color(red: 19.0 / 255.0, green: 18.0 / 255.0, blue: 17.0 / 255.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea()

                        DynamicIslandLampOverlay(
                            mode: .gallerySpotlight,
                            topSafeArea: rootGeo.safeAreaInsets.top
                        )
                    }
                }
            }
        }
        .background(galleryWallEdge.ignoresSafeArea())
        .onAppear {
            refreshOrientedSourceIfNeeded()
            generateMiniGrayThumbIfNeeded()
        }
        .onChange(of: cropTransform.normalizedQuarterTurns) { _, _ in
            refreshOrientedSourceIfNeeded()
            generateMiniGrayThumbIfNeeded()
        }
        .onChange(of: cropTransform.isFlippedHorizontal) { _, _ in
            refreshOrientedSourceIfNeeded()
            generateMiniGrayThumbIfNeeded()
        }
        .onChange(of: activeNegativeID) { _, next in
            closeNoteEditorIfOpen()
            if pendingDeleteNegativeID != next {
                pendingDeleteNegativeID = nil
            }
        }
        .onChange(of: isBusyLoadingNegative) { _, busy in
            if busy {
                pendingDeleteNegativeID = nil
            }
        }
        .onChange(of: negativeRevision) { _, _ in
            closeNoteEditorIfOpen()
            if pendingDeleteNegativeID != activeNegativeID {
                pendingDeleteNegativeID = nil
            }
            refreshOrientedSourceIfNeeded()
            generateMiniGrayThumbIfNeeded()
        }
        .onDisappear {
            closeNoteEditorIfOpen()
        }
        .sheet(item: $shareImageItem, onDismiss: {
            let completed = shareDidComplete
            shareDidComplete = false
            onShareSheetDismissed(completed)
        }) { item in
            PrintImageShareSheet(image: item.image) { completed in
                if completed {
                    shareDidComplete = true
                }
            }
            .presentationDetents([.medium, .large])
        }
        .alert(
            l10n.tr("移除当前底片？"),
            isPresented: Binding(
                get: { pendingDeleteNegativeID != nil },
                set: { if !$0 { pendingDeleteNegativeID = nil } }
            )
        ) {
            Button(l10n.tr("取消"), role: .cancel) {
                pendingDeleteNegativeID = nil
            }
            Button(l10n.tr("移除"), role: .destructive) {
                if let targetID = pendingDeleteNegativeID, targetID == activeNegativeID {
                    onDeleteCurrentNegative(targetID)
                }
                pendingDeleteNegativeID = nil
            }
        } message: {
            Text(l10n.tr(pendingDeleteWasStarred
                ? "该底片已加星标，移除后仅从 Ag47 底片库移除，不会删除系统相册中的原图。"
                : "仅从 Ag47 底片库移除，不会删除系统相册中的原图。"))
        }
    }

    private func refreshOrientedSourceIfNeeded() {
        guard cachedOrientedSource?.matching(sourceImage, transform: cropTransform) == nil else { return }
        cachedOrientedSource = OrientedPrintSource(source: sourceImage, transform: cropTransform)
    }

    private func generateMiniGrayThumbIfNeeded() {
        let base = displaySourceImage
        let targetSide: CGFloat = 120
        let sW = max(1, base.size.width)
        let sH = max(1, base.size.height)
        let scale = targetSide / min(sW, sH)
        let drawW = sW * scale
        let drawH = sH * scale
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        let img = UIGraphicsImageRenderer(size: CGSize(width: targetSide, height: targetSide), format: fmt).image { ctx in
            base.draw(in: CGRect(x: (targetSide - drawW) * 0.5, y: (targetSide - drawH) * 0.5, width: drawW, height: drawH))
        }
        miniGrayThumb = img
    }

    // MARK: - Top Engraved Gallery Header

    private var topBar: some View {
        ZStack {
            HStack(spacing: 6) {
                Circle()
                    .fill(PlataColors.crimsonAccent)
                    .frame(width: 5.5, height: 5.5)
                    .shadow(color: PlataColors.crimsonAccent.opacity(0.55), radius: 2.5)
                Text("Ag47 · \(l10n.tr("装裱室"))")
                    .font(.system(size: 12.5, weight: .bold))
                    .tracking(-0.35)
                    .foregroundStyle(warmIvory)
                    .shadow(color: .black.opacity(0.85), radius: 0.5, y: -0.5)
            }

            HStack {
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    closeNoteEditorIfOpen()
                    onBackToCamera()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(l10n.tr("相机"))
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(warmIvory.opacity(0.88))
                    .shadow(color: .black.opacity(0.85), radius: 0.5, y: -0.5)
                    .frame(minWidth: 64, minHeight: 38, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                let importPhotoLabel = l10n.t(.importPhoto)
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 12, weight: .medium))
                        Text(importPhotoLabel)
                            .font(.system(size: 12.5, weight: .medium))
                    }
                    .foregroundStyle(warmIvory.opacity(0.90))
                    .shadow(color: .black.opacity(0.85), radius: 0.5, y: -0.5)
                    .frame(minWidth: 64, minHeight: 38, alignment: .trailing)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(importPhotoLabel)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .frame(height: isLandscape ? 46 : 42)
        .background {
            if isLandscape {
                galleryWallTop.opacity(0.55)
                    .ignoresSafeArea(edges: [.leading, .top])
            }
        }
        .overlay(alignment: .bottom) {
            if isLandscape {
                Rectangle().fill(warmHairline.opacity(0.08)).frame(height: 0.6)
            }
        }
    }

    // MARK: - Warm European Gallery Plaster Wall Stage

    private var galleryWallStage: some View {
        GeometryReader { geo in
            ZStack {
                if isLandscape {
                    // Warm architectural European gallery plaster wall backdrop
                    LinearGradient(
                        colors: [
                            Color(red: 40.0 / 255.0, green: 37.0 / 255.0, blue: 34.0 / 255.0),
                            Color(red: 28.0 / 255.0, green: 26.0 / 255.0, blue: 24.0 / 255.0),
                            Color(red: 19.0 / 255.0, green: 18.0 / 255.0, blue: 17.0 / 255.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()

                    // Layered Dual-Cone Architectural Museum Wall-Wash Beam (Soft-feathered volumetric optics, zero hard polygon edges)
                    Canvas { ctx, size in
                        let topCx = size.width * 0.5
                        let lampY: CGFloat = 34
                        ctx.drawLayer { layer in
                            layer.addFilter(.blur(radius: 14))
                            // Outer soft museum wall-wash cone
                            var outerCone = Path()
                            outerCone.move(to: CGPoint(x: topCx - 16, y: lampY))
                            outerCone.addLine(to: CGPoint(x: topCx + 16, y: lampY))
                            outerCone.addLine(to: CGPoint(x: size.width * 0.96, y: size.height * 0.94))
                            outerCone.addLine(to: CGPoint(x: size.width * 0.04, y: size.height * 0.94))
                            outerCone.closeSubpath()
                            layer.fill(
                                outerCone,
                                with: .linearGradient(
                                    Gradient(stops: [
                                        .init(color: Color(red: 255.0 / 255.0, green: 238.0 / 255.0, blue: 204.0 / 255.0).opacity(0.24), location: 0.00),
                                        .init(color: Color(red: 248.0 / 255.0, green: 230.0 / 255.0, blue: 198.0 / 255.0).opacity(0.11), location: 0.38),
                                        .init(color: Color(red: 236.0 / 255.0, green: 220.0 / 255.0, blue: 192.0 / 255.0).opacity(0.03), location: 0.74),
                                        .init(color: Color.clear, location: 1.00)
                                    ]),
                                    startPoint: CGPoint(x: topCx, y: lampY),
                                    endPoint: CGPoint(x: topCx, y: size.height * 0.94)
                                )
                            )

                            // Inner focused warm-tungsten Fresnel optical hotspot cone (feathered into outer cone)
                            var innerCone = Path()
                            innerCone.move(to: CGPoint(x: topCx - 12, y: lampY))
                            innerCone.addLine(to: CGPoint(x: topCx + 12, y: lampY))
                            innerCone.addLine(to: CGPoint(x: size.width * 0.76, y: size.height * 0.76))
                            innerCone.addLine(to: CGPoint(x: size.width * 0.24, y: size.height * 0.76))
                            innerCone.closeSubpath()
                            layer.fill(
                                innerCone,
                                with: .linearGradient(
                                    Gradient(stops: [
                                        .init(color: Color(red: 255.0 / 255.0, green: 245.0 / 255.0, blue: 222.0 / 255.0).opacity(0.24), location: 0.00),
                                        .init(color: Color(red: 255.0 / 255.0, green: 236.0 / 255.0, blue: 202.0 / 255.0).opacity(0.09), location: 0.44),
                                        .init(color: Color.clear, location: 1.00)
                                    ]),
                                    startPoint: CGPoint(x: topCx, y: lampY),
                                    endPoint: CGPoint(x: topCx, y: size.height * 0.76)
                                )
                            )
                        }
                    }
                    .ignoresSafeArea(edges: [.leading, .bottom])
                    .allowsHitTesting(false)

                    RadialGradient(
                        colors: [
                            Color(red: 255.0 / 255.0, green: 240.0 / 255.0, blue: 208.0 / 255.0).opacity(0.20),
                            Color(red: 248.0 / 255.0, green: 232.0 / 255.0, blue: 200.0 / 255.0).opacity(0.06),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.5, y: 0.14),
                        startRadius: 4,
                        endRadius: max(geo.size.width, geo.size.height) * 0.62
                    )
                    .ignoresSafeArea(edges: [.leading, .bottom])
                    .allowsHitTesting(false)

                    // Sculpted German Architectural Museum Track Spotlight (landscape only; portrait uses Dynamic Island!)
                    GalleryTrackSpotlightFixture()
                        .frame(width: 152, height: 44)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .allowsHitTesting(false)
                }

                // Wall-hung Exhibition Print with generous architectural gallery wall breathing space
                let showStepper = negativeCount > 1
                let showBottomPill = showStepper || canToggleStarNegative || canDeleteNegative
                let isCompactStage = geo.size.height < 330
                let topStagePad: CGFloat = isLandscape ? (isCompactStage ? 30 : 38) : (isCompactStage ? 12 : 16)
                let botStagePad: CGFloat = showBottomPill ? (isCompactStage ? 32 : 36) : (isCompactStage ? 8 : 12)
                let maxW = max(140, geo.size.width - (isCompactStage ? 26 : 38))
                let maxH = max(110, geo.size.height - topStagePad - botStagePad)

                framedExhibitionPreview(maxW: maxW, maxH: maxH)
                    .padding(.top, topStagePad)
                    .padding(.bottom, botStagePad)

                // Subtle crop/straighten readout chip when in CROP tab or modified
                if activeTab == .crop || cropTransform.aspect != .original || abs(cropTransform.straightenDegrees) >= 0.05 || cropTransform.normalizedQuarterTurns > 0 {
                    Text(cropSummaryReadout)
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .tracking(0.4)
                        .foregroundStyle(warmIvory.opacity(0.76))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(workbenchWell.opacity(0.76), in: Capsule())
                        .overlay(Capsule().stroke(warmHairline.opacity(0.18), lineWidth: 0.6))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.top, 8)
                        .padding(.trailing, 12)
                        .allowsHitTesting(false)
                }

                // Architectural Negative Batch Stepper Pill (☆ | ‹ 1 / N › | 🗑)
                // Star sits left of the index and trash sits right of the index to prevent accidental deletion.
                if showBottomPill {
                    let clampedIdx = min(max(negativeIndex, 0), max(0, negativeCount - 1))
                    let starGold = Color(red: 232.0 / 255.0, green: 201.0 / 255.0, blue: 126.0 / 255.0)
                    HStack(spacing: 4) {
                        if canToggleStarNegative {
                            Button {
                                guard !isExposing, !isPreparingShare else { return }
                                onToggleStarNegative()
                            } label: {
                                Image(systemName: isCurrentNegativeStarred ? "star.fill" : "star")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(isCurrentNegativeStarred ? starGold : warmIvory.opacity(0.68))
                                    .frame(width: 28, height: 26)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(l10n.tr(isCurrentNegativeStarred ? "取消星标" : "标记星标"))

                            Rectangle()
                                .fill(warmHairline.opacity(0.22))
                                .frame(width: 0.6, height: 12)
                        }

                        if showStepper {
                            Button {
                                onStepNegative(-1)
                            } label: {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(clampedIdx > 0 ? warmIvory : engravedMuted.opacity(0.32))
                                    .frame(width: 24, height: 26)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Text("\(clampedIdx + 1) / \(negativeCount)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(warmIvory.opacity(0.88))

                            Button {
                                onStepNegative(1)
                            } label: {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(clampedIdx < negativeCount - 1 ? warmIvory : engravedMuted.opacity(0.32))
                                    .frame(width: 24, height: 26)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text("1 / 1")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(warmIvory.opacity(0.88))
                                .padding(.horizontal, 6)
                        }

                        if canDeleteNegative {
                            Rectangle()
                                .fill(warmHairline.opacity(0.22))
                                .frame(width: 0.6, height: 12)

                            Button {
                                guard !isExposing, !isPreparingShare, !isBusyLoadingNegative, canDeleteNegative, let id = activeNegativeID else { return }
                                HapticEngine.shared.keyClick()
                                pendingDeleteWasStarred = isCurrentNegativeStarred
                                pendingDeleteNegativeID = id
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(warmIvory.opacity(0.74))
                                    .frame(width: 28, height: 26)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(l10n.tr("从底片库移除"))
                        }
                    }
                    .padding(.horizontal, 6)
                    .background(workbenchWell.opacity(0.84), in: Capsule())
                    .overlay(Capsule().stroke(warmHairline.opacity(0.22), lineWidth: 0.7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 6)
                }

                if let printSavedBanner {
                    HStack(spacing: 6) {
                        switch printSavedBannerTone {
                        case .success:
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                        case .error:
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(PlataColors.crimsonAccent)
                        case .info:
                            Circle()
                                .fill(warmIvory.opacity(0.68))
                                .frame(width: 5, height: 5)
                        }
                        Text(printSavedBanner)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(warmIvory)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(workbenchWell.opacity(0.94), in: Capsule())
                    .overlay(Capsule().stroke(warmHairline.opacity(0.32), lineWidth: 0.8))
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 36)
                    .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 26, coordinateSpace: .global)
                    .onEnded { val in
                        guard negativeCount > 1, !isAdjustingCrop, val.startLocation.x > 28 else { return }
                        let srcW = max(1, displaySourceImage.size.width * displaySourceImage.scale)
                        let srcH = max(1, displaySourceImage.size.height * displaySourceImage.scale)
                        let canCropPan = (activeTab == .crop && cropTransform.canPan(srcAspect: srcW / srcH, targetRatio: resolvedRatio))
                        guard !canCropPan else { return }
                        if activeTab == .mount && cropTransform.canPan(srcAspect: srcW / srcH, targetRatio: resolvedRatio) {
                            // Even in mount tab, allow clear horizontal swipe when drag started outside crop or exceeds swipe threshold cleanly
                        }
                        let dx = val.translation.width
                        let dy = val.translation.height
                        if abs(dx) > 48 && abs(dx) > abs(dy) * 1.35 {
                            onStepNegative(dx < 0 ? 1 : -1)
                        }
                    }
            )
        }
    }

    @ViewBuilder
    private func framedExhibitionPreview(maxW: CGFloat, maxH: CGFloat) -> some View {
        let safeRatio = max(0.35, min(3.2, resolvedRatio))
        let uW: CGFloat = safeRatio >= 1.0 ? safeRatio : 1.0
        let uH: CGFloat = safeRatio >= 1.0 ? 1.0 : (1.0 / safeRatio)

        switch activeMat {
        case .fullBleed:
            let shortEdge = max(40, min(maxW / uW, maxH / uH))
            interactiveCroppedPhoto
                .frame(width: uW * shortEdge, height: uH * shortEdge)
                .shadow(color: .black.opacity(0.68), radius: 22, y: 12)

        case .filmStrip:
            let horizontalSprockets = safeRatio > 1.22
            let bandFrac: CGFloat = 0.145
            let endPadFrac: CGFloat = 0.035
            let cardUnitW = horizontalSprockets ? (uW + endPadFrac * 2) : (uW + bandFrac * 2)
            let cardUnitH = horizontalSprockets ? (uH + bandFrac * 2) : (uH + endPadFrac * 2)
            let shortEdge = max(40, min(maxW / cardUnitW, maxH / cardUnitH))
            let photoW = uW * shortEdge
            let photoH = uH * shortEdge
            let bandPx = bandFrac * shortEdge
            let endPadPx = endPadFrac * shortEdge

            Group {
                if horizontalSprockets {
                    VStack(spacing: 0) {
                        sprocketTrackHorizontal(top: true, bandHeight: bandPx)
                        interactiveCroppedPhoto
                            .frame(width: photoW, height: photoH)
                            .overlay(Rectangle().stroke(Color.white.opacity(0.10), lineWidth: 0.6))
                        sprocketTrackHorizontal(top: false, bandHeight: bandPx)
                    }
                    .padding(.horizontal, endPadPx)
                } else {
                    HStack(spacing: 0) {
                        sprocketTrackVertical(leading: true, bandWidth: bandPx)
                        interactiveCroppedPhoto
                            .frame(width: photoW, height: photoH)
                            .overlay(Rectangle().stroke(Color.white.opacity(0.10), lineWidth: 0.6))
                        sprocketTrackVertical(leading: false, bandWidth: bandPx)
                    }
                    .padding(.vertical, endPadPx)
                }
            }
            .frame(width: cardUnitW * shortEdge, height: cardUnitH * shortEdge)
            .background(Color(red: 11.0 / 255.0, green: 11.0 / 255.0, blue: 13.0 / 255.0))
            .overlay(Rectangle().stroke(Color.white.opacity(0.12), lineWidth: 0.6))
            .compositingGroup()
            .shadow(color: .black.opacity(0.75), radius: 24, y: 14)

        case .instantPlate:
            // Orientation-aware Instant Plate ("半张白底"):
            // Portrait photo (ratio < 0.96) -> generous ~42% white signature panel on the RIGHT;
            // Landscape / square photo (ratio >= 0.96) -> generous ~42% white signature panel on the BOTTOM.
            let isPortraitInstant = safeRatio < 0.96
            let thinFrac: CGFloat = 0.055
            let panelFrac: CGFloat = isPortraitInstant
                ? (uW * 0.78)
                : (uH * (safeRatio < 1.06 ? 0.68 : 0.78))
            let cardUnitW = isPortraitInstant ? (uW + thinFrac + panelFrac) : (uW + thinFrac * 2)
            let cardUnitH = isPortraitInstant ? (uH + thinFrac * 2) : (uH + thinFrac + panelFrac)
            let shortEdge = max(40, min(maxW / cardUnitW, maxH / cardUnitH))
            let photoW = uW * shortEdge
            let photoH = uH * shortEdge
            let thinPad = thinFrac * shortEdge
            let panelPx = panelFrac * shortEdge
            let cardW = cardUnitW * shortEdge
            let cardH = cardUnitH * shortEdge
            let plaqueScale = shortEdge / 220.0
            let pocketInset = max(0.8, shortEdge * 0.006)

            let recessedPhoto = interactiveCroppedPhoto
                .frame(width: max(1, photoW - pocketInset * 2), height: max(1, photoH - pocketInset * 2))
                .padding(pocketInset)
                .frame(width: photoW, height: photoH)
                .background(Color.black.opacity(0.24))
                .overlay(Rectangle().stroke(Color.black.opacity(0.30), lineWidth: max(0.6, 1.0 * plaqueScale)))

            Group {
                if isPortraitInstant {
                    HStack(alignment: .top, spacing: 0) {
                        recessedPhoto
                        if hasAnyPlaqueContent {
                            instantRightPanelPlaque(panelW: panelPx, photoH: photoH, scale: plaqueScale)
                        } else {
                            Color.clear.frame(width: panelPx, height: photoH)
                        }
                    }
                    .padding(.leading, thinPad)
                    .padding(.vertical, thinPad)
                } else {
                    VStack(alignment: .center, spacing: 0) {
                        recessedPhoto
                        if hasAnyPlaqueContent {
                            instantBottomPanelPlaque(photoW: photoW, panelH: panelPx, scale: plaqueScale)
                        } else {
                            Color.clear.frame(width: photoW, height: panelPx)
                        }
                    }
                    .padding(.top, thinPad)
                    .padding(.horizontal, thinPad)
                }
            }
            .frame(width: cardW, height: cardH, alignment: .topLeading)
            .background(mountPaperColor)
            .overlay(Rectangle().stroke(Color.white.opacity(0.42), lineWidth: 0.7))
            .compositingGroup()
            .shadow(color: .black.opacity(0.58), radius: 12, y: 7)
            .shadow(color: .black.opacity(0.74), radius: 30, y: 20)

        default:
            // Strict 1:1 WYSIWYG rigid-body proportions matching MonochromeEngine.applyExhibitionMount!
            // Expanding/collapsing the spec drawer scales the entire mounted card uniformly as one physical object,
            // preserving exact photo aspect ratio, border thickness ratios, and plaque geometry without any warping.
            let isDouble = (activeMat == .doubleRule)
            let isObsidian = (activeMat == .obsidianMat)
            let isFiled = (activeMat == .filedCarrier)
            let isSquareish = abs(safeRatio - 1.0) < 0.08
            let hasNote = !displayedArtistNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

            let sideFrac: CGFloat = {
                switch activeMat {
                case .doubleRule:   return 0.185
                case .obsidianMat:  return isSquareish ? 0.15 : 0.135
                default:            return isSquareish ? 0.15 : 0.13
                }
            }()
            let topFrac: CGFloat = sideFrac
            let bottomFrac: CGFloat = {
                switch activeMat {
                case .doubleRule:
                    let baseB = topFrac * 1.34
                    return hasAnyPlaqueContent ? max(baseB, hasNote ? 0.27 : 0.235) : baseB
                case .obsidianMat:
                    let baseB = topFrac * 1.36
                    return hasAnyPlaqueContent ? max(baseB, hasNote ? 0.245 : 0.205) : baseB
                default:
                    let mult: CGFloat = (safeRatio >= 1.45 || isSquareish) ? 1.38 : 1.35
                    let baseB = topFrac * mult
                    return hasAnyPlaqueContent ? max(baseB, hasNote ? 0.245 : 0.205) : baseB
                }
            }()

            let cardUnitW = uW + sideFrac * 2
            let cardUnitH = uH + topFrac + bottomFrac
            let shortEdge = max(40, min(maxW / cardUnitW, maxH / cardUnitH))
            let photoW = uW * shortEdge
            let photoH = uH * shortEdge
            let sidePad = sideFrac * shortEdge
            let topPad = topFrac * shortEdge
            let bottomPad = bottomFrac * shortEdge
            let cardW = cardUnitW * shortEdge
            let cardH = cardUnitH * shortEdge
            let plaqueScale = shortEdge / 220.0
            let carrierInset = isFiled ? max(2.0, shortEdge * 0.032) : 0

            VStack(spacing: 0) {
                interactiveCroppedPhoto
                    .frame(width: max(1, photoW - carrierInset * 2), height: max(1, photoH - carrierInset * 2))
                    .padding(carrierInset)
                    .frame(width: photoW, height: photoH)
                    .background(isFiled ? dmaxCarrierColor : Color.clear)
                    .overlay {
                        if activeMat == .museumMat {
                            Rectangle().stroke(Color.black.opacity(0.32), lineWidth: max(0.5, 0.8 * plaqueScale))
                        } else if isObsidian {
                            ZStack {
                                Rectangle().stroke(Color.white.opacity(0.34), lineWidth: max(0.5, 0.7 * plaqueScale))
                                Rectangle().stroke(Color.white.opacity(0.18), lineWidth: max(0.45, 0.6 * plaqueScale))
                                    .padding(-max(1.5, 4.0 * plaqueScale))
                            }
                        } else if isDouble {
                            ZStack {
                                Rectangle().stroke(Color.black.opacity(0.45), lineWidth: max(0.5, 0.8 * plaqueScale))
                                Rectangle().stroke(Color.black.opacity(0.22), lineWidth: max(0.45, 0.55 * plaqueScale))
                                    .padding(-max(1.4, 3.5 * plaqueScale))
                                Rectangle().stroke(Color.black.opacity(0.42), lineWidth: max(0.6, 1.0 * plaqueScale))
                                    .padding(-max(3.0, 7.5 * plaqueScale))
                            }
                        }
                    }

                if hasAnyPlaqueContent {
                    galleryPlaquePreview(isDarkMount: isObsidian, isInstantPlate: false, scale: plaqueScale)
                        .frame(width: photoW, height: bottomPad, alignment: .center)
                } else {
                    Spacer(minLength: 0)
                        .frame(width: photoW, height: bottomPad)
                }
            }
            .padding(.top, topPad)
            .padding(.horizontal, sidePad)
            .frame(width: cardW, height: cardH, alignment: .top)
            .background(mountPaperColor)
            .overlay(
                Rectangle()
                    .stroke(isObsidian ? Color.white.opacity(0.16) : Color.white.opacity(0.42), lineWidth: 0.7)
            )
            .compositingGroup()
            .shadow(color: .black.opacity(0.58), radius: 12, y: 7)
            .shadow(color: .black.opacity(0.74), radius: 30, y: 20)
        }
    }

    /// Complete, zero-clip vertical 135 sprocket strip (exact integer hole count centered symmetrically with safe end insets).
    private func sprocketTrackVertical(leading: Bool, bandWidth: CGFloat = 24) -> some View {
        let s = max(0.45, bandWidth / 24.0)
        return GeometryReader { geo in
            Canvas { ctx, size in
                let holeW: CGFloat = 10.5 * s
                let holeH: CGFloat = 7.8 * s
                let targetPitch: CGFloat = 15.0 * s
                let safeInset: CGFloat = holeH * 0.65
                let usable = max(holeH, size.height - safeInset * 2)
                let count = max(5, Int(floor((usable - holeH) / targetPitch)) + 1)
                let pitch = count > 1 ? (usable - holeH) / CGFloat(count - 1) : 0
                let cx = size.width * 0.5
                for i in 0..<count {
                    let y = safeInset + CGFloat(i) * pitch
                    let rect = CGRect(x: cx - holeW * 0.5, y: y, width: holeW, height: holeH)
                    let p = Path(roundedRect: rect, cornerRadius: 2.0 * s)
                    ctx.fill(p, with: .color(Color(red: 38.0 / 255.0, green: 38.0 / 255.0, blue: 41.0 / 255.0)))
                    ctx.stroke(p, with: .color(Color.white.opacity(0.18)), lineWidth: max(0.4, 0.55 * s))
                }
            }
        }
        .overlay(alignment: leading ? .trailing : .leading) {
            Text(leading ? "Ag47 \(baseStock.code) · 14A ▸" : "13A      14      14A")
                .font(.system(size: max(3.6, 5.5 * s), weight: .semibold, design: .monospaced))
                .tracking(0.6 * s)
                .foregroundStyle(Color(red: 214.0 / 255.0, green: 152.0 / 255.0, blue: 62.0 / 255.0).opacity(0.88))
                .fixedSize()
                .rotationEffect(.degrees(leading ? -90 : 90))
                .offset(x: (leading ? 7 : -7) * s)
        }
        .frame(width: bandWidth)
    }

    /// Complete, zero-clip horizontal 135 sprocket strip (exact integer hole count centered symmetrically with safe end insets).
    private func sprocketTrackHorizontal(top: Bool, bandHeight: CGFloat = 24) -> some View {
        let s = max(0.45, bandHeight / 24.0)
        return GeometryReader { geo in
            Canvas { ctx, size in
                let holeW: CGFloat = 8.2 * s
                let holeH: CGFloat = 10.5 * s
                let targetPitch: CGFloat = 15.5 * s
                let safeInset: CGFloat = holeW * 0.65
                let usable = max(holeW, size.width - safeInset * 2)
                let count = max(6, Int(floor((usable - holeW) / targetPitch)) + 1)
                let pitch = count > 1 ? (usable - holeW) / CGFloat(count - 1) : 0
                let cy = size.height * 0.5
                for i in 0..<count {
                    let x = safeInset + CGFloat(i) * pitch
                    let rect = CGRect(x: x, y: cy - holeH * 0.5, width: holeW, height: holeH)
                    let p = Path(roundedRect: rect, cornerRadius: 2.0 * s)
                    ctx.fill(p, with: .color(Color(red: 38.0 / 255.0, green: 38.0 / 255.0, blue: 41.0 / 255.0)))
                    ctx.stroke(p, with: .color(Color.white.opacity(0.18)), lineWidth: max(0.4, 0.55 * s))
                }
            }
        }
        .overlay(alignment: top ? .bottomLeading : .topLeading) {
            Text(top ? "Ag47 \(baseStock.code) · 14A ▸" : "13A      14      14A")
                .font(.system(size: max(3.6, 5.5 * s), weight: .semibold, design: .monospaced))
                .tracking(0.8 * s)
                .foregroundStyle(Color(red: 214.0 / 255.0, green: 152.0 / 255.0, blue: 62.0 / 255.0).opacity(0.88))
                .padding(.leading, 10 * s)
                .offset(y: (top ? 1 : -1) * s)
        }
        .frame(height: bandHeight)
    }

    /// Live WYSIWYG cropped, straightened, panned & zoomed monochrome photo inside the active frame window.
    /// Sizes the inner Metal viewport to the true aspect-fill cover box (w * coverW, h * coverH) so 1-finger
    /// dragging works immediately upon picking any new aspect ratio (e.g. 3:4 -> 1:1 / 16:9 / 9:16) with
    /// zero black edges and 100% pixel-exact parity with `MonochromeEngine.transformNegativeForPrint`.
    private var interactiveCroppedPhoto: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = max(1, geo.size.height)
            let effZoom = max(1.0, min(3.0, cropTransform.cropZoom))
            let rotScale = cropTransform.straightenAutoScale(for: resolvedRatio)
            let srcW = max(1, displaySourceImage.size.width * displaySourceImage.scale)
            let srcH = max(1, displaySourceImage.size.height * displaySourceImage.scale)
            let srcAspect = srcW / srcH
            let canDragPhoto = (activeTab == .crop)
            let glPan = cropTransform.previewShaderPan(srcAspect: srcAspect, targetRatio: resolvedRatio)

            ZStack {
                MonochromeMetalView(
                    sourceImage: displaySourceImage,
                    frameBridge: nil,
                    sourceCache: previewTextures,
                    config: MonochromeRenderConfig(
                        params: params,
                        filter: filter,
                        bypassRaw: false,
                        zoom: effZoom,
                        pan: glPan,
                        grainSeed: negativeGrainSeed,
                        maxAutoGain: opticalPrefs.activeMaxAutoGain,
                        useSpectralLUT: opticalPrefs.spectralEngineEnabled,
                        showZoneMap: false,
                        dodgeBurnPrimitives: [],
                        showDodgeBurnMask: false
                    )
                )
                .frame(width: w, height: h)
                .scaleEffect(rotScale)
                .rotationEffect(.degrees(cropTransform.straightenDegrees))

                Color(red: 236.0 / 255.0, green: 234.0 / 255.0, blue: 228.0 / 255.0)
                    .opacity(developingVeilOpacity)
                    .allowsHitTesting(false)

                // Whisper-quiet rule-of-thirds crop guide shown while actively dragging or straightening
                if isAdjustingCrop || (activeTab == .crop && abs(cropTransform.straightenDegrees) > 0.05) {
                    Canvas { ctx, size in
                        var p = Path()
                        for i in 1...2 {
                            let x = size.width * CGFloat(i) / 3.0
                            p.move(to: CGPoint(x: x, y: 0))
                            p.addLine(to: CGPoint(x: x, y: size.height))
                            let y = size.height * CGFloat(i) / 3.0
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: size.width, y: y))
                        }
                        ctx.stroke(p, with: .color(Color.white.opacity(0.36)), lineWidth: 0.7)
                    }
                    .allowsHitTesting(false)
                }
            }
            .frame(width: w, height: h)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { val in
                        guard canDragPhoto else { return }
                        if dragStartPan == nil {
                            let curClamped = cropTransform.clampedPan(srcAspect: srcAspect, targetRatio: resolvedRatio)
                            dragStartPan = CGPoint(x: CGFloat(curClamped.x), y: CGFloat(curClamped.y))
                            isAdjustingCrop = true
                        }
                        let start = dragStartPan ?? .zero
                        var candidate = cropTransform
                        candidate.cropPanX = Float(start.x + val.translation.width / w)
                        candidate.cropPanY = Float(start.y + val.translation.height / h)
                        let clamped = candidate.clampedPan(srcAspect: srcAspect, targetRatio: resolvedRatio)
                        cropTransform.cropPanX = clamped.x
                        cropTransform.cropPanY = clamped.y
                    }
                    .onEnded { _ in
                        dragStartPan = nil
                        isAdjustingCrop = false
                    }
            )
            .simultaneousGesture(
                MagnificationGesture()
                    .onChanged { mag in
                        guard activeTab == .crop else { return }
                        if pinchStartZoom == nil {
                            pinchStartZoom = cropTransform.cropZoom
                            isAdjustingCrop = true
                        }
                        let base = pinchStartZoom ?? 1.0
                        let nextZoom = min(max(base * Float(mag), 1.0), 3.0)
                        var candidate = cropTransform
                        candidate.cropZoom = nextZoom
                        let clamped = candidate.clampedPan(srcAspect: srcAspect, targetRatio: resolvedRatio)
                        cropTransform.cropZoom = nextZoom
                        cropTransform.cropPanX = clamped.x
                        cropTransform.cropPanY = clamped.y
                    }
                    .onEnded { _ in
                        pinchStartZoom = nil
                        isAdjustingCrop = false
                    }
            )
        }
    }

    /// Contemporary Gallery Plaque: ZERO HI/SH/GR/GN recipe parameters!
    /// Left cluster pairs clean Film Stock + Date TOGETHER WITH the 7-Step Silver-Gelatin Tonal Swatch Strip;
    /// Right side displays a BOLD, prominent 2-line-tall crimson dot + Ag47 archival signature!
    /// Editorial right-side white signature panel for Portrait Instant Plate (竖图 -> 右边白).
    private func instantRightPanelPlaque(panelW: CGFloat, photoH: CGFloat, scale: CGFloat) -> some View {
        let s = max(0.36, min(1.35, scale))
        let inkPrimary = Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 31.0 / 255.0)
        let inkSecondary = Color(red: 98.0 / 255.0, green: 98.0 / 255.0, blue: 104.0 / 255.0)
        let trimmedNote = displayedArtistNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let inset = max(6.0, 15.0 * s)

        return VStack(alignment: .trailing, spacing: 0) {
            if showFilmInfo || showTonalSwatches {
                VStack(alignment: .trailing, spacing: 3.2 * s) {
                    if showFilmInfo {
                        Text(baseStock.code)
                            .font(.system(size: max(4.6, 8.2 * s), weight: .semibold, design: .monospaced))
                            .tracking(0.65 * s)
                            .foregroundStyle(inkPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        let filterPart = filter == .off ? "" : "\(filter.rawValue) · "
                        Text("\(filterPart)\(params.toning.rawValue)")
                            .font(.system(size: max(4.0, 6.8 * s), weight: .medium, design: .monospaced))
                            .tracking(0.55 * s)
                            .foregroundStyle(inkSecondary)
                            .lineLimit(1)
                        Text(todayStamp)
                            .font(.system(size: max(3.8, 6.2 * s), weight: .regular, design: .monospaced))
                            .foregroundStyle(inkSecondary)
                            .lineLimit(1)
                    }
                    if showTonalSwatches {
                        HStack(spacing: max(0.6, 1.1 * s)) {
                            ForEach(Array(ExhibitionPlaqueSpec.swatchColors(for: params.toning, stockCode: baseStock.code).enumerated()), id: \.offset) { _, uiColor in
                                Rectangle()
                                    .fill(Color(uiColor))
                                    .frame(width: 7.4 * s, height: 5.2 * s)
                                    .overlay(Rectangle().stroke(inkPrimary.opacity(0.18), lineWidth: max(0.3, 0.4 * s)))
                            }
                        }
                        .padding(.top, 2.0 * s)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }

            Spacer(minLength: 4 * s)

            if !trimmedNote.isEmpty {
                Text("“\(trimmedNote)”")
                    .font(.custom("Georgia-Italic", size: max(5.2, 9.2 * s)))
                    .foregroundStyle(inkPrimary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.vertical, 4 * s)
                Spacer(minLength: 4 * s)
            }

            if showBrandStamp {
                HStack {
                    Spacer(minLength: 0)
                    HStack(alignment: .center, spacing: 3.8 * s) {
                        Circle()
                            .fill(PlataColors.crimsonAccent)
                            .frame(width: 5.6 * s, height: 5.6 * s)
                        Text("Ag47")
                            .font(.system(size: max(7.4, 14.6 * s), weight: .bold))
                            .tracking(-0.4 * s)
                            .foregroundStyle(inkPrimary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(.leading, inset)
        .padding(.trailing, inset)
        .padding(.top, max(4.0, 10.0 * s))
        .padding(.bottom, max(2.0, 4.0 * s))
        .frame(width: panelW, height: photoH, alignment: .topTrailing)
    }

    /// Editorial bottom white signature panel for Landscape/Square Instant Plate (横图/方图 -> 底下白).
    private func instantBottomPanelPlaque(photoW: CGFloat, panelH: CGFloat, scale: CGFloat) -> some View {
        let s = max(0.36, min(1.35, scale))
        let inkPrimary = Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 31.0 / 255.0)
        let inkSecondary = Color(red: 98.0 / 255.0, green: 98.0 / 255.0, blue: 104.0 / 255.0)
        let trimmedNote = displayedArtistNote.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 4 * s)
            if !trimmedNote.isEmpty {
                Text("“\(trimmedNote)”")
                    .font(.custom("Georgia-Italic", size: max(5.4, 10.0 * s)))
                    .foregroundStyle(inkPrimary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 4 * s)
            }
            HStack(alignment: .bottom, spacing: 6 * s) {
                VStack(alignment: .leading, spacing: 2.8 * s) {
                    if showFilmInfo {
                        let filterPart = filter == .off ? "" : " · \(filter.rawValue)"
                        Text("\(baseStock.code)\(filterPart) · \(params.toning.rawValue)")
                            .font(.system(size: max(4.4, 7.8 * s), weight: .semibold, design: .monospaced))
                            .tracking(0.65 * s)
                            .foregroundStyle(inkPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }
                    if showFilmInfo || showTonalSwatches {
                        HStack(spacing: 5.0 * s) {
                            if showFilmInfo {
                                Text(todayStamp)
                                    .font(.system(size: max(3.8, 6.2 * s), weight: .regular, design: .monospaced))
                                    .foregroundStyle(inkSecondary)
                                    .lineLimit(1)
                            }
                            if showTonalSwatches {
                                HStack(spacing: max(0.6, 1.1 * s)) {
                                    ForEach(Array(ExhibitionPlaqueSpec.swatchColors(for: params.toning, stockCode: baseStock.code).enumerated()), id: \.offset) { _, uiColor in
                                        Rectangle()
                                            .fill(Color(uiColor))
                                            .frame(width: 7.6 * s, height: 5.4 * s)
                                            .overlay(Rectangle().stroke(inkPrimary.opacity(0.18), lineWidth: max(0.3, 0.4 * s)))
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if showBrandStamp {
                    HStack(alignment: .center, spacing: 3.8 * s) {
                        Circle()
                            .fill(PlataColors.crimsonAccent)
                            .frame(width: 5.6 * s, height: 5.6 * s)
                        Text("Ag47")
                            .font(.system(size: max(7.4, 14.6 * s), weight: .bold))
                            .tracking(-0.4 * s)
                            .foregroundStyle(inkPrimary)
                            .lineLimit(1)
                    }
                    .offset(y: -1.2 * s)
                }
            }
            .padding(.bottom, max(6.0, 14.0 * s))
        }
        .frame(width: photoW, height: panelH, alignment: .bottomLeading)
    }

    private func galleryPlaquePreview(isDarkMount: Bool, isInstantPlate: Bool = false, scale: CGFloat = 1.0) -> some View {
        let s = max(0.38, min(1.35, scale))
        let inkPrimary = isDarkMount
            ? Color(red: 232.0 / 255.0, green: 228.0 / 255.0, blue: 221.0 / 255.0)
            : Color(red: 28.0 / 255.0, green: 28.0 / 255.0, blue: 31.0 / 255.0)
        let inkSecondary = isDarkMount
            ? Color(red: 158.0 / 255.0, green: 154.0 / 255.0, blue: 147.0 / 255.0)
            : Color(red: 98.0 / 255.0, green: 98.0 / 255.0, blue: 104.0 / 255.0)
        let trimmedNote = displayedArtistNote.trimmingCharacters(in: .whitespacesAndNewlines)

        return VStack(spacing: 4.5 * s) {
            if !isInstantPlate {
                Rectangle()
                    .fill(inkPrimary.opacity(0.14))
                    .frame(height: max(0.45, 0.6 * s))
            }

            HStack(alignment: .bottom, spacing: 6 * s) {
                VStack(alignment: .leading, spacing: 2.6 * s) {
                    if showFilmInfo {
                        let filterPart = filter == .off ? "" : " · \(filter.rawValue)"
                        Text("\(baseStock.code)\(filterPart) · \(params.toning.rawValue)")
                            .font(.system(size: max(4.2, 7.6 * s), weight: .semibold, design: .monospaced))
                            .tracking(0.65 * s)
                            .foregroundStyle(inkPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }
                    if showFilmInfo || showTonalSwatches {
                        HStack(spacing: 5.0 * s) {
                            if showFilmInfo {
                                Text(todayStamp)
                                    .font(.system(size: max(3.8, 6.2 * s), weight: .regular, design: .monospaced))
                                    .foregroundStyle(inkSecondary)
                                    .lineLimit(1)
                            }
                            if showTonalSwatches {
                                HStack(spacing: max(0.6, 1.1 * s)) {
                                    ForEach(Array(ExhibitionPlaqueSpec.swatchColors(for: params.toning, stockCode: baseStock.code).enumerated()), id: \.offset) { _, uiColor in
                                        Rectangle()
                                            .fill(Color(uiColor))
                                            .frame(width: 7.6 * s, height: 5.4 * s)
                                            .overlay(Rectangle().stroke(inkPrimary.opacity(0.18), lineWidth: max(0.3, 0.4 * s)))
                                    }
                                }
                            }
                        }
                    }
                    if !trimmedNote.isEmpty {
                        Text("“\(trimmedNote)”")
                            .font(.custom("Georgia-Italic", size: max(4.8, 8.6 * s)))
                            .foregroundStyle(inkPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.top, 0.8 * s)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Bottom-right Ag47 signature: tight Swiss-German geometric sans logotype, flush-bottom aligned!
                if showBrandStamp {
                    HStack(alignment: .center, spacing: 3.8 * s) {
                        Circle()
                            .fill(PlataColors.crimsonAccent)
                            .frame(width: 5.4 * s, height: 5.4 * s)
                        Text("Ag47")
                            .font(.system(size: max(7.2, 14.2 * s), weight: .bold))
                            .tracking(-0.4 * s)
                            .foregroundStyle(inkPrimary)
                            .lineLimit(1)
                    }
                    .offset(y: -1.2 * s)
                }
            }
        }
    }

    // MARK: - Bespoke Landscape 3-Zone Architectural Framing Workbench (Pinned Header | 4×2 Specimen Grid | Pinned EXPOSE Dock)

    private func landscapeFramingWorkbench(consoleWidth: CGFloat) -> some View {
        let hPad: CGFloat = 14
        return VStack(spacing: 0) {
            // Zone 1: Fixed Top Control Header aligned cleanly with left gallery topBar (46pt)
            workbenchHeaderRow(hPad: hPad, isLandscapeBar: true)
                .frame(height: 46)
                .background(
                    galleryWallTop.opacity(0.32)
                        .ignoresSafeArea(edges: [.trailing, .top])
                )
                .overlay(alignment: .bottom) {
                    Rectangle().fill(warmHairline.opacity(0.09)).frame(height: 0.6)
                }

            // Zone 2: Vertically Balanced Center Workspace (all 7 archival frames visible at once in 4×2 grid, scrolls only if spec drawer opens)
            GeometryReader { centerGeo in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 12) {
                        Spacer(minLength: 4)

                        if activeTab == .mount {
                            landscapeSpecimenGridTray(hPad: hPad)
                        } else {
                            cropAndRotateWorkbench(hPad: hPad)
                        }

                        specAccordionSection(hPad: hPad)

                        Spacer(minLength: 4)
                    }
                    .frame(minHeight: centerGeo.size.height)
                }
            }

            // Zone 3: Fixed Bottom Ergonomic Action Dock (Right-thumb Share + Crimson EXPOSE)
            VStack(spacing: 0) {
                Rectangle()
                    .fill(warmHairline.opacity(0.11))
                    .frame(height: 0.6)
                bottomActionDock(hPad: hPad, shareWidth: 106)
                    .padding(.top, 10)
                    .padding(.bottom, 10)
            }
            .background(
                LinearGradient(
                    colors: [Color(red: 25.0 / 255.0, green: 22.0 / 255.0, blue: 20.0 / 255.0), workbenchWell],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea(edges: [.trailing, .bottom])
            )
        }
    }

    private func landscapeSpecimenGridTray(hPad: CGFloat) -> some View {
        let styles = PrintMatStyle.allCases
        let row1 = Array(styles.prefix(4))
        let row2 = Array(styles.dropFirst(4))
        return VStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(row1) { style in
                    specimenCellButton(style: style, thumbW: 58, thumbH: 64)
                        .frame(maxWidth: .infinity)
                }
            }
            HStack(spacing: 0) {
                ForEach(row2) { style in
                    specimenCellButton(style: style, thumbW: 58, thumbH: 64)
                        .frame(maxWidth: .infinity)
                }
                // 8th balanced architectural archival plate cell: displays live stock/toning & toggles Spec Drawer
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        isSpecAccordionOpen.toggle()
                        if !isSpecAccordionOpen { closeNoteEditorIfOpen() }
                    }
                } label: {
                    VStack(spacing: 5) {
                        VStack(spacing: 4) {
                            HStack(spacing: 3) {
                                Circle()
                                    .fill(PlataColors.crimsonAccent)
                                    .frame(width: 4, height: 4)
                                Text("Ag47")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(warmIvory.opacity(0.90))
                            }
                            Rectangle()
                                .fill(warmHairline.opacity(0.16))
                                .frame(width: 34, height: 0.6)
                            Text(baseStock.code)
                                .font(.system(size: 7.2, weight: .bold, design: .monospaced))
                                .foregroundStyle(warmIvory.opacity(0.82))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Text("\(params.toning.localizedTitle) · \(effectiveAspectLabel)")
                                .font(.system(size: 7.0, weight: .medium))
                                .foregroundStyle(engravedMuted)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 4)
                        .frame(width: 58, height: 64)
                        .background(workbenchWell.opacity(0.92), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(warmHairline.opacity(isSpecAccordionOpen ? 0.36 : 0.16), lineWidth: 0.7)
                        )

                        Text(l10n.tr("规格签"))
                            .font(.system(size: 9.5, weight: isSpecAccordionOpen ? .semibold : .regular))
                            .tracking(0.3)
                            .foregroundStyle(isSpecAccordionOpen ? warmIvory : engravedMuted)
                            .lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 10)
        .cncRecessedWell(cornerRadius: 12)
        .padding(.horizontal, hPad)
    }

    private func specimenCellButton(style: PrintMatStyle, thumbW: CGFloat, thumbH: CGFloat) -> some View {
        let isSel = (activeMat == style)
        return Button {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                params.matStyle = style
                params.addDarkroomBorder = (style != .fullBleed)
                opticalPrefs.printMatStyle = style
                closeNoteEditorIfOpen()
            }
        } label: {
            VStack(spacing: 5) {
                miniatureSpecimenThumb(style: style, isSelected: isSel)
                    .frame(width: thumbW, height: thumbH)
                HStack(spacing: 3) {
                    if isSel {
                        Circle()
                            .fill(PlataColors.crimsonAccent)
                            .frame(width: 3.5, height: 3.5)
                    }
                    Text(style.shortZh)
                        .font(.system(size: 9.6, weight: isSel ? .semibold : .regular))
                        .tracking(0.2)
                        .foregroundStyle(isSel ? warmIvory : engravedMuted)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Smoked-Walnut / Dark-Linen Framing Workbench Console (Portrait)

    private func framingWorkbenchConsole(compact: Bool) -> some View {
        let hPad: CGFloat = compact ? 12 : 16
        return VStack(spacing: 11) {
            workbenchHeaderRow(hPad: hPad, isLandscapeBar: false)
                .padding(.top, 10)
                .padding(.bottom, 2)

            // High-Frequency Active Workspace (MOUNT 7-Specimen Tray OR CROP/ROTATE Bench)
            if activeTab == .mount {
                sevenSpecimenFrameTray
            } else {
                cropAndRotateWorkbench(hPad: hPad)
            }

            specAccordionSection(hPad: hPad)

            bottomActionDock(hPad: hPad, shareWidth: compact ? 104 : 114)
                .padding(.bottom, 12)
        }
        .background {
            if !compact {
                ZStack(alignment: .top) {
                    LinearGradient(
                        colors: [Color(red: 27.0 / 255.0, green: 24.0 / 255.0, blue: 21.0 / 255.0), workbenchBg],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea(edges: .bottom)
                    Rectangle()
                        .fill(warmHairline.opacity(0.15))
                        .frame(height: 0.8)
                }
            }
        }
    }

    private func workbenchHeaderRow(hPad: CGFloat, isLandscapeBar: Bool) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                workbenchTabButton(tab: .mount, title: l10n.tr("装帧版式"))
                workbenchTabButton(tab: .crop, title: l10n.tr("裁切旋转"))
            }
            .padding(3)
            .cncRecessedWell(cornerRadius: 9)

            Spacer(minLength: 4)

            Button {
                HapticEngine.shared.switchSnap()
                SoundEngine.shared.playSwitchSnap()
                closeNoteEditorIfOpen()
                onBackToDarkroom()
            } label: {
                HStack(spacing: 6) {
                    CrimsonPilotDot(size: 5.5, glow: false, concave: true)
                    Text(l10n.tr("暗房精修"))
                        .font(.system(size: isLandscapeBar ? 12.0 : 12.5, weight: .bold))
                        .tracking(0.35)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .foregroundStyle(Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color(red: 40.0 / 255.0, green: 42.0 / 255.0, blue: 46.0 / 255.0))
                }
                .padding(.horizontal, isLandscapeBar ? 11 : 13)
                .frame(height: isLandscapeBar ? 34 : 36)
                .background(
                    LinearGradient(
                        colors: [Color(white: 0.92), Color(white: 0.80), Color(white: 0.70)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.92), Color.black.opacity(0.50)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.0
                        )
                )
                .shadow(color: .black.opacity(0.60), radius: 5, y: 2.5)
            }
            .buttonStyle(MachinedButtonStyle())
            .accessibilityLabel(l10n.tr("进入银盐暗房精修"))
        }
        .padding(.horizontal, hPad)
    }

    private func specAccordionSection(hPad: CGFloat) -> some View {
        VStack(spacing: 0) {
            Button {
                HapticEngine.shared.keyClick()
                SoundEngine.shared.playFilterClick()
                withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                    isSpecAccordionOpen.toggle()
                    if !isSpecAccordionOpen { closeNoteEditorIfOpen() }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(l10n.tr("展签与输出规格"))
                        .font(.system(size: 11, weight: .medium))
                        .tracking(0.6)
                        .foregroundStyle(warmIvory.opacity(0.86))
                    Spacer(minLength: 8)
                    Text(specCollapsedSummary)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .tracking(0.4)
                        .foregroundStyle(engravedMuted)
                        .lineLimit(1)
                    Image(systemName: isSpecAccordionOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(engravedMuted)
                }
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(SculptedKeyBackground(cornerRadius: 8, isDepressed: isSpecAccordionOpen))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(warmHairline.opacity(isSpecAccordionOpen ? 0.30 : 0.16), lineWidth: 0.8)
                )
            }
            .buttonStyle(MachinedButtonStyle(pressedScale: 0.985, pressTravelY: 0.6))

            if isSpecAccordionOpen {
                expandedSpecDrawerContent
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, hPad)
    }

    private func bottomActionDock(hPad: CGFloat, shareWidth: CGFloat) -> some View {
        let camComboLock = storeManager.lockedCameraComboContext(stock: baseStock, filter: filter)
        let printLockCtx = camComboLock
            ?? storeManager.lockedPrintExportContext(
                matStyle: activeMat,
                showBrandStamp: showBrandStamp,
                dualCardExport: opticalPrefs.dualCardExportEnabled && storeManager.canExportRecipeCard,
                artistNote: displayedArtistNote
            )
        let lockedParts: [String] = {
            var parts: [String] = []
            if !baseStock.isCustom && !storeManager.isStockUnlocked(baseStock.id) {
                parts.append(baseStock.code)
            }
            if !storeManager.isFilterUnlocked(filter) {
                parts.append(filter.rawValue)
            }
            return parts
        }()

        return VStack(spacing: 7) {
            if camComboLock != nil && !lockedParts.isEmpty, let switchFree = onSwitchToFreeEmulsion {
                HStack(spacing: 7) {
                    Ag47ProMicroBadge(compact: true)
                    Text(l10n.trf("当前底片含 Ag+ 效果（%@）", lockedParts.joined(separator: " · ")))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(white: 0.82))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Button {
                        switchFree()
                    } label: {
                        Text(l10n.tr("切回免费卷"))
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14), in: Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.6))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0).opacity(0.28), lineWidth: 0.7)
                )
            }

            HStack(spacing: 10) {
                Button {
                    HapticEngine.shared.keyClick()
                    Task {
                        if let rendered = await onRenderForShare(cachedOrientedSource) {
                            await MainActor.run {
                                shareDidComplete = false
                                shareImageItem = PrintRoomShareItem(image: rendered)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if isPreparingShare {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .tint(warmIvory)
                                .scaleEffect(0.75)
                        } else {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 12.5, weight: .bold))
                        }
                        Text(isPreparingShare ? l10n.tr("生成中") : l10n.tr("分享"))
                            .font(.system(size: 13, weight: .semibold))
                            .tracking(0.5)
                    }
                    .foregroundStyle(warmIvory)
                    .frame(width: shareWidth, height: 46)
                    .background(SculptedKeyBackground(cornerRadius: 9))
                    .padding(2.5)
                    .cncRecessedWell(cornerRadius: 11)
                }
                .buttonStyle(MachinedButtonStyle(pressedScale: 0.96, pressTravelY: 1.0))
                .disabled(isPreparingShare || isExposing || isBusyLoadingNegative)

                Button {
                    onExposePrint(cachedOrientedSource)
                } label: {
                    HStack(spacing: 8) {
                        if isExposing {
                            ProgressView()
                                .progressViewStyle(.circular)
                                .tint(.white)
                                .scaleEffect(0.8)
                        } else if printLockCtx != nil {
                            Ag47ProMicroBadge(compact: true, showLock: true)
                        } else {
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [Color.white, Color(white: 0.80)],
                                        center: .topLeading,
                                        startRadius: 0.5,
                                        endRadius: 5
                                    )
                                )
                                .frame(width: 7.5, height: 7.5)
                                .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 0.6))
                        }
                        Text(isExposing
                             ? l10n.tr("正在冲印...")
                             : (printLockCtx?.exportButtonLabel ?? "\(l10n.tr("冲印保存")) · EXPOSE"))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .tracking(0.6)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .shadow(color: Color.black.opacity(0.45), radius: 1, y: 1)
                    }
                .padding(.horizontal, 10)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(
                    ZStack {
                        LinearGradient(
                            stops: [
                                .init(color: Color(red: 222.0 / 255.0, green: 44.0 / 255.0, blue: 52.0 / 255.0), location: 0.00),
                                .init(color: Color(red: 192.0 / 255.0, green: 28.0 / 255.0, blue: 38.0 / 255.0), location: 0.45),
                                .init(color: Color(red: 146.0 / 255.0, green: 18.0 / 255.0, blue: 26.0 / 255.0), location: 1.00)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        // Top enamel bevel specular catchlight
                        LinearGradient(
                            colors: [Color.white.opacity(0.28), Color.clear],
                            startPoint: .top,
                            endPoint: .center
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.45), Color.black.opacity(0.55)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.0
                        )
                )
                .shadow(color: PlataColors.crimsonAccent.opacity(0.36), radius: 8, y: 2)
                .padding(2.5)
                .cncRecessedWell(cornerRadius: 11)
            }
            .buttonStyle(MachinedShutterButtonStyle())
            .disabled(isExposing || isBusyLoadingNegative)
            }
        }
        .padding(.horizontal, hPad)
    }

    private func workbenchTabButton(tab: PrintStudioTab, title: String) -> some View {
        let isSel = (activeTab == tab)
        return Button {
            guard activeTab != tab else { return }
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playFilterClick()
            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                closeNoteEditorIfOpen()
                activeTab = tab
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(isSel ? PlataColors.crimsonAccent : Color.white.opacity(0.14))
                    .frame(width: 5.0, height: 5.0)
                Text(title)
                    .font(.system(size: 12.0, weight: isSel ? .bold : .medium))
                    .tracking(0.4)
                    .foregroundStyle(isSel ? warmIvory : engravedMuted)
            }
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background {
                if isSel {
                    SculptedKeyBackground(cornerRadius: 6.5, isDepressed: false)
                } else {
                    Color.clear
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - High-Frequency Tab 1: 7 Visual Tactile Archival Frame Specimens

    private var sevenSpecimenFrameTray: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 11) {
                ForEach(PrintMatStyle.allCases) { style in
                    let isSel = (activeMat == style)
                    Button {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                            params.matStyle = style
                            params.addDarkroomBorder = (style != .fullBleed)
                            opticalPrefs.printMatStyle = style
                            closeNoteEditorIfOpen()
                        }
                    } label: {
                        VStack(spacing: 5) {
                            miniatureSpecimenThumb(style: style, isSelected: isSel)
                                .frame(width: 60, height: 68)
                            HStack(spacing: 3) {
                                if isSel {
                                    Circle()
                                        .fill(PlataColors.crimsonAccent)
                                        .frame(width: 3.5, height: 3.5)
                                }
                                Text(style.shortZh)
                                    .font(.system(size: 9.8, weight: isSel ? .semibold : .regular))
                                    .tracking(0.3)
                                    .foregroundStyle(isSel ? warmIvory : engravedMuted)
                                    .lineLimit(1)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func miniatureSpecimenThumb(style: PrintMatStyle, isSelected: Bool) -> some View {
        let thumbImg = miniGrayThumb ?? displaySourceImage
        let photoBox = Image(uiImage: thumbImg)
            .resizable()
            .scaledToFill()
            .saturation(0)
            .contrast(1.12)
            .clipped()

        ZStack {
            switch style {
            case .fullBleed:
                photoBox
                    .frame(width: 54, height: 62)
                    .clipped()

            case .museumMat:
                VStack(spacing: 3) {
                    photoBox.frame(width: 38, height: 42).clipped()
                        .overlay(Rectangle().stroke(Color.black.opacity(0.25), lineWidth: 0.4))
                    HStack(spacing: 2) {
                        Rectangle().fill(Color.black.opacity(0.35)).frame(width: 14, height: 1.5)
                        Spacer()
                        Circle().fill(PlataColors.crimsonAccent).frame(width: 2, height: 2)
                    }
                    .frame(width: 38)
                }
                .padding(.top, 6)
                .padding(.horizontal, 7)
                .padding(.bottom, 7)
                .background(Color(red: 243.0 / 255.0, green: 241.0 / 255.0, blue: 237.0 / 255.0))

            case .filedCarrier:
                VStack(spacing: 3) {
                    photoBox.frame(width: 34, height: 38).clipped()
                        .padding(2.5)
                        .background(Color(white: 0.06))
                    Spacer(minLength: 0)
                }
                .padding(.top, 6)
                .padding(.horizontal, 7)
                .padding(.bottom, 8)
                .background(Color(red: 242.0 / 255.0, green: 240.0 / 255.0, blue: 236.0 / 255.0))

            case .filmStrip:
                HStack(spacing: 2.5) {
                    VStack(spacing: 3) {
                        ForEach(0..<5, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 1).fill(Color(white: 0.28)).frame(width: 4.5, height: 5.5)
                        }
                    }
                    photoBox.frame(width: 36, height: 54).clipped()
                    VStack(spacing: 3) {
                        ForEach(0..<5, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 1).fill(Color(white: 0.28)).frame(width: 4.5, height: 5.5)
                        }
                    }
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 4)
                .background(Color(white: 0.05))
                .overlay(Rectangle().stroke(Color(red: 214.0 / 255.0, green: 152.0 / 255.0, blue: 62.0 / 255.0).opacity(0.45), lineWidth: 0.4))

            case .obsidianMat:
                VStack(spacing: 3) {
                    photoBox.frame(width: 36, height: 40).clipped()
                        .overlay(Rectangle().stroke(Color.white.opacity(0.35), lineWidth: 0.5))
                    HStack {
                        Rectangle().fill(Color.white.opacity(0.42)).frame(width: 12, height: 1.3)
                        Spacer()
                        Circle().fill(PlataColors.crimsonAccent).frame(width: 2, height: 2)
                    }
                    .frame(width: 36)
                }
                .padding(.top, 7)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
                .background(Color(red: 19.0 / 255.0, green: 19.0 / 255.0, blue: 21.0 / 255.0))
                .overlay(Rectangle().stroke(Color.white.opacity(0.16), lineWidth: 0.5))

            case .doubleRule:
                VStack(spacing: 0) {
                    photoBox.frame(width: 34, height: 38).clipped()
                        .overlay(Rectangle().stroke(Color.black.opacity(0.42), lineWidth: 0.5))
                        .padding(2.5)
                        .overlay(Rectangle().stroke(Color.black.opacity(0.34), lineWidth: 0.6))
                    Spacer(minLength: 4)
                }
                .padding(.top, 8)
                .padding(.horizontal, 7)
                .padding(.bottom, 9)
                .background(Color(red: 245.0 / 255.0, green: 241.0 / 255.0, blue: 234.0 / 255.0))

            case .instantPlate:
                if resolvedRatio < 0.96 {
                    HStack(spacing: 0) {
                        photoBox.frame(width: 28, height: 50).clipped()
                        Spacer(minLength: 18)
                    }
                    .padding(.vertical, 4)
                    .padding(.leading, 4)
                    .padding(.trailing, 4)
                    .background(Color(red: 244.0 / 255.0, green: 243.0 / 255.0, blue: 239.0 / 255.0))
                } else {
                    VStack(spacing: 0) {
                        photoBox.frame(width: 46, height: 32).clipped()
                        Spacer(minLength: 20)
                    }
                    .padding(.top, 4)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 4)
                    .background(Color(red: 244.0 / 255.0, green: 243.0 / 255.0, blue: 239.0 / 255.0))
                }
            }
        }
        .shadow(color: .black.opacity(0.65), radius: 6, y: 4)
        .overlay(alignment: .topTrailing) {
            if !storeManager.isMatStyleUnlocked(style) {
                Ag47ProMicroBadge(compact: true)
                    .scaleEffect(0.82, anchor: .topTrailing)
                    .padding(2.5)
            }
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(warmIvory.opacity(0.90), lineWidth: 1.2)
                    .padding(-2.5)
            }
        }
    }

    // MARK: - High-Frequency Tab 2: Crop, 90° Rotation, Fine Straighten Vernier & Social Media Aspect Ratios

    private func cropAndRotateWorkbench(hPad: CGFloat) -> some View {
        VStack(spacing: 9) {
            // Row A: Engraved Quick Transform Keys (↺ 90° / ↻ 90° / ⇄ 镜像 / 复原) + Compact Straighten Vernier
            HStack(spacing: 6) {
                cropActionKey(icon: "rotate.left", label: "-90°") {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        cropTransform.rotateCounterClockwise()
                        reclampCropPan()
                    }
                }
                cropActionKey(icon: "rotate.right", label: "+90°") {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        cropTransform.rotateClockwise()
                        reclampCropPan()
                    }
                }
                cropActionKey(
                    icon: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                    label: l10n.tr("镜像"),
                    isActive: cropTransform.isFlippedHorizontal
                ) {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playFilterClick()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        cropTransform.isFlippedHorizontal.toggle()
                        reclampCropPan()
                    }
                }
                cropActionKey(
                    icon: "arrow.counterclockwise",
                    label: l10n.tr("复原"),
                    isDimmed: cropTransform.isIdentity
                ) {
                    guard !cropTransform.isIdentity else { return }
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        cropTransform.reset()
                    }
                }
            }
            .padding(.horizontal, hPad)

            // Row B: Precision Engraved Straighten Vernier Ruler (-15° .. 0° .. +15°)
            HStack(spacing: 8) {
                Text(l10n.tr("水平"))
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(engravedMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(minWidth: 28, alignment: .leading)

                StraightenVernierRuler(
                    degrees: $cropTransform.straightenDegrees,
                    isAdjusting: $isAdjustingCrop,
                    warmIvory: warmIvory,
                    engravedMuted: engravedMuted
                )
                .onChange(of: cropTransform.straightenDegrees) { _, _ in
                    let srcW = max(1, displaySourceImage.size.width * displaySourceImage.scale)
                    let srcH = max(1, displaySourceImage.size.height * displaySourceImage.scale)
                    let clamped = cropTransform.clampedPan(srcAspect: srcW / srcH, targetRatio: resolvedRatio)
                    if abs(clamped.x - cropTransform.cropPanX) > 0.0001 || abs(clamped.y - cropTransform.cropPanY) > 0.0001 {
                        cropTransform.cropPanX = clamped.x
                        cropTransform.cropPanY = clamped.y
                    }
                }

                Text(abs(cropTransform.straightenDegrees) < 0.05 ? "0.0°" : String(format: "%+.1f°", cropTransform.straightenDegrees))
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(abs(cropTransform.straightenDegrees) < 0.05 ? engravedMuted : warmIvory)
                    .lineLimit(1)
                    .frame(minWidth: 40, alignment: .trailing)
            }
            .padding(.horizontal, hPad)

            // Row C: Aspect Ratio Strip with Calibrated Social Media Platform Hints
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(PrintCropAspect.allCases) { asp in
                        let isSel = (cropTransform.aspect == asp)
                        Button {
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playFilterClick()
                            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                cropTransform.aspect = asp
                                cropTransform.cropPanX = 0
                                cropTransform.cropPanY = 0
                            }
                        } label: {
                            VStack(spacing: 1.5) {
                                HStack(spacing: 3) {
                                    if isSel {
                                        Circle()
                                            .fill(PlataColors.crimsonAccent)
                                            .frame(width: 3.5, height: 3.5)
                                    }
                                    Text(asp.shortRatioLabel)
                                        .font(.system(size: 10.5, weight: isSel ? .bold : .medium, design: .monospaced))
                                        .foregroundStyle(isSel ? warmIvory : engravedMuted)
                                }
                                Text(asp.socialHint)
                                    .font(.system(size: 8.0, weight: .regular))
                                    .foregroundStyle(isSel ? warmIvory.opacity(0.76) : engravedMuted.opacity(0.68))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .frame(minHeight: 36)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isSel ? Color(red: 36.0 / 255.0, green: 32.0 / 255.0, blue: 29.0 / 255.0) : workbenchWell.opacity(0.75))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(isSel ? warmHairline.opacity(0.50) : warmHairline.opacity(0.11), lineWidth: isSel ? 0.9 : 0.6)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, hPad)
            }
        }
    }

    private func cropActionKey(
        icon: String,
        label: String,
        isActive: Bool = false,
        isDimmed: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .medium))
                Text(label)
                    .font(.system(size: 10, weight: isActive ? .semibold : .medium, design: .monospaced))
            }
            .foregroundStyle(isDimmed ? engravedMuted.opacity(0.38) : (isActive ? warmIvory : warmIvory.opacity(0.84)))
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isActive ? Color(red: 36.0 / 255.0, green: 32.0 / 255.0, blue: 29.0 / 255.0) : workbenchWell.opacity(0.78))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isActive ? warmHairline.opacity(0.45) : warmHairline.opacity(0.12), lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Low-Frequency Expanded Spec Drawer (Exhibition Plaque + Export Resolution + Dual Card)

    private var expandedSpecDrawerContent: some View {
        VStack(spacing: 9) {
            if showNoteEditor {
                HStack(spacing: 8) {
                    TextField(l10n.tr("输入作品标题或作者留言..."), text: $artistNote)
                        .font(.system(size: 12))
                        .foregroundStyle(warmIvory)
                        .submitLabel(.done)
                        .onSubmit {
                            closeNoteEditorIfOpen()
                        }
                    if !artistNote.isEmpty {
                        Button {
                            artistNote = ""
                            showArtistNote = false
                            showNoteEditor = false
                            HapticEngine.shared.keyClick()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(engravedMuted)
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        HapticEngine.shared.keyClick()
                        closeNoteEditorIfOpen()
                    } label: {
                        Text(l10n.tr("完成"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(warmIvory)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(workbenchWell, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(warmHairline.opacity(0.22), lineWidth: 0.7))
            }

            // Paired Plaque Controls: [ 胶卷与色卡 ] [ Ag47 落款 ] [ 作者留言 ]
            HStack(spacing: 6) {
                let filmSwatchOn = (showFilmInfo || showTonalSwatches) && activeMat.supportsExhibitionPlaque
                specToggleChip(label: l10n.tr("胶卷与色卡"), isOn: filmSwatchOn) {
                    let wasMatted = ensureMattedForPlaque()
                    let next = wasMatted ? !filmSwatchOn : true
                    showFilmInfo = next
                    showTonalSwatches = next
                }
                ZStack(alignment: .topTrailing) {
                    specToggleChip(label: l10n.tr("Ag47 落款"), isOn: showBrandStamp && activeMat.supportsExhibitionPlaque) {
                        let wasMatted = ensureMattedForPlaque()
                        let next = wasMatted ? !showBrandStamp : true
                        if !next && !storeManager.canHideBrandStamp {
                            onRequirePro(.brandStamp)
                            return
                        }
                        showBrandStamp = next
                    }
                    if !storeManager.canHideBrandStamp {
                        Ag47ProMicroBadge(compact: true)
                            .scaleEffect(0.70, anchor: .topTrailing)
                            .offset(x: 2, y: -5)
                            .allowsHitTesting(false)
                    }
                }
                ZStack(alignment: .topTrailing) {
                    specToggleChip(label: l10n.tr("个人署名"), isOn: showArtistNote && activeMat.supportsExhibitionPlaque) {
                        let wasMatted = ensureMattedForPlaque()
                        let wantsOpen = (!wasMatted || !showArtistNote || artistNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if wantsOpen && !storeManager.canHideBrandStamp {
                            onRequirePro(.brandStamp)
                            return
                        }
                        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                            if !wasMatted || !showArtistNote {
                                showArtistNote = true
                                showNoteEditor = true
                            } else if artistNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                showNoteEditor = true
                            } else {
                                showArtistNote = false
                                showNoteEditor = false
                            }
                        }
                    }
                    if !storeManager.canHideBrandStamp {
                        Ag47ProMicroBadge(compact: true)
                            .scaleEffect(0.70, anchor: .topTrailing)
                            .offset(x: 2, y: -5)
                            .allowsHitTesting(false)
                    }
                }
            }

            // Output Resolution Presets (社媒1440 / 2K / 归档)
            HStack(spacing: 6) {
                ForEach(PrintExportPreset.allCases) { preset in
                    let isSel = (exportPreset == preset)
                    Button {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        exportPreset = preset
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(isSel ? PlataColors.crimsonAccent : engravedMuted.opacity(0.35))
                                .frame(width: 4, height: 4)
                            Text(preset.localizedLabel)
                                .font(.system(size: 10.2, weight: isSel ? .semibold : .regular, design: .monospaced))
                                .foregroundStyle(isSel ? warmIvory : engravedMuted)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSel ? Color(red: 36.0 / 255.0, green: 32.0 / 255.0, blue: 29.0 / 255.0) : workbenchWell.opacity(0.75))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(isSel ? warmHairline.opacity(0.45) : warmHairline.opacity(0.11), lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // Dual Recipe Card Mechanical Lever
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(l10n.tr("附带暗房配方卡"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(warmIvory.opacity(0.88))
                        if !storeManager.canExportRecipeCard {
                            Ag47ProMicroBadge(compact: true, showLock: true)
                        }
                    }
                    Text(l10n.tr("同步存一张暗房配方分享卡"))
                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                        .foregroundStyle(engravedMuted)
                }
                Spacer()
                MechanicalCameraLeverSwitch(
                    isOn: Binding(
                        get: { opticalPrefs.dualCardExportEnabled && storeManager.canExportRecipeCard },
                        set: { next in
                            if next && !storeManager.canExportRecipeCard {
                                HapticEngine.shared.switchSnap()
                                SoundEngine.shared.playFilterClick()
                                onRequirePro(.recipeCard)
                                return
                            }
                            opticalPrefs.dualCardExportEnabled = next
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                        }
                    ),
                    reduceMotion: reduceMotion,
                    label: l10n.tr("附带暗房配方卡")
                )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(workbenchWell.opacity(0.68), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(warmHairline.opacity(0.11), lineWidth: 0.6))
        }
    }

    @discardableResult
    private func ensureMattedForPlaque() -> Bool {
        let wasMatted = activeMat.supportsExhibitionPlaque
        HapticEngine.shared.keyClick()
        SoundEngine.shared.playFilterClick()
        if !wasMatted {
            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                params.matStyle = .museumMat
                params.addDarkroomBorder = true
                opticalPrefs.printMatStyle = .museumMat
            }
        }
        return wasMatted
    }

    private func closeNoteEditorIfOpen() {
        guard showNoteEditor else { return }
        showNoteEditor = false
        if artistNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            showArtistNote = false
        }
    }

    private func reclampCropPan() {
        let baseW = max(1, sourceImage.size.width * sourceImage.scale)
        let baseH = max(1, sourceImage.size.height * sourceImage.scale)
        let baseAspect = baseW / baseH
        let orientedAspect = (cropTransform.normalizedQuarterTurns % 2 == 1) ? (1.0 / max(baseAspect, 0.01)) : baseAspect
        let nextRatio = cropTransform.resolvedRatio(baseFormat: format)
        let clamped = cropTransform.clampedPan(srcAspect: orientedAspect, targetRatio: nextRatio)
        cropTransform.cropPanX = clamped.x
        cropTransform.cropPanY = clamped.y
    }

    private func specToggleChip(label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4.5) {
                Circle()
                    .fill(isOn ? PlataColors.crimsonAccent : engravedMuted.opacity(0.32))
                    .frame(width: 4.5, height: 4.5)
                Text(label)
                    .font(.system(size: 10.2, weight: isOn ? .semibold : .regular))
                    .foregroundStyle(isOn ? warmIvory : engravedMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isOn ? Color(red: 36.0 / 255.0, green: 32.0 / 255.0, blue: 29.0 / 255.0) : workbenchWell.opacity(0.75))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isOn ? warmHairline.opacity(0.45) : warmHairline.opacity(0.11), lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
    }
}

/// Precision laser-engraved horizontal straighten vernier ruler (-15° .. 0° .. +15°) with magnetic 0.0° detent.
private struct StraightenVernierRuler: View {
    @Binding var degrees: Double
    @Binding var isAdjusting: Bool
    let warmIvory: Color
    let engravedMuted: Color

    @State private var dragStartDeg: Double? = nil
    @State private var lastTickInt: Int = 0

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = geo.size.height
            let cx = w * 0.5
            let pxPerDeg = w / 26.0

            ZStack {
                Canvas { ctx, size in
                    let center = size.width * 0.5
                    for deg in -15...15 {
                        let x = center + CGFloat(Double(deg) - degrees) * pxPerDeg
                        guard x >= 4 && x <= size.width - 4 else { continue }
                        let isZero = (deg == 0)
                        let isMajor = (deg % 5 == 0)
                        let tickH: CGFloat = isZero ? 13 : (isMajor ? 9 : 5)
                        let alpha = max(0.18, 1.0 - abs(x - center) / (size.width * 0.54))
                        let col = isZero
                            ? PlataColors.crimsonAccent.opacity(alpha)
                            : warmIvory.opacity(alpha * (isMajor ? 0.65 : 0.34))
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: (size.height - tickH) * 0.5))
                        p.addLine(to: CGPoint(x: x, y: (size.height + tickH) * 0.5))
                        ctx.stroke(p, with: .color(col), lineWidth: isZero ? 1.4 : 0.85)
                    }
                }

                // Fixed center index needle
                Rectangle()
                    .fill(abs(degrees) < 0.05 ? warmIvory.opacity(0.85) : PlataColors.crimsonAccent)
                    .frame(width: 1.5, height: h - 2)
                    .position(x: cx, y: h * 0.5)
                    .allowsHitTesting(false)
            }
            .background(Color(red: 15.0 / 255.0, green: 14.0 / 255.0, blue: 13.0 / 255.0), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(warmIvory.opacity(0.12), lineWidth: 0.6))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        if dragStartDeg == nil {
                            dragStartDeg = degrees
                            lastTickInt = Int(degrees.rounded())
                            isAdjusting = true
                        }
                        let start = dragStartDeg ?? degrees
                        var raw = min(max(start - Double(val.translation.width / pxPerDeg), -15.0), 15.0)
                        if abs(raw) < 0.45 { raw = 0.0 }
                        degrees = (raw * 10.0).rounded() / 10.0
                        let ti = Int(degrees.rounded())
                        if ti != lastTickInt {
                            lastTickInt = ti
                            HapticEngine.shared.keyClick()
                        }
                    }
                    .onEnded { _ in
                        dragStartDeg = nil
                        isAdjusting = false
                    }
            )
            .onTapGesture(count: 2) {
                HapticEngine.shared.switchSnap()
                degrees = 0.0
            }
        }
        .frame(height: 24)
    }
}

/// Sculpted German architectural museum gallery track spotlight fixture (ERCO / Bauhaus inspired):
/// Anodized ceiling track rail w/ recessed busbar, cylindrical power adapter, gimbal yoke w/ slotted screws,
/// 5-rib CNC heat-sink aluminum barrel, champagne-brass snoot collar & warm tungsten Fresnel lens.
private struct GalleryTrackSpotlightFixture: View {
    var body: some View {
        Canvas { ctx, size in
            let cx = size.width * 0.5

            // 1. Ceiling anodized aluminum track rail with recessed channel & twin busbar hairline
            let railW: CGFloat = 132
            let railRect = CGRect(x: cx - railW * 0.5, y: 0, width: railW, height: 5.5)
            ctx.fill(
                Path(roundedRect: railRect, cornerRadius: 1.0),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color(white: 0.14), location: 0.0),
                        .init(color: Color(white: 0.28), location: 0.28),
                        .init(color: Color(white: 0.16), location: 0.72),
                        .init(color: Color(white: 0.08), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: railRect.minX, y: 0),
                    endPoint: CGPoint(x: railRect.maxX, y: 0)
                )
            )
            // Recessed busbar groove along bottom edge of track
            let groove = CGRect(x: cx - railW * 0.46, y: 3.4, width: railW * 0.92, height: 1.4)
            ctx.fill(Path(groove), with: .color(Color.black.opacity(0.75)))
            var busbar = Path()
            busbar.move(to: CGPoint(x: cx - railW * 0.44, y: 4.1))
            busbar.addLine(to: CGPoint(x: cx + railW * 0.44, y: 4.1))
            ctx.stroke(busbar, with: .color(Color(red: 214.0 / 255.0, green: 184.0 / 255.0, blue: 132.0 / 255.0).opacity(0.32)), lineWidth: 0.5)

            // 2. Cylindrical track power adapter block clamped onto rail
            let adapterW: CGFloat = 24
            let adapterRect = CGRect(x: cx - adapterW * 0.5, y: 3.8, width: adapterW, height: 6.8)
            ctx.fill(
                Path(roundedRect: adapterRect, cornerRadius: 1.8),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color(white: 0.11), location: 0.0),
                        .init(color: Color(white: 0.30), location: 0.32),
                        .init(color: Color(white: 0.16), location: 0.68),
                        .init(color: Color(white: 0.07), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: adapterRect.minX, y: 0),
                    endPoint: CGPoint(x: adapterRect.maxX, y: 0)
                )
            )
            ctx.stroke(Path(roundedRect: adapterRect, cornerRadius: 1.8), with: .color(Color.white.opacity(0.14)), lineWidth: 0.5)

            // 3. Machined vertical pivot stem + U-shaped architectural gimbal yoke flanking the barrel
            let stemRect = CGRect(x: cx - 2.4, y: 10.2, width: 4.8, height: 4.6)
            ctx.fill(
                Path(stemRect),
                with: .linearGradient(
                    Gradient(colors: [Color(white: 0.20), Color(white: 0.56), Color(white: 0.18)]),
                    startPoint: CGPoint(x: stemRect.minX, y: 0),
                    endPoint: CGPoint(x: stemRect.maxX, y: 0)
                )
            )

            let yokeHalfW: CGFloat = 24.5
            var yoke = Path()
            yoke.move(to: CGPoint(x: cx - yokeHalfW, y: 24.5))
            yoke.addLine(to: CGPoint(x: cx - yokeHalfW, y: 15.2))
            yoke.addQuadCurve(to: CGPoint(x: cx - yokeHalfW + 4.5, y: 13.0), control: CGPoint(x: cx - yokeHalfW, y: 13.0))
            yoke.addLine(to: CGPoint(x: cx + yokeHalfW - 4.5, y: 13.0))
            yoke.addQuadCurve(to: CGPoint(x: cx + yokeHalfW, y: 15.2), control: CGPoint(x: cx + yokeHalfW, y: 13.0))
            yoke.addLine(to: CGPoint(x: cx + yokeHalfW, y: 24.5))
            ctx.stroke(yoke, with: .color(Color(white: 0.34)), style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))
            ctx.stroke(yoke, with: .color(Color.white.opacity(0.24)), style: StrokeStyle(lineWidth: 0.65, lineCap: .round, lineJoin: .round))

            // 4. Sculpted cylindrical anodized aluminum spotlight barrel (width 42, height 19.5)
            let barrelW: CGFloat = 42
            let barrelH: CGFloat = 19.5
            let barrelRect = CGRect(x: cx - barrelW * 0.5, y: 15.0, width: barrelW, height: barrelH)
            let barrelPath = Path(roundedRect: barrelRect, cornerRadius: 4.2)

            // Soft ambient drop shadow behind lamp head onto gallery wall
            ctx.drawLayer { layer in
                layer.addFilter(.shadow(color: Color.black.opacity(0.68), radius: 5, x: 0, y: 3))
                layer.fill(barrelPath, with: .color(Color(white: 0.10)))
            }

            ctx.fill(
                barrelPath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color(white: 0.09), location: 0.00),
                        .init(color: Color(white: 0.30), location: 0.28),
                        .init(color: Color(white: 0.19), location: 0.54),
                        .init(color: Color(white: 0.11), location: 0.80),
                        .init(color: Color(white: 0.06), location: 1.00)
                    ]),
                    startPoint: CGPoint(x: barrelRect.minX, y: 0),
                    endPoint: CGPoint(x: barrelRect.maxX, y: 0)
                )
            )

            // 5 precision CNC radial heat-sink cooling ribs across upper barrel
            for i in 0..<5 {
                let fy = barrelRect.minY + 2.6 + CGFloat(i) * 2.25
                var grooveLine = Path()
                grooveLine.move(to: CGPoint(x: barrelRect.minX + 1.2, y: fy))
                grooveLine.addLine(to: CGPoint(x: barrelRect.maxX - 1.2, y: fy))
                ctx.stroke(grooveLine, with: .color(Color.black.opacity(0.74)), lineWidth: 0.95)

                var crestLine = Path()
                crestLine.move(to: CGPoint(x: barrelRect.minX + 2.2, y: fy + 0.85))
                crestLine.addLine(to: CGPoint(x: barrelRect.maxX - 2.2, y: fy + 0.85))
                ctx.stroke(crestLine, with: .color(Color.white.opacity(0.18)), lineWidth: 0.55)
            }

            // Machined champagne-brass optical snoot collar ring framing lower barrel
            let collarY = barrelRect.maxY - 3.6
            var collar = Path()
            collar.move(to: CGPoint(x: barrelRect.minX + 0.8, y: collarY))
            collar.addLine(to: CGPoint(x: barrelRect.maxX - 0.8, y: collarY))
            ctx.stroke(
                collar,
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 152.0 / 255.0, green: 126.0 / 255.0, blue: 86.0 / 255.0).opacity(0.72),
                        Color(red: 232.0 / 255.0, green: 204.0 / 255.0, blue: 150.0 / 255.0).opacity(0.92),
                        Color(red: 146.0 / 255.0, green: 120.0 / 255.0, blue: 80.0 / 255.0).opacity(0.68)
                    ]),
                    startPoint: CGPoint(x: barrelRect.minX, y: collarY),
                    endPoint: CGPoint(x: barrelRect.maxX, y: collarY)
                ),
                lineWidth: 1.15
            )
            ctx.stroke(barrelPath, with: .color(Color.white.opacity(0.16)), lineWidth: 0.65)

            // Twin slotted steel pivot tension screws where gimbal yoke clamps barrel
            for side in [-1.0, 1.0] {
                let sx = cx + CGFloat(side) * yokeHalfW
                let sy: CGFloat = 24.4
                let r: CGFloat = 2.4
                let sRect = CGRect(x: sx - r, y: sy - r, width: r * 2, height: r * 2)
                ctx.fill(
                    Path(ellipseIn: sRect),
                    with: .radialGradient(
                        Gradient(colors: [Color(white: 0.86), Color(white: 0.42), Color(white: 0.18)]),
                        center: CGPoint(x: sx - 0.6, y: sy - 0.6),
                        startRadius: 0.2,
                        endRadius: r * 1.2
                    )
                )
                ctx.stroke(Path(ellipseIn: sRect), with: .color(Color.black.opacity(0.75)), lineWidth: 0.5)
                var slot = Path()
                slot.move(to: CGPoint(x: sx - 1.3, y: sy - 0.5))
                slot.addLine(to: CGPoint(x: sx + 1.3, y: sy + 0.5))
                ctx.stroke(slot, with: .color(Color.black.opacity(0.85)), lineWidth: 0.65)
            }

            // 5. Recessed warm-tungsten Fresnel optical lens mouth & volumetric specular bloom
            let lensW: CGFloat = 31.0
            let lensH: CGFloat = 4.0
            let lensRect = CGRect(x: cx - lensW * 0.5, y: barrelRect.maxY - 1.6, width: lensW, height: lensH)
            // Outer warm optical halo directly below lens snoot
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: 5.5))
                let glowRect = CGRect(x: cx - 19, y: barrelRect.maxY - 1.0, width: 38, height: 7.5)
                layer.fill(
                    Path(ellipseIn: glowRect),
                    with: .color(Color(red: 255.0 / 255.0, green: 232.0 / 255.0, blue: 176.0 / 255.0).opacity(0.85))
                )
            }
            // Bright incandescent Fresnel core
            ctx.fill(
                Path(ellipseIn: lensRect),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color(red: 242.0 / 255.0, green: 212.0 / 255.0, blue: 158.0 / 255.0), location: 0.0),
                        .init(color: Color(red: 255.0 / 255.0, green: 249.0 / 255.0, blue: 232.0 / 255.0), location: 0.5),
                        .init(color: Color(red: 242.0 / 255.0, green: 212.0 / 255.0, blue: 158.0 / 255.0), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: lensRect.minX, y: lensRect.midY),
                    endPoint: CGPoint(x: lensRect.maxX, y: lensRect.midY)
                )
            )
            // Subtle glass Fresnel ring rib
            ctx.stroke(
                Path(ellipseIn: lensRect.insetBy(dx: 3.5, dy: 0.7)),
                with: .color(Color.white.opacity(0.75)),
                lineWidth: 0.55
            )
        }
    }
}

private struct PrintRoomShareItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct PrintImageShareSheet: UIViewControllerRepresentable {
    let image: UIImage
    var onComplete: (Bool) -> Void = { _ in }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, _ in
            DispatchQueue.main.async {
                onComplete(completed)
            }
        }
        if let popover = controller.popoverPresentationController {
            popover.permittedArrowDirections = []
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
