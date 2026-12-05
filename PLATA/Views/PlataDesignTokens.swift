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

            // 2. Sculpted outer brushed silver aluminum bezel collar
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
                .frame(width: collarD, height: collarD)
                .overlay {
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
                }
                .overlay {
                    // Stepped concentric chamfer groove on the outer ring
                    Circle()
                        .stroke(Color.black.opacity(0.45), lineWidth: 1.2)
                        .padding(4.5)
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
