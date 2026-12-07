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
    @State private var detailStockId: String? = nil

    @State private var splitRatio: CGFloat = 0.50
    @State private var dragStartRatio: CGFloat?
    @State private var didHitCenterDetent: Bool = true
    @State private var samplePreviewImage: UIImage
    @State private var userPreviewImage: UIImage?
    @State private var metalRefreshToken: Int = 0
    @State private var showRecipeImportSheet: Bool = false

    // Physical Drag-to-Load state
    @State private var draggingStock: FilmStock? = nil
    @State private var dragFingerLocation: CGPoint = .zero
    @State private var dropZoneFrame: CGRect = .zero
    @State private var isHoveringDropZone: Bool = false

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
        switch compareBaseline {
        case .current:
            return MonochromeRenderConfig(
                params: recipeStore.selectedStock.params,
                filter: activeFilter,
                maxAutoGain: opticalPrefs.activeMaxAutoGain
            )
        case .neutral:
            return MonochromeRenderConfig(
                params: .neutralDigitalReference,
                filter: .off,
                maxAutoGain: opticalPrefs.activeMaxAutoGain
            )
        }
    }

    private var referenceLabel: String {
        switch compareBaseline {
        case .current: return recipeStore.selectedStock.code
        case .neutral: return l10n.tr("中性灰")
        }
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                sheetHeader

                // Recessed Museum Lightbox A/B Live Comparison Stage (Portrait + Architecture + Sky Master Sample)
                splitComparisonStage
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    .padding(.bottom, 8)

                // Slim Brushed-Gunmetal Cabinet Lip Rail (Filter + Sort + Detail hint)
                cabinetUtilityRail

                // Smoked-Walnut & Anodized-Metal Multi-Shelf 35mm Physical Film Cabinet (4 boxes per shelf)
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        if shelfRows.isEmpty {
                            Text(l10n.tr("当前筛选暂无胶卷"))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(PlataColors.dimEngraving)
                                .padding(.vertical, 44)
                        } else {
                            ForEach(Array(shelfRows.enumerated()), id: \.offset) { _, row in
                                walnutShelfRow(stocks: row)
                            }
                        }
                    }
                    .padding(.bottom, detailStock != nil ? 12 : 16)
                }
                .background(walnutCabinetInteriorBackdrop)

                // Contextual Film Datasheet Detail Card (opens when tapping any box — right side carries "装入胶卷"!)
                if let stock = detailStock {
                    filmDatasheetDetailCard(stock: stock)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Bottom Machined Film-Loading Bay (also acts as magnetic Drop Zone for Drag-to-Load!)
                bottomActionBar
            }
            .background(Color(red: 17.0 / 255.0, green: 16.0 / 255.0, blue: 15.0 / 255.0).ignoresSafeArea())

            // Floating lifted 3D film box ghost following the finger during Drag-to-Load
            if let dragged = draggingStock {
                dragGhostBoxView(stock: dragged)
                    .position(dragFingerLocation)
                    .allowsHitTesting(false)
                    .zIndex(99)
            }
        }
        .coordinateSpace(name: "filmCabinetSpace")
        .onPreferenceChange(CabinetDropZoneKey.self) { rect in
            dropZoneFrame = rect
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
        .presentationBackground(Color(red: 17.0 / 255.0, green: 16.0 / 255.0, blue: 15.0 / 255.0))
        .onAppear {
            FilmBoxThumbnailCache.shared.prewarm(names: recipeStore.stocks.map(\.studioBoxAssetName))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                metalRefreshToken += 1
            }
        }
        .sheet(isPresented: $showRecipeImportSheet) {
            RecipeImportSheet(initialPayload: nil) { imported in
                candidateStockId = imported.id
                onSelectStock(imported)
            }
            .environmentObject(recipeStore)
        }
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

            // Compact Source toggle ([样片 | 底片]) when user has captured a shot
            if userPreviewImage != nil {
                HStack(spacing: 2) {
                    ForEach(CatalogPreviewSource.allCases) { src in
                        let isOn = previewSourceMode == src
                        Button {
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                            previewSourceMode = src
                            metalRefreshToken += 1
                        } label: {
                            Text(src.localizedLabel)
                                .font(.system(size: 10.5, weight: isOn ? .semibold : .regular))
                                .foregroundStyle(isOn ? Color.white : PlataColors.dimEngraving)
                                .padding(.horizontal, 7)
                                .frame(minHeight: 26)
                                .background(
                                    isOn ? AnyShapeStyle(PlataColors.keyFaceTop) : AnyShapeStyle(Color.clear),
                                    in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .cncRecessedWell(cornerRadius: 6.5)
            }

            // Compare baseline toggle ([当前卷 | 中性灰])
            HStack(spacing: 2) {
                ForEach(CatalogCompareBaseline.allCases) { mode in
                    let isOn = compareBaseline == mode
                    Button {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                            compareBaseline = mode
                        }
                    } label: {
                        Text(mode.localizedLabel)
                            .font(.system(size: 10.5, weight: isOn ? .semibold : .regular))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(isOn ? Color.white : PlataColors.dimEngraving)
                            .padding(.horizontal, 7)
                            .frame(minHeight: 26)
                            .background(
                                isOn ? AnyShapeStyle(PlataColors.keyFaceTop) : AnyShapeStyle(Color.clear),
                                in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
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
                    .frame(width: 30, height: 30)
                    .background(SculptedKeyBackground(cornerRadius: 7))
            }
            .buttonStyle(MachinedButtonStyle())
            .accessibilityLabel(l10n.tr("导入配方"))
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

    // MARK: - Recessed Museum Lightbox A/B Split Comparison Stage

    private var splitComparisonStage: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let h = max(geo.size.height, 1)
            let dividerX = w * splitRatio

            ZStack {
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
                .clipShape(HorizontalSplitClip(fraction: splitRatio))

                // Minimal bottom corner plaques
                HStack {
                    HStack(spacing: 4.5) {
                        CrimsonPilotDot(size: 4.5, glow: false)
                        Text(candidateStock.code)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(Color.black.opacity(0.72), in: Capsule())

                    Spacer()

                    Text(referenceLabel)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PlataColors.satinSilverLight)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(Color.black.opacity(0.72), in: Capsule())
                }
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(false)

                // Slender brushed-silver vertical A/B wipe rail
                ZStack {
                    Rectangle()
                        .fill(PlataColors.satinSilverLight)
                        .frame(width: 1.5, height: h)
                        .shadow(color: .black.opacity(0.85), radius: 2.5)

                    ZStack {
                        KnurledMetalSurface(horizontal: false)
                            .frame(width: 20, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(Color.white.opacity(0.60), lineWidth: 0.9)
                            )
                            .shadow(color: .black.opacity(0.82), radius: 4, y: 1.5)

                        HStack(spacing: 2.5) {
                            Image(systemName: "chevron.left")
                            Image(systemName: "chevron.right")
                        }
                        .font(.system(size: 7.5, weight: .black))
                        .foregroundStyle(PlataColors.anodizedChassis)
                    }
                }
                .frame(width: 44, height: h)
                .contentShape(Rectangle())
                .position(x: dividerX, y: h * 0.5)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if dragStartRatio == nil { dragStartRatio = splitRatio }
                            let start = dragStartRatio ?? 0.5
                            var next = min(max(start + value.translation.width / w, 0.06), 0.94)
                            if abs(next - 0.50) <= 0.018 {
                                next = 0.50
                                if !didHitCenterDetent {
                                    didHitCenterDetent = true
                                    HapticEngine.shared.vernierZeroDetent()
                                    SoundEngine.shared.playVernierZero()
                                }
                            } else {
                                didHitCenterDetent = false
                            }
                            splitRatio = next
                        }
                        .onEnded { _ in dragStartRatio = nil }
                )
                .onTapGesture(count: 2) {
                    HapticEngine.shared.vernierZeroDetent()
                    SoundEngine.shared.playVernierZero()
                    withAnimation(PlataMotion.resolve(PlataMotion.snapSettle, reduceMotion: reduceMotion)) {
                        splitRatio = 0.50
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.black.opacity(0.95), Color.white.opacity(0.20)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.2
                    )
            )
            .shadow(color: .black.opacity(0.72), radius: 7, y: 3)
        }
        .frame(height: 196)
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

            Text(l10n.tr("长按拖至底部装卷"))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(PlataColors.dimEngraving.opacity(0.85))
                .lineLimit(1)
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

    private func walnutShelfRow(stocks: [FilmStock]) -> some View {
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
                .padding(.top, 12)
                .padding(.bottom, 6)
            }
            .frame(height: 108)

            // Physical Anodized Gunmetal Shelf Deck & Front Lip with 4 Riveted Brushed-Steel Nameplates
            VStack(spacing: 0) {
                // Top shelf ledge highlight catching light from boxes
                LinearGradient(
                    colors: [Color(white: 0.28), Color(white: 0.16)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 4)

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
                .padding(.vertical, 5)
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
            HapticEngine.shared.dialTick()
            SoundEngine.shared.playDetentTick()
            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                candidateStockId = stock.id
                detailStockId = stock.id
            }
        }
        .highPriorityGesture(
            LongPressGesture(minimumDuration: 0.16)
                .sequenced(before: DragGesture(minimumDistance: 2, coordinateSpace: .named("filmCabinetSpace")))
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
                        if let loc = drag?.location {
                            dragFingerLocation = loc
                            let hovering = dropZoneFrame.insetBy(dx: -14, dy: -24).contains(loc)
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
                    let droppedOnTarget = isHoveringDropZone
                    let dragged = draggingStock
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                        draggingStock = nil
                        isHoveringDropZone = false
                    }
                    if droppedOnTarget, let loadStock = dragged {
                        HapticEngine.shared.filmLoadConfirm()
                        SoundEngine.shared.playFilmLoad()
                        onSelectStock(loadStock)
                        dismiss()
                    }
                }
        )
        .accessibilityLabel("\(stock.code)，轻点查看详情并对比，长按拖到底部自动装入")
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

    // MARK: - Film Datasheet Detail Card (Tap-to-Inspect + Right-Side "装入胶卷" CTA!)

    private func filmDatasheetDetailCard(stock: FilmStock) -> some View {
        HStack(alignment: .center, spacing: 11) {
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

            // Right-side immediate "装入胶卷" button directly beside the film details!
            Button {
                HapticEngine.shared.filmLoadConfirm()
                SoundEngine.shared.playFilmLoad()
                onSelectStock(stock)
                dismiss()
            } label: {
                VStack(spacing: 4) {
                    CrimsonPilotDot(size: 6)
                    Text(l10n.tr("装入胶卷"))
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .frame(width: 78, height: 64)
                .background(SculptedKeyBackground(cornerRadius: 9, isDepressed: false, isCrimsonAccented: true))
                .shadow(color: PlataColors.crimsonAccent.opacity(0.32), radius: 6, y: 2)
            }
            .buttonStyle(MachinedButtonStyle())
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

    // MARK: - Bottom Docked Film-Loading Bay (Click OR Magnetic Drag-Drop Target!)

    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            Button {
                HapticEngine.shared.keyClick()
                SoundEngine.shared.playFilterClick()
                dismiss()
            } label: {
                Text(l10n.tr("取消"))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PlataColors.engravedLabel)
                    .frame(width: 78, height: 46)
                    .background(SculptedKeyBackground(cornerRadius: 10))
            }
            .buttonStyle(MachinedButtonStyle())

            Button {
                HapticEngine.shared.filmLoadConfirm()
                SoundEngine.shared.playFilmLoad()
                onSelectStock(candidateStock)
                dismiss()
            } label: {
                HStack(spacing: 8) {
                    CrimsonPilotDot(size: isHoveringDropZone ? 9 : 7)
                    Text(
                        isHoveringDropZone
                            ? l10n.trf("松手装入 · %@", (draggingStock ?? candidateStock).code)
                            : l10n.trf("装入胶卷 · %@", candidateStock.code)
                    )
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(
                    SculptedKeyBackground(
                        cornerRadius: 10,
                        isDepressed: isHoveringDropZone,
                        isCrimsonAccented: true
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(
                            isHoveringDropZone ? Color.white.opacity(0.85) : PlataColors.crimsonAccent.opacity(0.65),
                            lineWidth: isHoveringDropZone ? 1.8 : 1.0
                        )
                )
                .shadow(
                    color: PlataColors.crimsonAccent.opacity(isHoveringDropZone ? 0.65 : 0.28),
                    radius: isHoveringDropZone ? 12 : 7,
                    y: 2
                )
                .scaleEffect(isHoveringDropZone ? 1.03 : 1.0)
                .animation(.spring(response: 0.2, dampingFraction: 0.78), value: isHoveringDropZone)
            }
            .buttonStyle(MachinedButtonStyle())
            .background(
                GeometryReader { g in
                    Color.clear.preference(key: CabinetDropZoneKey.self, value: g.frame(in: .named("filmCabinetSpace")))
                }
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AnodizedDeckBackground(showCornerScrews: true))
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
