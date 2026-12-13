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

    private static let stepColors: [Color] = [
        Color(red: 22.0 / 255, green: 24.0 / 255, blue: 29.0 / 255), // #16181D outer baffle step
        Color(red: 16.0 / 255, green: 18.0 / 255, blue: 23.0 / 255), // #101217 mid baffle step
        Color(red: 10.0 / 255, green: 11.0 / 255, blue: 14.0 / 255)  // #0A0B0E inner baffle step
    ]
    private static let stepRadii: [CGFloat] = [24, 19, 14, 14]
    private static let opticWhite = Color(red: 238.0 / 255, green: 240.0 / 255, blue: 244.0 / 255) // #EEF0F4
    private static let brassColor = Color(red: 140.0 / 255, green: 112.0 / 255, blue: 72.0 / 255)  // #8C7048
    private static let serialInk = Color(red: 180.0 / 255, green: 186.0 / 255, blue: 198.0 / 255).opacity(0.28)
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
            guard tight > 64 else { return }
            let bounds = CGRect(origin: .zero, size: size)
            // Single-side 3-step recessed matte-black baffle wall thickness: 15pt (3 × 5pt), scaled safely on compact frames.
            let stepWidth = min(5.0, tight * 0.029)
            let bezelThickness = stepWidth * 3
            let opening = bounds.insetBy(dx: bezelThickness, dy: bezelThickness)
            let innerRadius = min(14, opening.width * 0.14)
            let glass = Path(roundedRect: opening, cornerRadius: innerRadius)
            let px = 1 / max(1, displayScale)

            // Preview-only optical chamber layers — never mixed into rendered JPEG/DNG/Darkroom outputs.
            var chamber = context
            chamber.clip(to: glass)

            // Layer 2a: 4-corner radial cosine vignette (14%–18% corner falloff, center 100% pure).
            let vignetteRadius = tight * 0.44
            for corner in [
                CGPoint(x: opening.minX, y: opening.minY),
                CGPoint(x: opening.maxX, y: opening.minY),
                CGPoint(x: opening.minX, y: opening.maxY),
                CGPoint(x: opening.maxX, y: opening.maxY)
            ] {
                chamber.fill(
                    glass,
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: .black.opacity(0.17), location: 0),
                            .init(color: .black.opacity(0.08), location: 0.48),
                            .init(color: .clear, location: 1)
                        ]),
                        center: corner,
                        startRadius: 0,
                        endRadius: vignetteRadius
                    )
                )
            }

            // Layer 1 (inner depth): 14pt feathered dark baffle inner drop shadow on all 4 edges.
            let shadowDepth = min(14, opening.height * 0.14)
            let shadowSide = min(14, opening.width * 0.14)
            chamber.fill(
                glass,
                with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.38), .black.opacity(0.12), .clear]),
                    startPoint: CGPoint(x: opening.midX, y: opening.minY),
                    endPoint: CGPoint(x: opening.midX, y: opening.minY + shadowDepth)
                )
            )
            chamber.fill(
                glass,
                with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.28), .clear]),
                    startPoint: CGPoint(x: opening.midX, y: opening.maxY),
                    endPoint: CGPoint(x: opening.midX, y: opening.maxY - shadowDepth)
                )
            )
            chamber.fill(
                glass,
                with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.26), .clear]),
                    startPoint: CGPoint(x: opening.minX, y: opening.midY),
                    endPoint: CGPoint(x: opening.minX + shadowSide, y: opening.midY)
                )
            )
            chamber.fill(
                glass,
                with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.26), .clear]),
                    startPoint: CGPoint(x: opening.maxX, y: opening.midY),
                    endPoint: CGPoint(x: opening.maxX - shadowSide, y: opening.midY)
                )
            )

            // Layer 3: Upper-left 32° curved spherical meniscus grazing sky highlight (6–8% Screen, ±6pt parallax, low-EV 50%).
            var grazing = chamber
            grazing.blendMode = .screen
            grazing.translateBy(x: -6 * tilt, y: 2 * tilt)
            var skyArc = Path()
            skyArc.move(to: CGPoint(x: opening.minX - opening.width * 0.06, y: opening.minY + opening.height * 0.42))
            skyArc.addQuadCurve(
                to: CGPoint(x: opening.minX + opening.width * 0.66, y: opening.minY - opening.height * 0.08),
                control: CGPoint(x: opening.minX + opening.width * 0.16, y: opening.minY + opening.height * 0.02)
            )
            skyArc.addQuadCurve(
                to: CGPoint(x: opening.minX - opening.width * 0.06, y: opening.minY + opening.height * 0.49),
                control: CGPoint(x: opening.minX + opening.width * 0.21, y: opening.minY + opening.height * 0.08)
            )
            skyArc.closeSubpath()
            grazing.fill(
                skyArc,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .white.opacity(0.072 * gain), location: 0.48),
                        .init(color: .clear, location: 1)
                    ]),
                    startPoint: CGPoint(x: opening.minX, y: opening.minY + opening.height * 0.44),
                    endPoint: CGPoint(x: opening.minX + opening.width * 0.68, y: opening.minY)
                )
            )

            // Layer 4: Multi-coated interference iridescence strictly masked to top-left & bottom-right 12% corner crescents.
            // Center 80% of viewfinder remains strictly 0% opacity; corner peak <= 9% Screen.
            let cornerExtent = tight * 0.125
            for (corner, sign) in [
                (CGPoint(x: opening.minX, y: opening.minY), CGFloat(1)),
                (CGPoint(x: opening.maxX, y: opening.maxY), CGFloat(-1))
            ] {
                var coating = chamber
                coating.blendMode = .screen
                let maskRect = CGRect(
                    x: corner.x - (sign > 0 ? cornerExtent * 0.2 : cornerExtent * 1.18),
                    y: corner.y - (sign > 0 ? cornerExtent * 0.2 : cornerExtent * 1.18),
                    width: cornerExtent * 1.38,
                    height: cornerExtent * 1.38
                )
                coating.clip(to: Path(ellipseIn: maskRect))
                coating.translateBy(x: -9 * tilt, y: -3 * tilt)

                var arc = Path()
                arc.addArc(
                    center: CGPoint(x: corner.x - sign * cornerExtent * 0.18, y: corner.y - sign * cornerExtent * 0.18),
                    radius: cornerExtent * 0.92,
                    startAngle: .degrees(sign > 0 ? 4 : 184),
                    endAngle: .degrees(sign > 0 ? 86 : 266),
                    clockwise: false
                )
                coating.stroke(
                    arc,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: Self.magenta.opacity(0.088 * gain), location: 0.24),
                            .init(color: Self.amber.opacity(0.085 * gain), location: 0.52),
                            .init(color: Self.jade.opacity(0.082 * gain), location: 0.78),
                            .init(color: .clear, location: 1.0)
                        ]),
                        startPoint: CGPoint(x: corner.x + sign * cornerExtent * 0.95, y: corner.y),
                        endPoint: CGPoint(x: corner.x, y: corner.y + sign * cornerExtent * 0.95)
                    ),
                    style: StrokeStyle(lineWidth: min(9.5, cornerExtent * 0.28), lineCap: .round)
                )
            }

            // Layer 1 (bezel body): 3-step matte-black recessed baffle (R24 -> R19 -> R14).
            for i in 0..<3 {
                let inset = CGFloat(i) * stepWidth
                let outerRect = bounds.insetBy(dx: inset, dy: inset)
                let innerRect = outerRect.insetBy(dx: stepWidth, dy: stepWidth)
                let rOut = Self.stepRadii[i]
                let rIn = Self.stepRadii[i + 1]

                var ring = Path(roundedRect: outerRect, cornerRadius: rOut)
                ring.addPath(Path(roundedRect: innerRect, cornerRadius: rIn))
                context.fill(ring, with: .color(Self.stepColors[i]), style: FillStyle(eoFill: true))

                // Subtle recessed step groove dark shadow along outer-to-inner transition.
                if i > 0 {
                    context.stroke(
                        Path(roundedRect: outerRect.insetBy(dx: 0.5, dy: 0.5), cornerRadius: rOut),
                        with: .color(.black.opacity(0.65)),
                        lineWidth: 1.0
                    )
                }

                // Crisp 1px 8% top-edge anodized bevel catchlight on each step.
                context.stroke(
                    Path(roundedRect: outerRect.insetBy(dx: px * 0.5, dy: px * 0.5), cornerRadius: rOut),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .white.opacity(0.085), location: 0.0),
                            .init(color: .white.opacity(0.025), location: 0.28),
                            .init(color: .clear, location: 0.55),
                            .init(color: .white.opacity(0.03), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: outerRect.midX, y: outerRect.minY),
                        endPoint: CGPoint(x: outerRect.midX, y: outerRect.maxY)
                    ),
                    lineWidth: px
                )
            }

            // Progressive Brassing (#8C7048) along outermost bezel crease (0% <= 300 shots -> 18% >= 3000 shots).
            let clampedWear = min(max(wear, 0), 1)
            if clampedWear > 0 {
                let outerCrease = Path(roundedRect: bounds.insetBy(dx: px * 0.75, dy: px * 0.75), cornerRadius: 24)
                context.stroke(
                    outerCrease,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Self.brassColor.opacity(0.18 * clampedWear), location: 0.0),
                            .init(color: Self.brassColor.opacity(0.10 * clampedWear), location: 0.45),
                            .init(color: Self.brassColor.opacity(0.16 * clampedWear), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: bounds.minX, y: bounds.minY),
                        endPoint: CGPoint(x: bounds.maxX, y: bounds.maxY)
                    ),
                    lineWidth: max(0.5, px * 0.5)
                )
            }

            // Layer 2b: 1.5pt 11% cool-white optical glass chamfer rim flush against inner baffle wall.
            context.stroke(
                Path(roundedRect: opening.insetBy(dx: 0.75, dy: 0.75), cornerRadius: max(2, innerRadius - 0.75)),
                with: .color(Self.opticWhite.opacity(0.11)),
                lineWidth: 1.5
            )

            // Layer 5: Floating bright-line frame (1.6pt #EEF0F4 @ 82%, R6, 2pt soft halo, ±1.5pt optical parallax)
            // plus left/right midpoint 3pt hairline horizon-level pins (25% idle -> 85% latched within ±0.4°).
            var brightLineCtx = context
            brightLineCtx.translateBy(x: -1.5 * tilt, y: 0)
            let frameInset = min(13, tight * 0.05)
            let frameRect = opening.insetBy(dx: frameInset, dy: frameInset)
            let leg = min(24, tight * 0.125)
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
                with: .color(Self.opticWhite.opacity(0.11)),
                style: StrokeStyle(lineWidth: 3.6, lineCap: .round, lineJoin: .round)
            )
            brightLineCtx.stroke(
                marks,
                with: .color(Self.opticWhite.opacity(0.82)),
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round)
            )

            var levelPins = Path()
            for (x, dir) in [(frameRect.minX, CGFloat(1)), (frameRect.maxX, CGFloat(-1))] {
                levelPins.move(to: CGPoint(x: x, y: frameRect.midY))
                levelPins.addLine(to: CGPoint(x: x + dir * 4.5, y: frameRect.midY))
            }
            brightLineCtx.stroke(
                levelPins,
                with: .color(.black.opacity(0.32)),
                style: StrokeStyle(lineWidth: 2.6, lineCap: .round)
            )
            brightLineCtx.stroke(
                levelPins,
                with: .color(Self.opticWhite.opacity(level.latched ? 0.88 : 0.30)),
                style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
            )
        }
        .overlay(alignment: .bottom) {
            Text(verbatim: String(format: "MULTI-COATED · SN %04d", serial))
                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                .tracking(0.6)
                .foregroundStyle(Self.serialInk)
                .shadow(color: .black.opacity(0.85), radius: 0.4, y: -0.4)
                .padding(.bottom, 2.5)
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
