import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import SwiftUI
import UIKit
import Vision

/// Compact (~90–120 byte), 100% offline cross-platform film recipe payload shared identically
/// between Ag47 iOS and Ag47 Android via QR PNG, `Ag47-R1:...` short codes (plus legacy `PLATA-R1:` / `PLATA1:` decode), and `plata://recipe?d=...`.
struct PlataRecipePayload: Codable, Equatable, Sendable, Identifiable {
    var id: String { "\(v)_\(b)_\(n)_\(h)_\(s)_\(g)_\(r)_\(f)_\(t)_\(c)_\(m)" }
    var v: Int = 1
    var n: String          // Recipe display name (up to 18 chars)
    var b: String          // Base built-in stock ID (e.g. "street_400")
    var h: Float           // Highlights (-5.0..+5.0)
    var s: Float           // Shadows (-5.0..+5.0)
    var g: Float           // Grade (-5.0..+5.0)
    var r: Float           // Grain (-5.0..+5.0)
    var f: String          // OpticalColorFilter rawValue ("OFF"/"Y2"/"O2"/"R25"/"G11")
    var t: String          // PaperToning rawValue ("SILVER"/"SELENIUM"/"WARM")
    var c: String          // DarkroomChemistryMode rawValue ("STD"/"2-BATH"/"2-TRAY"/"SPLIT")
    var m: String          // PrintMatStyle short code ("FULL"/"MAT"/"CARRIER")

    static let codePrefix = "Ag47-R1:"
    static let urlPrefix = "plata://recipe?d="

    init(
        name: String,
        baseStockId: String,
        filter: OpticalColorFilter,
        params: DarkroomRecipeParams
    ) {
        let validBase = FilmStock.builtInStocks.contains(where: { $0.id == baseStockId })
            ? baseStockId
            : Self.inferBaseStockId(from: params)
        self.v = 1
        self.n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(18))
        self.b = validBase
        self.h = (min(max(params.highlights, -5.0), 5.0) * 10).rounded() / 10
        self.s = (min(max(params.shadows, -5.0), 5.0) * 10).rounded() / 10
        self.g = (min(max(params.grade, -5.0), 5.0) * 10).rounded() / 10
        self.r = (min(max(params.grain, -5.0), 5.0) * 10).rounded() / 10
        self.f = filter.rawValue
        self.t = params.toning.rawValue
        self.c = params.chemistryMode.rawValue
        switch params.effectiveMatStyle {
        case .fullBleed:    self.m = "FULL"
        case .museumMat:    self.m = "MAT"
        case .filedCarrier: self.m = "CARRIER"
        case .filmStrip:    self.m = "FILMSTRIP"
        case .obsidianMat:  self.m = "OBSIDIAN"
        case .doubleRule:   self.m = "DOUBLERULE"
        case .instantPlate: self.m = "INSTANT"
        }
    }

    static func inferBaseStockId(from params: DarkroomRecipeParams) -> String {
        if params.spectralProfileIndex == -2 {
            return "infra_400"
        }
        // Match against current 8 physical stocks by optical/grain fingerprint (exact match = 0.0)
        var bestId = "street_400"
        var bestScore: Float = .greatestFiniteMagnitude
        for stock in FilmStock.builtInStocks {
            let p = stock.params
            let score = abs(p.filmWeightR - params.filmWeightR) * 2.0
                + abs(p.filmWeightG - params.filmWeightG) * 2.0
                + abs(p.filmWeightB - params.filmWeightB) * 2.0
                + abs(p.grainStrength - params.grainStrength) * 8.0
                + abs(p.grainMorphology - params.grainMorphology)
                + abs(p.baseContrast - params.baseContrast) * 0.6
                + abs(p.halationGlow - params.halationGlow) * 1.2
            if score < bestScore {
                bestScore = score
                bestId = stock.id
            }
        }
        if bestScore < 0.35 {
            return bestId
        }
        let idx = params.spectralProfileIndex
        if idx >= 0, idx < SpectralAtlasLookup.stockIds.count {
            return SpectralAtlasLookup.stockIds[idx]
        }
        return bestId
    }

    var resolvedBaseStock: FilmStock {
        FilmStock.findByIdIncludingLegacy(b) ?? FilmStock.builtInStocks.first(where: { $0.id == "street_400" }) ?? FilmStock.builtInStocks[0]
    }

    var resolvedFilter: OpticalColorFilter {
        OpticalColorFilter(rawValue: f.uppercased()) ?? .off
    }

    var resolvedToning: PaperToning {
        PaperToning(rawValue: t.uppercased()) ?? .silver
    }

    var resolvedChemistry: DarkroomChemistryMode {
        DarkroomChemistryMode(rawValue: c.uppercased()) ?? .standard
    }

    var resolvedMatStyle: PrintMatStyle {
        switch m.uppercased() {
        case "MAT", "卡纸", "画廊白卡": return .museumMat
        case "CARRIER", "黑框", "手工锉边": return .filedCarrier
        case "FILMSTRIP", "135 齿孔": return .filmStrip
        case "OBSIDIAN", "暗房黑卡": return .obsidianMat
        case "DOUBLERULE", "典藏双线": return .doubleRule
        case "INSTANT", "拍立得": return .instantPlate
        default: return .fullBleed
        }
    }

    var displayTitle: String {
        n.isEmpty ? "\(resolvedBaseStock.code) LAB" : n
    }

    /// Reconstructs full photochemical DarkroomRecipeParams from the compact wire payload.
    func toDarkroomParams() -> DarkroomRecipeParams {
        var p = resolvedBaseStock.params
        p.highlights = min(max(h, -5.0), 5.0)
        p.shadows = min(max(s, -5.0), 5.0)
        p.grade = min(max(g, -5.0), 5.0)
        p.grain = min(max(r, -5.0), 5.0)
        p.defaultFilter = resolvedFilter
        p.toning = resolvedToning
        p.chemistryMode = resolvedChemistry
        p.matStyle = resolvedMatStyle
        p.addDarkroomBorder = (resolvedMatStyle != .fullBleed)
        return p
    }
}

enum RecipeShareCodec {
    private static let qrRenderContext = CIContext(options: [.useSoftwareRenderer: false])

    enum CodecError: LocalizedError {
        case invalidPayload
        case unsupportedVersion(Int)
        case qrNotFoundInImage

        var errorDescription: String? {
            switch self {
            case .invalidPayload:
                return "未识别到有效的 Ag47 胶片配方口令或二维码"
            case .unsupportedVersion(let ver):
                return "配方版本 v\(ver) 需要更新 Ag47 后导入"
            case .qrNotFoundInImage:
                return "图片中未检测到 Ag47 配方二维码，请确认二维码清晰完整"
            }
        }
    }

    /// Encodes a recipe into URL-safe Base64 without padding.
    static func encodeToken(_ payload: PlataRecipePayload) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(payload) else { return "" }
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Short plain-text code suitable for Xiaohongshu / WeChat / IG captions (`Ag47-R1:...`).
    static func encodeShortCode(_ payload: PlataRecipePayload) -> String {
        PlataRecipePayload.codePrefix + encodeToken(payload)
    }

    /// Offline deep-link URI encoded inside QR codes (`plata://recipe?d=...`).
    static func encodeDeepLink(_ payload: PlataRecipePayload) -> String {
        PlataRecipePayload.urlPrefix + encodeToken(payload)
    }

    /// Extracts and decodes an `Ag47-R1:...` (or legacy `PLATA-R1:...` / `PLATA1:...`) code or
    /// `plata://recipe?d=...` / `ag47://recipe?d=...` link from arbitrary text
    /// (including multi-line social media captions with hashtags and emojis).
    static func decode(from rawText: String) throws -> PlataRecipePayload {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw CodecError.invalidPayload }

        var token: String?

        // 1. Try URL parsing first (`plata://recipe?d=...` or `ag47://recipe?d=...`)
        if let urlRange = trimmed.range(of: #"(?:ag47|plata)://recipe\?d=[A-Za-z0-9_\-]+"#, options: [.regularExpression, .caseInsensitive]) {
            let matched = String(trimmed[urlRange])
            if let comps = URLComponents(string: matched),
               let d = comps.queryItems?.first(where: { $0.name == "d" })?.value {
                token = d
            }
        }

        // 2. Try `Ag47-R1:<token>` (or legacy `PLATA-R1:<token>` / `PLATA1:<token>`) extraction from social captions
        if token == nil,
           let codeRange = trimmed.range(of: #"(?:Ag47-R1|PLATA-R1|PLATA1):[A-Za-z0-9_\-]+"#, options: .regularExpression) {
            let matched = String(trimmed[codeRange])
            if let colonIdx = matched.firstIndex(of: ":") {
                token = String(matched[matched.index(after: colonIdx)...])
            }
        }

        // 3. Fallback: accept raw base64url token directly
        if token == nil,
           trimmed.range(of: #"^[A-Za-z0-9_\-]{20,}$"#, options: .regularExpression) != nil {
            token = trimmed
        }

        guard let cleanToken = token else { throw CodecError.invalidPayload }

        var b64 = cleanToken
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem != 0 {
            b64 += String(repeating: "=", count: 4 - rem)
        }
        guard let data = Data(base64Encoded: b64) else { throw CodecError.invalidPayload }
        let payload = try JSONDecoder().decode(PlataRecipePayload.self, from: data)
        guard payload.v <= 1 else { throw CodecError.unsupportedVersion(payload.v) }
        return payload
    }

    /// Generates a razor-sharp nearest-neighbor QR UIImage using native CoreImage (0 third-party deps).
    static func generateQRCodeImage(for payload: PlataRecipePayload, size: CGFloat = 320) -> UIImage? {
        let text = encodeDeepLink(payload)
        guard let data = text.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }

        let extent = output.extent.integral
        guard extent.width > 0, extent.height > 0 else { return nil }
        let scale = max(1.0, floor(size / max(extent.width, extent.height)))
        let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = qrRenderContext.createCGImage(transformed, from: transformed.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Decodes a PLATA recipe QR code directly from a gallery screenshot or recipe card PNG
    /// using Apple Vision (`VNDetectBarcodesRequest`) with CoreImage `CIDetector` fallback.
    static func decodeFromImage(_ image: UIImage) throws -> PlataRecipePayload {
        guard let cgImage = normalizedCGImage(image) else {
            throw CodecError.qrNotFoundInImage
        }

        var candidateStrings: [String] = []

        // Primary: Vision framework barcode detector (handles rotated / screenshot cards robustly)
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        if (try? handler.perform([request])) != nil,
           let results = request.results {
            for obs in results {
                if let str = obs.payloadStringValue {
                    candidateStrings.append(str)
                }
            }
        }

        // Secondary fallback: CoreImage high-accuracy QR detector
        if candidateStrings.isEmpty {
            let ciImg = CIImage(cgImage: cgImage)
            let detector = CIDetector(
                ofType: CIDetectorTypeQRCode,
                context: nil,
                options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
            )
            if let features = detector?.features(in: ciImg) as? [CIQRCodeFeature] {
                for feat in features {
                    if let str = feat.messageString {
                        candidateStrings.append(str)
                    }
                }
            }
        }

        for str in candidateStrings {
            if let decoded = try? decode(from: str) {
                return decoded
            }
        }
        throw CodecError.qrNotFoundInImage
    }

    private static func normalizedCGImage(_ image: UIImage) -> CGImage? {
        if image.imageOrientation == .up, let cg = image.cgImage { return cg }
        let pxSize = CGSize(
            width: max(1, (image.size.width * image.scale).rounded()),
            height: max(1, (image.size.height * image.scale).rounded())
        )
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: pxSize, format: fmt)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: pxSize))
        }.cgImage
    }
}

/// Renders the museum-grade German Precision Optical Darkroom Recipe Card (1440×1920 3:4, 16px MCU aligned).
/// Designed as Image #2 in Xiaohongshu's Dual-Image Flow (Photo #1 clean print + Photo #2 Recipe Card)
/// so photographers can share exact sensitometric parameters + offline QR without defacing Photo #1.
enum DarkroomRecipeCardRenderer {
    static func renderCard(
        payload: PlataRecipePayload,
        previewPrint: UIImage?,
        cardWidth: Int = 1440,
        cardHeight: Int = 1920
    ) -> UIImage {
        let size = CGSize(width: cardWidth, height: cardHeight)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1.0
        fmt.preferredRange = .standard
        let renderer = UIGraphicsImageRenderer(size: size, format: fmt)
        let params = payload.toDarkroomParams()
        let baseStock = payload.resolvedBaseStock
        let filter = payload.resolvedFilter

        return renderer.image { ctx in
            let cg = ctx.cgContext
            let designSize = CGSize(width: 1440, height: 1920)
            let scale = min(size.width / designSize.width, size.height / designSize.height)
            let offsetX = (size.width - designSize.width * scale) * 0.5
            let offsetY = (size.height - designSize.height * scale) * 0.5

            // All card elements use the same 1440×1920 design coordinates; smaller previews
            // are a uniform downscale of that composition rather than a clipped full-size layout.
            UIColor(red: 19.0 / 255.0, green: 20.0 / 255.0, blue: 23.0 / 255.0, alpha: 1.0).setFill()
            cg.fill(CGRect(origin: .zero, size: size))
            cg.saveGState()
            cg.translateBy(x: offsetX, y: offsetY)
            cg.scaleBy(x: scale, y: scale)

            let w = designSize.width
            let h = designSize.height
            let pad: CGFloat = 88

            // 1. Matte anodized charcoal archival plate (#131417)
            // Subtle machined outer hairline frame
            let outerFrame = CGRect(x: 40, y: 40, width: w - 80, height: h - 80)
            cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.14).cgColor)
            cg.setLineWidth(2.0)
            cg.stroke(outerFrame)

            // 2. Top Archival Header (Crimson Pilot Dot + PLATA + DARKROOM RECIPE SHEET)
            let dotRect = CGRect(x: pad, y: 92, width: 22, height: 22)
            UIColor(red: 200.0 / 255.0, green: 35.0 / 255.0, blue: 44.0 / 255.0, alpha: 1.0).setFill()
            cg.fillEllipse(in: dotRect)

            drawText(
                "Ag47  ·  DARKROOM RECIPE SHEET",
                at: CGPoint(x: pad + 38, y: 88),
                font: .monospacedSystemFont(ofSize: 28, weight: .bold),
                color: UIColor(white: 0.90, alpha: 1.0),
                kern: 3.5
            )

            drawText(
                "35mm SILVER-HALIDE",
                at: CGPoint(x: w - pad - 310, y: 92),
                font: .monospacedSystemFont(ofSize: 22, weight: .medium),
                color: UIColor(white: 0.56, alpha: 1.0),
                kern: 2.0
            )

            drawHorizontalRule(cg, y: 152, x0: pad, x1: w - pad, alpha: 0.16)

            // 3. Recipe Title & Base Emulsion Identification
            drawText(
                payload.displayTitle.uppercased(),
                at: CGPoint(x: pad, y: 184),
                font: .systemFont(ofSize: 58, weight: .bold),
                color: UIColor(white: 0.97, alpha: 1.0),
                kern: 1.2
            )

            drawText(
                "BASE EMULSION · \(baseStock.code) (ISO \(baseStock.iso))  ·  \(baseStock.displayName)",
                at: CGPoint(x: pad, y: 262),
                font: .monospacedSystemFont(ofSize: 24, weight: .medium),
                color: UIColor(white: 0.66, alpha: 1.0),
                kern: 1.0
            )

            // 4. Center Hero Row: Left Preview Contact Print | Right Real H&D Sensitometric Curve
            let heroTop: CGFloat = 336
            let heroH: CGFloat = 560
            let leftW: CGFloat = 460
            let gap: CGFloat = 42
            let rightX = pad + leftW + gap
            let rightW = w - pad - rightX

            // Left: Contact Print Preview Well
            let previewWell = CGRect(x: pad, y: heroTop, width: leftW, height: heroH)
            UIColor(red: 12.0 / 255.0, green: 13.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0).setFill()
            cg.fill(previewWell)
            cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.16).cgColor)
            cg.setLineWidth(1.8)
            cg.stroke(previewWell)

            if let thumb = previewPrint {
                let insetRect = previewWell.insetBy(dx: 22, dy: 22)
                drawAspectFitImage(thumb, in: insetRect, cg: cg)
            } else {
                drawText(
                    "CONTACT\nPRINT",
                    at: CGPoint(x: previewWell.midX - 75, y: previewWell.midY - 36),
                    font: .monospacedSystemFont(ofSize: 26, weight: .semibold),
                    color: UIColor(white: 0.40, alpha: 1.0),
                    kern: 2.0
                )
            }

            // Right: Mathematically Plotted H&D Characteristic Curve
            let curveWell = CGRect(x: rightX, y: heroTop, width: rightW, height: heroH)
            drawHDCurveBox(cg: cg, rect: curveWell, params: params, stockCode: baseStock.code)

            // 5. Optical & Chemical Architecture Row (4 Machined Telemetry Tiles)
            let tileTop: CGFloat = heroTop + heroH + 46
            let tileGap: CGFloat = 24
            let tileW = (w - pad * 2 - tileGap * 3) / 4.0
            let tileH: CGFloat = 138

            let archTiles: [(String, String, String, UIColor)] = [
                ("FILTER", filter.rawValue, filter.localizedTitle, filter == .off ? UIColor(white: 0.72, alpha: 1) : UIColor(red: 0.96, green: 0.78, blue: 0.36, alpha: 1)),
                ("CHEMISTRY", payload.resolvedChemistry.rawValue, payload.resolvedChemistry.shortZh + "显影", UIColor(white: 0.92, alpha: 1)),
                ("TONING", payload.resolvedToning.rawValue, payload.resolvedToning.localizedTitle + "相纸", UIColor(white: 0.92, alpha: 1)),
                ("MOUNT", payload.m, payload.resolvedMatStyle.rawValue + "装裱", UIColor(white: 0.86, alpha: 1))
            ]

            for (idx, item) in archTiles.enumerated() {
                let x = pad + CGFloat(idx) * (tileW + tileGap)
                let rect = CGRect(x: x, y: tileTop, width: tileW, height: tileH)
                drawTelemetryTile(cg: cg, rect: rect, label: item.0, value: item.1, sub: item.2, valueColor: item.3)
            }

            // 6. Darkroom Vernier Telemetry Matrix (-5.0 .. +5.0 Engraved Bars)
            let vernierTop: CGFloat = tileTop + tileH + 46
            let vernierH: CGFloat = 344
            let vernierWell = CGRect(x: pad, y: vernierTop, width: w - pad * 2, height: vernierH)
            UIColor(red: 14.0 / 255.0, green: 15.0 / 255.0, blue: 18.0 / 255.0, alpha: 1.0).setFill()
            cg.fill(vernierWell)
            cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.14).cgColor)
            cg.setLineWidth(1.5)
            cg.stroke(vernierWell)

            let rows: [(String, String, Float)] = [
                ("HIGHLIGHTS", "高光调节", payload.h),
                ("SHADOWS", "低光调节", payload.s),
                ("GRADE", "反差号数", payload.g),
                ("GRAIN", "银盐颗粒", payload.r)
            ]
            for (i, row) in rows.enumerated() {
                let ry = vernierTop + 28 + CGFloat(i) * 76
                drawVernierRow(cg: cg, x: pad + 34, y: ry, width: w - pad * 2 - 68, eng: row.0, zh: row.1, value: row.2)
            }

            // 7. Bottom Footer: Offline QR Code Well + Import Instructions + Pure Archival Badge
            let footerTop: CGFloat = vernierTop + vernierH + 48
            drawHorizontalRule(cg, y: footerTop, x0: pad, x1: w - pad, alpha: 0.16)

            let qrBoxSize: CGFloat = 296
            let qrBox = CGRect(x: pad, y: footerTop + 36, width: qrBoxSize, height: qrBoxSize)
            // Museum warm white QR surround so phones scan effortlessly even under low light
            UIColor(red: 244.0 / 255.0, green: 242.0 / 255.0, blue: 238.0 / 255.0, alpha: 1.0).setFill()
            cg.fill(qrBox)

            // Draw at whole pixels per module. Fractional scaling blurs dense codes
            // enough to make some 720px previews unreadable.
            if let qr = RecipeShareCodec.generateQRCodeImage(for: payload, size: 272 * scale) {
                let side = min(qr.size.width, qrBox.width * scale)
                let x = (offsetX + qrBox.midX * scale - side / 2).rounded()
                let y = (offsetY + qrBox.midY * scale - side / 2).rounded()
                cg.saveGState()
                cg.interpolationQuality = .none
                qr.draw(in: CGRect(x: (x - offsetX) / scale, y: (y - offsetY) / scale,
                                   width: side / scale, height: side / scale))
                cg.restoreGState()
            }

            let infoX = pad + qrBoxSize + 48
            drawText(
                "IMPORT INTO Ag47 · 离线扫码复刻",
                at: CGPoint(x: infoX, y: footerTop + 50),
                font: .monospacedSystemFont(ofSize: 28, weight: .bold),
                color: UIColor(white: 0.94, alpha: 1.0),
                kern: 1.5
            )
            drawText(
                "打开 Ag47 → 胶卷清单 → 导入配方 → 相册识码\n直接载入此完整黑白暗房曲线与颗粒参数",
                at: CGPoint(x: infoX, y: footerTop + 104),
                font: .systemFont(ofSize: 25, weight: .regular),
                color: UIColor(white: 0.68, alpha: 1.0),
                kern: 0.4
            )

            // Engraved mono summary pill
            let pillRect = CGRect(x: infoX, y: footerTop + 210, width: w - pad - infoX, height: 56)
            UIColor(red: 28.0 / 255.0, green: 29.0 / 255.0, blue: 33.0 / 255.0, alpha: 1.0).setFill()
            cg.fill(pillRect)
            cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.14).cgColor)
            cg.setLineWidth(1.2)
            cg.stroke(pillRect)

            let compactSummary = String(
                format: "%@ · %@ · H%+.1f S%+.1f G%+.1f GR%+.1f",
                baseStock.code, filter.rawValue, payload.h, payload.s, payload.g, payload.r
            )
            drawText(
                compactSummary,
                at: CGPoint(x: infoX + 20, y: footerTop + 225),
                font: .monospacedSystemFont(ofSize: 21, weight: .semibold),
                color: UIColor(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0, alpha: 1.0),
                kern: 0.6
            )

            drawText(
                "100% OFFLINE RECIPE  ·  ZERO WATERMARK PRINT",
                at: CGPoint(x: infoX, y: footerTop + 294),
                font: .monospacedSystemFont(ofSize: 19, weight: .medium),
                color: UIColor(white: 0.46, alpha: 1.0),
                kern: 1.8
            )
            cg.restoreGState()
        }
    }

    private static func drawHDCurveBox(cg: CGContext, rect: CGRect, params: DarkroomRecipeParams, stockCode: String) {
        UIColor(red: 12.0 / 255.0, green: 13.0 / 255.0, blue: 15.0 / 255.0, alpha: 1.0).setFill()
        cg.fill(rect)
        cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.16).cgColor)
        cg.setLineWidth(1.8)
        cg.stroke(rect)

        drawText(
            "H&D CHARACTERISTIC CURVE",
            at: CGPoint(x: rect.minX + 28, y: rect.minY + 24),
            font: .monospacedSystemFont(ofSize: 21, weight: .bold),
            color: UIColor(white: 0.78, alpha: 1.0),
            kern: 1.6
        )
        drawText(
            "ZONE I – IX",
            at: CGPoint(x: rect.maxX - 165, y: rect.minY + 24),
            font: .monospacedSystemFont(ofSize: 19, weight: .medium),
            color: UIColor(white: 0.46, alpha: 1.0),
            kern: 1.2
        )

        let plot = CGRect(x: rect.minX + 36, y: rect.minY + 76, width: rect.width - 72, height: rect.height - 134)

        // Subtle 8x4 sensitometric grid
        cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.08).cgColor)
        cg.setLineWidth(1.0)
        for col in 0...8 {
            let x = plot.minX + plot.width * CGFloat(col) / 8.0
            cg.move(to: CGPoint(x: x, y: plot.minY))
            cg.addLine(to: CGPoint(x: x, y: plot.maxY))
        }
        for row in 0...4 {
            let y = plot.minY + plot.height * CGFloat(row) / 4.0
            cg.move(to: CGPoint(x: plot.minX, y: y))
            cg.addLine(to: CGPoint(x: plot.maxX, y: y))
        }
        cg.strokePath()

        // Dashed neutral linear reference curve
        cg.saveGState()
        cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.24).cgColor)
        cg.setLineWidth(2.0)
        cg.setLineDash(phase: 0, lengths: [8, 8])
        let refParams = DarkroomRecipeParams.neutralDigitalReference
        let steps = 64
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let ev = -4.0 + t * 8.0 // Zone I (-4 EV) to Zone IX (+4 EV)
            let linExp = 0.18 * pow(2.0, ev)
            let yVal = SensitometryMath.evalHDCurve(linearExposure: linExp, params: refParams)
            let pt = CGPoint(x: plot.minX + CGFloat(t) * plot.width, y: plot.maxY - CGFloat(yVal) * plot.height)
            if i == 0 { cg.move(to: pt) } else { cg.addLine(to: pt) }
        }
        cg.strokePath()
        cg.restoreGState()

        // Active recipe H&D curve (warm silver-white solid)
        cg.saveGState()
        cg.setStrokeColor(UIColor(red: 245.0 / 255.0, green: 236.0 / 255.0, blue: 214.0 / 255.0, alpha: 1.0).cgColor)
        cg.setLineWidth(4.5)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        for i in 0...steps {
            let t = Float(i) / Float(steps)
            let ev = -4.0 + t * 8.0
            let linExp = 0.18 * pow(2.0, ev)
            let yVal = SensitometryMath.evalHDCurve(linearExposure: linExp, params: params)
            let pt = CGPoint(x: plot.minX + CGFloat(t) * plot.width, y: plot.maxY - CGFloat(yVal) * plot.height)
            if i == 0 { cg.move(to: pt) } else { cg.addLine(to: pt) }
        }
        cg.strokePath()

        // Zone V middle-gray crimson calibration marker
        let zoneVY = SensitometryMath.evalHDCurve(linearExposure: 0.18, params: params)
        let zvPt = CGPoint(x: plot.midX, y: plot.maxY - CGFloat(zoneVY) * plot.height)
        UIColor(red: 200.0 / 255.0, green: 35.0 / 255.0, blue: 44.0 / 255.0, alpha: 1.0).setFill()
        cg.fillEllipse(in: CGRect(x: zvPt.x - 7, y: zvPt.y - 7, width: 14, height: 14))
        cg.restoreGState()

        let labels = ["I", "III", "V", "VII", "IX"]
        for (idx, lbl) in labels.enumerated() {
            let x = plot.minX + plot.width * CGFloat(idx) / 4.0 - 10
            drawText(
                lbl,
                at: CGPoint(x: x, y: plot.maxY + 14),
                font: .monospacedSystemFont(ofSize: 18, weight: idx == 2 ? .bold : .regular),
                color: idx == 2 ? UIColor(red: 235.0 / 255.0, green: 74.0 / 255.0, blue: 74.0 / 255.0, alpha: 1.0) : UIColor(white: 0.48, alpha: 1.0),
                kern: 0.5
            )
        }
    }

    private static func drawTelemetryTile(
        cg: CGContext,
        rect: CGRect,
        label: String,
        value: String,
        sub: String,
        valueColor: UIColor
    ) {
        UIColor(red: 24.0 / 255.0, green: 25.0 / 255.0, blue: 29.0 / 255.0, alpha: 1.0).setFill()
        cg.fill(rect)
        cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.14).cgColor)
        cg.setLineWidth(1.4)
        cg.stroke(rect)

        drawText(
            label,
            at: CGPoint(x: rect.minX + 20, y: rect.minY + 18),
            font: .monospacedSystemFont(ofSize: 17, weight: .semibold),
            color: UIColor(white: 0.50, alpha: 1.0),
            kern: 1.4
        )
        drawText(
            value,
            at: CGPoint(x: rect.minX + 20, y: rect.minY + 48),
            font: .monospacedSystemFont(ofSize: 30, weight: .bold),
            color: valueColor,
            kern: 0.8
        )
        drawText(
            sub,
            at: CGPoint(x: rect.minX + 20, y: rect.minY + 94),
            font: .systemFont(ofSize: 20, weight: .regular),
            color: UIColor(white: 0.64, alpha: 1.0),
            kern: 0.2
        )
    }

    private static func drawVernierRow(
        cg: CGContext,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        eng: String,
        zh: String,
        value: Float
    ) {
        drawText(
            eng,
            at: CGPoint(x: x, y: y + 6),
            font: .monospacedSystemFont(ofSize: 22, weight: .bold),
            color: UIColor(white: 0.86, alpha: 1.0),
            kern: 1.4
        )
        drawText(
            zh,
            at: CGPoint(x: x + 178, y: y + 7),
            font: .systemFont(ofSize: 21, weight: .regular),
            color: UIColor(white: 0.54, alpha: 1.0),
            kern: 0.3
        )

        let barX = x + 310
        let barW = width - 440
        let barY = y + 18
        let barRect = CGRect(x: barX, y: barY, width: barW, height: 10)
        UIColor(white: 0.16, alpha: 1.0).setFill()
        cg.fill(barRect)

        // Zero center crimson notch
        let midX = barX + barW * 0.5
        UIColor(red: 200.0 / 255.0, green: 35.0 / 255.0, blue: 44.0 / 255.0, alpha: 0.85).setFill()
        cg.fill(CGRect(x: midX - 1.5, y: barY - 6, width: 3.0, height: 22))

        // Value fill from center
        let norm = CGFloat(min(max(value / 5.0, -1.0), 1.0))
        if abs(norm) > 0.01 {
            let fillX = norm >= 0 ? midX : midX + norm * (barW * 0.5)
            let fillW = abs(norm) * (barW * 0.5)
            UIColor(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0, alpha: 0.92).setFill()
            cg.fill(CGRect(x: fillX, y: barY, width: fillW, height: 10))
        }

        // Machined silver indicator bead
        let knobX = midX + norm * (barW * 0.5)
        UIColor(white: 0.92, alpha: 1.0).setFill()
        cg.fill(CGRect(x: knobX - 5, y: barY - 5, width: 10, height: 20))

        let valStr = String(format: "%+.1f", value)
        drawText(
            valStr,
            at: CGPoint(x: x + width - 98, y: y + 4),
            font: .monospacedSystemFont(ofSize: 26, weight: .bold),
            color: abs(value) > 0.05
                ? UIColor(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0, alpha: 1.0)
                : UIColor(white: 0.54, alpha: 1.0),
            kern: 0.6
        )
    }

    private static func drawAspectFitImage(_ image: UIImage, in rect: CGRect, cg: CGContext) {
        let imgSize = image.size
        guard imgSize.width > 0, imgSize.height > 0 else { return }
        let scale = min(rect.width / imgSize.width, rect.height / imgSize.height)
        let drawW = imgSize.width * scale
        let drawH = imgSize.height * scale
        let drawRect = CGRect(
            x: rect.midX - drawW * 0.5,
            y: rect.midY - drawH * 0.5,
            width: drawW,
            height: drawH
        )
        image.draw(in: drawRect)
        cg.setStrokeColor(UIColor(white: 1.0, alpha: 0.22).cgColor)
        cg.setLineWidth(1.5)
        cg.stroke(drawRect)
    }

    private static func drawHorizontalRule(_ cg: CGContext, y: CGFloat, x0: CGFloat, x1: CGFloat, alpha: CGFloat) {
        cg.setStrokeColor(UIColor(white: 1.0, alpha: alpha).cgColor)
        cg.setLineWidth(1.5)
        cg.move(to: CGPoint(x: x0, y: y))
        cg.addLine(to: CGPoint(x: x1, y: y))
        cg.strokePath()
    }

    private static func drawText(
        _ string: String,
        at point: CGPoint,
        font: UIFont,
        color: UIColor,
        kern: CGFloat
    ) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .kern: kern
        ]
        (string as NSString).draw(at: point, withAttributes: attrs)
    }
}
