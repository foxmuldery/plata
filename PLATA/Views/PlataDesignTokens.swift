import SwiftUI

/// Classical German Precision Industrial Design tokens (Leica M11 Monochrom × Dieter Rams Braun).
/// Built on high-contrast clean skeuomorphism: bead-blasted matte anodized charcoal aluminum,
/// lathe-turned satin silver, carved recessed wells, 1px directional specular bevels, and one crimson signal.
enum PlataColors {
    static let pitchBlack        = Color(red: 0.035, green: 0.036, blue: 0.042) // #09090B
    static let chassisTop        = Color(red: 0.145, green: 0.149, blue: 0.162) // #252629
    static let anodizedChassis   = Color(red: 0.102, green: 0.106, blue: 0.118) // #1A1B1E
    static let anodizedDeckTop   = Color(red: 0.160, green: 0.165, blue: 0.180)
    static let anodizedDeckBot   = Color(red: 0.068, green: 0.070, blue: 0.079)
    static let recessedWell      = Color(red: 0.048, green: 0.050, blue: 0.058)
    static let recessedWellDeep  = Color(red: 0.028, green: 0.030, blue: 0.036)
    static let keyFaceTop        = Color(red: 0.175, green: 0.180, blue: 0.196)
    static let keyFaceMid        = Color(red: 0.125, green: 0.129, blue: 0.142)
    static let keyFaceBot        = Color(red: 0.088, green: 0.091, blue: 0.102)
    static let satinSilverBright = Color(red: 0.90,  green: 0.91,  blue: 0.93)
    static let satinSilverLight  = Color(red: 0.78,  green: 0.80,  blue: 0.83)
    static let satinSilverMid    = Color(red: 0.54,  green: 0.56,  blue: 0.60)
    static let satinSilverDark   = Color(red: 0.26,  green: 0.28,  blue: 0.32)
    static let engravedLabel     = Color(red: 0.90,  green: 0.91,  blue: 0.93)
    static let dimEngraving      = Color(red: 0.50,  green: 0.52,  blue: 0.56)
    static let crimsonAccent     = Color(red: 0.84,  green: 0.16,  blue: 0.16) // Single functional accent
    static let crimsonDeep       = Color(red: 0.48,  green: 0.07,  blue: 0.07)
    static let activeKeyGlow     = Color(red: 0.96,  green: 0.88,  blue: 0.74) // Warm tungsten indicator slit
}

/// Bead-blasted anodized aluminum deck with machined top chamfer, subtle micro-grain, and corner Torx screws.
struct AnodizedDeckBackground: View {
    var showCornerScrews: Bool = true

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [PlataColors.anodizedDeckTop, PlataColors.anodizedChassis, PlataColors.anodizedDeckBot],
                startPoint: .top,
                endPoint: .bottom
            )

            Canvas { ctx, size in
                var seed: UInt64 = 0x51A7A105
                let count = Int((size.width * size.height) / 110)
                for _ in 0..<min(count, 1600) {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    let x = CGFloat(seed % UInt64(max(1, Int(size.width))))
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    let y = CGFloat(seed % UInt64(max(1, Int(size.height))))
                    let bright = (seed & 1) == 0
                    ctx.fill(
                        Path(CGRect(x: x, y: y, width: 1.0, height: 1.0)),
                        with: .color(bright ? Color.white.opacity(0.032) : Color.black.opacity(0.06))
                    )
                }
            }
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                Rectangle().fill(Color.white.opacity(0.22)).frame(height: 0.8)
                Rectangle().fill(Color.black.opacity(0.55)).frame(height: 1.0)
                Spacer()
            }

            if showCornerScrews {
                VStack {
                    HStack {
                        PrecisionTorxScrew()
                        Spacer()
                        PrecisionTorxScrew()
                    }
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.top, 9)
                .allowsHitTesting(false)
            }
        }
    }
}

struct PrecisionTorxScrew: View {
    var size: CGFloat = 8.5

    var body: some View {
        ZStack {
            Circle()
                .fill(PlataColors.recessedWellDeep)
                .frame(width: size + 2, height: size + 2)
                .overlay(
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [Color.black.opacity(0.8), Color.white.opacity(0.14)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.7
                        )
                )
            Circle()
                .fill(
                    LinearGradient(
                        colors: [PlataColors.satinSilverDark, Color(white: 0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: size, height: size)
            Path { p in
                let c = size / 2
                let d = size * 0.26
                p.move(to: CGPoint(x: c - d, y: c))
                p.addLine(to: CGPoint(x: c + d, y: c))
                p.move(to: CGPoint(x: c, y: c - d))
                p.addLine(to: CGPoint(x: c, y: c + d))
            }
            .stroke(Color.black.opacity(0.85), lineWidth: 1.1)
            .frame(width: size, height: size)
            .rotationEffect(.degrees(35))
        }
    }
}

struct RecessedMetalWell: ViewModifier {
    var cornerRadius: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [PlataColors.recessedWellDeep, PlataColors.recessedWell],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.black.opacity(0.88),
                                Color.black.opacity(0.45),
                                Color.white.opacity(0.16)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1.0
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.black.opacity(0.65), lineWidth: 2.2)
                    .blur(radius: 1.5)
                    .offset(y: 1.2)
                    .mask(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            )
    }
}

extension View {
    func recessedMetalWell(cornerRadius: CGFloat = 8) -> some View {
        modifier(RecessedMetalWell(cornerRadius: cornerRadius))
    }
}

struct MechanicalPressStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.96

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? pressedScale : 1.0)
            .offset(y: configuration.isPressed ? 1.0 : 0.0)
            .brightness(configuration.isPressed ? -0.04 : 0.0)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct KnurledMetalSurface: View {
    var horizontal: Bool = false

    var body: some View {
        Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            let grad = Gradient(stops: [
                .init(color: PlataColors.satinSilverDark, location: 0.0),
                .init(color: PlataColors.satinSilverMid, location: 0.18),
                .init(color: PlataColors.satinSilverBright, location: 0.38),
                .init(color: PlataColors.satinSilverLight, location: 0.56),
                .init(color: PlataColors.satinSilverMid, location: 0.80),
                .init(color: PlataColors.satinSilverDark, location: 1.0)
            ])
            ctx.fill(
                Path(rect),
                with: .linearGradient(
                    grad,
                    startPoint: .zero,
                    endPoint: horizontal ? CGPoint(x: 0, y: size.height) : CGPoint(x: size.width, y: 0)
                )
            )

            let step: CGFloat = 3.2
            if horizontal {
                var x: CGFloat = 2.5
                while x < size.width - 2.0 {
                    var darkPath = Path()
                    darkPath.move(to: CGPoint(x: x, y: 1.5))
                    darkPath.addLine(to: CGPoint(x: x, y: size.height - 1.5))
                    ctx.stroke(darkPath, with: .color(Color.black.opacity(0.48)), lineWidth: 1.0)

                    var lightPath = Path()
                    lightPath.move(to: CGPoint(x: x + 1.0, y: 1.5))
                    lightPath.addLine(to: CGPoint(x: x + 1.0, y: size.height - 1.5))
                    ctx.stroke(lightPath, with: .color(Color.white.opacity(0.32)), lineWidth: 0.7)
                    x += step
                }
            } else {
                var y: CGFloat = 2.5
                while y < size.height - 2.0 {
                    var darkPath = Path()
                    darkPath.move(to: CGPoint(x: 1.5, y: y))
                    darkPath.addLine(to: CGPoint(x: size.width - 1.5, y: y))
                    ctx.stroke(darkPath, with: .color(Color.black.opacity(0.52)), lineWidth: 1.0)

                    var lightPath = Path()
                    lightPath.move(to: CGPoint(x: 1.5, y: y + 1.0))
                    lightPath.addLine(to: CGPoint(x: size.width - 1.5, y: y + 1.0))
                    ctx.stroke(lightPath, with: .color(Color.white.opacity(0.30)), lineWidth: 0.7)
                    y += step
                }
            }
        }
    }
}

struct LatheTurnedMetalCap: View {
    var diameter: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    AngularGradient(
                        colors: [
                            PlataColors.satinSilverMid,
                            PlataColors.satinSilverBright,
                            PlataColors.satinSilverLight,
                            PlataColors.satinSilverDark,
                            PlataColors.satinSilverBright,
                            PlataColors.satinSilverMid,
                            PlataColors.satinSilverDark,
                            PlataColors.satinSilverMid
                        ],
                        center: .center
                    )
                )
                .frame(width: diameter, height: diameter)

            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                var r: CGFloat = 6
                while r < size.width / 2 - 1.5 {
                    let circle = Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
                    ctx.stroke(circle, with: .color(Color.black.opacity(0.11)), lineWidth: 0.5)
                    r += 2.2
                }
            }
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())

            Circle()
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.75), Color.clear, Color.black.opacity(0.45)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.2
                )
                .frame(width: diameter - 1, height: diameter - 1)
        }
    }
}
