import SwiftUI

enum FilterCatalogSceneMode: String, CaseIterable, Identifiable {
    case daylight = "日景"
    case night    = "夜景"
    case myShot   = "底片"

    var id: String { rawValue }

    var localizedLabel: String {
        PlataL10n.translate(rawValue)
    }
}

enum FilterCatalogBaseline: String, CaseIterable, Identifiable {
    case bareLens = "无滤镜"
    case colorRaw = "彩色原图"

    var id: String { rawValue }

    var localizedLabel: String {
        PlataL10n.translate(rawValue)
    }
}

/// Precision German Optical Filter Specimen & Live Comparison Sheet ("光学滤镜对比图鉴"):
/// - Side-by-side live Metal GPU comparison: Candidate Optical Filter vs Bare Lens (OFF) or Original Color RGB
/// - Built-in Daylight (Portrait + Cobalt Sky + Foliage + Red Brick) & Night (Streetlamps + Neon for BM/ST) scenes + User's latest shot
/// - Smart scene pairing: tapping BM/ST auto-switches daylight -> night so halation bloom & 4-point cross-stars are instantly clear
/// - Machined 7-slot E39 optical glass filter case + wavelength / EV factor / RGB tonal separation datasheet + 1-tap Mount Filter
struct OpticalFilterCatalogSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared

    let activeStock: FilmStock
    let currentFilter: OpticalColorFilter
    let userLatestPhoto: UIImage?
    let onMountFilter: (OpticalColorFilter) -> Void

    @State private var candidateFilter: OpticalColorFilter
    @State private var sceneMode: FilterCatalogSceneMode
    @State private var baselineMode: FilterCatalogBaseline = .bareLens
    @State private var daylightImage: UIImage
    @State private var nightImage: UIImage
    @State private var userPreviewImage: UIImage?
    @State private var metalRefreshToken: Int = 0

    init(
        activeStock: FilmStock,
        currentFilter: OpticalColorFilter,
        userLatestPhoto: UIImage?,
        initialFilter: OpticalColorFilter? = nil,
        defaultToUserPhoto: Bool = false,
        onMountFilter: @escaping (OpticalColorFilter) -> Void
    ) {
        self.activeStock = activeStock
        self.currentFilter = currentFilter
        self.userLatestPhoto = userLatestPhoto
        self.onMountFilter = onMountFilter

        let startFilter = initialFilter ?? (currentFilter == .off ? .r25 : currentFilter)
        _candidateFilter = State(initialValue: startFilter)
        if defaultToUserPhoto && userLatestPhoto != nil {
            _sceneMode = State(initialValue: .myShot)
        } else {
            _sceneMode = State(initialValue: startFilter.prefersNightSample ? .night : .daylight)
        }

        let maxEdge = OpticalPreferences.shared.effectivePerformanceTier.catalogPreviewMaxEdge
        let day = UIImage(named: "SampleReferencePhoto") ?? PlataStarterPhoto.create()
        let night = UIImage(named: "SampleNightReferencePhoto") ?? day
        _daylightImage = State(initialValue: Self.downscaleForPreview(day, maxEdge: maxEdge))
        _nightImage = State(initialValue: Self.downscaleForPreview(night, maxEdge: maxEdge))
        _userPreviewImage = State(initialValue: userLatestPhoto.map { Self.downscaleForPreview($0, maxEdge: maxEdge) })
    }

    private static func downscaleForPreview(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let w = image.size.width * image.scale
        let h = image.size.height * image.scale
        let longest = max(w, h)
        guard longest > maxEdge, longest > 0 else { return image }
        let ratio = maxEdge / longest
        let target = CGSize(width: max(1, (w * ratio).rounded()), height: max(1, (h * ratio).rounded()))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        return UIGraphicsImageRenderer(size: target, format: fmt).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private var activePreviewImage: UIImage {
        switch sceneMode {
        case .daylight:
            return daylightImage
        case .night:
            return nightImage
        case .myShot:
            return userPreviewImage ?? daylightImage
        }
    }

    private var availableScenes: [FilterCatalogSceneMode] {
        userPreviewImage != nil ? [.daylight, .night, .myShot] : [.daylight, .night]
    }

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height * 1.05
            Group {
                if isLandscape {
                    VStack(spacing: 0) {
                        sheetHeader
                        HStack(spacing: 12) {
                            VStack(spacing: 8) {
                                comparisonStageView(fixedHeight: nil)
                                    .frame(maxHeight: .infinity)
                            }
                            .frame(width: geo.size.width * 0.54)
                            .padding(.leading, 12)
                            .padding(.vertical, 8)

                            VStack(spacing: 8) {
                                opticalFilterCaseView(compactLandscape: true)
                                opticalDatasheetCard(compact: true)
                                Spacer(minLength: 0)
                                bottomMountDock(compact: true)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.trailing, 12)
                            .padding(.vertical, 8)
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        sheetHeader

                        // Top recessed live dual-frame GPU comparison stage
                        let stageH = max(210, min(geo.size.height * 0.34, 300))
                        comparisonStageView(fixedHeight: stageH)
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                            .padding(.bottom, 10)

                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 10) {
                                opticalFilterCaseView(compactLandscape: false)
                                opticalDatasheetCard(compact: false)
                            }
                            .padding(.horizontal, 12)
                            .padding(.bottom, 12)
                        }

                        bottomMountDock(compact: false)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 17.0 / 255.0, green: 16.0 / 255.0, blue: 15.0 / 255.0).ignoresSafeArea())
        }
        .background(Color(red: 17.0 / 255.0, green: 16.0 / 255.0, blue: 15.0 / 255.0).ignoresSafeArea())
        .iosEdgeSwipeBack {
            dismiss()
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                metalRefreshToken += 1
            }
        }
    }

    // MARK: - Brushed Gunmetal Header

    private var sheetHeader: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                CrimsonPilotDot(size: 7)
                Text(l10n.tr("光学滤镜图鉴"))
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(PlataColors.engravedLabel)
            }

            Spacer(minLength: 4)

            // Scene switcher: [ 日景 | 夜景 | 底片 ]
            HStack(spacing: 2) {
                ForEach(availableScenes) { mode in
                    let isSel = (sceneMode == mode)
                    Button {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        withAnimation(.easeInOut(duration: 0.16)) {
                            sceneMode = mode
                            metalRefreshToken += 1
                        }
                    } label: {
                        Text(mode.localizedLabel)
                            .font(.system(size: 10.5, weight: isSel ? .bold : .medium))
                            .foregroundStyle(isSel ? .white : PlataColors.dimEngraving)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(
                                isSel ? AnyShapeStyle(PlataColors.keyFaceTop) : AnyShapeStyle(Color.clear),
                                in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .cncRecessedWell(cornerRadius: 6.5)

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
            .accessibilityLabel(l10n.tr("关闭"))
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(
            LinearGradient(
                colors: [Color(white: 0.14), Color(white: 0.09)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    // MARK: - Live Side-by-Side Metal Comparison Stage (Candidate Filter vs Bare Lens / Color RGB)

    @ViewBuilder
    private func comparisonStageView(fixedHeight: CGFloat?) -> some View {
        let stage = HStack(spacing: 6) {
            // Left Frame: Active Stock + Candidate Optical Filter
            ZStack(alignment: .bottomLeading) {
                MonochromeMetalView(
                    sourceImage: activePreviewImage,
                    frameBridge: nil,
                    config: MonochromeRenderConfig(
                        params: activeStock.params,
                        filter: candidateFilter,
                        bypassRaw: false,
                        grainSeed: Float(1 + metalRefreshToken),
                        maxAutoGain: opticalPrefs.activeMaxAutoGain,
                        useSpectralLUT: opticalPrefs.spectralEngineEnabled
                    )
                )

                HStack(spacing: 5) {
                    OpticalGlassLensBead(filter: candidateFilter, diameter: 11)
                    Text(candidateFilter.localizedTitle)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(Color.black.opacity(0.76), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.7))
                .padding(7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.24), lineWidth: 0.9)
            )

            // Right Frame: Bare Lens (OFF) or Original Color RGB Baseline
            ZStack(alignment: .bottomTrailing) {
                MonochromeMetalView(
                    sourceImage: activePreviewImage,
                    frameBridge: nil,
                    config: MonochromeRenderConfig(
                        params: activeStock.params,
                        filter: .off,
                        bypassRaw: baselineMode == .colorRaw,
                        grainSeed: Float(1 + metalRefreshToken),
                        maxAutoGain: opticalPrefs.activeMaxAutoGain,
                        useSpectralLUT: opticalPrefs.spectralEngineEnabled
                    )
                )

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(.easeInOut(duration: 0.16)) {
                        baselineMode = (baselineMode == .bareLens) ? .colorRaw : .bareLens
                        metalRefreshToken += 1
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(baselineMode.localizedLabel)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Color.black.opacity(0.76), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.20), lineWidth: 0.7))
                }
                .buttonStyle(.plain)
                .padding(7)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
            )
        }

        if let fixedHeight {
            stage
                .frame(height: fixedHeight)
                .shadow(color: .black.opacity(0.72), radius: 8, y: 3)
        } else {
            stage
                .shadow(color: .black.opacity(0.72), radius: 8, y: 3)
        }
    }

    // MARK: - 7-Slot Precision E39 Optical Glass Filter Specimen Case

    private func opticalFilterCaseView(compactLandscape: Bool) -> some View {
        let row1: [OpticalColorFilter] = [.st, .bm, .g11, .off]
        let row2: [OpticalColorFilter] = [.y2, .o2, .r25]
        let discDiameter: CGFloat = compactLandscape ? 32 : 40

        return VStack(spacing: compactLandscape ? 6 : 8) {
            HStack {
                Text(l10n.tr("E39 光学滤色镜标本盒"))
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(PlataColors.dimEngraving)
                Spacer()
                Text(l10n.trf("胶卷 · %@", activeStock.code))
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.engravedLabel.opacity(0.76))
            }
            .padding(.horizontal, 4)

            VStack(spacing: compactLandscape ? 6 : 8) {
                HStack(spacing: compactLandscape ? 6 : 8) {
                    ForEach(row1) { f in
                        filterSpecimenSlot(filter: f, diameter: discDiameter, compact: compactLandscape)
                    }
                }
                HStack(spacing: compactLandscape ? 6 : 8) {
                    ForEach(row2) { f in
                        filterSpecimenSlot(filter: f, diameter: discDiameter, compact: compactLandscape)
                    }
                    // Balanced 8th archival engraved optical plaque
                    VStack(spacing: 3) {
                        HStack(spacing: 4) {
                            CrimsonPilotDot(size: 4.5, glow: false)
                            Text("Ag47")
                                .font(.system(size: compactLandscape ? 9.5 : 10.5, weight: .bold))
                                .foregroundStyle(PlataColors.engravedLabel)
                        }
                        Text("E39 · 81λ")
                            .font(.system(size: compactLandscape ? 7.5 : 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(PlataColors.dimEngraving)
                        Text(l10n.tr("线性光谱"))
                            .font(.system(size: compactLandscape ? 8 : 8.5, weight: .medium))
                            .foregroundStyle(PlataColors.dimEngraving.opacity(0.8))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: compactLandscape ? 62 : 76)
                    .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(Color.white.opacity(0.07), lineWidth: 0.6)
                    )
                }
            }
        }
        .padding(compactLandscape ? 8 : 10)
        .cncRecessedWell(cornerRadius: 12)
    }

    private func filterSpecimenSlot(filter: OpticalColorFilter, diameter: CGFloat, compact: Bool) -> some View {
        let isSelected = (candidateFilter == filter)
        let isMounted = (currentFilter == filter)

        return Button {
            HapticEngine.shared.keyClick()
            SoundEngine.shared.playFilterClick()
            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                candidateFilter = filter
                // Smart scene pairing so BM/ST optical effects & Y2/O2/R25/G11 sky/skin separation pop immediately
                if sceneMode != .myShot {
                    if filter.prefersNightSample && sceneMode == .daylight {
                        sceneMode = .night
                    } else if !filter.prefersNightSample && filter != .off && sceneMode == .night {
                        sceneMode = .daylight
                    }
                }
                metalRefreshToken += 1
            }
        } label: {
            VStack(spacing: compact ? 3 : 4) {
                ZStack {
                    if isSelected {
                        BrushedSilverFilterRing(diameter: diameter + 7)
                    } else {
                        Circle()
                            .stroke(Color.white.opacity(0.14), lineWidth: 1.0)
                            .frame(width: diameter + 4, height: diameter + 4)
                    }
                    OpticalGlassLensBead(filter: filter, diameter: diameter)

                    if isMounted {
                        CrimsonPilotDot(size: 5, glow: false)
                            .offset(x: diameter * 0.44, y: -diameter * 0.42)
                    }
                }
                .frame(height: diameter + 8)

                HStack(spacing: 3) {
                    Text(filter.rawValue)
                        .font(.system(size: compact ? 9.5 : 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? .white : PlataColors.engravedLabel)
                    Text(filter.shortNameZh)
                        .font(.system(size: compact ? 8.5 : 9.5, weight: .medium))
                        .foregroundStyle(isSelected ? PlataColors.satinSilverLight : PlataColors.dimEngraving)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 62 : 76)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.08) : Color.black.opacity(0.28))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(
                        isSelected ? PlataColors.satinSilverLight.opacity(0.55) : Color.white.opacity(0.08),
                        lineWidth: isSelected ? 1.0 : 0.6
                    )
            )
        }
        .buttonStyle(MachinedButtonStyle())
        .accessibilityLabel(filter.localizedTitle)
    }

    // MARK: - Optical Datasheet Card

    private func opticalDatasheetCard(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            HStack(spacing: 8) {
                OpticalGlassLensBead(filter: candidateFilter, diameter: 18)
                Text(candidateFilter.localizedTitle)
                    .font(.system(size: compact ? 13 : 14.5, weight: .bold))
                    .foregroundStyle(.white)

                Spacer()

                Text(candidateFilter.opticalSpecBadge)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.07), in: Capsule())

                Text(candidateFilter.filterFactorLabel)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(candidateFilter == .off ? PlataColors.dimEngraving : Color(red: 245.0 / 255.0, green: 214.0 / 255.0, blue: 152.0 / 255.0))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.45), in: Capsule())
                    .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.6))
            }

            // 3-channel tonal response chips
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
                    .padding(.vertical, compact ? 4.5 : 5.5)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.white.opacity(0.08), lineWidth: 0.6)
                    )
                }
            }

            Text(candidateFilter.opticalSummaryZh)
                .font(.system(size: compact ? 11 : 12, weight: .regular))
                .foregroundStyle(PlataColors.engravedLabel.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
                .lineSpacing(2)
        }
        .padding(compact ? 10 : 12)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color(red: 24.0 / 255.0, green: 23.0 / 255.0, blue: 22.0 / 255.0))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 0.7)
        )
    }

    // MARK: - Bottom Mount Action Dock

    private func bottomMountDock(compact: Bool) -> some View {
        HStack(spacing: 10) {
            if candidateFilter != .off {
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    onMountFilter(.off)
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
                onMountFilter(candidateFilter)
                dismiss()
            } label: {
                HStack(spacing: 7) {
                    OpticalGlassLensBead(filter: candidateFilter, diameter: 16)
                    Text(candidateFilter == .off
                         ? l10n.tr("使用无滤镜")
                         : l10n.trf("旋入 %@", candidateFilter.localizedTitle))
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity)
                .frame(height: compact ? 40 : 46)
                .background(SculptedKeyBackground(cornerRadius: 10, isCrimsonAccented: true))
            }
            .buttonStyle(MachinedButtonStyle())
        }
        .padding(.horizontal, compact ? 0 : 12)
        .padding(.top, compact ? 0 : 8)
        .padding(.bottom, compact ? 0 : 12)
        .background(compact ? Color.clear : Color(red: 14.0 / 255.0, green: 13.0 / 255.0, blue: 12.0 / 255.0))
    }
}
