import SwiftUI

extension FilmStock {
    /// Standard ISO / DIN film speed marking engraved on physical 35mm cartons.
    var isoDINStamp: String {
        switch iso {
        case 50:   return "ISO 50/18°"
        case 100:  return "ISO 100/21°"
        case 250:  return "ISO 250/25°"
        case 400:  return "ISO 400/27°"
        case 1600: return "ISO 1600/33°"
        case 3200: return "ISO 3200/36°"
        default:   return "ISO \(iso)"
        }
    }

    var batchCode: String {
        switch id {
        case "pan_50":     return "P-050"
        case "ortho_100":  return "O-100"
        case "street_400": return "S-400"
        case "cine_250":   return "C-250"
        case "noir_1600":        return "N-1600"
        case "grit_3200":        return "G-3200"
        case "deep_sky_r25":     return "R-250"
        case "selenium_gallery": return "SL-100"
        case "warm_baryta":      return "WB-200"
        case "high_key_air":     return "HK-100"
        default:                 return "LAB-01"
        }
    }

    var emulsionTag: String {
        switch id {
        case "pan_50":     return "FINE SILVER"
        case "ortho_100":  return "ORTHOCHROMATIC"
        case "street_400": return "REPORTAGE"
        case "cine_250":   return "MOTION NEG"
        case "noir_1600":        return "NIGHT PUSH +2"
        case "grit_3200":        return "COARSE GRAIN"
        case "deep_sky_r25":     return "DEEP RED R25"
        case "selenium_gallery": return "SELENIUM TONE"
        case "warm_baryta":      return "WARM BARYTA"
        case "high_key_air":     return "HIGH KEY AIR"
        default:                 return "CUSTOM LAB"
        }
    }
}

/// Bespoke physical 35mm silver-halide film carton rendered in pure SwiftUI + Canvas.
/// Every stock has its own original German/Swiss industrial box artwork with paperboard fold creases,
/// tuck-flap thumb-notch, 35mm sprocket rail, cassette spool mark, and dual ISO/DIN specs.
struct FilmBoxArtView: View {
    let stock: FilmStock
    var compact: Bool = false

    private struct BoxPalette {
        let board: Color
        let ink: Color
        let mutedInk: Color
        let secondary: Color
        let accent: Color
        let railBg: Color
    }

    private var palette: BoxPalette {
        switch stock.id {
        case "pan_50":
            return BoxPalette(
                board: Color(red: 232.0 / 255.0, green: 228.0 / 255.0, blue: 220.0 / 255.0),     // Archival Ivory
                ink: Color(red: 23.0 / 255.0, green: 25.0 / 255.0, blue: 29.0 / 255.0),          // Graphite
                mutedInk: Color(red: 92.0 / 255.0, green: 96.0 / 255.0, blue: 104.0 / 255.0),
                secondary: Color(red: 149.0 / 255.0, green: 155.0 / 255.0, blue: 163.0 / 255.0), // Steel Silver
                accent: PlataColors.crimsonAccent,
                railBg: Color(red: 26.0 / 255.0, green: 28.0 / 255.0, blue: 32.0 / 255.0)
            )
        case "ortho_100":
            return BoxPalette(
                board: Color(red: 28.0 / 255.0, green: 45.0 / 255.0, blue: 64.0 / 255.0),         // Deep Cobalt Slate
                ink: Color(red: 240.0 / 255.0, green: 235.0 / 255.0, blue: 225.0 / 255.0),       // Chalk Cream
                mutedInk: Color(red: 166.0 / 255.0, green: 184.0 / 255.0, blue: 202.0 / 255.0),
                secondary: Color(red: 121.0 / 255.0, green: 146.0 / 255.0, blue: 170.0 / 255.0), // Soft Mist
                accent: Color(red: 122.0 / 255.0, green: 178.0 / 255.0, blue: 148.0 / 255.0),    // Ortho Green band
                railBg: Color(red: 16.0 / 255.0, green: 27.0 / 255.0, blue: 40.0 / 255.0)
            )
        case "street_400":
            return BoxPalette(
                board: Color(red: 26.0 / 255.0, green: 27.0 / 255.0, blue: 31.0 / 255.0),         // Matte Charcoal
                ink: Color(red: 236.0 / 255.0, green: 238.0 / 255.0, blue: 242.0 / 255.0),       // Satin Aluminum
                mutedInk: Color(red: 152.0 / 255.0, green: 157.0 / 255.0, blue: 166.0 / 255.0),
                secondary: Color(red: 214.0 / 255.0, green: 217.0 / 255.0, blue: 223.0 / 255.0),
                accent: PlataColors.crimsonAccent,
                railBg: Color(red: 14.0 / 255.0, green: 15.0 / 255.0, blue: 18.0 / 255.0)
            )
        case "cine_250":
            return BoxPalette(
                board: Color(red: 22.0 / 255.0, green: 37.0 / 255.0, blue: 41.0 / 255.0),         // Deep Slate Petrol
                ink: Color(red: 207.0 / 255.0, green: 214.0 / 255.0, blue: 220.0 / 255.0),       // Tungsten Silver
                mutedInk: Color(red: 136.0 / 255.0, green: 155.0 / 255.0, blue: 162.0 / 255.0),
                secondary: Color(red: 107.0 / 255.0, green: 104.0 / 255.0, blue: 122.0 / 255.0), // Selenium Slate
                accent: Color(red: 170.0 / 255.0, green: 186.0 / 255.0, blue: 204.0 / 255.0),
                railBg: Color(red: 12.0 / 255.0, green: 22.0 / 255.0, blue: 25.0 / 255.0)
            )
        case "noir_1600":
            return BoxPalette(
                board: Color(red: 12.0 / 255.0, green: 13.0 / 255.0, blue: 16.0 / 255.0),         // Obsidian Black
                ink: Color(red: 242.0 / 255.0, green: 243.0 / 255.0, blue: 245.0 / 255.0),       // Titanium White
                mutedInk: Color(red: 148.0 / 255.0, green: 152.0 / 255.0, blue: 160.0 / 255.0),
                secondary: Color(red: 46.0 / 255.0, green: 48.0 / 255.0, blue: 56.0 / 255.0),
                accent: PlataColors.crimsonAccent,
                railBg: Color(red: 7.0 / 255.0, green: 7.0 / 255.0, blue: 9.0 / 255.0)
            )
        case "grit_3200":
            return BoxPalette(
                board: Color(red: 54.0 / 255.0, green: 56.0 / 255.0, blue: 62.0 / 255.0),         // Raw Concrete
                ink: Color(red: 242.0 / 255.0, green: 243.0 / 255.0, blue: 245.0 / 255.0),
                mutedInk: Color(red: 185.0 / 255.0, green: 189.0 / 255.0, blue: 196.0 / 255.0),
                secondary: Color(red: 18.0 / 255.0, green: 19.0 / 255.0, blue: 22.0 / 255.0),
                accent: PlataColors.crimsonAccent,
                railBg: Color(red: 16.0 / 255.0, green: 17.0 / 255.0, blue: 20.0 / 255.0)
            )
        case "deep_sky_r25":
            return BoxPalette(
                board: Color(red: 146.0 / 255.0, green: 24.0 / 255.0, blue: 32.0 / 255.0),       // Deep Ruby R25 Glass
                ink: Color(red: 248.0 / 255.0, green: 246.0 / 255.0, blue: 242.0 / 255.0),
                mutedInk: Color(red: 235.0 / 255.0, green: 198.0 / 255.0, blue: 198.0 / 255.0),
                secondary: Color(red: 18.0 / 255.0, green: 16.0 / 255.0, blue: 18.0 / 255.0),
                accent: Color(red: 248.0 / 255.0, green: 246.0 / 255.0, blue: 242.0 / 255.0),
                railBg: Color(red: 20.0 / 255.0, green: 12.0 / 255.0, blue: 14.0 / 255.0)
            )
        case "selenium_gallery":
            return BoxPalette(
                board: Color(red: 31.0 / 255.0, green: 27.0 / 255.0, blue: 39.0 / 255.0),        // Archival Selenium Plum
                ink: Color(red: 236.0 / 255.0, green: 234.0 / 255.0, blue: 240.0 / 255.0),
                mutedInk: Color(red: 174.0 / 255.0, green: 168.0 / 255.0, blue: 186.0 / 255.0),
                secondary: Color(red: 158.0 / 255.0, green: 152.0 / 255.0, blue: 174.0 / 255.0),
                accent: Color(red: 212.0 / 255.0, green: 196.0 / 255.0, blue: 162.0 / 255.0),
                railBg: Color(red: 16.0 / 255.0, green: 14.0 / 255.0, blue: 21.0 / 255.0)
            )
        case "warm_baryta":
            return BoxPalette(
                board: Color(red: 58.0 / 255.0, green: 46.0 / 255.0, blue: 37.0 / 255.0),        // Espresso Chlorobromide
                ink: Color(red: 246.0 / 255.0, green: 239.0 / 255.0, blue: 226.0 / 255.0),
                mutedInk: Color(red: 208.0 / 255.0, green: 192.0 / 255.0, blue: 172.0 / 255.0),
                secondary: Color(red: 232.0 / 255.0, green: 214.0 / 255.0, blue: 184.0 / 255.0),
                accent: Color(red: 224.0 / 255.0, green: 148.0 / 255.0, blue: 62.0 / 255.0),     // O2 Amber Glass
                railBg: Color(red: 28.0 / 255.0, green: 22.0 / 255.0, blue: 17.0 / 255.0)
            )
        case "high_key_air":
            return BoxPalette(
                board: Color(red: 242.0 / 255.0, green: 243.0 / 255.0, blue: 244.0 / 255.0),     // Alabaster Gallery White
                ink: Color(red: 28.0 / 255.0, green: 31.0 / 255.0, blue: 35.0 / 255.0),
                mutedInk: Color(red: 112.0 / 255.0, green: 118.0 / 255.0, blue: 126.0 / 255.0),
                secondary: Color(red: 196.0 / 255.0, green: 204.0 / 255.0, blue: 210.0 / 255.0),
                accent: Color(red: 82.0 / 255.0, green: 158.0 / 255.0, blue: 122.0 / 255.0),     // G11 Green Glass
                railBg: Color(red: 36.0 / 255.0, green: 39.0 / 255.0, blue: 44.0 / 255.0)
            )
        default: // Custom Darkroom Lab Cartridge
            return BoxPalette(
                board: Color(red: 34.0 / 255.0, green: 36.0 / 255.0, blue: 41.0 / 255.0),         // Matte Carbon
                ink: Color(red: 235.0 / 255.0, green: 236.0 / 255.0, blue: 232.0 / 255.0),       // Lab Paper Label
                mutedInk: Color(red: 150.0 / 255.0, green: 154.0 / 255.0, blue: 162.0 / 255.0),
                secondary: Color(red: 235.0 / 255.0, green: 236.0 / 255.0, blue: 232.0 / 255.0),
                accent: PlataColors.crimsonAccent,
                railBg: Color(red: 17.0 / 255.0, green: 18.0 / 255.0, blue: 21.0 / 255.0)
            )
        }
    }

    var body: some View {
        let p = palette
        ZStack {
            // Base matte paperboard
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(p.board)

            // Stock-specific Swiss/German graphic artwork layer
            stockGraphicArtwork(palette: p)

            // Paperboard fiber micro-grain
            AnodizedGrainTexture.tileImage
                .resizable(resizingMode: .tile)
                .opacity((stock.id == "pan_50" || stock.id == "high_key_air") ? 0.045 : 0.03)
                .blendMode((stock.id == "pan_50" || stock.id == "high_key_air") ? .multiply : .plusLighter)
                .allowsHitTesting(false)

            // Physical box typography & technical footer rail
            VStack(spacing: 0) {
                // Top spec stamp
                HStack(alignment: .top) {
                    Text(stock.batchCode)
                        .font(.system(size: compact ? 6.5 : 7.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(p.mutedInk)
                        .padding(.top, 1)
                    Spacer()
                    Text(stock.isoDINStamp)
                        .font(.system(size: compact ? 6.5 : 7.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(p.mutedInk)
                }
                .padding(.horizontal, 11)
                .padding(.top, 7)

                Spacer(minLength: 2)

                // Hero emulsion title block
                stockHeroTypography(palette: p)
                    .padding(.horizontal, 11)

                Spacer(minLength: 2)

                // Bottom 35mm sprocket perforation & 135-36 cassette rail
                HStack(spacing: 4) {
                    // Miniature 35mm cassette spool glyph
                    HStack(spacing: 1) {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.white.opacity(0.68))
                            .frame(width: 2.5, height: 5)
                        RoundedRectangle(cornerRadius: 1.5)
                            .stroke(Color.white.opacity(0.72), lineWidth: 0.9)
                            .frame(width: 7, height: 6)
                    }
                    Text("135-36")
                        .font(.system(size: 6.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.75))

                    Spacer(minLength: 2)

                    // Sprocket perforations
                    HStack(spacing: 3) {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 0.8)
                                .fill(Color.white.opacity(0.32))
                                .frame(width: 3.2, height: 3.6)
                        }
                    }

                    Text("B&W")
                        .font(.system(size: 6.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.62))
                }
                .padding(.horizontal, 8)
                .frame(height: 13)
                .background(p.railBg)
            }

            // Physical cardboard structural fold creases & top tuck-flap thumb-notch
            CartonFoldCreasesOverlay(isLightBoard: stock.id == "pan_50" || stock.id == "high_key_air")

            // Subtle 315° top-left paperboard directional studio sheen
            LinearGradient(
                colors: [Color.white.opacity((stock.id == "pan_50" || stock.id == "high_key_air") ? 0.22 : 0.11), Color.clear, Color.black.opacity(0.24)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.36), Color.white.opacity(0.08), Color.black.opacity(0.62)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        }
        // Subtle 3D physical carton side & bottom edge thickness + contact shadow
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.black.opacity(0.75))
                .offset(x: 2.5, y: 3.0)
        }
        .shadow(color: Color.black.opacity(0.72), radius: 6, x: 1, y: 4)
        .drawingGroup()
    }

    @ViewBuilder
    private func stockGraphicArtwork(palette p: BoxPalette) -> some View {
        switch stock.id {
        case "pan_50":
            // Fine architectural calibration crosshairs & concentric vernier rings
            Canvas { ctx, size in
                let center = CGPoint(x: size.width * 0.24, y: size.height * 0.50)
                for r in [12.0, 21.0, 30.0] {
                    let circle = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
                    ctx.stroke(circle, with: .color(p.secondary.opacity(0.55)), lineWidth: 0.6)
                }
                var cross = Path()
                cross.move(to: CGPoint(x: 8, y: center.y)); cross.addLine(to: CGPoint(x: size.width - 8, y: center.y))
                cross.move(to: CGPoint(x: center.x, y: 8)); cross.addLine(to: CGPoint(x: center.x, y: size.height - 14))
                ctx.stroke(cross, with: .color(p.ink.opacity(0.16)), lineWidth: 0.5)

                let dot = Path(ellipseIn: CGRect(x: center.x - 2.5, y: center.y - 2.5, width: 5, height: 5))
                ctx.fill(dot, with: .color(p.accent))
            }

        case "ortho_100":
            // 6-step smooth tonal zone wedge + orthochromatic green spectrum bar
            Canvas { ctx, size in
                let barY = size.height * 0.28
                let stepW = (size.width - 22) / 6.0
                for i in 0..<6 {
                    let tone = 0.20 + Double(i) * 0.13
                    let rect = CGRect(x: 11 + CGFloat(i) * stepW, y: barY, width: stepW - 1.5, height: 5)
                    ctx.fill(Path(rect), with: .color(Color(white: tone).opacity(0.75)))
                }
                // Vertical orthochromatic spectrum stripe on left edge
                let stripe = CGRect(x: 0, y: 0, width: 5, height: size.height - 13)
                ctx.fill(Path(stripe), with: .color(p.accent.opacity(0.9)))
            }

        case "street_400":
            // Asymmetric 35° diagonal split + crimson vertical rule + rangefinder L-corners
            Canvas { ctx, size in
                var diag = Path()
                diag.move(to: CGPoint(x: size.width * 0.58, y: 0))
                diag.addLine(to: CGPoint(x: size.width, y: 0))
                diag.addLine(to: CGPoint(x: size.width, y: size.height - 13))
                diag.addLine(to: CGPoint(x: size.width * 0.36, y: size.height - 13))
                diag.closeSubpath()
                ctx.fill(diag, with: .color(Color.white.opacity(0.06)))

                let redRule = CGRect(x: 5, y: 8, width: 2.6, height: size.height - 25)
                ctx.fill(Path(redRule), with: .color(p.accent))

                // Subtle rangefinder L-corner ticks
                var ticks = Path()
                let rx = size.width - 14
                ticks.move(to: CGPoint(x: rx - 7, y: 18)); ticks.addLine(to: CGPoint(x: rx, y: 18)); ticks.addLine(to: CGPoint(x: rx, y: 25))
                ctx.stroke(ticks, with: .color(p.secondary.opacity(0.45)), lineWidth: 0.8)
            }

        case "cine_250":
            // Top cinema double-perforation strip + 1.85 gate frame ticks + selenium band
            Canvas { ctx, size in
                let band = CGRect(x: 0, y: size.height * 0.30, width: size.width, height: 14)
                ctx.fill(Path(band), with: .color(p.secondary.opacity(0.32)))

                // Gate registration marks
                var gate = Path()
                gate.move(to: CGPoint(x: 11, y: 21)); gate.addLine(to: CGPoint(x: size.width - 11, y: 21))
                gate.move(to: CGPoint(x: size.width * 0.5, y: 18)); gate.addLine(to: CGPoint(x: size.width * 0.5, y: 24))
                ctx.stroke(gate, with: .color(p.accent.opacity(0.42)), lineWidth: 0.7)
            }

        case "noir_1600":
            // Stark chiaroscuro vertical shadow blinds + crimson PUSH +2 corner seal
            Canvas { ctx, size in
                let count = 5
                for i in 0..<count {
                    let x = size.width * 0.62 + CGFloat(i) * 8
                    let bar = CGRect(x: x, y: 0, width: 3.5, height: size.height - 13)
                    ctx.fill(Path(bar), with: .color(Color.white.opacity(i.isMultiple(of: 2) ? 0.12 : 0.04)))
                }
                let pushStrip = CGRect(x: 0, y: size.height - 19, width: size.width, height: 6)
                ctx.fill(Path(pushStrip), with: .color(p.accent.opacity(0.92)))
            }

        case "grit_3200":
            // Deterministic coarse silver-halide stipple grain block + diagonal crimson hazard corner
            Canvas { ctx, size in
                var seed: UInt32 = 0x3200_BEEF
                let blockX = size.width * 0.54
                for _ in 0..<110 {
                    seed = seed &* 1664525 &+ 1013904223
                    let gx = blockX + CGFloat(seed % 1000) / 1000.0 * (size.width - blockX - 6)
                    seed = seed &* 1664525 &+ 1013904223
                    let gy = 8 + CGFloat(seed % 1000) / 1000.0 * (size.height - 24)
                    let sz: CGFloat = (seed & 1 == 0) ? 2.0 : 1.3
                    ctx.fill(
                        Path(CGRect(x: gx, y: gy, width: sz, height: sz)),
                        with: .color((seed & 2 == 0) ? Color.white.opacity(0.28) : Color.black.opacity(0.55))
                    )
                }
                var corner = Path()
                corner.move(to: CGPoint(x: size.width - 20, y: 0))
                corner.addLine(to: CGPoint(x: size.width, y: 0))
                corner.addLine(to: CGPoint(x: size.width, y: 20))
                corner.closeSubpath()
                ctx.fill(corner, with: .color(p.accent))
            }

        case "deep_sky_r25":
            // Dramatic obsidian sky triangle slash + R25 optical glass circle mark
            Canvas { ctx, size in
                var slash = Path()
                slash.move(to: CGPoint(x: size.width * 0.45, y: 0))
                slash.addLine(to: CGPoint(x: size.width, y: 0))
                slash.addLine(to: CGPoint(x: size.width, y: size.height - 13))
                slash.addLine(to: CGPoint(x: size.width * 0.72, y: size.height - 13))
                slash.closeSubpath()
                ctx.fill(slash, with: .color(p.secondary.opacity(0.82)))
                let ring = Path(ellipseIn: CGRect(x: size.width - 20, y: size.height - 30, width: 12, height: 12))
                ctx.stroke(ring, with: .color(p.accent.opacity(0.82)), lineWidth: 1.3)
            }

        case "selenium_gallery":
            // Dual architectural platinum gallery framing bars + 5-step selenium density wedge
            Canvas { ctx, size in
                let bar = CGRect(x: 0, y: 0, width: 5, height: size.height - 13)
                ctx.fill(Path(bar), with: .color(p.accent.opacity(0.85)))
                for i in 0..<5 {
                    let r = CGRect(x: size.width - 50 + CGFloat(i) * 8.0, y: size.height - 22, width: 6.5, height: 4)
                    ctx.fill(Path(r), with: .color(Color(white: 0.18 + Double(i) * 0.18)))
                }
            }

        case "warm_baryta":
            // Warm baryta ivory paper band + O2 amber glass horizontal seal
            Canvas { ctx, size in
                let band = CGRect(x: 0, y: size.height * 0.27, width: size.width, height: 12)
                ctx.fill(Path(band), with: .color(p.secondary.opacity(0.18)))
                let seal = CGRect(x: 0, y: size.height - 18, width: size.width, height: 5)
                ctx.fill(Path(seal), with: .color(p.accent.opacity(0.88)))
            }

        case "high_key_air":
            // Pure Swiss architectural horizon hairline + subtle G11 green optical pip
            Canvas { ctx, size in
                var line = Path()
                line.move(to: CGPoint(x: 10, y: size.height * 0.34))
                line.addLine(to: CGPoint(x: size.width - 10, y: size.height * 0.34))
                ctx.stroke(line, with: .color(p.ink.opacity(0.15)), lineWidth: 0.8)
                let pip = Path(ellipseIn: CGRect(x: size.width - 17.5, y: size.height - 26.5, width: 7, height: 7))
                ctx.fill(pip, with: .color(p.accent))
            }

        default:
            // Custom Lab adhesive paper specimen sticker with perforated rule lines
            Canvas { ctx, size in
                let labelRect = CGRect(x: 9, y: 18, width: size.width - 18, height: size.height - 36)
                ctx.fill(Path(roundedRect: labelRect, cornerRadius: 2.5), with: .color(p.secondary.opacity(0.94)))
                var rules = Path()
                rules.move(to: CGPoint(x: labelRect.minX + 5, y: labelRect.midY + 4))
                rules.addLine(to: CGPoint(x: labelRect.maxX - 5, y: labelRect.midY + 4))
                ctx.stroke(rules, with: .color(Color.black.opacity(0.22)), lineWidth: 0.6)
                let stamp = CGRect(x: labelRect.maxX - 8, y: labelRect.minY, width: 8, height: 6)
                ctx.fill(Path(stamp), with: .color(p.accent))
            }
        }
    }

    @ViewBuilder
    private func stockHeroTypography(palette p: BoxPalette) -> some View {
        if stock.isCustom {
            VStack(alignment: .leading, spacing: 2) {
                Text(stock.code)
                    .font(.system(size: compact ? 11 : 12.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(white: 0.10))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(String(format: "H%+.0f S%+.0f G%+.0f", stock.params.highlights, stock.params.shadows, stock.params.grade))
                    .font(.system(size: 7.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(white: 0.34))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
        } else {
            let parts = stock.code.split(separator: " ")
            let prefix = parts.first.map(String.init) ?? stock.code
            let speed: String? = parts.count > 1 ? String(parts[1]) : nil

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(prefix)
                    .font(.system(size: compact ? 11.5 : 13.5, weight: .black, design: .monospaced))
                    .tracking(stock.id == "cine_250" ? 1.8 : 0.8)
                    .foregroundStyle(p.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if let speed {
                    if stock.id == "noir_1600" {
                        Text(speed)
                            .font(.system(size: compact ? 13 : 15, weight: .black, design: .monospaced))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 0.5)
                            .background(p.ink, in: RoundedRectangle(cornerRadius: 2))
                    } else {
                        Text(speed)
                            .font(.system(
                                size: compact ? 15 : 18,
                                weight: stock.id == "pan_50" ? .light : .heavy,
                                design: .monospaced
                            ))
                            .foregroundStyle(stock.id == "grit_3200" ? p.ink : p.ink.opacity(0.95))
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// Paperboard left/right tuck-flap score lines and top semicircular thumb-notch.
private struct CartonFoldCreasesOverlay: View {
    var isLightBoard: Bool

    var body: some View {
        Canvas { ctx, size in
            let dark = Color.black.opacity(isLightBoard ? 0.16 : 0.34)
            let light = Color.white.opacity(isLightBoard ? 0.55 : 0.12)

            // Left & right side-flap score creases
            for x in [8.5, size.width - 8.5] {
                var d = Path()
                d.move(to: CGPoint(x: x, y: 1)); d.addLine(to: CGPoint(x: x, y: size.height - 1))
                ctx.stroke(d, with: .color(dark), lineWidth: 0.6)

                var l = Path()
                l.move(to: CGPoint(x: x + 0.7, y: 1)); l.addLine(to: CGPoint(x: x + 0.7, y: size.height - 1))
                ctx.stroke(l, with: .color(light), lineWidth: 0.5)
            }

            // Top tuck-flap score line + semicircular thumb-notch
            var topScore = Path()
            topScore.move(to: CGPoint(x: 9, y: 5.5))
            topScore.addLine(to: CGPoint(x: size.width - 9, y: 5.5))
            ctx.stroke(topScore, with: .color(dark), lineWidth: 0.5)

            let notchRect = CGRect(x: size.width * 0.5 - 5.5, y: -3, width: 11, height: 6.5)
            ctx.fill(Path(ellipseIn: notchRect), with: .color(Color.black.opacity(0.32)))
        }
        .allowsHitTesting(false)
    }
}

/// Deterministic 9-zone silver-gelatin sensitometric tonal preview strip (Zone I -> Zone IX)
/// evaluated directly via the exact Log-Richards H&D curve + 3-zone paper toning math
/// mirrored from MonochromeShaders.metal.
struct TonalZoneStrip: View {
    let params: DarkroomRecipeParams

    /// Exact Ansel-style exposure steps from Zone I (-4 EV) through Zone IX (+4 EV) around 18% gray.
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
