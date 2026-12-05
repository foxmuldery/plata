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
        guard let data = image.jpegData(compressionQuality: 0.94) else { return nil }
        do {
            try data.write(to: fileURL, options: .atomic)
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
                try? FileManager.default.removeItem(at: vaultDir.appendingPathComponent(removed.filename))
            }
            saveIndex()
            return item
        } catch {
            return nil
        }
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
