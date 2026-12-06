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

/// Persists full-color digital negatives silently when shooting in Camera mode,
/// so the user can enter the standalone Darkroom anytime and re-develop non-destructively.
@MainActor
final class NegativeVault: ObservableObject {
    @Published private(set) var negatives: [DarkroomNegative] = []

    private let indexURL: URL
    private let vaultDir: URL

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        vaultDir = docs.appendingPathComponent("DarkroomNegatives", isDirectory: true)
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
        let id = UUID().uuidString
        let filename = "\(id).jpg"
        let fileURL = vaultDir.appendingPathComponent(filename)
        guard let data = image.jpegData(compressionQuality: 0.92) else { return nil }
        do {
            try data.write(to: fileURL, options: .atomic)
            return registerSavedNegative(id: id, filename: filename, stockId: stockId, filter: filter, format: format)
        } catch {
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
        let id = UUID().uuidString
        let filename = "\(id).jpg"
        let fileURL = vaultDir.appendingPathComponent(filename)
        let wrote: Bool = await Task.detached(priority: .utility) {
            guard let data = image.jpegData(compressionQuality: 0.90) else { return false }
            do {
                try data.write(to: fileURL, options: .atomic)
                return true
            } catch {
                return false
            }
        }.value
        guard wrote else { return nil }
        return registerSavedNegative(id: id, filename: filename, stockId: stockId, filter: filter, format: format)
    }

    private func registerSavedNegative(
        id: String,
        filename: String,
        stockId: String,
        filter: OpticalColorFilter,
        format: EaselFormat
    ) -> DarkroomNegative {
        let item = DarkroomNegative(
            id: id,
            createdAt: Date(),
            filename: filename,
            capturedStockId: stockId,
            capturedFilter: filter,
            capturedFormat: format
        )
        negatives.insert(item, at: 0)
        // Keep latest 60 negatives locally to stay lightweight
        if negatives.count > 60 {
            let removed = negatives.removeLast()
            let removeURL = vaultDir.appendingPathComponent(removed.filename)
            Task.detached(priority: .background) {
                try? FileManager.default.removeItem(at: removeURL)
            }
        }
        saveIndex()
        return item
    }

    func loadImage(for negative: DarkroomNegative) -> UIImage? {
        let url = vaultDir.appendingPathComponent(negative.filename)
        return UIImage(contentsOfFile: url.path)
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([DarkroomNegative].self, from: data) else {
            negatives = []
            return
        }
        negatives = decoded
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(negatives) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}
