import SwiftUI

/// Classical German Precision Industrial Design tokens (Leica M11 Monochrom × Dieter Rams Braun).
/// Matte anodized charcoal aluminum, satin machined silver bevels, crisp monospaced engraving, single crimson accent.
enum PlataColors {
    static let pitchBlack        = Color(red: 0.035, green: 0.035, blue: 0.043) // #09090B
    static let anodizedChassis   = Color(red: 0.105, green: 0.110, blue: 0.122) // #1B1C1F
    static let anodizedDeckTop   = Color(red: 0.155, green: 0.160, blue: 0.174)
    static let anodizedDeckBot   = Color(red: 0.075, green: 0.078, blue: 0.088)
    static let recessedWell      = Color(red: 0.055, green: 0.058, blue: 0.066)
    static let keyFaceTop        = Color(red: 0.145, green: 0.150, blue: 0.165)
    static let keyFaceBot        = Color(red: 0.095, green: 0.098, blue: 0.110)
    static let satinSilverLight  = Color(red: 0.80,  green: 0.82,  blue: 0.85)
    static let satinSilverMid    = Color(red: 0.56,  green: 0.58,  blue: 0.62)
    static let satinSilverDark   = Color(red: 0.28,  green: 0.30,  blue: 0.34)
    static let engravedLabel     = Color(red: 0.86,  green: 0.87,  blue: 0.89)
    static let dimEngraving      = Color(red: 0.52,  green: 0.54,  blue: 0.58)
    static let crimsonAccent     = Color(red: 0.86,  green: 0.21,  blue: 0.20) // Single functional accent
    static let activeKeyGlow     = Color(red: 0.98,  green: 0.89,  blue: 0.72) // Subtle warm-white edge glow
}

/// Reusable satin-anodized machined aluminum deck surface.
struct AnodizedDeckBackground: View {
    var body: some View {
        LinearGradient(
            colors: [PlataColors.anodizedDeckTop, PlataColors.anodizedChassis, PlataColors.anodizedDeckBot],
            startPoint: .top,
            endPoint: .bottom
        )
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(0.14))
                .frame(height: 1)
        }
    }
}

/// Reusable precision micro-knurled metal texture (used for film wheel & vernier thumb slider).
struct KnurledMetalSurface: View {
    var horizontal: Bool = false

    var body: some View {
        Canvas { ctx, size in
            let bg = Path(CGRect(origin: .zero, size: size))
            ctx.fill(
                bg,
                with: .linearGradient(
                    Gradient(colors: [
                        PlataColors.satinSilverDark,
                        PlataColors.satinSilverLight,
                        PlataColors.satinSilverMid,
                        PlataColors.satinSilverDark
                    ]),
                    startPoint: horizontal ? CGPoint(x: 0, y: 0) : CGPoint(x: 0, y: 0),
                    endPoint: horizontal ? CGPoint(x: 0, y: size.height) : CGPoint(x: size.width, y: 0)
                )
            )
            // Fine diamond / linear knurl ridges
            let step: CGFloat = 3.5
            if horizontal {
                var x: CGFloat = 2
                while x < size.width - 1 {
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 1))
                    p.addLine(to: CGPoint(x: x, y: size.height - 1))
                    ctx.stroke(p, with: .color(Color.black.opacity(0.38)), lineWidth: 1.0)
                    x += step
                }
            } else {
                var y: CGFloat = 2
                while y < size.height - 1 {
                    var p = Path()
                    p.move(to: CGPoint(x: 1, y: y))
                    p.addLine(to: CGPoint(x: size.width - 1, y: y))
                    ctx.stroke(p, with: .color(Color.black.opacity(0.42)), lineWidth: 1.0)
                    y += step
                }
            }
        }
    }
}
