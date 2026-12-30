import SwiftUI
import UIKit

/// Compliant optical lighting overlay that uses the physical iPhone Dynamic Island
/// as a visual lamp housing (zero Private API, zero Live Activity).
/// On notch / Home-button devices (`topSafeArea < 58pt`), smoothly falls back to
/// a razor-thin top-edge optical lip and gentle downward wash below the header.
struct DynamicIslandLampOverlay: View {
    enum Mode: Equatable {
        case darkroom(toning: PaperToning)
        case gallerySpotlight
    }

    let mode: Mode
    let topSafeArea: CGFloat

    private var hasDynamicIsland: Bool { topSafeArea >= 58 }

    private var lipColor: Color {
        switch mode {
        case .gallerySpotlight:
            return Color(red: 255.0 / 255.0, green: 228.0 / 255.0, blue: 174.0 / 255.0)
        case .darkroom(let toning):
            switch toning {
            case .silver:
                return Color(red: 232.0 / 255.0, green: 230.0 / 255.0, blue: 224.0 / 255.0)
            case .selenium:
                return Color(red: 224.0 / 255.0, green: 214.0 / 255.0, blue: 220.0 / 255.0)
            case .warm:
                return Color(red: 243.0 / 255.0, green: 224.0 / 255.0, blue: 192.0 / 255.0)
            }
        }
    }

    private var conePeakOpacity: Double {
        switch mode {
        case .gallerySpotlight: return 0.22
        case .darkroom: return 0.14
        }
    }

    private var corePeakOpacity: Double {
        switch mode {
        case .gallerySpotlight: return 0.20
        case .darkroom: return 0.14
        }
    }

    var body: some View {
        GeometryReader { geo in
            let cx = geo.size.width * 0.5
            // Dynamic Island pill bottom edge sits ~10pt above the top safe area inset on 14 Pro–17 Pro Max.
            let originY: CGFloat = hasDynamicIsland
                ? max(44, topSafeArea - 10)
                : max(8, topSafeArea - 2)
            let coneHeight: CGFloat = mode == .gallerySpotlight ? min(geo.size.height * 0.62, 390) : min(geo.size.height * 0.44, 290)
            let topHalfW: CGFloat = hasDynamicIsland ? 34 : 56
            let botHalfW: CGFloat = geo.size.width * (mode == .gallerySpotlight ? 0.48 : 0.42)
            let slitW: CGFloat = hasDynamicIsland ? 54 : 88

            ZStack(alignment: .top) {
                Canvas { ctx, _ in
                    ctx.drawLayer { layer in
                        layer.addFilter(.blur(radius: mode == .gallerySpotlight ? 22 : 18))

                        var outerCone = Path()
                        outerCone.move(to: CGPoint(x: cx - topHalfW, y: originY))
                        outerCone.addLine(to: CGPoint(x: cx + topHalfW, y: originY))
                        outerCone.addLine(to: CGPoint(x: cx + botHalfW, y: originY + coneHeight))
                        outerCone.addLine(to: CGPoint(x: cx - botHalfW, y: originY + coneHeight))
                        outerCone.closeSubpath()

                        layer.fill(
                            outerCone,
                            with: .linearGradient(
                                Gradient(stops: [
                                    .init(color: lipColor.opacity(conePeakOpacity), location: 0.00),
                                    .init(color: lipColor.opacity(conePeakOpacity * 0.45), location: 0.36),
                                    .init(color: lipColor.opacity(conePeakOpacity * 0.12), location: 0.72),
                                    .init(color: .clear, location: 1.00)
                                ]),
                                startPoint: CGPoint(x: cx, y: originY),
                                endPoint: CGPoint(x: cx, y: originY + coneHeight)
                            )
                        )

                        var innerCore = Path()
                        innerCore.move(to: CGPoint(x: cx - topHalfW * 0.62, y: originY))
                        innerCore.addLine(to: CGPoint(x: cx + topHalfW * 0.62, y: originY))
                        innerCore.addLine(to: CGPoint(x: cx + botHalfW * 0.48, y: originY + coneHeight * 0.56))
                        innerCore.addLine(to: CGPoint(x: cx - botHalfW * 0.48, y: originY + coneHeight * 0.56))
                        innerCore.closeSubpath()

                        layer.fill(
                            innerCore,
                            with: .linearGradient(
                                Gradient(stops: [
                                    .init(color: lipColor.opacity(corePeakOpacity), location: 0.00),
                                    .init(color: lipColor.opacity(corePeakOpacity * 0.25), location: 0.52),
                                    .init(color: .clear, location: 1.00)
                                ]),
                                startPoint: CGPoint(x: cx, y: originY),
                                endPoint: CGPoint(x: cx, y: originY + coneHeight * 0.56)
                            )
                        )
                    }
                }
                .animation(.easeInOut(duration: 0.28), value: mode)

                // Recessed optical slit lip nestled right beneath the Dynamic Island (or top bezel fallback)
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [.clear, lipColor.opacity(hasDynamicIsland ? 0.90 : 0.48), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: slitW, height: hasDynamicIsland ? 2.4 : 1.5)
                    .shadow(color: lipColor.opacity(hasDynamicIsland ? 0.72 : 0.40), radius: hasDynamicIsland ? 5 : 3, y: 1)
                    .offset(y: originY - 1.5)
                    .animation(.easeInOut(duration: 0.28), value: mode)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Asynchronously builds and caches tiny ~160px live monochrome previews for the 8 built-in film stocks.
@MainActor
final class DarkroomFilmThumbnailStore: ObservableObject {
    @Published private(set) var thumbnails: [String: UIImage] = [:]
    @Published private(set) var fallbackGray: UIImage?

    private var activeSignature: String = ""
    private var generation: UInt64 = 0
    private var renderTask: Task<Void, Never>?

    deinit {
        renderTask?.cancel()
    }

    func refreshIfNeeded(
        sourceID: UUID,
        sourceImage: UIImage,
        filter: OpticalColorFilter,
        stocks: [FilmStock]
    ) {
        let stockSig = stocks.map(\.id).joined(separator: ",")
        let signature = "\(sourceID.uuidString)|\(filter.rawValue)|\(stockSig)"
        guard signature != activeSignature else { return }
        activeSignature = signature
        generation &+= 1
        let capturedGen = generation
        renderTask?.cancel()

        // Only wipe fallback when the underlying photo changes (not on filter change).
        if fallbackGray == nil || !signature.hasPrefix(sourceID.uuidString) {
            thumbnails = [:]
        }

        let targetStocks = stocks
        renderTask = Task.detached(priority: .userInitiated) { [weak self] in
            let tiny = Self.downsampleToPortraitThumb(sourceImage, maxEdge: 168)
            guard !Task.isCancelled else { return }
            let quickGray = Self.makeNeutralGrayThumb(from: tiny)
            await MainActor.run {
                guard let self, self.generation == capturedGen else { return }
                self.fallbackGray = quickGray
            }

            for stock in targetStocks {
                if Task.isCancelled { return }
                var p = stock.params
                p.chemistryMode = .standard
                p.matStyle = .fullBleed
                p.addDarkroomBorder = false
                let effectiveFilter = (filter != .off) ? filter : stock.params.defaultFilter
                let cfg = MonochromeRenderConfig(
                    params: p,
                    filter: effectiveFilter,
                    bypassRaw: false,
                    zoom: 1.0,
                    pan: .zero,
                    grainSeed: 42.0,
                    maxAutoGain: 1.0,
                    useSpectralLUT: false
                )
                let rendered = MonochromeEngine.shared.renderFinalPrint(
                    source: tiny,
                    format: .threeFour,
                    config: cfg,
                    longEdge: 144
                ) ?? quickGray
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.generation == capturedGen else { return }
                    self.thumbnails[stock.id] = rendered
                }
            }
        }
    }

    private nonisolated static func downsampleToPortraitThumb(_ image: UIImage, maxEdge: CGFloat) -> UIImage {
        let w = max(1, image.size.width)
        let h = max(1, image.size.height)
        let scale = min(1.0, maxEdge / max(w, h))
        let dst = CGSize(width: max(16, (w * scale).rounded()), height: max(16, (h * scale).rounded()))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.opaque = true
        return UIGraphicsImageRenderer(size: dst, format: fmt).image { _ in
            image.draw(in: CGRect(origin: .zero, size: dst))
        }
    }

    private nonisolated static func makeNeutralGrayThumb(from image: UIImage) -> UIImage {
        guard let ci = CIImage(image: image) else { return image }
        let gray = ci.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.0, kCIInputContrastKey: 1.08])
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        guard let cg = ctx.createCGImage(gray, from: gray.extent) else { return image }
        return UIImage(cgImage: cg, scale: 1.0, orientation: .up)
    }
}

/// Proposal C: Calm meta row + 1-tap horizontal live film strip replacing the dropdown & aspect-ratio bar.
struct DarkroomLiveFilmStripView: View {
    let stocks: [FilmStock]
    let currentStock: FilmStock
    let thumbnails: [String: UIImage]
    let fallbackImage: UIImage?
    let format: EaselFormat
    let filter: OpticalColorFilter
    let pageCount: Int
    let activeNegativeIndex: Int
    let isStockUnlocked: (String) -> Bool
    let horizontalPadding: CGFloat
    let onSelectStock: (FilmStock) -> Void
    let onOpenCatalogFilms: () -> Void
    let onSelectFormat: (EaselFormat) -> Void
    let onCycleFilter: () -> Void
    let onOpenCatalogFilters: () -> Void
    let onStepNegative: (Int) -> Void

    @ObservedObject private var l10n = PlataL10n.shared

    private let warmIvory = Color(red: 234.0 / 255.0, green: 229.0 / 255.0, blue: 220.0 / 255.0)
    private let mutedCrimson = Color(red: 168.0 / 255.0, green: 50.0 / 255.0, blue: 50.0 / 255.0)
    private let lockedGold = Color(red: 214.0 / 255.0, green: 192.0 / 255.0, blue: 148.0 / 255.0)

    private func shortFilmLabel(_ stock: FilmStock) -> String {
        // Keep compact scannable label matching Proposal C ("裸硅 125", "纪实 400", "MONO 125", etc.)
        if l10n.activeLocale == .zhHans || l10n.activeLocale == .zhHant {
            let trimmed = stock.displayName
            if let spaceIdx = trimmed.firstIndex(of: " ") {
                let prefix = String(trimmed[..<spaceIdx])
                let iso = String(trimmed[trimmed.index(after: spaceIdx)...])
                return "\(String(prefix.prefix(2))) \(iso)"
            }
            return trimmed
        }
        return stock.code
    }

    var body: some View {
        VStack(spacing: 7) {
            // Single quiet meta row: [Film Name · CODE  全部胶卷 ›]  [1/N] [3:4] [无滤镜]
            HStack(spacing: 6) {
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    onOpenCatalogFilms()
                } label: {
                    HStack(spacing: 4) {
                        Text(currentStock.displayName)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(warmIvory)
                            .lineLimit(1)
                        Text("· \(currentStock.code)")
                            .font(.system(size: 9.2, weight: .medium, design: .monospaced))
                            .foregroundStyle(PlataColors.dimEngraving)
                            .lineLimit(1)
                        Text(l10n.tr("全部胶卷"))
                            .font(.system(size: 9.6, weight: .medium))
                            .foregroundStyle(PlataColors.satinSilverMid)
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(PlataColors.dimEngraving)
                    }
                    .frame(minHeight: 30, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("全部胶卷"))

                Spacer(minLength: 4)

                if pageCount > 1 {
                    let clampedIdx = min(max(activeNegativeIndex, 0), max(0, pageCount - 1))
                    HStack(spacing: 2) {
                        Button { onStepNegative(-1) } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(clampedIdx > 0 ? warmIvory : PlataColors.dimEngraving.opacity(0.35))
                                .frame(width: 20, height: 26)
                        }
                        .buttonStyle(.plain)
                        .disabled(clampedIdx == 0)

                        Text("\(clampedIdx + 1)/\(pageCount)")
                            .font(.system(size: 9.2, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(PlataColors.satinSilverLight)

                        Button { onStepNegative(1) } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(clampedIdx + 1 < pageCount ? warmIvory : PlataColors.dimEngraving.opacity(0.35))
                                .frame(width: 20, height: 26)
                        }
                        .buttonStyle(.plain)
                        .disabled(clampedIdx + 1 >= pageCount)
                    }
                    .padding(.horizontal, 4)
                    .frame(height: 25)
                    .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.6))
                }

                Menu {
                    ForEach(EaselFormat.allCases) { f in
                        Button {
                            onSelectFormat(f)
                        } label: {
                            HStack {
                                Text(f.rawValue)
                                if f == format { Image(systemName: "checkmark") }
                            }
                        }
                    }
                } label: {
                    Text(format.rawValue)
                        .font(.system(size: 9.8, weight: .semibold, design: .monospaced))
                        .foregroundStyle(warmIvory.opacity(0.92))
                        .padding(.horizontal, 8)
                        .frame(height: 25)
                        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.white.opacity(0.15), lineWidth: 0.6))
                }
                .accessibilityLabel("画幅 \(format.rawValue)")

                Button {
                    onCycleFilter()
                } label: {
                    HStack(spacing: 4) {
                        if filter != .off {
                            OpticalGlassLensBead(filter: filter, diameter: 9)
                        }
                        Text(filter.localizedTitle)
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(filter == .off ? PlataColors.engravedLabel : warmIvory)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 25)
                    .background(Color.white.opacity(filter == .off ? 0.04 : 0.10), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.white.opacity(filter == .off ? 0.13 : 0.28), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.35)
                        .onEnded { _ in
                            HapticEngine.shared.longPressEngage()
                            SoundEngine.shared.playFilterClick()
                            onOpenCatalogFilters()
                        }
                )
            }
            .padding(.horizontal, horizontalPadding)

            // Calm horizontal 8-film live thumbnail strip with smooth right-edge fade mask
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(stocks) { stock in
                        let isSelected = stock.id == currentStock.id
                        let unlocked = isStockUnlocked(stock.id)
                        let thumb = thumbnails[stock.id] ?? fallbackImage
                        Button {
                            onSelectStock(stock)
                        } label: {
                            VStack(spacing: 4.5) {
                                ZStack {
                                    if let thumb {
                                        Image(uiImage: thumb)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 62, height: 74)
                                            .clipped()
                                            .opacity(unlocked ? 1.0 : 0.78)
                                    } else {
                                        Rectangle()
                                            .fill(Color(white: 0.14))
                                            .frame(width: 62, height: 74)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(isSelected ? warmIvory : Color.white.opacity(0.11), lineWidth: isSelected ? 1.35 : 0.6)
                                )

                                HStack(spacing: 3) {
                                    if isSelected {
                                        Circle()
                                            .fill(mutedCrimson)
                                            .frame(width: 4, height: 4)
                                    } else if !unlocked {
                                        Image(systemName: "lock.fill")
                                            .font(.system(size: 6.5, weight: .semibold))
                                            .foregroundStyle(lockedGold.opacity(0.85))
                                    }
                                    Text(shortFilmLabel(stock))
                                        .font(.system(size: 9.2, weight: isSelected ? .semibold : .regular))
                                        .foregroundStyle(isSelected ? warmIvory : PlataColors.dimEngraving)
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 64)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(stock.displayName)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 2)
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .white, location: 0.0),
                        .init(color: .white, location: 0.90),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
        }
    }
}

/// Active drawer panel for Proposal B minimal Framing Studio bottom dock.
enum PrintRoomDockedDrawer: Equatable {
    case crop
    case plaque
    case spec
}

/// Borderless thin-icon button for Proposal B Framing Studio bottom tool dock.
struct PrintRoomMinimalDockButton: View {
    let icon: String
    let label: String
    var isActive: Bool = false
    var isLoading: Bool = false
    var isDisabled: Bool = false
    let action: () -> Void

    private let warmIvory = Color(red: 234.0 / 255.0, green: 229.0 / 255.0, blue: 220.0 / 255.0)
    private let mutedSilver = Color(red: 162.0 / 255.0, green: 156.0 / 255.0, blue: 147.0 / 255.0)

    var body: some View {
        Button {
            HapticEngine.shared.keyClick()
            SoundEngine.shared.playFilterClick()
            action()
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    if isLoading {
                        ProgressView()
                            .progressViewStyle(.circular)
                            .tint(warmIvory)
                            .scaleEffect(0.72)
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 16.5, weight: isActive ? .semibold : .regular))
                            .foregroundStyle(isActive ? warmIvory : mutedSilver)
                    }
                }
                .frame(height: 22)

                Text(label)
                    .font(.system(size: 9.8, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(isActive ? warmIvory : mutedSilver.opacity(0.92))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.45 : 1.0)
    }
}
