import SwiftUI
import UIKit

enum CatalogInitialFocus: String, Identifiable {
    case film
    case filter

    var id: String { rawValue }
}

enum CatalogCompareBaseline: String, CaseIterable, Identifiable {
    case neutral  = "中性灰"
    case bareLens = "无滤镜"
    case colorRaw = "彩色原图"

    var id: String { rawValue }

    var localizedLabel: String {
        PlataL10n.translate(rawValue)
    }

    func next() -> CatalogCompareBaseline {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

enum CatalogPreviewSource: String, CaseIterable, Identifiable, Sendable {
    case daylight = "日景"
    case night    = "夜景"
    case myShot   = "底片"

    var id: String { rawValue }

    var localizedLabel: String {
        PlataL10n.translate(rawValue)
    }

    static func initial(defaultToUserPhoto: Bool, hasUserPhoto: Bool, filter: OpticalColorFilter) -> CatalogPreviewSource {
        if defaultToUserPhoto && hasUserPhoto { return .myShot }
        return filter.prefersNightSample ? .night : .daylight
    }

    static func available(hasUserPhoto: Bool) -> [CatalogPreviewSource] {
        hasUserPhoto ? [.daylight, .night, .myShot] : [.daylight, .night]
    }

    static func autoSwitching(from current: CatalogPreviewSource, for filter: OpticalColorFilter) -> CatalogPreviewSource {
        guard current != .myShot else { return current }
        if filter.prefersNightSample && current == .daylight { return .night }
        if !filter.prefersNightSample && filter != .off && current == .night { return .daylight }
        return current
    }
}

enum FilmCabinetFilter: String, CaseIterable, Identifiable {
    case all      = "全部"
    case fine     = "低感细粒"
    case classic  = "经典街拍"
    case cinema   = "暗光电影"

    var id: String { rawValue }

    var localizedLabel: String {
        PlataL10n.translate(rawValue)
    }

    func matches(_ stock: FilmStock) -> Bool {
        switch self {
        case .all:     return !stock.isCustom
        case .fine:    return !stock.isCustom && stock.iso <= 125
        case .classic: return !stock.isCustom && stock.iso > 125 && stock.iso <= 400
        case .cinema:  return !stock.isCustom && stock.iso > 400
        }
    }
}

enum FilmCabinetSort: String, CaseIterable, Identifiable {
    case preset  = "默认"
    case isoAsc  = "ISO ↑"
    case isoDesc = "ISO ↓"
    case grain   = "颗粒 ↓"

    var id: String { rawValue }

    var localizedLabel: String {
        PlataL10n.translate(rawValue)
    }

    func next() -> FilmCabinetSort {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Async pre-decoded 240px thumbnail cache so scrolling the multi-shelf walnut Film Cabinet runs at rock-solid 60fps.
final class FilmBoxThumbnailCache: @unchecked Sendable {
    static let shared = FilmBoxThumbnailCache()
    private let cache = NSCache<NSString, UIImage>()
    private let decodeQueue = DispatchQueue(label: "com.ag47.filmbox.thumbcache", qos: .userInitiated)

    func cachedImage(named name: String) -> UIImage? {
        if let hit = cache.object(forKey: name as NSString) {
            return hit
        }
        guard let raw = UIImage(named: name) else { return nil }
        let thumb = Self.downscale(raw, maxEdge: 220)
        cache.setObject(thumb, forKey: name as NSString)
        return thumb
    }

    func prewarm(names: [String]) {
        decodeQueue.async { [weak self] in
            guard let self else { return }
            for n in names {
                if self.cache.object(forKey: n as NSString) != nil { continue }
                guard let raw = UIImage(named: n) else { continue }
                let thumb = Self.downscale(raw, maxEdge: 220)
                self.cache.setObject(thumb, forKey: n as NSString)
            }
        }
    }

    private static func downscale(_ source: UIImage, maxEdge: CGFloat) -> UIImage {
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
}

enum FilmCatalogPreviewImageLoader {
    // NSCache synchronizes access. Only immutable thumbnails are shared between tasks.
    private final class PreviewCache: @unchecked Sendable {
        let images = NSCache<NSString, UIImage>()

        init() {
            images.countLimit = 8
            images.totalCostLimit = 40 * 1024 * 1024
        }
    }
    private static let cache = PreviewCache()

    static func load(
        mode: CatalogPreviewSource,
        userImage: UIImage?,
        userURL: URL?,
        maxLongEdge: CGFloat
    ) -> UIImage? {
        let maxPixel = max(1, Int(maxLongEdge.rounded()))
        switch mode {
        case .daylight:
            return cached(key: "asset:SampleReferencePhoto:\(maxPixel)") {
                let source = UIImage(named: "SampleReferencePhoto") ?? PlataStarterPhoto.create()
                return downsample(source, maxLongEdge: maxLongEdge)
            }
        case .night:
            return cached(key: "asset:SampleNightReferencePhoto:\(maxPixel)") {
                let source = UIImage(named: "SampleNightReferencePhoto")
                    ?? UIImage(named: "SampleReferencePhoto") ?? PlataStarterPhoto.create()
                return downsample(source, maxLongEdge: maxLongEdge)
            }
        case .myShot:
            if let userImage {
                return downsample(userImage, maxLongEdge: maxLongEdge)
            }
            guard let userURL else { return nil }
            return cached(key: "file:\(userURL.standardizedFileURL.path):\(maxPixel)") {
                CameraMiniThumbnail.makeFastMiniThumb(fileAt: userURL, maxEdge: maxPixel)
            }
        }
    }

    static func downsample(_ source: UIImage, maxLongEdge: CGFloat) -> UIImage {
        let width = source.size.width * source.scale
        let height = source.size.height * source.scale
        let longest = max(width, height)
        guard longest > maxLongEdge, longest > 0 else { return source }
        let scale = maxLongEdge / longest
        let target = CGSize(
            width: max(1, (width * scale).rounded()),
            height: max(1, (height * scale).rounded())
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            source.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private static func cached(key: String, create: () -> UIImage?) -> UIImage? {
        let cacheKey = key as NSString
        if let image = cache.images.object(forKey: cacheKey) { return image }
        guard let image = create() else { return nil }
        let cost = Int(max(image.size.width * image.scale, 1) * max(image.size.height * image.scale, 1) * 4)
        cache.images.setObject(image, forKey: cacheKey, cost: cost)
        return image
    }
}

private struct CabinetDropZoneKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

// Resolve film boxes, nameplates and data rows in the scroll content's
// coordinates. Scrolling does not require recomputing global cell frames.
private struct FilmHitAreas: PreferenceKey {
    static var defaultValue: [(String, Anchor<CGRect>)] { [] }
    static func reduce(value: inout [(String, Anchor<CGRect>)], nextValue: () -> [(String, Anchor<CGRect>)]) {
        value += nextValue()
    }
}

/// A single press recognizer competes with the scroll pan only over film.
/// A zero-distance SwiftUI drag on each child can capture an ordinary swipe
/// before the sequenced long press has been recognized.
private struct FilmHoldReader: UIViewRepresentable {
    let areas: [(String, CGRect)]
    let update: (String?, CGPoint, Bool) -> Void

    final class Reader: UIView, UIGestureRecognizerDelegate {
        var areas: [(String, CGRect)] = []
        var update: ((String?, CGPoint, Bool) -> Void)?
        private var heldID: String?
        private lazy var hold: UILongPressGestureRecognizer = {
            let gesture = UILongPressGestureRecognizer(target: self, action: #selector(handle(_:)))
            gesture.minimumPressDuration = 0.38
            gesture.allowableMovement = 10
            gesture.numberOfTouchesRequired = 1
            gesture.delegate = self
            return gesture
        }()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            let parent = window == nil ? nil : ancestor as? UIScrollView
            guard hold.view !== parent else { return }
            hold.view?.removeGestureRecognizer(hold)
            guard let parent else { return }
            parent.addGestureRecognizer(hold)
            parent.panGestureRecognizer.require(toFail: hold)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            let point = touch.location(in: self)
            heldID = areas.first { $0.1.contains(point) }?.0
            return heldID != nil
        }

        @objc private func handle(_ gesture: UILongPressGestureRecognizer) {
            let location = gesture.location(in: window)
            switch gesture.state {
            case .began, .changed:
                update?(heldID, location, false)
            case .ended:
                update?(heldID, location, true)
                heldID = nil
            case .cancelled, .failed:
                update?(nil, location, false)
                heldID = nil
            default: break
            }
        }

        func detach() {
            update = nil
            hold.view?.removeGestureRecognizer(hold)
        }
    }

    func makeUIView(context: Context) -> Reader {
        let view = Reader()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: Reader, context: Context) {
        view.areas = areas
        view.update = update
    }

    static func dismantleUIView(_ view: Reader, coordinator: ()) { view.detach() }
}

/// v2.9.0 Skeuomorphic 35mm Film Cabinet ("实体胶卷陈列柜"):
/// - Top recessed museum lightbox A/B live Metal comparison using unified Portrait + Scenery master negative
/// - Slim brushed-gunmetal cabinet rail with compact Filter + Sort controls
/// - Smoked-walnut multi-shelf physical display cabinet with 4 film boxes per shelf & riveted steel nameplates
/// - Tap any box -> live spotlight + opens Film Datasheet Detail Card with right-side "装入胶卷" button
/// - Long-press & Drag any box straight onto the bottom crimson loading bay -> magnetic auto-load into camera!
struct FilmCatalogSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var recipeStore: RecipeStore
    @EnvironmentObject private var storeManager: StoreManager
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared
    @State private var paywallContext: Ag47PaywallContext? = nil

    let userLatestPhoto: UIImage?
    let userLatestPhotoURL: URL?
    let activeFilter: OpticalColorFilter
    private let previewMaxEdge: CGFloat
    let initialFocus: CatalogInitialFocus
    let defaultToUserPhoto: Bool
    let onSelectStock: (FilmStock) -> Void
    let onSelectFilter: ((OpticalColorFilter) -> Void)?

    @State private var candidateStockId: String
    @State private var candidateFilter: OpticalColorFilter
    @State private var mountedFilter: OpticalColorFilter
    @State private var didUserOverrideFilter: Bool = false
    @State private var compareBaseline: CatalogCompareBaseline
    @State private var previewSourceMode: CatalogPreviewSource
    @State private var isFilterSectionExpanded: Bool
    @State private var isFilmSectionExpanded: Bool
    @State private var activeCabinetFilter: FilmCabinetFilter = .all
    @State private var activeSort: FilmCabinetSort = .preset
    @State private var isDatasheetMode: Bool = false
    @State private var detailStockId: String? = nil

    @State private var splitRatio: CGFloat = 0.50
    @State private var dragStartRatio: CGFloat?
    @State private var didHitCenterDetent: Bool = true
    private struct PreviewKey: Equatable {
        let mode: CatalogPreviewSource
        let maxEdge: CGFloat
        let photo: ObjectIdentifier?
        let file: URL?
    }
    @State private var previews: [CatalogPreviewSource: (key: PreviewKey, image: UIImage)] = [:]
    @State private var unavailableFile: URL?
    @State private var metalRefreshToken: Int = 0
    @State private var showRecipeImportSheet: Bool = false

    private struct FilmDragSession: Equatable {
        let stockId: String
        let globalLocation: CGPoint?
    }
    @State private var activeFilmDrag: FilmDragSession? = nil
    @State private var cabinetRootFrame: CGRect = .zero
    @State private var dropZoneFrame: CGRect = .zero

    private var draggingStock: FilmStock? {
        guard let id = activeFilmDrag?.stockId else { return nil }
        return recipeStore.stocks.first(where: { $0.id == id })
    }

    private var dragFingerLocation: CGPoint? {
        guard let g = activeFilmDrag?.globalLocation else { return nil }
        return CGPoint(x: g.x - cabinetRootFrame.minX, y: g.y - cabinetRootFrame.minY)
    }

    private var isHoveringDropZone: Bool {
        guard let g = activeFilmDrag?.globalLocation else { return false }
        return dropZoneFrame.insetBy(dx: -18, dy: -36).contains(g)
    }

    init(
        userLatestPhoto: UIImage?,
        userLatestPhotoURL: URL? = nil,
        initialStockId: String,
        activeFilter: OpticalColorFilter,
        initialFocus: CatalogInitialFocus = .film,
        initialFilter: OpticalColorFilter? = nil,
        defaultToUserPhoto: Bool = false,
        onSelectStock: @escaping (FilmStock) -> Void,
        onSelectFilter: ((OpticalColorFilter) -> Void)? = nil
    ) {
        self.userLatestPhoto = userLatestPhoto
        self.userLatestPhotoURL = userLatestPhotoURL
        self.activeFilter = activeFilter
        self.initialFocus = initialFocus
        self.defaultToUserPhoto = defaultToUserPhoto
        self.onSelectStock = onSelectStock
        self.onSelectFilter = onSelectFilter
        let startFilter = initialFilter ?? activeFilter
        let hasUserPhoto = userLatestPhoto != nil || userLatestPhotoURL != nil
        previewMaxEdge = OpticalPreferences.shared.effectivePerformanceTier.catalogPreviewMaxEdge
        _candidateStockId = State(initialValue: initialStockId)
        #if DEBUG
        if let detailId = ProcessInfo.processInfo.environment["PLATA_LAUNCH_DETAIL_STOCK"], !detailId.isEmpty {
            _candidateStockId = State(initialValue: detailId)
            _detailStockId = State(initialValue: detailId)
        }
        #endif
        _candidateFilter = State(initialValue: startFilter)
        _mountedFilter = State(initialValue: activeFilter)
        _isFilterSectionExpanded = State(initialValue: initialFocus == .filter)
        _isFilmSectionExpanded = State(initialValue: initialFocus == .film)
        _compareBaseline = State(initialValue: initialFocus == .filter ? .bareLens : .neutral)

        _previewSourceMode = State(initialValue: CatalogPreviewSource.initial(
            defaultToUserPhoto: defaultToUserPhoto,
            hasUserPhoto: hasUserPhoto,
            filter: startFilter
        ))
    }

    private var previewKey: PreviewKey {
        let isUser = previewSourceMode == .myShot
        return PreviewKey(mode: previewSourceMode, maxEdge: previewMaxEdge,
                          photo: isUser ? userLatestPhoto.map(ObjectIdentifier.init) : nil,
                          file: isUser ? userLatestPhotoURL : nil)
    }

    private var activePreviewImage: UIImage? {
        guard let entry = previews[previewSourceMode], entry.key == previewKey else { return nil }
        return entry.image
    }

    private var hasUserPreviewSource: Bool {
        userLatestPhoto != nil || (userLatestPhotoURL != nil && userLatestPhotoURL != unavailableFile)
    }

    private var availablePreviewSources: [CatalogPreviewSource] {
        CatalogPreviewSource.available(hasUserPhoto: hasUserPreviewSource)
    }

    @MainActor
    private func loadPreview(for key: PreviewKey) async {
        guard activePreviewImage == nil, !Task.isCancelled else { return }
        let mode = key.mode
        let userImage = userLatestPhoto
        let userURL = userLatestPhotoURL
        let maxEdge = previewMaxEdge
        let preview = await Task.detached(priority: .userInitiated) {
            FilmCatalogPreviewImageLoader.load(
                mode: mode,
                userImage: userImage,
                userURL: userURL,
                maxLongEdge: maxEdge
            )
        }.value
        guard !Task.isCancelled, key == previewKey else { return }
        if let preview {
            previews[mode] = (key, preview)
        } else if mode == .myShot {
            unavailableFile = userURL
            previewSourceMode = candidateFilter.prefersNightSample ? .night : .daylight
        }
    }

    private var candidateStock: FilmStock {
        recipeStore.stocks.first(where: { $0.id == candidateStockId }) ?? recipeStore.selectedStock
    }

    private var detailStock: FilmStock? {
        guard let id = detailStockId else { return nil }
        return recipeStore.stocks.first(where: { $0.id == id })
    }

    private var filteredSortedStocks: [FilmStock] {
        // Film Cabinet strictly showcases the 8 physical silver-gelatin films.
        // Darkroom toning cards live exclusively inside the Darkroom [ R 配方 ] index card box.
        let pool = recipeStore.stocks.filter { !$0.isCustom }
        let filtered = pool.filter { activeCabinetFilter.matches($0) }
        switch activeSort {
        case .preset:
            return filtered
        case .isoAsc:
            return filtered.sorted { $0.iso < $1.iso }
        case .isoDesc:
            return filtered.sorted { $0.iso > $1.iso }
        case .grain:
            return filtered.sorted { $0.params.grainStrength > $1.params.grainStrength }
        }
    }

    private var shelfRows: [[FilmStock]] {
        let list = filteredSortedStocks
        var rows: [[FilmStock]] = []
        var idx = 0
        while idx < list.count {
            let end = min(idx + 4, list.count)
            rows.append(Array(list[idx..<end]))
            idx = end
        }
        return rows
    }

    private var referenceConfig: MonochromeRenderConfig {
        switch compareBaseline {
        case .neutral:
            return MonochromeRenderConfig(
                params: .neutralDigitalReference,
                filter: .off,
                grainSeed: Float(1 + metalRefreshToken),
                maxAutoGain: opticalPrefs.activeMaxAutoGain
            )
        case .bareLens:
            return MonochromeRenderConfig(
                params: candidateStock.params,
                filter: .off,
                grainSeed: Float(1 + metalRefreshToken),
                maxAutoGain: opticalPrefs.activeMaxAutoGain
            )
        case .colorRaw:
            return MonochromeRenderConfig(
                params: candidateStock.params,
                filter: .off,
                bypassRaw: true,
                grainSeed: Float(1 + metalRefreshToken),
                maxAutoGain: opticalPrefs.activeMaxAutoGain
            )
        }
    }

    private var referenceLabel: String {
        compareBaseline.localizedLabel
    }

    private func filterDiscDisplayCode(_ filter: OpticalColorFilter) -> String {
        filter == .off ? "UV" : filter.rawValue
    }

    private func selectCandidateFilter(_ chosen: OpticalColorFilter) {
        HapticEngine.shared.dialTick()
        SoundEngine.shared.playFilterClick()
        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
            candidateFilter = chosen
            didUserOverrideFilter = true
            previewSourceMode = CatalogPreviewSource.autoSwitching(from: previewSourceMode, for: chosen)
        }
        metalRefreshToken += 1
    }

    private func mountSelectedFilterOnly() {
        HapticEngine.shared.switchSnap()
        SoundEngine.shared.playSwitchSnap()
        mountedFilter = candidateFilter
        onSelectFilter?(candidateFilter)
    }

    var body: some View {
        GeometryReader { rootGeo in
            let isLandscape = rootGeo.size.width > rootGeo.size.height * 1.05
            let isCompactLandscape = isLandscape && rootGeo.size.height < 520
            let globalFrame = rootGeo.frame(in: .global)
            ZStack {
                VStack(spacing: 0) {
                    sheetHeader

                    if isLandscape {
                        HStack(spacing: 12) {
                            // Left Stage: 100% dedicated full-height side-by-side A/B comparison
                            splitComparisonStageView(fixedHeight: nil)
                                .frame(width: max(290, min(rootGeo.size.width * 0.45, 420)))
                                .frame(maxHeight: .infinity)

                            // Right Stage: Balanced Smoked-Walnut Cabinet (Shelves + Spec Card + Recessed 35mm Film Chamber directly below)
                            VStack(spacing: isCompactLandscape ? 6 : 8) {
                                cabinetShelvesScrollView(compactLandscape: isCompactLandscape)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                                    )
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                                if isFilmSectionExpanded && !isDatasheetMode, let stock = detailStock {
                                    filmDatasheetDetailCard(stock: stock)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .transition(.move(edge: .bottom).combined(with: .opacity))
                                }

                                if isFilmSectionExpanded {
                                    bottomActionBarView(chamberHeight: isCompactLandscape ? 76 : 92)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                } else {
                                    bottomFilterMountDock(compact: true)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, isCompactLandscape ? 5 : 8)
                    } else if !isFilmSectionExpanded {
                        // Filter-Focused Zero-Void Portrait Layout:
                        // Cap stage height cleanly by width so portrait faces are never vertically stretched or cropped!
                        let maxPortraitFilterStageH = min(rootGeo.size.width * 0.90, 390)
                        splitComparisonStageView(fixedHeight: nil)
                            .frame(maxWidth: .infinity, minHeight: 220, maxHeight: maxPortraitFilterStageH)
                            .padding(.horizontal, 14)
                            .padding(.top, 4)
                            .padding(.bottom, 8)

                        Rectangle()
                            .fill(Color.white.opacity(0.10))
                            .frame(height: 0.7)

                        VStack(spacing: 0) {
                            filterDrawerHeaderBar(compact: false)

                            if isFilterSectionExpanded {
                                VStack(spacing: 0) {
                                    standingFilterDiscShelf(compactLandscape: false, soloExpanded: true)
                                    inlineOpticalFilterDatasheetCard(compact: false)
                                }
                                .transition(.opacity.combined(with: .move(edge: .top)))
                            }

                            filmDrawerHeaderBar(compact: false)
                        }
                        .background(walnutCabinetInteriorBackdrop)

                        bottomFilterMountDock(compact: false)
                    } else {
                        // Film-Expanded Portrait Layout:
                        // Smoothly compress top A/B stage when the Film Detail Card opens so BOTH rows of film boxes + nameplates stay 100% uncovered!
                        let hasDetailCard = (!isDatasheetMode && detailStock != nil)
                        let stageFraction: CGFloat = hasDetailCard
                            ? (isFilterSectionExpanded ? 0.185 : 0.205)
                            : (isFilterSectionExpanded ? 0.255 : 0.305)
                        let minH: CGFloat = hasDetailCard ? 146 : (isFilterSectionExpanded ? 198 : 226)
                        let maxH: CGFloat = hasDetailCard ? 196 : (isFilterSectionExpanded ? 268 : 316)
                        let portraitStageH = min(max(rootGeo.size.height * stageFraction, minH), maxH)
                        splitComparisonStageView(fixedHeight: portraitStageH)
                            .padding(.horizontal, 14)
                            .padding(.top, 4)
                            .padding(.bottom, hasDetailCard ? 4 : 7)

                        Rectangle()
                            .fill(Color.white.opacity(0.10))
                            .frame(height: 0.7)

                        cabinetShelvesScrollView(compactLandscape: false)

                        // Contextual Film Datasheet Detail Card (opens cleanly below BOTH uncovered shelf rows!)
                        if !isDatasheetMode, let stock = detailStock {
                            filmDatasheetDetailCard(stock: stock)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        // Bottom Pure Drag-to-Load Recessed 35mm Film-Loading Chamber
                        bottomActionBarView(chamberHeight: hasDetailCard ? 92 : 108)
                    }
                }
                .background(Color(red: 17.0 / 255.0, green: 16.0 / 255.0, blue: 15.0 / 255.0).ignoresSafeArea())

                // Floating lifted 3D film box ghost following the finger 1:1 during Drag-to-Load
                if let dragged = draggingStock, let loc = dragFingerLocation {
                    dragGhostBoxView(stock: dragged)
                        .position(loc)
                        .allowsHitTesting(false)
                        .zIndex(99)
                }
            }
            .onAppear { cabinetRootFrame = globalFrame }
            .onChange(of: globalFrame) { _, next in cabinetRootFrame = next }
        }
        .background(Color(red: 17.0 / 255.0, green: 16.0 / 255.0, blue: 15.0 / 255.0).ignoresSafeArea())
        .iosEdgeSwipeBack(isEnabled: draggingStock == nil && !showRecipeImportSheet) {
            dismiss()
        }
        .onPreferenceChange(CabinetDropZoneKey.self) { rect in
            dropZoneFrame = rect
        }
        .onAppear {
            FilmBoxThumbnailCache.shared.prewarm(names: recipeStore.stocks.map(\.studioBoxAssetName))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                metalRefreshToken += 1
            }
        }
        .task(id: previewKey) { [previewKey] in
            await loadPreview(for: previewKey)
        }
        .onChange(of: activeFilmDrag?.stockId) { oldId, newId in
            if oldId == nil, let startedId = newId {
                HapticEngine.shared.longPressEngage()
                SoundEngine.shared.playDetentTick()
                candidateStockId = startedId
            }
        }
        .onChange(of: isHoveringDropZone) { _, hovering in
            if hovering {
                HapticEngine.shared.vernierZeroDetent()
                SoundEngine.shared.playSwitchSnap()
            }
        }
        .sheet(isPresented: $showRecipeImportSheet) {
            RecipeImportSheet(initialPayload: nil) { imported in
                candidateStockId = imported.id
                onSelectStock(imported)
            }
            .environmentObject(recipeStore)
        }
        .sheet(item: $paywallContext) { ctx in
            DarkroomPaywallSheet(context: ctx)
                .environmentObject(storeManager)
        }
    }

    private var drawerToggleAnimation: Animation {
        reduceMotion
            ? .easeInOut(duration: 0.18)
            : .spring(response: 0.34, dampingFraction: 1.0)
    }

    private func toggleFilterSection() {
        HapticEngine.shared.switchSnap()
        SoundEngine.shared.playSwitchSnap()
        withAnimation(drawerToggleAnimation) {
            isFilterSectionExpanded.toggle()
            // Keep at least one drawer open so the comparison stage never stretches into narrow face-cropping slivers.
            if !isFilterSectionExpanded && !isFilmSectionExpanded {
                isFilmSectionExpanded = true
                compareBaseline = .neutral
                metalRefreshToken += 1
            } else if isFilterSectionExpanded && !isFilmSectionExpanded {
                compareBaseline = .bareLens
                metalRefreshToken += 1
            }
        }
    }

    private func toggleFilmSection() {
        HapticEngine.shared.switchSnap()
        SoundEngine.shared.playSwitchSnap()
        withAnimation(drawerToggleAnimation) {
            isFilmSectionExpanded.toggle()
            if !isFilmSectionExpanded {
                detailStockId = nil
                // Auto-expand Filter drawer whenever Film drawer is collapsed so both drawers are never closed simultaneously.
                if !isFilterSectionExpanded {
                    isFilterSectionExpanded = true
                }
                compareBaseline = .bareLens
                metalRefreshToken += 1
            }
        }
    }

    private func cabinetShelvesScrollView(compactLandscape: Bool) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 0) {
                // ── Section 1: Collapsible Optical Filter Drawer (默认从滤镜进展开、从胶卷进折叠，随时可开合)
                filterDrawerHeaderBar(compact: compactLandscape)

                if isFilterSectionExpanded {
                    VStack(spacing: 0) {
                        standingFilterDiscShelf(compactLandscape: compactLandscape)
                        inlineOpticalFilterDatasheetCard(compact: compactLandscape)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                // ── Section 2: Collapsible 35mm Film Cabinet Drawer (默认从胶卷进展开、从滤镜进折叠，随时可开合)
                filmDrawerHeaderBar(compact: compactLandscape)

                if isFilmSectionExpanded {
                    VStack(spacing: isDatasheetMode ? 9 : 0) {
                        if filteredSortedStocks.isEmpty {
                            Text(l10n.tr("当前筛选暂无胶卷"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(PlataColors.dimEngraving)
                                .padding(.vertical, 44)
                        } else if isDatasheetMode {
                            ForEach(filteredSortedStocks) { stock in
                                datasheetListRow(stock: stock)
                            }
                            .padding(.horizontal, 12)
                            .padding(.top, 10)
                        } else {
                            ForEach(Array(shelfRows.enumerated()), id: \.offset) { _, row in
                                walnutShelfRow(stocks: row, compactLandscape: compactLandscape)
                            }
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(.bottom, compactLandscape ? 6 : (detailStock != nil && isFilmSectionExpanded && !isDatasheetMode ? 10 : 14))
            .backgroundPreferenceValue(FilmHitAreas.self) { anchors in
                GeometryReader { proxy in
                    FilmHoldReader(areas: anchors.map { ($0.0, proxy[$0.1]) }, update: updateFilmDrag)
                }
            }
        }
        .onDisappear { activeFilmDrag = nil }
        .background(isDatasheetMode ? AnyView(Color(red: 17.0 / 255.0, green: 16.0 / 255.0, blue: 15.0 / 255.0)) : AnyView(walnutCabinetInteriorBackdrop))
    }

    // MARK: - Machined Collapsible Section Drawer Headers

    private func filterDrawerHeaderBar(compact: Bool) -> some View {
        let filterChanged = candidateFilter != mountedFilter
        return Button {
            toggleFilterSection()
        } label: {
            HStack(spacing: 8) {
                OpticalGlassLensBead(filter: candidateFilter, diameter: compact ? 13 : 15)

                Text(l10n.tr("光学滤镜"))
                    .font(.system(size: compact ? 11 : 12, weight: .bold))
                    .foregroundStyle(isFilterSectionExpanded ? .white : PlataColors.engravedLabel)

                Text("·")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(PlataColors.dimEngraving)

                Text("\(filterDiscDisplayCode(candidateFilter)) \(candidateFilter.shortNameZh)")
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(candidateFilter == .off ? PlataColors.dimEngraving : PlataColors.satinSilverLight)
                    .lineLimit(1)

                if filterChanged {
                    Text(l10n.tr("未装"))
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(PlataColors.crimsonAccent.opacity(0.92), in: Capsule())
                } else if candidateFilter != .off {
                    CrimsonPilotDot(size: 4.5, glow: false)
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Text(l10n.tr(isFilterSectionExpanded ? "收起" : "展开"))
                        .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold))
                        .foregroundStyle(isFilterSectionExpanded ? PlataColors.dimEngraving : PlataColors.satinSilverLight)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(isFilterSectionExpanded ? PlataColors.dimEngraving : PlataColors.satinSilverLight)
                        .rotationEffect(.degrees(isFilterSectionExpanded ? 180 : 0))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.black.opacity(0.36), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.6))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: compact ? 36 : 42)
            .background(
                LinearGradient(
                    colors: isFilterSectionExpanded
                        ? [Color(white: 0.19), Color(white: 0.13)]
                        : [Color(white: 0.15), Color(white: 0.10)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white.opacity(0.11)).frame(height: 0.6)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.black.opacity(0.88)).frame(height: 1.0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(l10n.tr(isFilterSectionExpanded ? "收起光学滤镜" : "展开光学滤镜"))
    }

    private func filmDrawerHeaderBar(compact: Bool) -> some View {
        Button {
            toggleFilmSection()
        } label: {
            HStack(spacing: 8) {
                CrimsonPilotDot(size: isFilmSectionExpanded ? 5.5 : 4.5, glow: isFilmSectionExpanded)

                Text(l10n.tr("胶卷陈列柜"))
                    .font(.system(size: compact ? 11 : 12, weight: .bold))
                    .foregroundStyle(isFilmSectionExpanded ? .white : PlataColors.engravedLabel)

                Text("·")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(PlataColors.dimEngraving)

                Text("\(candidateStock.code) · ISO \(candidateStock.iso)")
                    .font(.system(size: compact ? 10.5 : 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .lineLimit(1)

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Text(l10n.tr(isFilmSectionExpanded ? "收起" : "展开"))
                        .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold))
                        .foregroundStyle(isFilmSectionExpanded ? PlataColors.dimEngraving : PlataColors.satinSilverLight)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(isFilmSectionExpanded ? PlataColors.dimEngraving : PlataColors.satinSilverLight)
                        .rotationEffect(.degrees(isFilmSectionExpanded ? 180 : 0))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.black.opacity(0.36), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.6))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: compact ? 36 : 42)
            .background(
                LinearGradient(
                    colors: isFilmSectionExpanded
                        ? [Color(white: 0.19), Color(white: 0.13)]
                        : [Color(white: 0.15), Color(white: 0.10)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(alignment: .top) {
                Rectangle().fill(Color.white.opacity(0.11)).frame(height: 0.6)
            }
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.black.opacity(0.88)).frame(height: 1.0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(l10n.tr(isFilmSectionExpanded ? "收起胶卷陈列柜" : "展开胶卷陈列柜"))
    }

    // MARK: - Unified Inline Optical Filter Datasheet Card (Eliminates Separate Filter Page Duplication)

    private func inlineOpticalFilterDatasheetCard(compact: Bool) -> some View {
        let filterChanged = candidateFilter != mountedFilter
        return VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            HStack(spacing: 7) {
                OpticalGlassLensBead(filter: candidateFilter, diameter: 16)
                Text(candidateFilter.localizedTitle)
                    .font(.system(size: compact ? 12.5 : 13.5, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if !storeManager.isFilterUnlocked(candidateFilter) {
                    Ag47ProMicroBadge(compact: true, showLock: true)
                }

                Spacer(minLength: 4)

                Text(candidateFilter.opticalSpecBadge)
                    .font(.system(size: 9.2, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(Color.white.opacity(0.07), in: Capsule())

                Text(candidateFilter.filterFactorLabel)
                    .font(.system(size: 9.2, weight: .bold, design: .monospaced))
                    .foregroundStyle(candidateFilter == .off ? PlataColors.dimEngraving : Color(red: 245.0 / 255.0, green: 214.0 / 255.0, blue: 152.0 / 255.0))
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(Color.black.opacity(0.45), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.6))
            }

            // 3-channel tonal response chips (Sky / Foliage / Portrait / Halation etc.)
            HStack(spacing: 6) {
                ForEach(Array(candidateFilter.toneImpactTags.enumerated()), id: \.offset) { _, tag in
                    let arrow: String = {
                        switch tag.delta {
                        case 2:  return "↑↑"
                        case 1:  return "↑"
                        case -1: return "↓"
                        case -2: return "↓↓"
                        default: return "—"
                        }
                    }()
                    let tint: Color = {
                        if tag.delta > 0 { return Color(red: 238.0 / 255.0, green: 224.0 / 255.0, blue: 186.0 / 255.0) }
                        if tag.delta < 0 { return Color(red: 162.0 / 255.0, green: 194.0 / 255.0, blue: 228.0 / 255.0) }
                        return PlataColors.dimEngraving
                    }()
                    HStack(spacing: 4) {
                        Text(tag.label)
                            .font(.system(size: compact ? 9.5 : 10, weight: .medium))
                            .foregroundStyle(PlataColors.engravedLabel)
                        Text(arrow)
                            .font(.system(size: compact ? 9.5 : 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(tint)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, compact ? 4 : 5)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 0.6)
                    )
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                Text(candidateFilter.opticalSummaryZh)
                    .font(.system(size: compact ? 10.8 : 11.6, weight: .regular))
                    .foregroundStyle(PlataColors.engravedLabel.opacity(0.86))
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if onSelectFilter != nil && isFilmSectionExpanded {
                    Button {
                        mountSelectedFilterOnly()
                    } label: {
                        HStack(spacing: 3.5) {
                            Image(systemName: filterChanged ? "camera.filters" : "checkmark")
                                .font(.system(size: 8.5, weight: .bold))
                            Text(filterChanged ? l10n.tr("装上") : l10n.tr("已装"))
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .foregroundStyle(filterChanged ? .white : PlataColors.satinSilverMid)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            filterChanged ? PlataColors.crimsonAccent.opacity(0.92) : Color.white.opacity(0.08),
                            in: Capsule()
                        )
                        .overlay(
                            Capsule().stroke(
                                filterChanged ? Color.white.opacity(0.32) : Color.white.opacity(0.14),
                                lineWidth: 0.6
                            )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!filterChanged)
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, compact ? 8 : 10)
        .background(Color(red: 22.0 / 255.0, green: 21.0 / 255.0, blue: 20.0 / 255.0))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.90)).frame(height: 1.2)
        }
    }

    // MARK: - Bottom Optical Filter Mount Dock (shown when Film Cabinet is collapsed)

    private func bottomFilterMountDock(compact: Bool) -> some View {
        let isFilterLocked = !storeManager.isFilterUnlocked(candidateFilter)
        return HStack(spacing: 10) {
            if isFilterLocked {
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playFilterClick()
                    mountedFilter = candidateFilter
                    onSelectFilter?(candidateFilter)
                    dismiss()
                } label: {
                    Text(l10n.tr("取景试看"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PlataColors.engravedLabel)
                        .padding(.horizontal, 14)
                        .frame(height: compact ? 40 : 46)
                        .background(SculptedKeyBackground(cornerRadius: 10))
                }
                .buttonStyle(MachinedButtonStyle())
            } else if candidateFilter != .off {
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    candidateFilter = .off
                    mountedFilter = .off
                    onSelectFilter?(.off)
                    dismiss()
                } label: {
                    Text(l10n.tr("卸下滤镜"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(PlataColors.engravedLabel)
                        .padding(.horizontal, 14)
                        .frame(height: compact ? 40 : 46)
                        .background(SculptedKeyBackground(cornerRadius: 10))
                }
                .buttonStyle(MachinedButtonStyle())
            }

            Button {
                HapticEngine.shared.shutterRelease()
                SoundEngine.shared.playFilterClick()
                if isFilterLocked {
                    paywallContext = .proFilter(title: candidateFilter.localizedTitle)
                } else {
                    mountedFilter = candidateFilter
                    onSelectFilter?(candidateFilter)
                    dismiss()
                }
            } label: {
                HStack(spacing: 7) {
                    if isFilterLocked {
                        Ag47ProMicroBadge(compact: true, showLock: true)
                    } else {
                        OpticalGlassLensBead(filter: candidateFilter, diameter: 16)
                    }
                    Text(isFilterLocked
                         ? l10n.trf("解锁 · %@", candidateFilter.localizedTitle)
                         : (candidateFilter == .off
                            ? l10n.tr("使用无滤镜")
                            : l10n.trf("旋入 %@", candidateFilter.localizedTitle)))
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .frame(height: compact ? 40 : 46)
                .background(SculptedKeyBackground(cornerRadius: 10, isCrimsonAccented: true))
            }
            .buttonStyle(MachinedButtonStyle())
        }
        .padding(.horizontal, compact ? 4 : 12)
        .padding(.top, compact ? 4 : 8)
        .padding(.bottom, compact ? 4 : 12)
        .background(compact ? Color.clear : Color(red: 14.0 / 255.0, green: 13.0 / 255.0, blue: 12.0 / 255.0))
    }

    // MARK: - Brushed Titanium Cabinet Header

    private var sheetHeader: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                CrimsonPilotDot(size: 7)
                Text(l10n.tr("胶卷与滤镜"))
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(PlataColors.engravedLabel)
            }

            Spacer(minLength: 4)

            // Minimal Display Mode Switch tucked cleanly into top header: [ 柜台 | 数据 ]
            HStack(spacing: 2) {
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(.easeInOut(duration: 0.18)) { isDatasheetMode = false }
                } label: {
                    Text(l10n.tr("柜台"))
                        .font(.system(size: 10.5, weight: !isDatasheetMode ? .bold : .medium))
                        .foregroundStyle(!isDatasheetMode ? .white : PlataColors.dimEngraving)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(
                            !isDatasheetMode ? AnyShapeStyle(PlataColors.keyFaceTop) : AnyShapeStyle(Color.clear),
                            in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(drawerToggleAnimation) {
                        isDatasheetMode = true
                        if !isFilmSectionExpanded {
                            isFilmSectionExpanded = true
                        }
                    }
                } label: {
                    Text(l10n.tr("数据"))
                        .font(.system(size: 10.5, weight: isDatasheetMode ? .bold : .medium))
                        .foregroundStyle(isDatasheetMode ? .white : PlataColors.dimEngraving)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .background(
                            isDatasheetMode ? AnyShapeStyle(PlataColors.keyFaceTop) : AnyShapeStyle(Color.clear),
                            in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(2)
            .cncRecessedWell(cornerRadius: 6.5)

            // Compact Offline Recipe Import icon button
            Button {
                HapticEngine.shared.keyClick()
                SoundEngine.shared.playFilterClick()
                showRecipeImportSheet = true
            } label: {
                Image(systemName: "qrcode.viewfinder")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                    .frame(width: 32, height: 32)
                    .background(SculptedKeyBackground(cornerRadius: 7))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(MachinedButtonStyle())
            .accessibilityLabel(l10n.tr("导入配方"))

            // Clean sculpted close button in top-right header (gives bottom full width to the open 35mm camera chamber!)
            Button {
                HapticEngine.shared.keyClick()
                SoundEngine.shared.playFilterClick()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .frame(width: 32, height: 32)
                    .background(SculptedKeyBackground(cornerRadius: 7))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(MachinedButtonStyle())
            .accessibilityLabel(l10n.tr("取消"))
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .background(
            LinearGradient(
                colors: [Color(white: 0.14), Color(white: 0.09)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    // MARK: - Dual Side-by-Side Identical Vertical Portrait Comparison Stage (Zero Wipe Required!)

    @ViewBuilder
    private func splitComparisonStageView(fixedHeight: CGFloat?) -> some View {
        let stage = HStack(spacing: 5) {
            // Left Vertical Frame: Selected Film Emulsion (full identical portrait/architecture framing!)
            ZStack(alignment: .bottomLeading) {
                MonochromeMetalView(
                    sourceImage: activePreviewImage,
                    frameBridge: nil,
                    config: MonochromeRenderConfig(
                        params: candidateStock.params,
                        filter: candidateFilter,
                        grainSeed: Float(1 + metalRefreshToken),
                        maxAutoGain: opticalPrefs.activeMaxAutoGain
                    )
                )

                HStack(spacing: 4.5) {
                    CrimsonPilotDot(size: 4.5, glow: false)
                    Text(candidateFilter == .off ? candidateStock.code : "\(candidateStock.code) · \(candidateFilter.rawValue)")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(Color.black.opacity(0.74), in: Capsule())
                .padding(7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.white.opacity(0.22), lineWidth: 0.9)
            )

            // Right Vertical Frame: Reference Comparison (Neutral B&W / Bare Lens / Original Color RGB)
            ZStack(alignment: .bottomTrailing) {
                MonochromeMetalView(
                    sourceImage: activePreviewImage,
                    frameBridge: nil,
                    config: referenceConfig
                )

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    compareBaseline = compareBaseline.next()
                    metalRefreshToken += 1
                } label: {
                    Text(referenceLabel)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PlataColors.satinSilverLight)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Color.black.opacity(0.74), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .padding(7)

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    let list = availablePreviewSources
                    let idx = list.firstIndex(of: previewSourceMode) ?? 0
                    previewSourceMode = list[(idx + 1) % list.count]
                    metalRefreshToken += 1
                } label: {
                    Text("\(previewSourceMode.localizedLabel) ⇄")
                        .font(.system(size: 9.2, weight: .semibold))
                        .foregroundStyle(PlataColors.satinSilverLight)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color.white.opacity(0.20), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
            )
        }
        if let fixedHeight {
            stage
                .frame(height: fixedHeight)
                .shadow(color: .black.opacity(0.72), radius: 7, y: 3)
        } else {
            stage
                .shadow(color: .black.opacity(0.72), radius: 7, y: 3)
        }
    }

    // MARK: - Smoked-Walnut Multi-Shelf Physical 35mm Film Cabinet (4 Boxes per Shelf)

    private var walnutCabinetInteriorBackdrop: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 28.0 / 255.0, green: 21.0 / 255.0, blue: 17.0 / 255.0),
                    Color(red: 19.0 / 255.0, green: 14.0 / 255.0, blue: 11.0 / 255.0),
                    Color(red: 24.0 / 255.0, green: 18.0 / 255.0, blue: 14.0 / 255.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            // Subtle vertical walnut grain striations
            Canvas { ctx, size in
                let step: CGFloat = 14
                var x: CGFloat = 0
                var idx = 0
                while x < size.width {
                    let opacity = (idx % 3 == 0) ? 0.06 : 0.025
                    ctx.fill(
                        Path(CGRect(x: x, y: 0, width: 2.5, height: size.height)),
                        with: .color(Color.black.opacity(opacity))
                    )
                    x += step
                    idx += 1
                }
            }
            .allowsHitTesting(false)
        }
    }

    // MARK: - Proposal D: Standing 3/4 CNC Optical Filter Disc Shelf (Matching Walnut Cabinet Perspective)

    private func standingFilterDiscShelf(compactLandscape: Bool, soloExpanded: Bool = false) -> some View {
        let filters = OpticalColorFilter.dialOrder
        let discHeight: CGFloat = compactLandscape ? 42 : (soloExpanded ? 56 : 50)
        let deckHeight: CGFloat = compactLandscape ? 60 : (soloExpanded ? 80 : 72)

        return VStack(spacing: 0) {
            // Warm museum top-down illumination + 7 standing ultra-thin translucent 3/4 CNC filter discs
            ZStack(alignment: .bottom) {
                // Warm museum cabinet backlight behind the translucent glass discs so wood grain & light shine THROUGH!
                LinearGradient(
                    colors: [
                        Color(red: 92.0 / 255.0, green: 66.0 / 255.0, blue: 46.0 / 255.0).opacity(0.62),
                        Color(red: 58.0 / 255.0, green: 42.0 / 255.0, blue: 30.0 / 255.0).opacity(0.38),
                        Color.black.opacity(0.24)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Visible fine vertical walnut cabinet slats behind the glass so transparency reads immediately!
                Canvas { ctx, size in
                    let step: CGFloat = 11
                    var x: CGFloat = 3
                    var idx = 0
                    while x < size.width {
                        let light = (idx % 2 == 0)
                        ctx.fill(
                            Path(CGRect(x: x, y: 0, width: light ? 1.4 : 2.2, height: size.height)),
                            with: .color(light ? Color(red: 196.0 / 255.0, green: 148.0 / 255.0, blue: 102.0 / 255.0).opacity(0.16) : Color.black.opacity(0.20))
                        )
                        x += step
                        idx += 1
                    }
                }
                .allowsHitTesting(false)

                // Receding dark titanium shelf floor plane catching luminous colored optical caustic light
                LinearGradient(
                    colors: [
                        Color(white: 0.14).opacity(0.76),
                        Color(white: 0.25).opacity(0.94),
                        Color(white: 0.19)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: compactLandscape ? 16 : 21)
                .overlay(alignment: .top) {
                    Rectangle().fill(Color.black.opacity(0.55)).frame(height: 0.8)
                }

                // 7 Standing 3/4 CNC Optical Glass Filter Discs
                HStack(spacing: compactLandscape ? 2 : 3) {
                    ForEach(filters) { f in
                        let isSelected = (f == candidateFilter)
                        let isLocked = !storeManager.isFilterUnlocked(f)
                        Button {
                            selectCandidateFilter(f)
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                StandingOpticalFilterDiscView(
                                    filter: f,
                                    isSelected: isSelected,
                                    discHeight: discHeight
                                )
                                if isLocked {
                                    Ag47ProMicroBadge(compact: true)
                                        .scaleEffect(0.76, anchor: .topTrailing)
                                        .padding(.top, 2)
                                        .padding(.trailing, 1)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(f.localizedTitle)，\(f.moodTaglineZh)")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, compactLandscape ? 5 : 7)
            }
            .frame(height: deckHeight)

            // Brushed-Steel Horizontal Shelf Lip: Filter Codes + Crimson Active Underline + Mood Tagline Bar
            VStack(spacing: 0) {
                // Machined metallic top bevel catching ambient glow
                LinearGradient(
                    colors: [Color(white: 0.50), Color(white: 0.26)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 1.4)

                // Brushed aluminum code strip: UV · Y2 · O2 · R25 · G11 · BM · ST
                HStack(spacing: compactLandscape ? 2 : 3) {
                    ForEach(filters) { f in
                        let isSelected = (f == candidateFilter)
                        Button {
                            selectCandidateFilter(f)
                        } label: {
                            VStack(spacing: 2.5) {
                                Text(filterDiscDisplayCode(f))
                                    .font(.system(size: compactLandscape ? 8.5 : 9.8, weight: isSelected ? .black : .semibold, design: .monospaced))
                                    .foregroundStyle(isSelected ? Color(white: 0.08) : Color(white: 0.22))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)

                                RoundedRectangle(cornerRadius: 1, style: .continuous)
                                    .fill(isSelected ? PlataColors.crimsonAccent : Color.clear)
                                    .frame(width: isSelected ? 24 : 0, height: 2.2)
                                    .shadow(color: isSelected ? PlataColors.crimsonAccent.opacity(0.65) : .clear, radius: 2)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, compactLandscape ? 2.5 : 3.5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .background(
                    LinearGradient(
                        colors: [Color(white: 0.64), Color(white: 0.50)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                // Thin dark bottom bevel cleanly separating the filter disc rail from the inline Optical Datasheet Card below
                Rectangle().fill(Color.black.opacity(0.90)).frame(height: 1.2)
            }
            .shadow(color: .black.opacity(0.55), radius: 4, y: 3)
        }
    }

    private func walnutShelfRow(stocks: [FilmStock], compactLandscape: Bool = false) -> some View {
        VStack(spacing: 0) {
            // Recessed warm museum under-shelf illumination + 4 upright 3D film boxes
            ZStack(alignment: .top) {
                // Soft warm museum overhead light falloff from shelf above
                LinearGradient(
                    colors: [
                        Color(red: 255.0 / 255.0, green: 236.0 / 255.0, blue: 204.0 / 255.0).opacity(0.11),
                        Color.clear,
                        Color.black.opacity(0.32)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { slot in
                        if slot < stocks.count {
                            cabinetBoxCell(stock: stocks[slot])
                        } else {
                            Color.clear
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, compactLandscape ? 5 : 9)
                .padding(.bottom, compactLandscape ? 3 : 5)
            }
            .frame(height: compactLandscape ? 78 : 96)

            // Physical Anodized Gunmetal Shelf Deck & Front Lip with 4 Riveted Brushed-Steel Nameplates
            VStack(spacing: 0) {
                // Top shelf ledge highlight catching light from boxes
                LinearGradient(
                    colors: [Color(white: 0.28), Color(white: 0.16)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: compactLandscape ? 3 : 4)

                // Front shelf lip carrying 4 engraved steel nameplates
                HStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { slot in
                        if slot < stocks.count {
                            shelfNameplate(stock: stocks[slot])
                        } else {
                            Color.clear
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, compactLandscape ? 3.5 : 5)
                .background(
                    LinearGradient(
                        colors: [Color(white: 0.16), Color(white: 0.09)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.black.opacity(0.95)).frame(height: 1.5)
                }
            }
            .shadow(color: .black.opacity(0.75), radius: 5, y: 4)
        }
    }

    private func cabinetBoxCell(stock: FilmStock) -> some View {
        let isSelected = stock.id == candidateStockId
        let isDraggingThis = draggingStock?.id == stock.id
        let cachedThumb = FilmBoxThumbnailCache.shared.cachedImage(named: stock.studioBoxAssetName)

        return ZStack(alignment: .bottom) {
            // Subtle warm museum spotlight halo behind selected film box
            if isSelected {
                RadialGradient(
                    colors: [
                        Color(red: 255.0 / 255.0, green: 232.0 / 255.0, blue: 192.0 / 255.0).opacity(0.30),
                        Color.clear
                    ],
                    center: .top,
                    startRadius: 2,
                    endRadius: 56
                )
                .allowsHitTesting(false)
            }

            // Realistic grounded contact shadow on the shelf beneath the box
            Ellipse()
                .fill(Color.black.opacity(isSelected ? 0.80 : 0.65))
                .frame(height: 9)
                .blur(radius: 3)
                .padding(.horizontal, 6)
                .offset(y: 2)

            // Pre-decoded cached 3D 35mm film carton artwork (60fps zero-jank rendering!)
            Group {
                if let img = cachedThumb {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.medium)
                        .aspectRatio(contentMode: .fit)
                } else {
                    FilmBoxArtView(stock: stock, compact: true)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 82)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(
                        isSelected ? PlataColors.satinSilverLight.opacity(0.82) : Color.white.opacity(0.08),
                        lineWidth: isSelected ? 1.2 : 0.6
                    )
            )
            .overlay(alignment: .topTrailing) {
                if !storeManager.isStockUnlocked(stock.id) {
                    Ag47ProMicroBadge(compact: true)
                        .padding(3.5)
                }
            }
            .scaleEffect(isSelected ? 1.05 : 1.0)
            .offset(y: isSelected ? -3 : 0)
            .opacity(isDraggingThis ? 0.25 : 1.0)
            .shadow(color: .black.opacity(0.65), radius: isSelected ? 6 : 3, y: 3)
            .animation(.spring(response: 0.24, dampingFraction: 0.80), value: isSelected)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .contentShape(Rectangle())
        .onTapGesture {
            selectAndInspectStock(stock)
        }
        .anchorPreference(key: FilmHitAreas.self, value: .bounds) { [(stock.id, $0)] }
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier("film.box.\(stock.id)")
        .accessibilityLabel(stock.code)
        .accessibilityHint(l10n.tr("长按拖至底部装卷"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { selectAndInspectStock(stock) }
        .accessibilityAction(named: Text(l10n.tr("装入胶卷"))) { loadStockAndDismiss(stock) }
    }

    private func loadStockAndDismiss(_ stock: FilmStock) {
        HapticEngine.shared.filmLoadConfirm()
        SoundEngine.shared.playFilmLoad()
        onSelectStock(stock)
        if didUserOverrideFilter || candidateFilter != activeFilter {
            onSelectFilter?(candidateFilter)
        }
        dismiss()
    }

    private func updateFilmDrag(_ id: String?, location: CGPoint, released: Bool) {
        guard let id, let stock = recipeStore.stocks.first(where: { $0.id == id }) else {
            activeFilmDrag = nil
            return
        }
        if !released {
            activeFilmDrag = FilmDragSession(stockId: id, globalLocation: location)
            return
        }
        let wasActive = activeFilmDrag?.stockId == id
        activeFilmDrag = nil
        if wasActive, !dropZoneFrame.isEmpty, dropZoneFrame.insetBy(dx: -18, dy: -36).contains(location) {
            loadStockAndDismiss(stock)
        }
    }

    private func selectAndInspectStock(_ stock: FilmStock) {
        HapticEngine.shared.dialTick()
        SoundEngine.shared.playDetentTick()
        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
            candidateStockId = stock.id
            detailStockId = stock.id
            if !didUserOverrideFilter && stock.params.defaultFilter != .off {
                candidateFilter = stock.params.defaultFilter
            }
        }
        metalRefreshToken += 1
    }

    private func datasheetListRow(stock: FilmStock) -> some View {
        let isSelected = stock.id == candidateStockId
        let isLoaded = stock.id == recipeStore.selectedStockId
        let cachedThumb = FilmBoxThumbnailCache.shared.cachedImage(named: stock.studioBoxAssetName)

        return HStack(spacing: 11) {
            Group {
                if let img = cachedThumb {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.medium)
                        .aspectRatio(contentMode: .fit)
                } else {
                    FilmBoxArtView(stock: stock, compact: true)
                }
            }
            .frame(width: 92, height: 70)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(isSelected ? PlataColors.satinSilverLight.opacity(0.75) : Color.white.opacity(0.10), lineWidth: 0.9)
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(stock.code)
                        .font(.system(size: 13, weight: .black, design: .monospaced))
                        .foregroundStyle(.white)
                    Text(stock.isoDINStamp)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PlataColors.dimEngraving)
                    if !storeManager.isStockUnlocked(stock.id) {
                        Ag47ProMicroBadge(compact: true)
                    }
                    Spacer(minLength: 2)
                    if isLoaded {
                        Text(l10n.tr("• 已装入"))
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(PlataColors.crimsonReadout)
                    } else {
                        Button {
                            loadStockAndDismiss(stock)
                        } label: {
                            Text(l10n.tr("装入胶卷"))
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(PlataColors.crimsonAccent.opacity(0.92), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Text("\(stock.displayName) · \(stock.summary)")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(white: 0.78))
                    .lineLimit(2)
                TonalZoneStrip(params: stock.params)
            }
        }
        .padding(10)
        .background(
            SculptedKeyBackground(
                cornerRadius: 10,
                isDepressed: isSelected,
                isCrimsonAccented: false
            )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isSelected ? Color.white.opacity(0.68) : Color.white.opacity(0.08), lineWidth: isSelected ? 1.1 : 0.6)
        )
        .contentShape(Rectangle())
        .opacity(draggingStock?.id == stock.id ? 0.28 : 1.0)
        .onTapGesture {
            selectAndInspectStock(stock)
        }
        .anchorPreference(key: FilmHitAreas.self, value: .bounds) { [(stock.id, $0)] }
    }

    private func shelfNameplate(stock: FilmStock) -> some View {
        let isSelected = stock.id == candidateStockId
        let isLoaded = stock.id == recipeStore.selectedStockId

        return HStack(spacing: 3) {
            if isSelected || isLoaded {
                Circle()
                    .fill(PlataColors.crimsonAccent)
                    .frame(width: 4.5, height: 4.5)
                    .shadow(color: PlataColors.crimsonAccent.opacity(0.8), radius: 2)
            }
            Text(stock.code)
                .font(.system(size: 8.8, weight: isSelected ? .black : .bold, design: .monospaced))
                .foregroundStyle(isSelected ? Color(white: 0.08) : Color(white: 0.22))
                .lineLimit(1)
                .minimumScaleFactor(0.70)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .frame(height: 17)
        .background(
            LinearGradient(
                colors: isSelected
                    ? [Color(white: 0.90), Color(white: 0.76)]
                    : [Color(white: 0.70), Color(white: 0.56)],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: 2.5, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .stroke(Color.black.opacity(0.65), lineWidth: 0.6)
        )
        .contentShape(Rectangle())
        .opacity(draggingStock?.id == stock.id ? 0.28 : 1.0)
        .onTapGesture {
            selectAndInspectStock(stock)
        }
        .anchorPreference(key: FilmHitAreas.self, value: .bounds) { [(stock.id, $0)] }
    }

    private func dragGhostBoxView(stock: FilmStock) -> some View {
        let thumb = FilmBoxThumbnailCache.shared.cachedImage(named: stock.studioBoxAssetName)
        return VStack(spacing: 3) {
            Group {
                if let img = thumb {
                    Image(uiImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    FilmBoxArtView(stock: stock, compact: true)
                }
            }
            .frame(width: 96, height: 78)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(isHoveringDropZone ? PlataColors.crimsonAccent : PlataColors.satinSilverLight, lineWidth: 1.5)
            )
            Text(stock.code)
                .font(.system(size: 9.5, weight: .black, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(isHoveringDropZone ? PlataColors.crimsonAccent : Color.black.opacity(0.82), in: Capsule())
        }
        .scaleEffect(isHoveringDropZone ? 0.92 : 1.12)
        .shadow(color: .black.opacity(0.85), radius: 14, y: 10)
    }

    // MARK: - Clean Full-Width Film Datasheet Detail Strip (Tap to Inspect; Drag Any Roll into 35mm Chamber to Load!)

    private func filmDatasheetDetailCard(stock: FilmStock) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text(stock.code)
                    .font(.system(size: 13.5, weight: .black, design: .monospaced))
                    .foregroundStyle(PlataColors.engravedLabel)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Text(stock.isoDINStamp)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.dimEngraving)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text("· \(stock.params.toning.localizedTitle)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(PlataColors.satinSilverMid)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 2)
                if !storeManager.isStockUnlocked(stock.id) {
                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        paywallContext = .proFilm(code: stock.code)
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 8, weight: .bold))
                            Text(l10n.tr("Ag47+"))
                                .font(.system(size: 9.8, weight: .bold))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0))
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3.5)
                        .background(Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0).opacity(0.14), in: Capsule())
                        .overlay(
                            Capsule().stroke(Color(red: 226.0 / 255.0, green: 200.0 / 255.0, blue: 148.0 / 255.0).opacity(0.45), lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                }
                if stock.id == recipeStore.selectedStockId {
                    Text(l10n.tr("• 已装入"))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(PlataColors.crimsonReadout)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    Button {
                        loadStockAndDismiss(stock)
                    } label: {
                        Text(l10n.tr("装入胶卷"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(PlataColors.crimsonAccent.opacity(0.94), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                }
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        detailStockId = nil
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(PlataColors.dimEngraving)
                        .frame(width: 22, height: 22)
                        .background(Color.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
            }

            Text("\(stock.displayName) · \(stock.summary)")
                .font(.system(size: 11.5))
                .foregroundStyle(Color(white: 0.80))
                .lineLimit(2)

            TonalZoneStrip(params: stock.params)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7.5)
        .background(
            LinearGradient(
                colors: [Color(white: 0.14), Color(white: 0.10)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .overlay(alignment: .top) {
            Rectangle().fill(PlataColors.satinSilverMid.opacity(0.35)).frame(height: 0.8)
        }
    }

    // MARK: - Photorealistic Opened 35mm German Mechanical Camera Film Chamber (Rewind Fork + Steel Rails + Shutter Gate + Toothed Sprocket + Slotted Take-Up Spool!)

    private func bottomActionBarView(chamberHeight: CGFloat) -> some View {
        let isDragging = (draggingStock != nil)
        let activeTarget = draggingStock ?? candidateStock
        let isCandidateNew = activeTarget.id != recipeStore.selectedStockId
        return ZStack {
            VulcaniteLeatheretteBackground()

            HStack(spacing: 10) {
                MachinedSlottedScrew(diameter: 8.5, angleDegrees: -28)

                // Full uncropped opened 35mm mechanical film back cavity (aspect 2.087:1 = 250×120pt)
                ZStack {
                    Image("film_chamber_35mm")
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)

                    // Left cylindrical cassette bay warm magnetic highlight while dragging a film roll
                    if isDragging || isHoveringDropZone {
                        HStack(spacing: 0) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    RadialGradient(
                                        colors: [
                                            PlataColors.crimsonAccent.opacity(isHoveringDropZone ? 0.50 : 0.24),
                                            Color.clear
                                        ],
                                        center: .center,
                                        startRadius: 4,
                                        endRadius: 44
                                    )
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(
                                            isHoveringDropZone ? Color.white.opacity(0.88) : PlataColors.crimsonAccent.opacity(0.82),
                                            style: StrokeStyle(lineWidth: isHoveringDropZone ? 1.8 : 1.1, dash: isHoveringDropZone ? [] : [4, 3])
                                        )
                                )
                                .padding(.leading, 7)
                                .padding(.vertical, 8)
                                .frame(width: 66)
                            Spacer(minLength: 0)
                        }
                        .allowsHitTesting(false)
                    }

                    // Minimal engraved shutter-gate status micro-pill (tap chamber to load immediately, or long-press drag roll into bay!)
                    HStack(spacing: 5) {
                        CrimsonPilotDot(size: isHoveringDropZone ? 7.0 : 5.0, glow: isHoveringDropZone || isDragging || isCandidateNew)
                        Text(
                            isHoveringDropZone
                                ? l10n.trf("松手咔嗒上膛 · %@", activeTarget.code)
                                : isDragging
                                    ? l10n.trf("拖入 35mm 片仓 · %@", activeTarget.code)
                                    : isCandidateNew
                                        ? l10n.trf("装入胶卷 · %@", activeTarget.code)
                                        : l10n.trf("已装入 · %@", activeTarget.code)
                        )
                        .font(.system(size: isHoveringDropZone || isCandidateNew ? 10.2 : 9.4, weight: .bold, design: .monospaced))
                        .foregroundStyle(isHoveringDropZone || isCandidateNew ? Color.white : Color(white: 0.88))
                        .lineLimit(1)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(
                        (isHoveringDropZone || isCandidateNew ? PlataColors.crimsonAccent.opacity(0.92) : Color.black.opacity(0.76)),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .stroke(
                                isHoveringDropZone || isCandidateNew ? Color.white.opacity(0.78) : Color.white.opacity(0.20),
                                lineWidth: 0.7
                            )
                    )
                    .offset(x: -10, y: 2)
                    .allowsHitTesting(false)
                }
                .aspectRatio(1200.0 / 575.0, contentMode: .fit)
                .frame(height: chamberHeight)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(
                            isHoveringDropZone
                                ? PlataColors.crimsonAccent
                                : (isDragging || isCandidateNew)
                                    ? PlataColors.crimsonAccent.opacity(0.78)
                                    : Color.white.opacity(0.22),
                            lineWidth: isHoveringDropZone ? 2.0 : 1.0
                        )
                )
                .shadow(
                    color: isHoveringDropZone ? PlataColors.crimsonAccent.opacity(0.65) : Color.black.opacity(0.85),
                    radius: isHoveringDropZone ? 14 : 6,
                    y: 3
                )
                .scaleEffect(isHoveringDropZone ? 1.03 : 1.0)
                .animation(.spring(response: 0.2, dampingFraction: 0.78), value: isHoveringDropZone)
                .contentShape(Rectangle())
                .onTapGesture {
                    loadStockAndDismiss(candidateStock)
                }
                .background(
                    GeometryReader { g in
                        Color.clear.preference(key: CabinetDropZoneKey.self, value: g.frame(in: .global))
                    }
                )

                MachinedSlottedScrew(diameter: 8.5, angleDegrees: 38)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.8)
        }
    }


}

/// Proposal D: Photorealistic True-RGBA Translucent Standing 3/4 CNC Optical Glass Filter Disc
/// Rendered from studio-grade diamond-knurled optical glass sprites with per-pixel alpha translucency
/// so the backlit smoked-walnut cabinet wood & titanium horizon shine cleanly through the lens!
private struct StandingOpticalFilterDiscView: View {
    let filter: OpticalColorFilter
    let isSelected: Bool
    let discHeight: CGFloat

    private var discAssetName: String {
        switch filter {
        case .off: return "filter_disc_uv"
        case .y2:  return "filter_disc_y2"
        case .o2:  return "filter_disc_o2"
        case .r25: return "filter_disc_r25"
        case .g11: return "filter_disc_g11"
        case .bm:  return "filter_disc_bm"
        case .st:  return "filter_disc_st"
        }
    }

    private var causticColor: Color {
        switch filter {
        case .off: return Color(red: 0.68, green: 0.92, blue: 0.96)
        case .y2:  return Color(red: 1.00, green: 0.84, blue: 0.14)
        case .o2:  return Color(red: 1.00, green: 0.50, blue: 0.10)
        case .r25: return Color(red: 0.96, green: 0.14, blue: 0.18)
        case .g11: return Color(red: 0.16, green: 0.88, blue: 0.36)
        case .bm:  return Color(red: 0.90, green: 0.84, blue: 0.76)
        case .st:  return Color(red: 0.86, green: 0.93, blue: 1.00)
        }
    }

    var body: some View {
        let spriteSize = discHeight

        ZStack(alignment: .bottom) {
            // 1) Luminous colored optical caustic transmission glow spilled forward onto the brushed titanium deck
            Ellipse()
                .fill(
                    RadialGradient(
                        colors: [
                            causticColor.opacity(isSelected ? 0.90 : 0.56),
                            causticColor.opacity(isSelected ? 0.40 : 0.18),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 1,
                        endRadius: spriteSize * 0.52
                    )
                )
                .frame(maxWidth: .infinity)
                .frame(height: 15)
                .offset(x: 2, y: 5)
                .allowsHitTesting(false)

            // 2) Milled recessed dark slot groove cut into the titanium deck (-14° matching flipped 3/4 orientation!)
            Capsule()
                .fill(Color.black.opacity(0.92))
                .frame(width: spriteSize * 0.60, height: 3.8)
                .rotationEffect(.degrees(-14))
                .offset(x: 0, y: 2.0)
                .allowsHitTesting(false)

            // 3) Studio-rendered true-RGBA translucent optical glass & diamond-knurled CNC bezel sprite
            // Bottom-flush 0px padding: unselected discs sit firmly seated INSIDE the milled slot; selected lifts out!
            Image(discAssetName)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity)
                .frame(height: spriteSize)
                .offset(y: isSelected ? -4.5 : 1.5)
                .scaleEffect(isSelected ? 1.08 : 1.0, anchor: .bottom)
                .shadow(color: .black.opacity(isSelected ? 0.62 : 0.44), radius: isSelected ? 5 : 2, y: isSelected ? 4 : 1)
                .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isSelected)

            // 4) Subtle front titanium slot-lip occlusion catchlight over the very bottom contact point when seated!
            if !isSelected {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.34).opacity(0.85), Color(white: 0.16).opacity(0.90)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: spriteSize * 0.50, height: 1.8)
                    .rotationEffect(.degrees(-14))
                    .offset(x: 0.5, y: 3.3)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: spriteSize + 8)
    }
}
