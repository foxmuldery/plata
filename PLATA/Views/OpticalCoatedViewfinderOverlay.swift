import CoreMotion
import SwiftUI

struct QuickSnapOpticalLevel {
    private(set) var latched = false

    mutating func update(roll: Double?, flash: Bool = true) -> Bool {
        guard let roll, roll.isFinite else { latched = false; return false }
        if latched {
            if abs(roll) >= 1.2 { latched = false }
            return false
        }
        guard abs(roll) <= 0.4 else { return false }
        latched = true
        return flash
    }
}

/// The standard camera uses the existing horizon monitor. In QuickSnap alone its
/// built-in 1.05° cue would double-fire, so sample the same gravity axis quietly
/// and leave the 0.4°/1.2° visual and tactile threshold to QuickSnapOpticalLevel.
@MainActor
final class QuickSnapMotion: ObservableObject {
    @Published private(set) var roll: Double?
    private let motion = CMMotionManager()
    private var filtered: Double?

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30
        motion.startDeviceMotionUpdates(to: .main) { [weak self] capture, _ in
            guard let gravity = capture?.gravity else { return }
            let x = gravity.x, y = gravity.y, z = gravity.z
            Task { @MainActor [weak self] in
                guard let self, self.motion.isDeviceMotionActive else { return }
                guard abs(z) <= 0.86 else {
                    self.filtered = nil
                    if self.roll != nil { self.roll = nil }
                    return
                }
                let angle = atan2(x, -y) * 180 / .pi
                let cardinal = (angle / 90).rounded() * 90
                let deviation = min(35, max(-35, angle - cardinal))
                let smooth = self.filtered.map { $0 * 0.76 + deviation * 0.24 } ?? deviation
                self.filtered = smooth
                let quantized = (smooth * 20).rounded() / 20
                if self.roll != quantized { self.roll = quantized }
            }
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        filtered = nil
        roll = nil
    }
}

struct OpticalCoatedViewfinderOverlay: View {
    let wear: Double
    let serial: Int
    let roll: Double?
    let ev100: Double?
    let hapticEnabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var level = QuickSnapOpticalLevel()

    private static let opticWhite = Color(red: 238.0 / 255, green: 240.0 / 255, blue: 244.0 / 255) // #EEF0F4
    private static let brassBright = Color(red: 196.0 / 255, green: 170.0 / 255, blue: 118.0 / 255) // warm rubbed champagne-brass peak
    private static let brassMid = Color(red: 150.0 / 255, green: 124.0 / 255, blue: 80.0 / 255)    // #967C50
    private static let serialInk = Color(red: 204.0 / 255, green: 207.0 / 255, blue: 212.0 / 255).opacity(0.58)
    private static let magenta = Color(red: 1.0, green: 94.0 / 255, blue: 158.0 / 255)             // #FF5E9E
    private static let amber = Color(red: 1.0, green: 179.0 / 255, blue: 92.0 / 255)               // #FFB35C
    private static let jade = Color(red: 76.0 / 255, green: 224.0 / 255, blue: 179.0 / 255)        // #4CE0B3

    static func wearFraction(_ count: Int) -> Double {
        Double(min(max(count, 300), 3000) - 300) / 2700
    }

    static func glassGain(_ ev100: Double?) -> Double {
        guard let ev100, ev100.isFinite else { return 1 }
        return 0.5 + 0.5 * min(max((ev100 - 3) / 5, 0), 1)
    }

    var body: some View {
        let tilt = reduceMotion ? 0 : CGFloat(min(max((roll ?? 0) / 8, -1), 1))
        let gain = Self.glassGain(ev100)
        Canvas { context, size in
            let tight = min(size.width, size.height)
            guard tight > 72 else { return }
            let bounds = CGRect(origin: .zero, size: size)
            let px = 1 / max(1, displayScale)

            // Sculptural 3-step recessed matte-black optical baffle (24pt side wall, 26pt bottom apron for engraved SN).
            let s1 = min(8.0, tight * 0.032)
            let s2 = min(7.5, tight * 0.030)
            let s3 = min(7.0, tight * 0.028)
            let sideWall = s1 + s2 + s3 // ~22.5pt sculpted 3-tier baffle matching Panel 01
            let bottomExtra: CGFloat = min(4.5, tight * 0.016)
            let opening = CGRect(
                x: bounds.minX + sideWall,
                y: bounds.minY + sideWall,
                width: max(24, bounds.width - sideWall * 2),
                height: max(24, bounds.height - sideWall * 2 - bottomExtra)
            )
            let rOuter: CGFloat = min(32, tight * 0.115)
            let rStep2: CGFloat = max(12, rOuter - s1 * 0.92)
            let rStep3: CGFloat = max(10, rStep2 - s2 * 0.92)
            let rGlass: CGFloat = max(8, rStep3 - s3 * 0.85)
            let glassPath = Path(roundedRect: opening, cornerRadius: rGlass)

            // Preview-only optical chamber layers — never mixed into rendered JPEG/DNG/Darkroom outputs.
            var chamber = context
            chamber.clip(to: glassPath)

            // Layer 2a: 4-corner radial cosine vignette (14%–18% corner falloff, center 80% pure).
            let vignetteR = tight * 0.44
            for corner in [
                CGPoint(x: opening.minX, y: opening.minY),
                CGPoint(x: opening.maxX, y: opening.minY),
                CGPoint(x: opening.minX, y: opening.maxY),
                CGPoint(x: opening.maxX, y: opening.maxY)
            ] {
                chamber.fill(
                    glassPath,
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: .black.opacity(0.20), location: 0.0),
                            .init(color: .black.opacity(0.09), location: 0.46),
                            .init(color: .clear, location: 1.0)
                        ]),
                        center: corner,
                        startRadius: 0,
                        endRadius: vignetteR
                    )
                )
            }

            // Layer 1 (inner depth): Deep 16pt feathered recessed baffle cast shadow on all 4 sides of the glass.
            let shadowTop = min(18, opening.height * 0.16)
            let shadowBot = min(14, opening.height * 0.13)
            let shadowSide = min(15, opening.width * 0.14)
            chamber.fill(
                glassPath,
                with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.54), .black.opacity(0.18), .clear]),
                    startPoint: CGPoint(x: opening.midX, y: opening.minY),
                    endPoint: CGPoint(x: opening.midX, y: opening.minY + shadowTop)
                )
            )
            chamber.fill(
                glassPath,
                with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.36), .clear]),
                    startPoint: CGPoint(x: opening.midX, y: opening.maxY),
                    endPoint: CGPoint(x: opening.midX, y: opening.maxY - shadowBot)
                )
            )
            chamber.fill(
                glassPath,
                with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.42), .clear]),
                    startPoint: CGPoint(x: opening.minX, y: opening.midY),
                    endPoint: CGPoint(x: opening.minX + shadowSide, y: opening.midY)
                )
            )
            chamber.fill(
                glassPath,
                with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.34), .clear]),
                    startPoint: CGPoint(x: opening.maxX, y: opening.midY),
                    endPoint: CGPoint(x: opening.maxX - shadowSide, y: opening.midY)
                )
            )

            // Layer 3: Soft, feathered curved spherical meniscus sky glow in upper-left glass corner (zero hard stripe edges, Screen, ±6pt parallax).
            var grazing = chamber
            grazing.blendMode = .screen
            grazing.translateBy(x: -6 * tilt, y: 2 * tilt)
            let meniscusCenter = CGPoint(x: opening.minX + opening.width * 0.08, y: opening.minY + opening.height * 0.06)
            grazing.fill(
                glassPath,
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: .white.opacity(0.08 * gain), location: 0.00),
                        .init(color: .white.opacity(0.04 * gain), location: 0.35),
                        .init(color: .clear, location: 1.00)
                    ]),
                    center: meniscusCenter,
                    startRadius: 2,
                    endRadius: tight * 0.28
                )
            )

            // Layer 4: Multi-coated interference iridescence strictly masked to top-left & bottom-right 14% corner arcs (soft optical bloom, center 80% strictly 0%).
            let cornerExtent = tight * 0.165
            for (corner, sign) in [
                (CGPoint(x: opening.minX, y: opening.minY), CGFloat(1)),
                (CGPoint(x: opening.maxX, y: opening.maxY), CGFloat(-1))
            ] {
                var coating = chamber
                coating.blendMode = .screen
                coating.translateBy(x: -9 * tilt, y: -3 * tilt)

                // Soft radial rose-magenta -> warm-amber -> jade-teal interference wash tucked strictly into the glass corner (matches Panel 01 & Image 1).
                let washCenter = CGPoint(x: corner.x + sign * cornerExtent * 0.18, y: corner.y + sign * cornerExtent * 0.18)
                coating.fill(
                    glassPath,
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Self.magenta.opacity(0.11 * gain), location: 0.00),
                            .init(color: Self.amber.opacity(0.095 * gain), location: 0.36),
                            .init(color: Self.jade.opacity(0.065 * gain), location: 0.66),
                            .init(color: .clear, location: 1.00)
                        ]),
                        center: washCenter,
                        startRadius: 1,
                        endRadius: cornerExtent * 1.15
                    )
                )

                // Secondary subtle curved optical meniscus ghost inside the same corner pocket.
                let maskRect = CGRect(
                    x: corner.x - (sign > 0 ? cornerExtent * 0.20 : cornerExtent * 1.15),
                    y: corner.y - (sign > 0 ? cornerExtent * 0.20 : cornerExtent * 1.15),
                    width: cornerExtent * 1.35,
                    height: cornerExtent * 1.35
                )
                coating.clip(to: Path(ellipseIn: maskRect))
                var arc = Path()
                arc.addArc(
                    center: CGPoint(x: corner.x - sign * cornerExtent * 0.12, y: corner.y - sign * cornerExtent * 0.12),
                    radius: cornerExtent * 0.82,
                    startAngle: .degrees(sign > 0 ? 4 : 184),
                    endAngle: .degrees(sign > 0 ? 86 : 266),
                    clockwise: false
                )
                coating.stroke(
                    arc,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: Self.magenta.opacity(0.09 * gain), location: 0.25),
                            .init(color: Self.amber.opacity(0.085 * gain), location: 0.55),
                            .init(color: Self.jade.opacity(0.075 * gain), location: 0.82),
                            .init(color: .clear, location: 1.0)
                        ]),
                        startPoint: CGPoint(x: corner.x + sign * cornerExtent, y: corner.y),
                        endPoint: CGPoint(x: corner.x, y: corner.y + sign * cornerExtent)
                    ),
                    style: StrokeStyle(lineWidth: min(11, cornerExtent * 0.26), lineCap: .round)
                )
            }

            // Layer 1 (sculptural 3-tier neutral matte-black anodized bezel with 3D rounded molded terraces & deep step troughs).
            let tierRects: [CGRect] = [
                bounds,
                bounds.insetBy(dx: s1, dy: s1),
                bounds.insetBy(dx: s1 + s2, dy: s1 + s2),
                opening
            ]
            let tierRadii: [CGFloat] = [rOuter, rStep2, rStep3, rGlass]
            let tierGradients: [(Color, Color, Color)] = [
                // Step 1 (outermost sculpted ridge): warm neutral anodized black-graphite catching 11 o'clock studio sheen.
                (Color(red: 54.0 / 255, green: 54.0 / 255, blue: 56.0 / 255),
                 Color(red: 28.0 / 255, green: 28.0 / 255, blue: 30.0 / 255),
                 Color(red: 15.0 / 255, green: 15.0 / 255, blue: 16.0 / 255)),
                // Step 2 (recessed mid terrace): stepped deeper anodized graphite.
                (Color(red: 38.0 / 255, green: 38.0 / 255, blue: 40.0 / 255),
                 Color(red: 21.0 / 255, green: 21.0 / 255, blue: 22.0 / 255),
                 Color(red: 11.0 / 255, green: 11.0 / 255, blue: 12.0 / 255)),
                // Step 3 (innermost deep light baffle): matte extinction black.
                (Color(red: 24.0 / 255, green: 24.0 / 255, blue: 25.0 / 255),
                 Color(red: 13.0 / 255, green: 13.0 / 255, blue: 14.0 / 255),
                 Color(red: 7.0 / 255, green: 7.0 / 255, blue: 8.0 / 255))
            ]

            for i in 0..<3 {
                let outerRct = tierRects[i]
                let innerRct = tierRects[i + 1]
                var ring = Path(roundedRect: outerRct, cornerRadius: tierRadii[i])
                ring.addPath(Path(roundedRect: innerRct, cornerRadius: tierRadii[i + 1]))
                let (cTop, cMid, cBot) = tierGradients[i]
                context.fill(
                    ring,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: cTop, location: 0.0),
                            .init(color: cMid, location: 0.44),
                            .init(color: cBot, location: 1.0)
                        ]),
                        startPoint: CGPoint(x: outerRct.minX, y: outerRct.minY),
                        endPoint: CGPoint(x: outerRct.maxX, y: outerRct.maxY)
                    ),
                    style: FillStyle(eoFill: true)
                )

                // Deep recessed channel shadow separating each machined terrace (makes all 3 steps pop in 3D!).
                if i > 0 {
                    context.stroke(
                        Path(roundedRect: outerRct.insetBy(dx: 0.5, dy: 0.5), cornerRadius: tierRadii[i]),
                        with: .color(.black.opacity(0.90)),
                        lineWidth: 2.2
                    )
                }

                // Sculpted metallic ridge specular catchlight on top-left & soft ambient bounce on bottom-right.
                context.stroke(
                    Path(roundedRect: outerRct.insetBy(dx: 1.3, dy: 1.3), cornerRadius: max(4, tierRadii[i] - 1.3)),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .white.opacity(i == 0 ? 0.25 : (i == 1 ? 0.14 : 0.09)), location: 0.0),
                            .init(color: .white.opacity(i == 0 ? 0.07 : 0.04), location: 0.30),
                            .init(color: .clear, location: 0.55),
                            .init(color: .white.opacity(i == 0 ? 0.11 : 0.05), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: outerRct.minX, y: outerRct.minY),
                        endPoint: CGPoint(x: outerRct.maxX, y: outerRct.maxY)
                    ),
                    lineWidth: i == 0 ? 1.5 : 1.05
                )
            }

            // Subtle anodized champagne-brass outer shoulder sheen (base 0.32 matching fresh brass-painted housing in Image 1 & Panel 01,
            // deepening progressively with shutter count wear 300 -> 3000 shots).
            let clampedWear = min(max(wear, 0), 1)
            let brassLevel = 0.32 + 0.68 * clampedWear
            let brassPath = Path(roundedRect: bounds.insetBy(dx: 1.0, dy: 1.0), cornerRadius: max(4, rOuter - 1.0))
            context.stroke(
                brassPath,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Self.brassBright.opacity(0.55 * brassLevel), location: 0.00),
                        .init(color: Self.brassMid.opacity(0.28 * brassLevel), location: 0.28),
                        .init(color: .clear, location: 0.52),
                        .init(color: Self.brassMid.opacity(0.26 * brassLevel), location: 0.84),
                        .init(color: Self.brassBright.opacity(0.42 * brassLevel), location: 1.00)
                    ]),
                    startPoint: CGPoint(x: bounds.minX, y: bounds.minY),
                    endPoint: CGPoint(x: bounds.maxX, y: bounds.maxY)
                ),
                lineWidth: max(1.1, px * 1.5)
            )

            // Layer 2b: 1.5pt 11% cool-white optical glass chamfer refraction rim flush against innermost baffle wall.
            context.stroke(
                Path(roundedRect: opening.insetBy(dx: 0.75, dy: 0.75), cornerRadius: max(2, rGlass - 0.75)),
                with: .linearGradient(
                    Gradient(colors: [Self.opticWhite.opacity(0.15), Self.opticWhite.opacity(0.06), Self.opticWhite.opacity(0.12)]),
                    startPoint: CGPoint(x: opening.minX, y: opening.minY),
                    endPoint: CGPoint(x: opening.maxX, y: opening.maxY)
                ),
                lineWidth: 1.5
            )

            // Layer 5: Floating bright-line frame (1.9pt #EEF0F4 @ 84%, R6, 2pt soft glow, ±1.5pt parallax)
            // + bold left/right midpoint horizon-level ticks (25% idle -> 88% latched within ±0.4°).
            var brightLineCtx = context
            brightLineCtx.translateBy(x: -1.5 * tilt, y: 0)
            let frameInset = min(14, tight * 0.052)
            let frameRect = opening.insetBy(dx: frameInset, dy: frameInset)
            let leg = min(28, tight * 0.14)
            let cornerR: CGFloat = 6
            var marks = Path()
            for (x, y, sx, sy) in [
                (frameRect.minX, frameRect.minY, CGFloat(1), CGFloat(1)),
                (frameRect.maxX, frameRect.minY, CGFloat(-1), CGFloat(1)),
                (frameRect.minX, frameRect.maxY, CGFloat(1), CGFloat(-1)),
                (frameRect.maxX, frameRect.maxY, CGFloat(-1), CGFloat(-1))
            ] {
                marks.move(to: CGPoint(x: x, y: y + sy * leg))
                marks.addLine(to: CGPoint(x: x, y: y + sy * cornerR))
                marks.addQuadCurve(to: CGPoint(x: x + sx * cornerR, y: y), control: CGPoint(x: x, y: y))
                marks.addLine(to: CGPoint(x: x + sx * leg, y: y))
            }
            brightLineCtx.stroke(
                marks,
                with: .color(Self.opticWhite.opacity(0.14)),
                style: StrokeStyle(lineWidth: 4.2, lineCap: .round, lineJoin: .round)
            )
            brightLineCtx.stroke(
                marks,
                with: .color(Self.opticWhite.opacity(0.84)),
                style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round)
            )

            // Left & right midpoint horizon-level pins (bold & readable like Reference Image 1).
            let pinLen: CGFloat = 9.0
            var levelPins = Path()
            for (x, dir) in [(opening.minX + 3.5, CGFloat(1)), (opening.maxX - 3.5, CGFloat(-1))] {
                levelPins.move(to: CGPoint(x: x, y: opening.midY))
                levelPins.addLine(to: CGPoint(x: x + dir * pinLen, y: opening.midY))
            }
            brightLineCtx.stroke(
                levelPins,
                with: .color(.black.opacity(0.38)),
                style: StrokeStyle(lineWidth: 3.4, lineCap: .round)
            )
            brightLineCtx.stroke(
                levelPins,
                with: .color(Self.opticWhite.opacity(level.latched ? 0.92 : 0.65)),
                style: StrokeStyle(lineWidth: 1.9, lineCap: .round)
            )
        }
        .overlay(alignment: .bottom) {
            Text(verbatim: String(format: "MULTI-COATED · SN %04d", serial))
                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                .tracking(0.85)
                .foregroundStyle(Self.serialInk)
                .shadow(color: .black.opacity(0.95), radius: 0.4, y: -0.5)
                .padding(.bottom, 10)
        }
        .onChange(of: roll, initial: true) { _, value in
            if level.update(roll: value, flash: hapticEnabled) {
                HapticEngine.shared.vernierZeroDetent()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
