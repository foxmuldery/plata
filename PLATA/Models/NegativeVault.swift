import Foundation
import UIKit

struct DarkroomNegative: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let createdAt: Date
    let filename: String
    let capturedStockId: String
    let capturedFilter: OpticalColorFilter
    let capturedFormat: EaselFormat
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

        nonisolated func write(_ image: UIImage, quality: CGFloat) -> String? {
            guard let data = image.jpegData(compressionQuality: quality), !data.isEmpty else { return "底片编码失败" }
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
        return finish(request, error: request.write(image, quality: 0.92))
    }

    func saveNegativeAsync(image: UIImage, stockId: String, filter: OpticalColorFilter, format: EaselFormat,
                           capture: Capture? = nil) async -> DarkroomNegative? {
        guard let request = reserve(stockId, filter, format, capture) else { return nil }
        let error = await Task.detached(priority: .utility) { request.write(image, quality: 0.90) }.value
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
        let evicted = candidate.dropFirst(maxStoredNegatives)
        candidate.removeLast(evicted.count)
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
