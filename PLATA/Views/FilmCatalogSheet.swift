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
    case sample = "标准样片"
    case myShot = "我的底片"

    var id: String { rawValue }

    var localizedLabel: String {
        PlataL10n.translate(rawValue)
    }
}

/// Full Film Catalog Sheet opened by long-pressing the Film/Filter badge (or from the Film & Filter drawer).
/// Features a sticky real-time Metal A/B Split Comparison Stage + 7 bespoke sculpted 35mm physical film cartons.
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
    @State private var splitRatio: CGFloat = 0.50
    @State private var dragStartRatio: CGFloat?
    @State private var didHitCenterDetent: Bool = true
    @State private var samplePreviewImage: UIImage
    @State private var userPreviewImage: UIImage?
    @State private var metalRefreshToken: Int = 0
    @State private var showRecipeImportSheet: Bool = false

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
        // Default to standard high-contrast color architectural sample so differences are crystal clear;
        // user can toggle to their own latest captured photo with one tap when available.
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

    private var builtInStocks: [FilmStock] {
        recipeStore.stocks.filter { !$0.isCustom }
    }

    private var customStocks: [FilmStock] {
        recipeStore.stocks.filter { $0.isCustom }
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
        case .neutral: return "NEUTRAL B&W"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            sheetHeader

            // Sticky live Metal A/B split comparison stage
            splitComparisonStage
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 10)

            EngravedGrooveDivider()

            // Scrollable film carton catalog
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 11) {
                    sectionLabel(l10n.tr("SILVER PRESETS · 10 款银盐黑白预设"))
                        .padding(.top, 10)

                    ForEach(builtInStocks) { stock in
                        filmCatalogRow(stock: stock)
                    }

                    if !customStocks.isEmpty {
                        sectionLabel(l10n.tr("DARKROOM LAB RECIPES · 我的暗房配方"))
                            .padding(.top, 10)

                        ForEach(customStocks) { stock in
                            filmCatalogRow(stock: stock)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
            }

            // Sticky bottom machined load bar
            bottomActionBar
        }
        .background(PlataColors.anodizedChassis.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(24)
        .presentationBackground(PlataColors.anodizedChassis)
        .onAppear {
            // Ensure MTKView redraws right after sheet presentation geometry settles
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

    private var sheetHeader: some View {
        VStack(spacing: 8) {
            HStack {
                HStack(spacing: 8) {
                    CrimsonPilotDot(size: 7)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("FILM CATALOG")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .tracking(2.2)
                            .foregroundStyle(PlataColors.engravedLabel)
                        Text(l10n.t(.filmCatalogSub))
                            .font(.system(size: 11))
                            .foregroundStyle(PlataColors.dimEngraving)
                    }
                }
                Spacer()

                // Offline Recipe Import trigger (QR PNG from Photos / PLATA-R1 short code)
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    showRecipeImportSheet = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "qrcode.viewfinder")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(l10n.t(.importRecipe))
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))
                    .padding(.horizontal, 9)
                    .frame(minHeight: 34)
                    .background(SculptedKeyBackground(cornerRadius: 8))
                }
                .buttonStyle(MachinedButtonStyle())
                .accessibilityLabel(l10n.tr("导入配方"))

                // Compare baseline toggle (VS NEUTRAL | VS CURRENT)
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
                                .frame(minHeight: 30)
                                .background {
                                    if isOn {
                                        SculptedKeyBackground(cornerRadius: 5, isDepressed: false)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .cncRecessedWell(cornerRadius: 8)
            }

            // Optional source switch when user has captured real negatives
            if userPreviewImage != nil {
                HStack {
                    Text("A/B SOURCE")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(PlataColors.dimEngraving)
                    Spacer()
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
                                    .padding(.horizontal, 8)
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
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 6)
    }

    private var splitComparisonStage: some View {
        GeometryReader { geo in
            let w = max(geo.size.width, 1)
            let h = max(geo.size.height, 1)
            let dividerX = w * splitRatio

            ZStack {
                // Right / Bottom layer: Reference (Neutral B&W or Current Loaded Stock)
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

                // Left / Top layer: Candidate Preset masked cleanly at splitRatio (applying its bundled optical filter)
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

                // Corner A / B floating machined plaques
                HStack {
                    HStack(spacing: 5) {
                        CrimsonPilotDot(size: 5, glow: false)
                        Text("A · \(candidateStock.code)")
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color.white.opacity(0.20), lineWidth: 0.7))

                    Spacer()

                    Text("B · \(referenceLabel)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PlataColors.satinSilverLight)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 0.7))
                }
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)

                // Bottom hint badge
                Text(l10n.tr("左右拖动滑尺对比 · 双击复位"))
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.84))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(Color.black.opacity(0.66), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 8)
                    .allowsHitTesting(false)

                // Sculpted satin-silver vertical split rule + 3D knurled grip pill
                ZStack {
                    Rectangle()
                        .fill(PlataColors.satinSilverLight)
                        .frame(width: 1.5, height: h)
                        .shadow(color: .black.opacity(0.85), radius: 2.5)

                    ZStack {
                        KnurledMetalSurface(horizontal: false)
                            .frame(width: 24, height: 42)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.75), Color.black.opacity(0.55)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1.1
                                    )
                            }
                            .shadow(color: .black.opacity(0.82), radius: 5, y: 2)

                        HStack(spacing: 3) {
                            Image(systemName: "chevron.left")
                            Image(systemName: "chevron.right")
                        }
                        .font(.system(size: 8.5, weight: .black))
                        .foregroundStyle(PlataColors.anodizedChassis)
                    }
                }
                .frame(width: 48, height: h)
                .contentShape(Rectangle())
                .position(x: dividerX, y: h * 0.5)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if dragStartRatio == nil {
                                dragStartRatio = splitRatio
                            }
                            let start = dragStartRatio ?? 0.5
                            var next = start + value.translation.width / w
                            next = min(max(next, 0.06), 0.94)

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
                        .onEnded { _ in
                            dragStartRatio = nil
                        }
                )
                .onTapGesture(count: 2) {
                    HapticEngine.shared.vernierZeroDetent()
                    SoundEngine.shared.playVernierZero()
                    withAnimation(PlataMotion.resolve(PlataMotion.snapSettle, reduceMotion: reduceMotion)) {
                        splitRatio = 0.50
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("胶卷对比分割尺")
                .accessibilityValue("\(Int(splitRatio * 100))%")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: splitRatio = min(0.94, splitRatio + 0.10)
                    case .decrement: splitRatio = max(0.06, splitRatio - 0.10)
                    @unknown default: break
                    }
                    HapticEngine.shared.dialTick()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.black.opacity(0.9), Color.white.opacity(0.22)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.25
                    )
            }
            .shadow(color: .black.opacity(0.75), radius: 8, y: 4)
        }
        .frame(height: 215)
    }

    private func filmCatalogRow(stock: FilmStock) -> some View {
        let isPreviewing = stock.id == candidateStockId
        let isLoaded = stock.id == recipeStore.selectedStockId

        return Button {
            HapticEngine.shared.dialTick()
            SoundEngine.shared.playDetentTick()
            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                candidateStockId = stock.id
            }
        } label: {
            HStack(spacing: 13) {
                // Studio-Lit 3D 35mm Film Box & ANSI DX-Coded Metal Canister
                FilmBoxArtView(stock: stock, compact: true)
                    .frame(width: 120, height: 90)

                // Specifications + 7-zone tonal strip
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Text(stock.code)
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(PlataColors.engravedLabel)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        Text(stock.isoDINStamp)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(PlataColors.dimEngraving)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)

                        Spacer(minLength: 2)

                        if isLoaded {
                            HStack(spacing: 3.5) {
                                CrimsonPilotDot(size: 4.5, glow: false)
                                Text(l10n.tr("已装入"))
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(PlataColors.crimsonReadout)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                    }

                    Text("\(stock.displayName) · \(stock.summary)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(PlataColors.dimEngraving)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 8) {
                        TonalZoneStrip(params: stock.params)
                        Text(stock.params.toning.localizedTitle)
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(PlataColors.satinSilverMid)
                    }
                }
            }
            .padding(11)
            .background(
                SculptedKeyBackground(
                    cornerRadius: 11,
                    isDepressed: isPreviewing,
                    isCrimsonAccented: false
                )
            )
            .overlay {
                if isPreviewing {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(PlataColors.satinSilverLight.opacity(0.90), lineWidth: 1.35)
                }
            }
        }
        .buttonStyle(MachinedButtonStyle(pressedScale: 0.985, pressTravelY: 0.6))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isPreviewing ? .isSelected : [])
    }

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
                    .frame(width: 82, height: 48)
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
                    CrimsonPilotDot(size: 7)
                    Text(l10n.trf("装入胶卷 · %@", candidateStock.code))
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(SculptedKeyBackground(cornerRadius: 10, isDepressed: false, isCrimsonAccented: true))
                .shadow(color: PlataColors.crimsonAccent.opacity(0.28), radius: 8, y: 2)
            }
            .buttonStyle(MachinedButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(AnodizedDeckBackground(showCornerScrews: true))
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .tracking(1.1)
            .foregroundStyle(PlataColors.dimEngraving)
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
