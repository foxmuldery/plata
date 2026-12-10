import CoreGraphics
import Foundation
import ImageIO
import UIKit
import WidgetKit

/// Main-app read-only mirror bridge that publishes immutable JSON snapshots and <= 600px
/// orientation-normalized silver-gelatin JPEG thumbnails into `group.com.plata.darkroom`.
/// Never shares SQLite/UserDefaults write locks across processes (0xdead10cc safe) and
/// keeps WidgetKit memory well below 15 MB (30 MB hard limit).
@MainActor
final class Ag47EcosystemBridge {
    static let shared = Ag47EcosystemBridge()

    private var debounceTask: Task<Void, Never>?
    private let maxCachedThumbnails = 16
    private let maxThumbLongEdge: CGFloat = 600

    private init() {}

    /// Schedules a debounced (1.2s) sync to coalesce rapid camera/darkroom edits within WidgetKit daily refresh budgets.
    func scheduleSync(
        recipeStore: RecipeStore,
        negativeVault: NegativeVault,
        storeManager: StoreManager,
        activeFilter: OpticalColorFilter = .off,
        immediate: Bool = false
    ) {
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            if !immediate {
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            }
            guard !Task.isCancelled, let self else { return }
            self.performSync(
                recipeStore: recipeStore,
                negativeVault: negativeVault,
                storeManager: storeManager,
                activeFilter: activeFilter
            )
        }
    }

    func performSync(
        recipeStore: RecipeStore,
        negativeVault: NegativeVault,
        storeManager: StoreManager,
        activeFilter: OpticalColorFilter = .off,
        baseURL: URL? = nil
    ) {
        let rootURL = baseURL ?? Ag47AppGroup.containerURL()
        let memoryStore = CameraMemoryStore.shared
        let superRoll = SuperSnapRollStore.shared.activeRoll

        let stockLookup: [String: FilmStock] = Dictionary(
            uniqueKeysWithValues: recipeStore.stocks.map { ($0.id, $0) }
        )

        let slotSnapshots: [Ag47MemorySlotSnapshot] = memoryStore.slots.map { slot in
            let code = stockLookup[slot.stockId]?.code ?? "STREET 400"
            let filterCode = slot.resolvedFilter == .off ? "UV" : slot.resolvedFilter.rawValue
            return Ag47MemorySlotSnapshot(
                slotIndex: slot.slotIndex,
                stockId: slot.stockId,
                stockCode: code,
                filterCode: filterCode,
                focalMM: slot.focalMM,
                evBias: slot.evBias,
                formatLabel: slot.resolvedFormat.rawValue
            )
        }

        let snapshot = Ag47EcosystemSnapshot(
            updatedAt: Date(),
            appLanguageRaw: PlataL10n.shared.language.rawValue,
            hasAg47Plus: storeManager.hasProAccess,
            activeStockCode: recipeStore.selectedStock.code,
            activeFilterCode: activeFilter == .off ? "UV" : activeFilter.rawValue,
            memorySlots: slotSnapshots,
            activeMemoryIndex: memoryStore.activeSlotIndex,
            superSnapShotCount: superRoll.frames.count,
            superSnapCapacity: superRoll.format.capacity ?? 36,
            superSnapFocusLabel: superRoll.frames.last?.focusDistanceLabel ?? SuperSnapFocusStop.defaultStop.rawValue,
            superSnapStockCode: superRoll.stockCode,
            approximateLatitude: nil
        )
        Ag47SharedStore.write(snapshot, to: Ag47AppGroup.snapshotURL(baseURL: rootURL))

        // Build gallery manifest (up to 12 most recent prints) + bake <= 600px monochrome thumbnails off main thread.
        let recentNegatives = Array(negativeVault.negatives.prefix(12))
        let thumbsDir = Ag47AppGroup.thumbsDirectoryURL(baseURL: rootURL)
        try? FileManager.default.createDirectory(at: thumbsDir, withIntermediateDirectories: true)

        var manifestItems: [Ag47GalleryPrintItem] = []
        var workItems: [(URL, UIImage, FilmStock, OpticalColorFilter)] = []

        if recentNegatives.isEmpty {
            // Seed bundled starter exhibition print so fresh widgets look museum-ready immediately.
            let starterId = "starter_exhibition"
            let starterFile = "\(starterId)_600.jpg"
            let destURL = thumbsDir.appendingPathComponent(starterFile)
            let defaultStock = recipeStore.selectedStock
            if !FileManager.default.fileExists(atPath: destURL.path) {
                workItems.append((destURL, PlataStarterPhoto.create(), defaultStock, .y2))
            }
            manifestItems.append(
                Ag47GalleryPrintItem(
                    id: starterId,
                    thumbFilename: starterFile,
                    stockCode: defaultStock.code,
                    filterCode: "Y2",
                    toningCode: "SELENIUM",
                    formatLabel: "3:4",
                    capturedAt: Date(),
                    highlights: defaultStock.params.highlights,
                    shadows: defaultStock.params.shadows,
                    grade: defaultStock.params.grade,
                    grain: defaultStock.params.grain,
                    noteTitle: nil
                )
            )
        } else {
            for neg in recentNegatives {
                let thumbFile = "\(neg.id)_600.jpg"
                let destURL = thumbsDir.appendingPathComponent(thumbFile)
                let stock = stockLookup[neg.capturedStockId] ?? recipeStore.selectedStock
                if !FileManager.default.fileExists(atPath: destURL.path),
                   let sourceImg = negativeVault.loadImage(for: neg) {
                    workItems.append((destURL, sourceImg, stock, neg.capturedFilter))
                }
                manifestItems.append(
                    Ag47GalleryPrintItem(
                        id: neg.id,
                        thumbFilename: thumbFile,
                        stockCode: stock.code,
                        filterCode: neg.capturedFilter == .off ? "UV" : neg.capturedFilter.rawValue,
                        toningCode: Self.toningLabel(stock.params.toning),
                        formatLabel: neg.capturedFormat.rawValue,
                        capturedAt: neg.createdAt,
                        highlights: stock.params.highlights,
                        shadows: stock.params.shadows,
                        grade: stock.params.grade,
                        grain: stock.params.grain,
                        noteTitle: stock.isCustom ? stock.code : nil
                    )
                )
            }
        }

        let manifest = Ag47GalleryManifest(updatedAt: Date(), items: manifestItems)
        Ag47SharedStore.write(manifest, to: Ag47AppGroup.galleryManifestURL(baseURL: rootURL))

        let keepFilenames = Set(manifestItems.map(\.thumbFilename))
        let maxEdge = maxThumbLongEdge
        let maxFiles = maxCachedThumbnails

        Task.detached(priority: .utility) {
            for (destURL, image, stock, filter) in workItems {
                if let jpegData = Self.bakeMonochromeWidgetThumbnail(
                    from: image,
                    stock: stock,
                    filter: filter,
                    maxLongEdge: maxEdge
                ) {
                    try? jpegData.write(to: destURL, options: .atomic)
                }
            }
            Self.evictStaleThumbnails(in: thumbsDir, keepFilenames: keepFilenames, maxFiles: maxFiles)
            await MainActor.run {
                if baseURL == nil {
                    WidgetCenter.shared.reloadTimelines(ofKind: Ag47AppGroup.galleryWidgetKind)
                    WidgetCenter.shared.reloadTimelines(ofKind: Ag47AppGroup.cameraDeckWidgetKind)
                }
            }
        }
    }

    /// Orientation-normalized, silver-gelatin monochrome JPEG thumbnail (<= 600px long edge).
    nonisolated static func bakeMonochromeWidgetThumbnail(
        from source: UIImage,
        stock: FilmStock,
        filter: OpticalColorFilter,
        maxLongEdge: CGFloat = 600
    ) -> Data? {
        let srcSize = source.size
        guard srcSize.width > 0, srcSize.height > 0 else { return nil }
        let longEdge = max(srcSize.width, srcSize.height)
        let scale = min(1.0, maxLongEdge / longEdge)
        let targetSize = CGSize(
            width: max(1, (srcSize.width * scale).rounded()),
            height: max(1, (srcSize.height * scale).rounded())
        )

        // Normalize EXIF orientation into an upright bitmap first so WidgetKit never rotates prints sideways.
        let rendererFormat = UIGraphicsImageRendererFormat()
        rendererFormat.scale = 1.0
        rendererFormat.opaque = true
        let upright = UIGraphicsImageRenderer(size: targetSize, format: rendererFormat).image { _ in
            source.draw(in: CGRect(origin: .zero, size: targetSize))
        }

        // Convert to silver-gelatin monochrome via fast RGB channel-weighted grayscale + contrast curve.
        guard let cgSrc = upright.cgImage else {
            return upright.jpegData(compressionQuality: 0.82)
        }
        let w = cgSrc.width
        let h = cgSrc.height
        let bytesPerRow = w * 4
        var rgba = [UInt8](repeating: 0, count: h * bytesPerRow)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return upright.jpegData(compressionQuality: 0.82)
        }
        ctx.draw(cgSrc, in: CGRect(x: 0, y: 0, width: w, height: h))

        let (wr, wg, wb): (Float, Float, Float) = switch filter {
        case .y2:  (0.42, 0.48, 0.10)
        case .o2:  (0.58, 0.36, 0.06)
        case .r25: (0.78, 0.19, 0.03)
        case .g11: (0.18, 0.70, 0.12)
        default:   (0.30, 0.59, 0.11)
        }
        let contrast: Float = max(0.85, min(1.55, 1.08 + stock.params.grade * 0.08))
        let tone = stock.params.toning

        var i = 0
        while i < rgba.count {
            let r = Float(rgba[i]) / 255.0
            let g = Float(rgba[i + 1]) / 255.0
            let b = Float(rgba[i + 2]) / 255.0
            var luma = wr * r + wg * g + wb * b
            // Subtle S-curve contrast matching silver-gelatin paper grade
            luma = (luma - 0.5) * contrast + 0.5
            luma = min(1.0, max(0.0, luma))

            var tr = luma
            var tg = luma
            var tb = luma
            switch tone {
            case .selenium:
                let mid = 4.0 * luma * (1.0 - luma)
                tr = min(1.0, luma + 0.015 * mid)
                tg = max(0.0, luma - 0.010 * mid)
                tb = min(1.0, luma + 0.032 * mid)
            case .warm:
                let mid = 4.0 * luma * (1.0 - luma)
                tr = min(1.0, luma + 0.036 * mid)
                tg = min(1.0, luma + 0.016 * mid)
                tb = max(0.0, luma - 0.028 * mid)
            case .silver:
                break
            }
            rgba[i]     = UInt8(min(255, max(0, Int((tr * 255.0).rounded()))))
            rgba[i + 1] = UInt8(min(255, max(0, Int((tg * 255.0).rounded()))))
            rgba[i + 2] = UInt8(min(255, max(0, Int((tb * 255.0).rounded()))))
            rgba[i + 3] = 255
            i += 4
        }

        guard let outCG = ctx.makeImage() else {
            return upright.jpegData(compressionQuality: 0.82)
        }
        return UIImage(cgImage: outCG).jpegData(compressionQuality: 0.84)
    }

    private nonisolated static func evictStaleThumbnails(
        in dir: URL,
        keepFilenames: Set<String>,
        maxFiles: Int
    ) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: .skipsHiddenFiles
        ) else { return }

        var remaining: [URL] = []
        for url in urls {
            if !keepFilenames.contains(url.lastPathComponent) {
                try? fm.removeItem(at: url)
            } else {
                remaining.append(url)
            }
        }
        if remaining.count > maxFiles {
            let sorted = remaining.sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
            for stale in sorted.dropFirst(maxFiles) {
                try? fm.removeItem(at: stale)
            }
        }
    }

    private static func toningLabel(_ toning: PaperToning) -> String {
        switch toning {
        case .silver: return "SILVER"
        case .selenium: return "SELENIUM"
        case .warm: return "WARM"
        }
    }
}
