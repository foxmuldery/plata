import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers
import UIKit

/// Only passed from the camera callback, never from a gallery import or a rendered print.
/// Inspect the JPEG header without forcing a second full-resolution decode.
struct CameraJPEGVaultPayload: Sendable {
    let data: Data
    let pixelWidth: Int
    let pixelHeight: Int
    let exifOrientation: Int

    init?(validating data: Data) {
        guard data.starts(with: [0xff, 0xd8]), data.suffix(2).elementsEqual([0xff, 0xd9]),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
              CGImageSourceGetCount(source) == 1,
              CGImageSourceGetStatus(source) == .statusComplete,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = props[kCGImagePropertyPixelHeight] as? Int, height > 0,
              Self.metadataIsEligible(props, source: source) else { return nil }

        guard let value = Self.validatedOrientation(props[kCGImagePropertyOrientation]) else { return nil }
        self.data = data
        pixelWidth = width
        pixelHeight = height
        exifOrientation = value
    }

    func matchesDecodedImage(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        return cg.width == pixelWidth && cg.height == pixelHeight &&
            Self.exifOrientation(for: image.imageOrientation) == exifOrientation
    }

    static func validatedOrientation(_ raw: Any?) -> Int? {
        guard let raw else { return 1 }
        guard let value = raw as? Int, (1...8).contains(value) else { return nil }
        return value
    }

    private static func metadataIsEligible(_ props: [CFString: Any], source: CGImageSource) -> Bool {
        // ImageIO may expose TIFF Artist only as dc:creator, outside the properties dictionary.
        if let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil),
           let tags = CGImageMetadataCopyTags(metadata) as? [CGImageMetadataTag] {
            for tag in tags {
                guard let name = CGImageMetadataTagCopyName(tag) as String? else { return false }
                switch name.lowercased() {
                case "creator", "artist", "serialnumber", "lensserialnumber", "bodyserialnumber",
                     "cameraownername", "ownername", "usercomment", "location", "city": return false
                default: if name.lowercased().hasPrefix("gps") { return false }
                }
            }
        }
        // Keep location, author and serial-number fields out of the passthrough path.
        func excludes(_ group: CFString, _ keys: [CFString]) -> Bool {
            guard let raw = props[group] else { return true }
            guard let fields = raw as? [CFString: Any] else { return false }
            return keys.allSatisfy { fields[$0] == nil }
        }
        return props[kCGImagePropertyGPSDictionary] == nil &&
            props[kCGImagePropertyIPTCDictionary] == nil &&
            excludes(kCGImagePropertyExifDictionary, [
                kCGImagePropertyExifUserComment, kCGImagePropertyExifImageUniqueID,
                kCGImagePropertyExifCameraOwnerName, kCGImagePropertyExifBodySerialNumber,
                kCGImagePropertyExifLensSerialNumber, kCGImagePropertyExifMakerNote
            ]) &&
            excludes(kCGImagePropertyExifAuxDictionary, [
                kCGImagePropertyExifAuxSerialNumber, kCGImagePropertyExifAuxLensSerialNumber,
                kCGImagePropertyExifAuxOwnerName
            ]) &&
            excludes(kCGImagePropertyTIFFDictionary, [kCGImagePropertyTIFFArtist, kCGImagePropertyTIFFCopyright])
    }

    private static func exifOrientation(for orientation: UIImage.Orientation) -> Int? {
        switch orientation {
        case .up: 1
        case .upMirrored: 2
        case .down: 3
        case .downMirrored: 4
        case .leftMirrored: 5
        case .right: 6
        case .rightMirrored: 7
        case .left: 8
        @unknown default: nil
        }
    }
}

struct DarkroomNegative: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let createdAt: Date
    let filename: String
    let capturedStockId: String
    let capturedFilter: OpticalColorFilter
    let capturedFormat: EaselFormat
    var isStarred: Bool = false

    enum CodingKeys: String, CodingKey {
        case id, createdAt, filename, capturedStockId, capturedFilter, capturedFormat, isStarred
    }

    init(
        id: String,
        createdAt: Date,
        filename: String,
        capturedStockId: String,
        capturedFilter: OpticalColorFilter,
        capturedFormat: EaselFormat,
        isStarred: Bool = false
    ) {
        self.id = id
        self.createdAt = createdAt
        self.filename = filename
        self.capturedStockId = capturedStockId
        self.capturedFilter = capturedFilter
        self.capturedFormat = capturedFormat
        self.isStarred = isStarred
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        filename = try c.decode(String.self, forKey: .filename)
        capturedStockId = try c.decode(String.self, forKey: .capturedStockId)
        capturedFilter = try c.decode(OpticalColorFilter.self, forKey: .capturedFilter)
        capturedFormat = try c.decode(EaselFormat.self, forKey: .capturedFormat)
        isStarred = try c.decodeIfPresent(Bool.self, forKey: .isStarred) ?? false
    }
}

/// Warm only the most likely next negative. The original is always used for export.
@MainActor
final class NegativeNavigationCache {
    nonisolated static var canPrepareTexture: Bool {
        let process = ProcessInfo.processInfo
        return !process.isLowPowerModeEnabled && process.thermalState != .serious && process.thermalState != .critical
    }

    struct Request: Equatable, Sendable {
        let file: URL
        let previewEdge: CGFloat?
    }

    private struct Entry {
        let request: Request
        let image: UIImage
        let preview: (MTLTexture, Bool)?
    }

    // Serialize expensive uploads even if a cancelled page is still decoding.
    private actor Loader {
        func load(_ request: Request, speculative: Bool) -> sending Entry? {
            guard !Task.isCancelled else { return nil }
            return autoreleasepool { () -> Entry? in
                guard let image = UIImage(contentsOfFile: request.file.path), let cg = image.cgImage,
                      !speculative || max(cg.bytesPerRow, cg.width * 4) <= 50 * 1024 * 1024 / max(1, cg.height),
                      !Task.isCancelled else { return nil }
                let preview = request.previewEdge.flatMap {
                    MonochromeEngine.shared.makeTexture(from: image, maxLongEdge: $0)
                }
                return Entry(request: request, image: image, preview: preview)
            }
        }
    }

    private let loader = Loader()
    private var entry: Entry?
    private var revision = 0

    func warm(_ request: Request?) async {
        revision &+= 1
        let version = revision
        if request == entry?.request { return }
        entry = nil
        guard let request else { return }
        do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
        guard version == revision, !Task.isCancelled else { return }
        let prepared = await loader.load(request, speculative: true)
        guard version == revision, !Task.isCancelled else { return }
        entry = prepared
    }

    func take(_ url: URL, into cache: SourceTextureCache? = nil) -> UIImage? {
        guard let entry, entry.request.file == url else { return nil }
        self.entry = nil
        if let preview = entry.preview, let edge = entry.request.previewEdge {
            cache?.store(preview, for: entry.image, maxLongEdge: edge)
        }
        return entry.image
    }

    /// A committed selection can be larger than the prefetch budget. Keep the
    /// original for export and prepare only the view's preview on the loader.
    func loadSelection(_ request: Request, into cache: SourceTextureCache) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        if let hit = take(request.file, into: cache) { return hit }
        guard let selected = await loader.load(request, speculative: false),
              !Task.isCancelled else { return nil }
        if let preview = selected.preview, let edge = request.previewEdge {
            cache.store(preview, for: selected.image, maxLongEdge: edge)
        }
        return selected.image
    }

    func clear() {
        revision &+= 1
        entry = nil
    }
}

enum NegativeVaultHealthState: Equatable, Sendable {
    case healthy
    case corruptIndexPreserved(String)
}

/// Persists full-color digital negatives silently when shooting in Camera mode,
/// so the user can enter the standalone Darkroom anytime and re-develop non-destructively.
/// Guarantees atomic index persistence BEFORE evicting old files and NEVER wipes a corrupt index.
@MainActor
final class NegativeVault: ObservableObject {
    @Published private(set) var negatives: [DarkroomNegative] = []
    @Published private(set) var healthState: NegativeVaultHealthState = .healthy
    @Published private(set) var lastPersistenceError: String? = nil

    private let indexURL: URL
    private let vaultDir: URL
    private let maxStoredNegatives: Int
    private var committedIndex: Data?
    private var sequence: UInt64 = 0
    private var order: [String: UInt64] = [:]

    init(vaultDirectory: URL? = nil, maxStoredNegatives: Int = 60) {
        if let customDir = vaultDirectory {
            vaultDir = customDir
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            vaultDir = docs.appendingPathComponent("DarkroomNegatives", isDirectory: true)
        }
        self.maxStoredNegatives = max(1, maxStoredNegatives)
        indexURL = vaultDir.appendingPathComponent("index.json")
        try? FileManager.default.createDirectory(at: vaultDir, withIntermediateDirectories: true)
        loadIndex()
    }

    var latestNegative: DarkroomNegative? { negatives.first }

    private struct Pending: Sendable {
        let item: DarkroomNegative
        let url: URL
        let sequence: UInt64

        nonisolated func write(_ image: UIImage, cameraJPEG: CameraJPEGVaultPayload?, quality: CGFloat) -> String? {
            let original = cameraJPEG.flatMap { $0.matchesDecodedImage(image) ? $0.data : nil }
            guard let data = original ?? image.jpegData(compressionQuality: quality), !data.isEmpty else {
                return "底片编码失败"
            }
            do {
                try data.write(to: url, options: .atomic)
                return nil
            } catch { return error.localizedDescription }
        }
    }

    struct Capture: Sendable {
        fileprivate let date: Date
        let sequence: UInt64
    }

    // Reserve before requesting the sensor. RAW decoding and JPEG encoding can each finish out of order.
    func beginCapture() -> Capture {
        sequence += 1
        return Capture(date: Date(), sequence: sequence)
    }

    private func reserve(_ stock: String, _ filter: OpticalColorFilter, _ format: EaselFormat, _ capture: Capture? = nil) -> Pending? {
        guard healthState == .healthy else { return nil }
        let stamp = capture ?? beginCapture()
        let id = UUID().uuidString
        let item = DarkroomNegative(id: id, createdAt: stamp.date, filename: "\(id).jpg",
                                    capturedStockId: stock, capturedFilter: filter, capturedFormat: format)
        return Pending(item: item, url: imageFileURL(for: item), sequence: stamp.sequence)
    }

    func saveNegative(image: UIImage, stockId: String, filter: OpticalColorFilter, format: EaselFormat) -> DarkroomNegative? {
        guard let request = reserve(stockId, filter, format) else { return nil }
        return finish(request, error: request.write(image, cameraJPEG: nil, quality: 0.92))
    }

    func saveNegativeAsync(image: UIImage, stockId: String, filter: OpticalColorFilter, format: EaselFormat,
                           cameraJPEG: CameraJPEGVaultPayload? = nil, capture: Capture? = nil) async -> DarkroomNegative? {
        guard let request = reserve(stockId, filter, format, capture) else { return nil }
        let error = await Task.detached(priority: .utility) {
            request.write(image, cameraJPEG: cameraJPEG, quality: 0.90)
        }.value
        return finish(request, error: error)
    }

    private func finish(_ request: Pending, error: String?) -> DarkroomNegative? {
        if let error {
            lastPersistenceError = error
            LaunchDiagnosticsLogger.shared.log(category: "NegativeVault", level: .error, "Negative write failed: \(error)")
            return nil
        }
        var committed = false
        defer { if !committed { try? FileManager.default.removeItem(at: request.url) } }
        guard healthState == .healthy else { return nil }
        let item = request.item
        var candidate = negatives
        let position = candidate.firstIndex { order[$0.id, default: 0] < request.sequence } ?? candidate.count
        guard position < maxStoredNegatives else {
            lastPersistenceError = "已有更新的底片占满存储上限"
            return nil
        }
        candidate.insert(item, at: position)
        // Prefer evicting oldest unstarred negatives so starred frames are ALWAYS protected.
        var evicted: [DarkroomNegative] = []
        while candidate.count > maxStoredNegatives {
            guard let evictIdx = candidate.lastIndex(where: { !$0.isStarred && $0.id != item.id }) else {
                lastPersistenceError = "底片库已满（均为星标保护），请先移除或取消部分星标"
                return nil
            }
            evicted.append(candidate.remove(at: evictIdx))
        }
        do {
            try persistIndexAtomically(candidate)
        } catch {
            if healthState == .healthy { lastPersistenceError = error.localizedDescription }
            LaunchDiagnosticsLogger.shared.log(category: "NegativeVault", level: .error, "Index commit failed: \(error)")
            return nil
        }
        committed = true
        order[item.id] = request.sequence
        for old in evicted { order[old.id] = nil }
        negatives = candidate
        lastPersistenceError = nil
        if !evicted.isEmpty {
            let urls = evicted.map { imageFileURL(for: $0) }
            Task.detached(priority: .background) {
                for url in urls where (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
        return item
    }

    @discardableResult
    func toggleStar(id: String) -> Bool? {
        guard healthState == .healthy,
              let index = negatives.firstIndex(where: { $0.id == id }) else {
            return nil
        }
        var candidate = negatives
        let nextState = !candidate[index].isStarred
        candidate[index].isStarred = nextState
        do {
            try persistIndexAtomically(candidate)
        } catch {
            if healthState == .healthy { lastPersistenceError = error.localizedDescription }
            LaunchDiagnosticsLogger.shared.log(category: "NegativeVault", level: .error, "Index commit failed during star toggle: \(error)")
            return nil
        }
        negatives = candidate
        lastPersistenceError = nil
        LaunchDiagnosticsLogger.shared.log(category: "NegativeVault", "Set negative \(id) starred=\(nextState)")
        return nextState
    }

    @discardableResult
    func deleteNegative(id: String) -> Bool {
        guard healthState == .healthy,
              let index = negatives.firstIndex(where: { $0.id == id }) else {
            return false
        }
        var candidate = negatives
        let removed = candidate.remove(at: index)
        do {
            try persistIndexAtomically(candidate)
        } catch {
            if healthState == .healthy { lastPersistenceError = error.localizedDescription }
            LaunchDiagnosticsLogger.shared.log(category: "NegativeVault", level: .error, "Index commit failed during delete: \(error)")
            return false
        }
        order[removed.id] = nil
        negatives = candidate
        lastPersistenceError = nil
        LaunchDiagnosticsLogger.shared.log(category: "NegativeVault", "Deleted negative \(removed.id)")
        let fileURL = imageFileURL(for: removed)
        Task.detached(priority: .background) {
            if (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
        return true
    }

    /// [P0-3a 修复] 返回底片在磁盘上的只读 URL：
    /// - 修改原因：此前 `Ag47EcosystemBridge.performSync` 在 `@MainActor` 循环调用 `loadImage(for:)`，
    ///   会在主线程同步加载多达 12 张 12MP–48MP 全分辨率底片并跨并发域持有 `UIImage`，造成主线程 I/O 卡顿与瞬时内存峰值。
    /// - 线程与内存契约：`vaultDir` 为 `init` 固化的不可变 `let` 值类型 `URL`，Swift 6 严格并发模式下声明 `nonisolated`
    ///   零数据竞争；主线程仅收集轻量 `URL` 快照，交由后台线程使用 `CGImageSourceCreateThumbnailAtIndex` 按 600px 直接下采样解码。
    nonisolated func imageFileURL(for negative: DarkroomNegative) -> URL {
        vaultDir.appendingPathComponent(negative.filename)
    }

    func loadImage(for negative: DarkroomNegative) -> UIImage? {
        let url = imageFileURL(for: negative)
        return UIImage(contentsOfFile: url.path)
    }

    func original(for negative: DarkroomNegative) async -> UIImage? {
        let file = imageFileURL(for: negative)
        let image = await Task.detached(priority: .userInitiated) {
            UIImage(contentsOfFile: file.path)
        }.value
        guard !Task.isCancelled, negatives.contains(negative) else { return nil }
        return image
    }

    private func protect(_ message: String) {
        healthState = .corruptIndexPreserved(message)
        lastPersistenceError = "底片索引异常，已保留原文件并暂停写入"
        LaunchDiagnosticsLogger.shared.log(category: "NegativeVault", level: .error, "Index preserved: \(message)")
    }

    private func loadIndex() {
        do {
            let names = try FileManager.default.contentsOfDirectory(atPath: vaultDir.path)
            guard names.contains(indexURL.lastPathComponent) else {
                if names.contains(where: { $0.lowercased().hasSuffix(".jpg") }) { protect("Missing index") }
                return
            }
            let data = try Data(contentsOf: indexURL)
            let decoded = try JSONDecoder().decode([DarkroomNegative].self, from: data)
            var ids = Set<String>(), files = Set<String>()
            for item in decoded {
                let file = item.filename.lowercased()
                guard !item.id.isEmpty, ids.insert(item.id.lowercased()).inserted, files.insert(file).inserted,
                      file.hasSuffix(".jpg"), !file.contains("/"), !file.contains("\\"), !file.contains("\0")
                else { throw CocoaError(.fileReadCorruptFile) }
            }
            committedIndex = data
            negatives = decoded
        } catch { protect(error.localizedDescription) }
    }

    private func persistIndexAtomically(_ list: [DarkroomNegative]) throws {
        let data = try JSONEncoder().encode(list)
        // A missing or externally replaced index is not permission to start an empty vault.
        let current = FileManager.default.fileExists(atPath: indexURL.path) ? try Data(contentsOf: indexURL) : nil
        guard current == committedIndex else {
            protect("Index changed since load")
            throw CocoaError(.fileWriteFileExists)
        }
        try data.write(to: indexURL, options: .atomic)
        committedIndex = data
    }
}
