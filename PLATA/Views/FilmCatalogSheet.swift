import SwiftUI

enum CatalogCompareBaseline: String, CaseIterable, Identifiable {
    case current = "当前卷"
    case neutral = "中性灰"

    var id: String { rawValue }

    var localizedLabel: String {
        PlataL10n.translate(rawValue)
    }
}

enum CatalogPreviewSource: String, CaseIterable, Identifiable {
    case sample = "样片"
    case myShot = "底片"

    var id: String { rawValue }

    var localizedLabel: String {
        PlataL10n.translate(rawValue)
    }
}

enum FilmCabinetFilter: String, CaseIterable, Identifiable {
    case all      = "全部"
    case fine     = "低感细粒"
    case classic  = "经典街拍"
    case cinema   = "暗光电影"
    case custom   = "我的配方"

    var id: String { rawValue }

    var localizedLabel: String {
        PlataL10n.translate(rawValue)
    }

    func matches(_ stock: FilmStock) -> Bool {
        switch self {
        case .all:     return true
        case .fine:    return !stock.isCustom && stock.iso <= 125
        case .classic: return !stock.isCustom && stock.iso > 125 && stock.iso <= 400
        case .cinema:  return !stock.isCustom && stock.iso > 400
        case .custom:  return stock.isCustom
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

private struct CabinetDropZoneKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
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
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared

    let userLatestPhoto: UIImage?
    let activeFilter: OpticalColorFilter
    let onSelectStock: (FilmStock) -> Void

    @State private var candidateStockId: String
    @State private var compareBaseline: CatalogCompareBaseline = .neutral
    @State private var previewSourceMode: CatalogPreviewSource = .sample
    @State private var activeCabinetFilter: FilmCabinetFilter = .all
    @State private var activeSort: FilmCabinetSort = .preset
    @State private var isDatasheetMode: Bool = false
    @State private var detailStockId: String? = nil

    @State private var splitRatio: CGFloat = 0.50
    @State private var dragStartRatio: CGFloat?
    @State private var didHitCenterDetent: Bool = true
    @State private var samplePreviewImage: UIImage
    @State private var userPreviewImage: UIImage?
    @State private var metalRefreshToken: Int = 0
    @State private var showRecipeImportSheet: Bool = false

    // Physical Drag-to-Load state (global coordinate mapping + ScrollView lock prevents any scroll/drag inversion!)
    @State private var draggingStock: FilmStock? = nil
    @State private var dragFingerLocation: CGPoint? = nil
    @State private var cabinetRootFrame: CGRect = .zero
    @State private var dropZoneFrame: CGRect = .zero
    @State private var isHoveringDropZone: Bool = false
    @State private var chamberHintPulse: Bool = false

    init(
        userLatestPhoto: UIImage?,
        initialStockId: String,
        activeFilter: OpticalColorFilter,
        onSelectStock: @escaping (FilmStock) -> Void
    ) {
        self.userLatestPhoto = userLatestPhoto
        self.activeFilter = activeFilter
        self.onSelectStock = onSelectStock
        _candidateStockId = State(initialValue: initialStockId)
        _samplePreviewImage = State(initialValue: Self.makeFastPreviewImage(PlataStarterPhoto.create(), maxLongEdge: 1080))
        _userPreviewImage = State(initialValue: userLatestPhoto.map { Self.makeFastPreviewImage($0, maxLongEdge: 1080) })
        _previewSourceMode = State(initialValue: .sample)
    }

    private var activePreviewImage: UIImage {
        if previewSourceMode == .myShot, let userPreviewImage {
            return userPreviewImage
        }
        return samplePreviewImage
    }

    private var candidateStock: FilmStock {
        recipeStore.stocks.first(where: { $0.id == candidateStockId }) ?? recipeStore.selectedStock
    }

    private var detailStock: FilmStock? {
        guard let id = detailStockId else { return nil }
        return recipeStore.stocks.first(where: { $0.id == id })
    }

    private var filteredSortedStocks: [FilmStock] {
        let filtered = recipeStore.stocks.filter { activeCabinetFilter.matches($0) }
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
        MonochromeRenderConfig(
            params: .neutralDigitalReference,
            filter: .off,
            maxAutoGain: opticalPrefs.activeMaxAutoGain
        )
    }

    private var referenceLabel: String {
        l10n.tr("中性灰")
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

                                if !isDatasheetMode, let stock = detailStock {
                                    filmDatasheetDetailCard(stock: stock)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .transition(.move(edge: .bottom).combined(with: .opacity))
                                }

                                bottomActionBarView(chamberHeight: isCompactLandscape ? 76 : 92)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, isCompactLandscape ? 5 : 8)
                    } else {
                        // Recessed Museum Lightbox Dual Portrait Comparison Stage (scales gracefully on iPad / tall portrait screens)
                        let portraitStageH = min(max(rootGeo.size.height * 0.28, 214), 320)
                        splitComparisonStageView(fixedHeight: portraitStageH)
                            .padding(.horizontal, 14)
                            .padding(.top, 4)
                            .padding(.bottom, 8)

                        Rectangle()
                            .fill(Color.white.opacity(0.10))
                            .frame(height: 0.7)

                        cabinetShelvesScrollView(compactLandscape: false)

                        // Contextual Film Datasheet Detail Card (opens when tapping any box/nameplate in Cabinet Mode!)
                        if !isDatasheetMode, let stock = detailStock {
                            filmDatasheetDetailCard(stock: stock)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        // Bottom Pure Drag-to-Load Recessed 35mm Film-Loading Chamber
                        bottomActionBarView(chamberHeight: 118)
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
        .onDisappear {
            draggingStock = nil
            dragFingerLocation = nil
            isHoveringDropZone = false
        }
        .sheet(isPresented: $showRecipeImportSheet) {
            RecipeImportSheet(initialPayload: nil) { imported in
                candidateStockId = imported.id
                onSelectStock(imported)
            }
            .environmentObject(recipeStore)
        }
    }

    private func cabinetShelvesScrollView(compactLandscape: Bool) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            LazyVStack(spacing: isDatasheetMode ? 9 : 0) {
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
            .padding(.bottom, compactLandscape ? 4 : (detailStock != nil && !isDatasheetMode ? 12 : 16))
        }
        .scrollDisabled(draggingStock != nil)
        .background(isDatasheetMode ? AnyView(Color(red: 17.0 / 255.0, green: 16.0 / 255.0, blue: 15.0 / 255.0)) : AnyView(walnutCabinetInteriorBackdrop))
    }

    // MARK: - Brushed Titanium Cabinet Header

    private var sheetHeader: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                CrimsonPilotDot(size: 7)
                Text(l10n.tr("胶卷陈列柜"))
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
                    withAnimation(.easeInOut(duration: 0.18)) { isDatasheetMode = true }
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
                        filter: candidateStock.params.defaultFilter != .off ? candidateStock.params.defaultFilter : activeFilter,
                        grainSeed: Float(1 + metalRefreshToken),
                        maxAutoGain: opticalPrefs.activeMaxAutoGain
                    )
                )

                HStack(spacing: 4.5) {
                    CrimsonPilotDot(size: 4.5, glow: false)
                    Text(candidateStock.code)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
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

            // Right Vertical Frame: Identical Portrait in Pure Neutral Digital Reference B&W
            ZStack(alignment: .bottomTrailing) {
                MonochromeMetalView(
                    sourceImage: activePreviewImage,
                    frameBridge: nil,
                    config: MonochromeRenderConfig(
                        params: referenceConfig.params,
                        filter: referenceConfig.filter,
                        grainSeed: Float(1 + metalRefreshToken),
                        maxAutoGain: opticalPrefs.activeMaxAutoGain
                    )
                )

                Text(referenceLabel)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(Color.black.opacity(0.74), in: Capsule())
                    .padding(7)

                if userPreviewImage != nil {
                    Button {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        previewSourceMode = (previewSourceMode == .sample) ? .myShot : .sample
                        metalRefreshToken += 1
                    } label: {
                        Text(previewSourceMode == .myShot ? l10n.tr("底片 ⇄") : l10n.tr("样片 ⇄"))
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

    // MARK: - Slim Gunmetal Cabinet Lip Rail (Filter + Sort + Detail Toggle)

    private var cabinetUtilityRail: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(FilmCabinetFilter.allCases) { f in
                    Button {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playFilterClick()
                        withAnimation(.easeInOut(duration: 0.18)) {
                            activeCabinetFilter = f
                        }
                    } label: {
                        if activeCabinetFilter == f {
                            Label(f.localizedLabel, systemImage: "checkmark")
                        } else {
                            Text(f.localizedLabel)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(activeCabinetFilter.localizedLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(activeCabinetFilter == .all ? PlataColors.engravedLabel : PlataColors.crimsonReadout)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(PlataColors.dimEngraving)
                }
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(SculptedKeyBackground(cornerRadius: 6))
            }

            Button {
                HapticEngine.shared.dialTick()
                SoundEngine.shared.playDetentTick()
                withAnimation(.easeInOut(duration: 0.18)) {
                    activeSort = activeSort.next()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.system(size: 9, weight: .bold))
                    Text(activeSort.localizedLabel)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(activeSort == .preset ? PlataColors.engravedLabel : PlataColors.satinSilverLight)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(SculptedKeyBackground(cornerRadius: 6))
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            // Display Mode Switch: Cabinet Mode (柜台) vs Rich Datasheet List Mode (数据)
            HStack(spacing: 2) {
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(.easeInOut(duration: 0.18)) { isDatasheetMode = false }
                } label: {
                    Text(l10n.tr("柜台"))
                        .font(.system(size: 10.5, weight: !isDatasheetMode ? .bold : .medium))
                        .foregroundStyle(!isDatasheetMode ? .white : PlataColors.dimEngraving)
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background(
                            !isDatasheetMode ? AnyShapeStyle(PlataColors.keyFaceTop) : AnyShapeStyle(Color.clear),
                            in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(.easeInOut(duration: 0.18)) { isDatasheetMode = true }
                } label: {
                    Text(l10n.tr("数据"))
                        .font(.system(size: 10.5, weight: isDatasheetMode ? .bold : .medium))
                        .foregroundStyle(isDatasheetMode ? .white : PlataColors.dimEngraving)
                        .padding(.horizontal, 9)
                        .frame(height: 22)
                        .background(
                            isDatasheetMode ? AnyShapeStyle(PlataColors.keyFaceTop) : AnyShapeStyle(Color.clear),
                            in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(2)
            .cncRecessedWell(cornerRadius: 6.5)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(
            LinearGradient(
                colors: [Color(white: 0.17), Color(white: 0.10)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.6)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.black.opacity(0.95)).frame(height: 1.2)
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
                .padding(.top, compactLandscape ? 6 : 12)
                .padding(.bottom, compactLandscape ? 4 : 6)
            }
            .frame(height: compactLandscape ? 82 : 108)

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
        .simultaneousGesture(filmDragToLoadGesture(for: stock))
        .accessibilityLabel("\(stock.code)，轻点查看详情并对比，长按拖入底部 35mm 片仓上膛")
    }

    private func filmDragToLoadGesture(for stock: FilmStock) -> some Gesture {
        LongPressGesture(minimumDuration: 0.22)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { value in
                switch value {
                case .first(true):
                    break
                case .second(true, let drag):
                    if draggingStock == nil {
                        HapticEngine.shared.longPressEngage()
                        SoundEngine.shared.playDetentTick()
                        draggingStock = stock
                        candidateStockId = stock.id
                    }
                    if let globalLoc = drag?.location {
                        dragFingerLocation = CGPoint(
                            x: globalLoc.x - cabinetRootFrame.minX,
                            y: globalLoc.y - cabinetRootFrame.minY
                        )
                        let hovering = dropZoneFrame.insetBy(dx: -18, dy: -36).contains(globalLoc)
                        if hovering != isHoveringDropZone {
                            isHoveringDropZone = hovering
                            if hovering {
                                HapticEngine.shared.vernierZeroDetent()
                                SoundEngine.shared.playSwitchSnap()
                            }
                        }
                    }
                default:
                    break
                }
            }
            .onEnded { value in
                var droppedOnTarget = isHoveringDropZone
                if case .second(true, let drag?) = value {
                    if dropZoneFrame.insetBy(dx: -18, dy: -36).contains(drag.location) {
                        droppedOnTarget = true
                    }
                }
                let dragged = draggingStock
                withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                    draggingStock = nil
                    dragFingerLocation = nil
                    isHoveringDropZone = false
                }
                if droppedOnTarget, let loadStock = dragged {
                    HapticEngine.shared.filmLoadConfirm()
                    SoundEngine.shared.playFilmLoad()
                    onSelectStock(loadStock)
                    dismiss()
                }
            }
    }

    private func selectAndInspectStock(_ stock: FilmStock) {
        HapticEngine.shared.dialTick()
        SoundEngine.shared.playDetentTick()
        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
            candidateStockId = stock.id
            detailStockId = stock.id
        }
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
                    Spacer(minLength: 2)
                    if isLoaded {
                        Text(l10n.tr("• 已装入"))
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(PlataColors.crimsonReadout)
                    } else {
                        Text(stock.params.toning.localizedTitle)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(PlataColors.satinSilverMid)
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
        .simultaneousGesture(filmDragToLoadGesture(for: stock))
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
        .simultaneousGesture(filmDragToLoadGesture(for: stock))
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
            HStack(spacing: 6) {
                Text(stock.code)
                    .font(.system(size: 13.5, weight: .black, design: .monospaced))
                    .foregroundStyle(PlataColors.engravedLabel)
                Text(stock.isoDINStamp)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.dimEngraving)
                Text("· \(stock.params.toning.localizedTitle)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(PlataColors.satinSilverMid)
                Spacer(minLength: 2)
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
        .padding(.vertical, 10)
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

                    // Minimal engraved shutter-gate status micro-pill (sits cleanly over dark center shutter curtain, leaving rewind fork, rails, sprocket & spool 100% unobstructed!)
                    HStack(spacing: 5) {
                        CrimsonPilotDot(size: isHoveringDropZone ? 7.0 : 5.0, glow: isHoveringDropZone || isDragging)
                        Text(
                            isHoveringDropZone
                                ? l10n.trf("松手咔嗒上膛 · %@", activeTarget.code)
                                : chamberHintPulse
                                    ? l10n.tr("长按胶卷盒拖入此处上膛")
                                    : isDragging
                                        ? l10n.trf("拖入 35mm 片仓 · %@", activeTarget.code)
                                        : l10n.tr("长按拖入上膛")
                        )
                        .font(.system(size: isHoveringDropZone ? 10.5 : 9.2, weight: .bold, design: .monospaced))
                        .foregroundStyle(isHoveringDropZone || chamberHintPulse ? Color.white : Color(white: 0.88))
                        .lineLimit(1)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        (isHoveringDropZone ? PlataColors.crimsonAccent.opacity(0.92) : Color.black.opacity(0.74)),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .stroke(
                                isHoveringDropZone ? Color.white.opacity(0.85) : Color.white.opacity(0.20),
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
                                : (isDragging || chamberHintPulse)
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
                    HapticEngine.shared.dialTick()
                    SoundEngine.shared.playDetentTick()
                    withAnimation(.easeInOut(duration: 0.18)) { chamberHintPulse = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        withAnimation(.easeInOut(duration: 0.25)) { chamberHintPulse = false }
                    }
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

    private static func makeFastPreviewImage(_ source: UIImage, maxLongEdge: CGFloat) -> UIImage {
        let w = source.size.width * source.scale
        let h = source.size.height * source.scale
        let longest = max(w, h)
        guard longest > maxLongEdge, longest > 0 else { return source }
        let ratio = maxLongEdge / longest
        let target = CGSize(width: max(1, (w * ratio).rounded()), height: max(1, (h * ratio).rounded()))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: target, format: fmt)
        return renderer.image { _ in
            source.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

/// Zero-seam horizontal clip mask for real-time A/B Metal split comparison.
struct HorizontalSplitClip: Shape {
    var fraction: CGFloat

    var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width * min(max(fraction, 0), 1), height: rect.height))
    }
}
