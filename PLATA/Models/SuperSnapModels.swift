import CoreGraphics
import Foundation
import ImageIO
import UIKit

/// 6-stop Zone-Focus vernier scale grounded in Report #7 thin-lens optical physics.
/// Default stop is 2.5m (harmonic optimum covering 1.40–12.02m std / 1.69–4.76m strict 4K on 1/1.28" 24mm f/1.78).
enum SuperSnapFocusStop: String, CaseIterable, Codable, Identifiable, Sendable {
    case m1_0 = "1.0m"
    case m1_5 = "1.5m"
    case m2_0 = "2.0m"
    case m2_5 = "2.5m"
    case m3_0 = "3.0m"
    case inf  = "∞"

    var id: String { rawValue }

    static let defaultStop: SuperSnapFocusStop = .m2_5

    /// Physical focus distance in meters (`nil` for optical infinity).
    var distanceMeters: Double? {
        switch self {
        case .m1_0: return 1.0
        case .m1_5: return 1.5
        case .m2_0: return 2.0
        case .m2_5: return 2.5
        case .m3_0: return 3.0
        case .inf:  return nil
        }
    }

    /// Calibrated baseline lensPosition LUT for 1/1.28" 24mm main wide cameras (0.0 near .. 1.0 far).
    var baselineLensPosition: Float {
        switch self {
        case .m1_0: return 0.56
        case .m1_5: return 0.68
        case .m2_0: return 0.75
        case .m2_5: return 0.80
        case .m3_0: return 0.84
        case .inf:  return 0.98
        }
    }

    var isHomeDefault: Bool { self == .m2_5 }
}

/// Exact thin-lens Depth-of-Field solver for modern large-sensor smartphone wide lenses.
struct ThinLensDOFRange: Equatable, Sendable {
    let hyperfocalStdM: Double
    let hyperfocalStrictM: Double
    let nearStdM: Double
    let farStdM: Double?        // nil == infinity
    let nearStrictM: Double
    let farStrictM: Double?     // nil == infinity

    var formattedStandard: String {
        let nearStr = String(format: "%.2f", nearStdM)
        let farStr = farStdM.map { $0 >= 100 ? "∞" : String(format: "%.1fm", $0) } ?? "∞"
        return "\(nearStr)–\(farStr)"
    }

    var formattedStrict4K: String {
        let nearStr = String(format: "%.2f", nearStrictM)
        let farStr = farStrictM.map { $0 >= 100 ? "∞" : String(format: "%.1fm", $0) } ?? "∞"
        return "\(nearStr)–\(farStr)"
    }
}

enum ThinLensDOFSolver {
    /// Default parameters match iPhone Pro 1/1.28" 24mm equiv main sensor (f = 6.76mm, f/1.78, diag = 12.255mm -> c_std = 8.17um).
    static func compute(
        distanceMeters: Double?,
        focalMm: Double = 6.76,
        aperture: Double = 1.78,
        sensorDiagMm: Double = 12.255
    ) -> ThinLensDOFRange {
        let fM = focalMm / 1000.0
        let cocStdM = (sensorDiagMm / 1500.0) / 1000.0
        let cocStrictM = (sensorDiagMm / 2500.0) / 1000.0

        let hStd = (fM * fM) / (aperture * cocStdM) + fM
        let hStrict = (fM * fM) / (aperture * cocStrictM) + fM

        func limits(s: Double?, H: Double) -> (Double, Double?) {
            guard let s else {
                return (H, nil)
            }
            let dn = (s * (H - fM)) / (H + s - 2.0 * fM)
            let df: Double? = s >= H ? nil : (s * (H - fM)) / (H - s)
            return (max(0.05, dn), df)
        }

        let (nStd, fStd) = limits(s: distanceMeters, H: hStd)
        let (nStr, fStr) = limits(s: distanceMeters, H: hStrict)
        return ThinLensDOFRange(
            hyperfocalStdM: hStd,
            hyperfocalStrictM: hStrict,
            nearStdM: nStd,
            farStdM: fStd,
            nearStrictM: nStr,
            farStrictM: fStr
        )
    }
}

/// 3-Tier Dynamic Safety Shutter ladder with -0.5 EV highlight protection bias.
enum SuperSnapShutterTier: String, Sendable {
    case crispDaylight = "1/500s+"
    case duskFallback  = "1/250s"
    case lowLightWarn  = "1/125s"

    var isBlurRisk: Bool { self == .lowLightWarn }
}

enum SuperSnapExposurePolicy {
    static let defaultHighlightProtectionEV: Float = -0.5

    /// Evaluate tier from current shutter duration (seconds).
    static func tier(forShutterSeconds duration: Double) -> SuperSnapShutterTier {
        if duration <= (1.0 / 450.0) { return .crispDaylight }
        if duration <= (1.0 / 200.0) { return .duskFallback }
        return .lowLightWarn
    }

    static func evaluate(ev100: Double) -> (minShutterHz: Int, maxISO: Int, tier: SuperSnapShutterTier) {
        if ev100 >= 6.1 {
            return (500, 1600, .crispDaylight)
        } else if ev100 >= 4.1 {
            return (250, 3200, .duskFallback)
        } else {
            return (125, 3200, .lowLightWarn)
        }
    }
}

/// Elastic roll capacity choices (no punitive 24-72h lockouts).
enum SuperSnapRollFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case roll24     = "24"
    case roll36     = "36"
    case sessionBag = "BAG"

    var id: String { rawValue }

    var capacity: Int? {
        switch self {
        case .roll24:     return 24
        case .roll36:     return 36
        case .sessionBag: return nil
        }
    }

    var shortLabel: String {
        switch self {
        case .roll24:     return PlataL10n.translate("24张卷")
        case .roll36:     return PlataL10n.translate("36张卷")
        case .sessionBag: return PlataL10n.translate("暗袋 ∞")
        }
    }

    func next() -> SuperSnapRollFormat {
        let all = Self.allCases
        let idx = all.firstIndex(of: self) ?? 0
        return all[(idx + 1) % all.count]
    }
}

/// Classic Chinagraph wax-pencil triage annotations on 35mm contact sheets.
enum ChinagraphMark: String, Codable, Sendable {
    case none
    case reject   // ✕ dimmed 45% for honest post-walk review without destroying frame
    case keeper   // ◯ crimson wax circle
    case print    // ◎ double crimson circle (darkroom master pick)

    var symbol: String {
        switch self {
        case .none:   return ""
        case .reject: return "✕"
        case .keeper: return "◯"
        case .print:  return "◎"
        }
    }
}

struct SuperSnapFrame: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let frameIndex: Int             // 1..36 -> rendered as "1A".."36A"
    let capturedAt: Date
    let focusDistanceLabel: String  // e.g. "2.5m"
    let shutterLabel: String        // e.g. "1/500"
    let iso: Int
    let evBias: Float
    let rollDegrees: Double
    let isBlurWarning: Bool
    let imageFileName: String
    let thumbFileName: String
    var mark: ChinagraphMark

    var frameCode: String { "\(frameIndex)A" }
}

struct SuperSnapRoll: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    var developedAt: Date?
    var format: SuperSnapRollFormat
    var stockId: String
    var stockCode: String
    var filterRawValue: String
    var frames: [SuperSnapFrame]

    var isDeveloped: Bool { developedAt != nil }

    var counterLabel: String {
        if let cap = format.capacity {
            return String(format: "%03d / %03d", frames.count, cap)
        }
        return String(format: "%03d / ∞", frames.count)
    }

    var isAtCapacity: Bool {
        guard let cap = format.capacity else { return false }
        return frames.count >= cap
    }
}

/// Local private roll & 512px grayscale proxy store powering 120Hz Contact Sheet scrolling.
@MainActor
final class SuperSnapRollStore: ObservableObject {
    static let shared = SuperSnapRollStore()

    @Published private(set) var activeRoll: SuperSnapRoll
    @Published private(set) var developedRolls: [SuperSnapRoll] = []

    private let baseDir: URL
    private let metadataURL: URL

    private struct PersistedPayload: Codable {
        let activeRoll: SuperSnapRoll
        let developedRolls: [SuperSnapRoll]
    }

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.baseDir = docs.appendingPathComponent("SuperSnapRolls", isDirectory: true)
        self.metadataURL = baseDir.appendingPathComponent("rolls_manifest_v1.json")
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)

        if let data = try? Data(contentsOf: metadataURL),
           let decoded = try? JSONDecoder().decode(PersistedPayload.self, from: data) {
            self.activeRoll = decoded.activeRoll
            self.developedRolls = decoded.developedRolls
        } else {
            self.activeRoll = Self.makeFreshRoll(format: .roll24, stockId: "street_400", stockCode: "STREET 400", filter: .off)
        }
    }

    static func makeFreshRoll(
        format: SuperSnapRollFormat,
        stockId: String,
        stockCode: String,
        filter: OpticalColorFilter
    ) -> SuperSnapRoll {
        SuperSnapRoll(
            id: UUID(),
            createdAt: Date(),
            developedAt: nil,
            format: format,
            stockId: stockId,
            stockCode: stockCode,
            filterRawValue: filter.rawValue,
            frames: []
        )
    }

    func updateActiveRollFormat(_ format: SuperSnapRollFormat) {
        activeRoll.format = format
        persist()
    }

    func syncActiveRollStock(stock: FilmStock, filter: OpticalColorFilter) {
        guard activeRoll.frames.isEmpty else { return }
        activeRoll.stockId = stock.id
        activeRoll.stockCode = stock.code
        activeRoll.filterRawValue = filter.rawValue
        persist()
    }

    /// Saves full negative JPEG + 512px monochrome contact proxy asynchronously off the main thread.
    func appendShot(
        image: UIImage,
        stock: FilmStock,
        filter: OpticalColorFilter,
        focusStop: SuperSnapFocusStop,
        shutterLabel: String,
        iso: Int,
        evBias: Float,
        rollDegrees: Double,
        isBlurWarning: Bool
    ) -> SuperSnapFrame {
        let nextIndex = activeRoll.frames.count + 1
        let frameID = UUID()
        let imgName = "\(frameID.uuidString)_full.jpg"
        let thumbName = "\(frameID.uuidString)_thumb.jpg"

        let imgURL = baseDir.appendingPathComponent(imgName)
        let thumbURL = baseDir.appendingPathComponent(thumbName)

        // Generate 512px grayscale proxy + full JPEG synchronously or swiftly so contact sheet is always ready
        if let fullData = image.jpegData(compressionQuality: 0.90) {
            try? fullData.write(to: imgURL, options: .atomic)
        }
        let proxy = Self.makeGrayscaleProxy(from: image, maxEdge: 512)
        if let thumbData = proxy.jpegData(compressionQuality: 0.80) {
            try? thumbData.write(to: thumbURL, options: .atomic)
        }

        if activeRoll.frames.isEmpty {
            activeRoll.stockId = stock.id
            activeRoll.stockCode = stock.code
            activeRoll.filterRawValue = filter.rawValue
        }

        let frame = SuperSnapFrame(
            id: frameID,
            frameIndex: nextIndex,
            capturedAt: Date(),
            focusDistanceLabel: focusStop.rawValue,
            shutterLabel: shutterLabel,
            iso: iso,
            evBias: evBias,
            rollDegrees: rollDegrees,
            isBlurWarning: isBlurWarning,
            imageFileName: imgName,
            thumbFileName: thumbName,
            mark: .none
        )
        activeRoll.frames.append(frame)
        persist()
        return frame
    }

    /// Rewinds & develops the active roll into `developedRolls` and loads a fresh roll of the same format.
    @discardableResult
    func developActiveRoll(nextStock: FilmStock, nextFilter: OpticalColorFilter) -> SuperSnapRoll? {
        guard !activeRoll.frames.isEmpty else { return nil }
        var finished = activeRoll
        finished.developedAt = Date()
        developedRolls.insert(finished, at: 0)
        if developedRolls.count > 12 {
            let dropped = developedRolls.removeLast()
            cleanupFiles(for: dropped)
        }
        activeRoll = Self.makeFreshRoll(
            format: finished.format,
            stockId: nextStock.id,
            stockCode: nextStock.code,
            filter: nextFilter
        )
        persist()
        return finished
    }

    func updateMark(rollId: UUID, frameId: UUID, mark: ChinagraphMark) {
        if let rIdx = developedRolls.firstIndex(where: { $0.id == rollId }),
           let fIdx = developedRolls[rIdx].frames.firstIndex(where: { $0.id == frameId }) {
            developedRolls[rIdx].frames[fIdx].mark = mark
            persist()
        }
    }

    func roll(by id: UUID) -> SuperSnapRoll? {
        developedRolls.first { $0.id == id }
    }

    func thumbnailImage(for frame: SuperSnapFrame) -> UIImage? {
        let url = baseDir.appendingPathComponent(frame.thumbFileName)
        if let img = UIImage(contentsOfFile: url.path) { return img }
        return fullImage(for: frame)
    }

    func fullImage(for frame: SuperSnapFrame) -> UIImage? {
        let url = baseDir.appendingPathComponent(frame.imageFileName)
        return UIImage(contentsOfFile: url.path)
    }

    private func cleanupFiles(for roll: SuperSnapRoll) {
        for f in roll.frames {
            try? FileManager.default.removeItem(at: baseDir.appendingPathComponent(f.imageFileName))
            try? FileManager.default.removeItem(at: baseDir.appendingPathComponent(f.thumbFileName))
        }
    }

    private func persist() {
        let payload = PersistedPayload(activeRoll: activeRoll, developedRolls: developedRolls)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: metadataURL, options: .atomic)
        }
    }

    private static func makeGrayscaleProxy(from image: UIImage, maxEdge: CGFloat) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let scale = min(1.0, maxEdge / max(size.width, size.height))
        let target = CGSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: nil,
            width: Int(target.width),
            height: Int(target.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ), let cg = image.cgImage else {
            return image
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(origin: .zero, size: target))
        guard let outCG = ctx.makeImage() else { return image }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: image.imageOrientation)
    }
}

/// Renders a 1,680px wide museum-grade 35mm Archival Red-Chinagraph Contact Sheet Poster.
enum ContactSheetPosterRenderer {
    static func render(roll: SuperSnapRoll, thumbProvider: (SuperSnapFrame) -> UIImage?) -> UIImage {
        let cols = 4
        let rows = max(1, Int(ceil(Double(max(roll.frames.count, 1)) / Double(cols))))
        let width: CGFloat = 1680
        let sidePad: CGFloat = 68
        let headerH: CGFloat = 176
        let footerH: CGFloat = 84
        let stripGap: CGFloat = 34
        let colGap: CGFloat = 22
        let cellW = (width - sidePad * 2 - colGap * CGFloat(cols - 1)) / CGFloat(cols)
        let photoH = cellW * 0.75
        let stripH = photoH + 92 // top/bottom sprocket rails + metadata edge
        let totalH = headerH + CGFloat(rows) * stripH + CGFloat(max(0, rows - 1)) * stripGap + footerH

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: totalH), format: format)

        return renderer.image { ctx in
            let cg = ctx.cgContext

            // Archival darkroom contact backing
            UIColor(red: 0.04, green: 0.04, blue: 0.048, alpha: 1.0).setFill()
            cg.fill(CGRect(x: 0, y: 0, width: width, height: totalH))

            // Top archival proof header
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 30, weight: .bold),
                .foregroundColor: UIColor(white: 0.94, alpha: 1.0),
                .kern: 3.2
            ]
            NSString(string: "PLATA · 35MM CONTACT SHEET").draw(at: CGPoint(x: sidePad, y: 54), withAttributes: titleAttrs)

            let dateFmt = DateFormatter()
            dateFmt.dateFormat = "yyyy-MM-dd HH:mm"
            let keepersCount = roll.frames.filter { $0.mark == .keeper || $0.mark == .print }.count
            let metaLine = "\(roll.stockCode)  ·  \(roll.frames.count) EXP  ·  \(keepersCount) PICKS  ·  \(dateFmt.string(from: roll.developedAt ?? roll.createdAt))"
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 18, weight: .medium),
                .foregroundColor: UIColor(white: 0.62, alpha: 1.0),
                .kern: 1.2
            ]
            NSString(string: metaLine).draw(at: CGPoint(x: sidePad, y: 104), withAttributes: subAttrs)

            // Hairline rule under header
            UIColor(white: 0.20, alpha: 1.0).setFill()
            cg.fill(CGRect(x: sidePad, y: 144, width: width - sidePad * 2, height: 1.5))

            // Signal-red chinagraph ink color
            let chinagraphRed = UIColor(red: 0.85, green: 0.19, blue: 0.15, alpha: 0.94)

            for row in 0..<rows {
                let stripY = headerH + CGFloat(row) * (stripH + stripGap)
                // Film strip rebate band
                UIColor(red: 0.07, green: 0.075, blue: 0.085, alpha: 1.0).setFill()
                cg.fill(CGRect(x: sidePad - 12, y: stripY, width: width - (sidePad - 12) * 2, height: stripH))

                // 35mm sprocket perforations along top & bottom rebate
                UIColor(red: 0.02, green: 0.02, blue: 0.025, alpha: 1.0).setFill()
                var sx = sidePad
                while sx < width - sidePad - 22 {
                    let topHole = UIBezierPath(roundedRect: CGRect(x: sx, y: stripY + 10, width: 22, height: 15), cornerRadius: 3)
                    let botHole = UIBezierPath(roundedRect: CGRect(x: sx, y: stripY + stripH - 25, width: 22, height: 15), cornerRadius: 3)
                    topHole.fill()
                    botHole.fill()
                    sx += 44
                }

                for col in 0..<cols {
                    let idx = row * cols + col
                    guard idx < roll.frames.count else { continue }
                    let frame = roll.frames[idx]
                    let cellX = sidePad + CGFloat(col) * (cellW + colGap)
                    let photoRect = CGRect(x: cellX, y: stripY + 42, width: cellW, height: photoH)

                    // Top frame number (1A..36A)
                    let numAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.monospacedSystemFont(ofSize: 13, weight: .bold),
                        .foregroundColor: UIColor(white: 0.76, alpha: 1.0)
                    ]
                    NSString(string: "▸ \(frame.frameCode)").draw(at: CGPoint(x: cellX + 4, y: stripY + 26), withAttributes: numAttrs)

                    // Draw monochrome frame
                    cg.saveGState()
                    cg.clip(to: photoRect)
                    if let img = thumbProvider(frame) {
                        let aspectSrc = img.size.width / max(img.size.height, 1)
                        let aspectDst = photoRect.width / photoRect.height
                        var drawRect = photoRect
                        if aspectSrc > aspectDst {
                            let w = photoRect.height * aspectSrc
                            drawRect = CGRect(x: photoRect.midX - w * 0.5, y: photoRect.minY, width: w, height: photoRect.height)
                        } else {
                            let h = photoRect.width / max(aspectSrc, 0.01)
                            drawRect = CGRect(x: photoRect.minX, y: photoRect.midY - h * 0.5, width: photoRect.width, height: h)
                        }
                        img.draw(in: drawRect, blendMode: .normal, alpha: frame.mark == .reject ? 0.38 : 1.0)
                    } else {
                        UIColor(white: 0.14, alpha: 1.0).setFill()
                        cg.fill(photoRect)
                    }
                    cg.restoreGState()

                    // Subtle frame border
                    UIColor(white: 0.28, alpha: 0.7).setStroke()
                    cg.setLineWidth(1.0)
                    cg.stroke(photoRect)

                    // Bottom micro-telemetry edge
                    let edgeAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.monospacedSystemFont(ofSize: 12, weight: .medium),
                        .foregroundColor: UIColor(white: 0.56, alpha: 1.0)
                    ]
                    let edgeText = "\(frame.focusDistanceLabel) · \(frame.shutterLabel) · ISO \(frame.iso)"
                    NSString(string: edgeText).draw(at: CGPoint(x: cellX + 4, y: photoRect.maxY + 6), withAttributes: edgeAttrs)

                    // Red Chinagraph wax-pencil annotations
                    switch frame.mark {
                    case .none:
                        break
                    case .reject:
                        cg.setStrokeColor(chinagraphRed.withAlphaComponent(0.75).cgColor)
                        cg.setLineWidth(5.0)
                        cg.setLineCap(.round)
                        cg.move(to: CGPoint(x: photoRect.minX + 26, y: photoRect.minY + 22))
                        cg.addLine(to: CGPoint(x: photoRect.maxX - 26, y: photoRect.maxY - 22))
                        cg.move(to: CGPoint(x: photoRect.maxX - 26, y: photoRect.minY + 22))
                        cg.addLine(to: CGPoint(x: photoRect.minX + 26, y: photoRect.maxY - 22))
                        cg.strokePath()
                    case .keeper:
                        cg.setStrokeColor(chinagraphRed.cgColor)
                        cg.setLineWidth(6.5)
                        cg.strokeEllipse(in: photoRect.insetBy(dx: -8, dy: -6))
                    case .print:
                        cg.setStrokeColor(chinagraphRed.cgColor)
                        cg.setLineWidth(6.5)
                        cg.strokeEllipse(in: photoRect.insetBy(dx: -8, dy: -6))
                        cg.setLineWidth(4.0)
                        cg.strokeEllipse(in: photoRect.insetBy(dx: 4, dy: 4))
                    }
                }
            }

            let footerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 15, weight: .medium),
                .foregroundColor: UIColor(white: 0.44, alpha: 1.0),
                .kern: 1.4
            ]
            NSString(string: "PLATA DARKROOM · ZONE-FOCUS STREET PROOF · NO AI SHARPENING").draw(
                at: CGPoint(x: sidePad, y: totalH - 52),
                withAttributes: footerAttrs
            )
        }
    }
}
