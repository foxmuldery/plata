import SwiftUI

extension FilmStock {
    /// Standard ISO / DIN film speed marking engraved on physical 35mm cartons.
    var isoDINStamp: String {
        switch iso {
        case 50:   return "ISO 50/18°"
        case 100:  return "ISO 100/21°"
        case 125:  return "ISO 125/22°"
        case 200:  return "ISO 200/24°"
        case 250:  return "ISO 250/25°"
        case 400:  return "ISO 400/27°"
        case 640:  return "ISO 640/29°"
        case 1600: return "ISO 1600/33°"
        case 3200: return "ISO 3200/36°"
        default:   return "ISO \(iso)"
        }
    }

    var batchCode: String {
        switch id {
        case "mono_m":           return "M-125"
        case "street_hc":        return "HC-400"
        case "instant_600":      return "IN-640"
        case "frost_100":        return "F-100"
        case "pan_50":           return "P-050"
        case "ortho_100":        return "O-100"
        case "street_400":       return "S-400"
        case "cine_250":         return "C-250"
        case "noir_1600":        return "N-1600"
        case "grit_3200":        return "G-3200"
        case "infra_400":        return "IR-400"
        case "deep_sky_r25":     return "R-250"
        case "selenium_gallery": return "SL-100"
        case "warm_baryta":      return "WB-200"
        case "high_key_air":     return "HK-100"
        default:                 return "LAB-01"
        }
    }

    var emulsionTag: String {
        switch id {
        case "mono_m":           return "BARE MONO"
        case "street_hc":        return "HI-CONTRAST"
        case "instant_600":      return "INSTANT B&W"
        case "frost_100":        return "SILVER FROST"
        case "pan_50":           return "FINE SILVER"
        case "ortho_100":        return "ORTHOCHROMATIC"
        case "street_400":       return "REPORTAGE"
        case "cine_250":         return "MOTION NEG"
        case "noir_1600":        return "NIGHT PUSH +2"
        case "grit_3200":        return "COARSE GRAIN"
        case "infra_400":        return "INFRARED 720"
        case "deep_sky_r25":     return "DEEP RED R25"
        case "selenium_gallery": return "SELENIUM TONE"
        case "warm_baryta":      return "WARM BARYTA"
        case "high_key_air":     return "HIGH KEY AIR"
        default:                 return "CUSTOM LAB"
        }
    }

    /// Studio-rendered 3D 35mm paperboard film box + ANSI/ISO 1007 DX-coded metal canister asset name.
    var studioBoxAssetName: String {
        switch id {
        case "mono_m":           return "film_box_mono_m"
        case "street_hc":        return "film_box_street_hc"
        case "instant_600":      return "film_box_instant_600"
        case "frost_100":        return "film_box_frost_100"
        case "pan_50":           return "film_box_pan_50"
        case "ortho_100":        return "film_box_ortho_100"
        case "street_400":       return "film_box_street_400"
        case "cine_250":         return "film_box_cine_250"
        case "noir_1600":        return "film_box_noir_1600"
        case "grit_3200":        return "film_box_grit_3200"
        case "infra_400":        return "film_box_infra_400"
        case "deep_sky_r25":     return "film_box_deep_sky_r25"
        case "selenium_gallery": return "film_box_selenium_gallery"
        case "warm_baryta":      return "film_box_warm_baryta"
        case "high_key_air":     return "film_box_high_key_air"
        default:                 return "film_box_custom_lab"
        }
    }
}

/// Studio-lit 3D 35mm silver-halide film box & ANSI/ISO 1007 DX-coded metal canister vitrine.
/// Every built-in preset displays its expressive fine-art photographic carton, printed 5-step
/// tonal side panel, and bit-accurate conductive silver/black DX ISO matrix.
struct FilmBoxArtView: View {
    let stock: FilmStock
    var compact: Bool = false

    private static let studioMat = Color(red: 22.0 / 255.0, green: 23.0 / 255.0, blue: 27.0 / 255.0)

    var body: some View {
        ZStack {
            Self.studioMat

            Image(stock.studioBoxAssetName)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)

            // Stamp custom recipe title & vernier offsets onto the pasted cream lab specimen sticker
            if stock.isCustom {
                GeometryReader { geo in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(stock.code)
                            .font(.system(size: compact ? 6.5 : 7.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(white: 0.14))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        Text(String(format: "H%+.0f S%+.0f G%+.0f", stock.params.highlights, stock.params.shadows, stock.params.grade))
                            .font(.system(size: compact ? 5.0 : 5.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(white: 0.36))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(width: geo.size.width * 0.27, alignment: .leading)
                    .rotationEffect(.degrees(-2.5))
                    .position(x: geo.size.width * 0.45, y: geo.size.height * 0.42)
                }
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.14), Color.white.opacity(0.04), Color.black.opacity(0.45)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.75
                )
        }
        .shadow(color: Color.black.opacity(0.55), radius: 5, x: 0, y: 3)
    }
}

/// Deterministic 9-zone silver-gelatin sensitometric tonal preview strip (Zone I -> Zone IX)
/// evaluated directly via the exact Log-Richards H&D curve + 3-zone paper toning math
/// mirrored from MonochromeShaders.metal.
struct TonalZoneStrip: View {
    let params: DarkroomRecipeParams

    /// Exact exposure steps from Zone I (-4 EV) through Zone IX (+4 EV) around 18% gray.
    private let zoneLinearExposures: [Float] = [
        0.18 * pow(2.0, -4.0), // Zone I
        0.18 * pow(2.0, -3.0), // Zone II
        0.18 * pow(2.0, -2.0), // Zone III
        0.18 * pow(2.0, -1.0), // Zone IV
        0.18,                  // Zone V
        0.18 * pow(2.0,  1.0), // Zone VI
        0.18 * pow(2.0,  2.0), // Zone VII
        0.18 * pow(2.0,  3.0), // Zone VIII
        0.18 * pow(2.0,  4.0)  // Zone IX
    ]

    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(Array(zoneLinearExposures.enumerated()), id: \.offset) { _, linearL in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(zoneColor(for: linearL))
            }
        }
        .frame(height: 9)
        .padding(1.5)
        .background(Color.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 0.5)
        }
    }

    private func zoneColor(for linearExposure: Float) -> Color {
        let yHD = SensitometryMath.evalHDCurve(linearExposure: linearExposure, params: params)
        let rgb = SensitometryMath.applyPaperToning(ySRGB: yHD, toning: params.toning)
        return Color(red: Double(rgb.x), green: Double(rgb.y), blue: Double(rgb.z))
    }
}
