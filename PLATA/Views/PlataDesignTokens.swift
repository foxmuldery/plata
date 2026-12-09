import CoreGraphics
import SwiftUI

/// Classical German Precision Optical Instrument Design Tokens.
/// Calibrated directly to photo-realistic matte black anodized aluminum (#141518),
/// curved top-lit satin sheen, deeply milled CNC cavities with bottom-right chamfer highlights,
/// diamond-crosshatch machined steel knurling, lathe-turned brushed silver aluminum,
/// and ONE single recessed crimson enamel accent (#C8232C).
enum PlataColors {
    static let pitchBlack        = Color(red: 4.0 / 255.0,   green: 4.0 / 255.0,   blue: 5.0 / 255.0)   // #040405
    static let recessedWell      = Color(red: 10.0 / 255.0,  green: 11.0 / 255.0,  blue: 13.0 / 255.0)  // #0A0B0D
    static let anodizedChassis   = Color(red: 20.0 / 255.0,  green: 21.0 / 255.0,  blue: 24.0 / 255.0)  // #141518
    static let anodizedDeckTop   = Color(red: 46.0 / 255.0,  green: 48.0 / 255.0,  blue: 53.0 / 255.0)  // #2E3035 Overhead specular crown
    static let anodizedDeckMid   = Color(red: 28.0 / 255.0,  green: 30.0 / 255.0,  blue: 34.0 / 255.0)  // #1C1E22
    static let anodizedDeckBot   = Color(red: 13.0 / 255.0,  green: 14.0 / 255.0,  blue: 16.0 / 255.0)  // #0D0E10
    static let keyFaceTop        = Color(red: 46.0 / 255.0,  green: 49.0 / 255.0,  blue: 56.0 / 255.0)  // #2E3138
    static let keyFaceMid        = Color(red: 30.0 / 255.0,  green: 32.0 / 255.0,  blue: 37.0 / 255.0)  // #1E2025
    static let keyFaceBot        = Color(red: 19.0 / 255.0,  green: 20.0 / 255.0,  blue: 24.0 / 255.0)  // #131418
    static let satinSilverLight  = Color(red: 234.0 / 255.0, green: 237.0 / 255.0, blue: 242.0 / 255.0) // #EAEDF2
    static let satinSilverMid    = Color(red: 174.0 / 255.0, green: 178.0 / 255.0, blue: 186.0 / 255.0) // #AEB2BA
    static let satinSilverDark   = Color(red: 90.0 / 255.0,  green: 94.0 / 255.0,  blue: 102.0 / 255.0) // #5A5E66
    static let engravedLabel     = Color(red: 238.0 / 255.0, green: 240.0 / 255.0, blue: 243.0 / 255.0) // #EEF0F3
    static let dimEngraving      = Color(red: 152.0 / 255.0, green: 157.0 / 255.0, blue: 166.0 / 255.0) // #989DA6
    static let crimsonAccent     = Color(red: 200.0 / 255.0, green: 35.0 / 255.0,  blue: 44.0 / 255.0)  // #C8232C Single functional accent
    static let crimsonReadout    = Color(red: 238.0 / 255.0, green: 80.0 / 255.0,  blue: 88.0 / 255.0)  // #EE5058 Accessible small numerals
    static let chamferHighlight  = Color.white.opacity(0.28)
    static let chamferSoft       = Color.white.opacity(0.12)
    static let chamferShadow     = Color.black.opacity(0.92)
}

/// Centralized Apple & physical-instrument motion choreography.
enum PlataMotion {
    static let pressDown      = Animation.easeOut(duration: 0.10)
    static let pressRelease   = Animation.spring(duration: 0.24, bounce: 0.0)
    static let stateSwap      = Animation.easeOut(duration: 0.16)
    static let detentSlide    = Animation.spring(duration: 0.30, bounce: 0.0)
    static let drawerOpen     = Animation.spring(duration: 0.32, bounce: 0.0)
    static let snapSettle     = Animation.spring(duration: 0.26, bounce: 0.0)
    static let momentumSettle = Animation.spring(duration: 0.36, bounce: 0.15)
    static let toastEnter     = Animation.easeOut(duration: 0.20)
    static let toastExit      = Animation.easeOut(duration: 0.14)
    static let timerSweep     = Animation.timingCurve(0.22, 0.85, 0.28, 1.0, duration: 0.65)
    static let reducedFade    = Animation.easeOut(duration: 0.18)

    static func resolve(_ standard: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? reducedFade : standard
    }

    static func rubberBand(overshoot: CGFloat, dimension: CGFloat = 36, constant: CGFloat = 0.55) -> CGFloat {
        (overshoot * dimension * constant) / (dimension + constant * abs(overshoot))
    }
}

/// Pre-baked 64×64 fine bead-blast anodized aluminum micro-texture (zero per-frame allocation).
enum AnodizedGrainTexture {
    static let tileImage: Image = {
        let size = 64
        var bytes = [UInt8](repeating: 128, count: size * size)
        var state: UInt32 = 0x51A7_A001
        for i in bytes.indices {
            state = state &* 1664525 &+ 1013904223
            let v = (state >> 24) & 0xFF
            bytes[i] = v > 170 ? 226 : (v < 70 ? 36 : 128)
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let cg = CGImage(
                  width: size,
                  height: size,
                  bitsPerComponent: 8,
                  bitsPerPixel: 8,
                  bytesPerRow: size,
                  space: CGColorSpaceCreateDeviceGray(),
                  bitmapInfo: CGBitmapInfo(rawValue: 0),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ) else {
            return Image(systemName: "square")
        }
        return Image(decorative: cg, scale: 2.0)
    }()
}

/// Photo-realistic sculpted solid matte-black anodized aluminum camera deck.
/// Features a wide soft overhead satin reflection band, curved side edge falloff,
/// bead-blast micro-texture, and a crisp silver machined upper chamfer lip.
struct AnodizedDeckBackground: View {
    var topHairline: Bool = true
    var showCornerScrews: Bool = false

    var body: some View {
        ZStack {
            // Smooth overhead-lit anodized aluminum gradient (velvety crown -> deep charcoal base)
            LinearGradient(
                stops: [
                    .init(color: PlataColors.anodizedDeckTop, location: 0.0),
                    .init(color: PlataColors.anodizedDeckMid, location: 0.24),
                    .init(color: PlataColors.anodizedChassis, location: 0.58),
                    .init(color: PlataColors.anodizedDeckBot, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // Soft cylindrical body curvature sheen across left-center-right
            RadialGradient(
                colors: [Color.white.opacity(0.085), Color.clear],
                center: UnitPoint(x: 0.48, y: 0.08),
                startRadius: 10,
                endRadius: 240
            )

            LinearGradient(
                colors: [Color.black.opacity(0.32), Color.clear, Color.clear, Color.black.opacity(0.36)],
                startPoint: .leading,
                endPoint: .trailing
            )

            // Fine bead-blast anodized metal grain
            AnodizedGrainTexture.tileImage
                .resizable(resizingMode: .tile)
                .opacity(0.032)
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            if topHairline {
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.black.opacity(0.95))
                        .frame(height: 1.0)
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.08), Color.white.opacity(0.38), Color.white.opacity(0.42), Color.white.opacity(0.08)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 1.25)
                    Rectangle()
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 2.0)
                }
            }
        }
    }
}

/// True CNC-engraved parting seam.
struct EngravedGrooveDivider: View {
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.black.opacity(0.90)).frame(height: 1.0)
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 0.6)
        }
    }
}

/// Deeply milled 3D pocket carved directly into solid anodized aluminum:
/// dark top-left inner wall occlusion + bright bottom-right machined aluminum chamfer catch-light.
struct CNCRecessedWell: ViewModifier {
    var cornerRadius: CGFloat = 10
    var strokeColor: Color = Color.white.opacity(0.08)

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 5.0 / 255.0, green: 6.0 / 255.0, blue: 7.0 / 255.0), PlataColors.recessedWell, Color(red: 18.0 / 255.0, green: 19.0 / 255.0, blue: 22.0 / 255.0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    // Deep inner top overhang shadow
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color.black.opacity(0.90), Color.black.opacity(0.25), Color.clear],
                                startPoint: .top,
                                endPoint: UnitPoint(x: 0.5, y: 0.45)
                            )
                        )
                }
            }
            .overlay {
                // Machined chamfer lip: dark top-left drop-in rim, bright metallic bottom-right catch-light
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.black.opacity(0.95), Color.black.opacity(0.42), Color.white.opacity(0.28)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.4
                    )
                    .allowsHitTesting(false)
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(strokeColor, lineWidth: 0.6)
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func cncRecessedWell(
        cornerRadius: CGFloat = 10,
        strokeColor: Color = Color.white.opacity(0.08)
    ) -> some View {
        modifier(CNCRecessedWell(cornerRadius: cornerRadius, strokeColor: strokeColor))
    }
}

/// 3D Sculpted CNC machined aluminum keycap with top-left specular bevel & cast shadow.
struct SculptedKeyBackground: View {
    var cornerRadius: CGFloat = 8
    var isDepressed: Bool = false
    var isCrimsonAccented: Bool = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: fillColors,
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

            if !isDepressed {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(isCrimsonAccented ? 0.16 : 0.13), Color.clear],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.45)
                        )
                    )
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: isDepressed
                            ? [Color.black.opacity(0.94), Color.clear, Color.white.opacity(0.22)]
                            : [Color.white.opacity(isCrimsonAccented ? 0.34 : 0.30), Color.white.opacity(0.06), Color.black.opacity(0.80)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.05
                )
        }
        .overlay {
            if isCrimsonAccented || isDepressed {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        isCrimsonAccented ? PlataColors.crimsonAccent.opacity(0.88) : PlataColors.satinSilverLight.opacity(0.75),
                        lineWidth: 0.9
                    )
            }
        }
        .shadow(
            color: isDepressed ? .clear : Color.black.opacity(0.80),
            radius: isDepressed ? 0 : 5,
            x: 0,
            y: isDepressed ? 0 : 3
        )
    }

    private var fillColors: [Color] {
        if isCrimsonAccented {
            return isDepressed
                ? [Color(red: 22.0 / 255.0, green: 11.0 / 255.0, blue: 13.0 / 255.0), Color(red: 36.0 / 255.0, green: 17.0 / 255.0, blue: 20.0 / 255.0)]
                : [Color(red: 46.0 / 255.0, green: 22.0 / 255.0, blue: 25.0 / 255.0), Color(red: 27.0 / 255.0, green: 14.0 / 255.0, blue: 16.0 / 255.0), Color(red: 18.0 / 255.0, green: 10.0 / 255.0, blue: 11.0 / 255.0)]
        }
        if isDepressed {
            return [Color(red: 9.0 / 255.0, green: 10.0 / 255.0, blue: 12.0 / 255.0), Color(red: 23.0 / 255.0, green: 25.0 / 255.0, blue: 29.0 / 255.0)]
        }
        return [PlataColors.keyFaceTop, PlataColors.keyFaceMid, PlataColors.keyFaceBot]
    }
}

/// Glossy crimson enamel pilot jewel (recessed concave option for shutter center dimple).
struct CrimsonPilotDot: View {
    var size: CGFloat = 7
    var glow: Bool = true
    var concave: Bool = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.88))
                .frame(width: size + 2.0, height: size + 2.0)
                .overlay(
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [.black.opacity(0.95), .white.opacity(0.32)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.7
                        )
                )

            if concave {
                // Recessed concave enamel dimple: top rim dark shadow, bottom rim crimson catch-light
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 218.0 / 255.0, green: 42.0 / 255.0, blue: 50.0 / 255.0),
                                Color(red: 168.0 / 255.0, green: 22.0 / 255.0, blue: 30.0 / 255.0),
                                Color(red: 78.0 / 255.0, green: 10.0 / 255.0, blue: 14.0 / 255.0)
                            ],
                            center: UnitPoint(x: 0.62, y: 0.68),
                            startRadius: 0.5,
                            endRadius: size * 0.72
                        )
                    )
                    .frame(width: size, height: size)
                    .overlay(
                        Circle()
                            .stroke(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.85), Color.clear, Color.white.opacity(0.28)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.0
                            )
                    )
            } else {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 255.0 / 255.0, green: 118.0 / 255.0, blue: 122.0 / 255.0),
                                PlataColors.crimsonAccent,
                                Color(red: 110.0 / 255.0, green: 12.0 / 255.0, blue: 18.0 / 255.0)
                            ],
                            center: UnitPoint(x: 0.30, y: 0.28),
                            startRadius: 0.3,
                            endRadius: size * 0.68
                        )
                    )
                    .frame(width: size, height: size)

                Circle()
                    .fill(Color.white.opacity(0.55))
                    .frame(width: max(1.4, size * 0.22), height: max(1.4, size * 0.22))
                    .offset(x: -size * 0.18, y: -size * 0.18)
            }
        }
        .shadow(color: glow ? PlataColors.crimsonAccent.opacity(0.45) : .clear, radius: size * 0.65)
    }
}

/// Photo-realistic 3D diamond-crosshatch knurled steel roller (matches reference cylindrical wheel!).
/// Uses intersecting +45° / -45° machined grooves over a true cylindrical metallic highlight gradient.
struct DiamondKnurledRoller: View {
    var scrollOffset: CGFloat = 0

    var body: some View {
        Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            let bg = Path(rect)

            // 1. Cylindrical metallic curvature (dark top & bottom horizon, bright silver specular crown)
            let cylGrad = Gradient(stops: [
                .init(color: Color(white: 0.12), location: 0.0),
                .init(color: Color(white: 0.44), location: 0.16),
                .init(color: Color(white: 0.86), location: 0.34),
                .init(color: Color(white: 0.66), location: 0.56),
                .init(color: Color(white: 0.34), location: 0.82),
                .init(color: Color(white: 0.10), location: 1.0)
            ])
            ctx.fill(bg, with: .linearGradient(cylGrad, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))

            // 2. Fine diamond crosshatch knurling lattice scrolling smoothly with thumb drag
            let pitch: CGFloat = 4.2
            let phase = scrollOffset.truncatingRemainder(dividingBy: pitch)
            let shift = phase < 0 ? phase + pitch : phase

            var y: CGFloat = -size.width + shift
            while y < size.height + size.width {
                // +45° diagonal groove + specular edge
                var p1 = Path()
                p1.move(to: CGPoint(x: 0, y: y))
                p1.addLine(to: CGPoint(x: size.width, y: y + size.width))
                ctx.stroke(p1, with: .color(Color.black.opacity(0.56)), lineWidth: 1.0)

                var h1 = Path()
                h1.move(to: CGPoint(x: 0, y: y + 1.0))
                h1.addLine(to: CGPoint(x: size.width, y: y + size.width + 1.0))
                ctx.stroke(h1, with: .color(Color.white.opacity(0.28)), lineWidth: 0.65)

                // -45° diagonal groove + specular edge
                var p2 = Path()
                p2.move(to: CGPoint(x: size.width, y: y))
                p2.addLine(to: CGPoint(x: 0, y: y + size.width))
                ctx.stroke(p2, with: .color(Color.black.opacity(0.52)), lineWidth: 1.0)

                var h2 = Path()
                h2.move(to: CGPoint(x: size.width, y: y + 1.0))
                h2.addLine(to: CGPoint(x: 0, y: y + size.width + 1.0))
                ctx.stroke(h2, with: .color(Color.white.opacity(0.22)), lineWidth: 0.6)

                y += pitch
            }

            // 3. Left/right milled slot shadow occlusion onto the cylinder edges
            let edgeShade = Gradient(stops: [
                .init(color: Color.black.opacity(0.60), location: 0.0),
                .init(color: Color.clear, location: 0.24),
                .init(color: Color.white.opacity(0.14), location: 0.48),
                .init(color: Color.clear, location: 0.78),
                .init(color: Color.black.opacity(0.65), location: 1.0)
            ])
            ctx.fill(bg, with: .linearGradient(edgeShade, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))

            // 4. Deep top/bottom cylinder horizon rolloff
            let poleShade = Gradient(stops: [
                .init(color: Color.black.opacity(0.68), location: 0.0),
                .init(color: Color.clear, location: 0.22),
                .init(color: Color.clear, location: 0.76),
                .init(color: Color.black.opacity(0.75), location: 1.0)
            ])
            ctx.fill(bg, with: .linearGradient(poleShade, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        }
    }
}

/// Linear machined satin-silver knurled grip (used for Darkroom horizontal vernier thumb & A/B divider).
struct KnurledMetalSurface: View {
    var horizontal: Bool = false
    var scrollOffset: CGFloat = 0

    var body: some View {
        Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            let bg = Path(rect)
            let metalGradient = Gradient(stops: [
                .init(color: Color(white: 0.20), location: 0.0),
                .init(color: Color(white: 0.56), location: 0.18),
                .init(color: Color(white: 0.92), location: 0.36),
                .init(color: Color(white: 0.70), location: 0.60),
                .init(color: Color(white: 0.36), location: 0.86),
                .init(color: Color(white: 0.16), location: 1.0)
            ])
            ctx.fill(bg, with: .linearGradient(metalGradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))

            let step: CGFloat = 3.6
            let phase = scrollOffset.truncatingRemainder(dividingBy: step)
            let offset = phase < 0 ? phase + step : phase

            if horizontal {
                var x: CGFloat = offset
                while x < size.width {
                    var groove = Path()
                    groove.move(to: CGPoint(x: x, y: 1))
                    groove.addLine(to: CGPoint(x: x, y: size.height - 1))
                    ctx.stroke(groove, with: .color(Color.black.opacity(0.56)), lineWidth: 1.25)

                    var catchEdge = Path()
                    catchEdge.move(to: CGPoint(x: x + 1.25, y: 1))
                    catchEdge.addLine(to: CGPoint(x: x + 1.25, y: size.height - 1))
                    ctx.stroke(catchEdge, with: .color(Color.white.opacity(0.45)), lineWidth: 0.85)
                    x += step
                }
            } else {
                var y: CGFloat = offset
                while y < size.height {
                    var groove = Path()
                    groove.move(to: CGPoint(x: 1, y: y))
                    groove.addLine(to: CGPoint(x: size.width - 1, y: y))
                    ctx.stroke(groove, with: .color(Color.black.opacity(0.60)), lineWidth: 1.25)

                    var catchEdge = Path()
                    catchEdge.move(to: CGPoint(x: 1, y: y + 1.25))
                    catchEdge.addLine(to: CGPoint(x: size.width - 1, y: y + 1.25))
                    ctx.stroke(catchEdge, with: .color(Color.white.opacity(0.38)), lineWidth: 0.8)
                    y += step
                }
            }
        }
    }
}

/// Photo-realistic massive concentric lathe-turned brushed silver aluminum shutter assembly
/// directly modeled after classical German optical rangefinder hardware.
struct LatheTurnedShutterAssembly: View {
    var outerDiameter: CGFloat = 94

    var body: some View {
        let collarD = outerDiameter * 0.90
        let midGrooveD = outerDiameter * 0.72
        let capD = outerDiameter * 0.67
        let dimpleD = outerDiameter * 0.135

        ZStack {
            // 1. Deeply milled circular deck socket with outer ambient occlusion & bright bottom-right rim
            Circle()
                .fill(Color(red: 5.0 / 255.0, green: 5.0 / 255.0, blue: 7.0 / 255.0))
                .frame(width: outerDiameter + 6, height: outerDiameter + 6)
                .overlay {
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [Color.black.opacity(0.95), Color.black.opacity(0.35), Color.white.opacity(0.28)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.8
                        )
                }

            // 2. Sculpted outer brushed silver aluminum bezel collar (Variation 2 radial gear-knurled rim)
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color(white: 0.92), location: 0.0),
                                .init(color: Color(white: 0.68), location: 0.35),
                                .init(color: Color(white: 0.44), location: 0.70),
                                .init(color: Color(white: 0.62), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                // Anisotropic brushed metal radial sheen on outer collar
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [
                                Color.white.opacity(0.24),
                                Color.black.opacity(0.22),
                                Color.white.opacity(0.30),
                                Color.black.opacity(0.28),
                                Color.white.opacity(0.24)
                            ],
                            center: .center
                        )
                    )

                // Precision radial gear-knurling around outer collar rim (matching twin half-moon dials)
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    let outerR = size.width * 0.5
                    let innerR = outerR - 5.2
                    let teeth = 64
                    for i in 0..<teeth {
                        let a = (Double(i) / Double(teeth)) * .pi * 2.0
                        let p0 = CGPoint(x: c.x + CGFloat(cos(a)) * innerR, y: c.y + CGFloat(sin(a)) * innerR)
                        let p1 = CGPoint(x: c.x + CGFloat(cos(a)) * outerR, y: c.y + CGFloat(sin(a)) * outerR)
                        var tooth = Path()
                        tooth.move(to: p0)
                        tooth.addLine(to: p1)
                        ctx.stroke(tooth, with: .color(Color.black.opacity(0.46)), lineWidth: 1.0)
                    }
                }
                .clipShape(Circle())
            }
            .frame(width: collarD, height: collarD)
            .overlay {
                // Stepped concentric chamfer groove inside knurled rim
                Circle()
                    .stroke(Color.black.opacity(0.55), lineWidth: 1.2)
                    .padding(5.2)
            }
            .overlay {
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.85), Color.white.opacity(0.15), Color.black.opacity(0.65)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.2
                    )
            }
            .shadow(color: .black.opacity(0.85), radius: 7, x: 0, y: 4)

            // 3. Dark machined clearance groove separating outer collar from inner shutter plunger
            Circle()
                .fill(Color(white: 0.07))
                .frame(width: midGrooveD, height: midGrooveD)
                .overlay {
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [Color.black.opacity(0.95), Color.white.opacity(0.35)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.0
                        )
                }

            // 4. Lathe-turned anisotropic brushed silver concave plunger cap
            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            stops: [
                                .init(color: Color(white: 0.60), location: 0.00),
                                .init(color: Color(white: 0.88), location: 0.14),
                                .init(color: Color(white: 0.46), location: 0.34),
                                .init(color: Color(white: 0.90), location: 0.56),
                                .init(color: Color(white: 0.50), location: 0.78),
                                .init(color: Color(white: 0.60), location: 1.00)
                            ],
                            center: .center,
                            angle: .degrees(-28)
                        )
                    )

                // Soft concave dish shading (darker top-left inner curve, lighter bottom-right inner catch)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.white.opacity(0.24), Color.clear, Color.black.opacity(0.24)],
                            center: UnitPoint(x: 0.56, y: 0.58),
                            startRadius: 3,
                            endRadius: capD * 0.52
                        )
                    )

                // Ultra-fine concentric lathe turning hairlines
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    var r: CGFloat = 10
                    while r < size.width * 0.48 {
                        let ring = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                        ctx.stroke(ring, with: .color(Color.black.opacity(0.075)), lineWidth: 0.5)
                        r += 2.2
                    }
                }
                .clipShape(Circle())
            }
            .frame(width: capD, height: capD)
            .overlay {
                Circle()
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.88), Color.white.opacity(0.20), Color.black.opacity(0.55)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.1
                    )
            }
            .shadow(color: .black.opacity(0.55), radius: 2.5, y: 1.5)

            // 5. Recessed concave crimson enamel center dimple
            CrimsonPilotDot(size: dimpleD, glow: false, concave: true)
        }
        .drawingGroup()
    }
}

/// Photo-realistic recessed 3D optical glass cabochon filter marble (OFF / Y2 / O2 / R25 / G11).
struct OpticalGlassLensBead: View {
    let filter: OpticalColorFilter
    var diameter: CGFloat = 22

    var body: some View {
        ZStack {
            // Deep recessed seat shadow
            Circle()
                .fill(Color.black.opacity(0.85))
                .frame(width: diameter + 2, height: diameter + 2)

            // Base optical glass body
            Circle()
                .fill(filter.glassColor)
                .frame(width: diameter, height: diameter)

            // Internal glass refraction caustic glow at lower rim (classic colored optical glass physics)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(filter == .off ? 0.14 : 0.42),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.52, y: 0.80),
                        startRadius: 0.5,
                        endRadius: diameter * 0.50
                    )
                )
                .frame(width: diameter, height: diameter)

            // Dark peripheral meniscus shadow (thick glass dome curvature)
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color.clear, Color.black.opacity(0.58)],
                        center: .center,
                        startRadius: diameter * 0.24,
                        endRadius: diameter * 0.52
                    )
                )
                .frame(width: diameter, height: diameter)

            // Crisp curved overhead glass reflection crescent near top-left
            Ellipse()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(filter == .off ? 0.48 : 0.72), Color.white.opacity(0.05)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: diameter * 0.50, height: diameter * 0.26)
                .rotationEffect(.degrees(-28))
                .offset(x: -diameter * 0.14, y: -diameter * 0.22)

            // Outer glass bezel rim
            Circle()
                .stroke(
                    LinearGradient(
                        colors: [Color.black.opacity(0.75), Color.white.opacity(0.26)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.85
                )
                .frame(width: diameter, height: diameter)
        }
    }
}

/// Brushed metallic silver bezel collar encircling the active optical glass filter marble.
struct BrushedSilverFilterRing: View {
    var diameter: CGFloat = 30

    var body: some View {
        Circle()
            .stroke(
                LinearGradient(
                    colors: [Color(white: 0.94), Color(white: 0.66), Color(white: 0.36), Color(white: 0.74)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 2.6
            )
            .frame(width: diameter, height: diameter)
            .shadow(color: .black.opacity(0.85), radius: 2.5, y: 1.5)
    }
}

/// Mechanical anodized hardware key press feel.
struct MachinedButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var pressedScale: CGFloat = 0.96
    var pressTravelY: CGFloat = 1.2

    func makeBody(configuration: Configuration) -> some View {
        let scale = configuration.isPressed ? (reduceMotion ? 0.985 : pressedScale) : 1.0
        let travel = configuration.isPressed ? (reduceMotion ? 0 : pressTravelY) : 0
        configuration.label
            .scaleEffect(scale)
            .offset(y: travel)
            .brightness(configuration.isPressed ? -0.04 : 0)
            .animation(
                configuration.isPressed
                    ? PlataMotion.resolve(PlataMotion.pressDown, reduceMotion: reduceMotion)
                    : PlataMotion.resolve(PlataMotion.pressRelease, reduceMotion: reduceMotion),
                value: configuration.isPressed
            )
    }
}

/// Precision shutter release press style with authentic vertical plunge.
struct MachinedShutterButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let scale: CGFloat = configuration.isPressed ? (reduceMotion ? 0.985 : 0.955) : 1.0
        let travel: CGFloat = configuration.isPressed ? (reduceMotion ? 0 : 1.8) : 0
        configuration.label
            .scaleEffect(scale)
            .offset(y: travel)
            .animation(
                configuration.isPressed
                    ? PlataMotion.resolve(PlataMotion.pressDown, reduceMotion: reduceMotion)
                    : PlataMotion.resolve(PlataMotion.pressRelease, reduceMotion: reduceMotion),
                value: configuration.isPressed
            )
    }
}

/// Compact sculpted CNC micro-keycap for Darkroom navigation & toolbar controls.
struct MachinedMicroKeyLabel: View {
    var icon: String? = nil
    var text: String? = nil
    var isHighlighted: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
            }
            if let text {
                Text(text)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(isHighlighted ? Color.white : PlataColors.engravedLabel)
        .padding(.horizontal, 9)
        .frame(minWidth: 36, minHeight: 29)
        .background(
            SculptedKeyBackground(
                cornerRadius: 6.5,
                isDepressed: false,
                isCrimsonAccented: isHighlighted
            )
        )
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
}

// MARK: - v2.5.1 Variation 2 Two-Tone Silver-Chrome Top Plate & Mechanical Camera Components

/// Brushed satin titanium-silver anodized metal camera top plate (Refined Variation 2 heritage two-tone contrast).
struct SilverChromeTopPlateBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color(red: 222.0 / 255.0, green: 224.0 / 255.0, blue: 228.0 / 255.0), location: 0.00),
                    .init(color: Color(red: 204.0 / 255.0, green: 207.0 / 255.0, blue: 212.0 / 255.0), location: 0.35),
                    .init(color: Color(red: 184.0 / 255.0, green: 188.0 / 255.0, blue: 194.0 / 255.0), location: 0.72),
                    .init(color: Color(red: 164.0 / 255.0, green: 168.0 / 255.0, blue: 175.0 / 255.0), location: 1.00)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // Subtle horizontal machined titanium sheen (slight brightness swell across center)
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.14), location: 0.00),
                    .init(color: Color.white.opacity(0.16), location: 0.24),
                    .init(color: Color.white.opacity(0.06), location: 0.52),
                    .init(color: Color.white.opacity(0.14), location: 0.78),
                    .init(color: Color.black.opacity(0.16), location: 1.00)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            // Ultra-fine horizontal brushed satin grain lines
            Canvas { ctx, size in
                var y: CGFloat = 1.5
                var idx = 0
                while y < size.height {
                    let alpha = (idx % 3 == 0) ? 0.055 : 0.025
                    let col = (idx % 2 == 0) ? Color.white.opacity(alpha) : Color.black.opacity(alpha * 0.85)
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.6)), with: .color(col))
                    y += 1.8
                    idx += 1
                }
            }
            .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.55)).frame(height: 0.7)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                Rectangle().fill(Color.black.opacity(0.35)).frame(height: 0.7)
                Rectangle().fill(Color.black.opacity(0.95)).frame(height: 1.2)
            }
        }
    }
}

/// Subtle procedural matte-black vulcanite camera leatherette surface with organic micro-pebble grain.
struct VulcaniteLeatheretteBackground: View {
    var topSeam: Bool = true

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 19.0 / 255.0, green: 20.0 / 255.0, blue: 23.0 / 255.0),
                    Color(red: 13.0 / 255.0, green: 14.0 / 255.0, blue: 16.0 / 255.0),
                    Color(red: 9.0 / 255.0, green: 10.0 / 255.0, blue: 12.0 / 255.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // Procedural ultra-fine vulcanite pebble grain (deterministic zero-allocation Canvas)
            Canvas { ctx, size in
                let step: CGFloat = 5.5
                let cols = Int(size.width / step) + 1
                let rows = Int(size.height / step) + 1
                for r in 0..<rows {
                    let rowShift: CGFloat = (r % 2 == 0) ? 0 : step * 0.5
                    for c in 0..<cols {
                        let hash = ((c * 73856093) ^ (r * 19349663)) & 0xFF
                        let jitterX = CGFloat((hash & 0x0F) - 8) * 0.16
                        let jitterY = CGFloat(((hash >> 4) & 0x0F) - 8) * 0.16
                        let px = CGFloat(c) * step + rowShift + jitterX
                        let py = CGFloat(r) * step + jitterY
                        let rad: CGFloat = 1.45 + CGFloat(hash % 5) * 0.16
                        let rect = CGRect(x: px - rad, y: py - rad, width: rad * 2, height: rad * 2)
                        let highlightAlpha = 0.022 + Double(hash % 7) * 0.004
                        ctx.fill(Path(ellipseIn: rect), with: .color(Color.white.opacity(highlightAlpha)))
                        let shadowRect = rect.offsetBy(dx: 0.6, dy: 0.8)
                        ctx.fill(Path(ellipseIn: shadowRect), with: .color(Color.black.opacity(0.32)))
                    }
                }
            }
            .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            if topSeam {
                VStack(spacing: 0) {
                    Rectangle().fill(Color.black.opacity(0.92)).frame(height: 1.0)
                    Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.6)
                }
            }
        }
    }
}

/// Authentic 35mm film-camera clear-glass Film Canister Inspection Window (inset into brushed titanium-silver top plate).
/// Lets the photographer peer through thick recessed optical glass straight into the dark film chamber
/// at a 3D cylindrical 35mm metal film cartridge with stock-specific livery, crimped end-caps, DX foil squares,
/// crisp model typography, and angled mineral-glass specular reflections.
struct VintageFilmMemoWindow: View {
    let stockCode: String
    let iso: Int
    let filter: OpticalColorFilter
    let isDrawerOpen: Bool
    var windowSize: CGSize = CGSize(width: 88, height: 54)
    var onDarkVulcanite: Bool = true

    private struct CanisterLivery {
        let body: Color
        let accent: Color
        let ink: Color
        let subInk: Color
        let isLightBody: Bool
    }

    private var livery: CanisterLivery {
        let key = stockCode.uppercased()
        if key.contains("MONO") {
            return CanisterLivery(
                body: Color(red: 28.0 / 255.0, green: 30.0 / 255.0, blue: 34.0 / 255.0),
                accent: Color(red: 214.0 / 255.0, green: 218.0 / 255.0, blue: 224.0 / 255.0),
                ink: Color(red: 246.0 / 255.0, green: 247.0 / 255.0, blue: 250.0 / 255.0),
                subInk: Color(red: 176.0 / 255.0, green: 182.0 / 255.0, blue: 192.0 / 255.0),
                isLightBody: false
            )
        } else if key.contains("HI-CON") {
            return CanisterLivery(
                body: Color(red: 14.0 / 255.0, green: 15.0 / 255.0, blue: 18.0 / 255.0),
                accent: PlataColors.crimsonAccent,
                ink: Color.white,
                subInk: Color(red: 196.0 / 255.0, green: 200.0 / 255.0, blue: 208.0 / 255.0),
                isLightBody: false
            )
        } else if key.contains("INSTANT") {
            return CanisterLivery(
                body: Color(red: 234.0 / 255.0, green: 226.0 / 255.0, blue: 210.0 / 255.0),
                accent: Color(red: 142.0 / 255.0, green: 112.0 / 255.0, blue: 86.0 / 255.0),
                ink: Color(red: 28.0 / 255.0, green: 24.0 / 255.0, blue: 20.0 / 255.0),
                subInk: Color(red: 96.0 / 255.0, green: 82.0 / 255.0, blue: 68.0 / 255.0),
                isLightBody: true
            )
        } else if key.contains("FROST") {
            return CanisterLivery(
                body: Color(red: 212.0 / 255.0, green: 218.0 / 255.0, blue: 226.0 / 255.0),
                accent: Color(red: 76.0 / 255.0, green: 112.0 / 255.0, blue: 144.0 / 255.0),
                ink: Color(red: 20.0 / 255.0, green: 24.0 / 255.0, blue: 30.0 / 255.0),
                subInk: Color(red: 70.0 / 255.0, green: 80.0 / 255.0, blue: 92.0 / 255.0),
                isLightBody: true
            )
        } else if key.contains("SKY") {
            return CanisterLivery(
                body: Color(red: 22.0 / 255.0, green: 23.0 / 255.0, blue: 27.0 / 255.0),
                accent: Color(red: 196.0 / 255.0, green: 32.0 / 255.0, blue: 40.0 / 255.0),
                ink: Color(red: 244.0 / 255.0, green: 241.0 / 255.0, blue: 233.0 / 255.0),
                subInk: Color(red: 220.0 / 255.0, green: 190.0 / 255.0, blue: 185.0 / 255.0),
                isLightBody: false
            )
        } else if key.contains("PAN") {
            return CanisterLivery(
                body: Color(red: 214.0 / 255.0, green: 218.0 / 255.0, blue: 223.0 / 255.0),
                accent: Color(red: 34.0 / 255.0, green: 38.0 / 255.0, blue: 44.0 / 255.0),
                ink: Color(red: 18.0 / 255.0, green: 20.0 / 255.0, blue: 24.0 / 255.0),
                subInk: Color(red: 66.0 / 255.0, green: 70.0 / 255.0, blue: 78.0 / 255.0),
                isLightBody: true
            )
        } else if key.contains("ORTHO") {
            return CanisterLivery(
                body: Color(red: 218.0 / 255.0, green: 210.0 / 255.0, blue: 193.0 / 255.0),
                accent: Color(red: 58.0 / 255.0, green: 48.0 / 255.0, blue: 40.0 / 255.0),
                ink: Color(red: 28.0 / 255.0, green: 23.0 / 255.0, blue: 19.0 / 255.0),
                subInk: Color(red: 86.0 / 255.0, green: 74.0 / 255.0, blue: 62.0 / 255.0),
                isLightBody: true
            )
        } else if key.contains("CINE") {
            return CanisterLivery(
                body: Color(red: 24.0 / 255.0, green: 26.0 / 255.0, blue: 32.0 / 255.0),
                accent: Color(red: 212.0 / 255.0, green: 156.0 / 255.0, blue: 52.0 / 255.0),
                ink: Color(red: 246.0 / 255.0, green: 240.0 / 255.0, blue: 226.0 / 255.0),
                subInk: Color(red: 222.0 / 255.0, green: 186.0 / 255.0, blue: 112.0 / 255.0),
                isLightBody: false
            )
        } else if key.contains("NOIR") {
            return CanisterLivery(
                body: Color(red: 18.0 / 255.0, green: 19.0 / 255.0, blue: 23.0 / 255.0),
                accent: Color(red: 226.0 / 255.0, green: 228.0 / 255.0, blue: 234.0 / 255.0),
                ink: Color(red: 245.0 / 255.0, green: 246.0 / 255.0, blue: 249.0 / 255.0),
                subInk: Color(red: 170.0 / 255.0, green: 175.0 / 255.0, blue: 184.0 / 255.0),
                isLightBody: false
            )
        } else if key.contains("GRIT") {
            return CanisterLivery(
                body: Color(red: 54.0 / 255.0, green: 56.0 / 255.0, blue: 62.0 / 255.0),
                accent: PlataColors.crimsonAccent,
                ink: Color.white,
                subInk: Color(red: 214.0 / 255.0, green: 216.0 / 255.0, blue: 220.0 / 255.0),
                isLightBody: false
            )
        } else if key.contains("INFRA") {
            return CanisterLivery(
                body: Color(red: 28.0 / 255.0, green: 20.0 / 255.0, blue: 24.0 / 255.0),
                accent: Color(red: 176.0 / 255.0, green: 28.0 / 255.0, blue: 48.0 / 255.0),
                ink: Color(red: 246.0 / 255.0, green: 244.0 / 255.0, blue: 246.0 / 255.0),
                subInk: Color(red: 214.0 / 255.0, green: 146.0 / 255.0, blue: 158.0 / 255.0),
                isLightBody: false
            )
        } else if key.contains("SELEN") {
            return CanisterLivery(
                body: Color(red: 46.0 / 255.0, green: 38.0 / 255.0, blue: 52.0 / 255.0),
                accent: Color(red: 196.0 / 255.0, green: 186.0 / 255.0, blue: 204.0 / 255.0),
                ink: Color(red: 244.0 / 255.0, green: 240.0 / 255.0, blue: 248.0 / 255.0),
                subInk: Color(red: 196.0 / 255.0, green: 186.0 / 255.0, blue: 206.0 / 255.0),
                isLightBody: false
            )
        } else if key.contains("BARYTA") {
            return CanisterLivery(
                body: Color(red: 230.0 / 255.0, green: 221.0 / 255.0, blue: 204.0 / 255.0),
                accent: Color(red: 48.0 / 255.0, green: 40.0 / 255.0, blue: 34.0 / 255.0),
                ink: Color(red: 26.0 / 255.0, green: 22.0 / 255.0, blue: 18.0 / 255.0),
                subInk: Color(red: 88.0 / 255.0, green: 76.0 / 255.0, blue: 66.0 / 255.0),
                isLightBody: true
            )
        } else if key.contains("AIR") {
            return CanisterLivery(
                body: Color(red: 234.0 / 255.0, green: 237.0 / 255.0, blue: 241.0 / 255.0),
                accent: Color(red: 120.0 / 255.0, green: 132.0 / 255.0, blue: 146.0 / 255.0),
                ink: Color(red: 22.0 / 255.0, green: 26.0 / 255.0, blue: 32.0 / 255.0),
                subInk: Color(red: 78.0 / 255.0, green: 86.0 / 255.0, blue: 98.0 / 255.0),
                isLightBody: true
            )
        } else if key.contains("STREET") {
            return CanisterLivery(
                body: Color(red: 34.0 / 255.0, green: 36.0 / 255.0, blue: 41.0 / 255.0),
                accent: Color(red: 228.0 / 255.0, green: 224.0 / 255.0, blue: 214.0 / 255.0),
                ink: Color(red: 248.0 / 255.0, green: 247.0 / 255.0, blue: 244.0 / 255.0),
                subInk: Color(red: 186.0 / 255.0, green: 190.0 / 255.0, blue: 196.0 / 255.0),
                isLightBody: false
            )
        } else {
            return CanisterLivery(
                body: Color(red: 232.0 / 255.0, green: 226.0 / 255.0, blue: 212.0 / 255.0),
                accent: PlataColors.crimsonAccent,
                ink: Color(red: 22.0 / 255.0, green: 23.0 / 255.0, blue: 26.0 / 255.0),
                subInk: Color(red: 82.0 / 255.0, green: 84.0 / 255.0, blue: 88.0 / 255.0),
                isLightBody: true
            )
        }
    }

    private var filterChipColor: Color {
        switch filter {
        case .off: return Color(white: 0.45)
        case .y2:  return Color(red: 0.90, green: 0.74, blue: 0.12)
        case .o2:  return Color(red: 0.92, green: 0.46, blue: 0.10)
        case .r25: return PlataColors.crimsonAccent
        case .g11: return Color(red: 0.20, green: 0.64, blue: 0.30)
        case .bm:  return Color(red: 0.74, green: 0.77, blue: 0.82)
        case .st:  return Color(red: 0.88, green: 0.92, blue: 1.00)
        }
    }

    private var stackedLines: (top: String, bottom: String?) {
        let parts = stockCode.split(separator: " ", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            return (parts[0], parts[1])
        }
        return (stockCode, nil)
    }

    var body: some View {
        let theme = livery
        let lines = stackedLines
        let isLarge = windowSize.height >= 44
        // Authentic Leica-style camera-back recessed 35mm film memo window with twin brushed-steel retaining brackets:
        // Inset into matte-black Vulcanite leatherette, showing a crisp cylindrical 35mm film cartridge flank behind
        // recessed mineral glass (stock livery stripe + bold model typography + ISO · 36 EXP).
        let isWideBackWindow = windowSize.width >= 110
        ZStack {
            // 1. Milled recessed bezel pocket + dark charcoal foam light-seal gasket
            RoundedRectangle(cornerRadius: isLarge || isWideBackWindow ? 8.0 : 6.0, style: .continuous)
                .fill(Color(red: 9.0 / 255.0, green: 10.0 / 255.0, blue: 12.0 / 255.0))

            // 2. Curved 35mm cartridge flank seated deep behind mineral glass
            ZStack {
                theme.body

                HStack(spacing: 0) {
                    // Authentic cassette color-code vertical livery stripe
                    Rectangle()
                        .fill(theme.accent)
                        .frame(width: isWideBackWindow ? 9.0 : (isLarge ? 7.0 : 5.0))
                    Rectangle()
                        .fill(theme.isLightBody ? Color.black.opacity(0.24) : Color.white.opacity(0.22))
                        .frame(width: 0.9)

                    if isWideBackWindow {
                        // Wide Wetzlar Camera-Back Memo Window: generous 1-line model + crisp ISO · 36 + subtle silver DX strip
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(stockCode)
                                    .font(.system(size: 12.0, weight: .black, design: .monospaced))
                                    .tracking(0.4)
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.70)
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(PlataColors.crimsonAccent)
                                        .frame(width: 4.5, height: 4.5)
                                    Text("ISO \(iso) · 36")
                                        .font(.system(size: 7.8, weight: .bold, design: .monospaced))
                                        .tracking(0.30)
                                        .foregroundStyle(theme.subInk)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                            }
                            Spacer(minLength: 2)
                            // Authentic tiny silver DX checkerboard micro-mark on right flank of 35mm cartridge
                            VStack(spacing: 1.5) {
                                HStack(spacing: 1.5) {
                                    Rectangle().fill(theme.isLightBody ? Color.black.opacity(0.55) : Color.white.opacity(0.65)).frame(width: 4, height: 4)
                                    Rectangle().fill(theme.isLightBody ? Color.black.opacity(0.18) : Color.white.opacity(0.16)).frame(width: 4, height: 4)
                                }
                                HStack(spacing: 1.5) {
                                    Rectangle().fill(theme.isLightBody ? Color.black.opacity(0.18) : Color.white.opacity(0.16)).frame(width: 4, height: 4)
                                    Rectangle().fill(theme.isLightBody ? Color.black.opacity(0.55) : Color.white.opacity(0.65)).frame(width: 4, height: 4)
                                }
                                HStack(spacing: 1.5) {
                                    Rectangle().fill(theme.isLightBody ? Color.black.opacity(0.55) : Color.white.opacity(0.65)).frame(width: 4, height: 4)
                                    Rectangle().fill(theme.isLightBody ? Color.black.opacity(0.55) : Color.white.opacity(0.65)).frame(width: 4, height: 4)
                                }
                            }
                            .padding(.trailing, 3)
                        }
                        .padding(.horizontal, 8)
                    } else {
                        VStack(spacing: isLarge ? 2.5 : 0.5) {
                            Text(isLarge ? stockCode : lines.top)
                                .font(.system(size: isLarge ? 11.2 : (lines.bottom == nil ? 9.5 : 8.6), weight: .black, design: .monospaced))
                                .tracking(0.25)
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.62)
                            if isLarge {
                                HStack(spacing: 3.5) {
                                    Circle()
                                        .fill(PlataColors.crimsonAccent)
                                        .frame(width: 4.2, height: 4.2)
                                    Text("FILM · \(iso)")
                                        .font(.system(size: 7.6, weight: .heavy, design: .monospaced))
                                        .tracking(0.35)
                                        .foregroundStyle(theme.subInk)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                            } else if let bot = lines.bottom {
                                Text(bot)
                                    .font(.system(size: 8.8, weight: .heavy, design: .monospaced))
                                    .tracking(0.5)
                                    .foregroundStyle(theme.subInk)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.70)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, isLarge ? 5 : 3)
                    }
                }

                // Deep 3D cylindrical barrel curvature shading (curving away vertically past the cutout!)
                LinearGradient(
                    stops: [
                        .init(color: Color.black.opacity(0.64), location: 0.00),
                        .init(color: Color.black.opacity(0.12), location: 0.16),
                        .init(color: Color.white.opacity(theme.isLightBody ? 0.34 : 0.22), location: 0.30),
                        .init(color: Color.clear, location: 0.52),
                        .init(color: Color.black.opacity(0.18), location: 0.78),
                        .init(color: Color.black.opacity(0.72), location: 1.00)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                // Deep camera-door window shadow cast onto the recessed cassette surface
                RoundedRectangle(cornerRadius: isLarge || isWideBackWindow ? 5.0 : 4.0, style: .continuous)
                    .stroke(Color.black.opacity(0.92), lineWidth: 3.6)
                    .blur(radius: 1.5)
                    .allowsHitTesting(false)

                // Crisp mineral-glass diagonal reflection streak
                Canvas { ctx, size in
                    var streak = Path()
                    streak.move(to: CGPoint(x: size.width * 0.14, y: 0))
                    streak.addLine(to: CGPoint(x: size.width * 0.34, y: 0))
                    streak.addLine(to: CGPoint(x: size.width * 0.18, y: size.height))
                    streak.addLine(to: CGPoint(x: -size.width * 0.02, y: size.height))
                    streak.closeSubpath()
                    ctx.fill(
                        streak,
                        with: .linearGradient(
                            Gradient(colors: [Color.white.opacity(0.24), Color.white.opacity(0.02)]),
                            startPoint: CGPoint(x: size.width * 0.22, y: 0),
                            endPoint: CGPoint(x: size.width * 0.08, y: size.height)
                        )
                    )
                }
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: isLarge || isWideBackWindow ? 5.0 : 4.0, style: .continuous))
            .padding(isWideBackWindow ? 3.5 : (isLarge ? 3.5 : 2.6))

            // Authentic left/right machined steel film-memo retainer clips gripping the horizontal window
            if isWideBackWindow {
                HStack {
                    RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.78), Color(white: 0.42), Color(white: 0.62)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 2.6, height: 18)
                        .offset(x: -0.5)
                    Spacer()
                    RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.78), Color(white: 0.42), Color(white: 0.62)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 2.6, height: 18)
                        .offset(x: 0.5)
                }
                .allowsHitTesting(false)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: isLarge || isWideBackWindow ? 8.0 : 6.0, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: onDarkVulcanite
                            ? [
                                isDrawerOpen ? PlataColors.crimsonAccent.opacity(0.95) : Color.white.opacity(0.38),
                                Color(white: 0.34),
                                Color.white.opacity(0.22)
                            ]
                            : [
                                isDrawerOpen ? PlataColors.crimsonAccent.opacity(0.92) : Color.black.opacity(0.78),
                                Color.black.opacity(0.40),
                                Color.white.opacity(0.72)
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: isDrawerOpen ? 1.35 : (onDarkVulcanite ? 1.15 : 0.9)
                )
        )
        .shadow(color: Color.black.opacity(onDarkVulcanite ? 0.78 : 0.25), radius: onDarkVulcanite ? 4 : 1.5, y: 2)
        .frame(width: windowSize.width, height: windowSize.height)
    }
}

/// Proposal 3: Central 96pt Knurled-Bezel Brushed-Silver Shutter with Coaxial 3-Stop Curved Mechanical Collar Lever (f/1.4 · P · f/11).
struct CoaxialApertureShutterAssembly: View {
    let selectedMode: OpticalApertureMode
    let onSelectMode: (OpticalApertureMode) -> Void
    let onShutterTap: () -> Void
    let shutterAccessibilityLabel: String

    private let modes = OpticalApertureMode.allCases
    @State private var continuousIdx: CGFloat = 1 // 0 = f/1.4, 1 = P, 2 = f/11
    @State private var dragStartIdx: CGFloat? = nil
    @State private var lastDetent: Int = 1

    private func idxFor(_ mode: OpticalApertureMode) -> Int {
        modes.firstIndex(of: mode) ?? 1
    }

    var body: some View {
        // Angle offset in degrees: 0 -> +38° (left/7:30 f/1.4), 1 -> 0° (bottom/6:00 P), 2 -> -38° (right/4:30 f/11)
        let leverRotDeg = Double((1.0 - continuousIdx) * 38.0)

        ZStack(alignment: .top) {
            // 1. Recessed dark CNC curved arc track & engraved f/1.4 · P · f/11 markings hugging the lower shutter rim
            Canvas { ctx, size in
                let center = CGPoint(x: size.width * 0.5, y: 50.0)
                let trackR: CGFloat = 55.5

                // Deep milled dark curved track groove
                var groove = Path()
                groove.addArc(
                    center: center,
                    radius: trackR,
                    startAngle: .degrees(44),
                    endAngle: .degrees(136),
                    clockwise: false
                )
                ctx.stroke(
                    groove,
                    with: .color(Color(white: 0.03)),
                    style: StrokeStyle(lineWidth: 11.5, lineCap: .round)
                )
                // Inner rim metallic highlight
                ctx.stroke(
                    groove,
                    with: .color(Color.white.opacity(0.14)),
                    style: StrokeStyle(lineWidth: 12.6, lineCap: .round)
                )
                ctx.stroke(
                    groove,
                    with: .color(Color(white: 0.05)),
                    style: StrokeStyle(lineWidth: 10.6, lineCap: .round)
                )

                // Three tiny engraved detent pins inside the arc track (left f/1.4, center crimson P, right f/11)
                let stopAngles: [(idx: Int, deg: Double, isCenter: Bool)] = [
                    (0, 128.0, false),
                    (1, 90.0, true),
                    (2, 52.0, false)
                ]
                for stop in stopAngles {
                    let rad = stop.deg * .pi / 180.0
                    let pt = CGPoint(x: center.x + CGFloat(cos(rad)) * trackR, y: center.y + CGFloat(sin(rad)) * trackR)
                    let dotR: CGFloat = stop.isCenter ? 2.6 : 1.9
                    let dotRect = CGRect(x: pt.x - dotR, y: pt.y - dotR, width: dotR * 2, height: dotR * 2)
                    let isSel = idxFor(selectedMode) == stop.idx
                    let col: Color = stop.isCenter
                        ? PlataColors.crimsonAccent.opacity(isSel ? 1.0 : 0.72)
                        : Color.white.opacity(isSel ? 0.92 : 0.42)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(col))
                }

                // Crisp engraved mode labels flanking the coaxial arc (f/1.4 left, P lower-right of center tab, f/11 right)
                let lbl14 = ctx.resolve(
                    Text("f/1.4")
                        .font(.system(size: 10.5, weight: selectedMode == .shallow ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(selectedMode == .shallow ? Color.white : Color(white: 0.72))
                )
                ctx.draw(lbl14, at: CGPoint(x: center.x - 58.0, y: center.y + 38.0), anchor: .center)

                let lblP = ctx.resolve(
                    Text("P")
                        .font(.system(size: 10.5, weight: selectedMode == .balanced ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(selectedMode == .balanced ? PlataColors.crimsonReadout : Color(white: 0.70))
                )
                ctx.draw(lblP, at: CGPoint(x: center.x + 19.5, y: center.y + 68.5), anchor: .center)

                let lbl11 = ctx.resolve(
                    Text("f/11")
                        .font(.system(size: 10.5, weight: selectedMode == .deep ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(selectedMode == .deep ? Color.white : Color(white: 0.72))
                )
                ctx.draw(lbl11, at: CGPoint(x: center.x + 58.0, y: center.y + 38.0), anchor: .center)
            }
            .frame(width: 164, height: 138)
            .allowsHitTesting(false)

            // 2. Sculpted Coaxial Brushed-Silver Finger Lever Tab pivoting cleanly around the shutter axis (center at y=50)
            ZStack {
                // Machined concentric ring shoulder + protruding sculpted silver thumb tab
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width * 0.5, y: 50.0)
                    // Subtle tapered brushed-silver paddle extending straight down from rim (46pt..72pt)
                    var tab = Path()
                    tab.move(to: CGPoint(x: c.x - 10.5, y: c.y + 42.0))
                    tab.addLine(to: CGPoint(x: c.x + 10.5, y: c.y + 42.0))
                    tab.addLine(to: CGPoint(x: c.x + 7.2, y: c.y + 68.0))
                    tab.addQuadCurve(to: CGPoint(x: c.x - 7.2, y: c.y + 68.0), control: CGPoint(x: c.x, y: c.y + 74.5))
                    tab.closeSubpath()

                    // Cast drop shadow onto matte-black vulcanite
                    ctx.drawLayer { layer in
                        layer.addFilter(.shadow(color: Color.black.opacity(0.82), radius: 3.5, x: 0, y: 2.5))
                        layer.fill(
                            tab,
                            with: .linearGradient(
                                Gradient(colors: [Color(white: 0.90), Color(white: 0.64), Color(white: 0.82), Color(white: 0.44)]),
                                startPoint: CGPoint(x: c.x - 10, y: c.y + 42),
                                endPoint: CGPoint(x: c.x + 10, y: c.y + 73)
                            )
                        )
                    }
                    ctx.stroke(
                        tab,
                        with: .linearGradient(
                            Gradient(colors: [Color.white.opacity(0.85), Color.black.opacity(0.65)]),
                            startPoint: CGPoint(x: c.x - 8, y: c.y + 44),
                            endPoint: CGPoint(x: c.x + 8, y: c.y + 72)
                        ),
                        lineWidth: 0.85
                    )

                    // Recessed glossy crimson enamel jewel dot on the finger lever paddle
                    let dotR: CGFloat = 3.2
                    let dotC = CGPoint(x: c.x, y: c.y + 57.5)
                    let dotRect = CGRect(x: dotC.x - dotR, y: dotC.y - dotR, width: dotR * 2, height: dotR * 2)
                    ctx.fill(
                        Path(ellipseIn: dotRect),
                        with: .radialGradient(
                            Gradient(colors: [Color(red: 230.0 / 255.0, green: 48.0 / 255.0, blue: 54.0 / 255.0), Color(red: 138.0 / 255.0, green: 14.0 / 255.0, blue: 20.0 / 255.0)]),
                            center: CGPoint(x: dotC.x - 1.0, y: dotC.y - 1.0),
                            startRadius: 0.5,
                            endRadius: dotR
                        )
                    )
                    ctx.stroke(Path(ellipseIn: dotRect), with: .color(Color.black.opacity(0.65)), lineWidth: 0.7)
                }
            }
            .frame(width: 164, height: 138)
            .rotationEffect(.degrees(leverRotDeg), anchor: UnitPoint(x: 0.5, y: 50.0 / 138.0))
            .allowsHitTesting(false)

            // 3. Dedicated lower coaxial lever touch surface (cleanly separated from the 96pt inner shutter button!)
            Color.clear
                .frame(width: 160, height: 46)
                .offset(y: 94)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            if dragStartIdx == nil {
                                dragStartIdx = continuousIdx
                                lastDetent = idxFor(selectedMode)
                            }
                            let start = dragStartIdx ?? continuousIdx
                            let raw = min(max(start + val.translation.width / 42.0, -0.12), 2.12)
                            continuousIdx = raw
                            let nearest = min(max(Int(raw.rounded()), 0), modes.count - 1)
                            if nearest != lastDetent {
                                lastDetent = nearest
                                HapticEngine.shared.switchSnap()
                                SoundEngine.shared.playSwitchSnap()
                                onSelectMode(modes[nearest])
                            }
                        }
                        .onEnded { val in
                            let wasTap = abs(val.translation.width) < 7 && abs(val.translation.height) < 7
                            let target: Int
                            if wasTap {
                                if val.location.x < 54 {
                                    target = 0
                                } else if val.location.x > 106 {
                                    target = 2
                                } else {
                                    target = 1
                                }
                                if target != idxFor(selectedMode) {
                                    HapticEngine.shared.switchSnap()
                                    SoundEngine.shared.playSwitchSnap()
                                    onSelectMode(modes[target])
                                }
                            } else {
                                target = min(max(Int(continuousIdx.rounded()), 0), modes.count - 1)
                                if target != idxFor(selectedMode) {
                                    onSelectMode(modes[target])
                                }
                            }
                            dragStartIdx = nil
                            withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                                continuousIdx = CGFloat(target)
                            }
                        }
                )
                .accessibilityLabel("光圈快门组合拨环，当前 \(selectedMode.rawValue) \(selectedMode.localizedTitle)")

            // 4. Pure Central 96pt Knurled-Bezel Brushed-Silver Concentric Shutter Button sitting proudly on top
            Button {
                onShutterTap()
            } label: {
                LatheTurnedShutterAssembly(outerDiameter: 96)
            }
            .buttonStyle(MachinedShutterButtonStyle())
            .padding(.top, 2)
            .accessibilityLabel(shutterAccessibilityLabel)
        }
        .frame(width: 164, height: 140)
        .onAppear {
            let idx = idxFor(selectedMode)
            continuousIdx = CGFloat(idx)
            lastDetent = idx
        }
        .onChange(of: selectedMode) { _, next in
            if dragStartIdx == nil {
                let idx = idxFor(next)
                lastDetent = idx
                withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                    continuousIdx = CGFloat(idx)
                }
            }
        }
    }
}

/// Classic compact German flush-inset curved-dial mechanical frame counter window (even numerals, odd dots, crimson milestones & top pointer).
struct FlushArcFrameCounter: View {
    let frameCount: Int
    let onTap: () -> Void
    let onLongPressReset: () -> Void

    @State private var animatedCount: CGFloat = 0

    var body: some View {
        ZStack {
            // Flush-inset recessed stadium slot (zero bulky protruding bezel!)
            Capsule(style: .continuous)
                .fill(Color(red: 7.0 / 255.0, green: 8.0 / 255.0, blue: 10.0 / 255.0))
                .overlay {
                    Canvas { ctx, size in
                        let cx = size.width * 0.5
                        let cy = size.height * 0.56
                        let pxPerFrame: CGFloat = 11.2

                        // Subtle curved dark matte drum gradient
                        ctx.fill(
                            Path(CGRect(origin: .zero, size: size)),
                            with: .linearGradient(
                                Gradient(colors: [Color.black.opacity(0.65), Color(white: 0.14), Color.black.opacity(0.75)]),
                                startPoint: CGPoint(x: 0, y: 0),
                                endPoint: CGPoint(x: size.width, y: 0)
                            )
                        )

                        let centerIdx = Int(animatedCount.rounded())
                        for n in (centerIdx - 4)...(centerIdx + 4) {
                            guard n >= 0 && n <= 36 else { continue }
                            let delta = CGFloat(n) - animatedCount
                            let x = cx + delta * pxPerFrame
                            guard x > -8 && x < size.width + 8 else { continue }
                            let normDist = min(abs(delta) / 3.0, 1.0)
                            let alpha = Double(1.0 - normDist * normDist * 0.80)
                            // Gentle cylindrical arc vertical curve
                            let yCurve = cy + (delta * delta) * 0.28
                            let isMilestone = (n == 12 || n == 24 || n == 36)

                            if n % 2 == 0 {
                                let resolved = ctx.resolve(
                                    Text("\(n)")
                                        .font(.system(size: abs(delta) < 0.45 ? 10.2 : 8.6, weight: .bold, design: .monospaced))
                                        .foregroundStyle(isMilestone ? PlataColors.crimsonReadout.opacity(alpha) : Color.white.opacity(alpha))
                                )
                                ctx.draw(resolved, at: CGPoint(x: x, y: yCurve), anchor: .center)
                            } else {
                                let dotR: CGFloat = abs(delta) < 0.45 ? 1.5 : 1.15
                                let rect = CGRect(x: x - dotR, y: yCurve - dotR, width: dotR * 2, height: dotR * 2)
                                ctx.fill(Path(ellipseIn: rect), with: .color(Color.white.opacity(alpha * 0.85)))
                            }
                        }

                        // Fixed crimson downward index triangle at top-center
                        var tri = Path()
                        tri.move(to: CGPoint(x: cx, y: 4.5))
                        tri.addLine(to: CGPoint(x: cx - 3.0, y: 0.5))
                        tri.addLine(to: CGPoint(x: cx + 3.0, y: 0.5))
                        tri.closeSubpath()
                        ctx.fill(tri, with: .color(PlataColors.crimsonAccent))

                        // Subtle domed magnifying glass specular reflection
                        var glare = Path()
                        glare.move(to: CGPoint(x: size.width * 0.12, y: 0))
                        glare.addLine(to: CGPoint(x: size.width * 0.34, y: 0))
                        glare.addLine(to: CGPoint(x: size.width * 0.22, y: size.height))
                        glare.addLine(to: CGPoint(x: size.width * 0.04, y: size.height))
                        glare.closeSubpath()
                        ctx.fill(glare, with: .color(Color.white.opacity(0.14)))
                    }
                    .clipShape(Capsule(style: .continuous))
                }
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.black.opacity(0.95), Color.white.opacity(0.28)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.0
                        )
                )
        }
        .frame(width: 60, height: 22)
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
        .onLongPressGesture(minimumDuration: 0.45) {
            onLongPressReset()
        }
        .onAppear {
            animatedCount = CGFloat(min(max(frameCount, 0), 36))
        }
        .onChange(of: frameCount) { _, next in
            withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) {
                animatedCount = CGFloat(min(max(next, 0), 36))
            }
        }
        .accessibilityLabel("机械过片计数器，当前第 \(frameCount) 张，满卷 36 张")
    }
}

/// Variation 2 Two-Tone Dark-Chrome & Brushed-Silver Fluted Lens Barrel Focal Ring (28 · 35mm · 50).
struct LensBarrelFocalWheel: View {
    let selectedFocal: FramelineFocal
    let onSelectFocal: (FramelineFocal) -> Void

    @State private var continuousPos: CGFloat = 0 // 0 = 28mm, 1 = 35mm, 2 = 50mm
    @State private var dragStartPos: CGFloat? = nil
    @State private var lastDetentIdx: Int = 0

    private let focals = FramelineFocal.allCases

    private func indexFor(_ focal: FramelineFocal) -> Int {
        focals.firstIndex(of: focal) ?? 0
    }

    var body: some View {
        // Recessed CNC housing containing the wide, sleek two-tone rotatable metal lens barrel
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let knurlH = h * 0.41
            let scaleH = h - knurlH

            ZStack {
                // Two-tone cylindrical metal drum: Upper brushed-silver fluted knurling + Lower satin black-chrome engraved scale
                Canvas { ctx, size in
                    let cx = size.width * 0.5
                    let radius = size.width * 0.52

                    // 1) Upper brushed-silver fine CNC fluted ribs (cosine cylindrical foreshortening)
                    let knurlRect = CGRect(x: 0, y: 0, width: size.width, height: knurlH)
                    ctx.fill(Path(knurlRect), with: .color(Color(white: 0.44)))

                    let ribCount = 58
                    let phaseOffset = continuousPos * 10.0
                    for i in -2...(ribCount + 2) {
                        let u = (CGFloat(i) - phaseOffset.truncatingRemainder(dividingBy: 1.0)) / CGFloat(ribCount)
                        let theta = (u - 0.5) * .pi
                        guard abs(theta) < .pi * 0.49 else { continue }
                        let x = cx + sin(theta) * radius
                        let nextTheta = ((u + 1.0 / CGFloat(ribCount)) - 0.5) * .pi
                        let ribW = max(1.0, abs(sin(nextTheta) - sin(theta)) * radius)
                        let cosShade = cos(theta)
                        let light = 0.26 + 0.66 * pow(cosShade, 0.72)

                        let brightRect = CGRect(x: x - ribW * 0.48, y: 0, width: ribW * 0.54, height: knurlH)
                        let darkRect = CGRect(x: x + ribW * 0.06, y: 0, width: ribW * 0.46, height: knurlH)
                        ctx.fill(Path(brightRect), with: .color(Color(white: min(0.93, light + 0.04))))
                        ctx.fill(Path(darkRect), with: .color(Color(white: max(0.18, light * 0.66))))
                    }
                    // Subtle vertical metallic sheen over the silver fluted ribs
                    ctx.fill(
                        Path(knurlRect),
                        with: .linearGradient(
                            Gradient(colors: [Color.black.opacity(0.28), Color.white.opacity(0.14), Color.black.opacity(0.32)]),
                            startPoint: CGPoint(x: 0, y: 0),
                            endPoint: CGPoint(x: 0, y: knurlH)
                        )
                    )

                    // 2) Lower satin BLACK-CHROME engraved focal scale band (Variation 2 two-tone contrast!)
                    let scaleRect = CGRect(x: 0, y: knurlH, width: size.width, height: scaleH)
                    ctx.fill(
                        Path(scaleRect),
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: Color(white: 0.03), location: 0.00),
                                .init(color: Color(white: 0.13), location: 0.18),
                                .init(color: Color(white: 0.24), location: 0.50),
                                .init(color: Color(white: 0.13), location: 0.82),
                                .init(color: Color(white: 0.03), location: 1.00)
                            ]),
                            startPoint: CGPoint(x: 0, y: knurlH),
                            endPoint: CGPoint(x: size.width, y: knurlH)
                        )
                    )
                    // Subtle vertical cylindrical highlight across black-chrome scale
                    ctx.fill(
                        Path(scaleRect),
                        with: .linearGradient(
                            Gradient(colors: [Color.black.opacity(0.55), Color.white.opacity(0.08), Color.black.opacity(0.45)]),
                            startPoint: CGPoint(x: 0, y: knurlH),
                            endPoint: CGPoint(x: 0, y: size.height)
                        )
                    )

                    // Deep machined parting seam groove between silver knurling & black-chrome scale
                    ctx.fill(Path(CGRect(x: 0, y: knurlH - 0.8, width: size.width, height: 1.8)), with: .color(Color.black.opacity(0.95)))
                    ctx.fill(Path(CGRect(x: 0, y: knurlH + 1.0, width: size.width, height: 0.55)), with: .color(Color.white.opacity(0.20)))

                    // Fixed crimson downward triangle index pointer neatly nestled at top-center of black-chrome scale
                    var tri = Path()
                    let triTop = knurlH + 1.5
                    tri.move(to: CGPoint(x: cx, y: triTop + 4.4))
                    tri.addLine(to: CGPoint(x: cx - 3.6, y: triTop))
                    tri.addLine(to: CGPoint(x: cx + 3.6, y: triTop))
                    tri.closeSubpath()
                    ctx.fill(tri, with: .color(PlataColors.crimsonAccent))

                    // Laser-engraved white/silver numerals along the rotating black-chrome drum
                    let allStops: [(pos: CGFloat, label: String, isReal: Bool)] = [
                        (-1.0, "24", false),
                        (0.0,  "28", true),
                        (1.0,  "35", true),
                        (2.0,  "50", true),
                        (3.0,  "75", false)
                    ]
                    let radiansPerStop: CGFloat = 0.50

                    for stop in allStops {
                        let dTheta = (stop.pos - continuousPos) * radiansPerStop
                        guard abs(dTheta) < .pi * 0.44 else { continue }
                        let x = cx + sin(dTheta) * radius
                        let cosA = cos(dTheta)
                        let distFromCenter = abs(stop.pos - continuousPos)
                        let isActive = stop.isReal && distFromCenter < 0.35
                        let textStr = isActive ? "\(stop.label)mm" : stop.label
                        let fontSize: CGFloat = isActive ? 13.0 : 11.2
                        let textAlpha = Double(pow(cosA, 1.25)) * (stop.isReal ? (isActive ? 0.98 : 0.68) : 0.34)
                        let resolved = ctx.resolve(
                            Text(textStr)
                                .font(.system(size: fontSize, weight: isActive ? .bold : .medium, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(textAlpha))
                        )
                        ctx.draw(resolved, at: CGPoint(x: x, y: knurlH + scaleH * 0.55), anchor: .center)
                    }

                    // Cylindrical ambient shadow vignette at left & right milled pocket walls
                    ctx.fill(
                        Path(CGRect(origin: .zero, size: size)),
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: Color.black.opacity(0.88), location: 0.0),
                                .init(color: Color.black.opacity(0.24), location: 0.14),
                                .init(color: Color.clear, location: 0.34),
                                .init(color: Color.clear, location: 0.66),
                                .init(color: Color.black.opacity(0.24), location: 0.86),
                                .init(color: Color.black.opacity(0.88), location: 1.0)
                            ]),
                            startPoint: .zero,
                            endPoint: CGPoint(x: size.width, y: 0)
                        )
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .stroke(Color.black.opacity(0.90), lineWidth: 1.0)
                )
            }
            .padding(3.5)
            .background(Color(white: 0.03), in: RoundedRectangle(cornerRadius: 10.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.22), Color.white.opacity(0.08), Color.white.opacity(0.28)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.95
                    )
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        if dragStartPos == nil {
                            dragStartPos = continuousPos
                            lastDetentIdx = Int(continuousPos.rounded())
                        }
                        let start = dragStartPos ?? continuousPos
                        let deltaStops = -val.translation.width / max(w * 0.26, 60)
                        let raw = min(max(start + deltaStops, -0.15), 2.15)
                        continuousPos = raw
                        let nearest = min(max(Int(raw.rounded()), 0), focals.count - 1)
                        if nearest != lastDetentIdx {
                            lastDetentIdx = nearest
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playFilterClick()
                            onSelectFocal(focals[nearest])
                        }
                    }
                    .onEnded { val in
                        let wasTap = abs(val.translation.width) < 7 && abs(val.translation.height) < 7
                        let targetIdx: Int
                        if wasTap {
                            if val.location.x < w * 0.34 {
                                targetIdx = 0
                            } else if val.location.x > w * 0.66 {
                                targetIdx = 2
                            } else {
                                targetIdx = 1
                            }
                            if targetIdx != indexFor(selectedFocal) {
                                HapticEngine.shared.switchSnap()
                                SoundEngine.shared.playFilterClick()
                                onSelectFocal(focals[targetIdx])
                            }
                        } else {
                            targetIdx = min(max(Int(continuousPos.rounded()), 0), focals.count - 1)
                            if targetIdx != indexFor(selectedFocal) {
                                onSelectFocal(focals[targetIdx])
                            }
                        }
                        dragStartPos = nil
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                            continuousPos = CGFloat(targetIdx)
                        }
                    }
            )
        }
        .frame(height: 54)
        .onAppear {
            let idx = indexFor(selectedFocal)
            continuousPos = CGFloat(idx)
            lastDetentIdx = idx
        }
        .onChange(of: selectedFocal) { _, newFocal in
            if dragStartPos == nil {
                let idx = indexFor(newFocal)
                lastDetentIdx = idx
                withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                    continuousPos = CGFloat(idx)
                }
            }
        }
    }
}

/// Symmetrical Left-Edge Exposed Half-Moon Aspect Format Dial (Mirror Twin of Right EV Dial).
struct HalfMoonFormatDial: View {
    let activeFormat: EaselFormat
    let onSelectFormat: (EaselFormat) -> Void

    private let formats: [EaselFormat] = [.cinemaWide, .square, .threeFour, .fourThree, .threeTwo]
    @State private var continuousIdx: CGFloat = 2
    @State private var dragStartIdx: CGFloat? = nil
    @State private var lastDetent: Int = 2

    private func idxFor(_ f: EaselFormat) -> Int {
        formats.firstIndex(of: f) ?? 2
    }

    var body: some View {
        ZStack(alignment: .trailing) {
            Canvas { ctx, size in
                let pivot = CGPoint(x: -size.width * 0.08, y: size.height * 0.5)
                let outerR = size.height * 0.49
                let gearR = outerR - 4.0
                let faceR = gearR - 6.5

                // 1) Deep CNC dark-chrome semicircular housing cutout
                let cutoutRect = CGRect(x: pivot.x - outerR, y: pivot.y - outerR, width: outerR * 2, height: outerR * 2)
                ctx.fill(Path(ellipseIn: cutoutRect), with: .color(Color(white: 0.04)))
                ctx.stroke(
                    Path(ellipseIn: cutoutRect),
                    with: .linearGradient(
                        Gradient(colors: [Color.white.opacity(0.28), Color.black.opacity(0.9)]),
                        startPoint: CGPoint(x: size.width, y: 0),
                        endPoint: CGPoint(x: 0, y: size.height)
                    ),
                    lineWidth: 1.4
                )

                // 2) Rotating brushed-silver gear-knurled outer rim (56 sharp metallic teeth)
                let gearRect = CGRect(x: pivot.x - gearR, y: pivot.y - gearR, width: gearR * 2, height: gearR * 2)
                ctx.fill(
                    Path(ellipseIn: gearRect),
                    with: .linearGradient(
                        Gradient(colors: [Color(white: 0.86), Color(white: 0.52), Color(white: 0.28), Color(white: 0.72)]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: size.width, y: size.height)
                    )
                )
                let toothCount = 56
                let rotRad = Double(continuousIdx) * 0.46
                for i in 0..<toothCount {
                    let a = (Double(i) / Double(toothCount)) * .pi * 2.0 + rotRad
                    guard cos(a) > -0.2 else { continue }
                    let p0 = CGPoint(x: pivot.x + CGFloat(cos(a)) * (faceR + 0.5), y: pivot.y + CGFloat(sin(a)) * (faceR + 0.5))
                    let p1 = CGPoint(x: pivot.x + CGFloat(cos(a)) * gearR, y: pivot.y + CGFloat(sin(a)) * gearR)
                    var tooth = Path()
                    tooth.move(to: p0)
                    tooth.addLine(to: p1)
                    ctx.stroke(tooth, with: .color(Color.black.opacity(0.58)), lineWidth: 1.15)
                }

                // 3) Matte-black anodized inner dial face + Variation 2 brushed-silver machined axle hub cap
                let faceRect = CGRect(x: pivot.x - faceR, y: pivot.y - faceR, width: faceR * 2, height: faceR * 2)
                ctx.fill(
                    Path(ellipseIn: faceRect),
                    with: .radialGradient(
                        Gradient(colors: [Color(white: 0.17), Color(white: 0.08)]),
                        center: CGPoint(x: pivot.x + faceR * 0.35, y: pivot.y - faceR * 0.2),
                        startRadius: 4,
                        endRadius: faceR
                    )
                )
                ctx.stroke(Path(ellipseIn: faceRect), with: .color(Color.white.opacity(0.18)), lineWidth: 0.75)

                // Brushed-silver center axle hub cap (peeking from left edge, signature Variation 2 detail)
                let hubR = faceR * 0.36
                let hubRect = CGRect(x: pivot.x - hubR, y: pivot.y - hubR, width: hubR * 2, height: hubR * 2)
                ctx.fill(
                    Path(ellipseIn: hubRect),
                    with: .linearGradient(
                        Gradient(colors: [Color(white: 0.90), Color(white: 0.62), Color(white: 0.42), Color(white: 0.78)]),
                        startPoint: CGPoint(x: pivot.x - hubR, y: pivot.y - hubR),
                        endPoint: CGPoint(x: pivot.x + hubR, y: pivot.y + hubR)
                    )
                )
                ctx.stroke(Path(ellipseIn: hubRect), with: .color(Color.black.opacity(0.75)), lineWidth: 1.0)
                let hubInner = hubRect.insetBy(dx: 1.2, dy: 1.2)
                ctx.stroke(Path(ellipseIn: hubInner), with: .color(Color.white.opacity(0.45)), lineWidth: 0.6)

                // 4) Engraved aspect ratio markings along the matte-black annular track
                let radPerItem: Double = 0.47 // ~26.9 deg per stop
                let labelR = faceR * 0.69
                for (i, fmt) in formats.enumerated() {
                    let delta = Double(i) - Double(continuousIdx)
                    let angle = delta * radPerItem
                    guard abs(angle) < 1.25 else { continue }
                    let lx = pivot.x + CGFloat(cos(angle)) * labelR
                    let ly = pivot.y + CGFloat(sin(angle)) * labelR
                    let isActive = abs(delta) < 0.42
                    let alpha = max(0.24, cos(angle * 1.05))
                    let resolved = ctx.resolve(
                        Text(fmt.rawValue)
                            .font(.system(size: isActive ? 12.0 : 10.0, weight: isActive ? .bold : .medium, design: .monospaced))
                            .foregroundStyle(isActive ? Color.white : Color(white: 0.78).opacity(alpha))
                    )
                    ctx.draw(resolved, at: CGPoint(x: lx, y: ly), anchor: .center)
                }

                // 5) Fixed 3 o'clock index tick right on the outer rim
                var idxTick = Path()
                idxTick.move(to: CGPoint(x: pivot.x + outerR + 2.0, y: pivot.y))
                idxTick.addLine(to: CGPoint(x: pivot.x + outerR + 8.5, y: pivot.y))
                ctx.stroke(idxTick, with: .color(Color.white.opacity(0.95)), lineWidth: 1.8)
            }
        }
        .frame(width: 78, height: 138)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { val in
                    if dragStartIdx == nil {
                        dragStartIdx = continuousIdx
                        lastDetent = idxFor(activeFormat)
                    }
                    let start = dragStartIdx ?? continuousIdx
                    // Drag down pulls upper items down into 3 o'clock -> decreases index; drag up brings lower items up -> increases index
                    let delta = -val.translation.height / 28.0
                    let raw = min(max(start + delta, -0.2), CGFloat(formats.count - 1) + 0.2)
                    continuousIdx = raw
                    let nearest = min(max(Int(raw.rounded()), 0), formats.count - 1)
                    if nearest != lastDetent {
                        lastDetent = nearest
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        onSelectFormat(formats[nearest])
                    }
                }
                .onEnded { val in
                    let wasTap = abs(val.translation.width) < 7 && abs(val.translation.height) < 7
                    let target: Int
                    if wasTap {
                        let cur = idxFor(activeFormat)
                        target = (val.location.y < 69) ? max(0, cur - 1) : min(formats.count - 1, cur + 1)
                        if target != cur {
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                            onSelectFormat(formats[target])
                        }
                    } else {
                        target = min(max(Int(continuousIdx.rounded()), 0), formats.count - 1)
                        if target != idxFor(activeFormat) {
                            onSelectFormat(formats[target])
                        }
                    }
                    dragStartIdx = nil
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                        continuousIdx = CGFloat(target)
                    }
                }
        )
        .onAppear {
            let idx = idxFor(activeFormat)
            continuousIdx = CGFloat(idx)
            lastDetent = idx
        }
        .onChange(of: activeFormat) { _, next in
            if dragStartIdx == nil {
                let idx = idxFor(next)
                lastDetent = idx
                withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                    continuousIdx = CGFloat(idx)
                }
            }
        }
        .accessibilityLabel("画幅转盘 \(activeFormat.rawValue)")
    }
}

/// Proposal D's signature Right-Edge Exposed Half-Moon Mechanical EV Exposure Dial (+2 .. -2 EV, 1/3-stop detents).
struct HalfMoonEVDial: View {
    let evBias: Float
    let onEVChange: (Float, Bool) -> Void // (newEV, isZeroSnap)

    @State private var continuousEV: CGFloat = 0
    @State private var dragStartEV: CGFloat? = nil
    @State private var lastEmittedEV: Float = 0
    @State private var lastEVTapTime: CFTimeInterval = 0

    var body: some View {
        let isOffset = abs(evBias) > 0.05
        ZStack(alignment: .leading) {
            Canvas { ctx, size in
                let pivot = CGPoint(x: size.width * 1.08, y: size.height * 0.5)
                let outerR = size.height * 0.49
                let gearR = outerR - 4.0
                let faceR = gearR - 6.5

                // 1) Deep CNC dark-chrome semicircular housing cutout
                let cutoutRect = CGRect(x: pivot.x - outerR, y: pivot.y - outerR, width: outerR * 2, height: outerR * 2)
                ctx.fill(Path(ellipseIn: cutoutRect), with: .color(Color(white: 0.04)))
                ctx.stroke(
                    Path(ellipseIn: cutoutRect),
                    with: .linearGradient(
                        Gradient(colors: [Color.white.opacity(0.28), Color.black.opacity(0.9)]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: size.width, y: size.height)
                    ),
                    lineWidth: 1.4
                )

                // 2) Rotating brushed-silver gear-knurled outer rim (56 metallic teeth)
                let gearRect = CGRect(x: pivot.x - gearR, y: pivot.y - gearR, width: gearR * 2, height: gearR * 2)
                ctx.fill(
                    Path(ellipseIn: gearRect),
                    with: .linearGradient(
                        Gradient(colors: [Color(white: 0.86), Color(white: 0.52), Color(white: 0.28), Color(white: 0.72)]),
                        startPoint: CGPoint(x: size.width, y: 0),
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )
                let toothCount = 56
                let rotRad = Double(continuousEV) * 0.46
                for i in 0..<toothCount {
                    let a = (Double(i) / Double(toothCount)) * .pi * 2.0 + rotRad
                    guard cos(a) < 0.2 else { continue }
                    let p0 = CGPoint(x: pivot.x + CGFloat(cos(a)) * (faceR + 0.5), y: pivot.y + CGFloat(sin(a)) * (faceR + 0.5))
                    let p1 = CGPoint(x: pivot.x + CGFloat(cos(a)) * gearR, y: pivot.y + CGFloat(sin(a)) * gearR)
                    var tooth = Path()
                    tooth.move(to: p0)
                    tooth.addLine(to: p1)
                    ctx.stroke(tooth, with: .color(Color.black.opacity(0.58)), lineWidth: 1.15)
                }

                // 3) Matte-black anodized inner dial face + Variation 2 brushed-silver machined axle hub cap
                let faceRect = CGRect(x: pivot.x - faceR, y: pivot.y - faceR, width: faceR * 2, height: faceR * 2)
                ctx.fill(
                    Path(ellipseIn: faceRect),
                    with: .radialGradient(
                        Gradient(colors: [Color(white: 0.17), Color(white: 0.08)]),
                        center: CGPoint(x: pivot.x - faceR * 0.35, y: pivot.y - faceR * 0.2),
                        startRadius: 4,
                        endRadius: faceR
                    )
                )
                ctx.stroke(Path(ellipseIn: faceRect), with: .color(Color.white.opacity(0.18)), lineWidth: 0.75)

                // Brushed-silver center axle hub cap (exact mirror of Left Format Dial hub cap)
                let hubR = faceR * 0.36
                let hubRect = CGRect(x: pivot.x - hubR, y: pivot.y - hubR, width: hubR * 2, height: hubR * 2)
                ctx.fill(
                    Path(ellipseIn: hubRect),
                    with: .linearGradient(
                        Gradient(colors: [Color(white: 0.90), Color(white: 0.62), Color(white: 0.42), Color(white: 0.78)]),
                        startPoint: CGPoint(x: pivot.x - hubR, y: pivot.y - hubR),
                        endPoint: CGPoint(x: pivot.x + hubR, y: pivot.y + hubR)
                    )
                )
                ctx.stroke(Path(ellipseIn: hubRect), with: .color(Color.black.opacity(0.75)), lineWidth: 1.0)
                let hubInner = hubRect.insetBy(dx: 1.2, dy: 1.2)
                ctx.stroke(Path(ellipseIn: hubInner), with: .color(Color.white.opacity(0.45)), lineWidth: 0.6)

                // 4) Fine 1/3-EV radial ticks + engraved +2, +1, 0, -1, -2 stops (crimson negatives!)
                let radPerEV: Double = 0.45
                for t in -6...6 {
                    let stopEV = Double(t) / 3.0
                    let deltaEV = stopEV - Double(continuousEV)
                    let angle = Double.pi + deltaEV * radPerEV
                    guard abs(deltaEV * radPerEV) < 1.28 else { continue }
                    let isMajor = (t % 3 == 0)
                    let rIn = faceR * (isMajor ? 0.85 : 0.90)
                    let rOut = faceR * 0.98
                    var tick = Path()
                    tick.move(to: CGPoint(x: pivot.x + CGFloat(cos(angle)) * rIn, y: pivot.y + CGFloat(sin(angle)) * rIn))
                    tick.addLine(to: CGPoint(x: pivot.x + CGFloat(cos(angle)) * rOut, y: pivot.y + CGFloat(sin(angle)) * rOut))
                    let tickColor = stopEV < -0.05
                        ? PlataColors.crimsonReadout.opacity(isMajor ? 0.92 : 0.45)
                        : Color.white.opacity(isMajor ? 0.85 : 0.36)
                    ctx.stroke(tick, with: .color(tickColor), lineWidth: isMajor ? 1.25 : 0.7)
                }

                let labelR = faceR * 0.67
                for stop in [-2, -1, 0, 1, 2] {
                    let deltaEV = Double(stop) - Double(continuousEV)
                    let angle = Double.pi + deltaEV * radPerEV
                    guard abs(deltaEV * radPerEV) < 1.25 else { continue }
                    let lx = pivot.x + CGFloat(cos(angle)) * labelR
                    let ly = pivot.y + CGFloat(sin(angle)) * labelR
                    let isActive = abs(deltaEV) < 0.35
                    let alpha = max(0.24, cos(deltaEV * radPerEV * 1.05))
                    let labelStr = stop > 0 ? "+\(stop)" : "\(stop)"
                    let fg: Color = stop < 0
                        ? PlataColors.crimsonReadout.opacity(isActive ? 1.0 : alpha)
                        : (isActive ? Color.white : Color(white: 0.82).opacity(alpha))
                    let resolved = ctx.resolve(
                        Text(labelStr)
                            .font(.system(size: isActive ? 12.5 : 10.5, weight: isActive ? .bold : .semibold, design: .monospaced))
                            .foregroundStyle(fg)
                    )
                    ctx.draw(resolved, at: CGPoint(x: lx, y: ly), anchor: .center)
                }

                // 5) Fixed 9 o'clock index tick on left outer rim (glows crimson when EV != 0)
                var idxTick = Path()
                idxTick.move(to: CGPoint(x: pivot.x - outerR - 8.5, y: pivot.y))
                idxTick.addLine(to: CGPoint(x: pivot.x - outerR - 2.0, y: pivot.y))
                ctx.stroke(idxTick, with: .color(isOffset ? PlataColors.crimsonReadout : Color.white.opacity(0.95)), lineWidth: 1.8)
            }

            // Symmetrical recessed sapphire-glass EV readout window at UPPER-LEFT shoulder (10:30, zero thumb occlusion!)
            // Exact mirror twin of HalfMoonShutterDial's upper-right live shutter window.
            ZStack {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.03), Color(white: 0.08), Color(white: 0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.32), Color(white: 0.28), Color.white.opacity(0.18)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.9
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.6, style: .continuous)
                            .stroke(Color.black.opacity(0.90), lineWidth: 0.8)
                            .padding(1)
                    )
                    .shadow(color: .black.opacity(0.75), radius: 2, y: 1)

                Text(isOffset ? String(format: "%+.1f EV", evBias) : "0.0 EV")
                    .font(.system(size: 8.8, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .tracking(0.2)
                    .foregroundStyle(isOffset ? PlataColors.crimsonReadout : Color(white: 0.86))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 4)
            }
            .frame(width: 48, height: 19)
            .offset(x: -50, y: -56)
            .allowsHitTesting(false)
        }
        .frame(width: 78, height: 138)
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { val in
                    if dragStartEV == nil {
                        dragStartEV = continuousEV
                        lastEmittedEV = evBias
                    }
                    let start = dragStartEV ?? continuousEV
                    // Dragging down rolls +1/+2 down into 9 o'clock (+EV); dragging up rolls -1/-2 up into 9 o'clock (-EV)
                    let raw = min(max(start + val.translation.height / 36.0, -2.0), 2.0)
                    continuousEV = raw
                    let snapped: Float
                    if abs(raw) < 0.14 {
                        snapped = 0.0
                    } else {
                        let thirdIdx = (raw * 3.0).rounded()
                        let c = Float(thirdIdx) / 3.0
                        snapped = min(max((c * 10.0).rounded() / 10.0, -2.0), 2.0)
                    }
                    if abs(snapped - lastEmittedEV) >= 0.05 {
                        lastEmittedEV = snapped
                        onEVChange(snapped, snapped == 0.0)
                    }
                }
                .onEnded { val in
                    let wasTap = abs(val.translation.width) < 7 && abs(val.translation.height) < 7
                    if wasTap {
                        let now = CFAbsoluteTimeGetCurrent()
                        if now - lastEVTapTime < 0.30 {
                            lastEVTapTime = 0
                            lastEmittedEV = 0.0
                            onEVChange(0.0, true)
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                                continuousEV = 0
                            }
                        } else {
                            lastEVTapTime = now
                            let step: Float = (val.location.y < 69) ? 0.3 : -0.3
                            let nextRaw = min(max(evBias + step, -2.0), 2.0)
                            let rounded = (nextRaw * 10.0).rounded() / 10.0
                            let snapped: Float = abs(rounded) < 0.06 ? 0.0 : rounded
                            lastEmittedEV = snapped
                            onEVChange(snapped, snapped == 0.0)
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                                continuousEV = CGFloat(snapped)
                            }
                        }
                    } else {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                            continuousEV = CGFloat(lastEmittedEV)
                        }
                    }
                    dragStartEV = nil
                }
        )
        .onAppear {
            continuousEV = CGFloat(evBias)
            lastEmittedEV = evBias
        }
        .onChange(of: evBias) { _, next in
            if dragStartEV == nil {
                lastEmittedEV = next
                withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                    continuousEV = CGFloat(next)
                }
            }
        }
        .accessibilityLabel("曝光补偿转盘 \(String(format: "%+.1f", evBias)) EV")
    }
}

// MARK: - v2.7.0 Variant 1 Optical Glass Filter Strip (Above Viewfinder)

/// Slim horizontal CNC-recessed coated optical glass filter slice carousel (`OFF · Y2 · O2 · R25 · G11`)
// MARK: - v2.8.0 Collapsible Knurled Side-Profile Optical Glass Filter Bar (Above Viewfinder)

/// v2.8.1 Cylindrical Rotating Optical Filter Lens Barrel mounted strictly ABOVE the viewfinder.
/// Exact mirror twin of `AdaptiveLensBarrelFocalWheel` below: 58-flute brushed-silver cylindrical knurling
/// paired with a satin black-chrome engraved scale band where rolling any colored optical glass dot
/// (`UV · Y2 · O2 · R25 · G11`) to the CENTER fixed German crimson pointer engages that optical glass filter!
/// Includes a compact machined collapse cap on the right to fold into a slim UV glass rim.
struct OpticalFilterGlassStrip: View {
    let activeFilter: OpticalColorFilter
    let onSelectFilter: (OpticalColorFilter) -> Void
    var onOpenCatalog: (() -> Void)? = nil

    // Symmetrical 7-plate barrel with neutral UV dead-center (Left 3 + UV + Right 3):
    // Left (optical fx + portrait): ST · BM · G11  |  Center: UV  |  Right (warm contrast ladder): Y2 · O2 · R25
    private let filters: [OpticalColorFilter] = [.st, .bm, .g11, .off, .y2, .o2, .r25]
    @State private var isCollapsed: Bool = false
    @State private var continuousPos: CGFloat = 0
    @State private var dragStartPos: CGFloat? = nil
    @State private var lastDetentIdx: Int = 0

    private func indexFor(_ filter: OpticalColorFilter) -> Int {
        filters.firstIndex(of: filter) ?? 0
    }

    private func dotStyle(for filter: OpticalColorFilter) -> (core: Color, rim: Color, coatingTint: Color, code: String) {
        switch filter {
        case .off:
            return (
                Color(red: 0.78, green: 0.87, blue: 0.96),
                Color(red: 0.42, green: 0.56, blue: 0.72),
                Color(red: 0.35, green: 0.62, blue: 0.78, opacity: 0.18),
                "UV"
            )
        case .y2:
            return (
                Color(red: 0.96, green: 0.78, blue: 0.26),
                Color(red: 0.58, green: 0.42, blue: 0.08),
                Color(red: 0.86, green: 0.66, blue: 0.18, opacity: 0.22),
                "Y2"
            )
        case .o2:
            return (
                Color(red: 0.96, green: 0.48, blue: 0.16),
                Color(red: 0.56, green: 0.22, blue: 0.05),
                Color(red: 0.92, green: 0.44, blue: 0.14, opacity: 0.24),
                "O2"
            )
        case .r25:
            return (
                Color(red: 0.86, green: 0.17, blue: 0.23),
                Color(red: 0.44, green: 0.06, blue: 0.09),
                Color(red: 0.80, green: 0.16, blue: 0.22, opacity: 0.24),
                "R25"
            )
        case .g11:
            return (
                Color(red: 0.26, green: 0.72, blue: 0.40),
                Color(red: 0.10, green: 0.34, blue: 0.16),
                Color(red: 0.22, green: 0.60, blue: 0.34, opacity: 0.22),
                "G11"
            )
        case .bm:
            return (
                Color(red: 0.86, green: 0.88, blue: 0.92),
                Color(red: 0.34, green: 0.37, blue: 0.42),
                Color(red: 0.78, green: 0.82, blue: 0.88, opacity: 0.20),
                "BM"
            )
        case .st:
            return (
                Color(red: 0.96, green: 0.98, blue: 1.00),
                Color(red: 0.44, green: 0.54, blue: 0.74),
                Color(red: 0.76, green: 0.85, blue: 1.00, opacity: 0.24),
                "ST"
            )
        }
    }

    var body: some View {
        let activeDot = dotStyle(for: activeFilter)
        let maxIdx = max(filters.count - 1, 0)

        VStack(spacing: 0) {
            if isCollapsed {
                // Collapsed ultra-slim side-profile UV / coated optical glass filter rim
                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    Button {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playFilterClick()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                            isCollapsed = false
                        }
                    } label: {
                        HStack(spacing: 7) {
                            opticalGlassDot(core: activeDot.core, rim: activeDot.rim, isSelected: true, diameter: 7.5)
                            Text(activeDot.code)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .tracking(1.1)
                                .foregroundStyle(Color(white: 0.93))
                            Rectangle()
                                .fill(Color.white.opacity(0.18))
                                .frame(width: 0.7, height: 9)
                            Text("FILTER")
                                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                .tracking(1.2)
                                .foregroundStyle(Color(white: 0.58))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 7.5, weight: .bold))
                                .foregroundStyle(Color(white: 0.56))
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 21)
                        .background(
                            ZStack {
                                Capsule(style: .continuous)
                                    .fill(LinearGradient(colors: [Color(white: 0.15), Color(white: 0.07), Color(white: 0.11)], startPoint: .top, endPoint: .bottom))
                                Capsule(style: .continuous)
                                    .fill(LinearGradient(colors: [activeDot.coatingTint, Color.clear], startPoint: .topLeading, endPoint: .bottomTrailing))
                            }
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .stroke(LinearGradient(colors: [Color.white.opacity(0.30), Color.white.opacity(0.08), Color.white.opacity(0.22)], startPoint: .top, endPoint: .bottom), lineWidth: 0.85)
                        )
                    }
                    .buttonStyle(.plain)

                    if let onOpenCatalog {
                        Button {
                            HapticEngine.shared.keyClick()
                            SoundEngine.shared.playFilterClick()
                            onOpenCatalog()
                        } label: {
                            Image(systemName: "camera.filters")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Color(white: 0.80))
                                .frame(width: 24, height: 21)
                                .background(Color(white: 0.10), in: Capsule(style: .continuous))
                                .overlay(Capsule(style: .continuous).stroke(Color.white.opacity(0.20), lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(PlataL10n.translate("光学滤镜图鉴"))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                // v2.9.0: Ultra-slim 50%-shorter full-width symmetrical dark-gunmetal optical filter barrel + right-end optical catalog key
                HStack(spacing: 5) {
                GeometryReader { geo in
                    let w = geo.size.width

                    ZStack {
                        Canvas { ctx, size in
                            let scaleH = size.height * 0.68
                            let knurlH = size.height - scaleH
                            let cx = size.width * 0.5
                            let radius = size.width * 0.52

                            // 1) Upper satin black-chrome optical filter scale band
                            let scaleRect = CGRect(x: 0, y: 0, width: size.width, height: scaleH)
                            ctx.fill(
                                Path(scaleRect),
                                with: .linearGradient(
                                    Gradient(stops: [
                                        .init(color: Color(red: 0.03, green: 0.035, blue: 0.042), location: 0.00),
                                        .init(color: Color(red: 0.10, green: 0.108, blue: 0.122), location: 0.18),
                                        .init(color: Color(red: 0.17, green: 0.182, blue: 0.202), location: 0.50),
                                        .init(color: Color(red: 0.10, green: 0.108, blue: 0.122), location: 0.82),
                                        .init(color: Color(red: 0.03, green: 0.035, blue: 0.042), location: 1.00)
                                    ]),
                                    startPoint: CGPoint(x: 0, y: 0),
                                    endPoint: CGPoint(x: size.width, y: 0)
                                )
                            )
                            ctx.fill(
                                Path(scaleRect),
                                with: .radialGradient(
                                    Gradient(colors: [activeDot.coatingTint, Color.clear]),
                                    center: CGPoint(x: cx, y: scaleH * 0.5),
                                    startRadius: 2,
                                    endRadius: size.width * 0.34
                                )
                            )

                            // Cylindrical rotating filter stops (colored glass dot + laser-engraved code)
                            // Tuned to 0.335 rad/stop so all 7 symmetrical stops (BM·G11·Y2·UV·O2·R25·IR) stay visible & uncrowded at UV center
                            let radiansPerStop: CGFloat = 0.335
                            for (idx, filter) in filters.enumerated() {
                                let dTheta = (CGFloat(idx) - continuousPos) * radiansPerStop
                                guard abs(dTheta) < .pi * 0.46 else { continue }
                                let x = cx + sin(dTheta) * radius
                                let cosA = cos(dTheta)
                                let dist = abs(CGFloat(idx) - continuousPos)
                                let isActive = dist < 0.35
                                let st = dotStyle(for: filter)
                                let textAlpha = Double(pow(cosA, 0.95)) * (isActive ? 0.98 : 0.72)
                                let cy = scaleH * 0.46

                                let dotD: CGFloat = isActive ? 5.8 : 4.4
                                let dotX = x - (isActive ? 13.0 : 10.5)
                                let dotRect = CGRect(x: dotX - dotD * 0.5, y: cy - dotD * 0.5, width: dotD, height: dotD)
                                ctx.fill(Path(ellipseIn: dotRect.insetBy(dx: -0.6, dy: -0.6)), with: .color(Color.black.opacity(0.85 * Double(cosA))))
                                ctx.fill(
                                    Path(ellipseIn: dotRect),
                                    with: .radialGradient(
                                        Gradient(colors: [st.core.opacity(Double(cosA)), st.rim.opacity(Double(cosA) * 0.95)]),
                                        center: CGPoint(x: dotRect.minX + dotD * 0.34, y: dotRect.minY + dotD * 0.30),
                                        startRadius: 0.2,
                                        endRadius: dotD * 0.65
                                    )
                                )
                                if isActive {
                                    ctx.stroke(Path(ellipseIn: dotRect), with: .color(Color.white.opacity(0.50)), lineWidth: 0.6)
                                }

                                let fontSize: CGFloat = isActive ? 10.6 : 9.0
                                let labelX = x + 3.5
                                let mainTxt = ctx.resolve(
                                    Text(st.code)
                                        .font(.system(size: fontSize, weight: isActive ? .bold : .medium, design: .monospaced))
                                        .foregroundStyle(Color(white: isActive ? 0.95 : 0.78).opacity(textAlpha))
                                )
                                ctx.draw(mainTxt, at: CGPoint(x: labelX, y: cy), anchor: .center)
                            }

                            // 2) Lower smoked black-titanium / dark-gunmetal 66-flute CNC micro-knurling (luxury zero-zebra finish!)
                            let knurlRect = CGRect(x: 0, y: scaleH, width: size.width, height: knurlH)
                            ctx.fill(Path(knurlRect), with: .color(Color(red: 0.08, green: 0.086, blue: 0.098)))

                            let ribCount = 66
                            let phaseOffset = continuousPos * 9.0
                            for i in -2...(ribCount + 2) {
                                let u = (CGFloat(i) - phaseOffset.truncatingRemainder(dividingBy: 1.0)) / CGFloat(ribCount)
                                let theta = (u - 0.5) * .pi
                                guard abs(theta) < .pi * 0.49 else { continue }
                                let x = cx + sin(theta) * radius
                                let nextTheta = ((u + 1.0 / CGFloat(ribCount)) - 0.5) * .pi
                                let ribW = max(1.0, abs(sin(nextTheta) - sin(theta)) * radius)
                                let cosShade = cos(theta)
                                // Smoked black-anodized titanium reflectance: subtle #2B2F37 -> #4E5460 crown, #111318 valley
                                let crown = 0.13 + 0.24 * pow(cosShade, 0.85)
                                let valley = 0.05 + 0.08 * pow(cosShade, 0.90)
                                ctx.fill(
                                    Path(CGRect(x: x - ribW * 0.46, y: scaleH, width: ribW * 0.52, height: knurlH)),
                                    with: .color(Color(red: crown * 0.96, green: crown * 0.99, blue: crown * 1.05))
                                )
                                ctx.fill(
                                    Path(CGRect(x: x + ribW * 0.06, y: scaleH, width: ribW * 0.48, height: knurlH)),
                                    with: .color(Color(red: valley * 0.95, green: valley * 0.98, blue: valley * 1.04))
                                )
                            }
                            ctx.fill(
                                Path(knurlRect),
                                with: .linearGradient(
                                    Gradient(colors: [Color.black.opacity(0.45), Color.white.opacity(0.08), Color.black.opacity(0.42)]),
                                    startPoint: CGPoint(x: 0, y: scaleH),
                                    endPoint: CGPoint(x: 0, y: size.height)
                                )
                            )

                            // Hairline seam + centered crimson ▲ pointer
                            ctx.fill(Path(CGRect(x: 0, y: scaleH - 0.7, width: size.width, height: 1.2)), with: .color(Color.black.opacity(0.95)))
                            var tri = Path()
                            let triBase = scaleH - 0.8
                            tri.move(to: CGPoint(x: cx, y: triBase - 3.4))
                            tri.addLine(to: CGPoint(x: cx - 3.0, y: triBase))
                            tri.addLine(to: CGPoint(x: cx + 3.0, y: triBase))
                            tri.closeSubpath()
                            ctx.fill(tri, with: .color(PlataColors.crimsonAccent))

                            // Cylindrical end-wall shadow vignette (gentle enough to keep outer BM & IR stops legible)
                            ctx.fill(
                                Path(CGRect(origin: .zero, size: size)),
                                with: .linearGradient(
                                    Gradient(stops: [
                                        .init(color: Color.black.opacity(0.68), location: 0.0),
                                        .init(color: Color.black.opacity(0.14), location: 0.10),
                                        .init(color: Color.clear, location: 0.24),
                                        .init(color: Color.clear, location: 0.76),
                                        .init(color: Color.black.opacity(0.14), location: 0.90),
                                        .init(color: Color.black.opacity(0.68), location: 1.0)
                                    ]),
                                    startPoint: .zero,
                                    endPoint: CGPoint(x: size.width, y: 0)
                                )
                            )
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                                .stroke(Color.black.opacity(0.92), lineWidth: 0.9)
                        )
                    }
                    .padding(2.0)
                    .background(Color(white: 0.03), in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.18), Color.white.opacity(0.06), Color.white.opacity(0.22)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.8
                            )
                    )
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { val in
                                if dragStartPos == nil {
                                    dragStartPos = continuousPos
                                    lastDetentIdx = min(max(Int(continuousPos.rounded()), 0), maxIdx)
                                }
                                let start = dragStartPos ?? continuousPos
                                let deltaStops = -val.translation.width / max(w * 0.22, 54)
                                let raw = min(max(start + deltaStops, -0.15), CGFloat(maxIdx) + 0.15)
                                continuousPos = raw
                                let nearest = min(max(Int(raw.rounded()), 0), maxIdx)
                                if nearest != lastDetentIdx {
                                    lastDetentIdx = nearest
                                    HapticEngine.shared.switchSnap()
                                    SoundEngine.shared.playFilterClick()
                                    onSelectFilter(filters[nearest])
                                }
                            }
                            .onEnded { val in
                                let wasTap = abs(val.translation.width) < 7 && abs(val.translation.height) < 7
                                let curIdx = indexFor(activeFilter)
                                let targetIdx: Int
                                if wasTap {
                                    if val.location.x < w * 0.36 {
                                        targetIdx = max(0, curIdx - 1)
                                    } else if val.location.x > w * 0.64 {
                                        targetIdx = min(maxIdx, curIdx + 1)
                                    } else {
                                        // Tap directly on currently active centered filter -> smoothly auto-collapse!
                                        HapticEngine.shared.keyClick()
                                        SoundEngine.shared.playFilterClick()
                                        dragStartPos = nil
                                        withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
                                            isCollapsed = true
                                        }
                                        return
                                    }
                                    if targetIdx != curIdx {
                                        HapticEngine.shared.switchSnap()
                                        SoundEngine.shared.playFilterClick()
                                        onSelectFilter(filters[targetIdx])
                                    }
                                } else {
                                    targetIdx = min(max(Int(continuousPos.rounded()), 0), maxIdx)
                                    if targetIdx != curIdx {
                                        onSelectFilter(filters[targetIdx])
                                    }
                                }
                                dragStartPos = nil
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                                    continuousPos = CGFloat(targetIdx)
                                }
                            }
                    )
                }
                .frame(height: 28)

                if let onOpenCatalog {
                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        onOpenCatalog()
                    } label: {
                        Image(systemName: "camera.filters")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(PlataColors.satinSilverLight)
                            .frame(width: 32, height: 28)
                            .background(Color(white: 0.08), in: RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                    .stroke(Color.white.opacity(0.20), lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(PlataL10n.translate("光学滤镜图鉴"))
                }
                }
                .padding(.horizontal, 14)
                .padding(.top, 3)
                .padding(.bottom, 3)
                .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .background(Color(white: 0.055))
        .onAppear {
            let idx = indexFor(activeFilter)
            continuousPos = CGFloat(idx)
            lastDetentIdx = idx
        }
        .onChange(of: activeFilter) { _, next in
            if dragStartPos == nil {
                let idx = indexFor(next)
                lastDetentIdx = idx
                withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                    continuousPos = CGFloat(idx)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("圆柱滚花光学滤色镜筒，当前 \(activeFilter.localizedTitle)")
        .accessibilityHint("左右拨动滚花镜筒，拨到正中红三角准星下的色点镜片即生效")
    }

    private func opticalGlassDot(core: Color, rim: Color, isSelected: Bool, diameter: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [core, rim.opacity(0.95)], center: UnitPoint(x: 0.34, y: 0.30), startRadius: 0.4, endRadius: diameter * 0.62))
                .frame(width: diameter, height: diameter)
            Circle()
                .fill(Color.white.opacity(isSelected ? 0.82 : 0.45))
                .frame(width: diameter * 0.30, height: diameter * 0.30)
                .offset(x: -diameter * 0.16, y: -diameter * 0.16)
        }
        .overlay(Circle().stroke(isSelected ? Color.white.opacity(0.55) : Color.black.opacity(0.75), lineWidth: 0.7))
    }
}

// MARK: - v2.7.0 Adaptive Multi-Camera Lens Barrel Focal Wheel (Classic & Native Dual-Mode)

/// Dynamic two-tone 58-flute CNC lens barrel supporting both Classic street focal lengths
/// and Native zero-crop hardware lenses (`13 · 24 · 28mm · 35 · 50 · 75` or `26 · 52mm`).
struct AdaptiveLensBarrelFocalWheel: View {
    let stops: [AdaptiveFocalStop]
    let selectedStop: AdaptiveFocalStop
    let onSelectStop: (AdaptiveFocalStop) -> Void

    @State private var continuousPos: CGFloat = 0
    @State private var dragStartPos: CGFloat? = nil
    @State private var lastDetentIdx: Int = 0

    private func indexFor(_ stop: AdaptiveFocalStop) -> Int {
        if let exact = stops.firstIndex(where: { $0.id == stop.id }) { return exact }
        if let nearest = stops.enumerated().min(by: { abs($0.element.mm - stop.mm) < abs($1.element.mm - stop.mm) })?.offset {
            return nearest
        }
        return 0
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let maxIdx = max(stops.count - 1, 0)

            ZStack {
                Canvas { ctx, size in
                    let knurlH = size.height * 0.39
                    let scaleH = size.height - knurlH
                    let cx = size.width * 0.5
                    let radius = size.width * 0.52

                    // 1) Upper smoked black-titanium / dark-gunmetal 66-flute CNC micro-knurling (luxury matte gunmetal finish!)
                    let knurlRect = CGRect(x: 0, y: 0, width: size.width, height: knurlH)
                    ctx.fill(Path(knurlRect), with: .color(Color(red: 0.08, green: 0.086, blue: 0.098)))

                    let ribCount = 66
                    let phaseOffset = continuousPos * 9.0
                    for i in -2...(ribCount + 2) {
                        let u = (CGFloat(i) - phaseOffset.truncatingRemainder(dividingBy: 1.0)) / CGFloat(ribCount)
                        let theta = (u - 0.5) * .pi
                        guard abs(theta) < .pi * 0.49 else { continue }
                        let x = cx + sin(theta) * radius
                        let nextTheta = ((u + 1.0 / CGFloat(ribCount)) - 0.5) * .pi
                        let ribW = max(1.0, abs(sin(nextTheta) - sin(theta)) * radius)
                        let cosShade = cos(theta)
                        // Luxury anodized black-titanium reflectance (#2E323A -> #505662 crown, #101217 valley)
                        let crown = 0.14 + 0.25 * pow(cosShade, 0.84)
                        let valley = 0.05 + 0.08 * pow(cosShade, 0.90)

                        let brightRect = CGRect(x: x - ribW * 0.46, y: 0, width: ribW * 0.52, height: knurlH)
                        let darkRect = CGRect(x: x + ribW * 0.06, y: 0, width: ribW * 0.48, height: knurlH)
                        ctx.fill(Path(brightRect), with: .color(Color(red: crown * 0.96, green: crown * 0.99, blue: crown * 1.05)))
                        ctx.fill(Path(darkRect), with: .color(Color(red: valley * 0.95, green: valley * 0.98, blue: valley * 1.04)))
                    }
                    ctx.fill(
                        Path(knurlRect),
                        with: .linearGradient(
                            Gradient(colors: [Color.black.opacity(0.42), Color.white.opacity(0.08), Color.black.opacity(0.44)]),
                            startPoint: CGPoint(x: 0, y: 0),
                            endPoint: CGPoint(x: 0, y: knurlH)
                        )
                    )

                    // 2) Lower satin black-chrome engraved scale band
                    let scaleRect = CGRect(x: 0, y: knurlH, width: size.width, height: scaleH)
                    ctx.fill(
                        Path(scaleRect),
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: Color(white: 0.03), location: 0.00),
                                .init(color: Color(white: 0.13), location: 0.18),
                                .init(color: Color(white: 0.24), location: 0.50),
                                .init(color: Color(white: 0.13), location: 0.82),
                                .init(color: Color(white: 0.03), location: 1.00)
                            ]),
                            startPoint: CGPoint(x: 0, y: knurlH),
                            endPoint: CGPoint(x: size.width, y: knurlH)
                        )
                    )
                    ctx.fill(
                        Path(scaleRect),
                        with: .linearGradient(
                            Gradient(colors: [Color.black.opacity(0.55), Color.white.opacity(0.08), Color.black.opacity(0.45)]),
                            startPoint: CGPoint(x: 0, y: knurlH),
                            endPoint: CGPoint(x: 0, y: size.height)
                        )
                    )

                    ctx.fill(Path(CGRect(x: 0, y: knurlH - 0.8, width: size.width, height: 1.8)), with: .color(Color.black.opacity(0.95)))
                    ctx.fill(Path(CGRect(x: 0, y: knurlH + 1.0, width: size.width, height: 0.55)), with: .color(Color.white.opacity(0.20)))

                    // Fixed crimson downward triangle index pointer
                    var tri = Path()
                    let triTop = knurlH + 1.5
                    tri.move(to: CGPoint(x: cx, y: triTop + 4.4))
                    tri.addLine(to: CGPoint(x: cx - 3.6, y: triTop))
                    tri.addLine(to: CGPoint(x: cx + 3.6, y: triTop))
                    tri.closeSubpath()
                    ctx.fill(tri, with: .color(PlataColors.crimsonAccent))

                    // Laser-engraved dynamic focal numerals along cylindrical curve + dedicated German crimson red dot under NATIVE physical lenses
                    let radiansPerStop: CGFloat = stops.count <= 3 ? 0.54 : 0.42
                    for (idx, stop) in stops.enumerated() {
                        let dTheta = (CGFloat(idx) - continuousPos) * radiansPerStop
                        guard abs(dTheta) < .pi * 0.45 else { continue }
                        let x = cx + sin(dTheta) * radius
                        let cosA = cos(dTheta)
                        let dist = abs(CGFloat(idx) - continuousPos)
                        let isActive = dist < 0.35
                        let textStr = isActive ? stop.fullLabel : stop.shortLabel
                        let fontSize: CGFloat = isActive ? 12.6 : 10.6
                        let textAlpha = Double(pow(cosA, 1.25)) * (isActive ? 0.98 : 0.66)
                        let numY = knurlH + scaleH * 0.39
                        // Subtle recessed laser-engraved shadow directly above text for authentic etched depth
                        let engravedShadow = ctx.resolve(
                            Text(textStr)
                                .font(.system(size: fontSize, weight: isActive ? .bold : .medium, design: .monospaced))
                                .foregroundStyle(Color.black.opacity(textAlpha * 0.85))
                        )
                        ctx.draw(engravedShadow, at: CGPoint(x: x, y: numY - 0.7), anchor: .center)
                        let resolved = ctx.resolve(
                            Text(textStr)
                                .font(.system(size: fontSize, weight: isActive ? .bold : .medium, design: .monospaced))
                                .foregroundStyle(Color(white: isActive ? 0.96 : 0.86).opacity(textAlpha))
                        )
                        ctx.draw(resolved, at: CGPoint(x: x, y: numY), anchor: .center)
                    }

                    // Cylindrical end-wall shadow vignette
                    ctx.fill(
                        Path(CGRect(origin: .zero, size: size)),
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: Color.black.opacity(0.88), location: 0.0),
                                .init(color: Color.black.opacity(0.24), location: 0.14),
                                .init(color: Color.clear, location: 0.34),
                                .init(color: Color.clear, location: 0.66),
                                .init(color: Color.black.opacity(0.24), location: 0.86),
                                .init(color: Color.black.opacity(0.88), location: 1.0)
                            ]),
                            startPoint: .zero,
                            endPoint: CGPoint(x: size.width, y: 0)
                        )
                    )

                    // Dedicated precision German crimson enamel dot strictly beneath NATIVE physical hardware lenses
                    // Drawn crisp & vivid right above the cylinder edge vignette so native stops (`13`, `24`, `77`) read unmistakably
                    for (idx, stop) in stops.enumerated() {
                        guard stop.isNativeOptical else { continue }
                        let dTheta = (CGFloat(idx) - continuousPos) * radiansPerStop
                        guard abs(dTheta) < .pi * 0.45 else { continue }
                        let x = cx + sin(dTheta) * radius
                        let cosA = cos(dTheta)
                        let isActive = abs(CGFloat(idx) - continuousPos) < 0.35
                        let dotD: CGFloat = isActive ? 4.8 : 4.2
                        let dotY = knurlH + scaleH * 0.80
                        let dotRect = CGRect(x: x - dotD * 0.5, y: dotY - dotD * 0.5, width: dotD, height: dotD)
                        let recessRect = dotRect.insetBy(dx: -0.9, dy: -0.9)
                        ctx.fill(Path(ellipseIn: recessRect), with: .color(Color.black.opacity(0.88 * Double(cosA))))
                        ctx.fill(
                            Path(ellipseIn: dotRect),
                            with: .color(Color(red: 224.0 / 255.0, green: 38.0 / 255.0, blue: 48.0 / 255.0).opacity(max(0.55, Double(cosA)) * (isActive ? 1.0 : 0.92)))
                        )
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .stroke(Color.black.opacity(0.90), lineWidth: 1.0)
                )
            }
            .padding(3.5)
            .background(Color(white: 0.03), in: RoundedRectangle(cornerRadius: 10.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.22), Color.white.opacity(0.08), Color.white.opacity(0.28)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.95
                    )
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        guard !stops.isEmpty else { return }
                        if dragStartPos == nil {
                            dragStartPos = continuousPos
                            lastDetentIdx = min(max(Int(continuousPos.rounded()), 0), maxIdx)
                        }
                        let start = dragStartPos ?? continuousPos
                        let deltaStops = -val.translation.width / max(w * 0.22, 54)
                        let raw = min(max(start + deltaStops, -0.15), CGFloat(maxIdx) + 0.15)
                        continuousPos = raw
                        let nearest = min(max(Int(raw.rounded()), 0), maxIdx)
                        if nearest != lastDetentIdx {
                            lastDetentIdx = nearest
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playFilterClick()
                            onSelectStop(stops[nearest])
                        }
                    }
                    .onEnded { val in
                        guard !stops.isEmpty else { return }
                        let wasTap = abs(val.translation.width) < 7 && abs(val.translation.height) < 7
                        let curIdx = indexFor(selectedStop)
                        let targetIdx: Int
                        if wasTap {
                            if val.location.x < w * 0.36 {
                                targetIdx = max(0, curIdx - 1)
                            } else if val.location.x > w * 0.64 {
                                targetIdx = min(maxIdx, curIdx + 1)
                            } else {
                                targetIdx = curIdx
                            }
                            if targetIdx != curIdx {
                                HapticEngine.shared.switchSnap()
                                SoundEngine.shared.playFilterClick()
                                onSelectStop(stops[targetIdx])
                            }
                        } else {
                            targetIdx = min(max(Int(continuousPos.rounded()), 0), maxIdx)
                            if targetIdx != curIdx {
                                onSelectStop(stops[targetIdx])
                            }
                        }
                        dragStartPos = nil
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                            continuousPos = CGFloat(targetIdx)
                        }
                    }
            )
        }
        .frame(height: 54)
        .onAppear {
            let idx = indexFor(selectedStop)
            continuousPos = CGFloat(idx)
            lastDetentIdx = idx
        }
        .onChange(of: selectedStop) { _, next in
            if dragStartPos == nil {
                let idx = indexFor(next)
                lastDetentIdx = idx
                withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                    continuousPos = CGFloat(idx)
                }
            }
        }
        .onChange(of: stops) { _, _ in
            let idx = indexFor(selectedStop)
            lastDetentIdx = idx
            continuousPos = CGFloat(idx)
        }
        .accessibilityLabel("自适应焦段滚轮，当前 \(selectedStop.fullLabel)")
    }
}

// MARK: - v2.7.0 Left Half-Moon Mechanical Shutter Speed Priority (Tv) Dial

/// Symmetrical Left-Edge Exposed Half-Moon Physical Shutter Speed Dial (`1/1000 · 1/250 · A · 1/15 · 1/4`)
/// with a compact, delicate machined recessed real-time shutter readout window right beside `A`
/// (strictly proportioned so the center 96pt shutter button remains 100% mathematically centered).
struct HalfMoonShutterDial: View {
    let activeMode: ShutterSpeedMode
    var liveShutterLabel: String = "1/125s"
    var isVirtualNDActive: Bool = false
    let onSelectMode: (ShutterSpeedMode) -> Void

    private let stops = ShutterSpeedMode.allCases
    @State private var continuousIdx: CGFloat = 2 // default A
    @State private var dragStartIdx: CGFloat? = nil
    @State private var lastDetent: Int = 2

    private func idxFor(_ m: ShutterSpeedMode) -> Int {
        stops.firstIndex(of: m) ?? 2
    }

    private var readoutDisplay: String {
        if activeMode == .auto {
            return liveShutterLabel
        }
        return isVirtualNDActive ? "\(activeMode.shortLabel)·ND" : "\(activeMode.shortLabel)s"
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .trailing) {
                Canvas { ctx, size in
                    let pivot = CGPoint(x: -size.width * 0.08, y: size.height * 0.5)
                    let outerR = size.height * 0.49
                    let gearR = outerR - 4.0
                    let faceR = gearR - 6.5

                    // 1) Deep CNC dark-chrome semicircular housing cutout
                    let cutoutRect = CGRect(x: pivot.x - outerR, y: pivot.y - outerR, width: outerR * 2, height: outerR * 2)
                    ctx.fill(Path(ellipseIn: cutoutRect), with: .color(Color(white: 0.04)))
                    ctx.stroke(
                        Path(ellipseIn: cutoutRect),
                        with: .linearGradient(
                            Gradient(colors: [Color.white.opacity(0.28), Color.black.opacity(0.9)]),
                            startPoint: CGPoint(x: size.width, y: 0),
                            endPoint: CGPoint(x: 0, y: size.height)
                        ),
                        lineWidth: 1.4
                    )

                    // 2) Rotating brushed-silver 56-tooth gear-knurled outer rim
                    let gearRect = CGRect(x: pivot.x - gearR, y: pivot.y - gearR, width: gearR * 2, height: gearR * 2)
                    ctx.fill(
                        Path(ellipseIn: gearRect),
                        with: .linearGradient(
                            Gradient(colors: [Color(white: 0.86), Color(white: 0.52), Color(white: 0.28), Color(white: 0.72)]),
                            startPoint: CGPoint(x: 0, y: 0),
                            endPoint: CGPoint(x: size.width, y: size.height)
                        )
                    )
                    let toothCount = 56
                    let rotRad = Double(continuousIdx) * 0.46
                    for i in 0..<toothCount {
                        let a = (Double(i) / Double(toothCount)) * .pi * 2.0 + rotRad
                        guard cos(a) > -0.2 else { continue }
                        let p0 = CGPoint(x: pivot.x + CGFloat(cos(a)) * (faceR + 0.5), y: pivot.y + CGFloat(sin(a)) * (faceR + 0.5))
                        let p1 = CGPoint(x: pivot.x + CGFloat(cos(a)) * gearR, y: pivot.y + CGFloat(sin(a)) * gearR)
                        var tooth = Path()
                        tooth.move(to: p0)
                        tooth.addLine(to: p1)
                        ctx.stroke(tooth, with: .color(Color.black.opacity(0.58)), lineWidth: 1.15)
                    }

                    // 3) Matte-black anodized inner dial face + brushed-silver machined axle hub cap
                    let faceRect = CGRect(x: pivot.x - faceR, y: pivot.y - faceR, width: faceR * 2, height: faceR * 2)
                    ctx.fill(
                        Path(ellipseIn: faceRect),
                        with: .radialGradient(
                            Gradient(colors: [Color(white: 0.17), Color(white: 0.08)]),
                            center: CGPoint(x: pivot.x + faceR * 0.35, y: pivot.y - faceR * 0.2),
                            startRadius: 4,
                            endRadius: faceR
                        )
                    )
                    ctx.stroke(Path(ellipseIn: faceRect), with: .color(Color.white.opacity(0.18)), lineWidth: 0.75)

                    let hubR = faceR * 0.35
                    let hubRect = CGRect(x: pivot.x - hubR, y: pivot.y - hubR, width: hubR * 2, height: hubR * 2)
                    ctx.fill(
                        Path(ellipseIn: hubRect),
                        with: .linearGradient(
                            Gradient(colors: [Color(white: 0.90), Color(white: 0.62), Color(white: 0.42), Color(white: 0.78)]),
                            startPoint: CGPoint(x: pivot.x - hubR, y: pivot.y - hubR),
                            endPoint: CGPoint(x: pivot.x + hubR, y: pivot.y + hubR)
                        )
                    )
                    ctx.stroke(Path(ellipseIn: hubRect), with: .color(Color.black.opacity(0.75)), lineWidth: 1.0)
                    ctx.stroke(Path(ellipseIn: hubRect.insetBy(dx: 1.2, dy: 1.2)), with: .color(Color.white.opacity(0.45)), lineWidth: 0.6)

                    // 4) Engraved shutter speed stops (`1/1000`, `1/250`, crimson `A`, `1/15`, `1/4`)
                    let radPerItem: Double = 0.48
                    let labelR = faceR * 0.69
                    for (i, stop) in stops.enumerated() {
                        let delta = Double(i) - Double(continuousIdx)
                        let angle = delta * radPerItem
                        guard abs(angle) < 1.28 else { continue }
                        let lx = pivot.x + CGFloat(cos(angle)) * labelR
                        let ly = pivot.y + CGFloat(sin(angle)) * labelR
                        let isActive = abs(delta) < 0.42
                        let isAuto = (stop == .auto)
                        let alpha = max(0.26, cos(angle * 1.04))
                        let fontSize: CGFloat = isAuto ? (isActive ? 14.0 : 12.0) : (isActive ? 11.2 : 9.4)
                        let col: Color = isAuto
                            ? PlataColors.crimsonReadout.opacity(isActive ? 1.0 : alpha * 0.85)
                            : (isActive ? Color.white : Color(white: 0.78).opacity(alpha))
                        let resolved = ctx.resolve(
                            Text(stop.shortLabel)
                                .font(.system(size: fontSize, weight: (isActive || isAuto) ? .bold : .medium, design: .monospaced))
                                .foregroundStyle(col)
                        )
                        ctx.draw(resolved, at: CGPoint(x: lx, y: ly), anchor: .center)
                    }

                    // 5) Fixed 3 o'clock index tick
                    var idxTick = Path()
                    idxTick.move(to: CGPoint(x: pivot.x + outerR + 1.5, y: pivot.y))
                    idxTick.addLine(to: CGPoint(x: pivot.x + outerR + 7.5, y: pivot.y))
                    ctx.stroke(
                        idxTick,
                        with: .color(activeMode == .auto ? Color.white.opacity(0.95) : PlataColors.crimsonAccent),
                        lineWidth: 1.8
                    )
                }
            }
            .frame(width: 78, height: 138)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        if dragStartIdx == nil {
                            dragStartIdx = continuousIdx
                            lastDetent = idxFor(activeMode)
                        }
                        let start = dragStartIdx ?? continuousIdx
                        let delta = -val.translation.height / 28.0
                        let raw = min(max(start + delta, -0.2), CGFloat(stops.count - 1) + 0.2)
                        continuousIdx = raw
                        let nearest = min(max(Int(raw.rounded()), 0), stops.count - 1)
                        if nearest != lastDetent {
                            lastDetent = nearest
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                            onSelectMode(stops[nearest])
                        }
                    }
                    .onEnded { val in
                        let wasTap = abs(val.translation.width) < 7 && abs(val.translation.height) < 7
                        let target: Int
                        if wasTap {
                            let cur = idxFor(activeMode)
                            target = (val.location.y < 69) ? max(0, cur - 1) : min(stops.count - 1, cur + 1)
                            if target != cur {
                                HapticEngine.shared.switchSnap()
                                SoundEngine.shared.playSwitchSnap()
                                onSelectMode(stops[target])
                            }
                        } else {
                            target = min(max(Int(continuousIdx.rounded()), 0), stops.count - 1)
                            if target != idxFor(activeMode) {
                                onSelectMode(stops[target])
                            }
                        }
                        dragStartIdx = nil
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                            continuousIdx = CGFloat(target)
                        }
                    }
            )

            // Compact machined recessed live shutter readout window at UPPER-RIGHT shoulder (1:30, zero thumb occlusion!)
            // Symmetrical mirror twin of HalfMoonEVDial's upper-left EV readout window.
            ZStack {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.03), Color(white: 0.08), Color(white: 0.05)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.32), Color(white: 0.28), Color.white.opacity(0.18)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.9
                            )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.6, style: .continuous)
                            .stroke(Color.black.opacity(0.90), lineWidth: 0.8)
                            .padding(1)
                    )
                    .shadow(color: .black.opacity(0.75), radius: 2, y: 1)

                Text(readoutDisplay)
                    .font(.system(size: 8.8, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .tracking(0.2)
                    .foregroundStyle(
                        isVirtualNDActive
                            ? Color(red: 0.96, green: 0.74, blue: 0.36)
                            : Color(white: 0.88)
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .padding(.horizontal, 4)
            }
            .frame(width: 48, height: 19)
            .offset(x: 68, y: 4)
            .allowsHitTesting(false)
        }
        .frame(width: 78, height: 138)
        .onAppear {
            let idx = idxFor(activeMode)
            continuousIdx = CGFloat(idx)
            lastDetent = idx
        }
        .onChange(of: activeMode) { _, next in
            if dragStartIdx == nil {
                let idx = idxFor(next)
                lastDetent = idx
                withAnimation(.spring(response: 0.24, dampingFraction: 0.78)) {
                    continuousIdx = CGFloat(idx)
                }
            }
        }
        .accessibilityLabel("物理快门速度拨盘，当前 \(activeMode.localizedTitle)，实时快门 \(readoutDisplay)")
    }
}

// MARK: - Classical Darkroom Enlarger Vector Glyph (Replaces Alarm-Like Beacon Icon)

/// Minimal precision vector silhouette of a classic German vertical silver-gelatin enlarger
/// (lamp house + tapered bellows + optical light beam + easel baseboard). Zero alarm-siren ambiguity.
struct DarkroomEnlargerGlyph: View {
    var size: CGFloat = 17
    var tint: Color = Color(red: 255.0 / 255.0, green: 196.0 / 255.0, blue: 186.0 / 255.0)

    var body: some View {
        Canvas { ctx, s in
            let w = s.width
            let h = s.height
            let cx = w * 0.5

            // Enlarger lamp housing (top rounded trapezoid)
            let head = CGRect(x: cx - w * 0.24, y: h * 0.08, width: w * 0.48, height: h * 0.24)
            ctx.fill(Path(roundedRect: head, cornerRadius: 2.0), with: .color(tint.opacity(0.95)))

            // Lens stage collar
            let lens = CGRect(x: cx - w * 0.14, y: h * 0.35, width: w * 0.28, height: h * 0.10)
            ctx.fill(Path(roundedRect: lens, cornerRadius: 1.0), with: .color(tint.opacity(0.85)))

            // Projected light cone onto baseboard
            var cone = Path()
            cone.move(to: CGPoint(x: cx - w * 0.11, y: h * 0.47))
            cone.addLine(to: CGPoint(x: cx + w * 0.11, y: h * 0.47))
            cone.addLine(to: CGPoint(x: cx + w * 0.34, y: h * 0.80))
            cone.addLine(to: CGPoint(x: cx - w * 0.34, y: h * 0.80))
            cone.closeSubpath()
            ctx.fill(
                cone,
                with: .linearGradient(
                    Gradient(colors: [tint.opacity(0.55), tint.opacity(0.14)]),
                    startPoint: CGPoint(x: cx, y: h * 0.47),
                    endPoint: CGPoint(x: cx, y: h * 0.80)
                )
            )

            // Enlarger easel baseboard + vertical support column
            let base = CGRect(x: w * 0.10, y: h * 0.82, width: w * 0.80, height: h * 0.11)
            ctx.fill(Path(roundedRect: base, cornerRadius: 1.2), with: .color(tint.opacity(0.92)))

            var rail = Path()
            rail.move(to: CGPoint(x: w * 0.80, y: h * 0.20))
            rail.addLine(to: CGPoint(x: w * 0.80, y: h * 0.82))
            ctx.stroke(rail, with: .color(tint.opacity(0.75)), lineWidth: 1.4)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Asymmetrical Bottom-Left Pure Single `54×54pt` B&W Negative Thumbnail Pocket (Zero Mistap):
/// Tap -> Print & Share Room (preview photo first, then 1-tap into Darkroom);
/// Long-Press (0.35s) -> Pro shortcut straight to Silver-Gelatin Darkroom.
/// Authentic Full-Circle Camera Top-Deck Knurled Rotary Shutter Speed Dial (for Landscape Twin-Dial Right Deck).
/// Sits shoulder-to-shoulder beside `FullRotaryEVDial` like the twin machined dials on a real rangefinder top plate!
struct FullRotaryShutterDial: View {
    let activeMode: ShutterSpeedMode
    var liveShutterLabel: String = "1/125s"
    var isVirtualNDActive: Bool = false
    var diameter: CGFloat = 82
    let onSelectMode: (ShutterSpeedMode) -> Void

    private let stops = ShutterSpeedMode.allCases
    @State private var continuousIdx: CGFloat = 2
    @State private var dragStartIdx: CGFloat? = nil
    @State private var lastDetent: Int = 2

    private func idxFor(_ m: ShutterSpeedMode) -> Int {
        stops.firstIndex(of: m) ?? 2
    }

    private var readoutDisplay: String {
        if activeMode == .auto { return liveShutterLabel }
        return isVirtualNDActive ? "\(activeMode.shortLabel)·ND" : "\(activeMode.shortLabel)s"
    }

    var body: some View {
        VStack(spacing: 6) {
            // Delicate machined recessed live shutter readout window directly ABOVE dial (zero thumb occlusion while turning!)
            Text(readoutDisplay)
                .font(.system(size: 8.6, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(isVirtualNDActive ? Color(red: 0.96, green: 0.74, blue: 0.36) : Color(white: 0.88))
                .lineLimit(1)
                .frame(width: 56, height: 18)
                .background(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(Color(white: 0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .stroke(Color.white.opacity(0.22), lineWidth: 0.8)
                )

            ZStack {
                Canvas { ctx, size in
                    let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    let outerR = min(size.width, size.height) * 0.49
                    let gearR = outerR - 2.5
                    let faceR = gearR - 5.5

                    // Recessed housing ring
                    let housingRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)
                    ctx.fill(Path(ellipseIn: housingRect), with: .color(Color(white: 0.04)))
                    ctx.stroke(Path(ellipseIn: housingRect), with: .color(Color.white.opacity(0.22)), lineWidth: 1.0)

                    // Knurled brushed-silver outer gear ring (44 teeth)
                    let gearRect = CGRect(x: center.x - gearR, y: center.y - gearR, width: gearR * 2, height: gearR * 2)
                    ctx.fill(
                        Path(ellipseIn: gearRect),
                        with: .linearGradient(
                            Gradient(colors: [Color(white: 0.86), Color(white: 0.50), Color(white: 0.28), Color(white: 0.72)]),
                            startPoint: CGPoint(x: 0, y: 0),
                            endPoint: CGPoint(x: size.width, y: size.height)
                        )
                    )
                    let toothCount = 44
                    let rotRad = Double(continuousIdx) * 0.62
                    for i in 0..<toothCount {
                        let a = (Double(i) / Double(toothCount)) * .pi * 2.0 - rotRad
                        let p0 = CGPoint(x: center.x + CGFloat(cos(a)) * faceR, y: center.y + CGFloat(sin(a)) * faceR)
                        let p1 = CGPoint(x: center.x + CGFloat(cos(a)) * gearR, y: center.y + CGFloat(sin(a)) * gearR)
                        var tooth = Path()
                        tooth.move(to: p0)
                        tooth.addLine(to: p1)
                        ctx.stroke(tooth, with: .color(Color.black.opacity(0.60)), lineWidth: 1.0)
                    }

                    // Matte-black anodized dial cap
                    let faceRect = CGRect(x: center.x - faceR, y: center.y - faceR, width: faceR * 2, height: faceR * 2)
                    ctx.fill(
                        Path(ellipseIn: faceRect),
                        with: .radialGradient(
                            Gradient(colors: [Color(white: 0.19), Color(white: 0.09), Color(white: 0.05)]),
                            center: CGPoint(x: center.x - faceR * 0.2, y: center.y - faceR * 0.2),
                            startRadius: 2,
                            endRadius: faceR
                        )
                    )
                    ctx.stroke(Path(ellipseIn: faceRect), with: .color(Color.white.opacity(0.22)), lineWidth: 0.75)

                    // Center lathe-turned chrome cap screw
                    let capR: CGFloat = 9.0
                    let capRect = CGRect(x: center.x - capR, y: center.y - capR, width: capR * 2, height: capR * 2)
                    ctx.fill(
                        Path(ellipseIn: capRect),
                        with: .linearGradient(
                            Gradient(colors: [Color(white: 0.72), Color(white: 0.30)]),
                            startPoint: CGPoint(x: capRect.minX, y: capRect.minY),
                            endPoint: CGPoint(x: capRect.maxX, y: capRect.maxY)
                        )
                    )
                    ctx.stroke(Path(ellipseIn: capRect), with: .color(Color.black.opacity(0.7)), lineWidth: 0.7)

                    // Engraved radial shutter markings rotated so active stop sits at 12 o'clock (-pi/2)
                    let labelR = faceR * 0.67
                    let stepAngle = 0.72
                    for (idx, stop) in stops.enumerated() {
                        let delta = Double(idx) - Double(continuousIdx)
                        let a = -Double.pi / 2.0 + delta * stepAngle
                        let isActive = abs(delta) < 0.35
                        let isAuto = (stop == .auto)
                        let pt = CGPoint(x: center.x + CGFloat(cos(a)) * labelR, y: center.y + CGFloat(sin(a)) * labelR)
                        let shortTxt: String = isAuto ? "A" : stop.shortLabel.replacingOccurrences(of: "1/1000", with: "1K").replacingOccurrences(of: "1/", with: "")
                        let col: Color = isAuto ? PlataColors.crimsonAccent : (isActive ? .white : Color(white: 0.62))
                        let text = Text(shortTxt)
                            .font(.system(size: isAuto ? 10.5 : (isActive ? 8.8 : 7.5), weight: isActive || isAuto ? .black : .semibold, design: .monospaced))
                            .foregroundStyle(col)
                        ctx.draw(text, at: pt, anchor: .center)
                    }

                    // Fixed crimson 12 o'clock index notch
                    var tri = Path()
                    tri.move(to: CGPoint(x: center.x, y: center.y - outerR + 1.0))
                    tri.addLine(to: CGPoint(x: center.x - 3.2, y: center.y - outerR - 3.0))
                    tri.addLine(to: CGPoint(x: center.x + 3.2, y: center.y - outerR - 3.0))
                    tri.closeSubpath()
                    ctx.fill(tri, with: .color(PlataColors.crimsonAccent))
                }
                .frame(width: diameter, height: diameter)
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        if dragStartIdx == nil {
                            dragStartIdx = continuousIdx
                            lastDetent = idxFor(activeMode)
                        }
                        let start = dragStartIdx ?? continuousIdx
                        let raw = min(max(start + (val.translation.width - val.translation.height) / 28.0, -0.2), CGFloat(stops.count - 1) + 0.2)
                        continuousIdx = raw
                        let nearest = min(max(Int(raw.rounded()), 0), stops.count - 1)
                        if nearest != lastDetent {
                            lastDetent = nearest
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                            onSelectMode(stops[nearest])
                        }
                    }
                    .onEnded { val in
                        let wasTap = abs(val.translation.width) < 7 && abs(val.translation.height) < 7
                        if wasTap {
                            let cur = idxFor(activeMode)
                            let next = (val.location.x < diameter * 0.5) ? max(cur - 1, 0) : min(cur + 1, stops.count - 1)
                            if next != cur {
                                lastDetent = next
                                HapticEngine.shared.switchSnap()
                                SoundEngine.shared.playSwitchSnap()
                                onSelectMode(stops[next])
                            }
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                                continuousIdx = CGFloat(next)
                            }
                        } else {
                            let nearest = min(max(Int(continuousIdx.rounded()), 0), stops.count - 1)
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                                continuousIdx = CGFloat(nearest)
                            }
                        }
                        dragStartIdx = nil
                    }
            )
            .onAppear {
                let idx = idxFor(activeMode)
                continuousIdx = CGFloat(idx)
                lastDetent = idx
            }
            .onChange(of: activeMode) { _, next in
                let idx = idxFor(next)
                lastDetent = idx
                if dragStartIdx == nil {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                        continuousIdx = CGFloat(idx)
                    }
                }
            }
        }
    }
}

/// Authentic Full-Circle Camera Top-Deck Knurled Rotary EV Compensation Dial (+2 .. 0 .. -2 EV).
/// Twin counterpart of `FullRotaryShutterDial` for Landscape Right Deck!
struct FullRotaryEVDial: View {
    let evBias: Float
    var diameter: CGFloat = 82
    let onEVChange: (Float, Bool) -> Void

    @State private var continuousEV: CGFloat = 0
    @State private var dragStartEV: CGFloat? = nil
    @State private var lastEmittedEV: Float = 0
    @State private var lastEVTapTime: CFTimeInterval = 0

    var body: some View {
        let isOffset = abs(evBias) > 0.05
        return VStack(spacing: 6) {
            // Delicate machined recessed EV readout window directly ABOVE dial (zero thumb occlusion while turning!)
            Text(String(format: "%@%.1f EV", evBias > 0.05 ? "+" : "", evBias))
                .font(.system(size: 8.6, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(isOffset ? PlataColors.crimsonReadout : Color(white: 0.88))
                .lineLimit(1)
                .frame(width: 56, height: 18)
                .background(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(Color(white: 0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .stroke(isOffset ? PlataColors.crimsonAccent.opacity(0.65) : Color.white.opacity(0.22), lineWidth: 0.8)
                )

            ZStack {
                Canvas { ctx, size in
                    let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    let outerR = min(size.width, size.height) * 0.49
                    let gearR = outerR - 2.5
                    let faceR = gearR - 5.5

                    let housingRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)
                    ctx.fill(Path(ellipseIn: housingRect), with: .color(Color(white: 0.04)))
                    ctx.stroke(Path(ellipseIn: housingRect), with: .color(Color.white.opacity(0.22)), lineWidth: 1.0)

                    let gearRect = CGRect(x: center.x - gearR, y: center.y - gearR, width: gearR * 2, height: gearR * 2)
                    ctx.fill(
                        Path(ellipseIn: gearRect),
                        with: .linearGradient(
                            Gradient(colors: [Color(white: 0.86), Color(white: 0.50), Color(white: 0.28), Color(white: 0.72)]),
                            startPoint: CGPoint(x: 0, y: 0),
                            endPoint: CGPoint(x: size.width, y: size.height)
                        )
                    )
                    let toothCount = 44
                    let rotRad = Double(continuousEV) * 0.62
                    for i in 0..<toothCount {
                        let a = (Double(i) / Double(toothCount)) * .pi * 2.0 - rotRad
                        let p0 = CGPoint(x: center.x + CGFloat(cos(a)) * faceR, y: center.y + CGFloat(sin(a)) * faceR)
                        let p1 = CGPoint(x: center.x + CGFloat(cos(a)) * gearR, y: center.y + CGFloat(sin(a)) * gearR)
                        var tooth = Path()
                        tooth.move(to: p0)
                        tooth.addLine(to: p1)
                        ctx.stroke(tooth, with: .color(Color.black.opacity(0.60)), lineWidth: 1.0)
                    }

                    let faceRect = CGRect(x: center.x - faceR, y: center.y - faceR, width: faceR * 2, height: faceR * 2)
                    ctx.fill(
                        Path(ellipseIn: faceRect),
                        with: .radialGradient(
                            Gradient(colors: [Color(white: 0.19), Color(white: 0.09), Color(white: 0.05)]),
                            center: CGPoint(x: center.x - faceR * 0.2, y: center.y - faceR * 0.2),
                            startRadius: 2,
                            endRadius: faceR
                        )
                    )
                    ctx.stroke(Path(ellipseIn: faceRect), with: .color(Color.white.opacity(0.22)), lineWidth: 0.75)

                    let capR: CGFloat = 9.0
                    let capRect = CGRect(x: center.x - capR, y: center.y - capR, width: capR * 2, height: capR * 2)
                    ctx.fill(
                        Path(ellipseIn: capRect),
                        with: .linearGradient(
                            Gradient(colors: [Color(white: 0.72), Color(white: 0.30)]),
                            startPoint: CGPoint(x: capRect.minX, y: capRect.minY),
                            endPoint: CGPoint(x: capRect.maxX, y: capRect.maxY)
                        )
                    )
                    ctx.stroke(Path(ellipseIn: capRect), with: .color(Color.black.opacity(0.7)), lineWidth: 0.7)

                    // EV stops (-2, -1, 0, +1, +2) rotated so active EV sits at 12 o'clock (-pi/2)
                    let labelR = faceR * 0.67
                    let stepAngle = 0.72
                    for stopVal in [-2, -1, 0, 1, 2] {
                        let delta = Double(stopVal) - Double(continuousEV)
                        let a = -Double.pi / 2.0 + delta * stepAngle
                        let isActive = abs(delta) < 0.35
                        let pt = CGPoint(x: center.x + CGFloat(cos(a)) * labelR, y: center.y + CGFloat(sin(a)) * labelR)
                        let label = stopVal == 0 ? "0" : (stopVal > 0 ? "+\(stopVal)" : "\(stopVal)")
                        let col: Color = stopVal < 0 ? PlataColors.crimsonAccent : (isActive ? .white : Color(white: 0.64))
                        let text = Text(label)
                            .font(.system(size: stopVal == 0 ? 10.5 : (isActive ? 9.0 : 7.8), weight: isActive || stopVal == 0 ? .black : .semibold, design: .monospaced))
                            .foregroundStyle(col)
                        ctx.draw(text, at: pt, anchor: .center)
                    }

                    // Fixed crimson 12 o'clock index notch
                    var tri = Path()
                    tri.move(to: CGPoint(x: center.x, y: center.y - outerR + 1.0))
                    tri.addLine(to: CGPoint(x: center.x - 3.2, y: center.y - outerR - 3.0))
                    tri.addLine(to: CGPoint(x: center.x + 3.2, y: center.y - outerR - 3.0))
                    tri.closeSubpath()
                    ctx.fill(tri, with: .color(PlataColors.crimsonAccent))
                }
                .frame(width: diameter, height: diameter)
            }
            .contentShape(Circle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { val in
                        if dragStartEV == nil {
                            dragStartEV = continuousEV
                            lastEmittedEV = evBias
                        }
                        let start = dragStartEV ?? continuousEV
                        let raw = min(max(start + (val.translation.width - val.translation.height) / 30.0, -2.0), 2.0)
                        continuousEV = raw
                        let snapped: Float
                        if abs(raw) < 0.14 {
                            snapped = 0.0
                        } else {
                            let thirdIdx = (raw * 3.0).rounded()
                            let c = Float(thirdIdx) / 3.0
                            snapped = min(max((c * 10.0).rounded() / 10.0, -2.0), 2.0)
                        }
                        if abs(snapped - lastEmittedEV) >= 0.05 {
                            lastEmittedEV = snapped
                            onEVChange(snapped, snapped == 0.0)
                        }
                    }
                    .onEnded { val in
                        let wasTap = abs(val.translation.width) < 7 && abs(val.translation.height) < 7
                        if wasTap {
                            let now = CFAbsoluteTimeGetCurrent()
                            if now - lastEVTapTime < 0.30 {
                                lastEVTapTime = 0
                                lastEmittedEV = 0.0
                                onEVChange(0.0, true)
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                                    continuousEV = 0
                                }
                            } else {
                                lastEVTapTime = now
                                let step: Float = (val.location.x < diameter * 0.5) ? -0.3 : 0.3
                                let nextRaw = min(max(evBias + step, -2.0), 2.0)
                                let rounded = (nextRaw * 10.0).rounded() / 10.0
                                let snapped: Float = abs(rounded) < 0.06 ? 0.0 : rounded
                                lastEmittedEV = snapped
                                onEVChange(snapped, snapped == 0.0)
                                withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                                    continuousEV = CGFloat(snapped)
                                }
                            }
                        } else {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                                continuousEV = CGFloat(lastEmittedEV)
                            }
                        }
                        dragStartEV = nil
                    }
            )
            .onAppear {
                continuousEV = CGFloat(evBias)
                lastEmittedEV = evBias
            }
            .onChange(of: evBias) { _, next in
                lastEmittedEV = next
                if dragStartEV == nil {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                        continuousEV = CGFloat(next)
                    }
                }
            }
        }
    }
}

/// Exact 55×55pt symmetrical mirror twin of `UnifiedPrintLabSwitch`:
/// Recessed dark-chamber square pocket inset into matte-black Vulcanite leatherette displaying the loaded
/// 35mm film's photorealistic 3D carton & canister artwork + crisp engraved stock code pill (zero asymmetry!).
struct UnifiedFilmPocketSwitch: View {
    let stock: FilmStock
    let isDrawerOpen: Bool
    let onTap: () -> Void

    var body: some View {
        let thumb = FilmBoxThumbnailCache.shared.cachedImage(named: stock.studioBoxAssetName)
        return ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .fill(Color(white: 0.07))
                .frame(width: 48, height: 48)

            if let thumb {
                Image(uiImage: thumb)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            } else {
                FilmBoxArtView(stock: stock, compact: true)
                    .frame(width: 48, height: 48)
                    .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            }

            // Subtle top-to-bottom recessed glass vignette + diagonal reflection
            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.black.opacity(0.18), Color.clear, Color.black.opacity(0.55)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 48, height: 48)
                .allowsHitTesting(false)

            // Crisp micro-pill matching Bottom-Left [PRINT] typography & visual weight 1:1
            HStack(spacing: 2.5) {
                Circle()
                    .fill(PlataColors.crimsonAccent)
                    .frame(width: 3.6, height: 3.6)
                Text(stock.code)
                    .font(.system(size: 6.4, weight: .bold, design: .monospaced))
                    .tracking(0.2)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)
            .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 3.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .stroke(Color.white.opacity(isDrawerOpen ? 0.58 : 0.24), lineWidth: 0.6)
            )
            .padding(.bottom, 2.5)
        }
        .padding(3.5)
        .cncRecessedWell(
            cornerRadius: 10,
            strokeColor: isDrawerOpen ? PlataColors.crimsonAccent.opacity(0.92) : Color.white.opacity(0.16)
        )
        .shadow(color: isDrawerOpen ? PlataColors.crimsonAccent.opacity(0.38) : .black.opacity(0.68), radius: isDrawerOpen ? 6 : 3, y: 1.5)
        .contentShape(Rectangle())
        .onTapGesture {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playFilmLoad()
            onTap()
        }
        .accessibilityLabel("\(stock.code)，轻点打开实体胶卷陈列柜")
    }
}

struct UnifiedPrintLabSwitch: View {
    let thumbImage: UIImage?
    let fallbackImage: UIImage?
    let negativeCount: Int
    let pulseActive: Bool
    var outerSize: CGFloat = 55
    let onOpenPrintRoom: () -> Void
    let onOpenDarkroom: () -> Void

    var body: some View {
        let innerSize = max(32, outerSize - 7)
        let innerCorner: CGFloat = outerSize < 48 ? 6.0 : 7.5
        let outerCorner: CGFloat = outerSize < 48 ? 8.5 : 10.0
        ZStack {
            RoundedRectangle(cornerRadius: innerCorner, style: .continuous)
                .fill(Color(white: 0.08))
                .frame(width: innerSize, height: innerSize)

            if let img = thumbImage ?? fallbackImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
                    .frame(width: innerSize, height: innerSize)
                    .clipShape(RoundedRectangle(cornerRadius: innerCorner, style: .continuous))
                    .saturation(0)
            } else {
                Text("\(max(negativeCount, 1))")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.dimEngraving)
            }

            Text("PRINT")
                .font(.system(size: outerSize < 48 ? 7.0 : 7.6, weight: .bold, design: .monospaced))
                .tracking(0.6)
                .foregroundStyle(.white)
                .padding(.horizontal, outerSize < 48 ? 4 : 5)
                .padding(.vertical, 1.5)
                .background(
                    (pulseActive ? PlataColors.crimsonAccent : Color.black.opacity(0.68)),
                    in: RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .stroke(Color.white.opacity(pulseActive ? 0.55 : 0.24), lineWidth: 0.6)
                )
        }
        .padding(3.5)
        .frame(width: outerSize, height: outerSize)
        .cncRecessedWell(
            cornerRadius: outerCorner,
            strokeColor: pulseActive ? PlataColors.crimsonAccent.opacity(0.92) : Color.white.opacity(0.16)
        )
        .shadow(color: pulseActive ? PlataColors.crimsonAccent.opacity(0.38) : .black.opacity(0.68), radius: pulseActive ? 6 : 3, y: 1.5)
        .contentShape(Rectangle())
        .onTapGesture {
            HapticEngine.shared.keyClick()
            SoundEngine.shared.playFilterClick()
            onOpenPrintRoom()
        }
        .onLongPressGesture(minimumDuration: 0.35) {
            HapticEngine.shared.longPressEngage()
            SoundEngine.shared.playSwitchSnap()
            onOpenDarkroom()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(PlataL10n.translate("出片分享台"))
        .accessibilityHint(PlataL10n.translate("轻点进入出片分享台，长按直达银盐暗房"))
        .accessibilityAction(named: Text(PlataL10n.translate("进入银盐暗房"))) {
            HapticEngine.shared.longPressEngage()
            SoundEngine.shared.playSwitchSnap()
            onOpenDarkroom()
        }
    }
}

// MARK: - v2.9.0 Brushed Silver-Chrome Mechanical Waistband & Skeuomorphic Hardware Controls

/// Recessed machined slotted micro-screw for brushed titanium camera plates.
struct MachinedSlottedScrew: View {
    var diameter: CGFloat = 9.0
    var angleDegrees: Double = -32

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.42), Color(white: 0.84), Color(white: 0.52)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .stroke(Color.black.opacity(0.65), lineWidth: 0.7)
            Rectangle()
                .fill(Color.black.opacity(0.75))
                .frame(width: diameter * 0.68, height: 1.0)
                .rotationEffect(.degrees(angleDegrees))
        }
        .frame(width: diameter, height: diameter)
    }
}

/// Flush-machined brushed silver-chrome CNC square-chamfered concave keycap with laser-engraved symbol/text.
struct BrushedSilverWaistbandKey<Content: View>: View {
    let isActive: Bool
    var showCrimsonDot: Bool = false
    var size: CGFloat = 40
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: .topTrailing) {
            ZStack {
                // Machined dark collar pocket
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(Color(white: 0.16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .stroke(Color.white.opacity(0.45), lineWidth: 0.6)
                    )

                // Brushed satin silver-chrome concave keycap
                RoundedRectangle(cornerRadius: 6.0, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: isActive
                                ? [Color(white: 0.70), Color(white: 0.84), Color(white: 0.76)]
                                : [Color(white: 0.90), Color(white: 0.78), Color(white: 0.71)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.0, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.85), Color.black.opacity(0.42)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.85
                            )
                    )
                    .padding(2.0)

                content()
                    .foregroundStyle(Color(red: 22.0 / 255.0, green: 23.0 / 255.0, blue: 26.0 / 255.0))
            }

            if showCrimsonDot {
                Circle()
                    .fill(PlataColors.crimsonAccent)
                    .frame(width: 4.5, height: 4.5)
                    .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 0.4))
                    .padding(.top, 4.5)
                    .padding(.trailing, 4.5)
            }
        }
        .frame(width: size, height: 38)
        .shadow(color: Color.black.opacity(0.28), radius: 1.5, y: 1)
    }
}

/// Physical recessed machined chrome AF/MF knurled sliding toggle switch for the brushed silver waistband.
struct BrushedSilverAFMFSlider: View {
    let isManualFocus: Bool
    let onToggle: () -> Void

    var body: some View {
        let darkInk = Color(red: 20.0 / 255.0, green: 21.0 / 255.0, blue: 24.0 / 255.0)
        Button {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            onToggle()
        } label: {
            VStack(spacing: 2.5) {
                HStack(spacing: 14) {
                    HStack(spacing: 3) {
                        Circle()
                            .fill(!isManualFocus ? PlataColors.crimsonAccent : Color.black.opacity(0.20))
                            .frame(width: 4.5, height: 4.5)
                        Text("AF")
                            .font(.system(size: 8.5, weight: .black, design: .monospaced))
                            .foregroundStyle(!isManualFocus ? darkInk : darkInk.opacity(0.45))
                    }
                    HStack(spacing: 3) {
                        Text("MF")
                            .font(.system(size: 8.5, weight: .black, design: .monospaced))
                            .foregroundStyle(isManualFocus ? darkInk : darkInk.opacity(0.45))
                        Circle()
                            .fill(isManualFocus ? PlataColors.crimsonAccent : Color.black.opacity(0.20))
                            .frame(width: 4.5, height: 4.5)
                    }
                }

                // Recessed machined chrome track + diamond-knurled brushed steel slider thumb
                ZStack(alignment: isManualFocus ? .trailing : .leading) {
                    Capsule(style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.24), Color(white: 0.42), Color(white: 0.56)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            Capsule(style: .continuous)
                                .stroke(Color.black.opacity(0.55), lineWidth: 0.85)
                        )

                    // Knurled steel slider block
                    ZStack {
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.92), Color(white: 0.72), Color(white: 0.58)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .stroke(Color.black.opacity(0.45), lineWidth: 0.65)
                            )
                        HStack(spacing: 2.0) {
                            ForEach(0..<4, id: \.self) { _ in
                                Rectangle()
                                    .fill(Color.black.opacity(0.32))
                                    .frame(width: 0.8, height: 9.5)
                            }
                        }
                    }
                    .frame(width: 28, height: 15.5)
                    .padding(1.8)
                    .shadow(color: .black.opacity(0.42), radius: 1.5, y: 0.8)
                }
                .frame(width: 66, height: 19)
                .animation(.spring(response: 0.22, dampingFraction: 0.78), value: isManualFocus)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isManualFocus ? "手动对焦 MF" : "自动对焦 AF")
    }
}

/// Symmetrical Bottom-Right Circular Brushed Dark-Titanium Front/Selfie Camera Flip Button.
struct CameraSelfieFlipButton: View {
    let isFrontCamera: Bool
    let onTap: () -> Void

    var body: some View {
        Button {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            onTap()
        } label: {
            ZStack {
                // Recessed outer dark gunmetal collar matching shutter concentric metalwork
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.05), Color(white: 0.16)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 52, height: 52)
                    .overlay(
                        Circle()
                            .stroke(
                                isFrontCamera ? PlataColors.crimsonAccent.opacity(0.85) : Color.white.opacity(0.18),
                                lineWidth: isFrontCamera ? 1.2 : 0.85
                            )
                    )

                // Concentric lathe-turned dark titanium inner button face
                Circle()
                    .fill(
                        AngularGradient(
                            gradient: Gradient(colors: [
                                Color(white: 0.22), Color(white: 0.36), Color(white: 0.18),
                                Color(white: 0.34), Color(white: 0.20), Color(white: 0.36), Color(white: 0.22)
                            ]),
                            center: .center
                        )
                    )
                    .frame(width: 41, height: 41)
                    .overlay(
                        Circle()
                            .stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.42), Color.black.opacity(0.82)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.9
                            )
                    )

                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(isFrontCamera ? PlataColors.crimsonReadout : Color(white: 0.88))
                    .shadow(color: .black.opacity(0.75), radius: 0.8, y: 0.6)
            }
            .shadow(color: .black.opacity(0.72), radius: 3.5, y: 1.5)
            .contentShape(Circle())
        }
        .buttonStyle(MachinedButtonStyle(pressedScale: 0.93, pressTravelY: 0.8))
        .accessibilityLabel(isFrontCamera ? "切换后置镜头" : "切换前置自拍镜头")
    }
}

/// Real physical German recessed dark anodized slot + diamond-knurled brushed-steel sliding toggle switch
/// with matte crimson enamel indicator pin when ON (used across Settings & hardware panels).
struct MachinedKnurledToggleSwitch: View {
    @Binding var isOn: Bool
    var onChanged: ((Bool) -> Void)? = nil

    var body: some View {
        Button {
            let next = !isOn
            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                isOn = next
            }
            onChanged?(next)
        } label: {
            ZStack {
                // Deep recessed machined track
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.06), Color(white: 0.14), Color(white: 0.10)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [Color.black.opacity(0.92), Color.white.opacity(0.24)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.9
                            )
                    )

                // Recessed matte crimson enamel jewel pin on the left track interior when ON
                HStack {
                    Circle()
                        .fill(isOn ? PlataColors.crimsonAccent : Color(white: 0.24))
                        .frame(width: 6.5, height: 6.5)
                        .shadow(color: isOn ? PlataColors.crimsonAccent.opacity(0.75) : .clear, radius: 2.5)
                        .padding(.leading, 8.5)
                    Spacer(minLength: 0)
                }

                // Brushed-steel diamond-knurled circular sliding actuator knob
                HStack {
                    if isOn { Spacer(minLength: 0) }
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.92), Color(white: 0.68), Color(white: 0.48)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        // Subtle knurling crosshatch texture
                        Canvas { ctx, size in
                            let step: CGFloat = 3.2
                            var p = Path()
                            var x: CGFloat = -size.height
                            while x < size.width + size.height {
                                p.move(to: CGPoint(x: x, y: 0))
                                p.addLine(to: CGPoint(x: x + size.height, y: size.height))
                                p.move(to: CGPoint(x: x + size.height, y: 0))
                                p.addLine(to: CGPoint(x: x, y: size.height))
                                x += step
                            }
                            ctx.stroke(p, with: .color(Color.black.opacity(0.24)), lineWidth: 0.55)
                        }
                        .clipShape(Circle())
                        .padding(2.5)

                        Circle()
                            .stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.85), Color.black.opacity(0.65)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 0.9
                            )
                    }
                    .frame(width: 22, height: 22)
                    .padding(2.5)
                    .shadow(color: .black.opacity(0.65), radius: 2.2, y: 1.0)
                    if !isOn { Spacer(minLength: 0) }
                }
            }
            .frame(width: 52, height: 27)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Native-feeling iOS left-edge interactive swipe-back gesture for `.fullScreenCover` subpages.
/// Strictly activates ONLY within the physical left screen edge (<= 28pt in global coordinates)
/// so it never conflicts with centered photo negative swiping, easel panning, or crop dragging.
struct EdgeSwipeBackModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isEnabled: Bool
    let onBack: () -> Void

    @State private var dragX: CGFloat = 0
    @State private var isTrackingEdge: Bool = false
    @State private var didCrossThreshold: Bool = false

    func body(content: Content) -> some View {
        GeometryReader { geo in
            let screenW = max(geo.size.width, 320)
            let progress = min(max(dragX / screenW, 0), 1)
            ZStack(alignment: .leading) {
                if dragX > 0.5 {
                    Color.black
                        .opacity(0.42 * (1.0 - progress))
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
                content
                    .offset(x: dragX)
                    .shadow(color: .black.opacity(dragX > 0.5 ? 0.55 : 0), radius: 16, x: -6, y: 0)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 12, coordinateSpace: .global)
                    .onChanged { val in
                        guard isEnabled else { return }
                        if !isTrackingEdge {
                            guard val.startLocation.x <= 28,
                                  val.translation.width > 8,
                                  val.translation.width > abs(val.translation.height) * 1.25 else {
                                return
                            }
                            isTrackingEdge = true
                            didCrossThreshold = false
                        }
                        let nextX = max(0, val.translation.width)
                        dragX = nextX
                        let crossed = nextX > 88
                        if crossed != didCrossThreshold {
                            didCrossThreshold = crossed
                            HapticEngine.shared.dialTick()
                        }
                    }
                    .onEnded { val in
                        guard isTrackingEdge else { return }
                        isTrackingEdge = false
                        didCrossThreshold = false
                        let shouldPop = val.translation.width > 88 || val.predictedEndTranslation.width > 150
                        if shouldPop {
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playFilterClick()
                            if reduceMotion {
                                dragX = 0
                                onBack()
                            } else {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    dragX = screenW
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                    onBack()
                                    dragX = 0
                                }
                            }
                        } else {
                            withAnimation(PlataMotion.resolve(PlataMotion.detentSlide, reduceMotion: reduceMotion)) {
                                dragX = 0
                            }
                        }
                    }
            )
        }
    }
}

extension View {
    func iosEdgeSwipeBack(isEnabled: Bool = true, onBack: @escaping () -> Void) -> some View {
        modifier(EdgeSwipeBackModifier(isEnabled: isEnabled, onBack: onBack))
    }
}
