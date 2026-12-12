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

    func saveNegative(
        image: UIImage,
        stockId: String,
        filter: OpticalColorFilter,
        format: EaselFormat
    ) -> DarkroomNegative? {
        guard healthState == .healthy else {
            lastPersistenceError = "底片索引处于只读保护态，已阻止覆盖损坏索引"
            return nil
        }
        let id = UUID().uuidString
        let filename = "\(id).jpg"
        let fileURL = vaultDir.appendingPathComponent(filename)
        guard let data = image.jpegData(compressionQuality: 0.92) else {
            lastPersistenceError = "底片编码失败"
            return nil
        }
        do {
            try data.write(to: fileURL, options: .atomic)
            guard let saved = registerSavedNegative(id: id, filename: filename, stockId: stockId, filter: filter, format: format) else {
                try? FileManager.default.removeItem(at: fileURL)
                return nil
            }
            return saved
        } catch {
            lastPersistenceError = error.localizedDescription
            LaunchDiagnosticsLogger.shared.log(category: "NegativeVault", level: .error, "Failed to write negative image: \(error.localizedDescription)")
            return nil
        }
    }

    /// Non-blocking off-MainActor JPEG compression & atomic disk write (prevents 500–900ms shutter UI freeze).
    func saveNegativeAsync(
        image: UIImage,
        stockId: String,
        filter: OpticalColorFilter,
        format: EaselFormat
    ) async -> DarkroomNegative? {
        guard healthState == .healthy else {
            lastPersistenceError = "底片索引处于只读保护态，已阻止覆盖损坏索引"
            return nil
        }
        let id = UUID().uuidString
        let filename = "\(id).jpg"
        let fileURL = vaultDir.appendingPathComponent(filename)
        let writeErr: String? = await Task.detached(priority: .utility) {
            guard let data = image.jpegData(compressionQuality: 0.90) else { return "底片编码失败" }
            do {
                try data.write(to: fileURL, options: .atomic)
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
        if let writeErr {
            lastPersistenceError = writeErr
            LaunchDiagnosticsLogger.shared.log(category: "NegativeVault", level: .error, "Async negative write failed: \(writeErr)")
            return nil
        }
        guard let saved = registerSavedNegative(id: id, filename: filename, stockId: stockId, filter: filter, format: format) else {
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
        return saved
    }

    private func registerSavedNegative(
        id: String,
        filename: String,
        stockId: String,
        filter: OpticalColorFilter,
        format: EaselFormat
    ) -> DarkroomNegative? {
        guard healthState == .healthy else {
            lastPersistenceError = "底片索引处于只读保护态"
            return nil
        }
        let item = DarkroomNegative(
            id: id,
            createdAt: Date(),
            filename: filename,
            capturedStockId: stockId,
            capturedFilter: filter,
            capturedFormat: format
        )

        var candidate = negatives
        candidate.insert(item, at: 0)
        var evicted: [DarkroomNegative] = []
        while candidate.count > maxStoredNegatives {
            evicted.append(candidate.removeLast())
        }

        // Persist updated index atomically FIRST; ONLY publish list & delete evicted files after disk commit succeeds!
        do {
            try persistIndexAtomically(candidate)
        } catch {
            lastPersistenceError = error.localizedDescription
            LaunchDiagnosticsLogger.shared.log(
                category: "NegativeVault",
                level: .error,
                "Atomic index commit failed (preserving prior index & evicted files): \(error.localizedDescription)"
            )
            return nil
        }

        negatives = candidate
        lastPersistenceError = nil

        if !evicted.isEmpty {
            let removeURLs = evicted.map { vaultDir.appendingPathComponent($0.filename) }
            Task.detached(priority: .background) {
                for url in removeURLs {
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

    private func loadIndex() {
        guard FileManager.default.fileExists(atPath: indexURL.path) else {
            // Genuine fresh empty vault
            negatives = []
            healthState = .healthy
            lastPersistenceError = nil
            return
        }
        do {
            let data = try Data(contentsOf: indexURL)
            let decoded = try JSONDecoder().decode([DarkroomNegative].self, from: data)
            negatives = decoded
            healthState = .healthy
            lastPersistenceError = nil
        } catch {
            // Corrupt or unreadable index: preserve original file untouched & enter safe read-only recovery state!
            negatives = []
            healthState = .corruptIndexPreserved(error.localizedDescription)
            lastPersistenceError = "检测到损坏的底片索引文件，已保留原文件并暂停写入"
            LaunchDiagnosticsLogger.shared.log(
                category: "NegativeVault",
                level: .error,
                "Corrupt or unreadable index.json preserved without overwrite: \(error.localizedDescription)"
            )
        }
    }

    private func persistIndexAtomically(_ list: [DarkroomNegative]) throws {
        try FileManager.default.createDirectory(at: vaultDir, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(list)
        try data.write(to: indexURL, options: .atomic)
    }
}
