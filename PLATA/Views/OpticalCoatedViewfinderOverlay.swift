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
    var useCyclesHousing: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var level = QuickSnapOpticalLevel()

    private static let opticWhite = Color(red: 238.0 / 255, green: 240.0 / 255, blue: 244.0 / 255) // #EEF0F4
    private static let brassBright = Color(red: 196.0 / 255, green: 170.0 / 255, blue: 118.0 / 255) // warm rubbed champagne-brass peak
    private static let brassMid = Color(red: 150.0 / 255, green: 124.0 / 255, blue: 80.0 / 255)    // #967C50
    private static let serialInk = Color(red: 208.0 / 255, green: 211.0 / 255, blue: 216.0 / 255).opacity(0.66)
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
        let clampedWear = min(max(wear, 0), 1)
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                // Interior glass optics (Layers 2a vignette, 1 inner cast shadows, 3 meniscus glow, 4 corner multi-coating).
                Canvas { context, size in
                    let tight = min(size.width, size.height)
                    guard tight > 72 else { return }
                    let bounds = CGRect(origin: .zero, size: size)

                    let sideWall: CGFloat = useCyclesHousing ? (size.width * 0.0829) : (min(8.0, tight * 0.032) + min(7.5, tight * 0.030) + min(7.0, tight * 0.028))
                    let topWall: CGFloat = useCyclesHousing ? (size.height * 0.0882) : sideWall
                    let botWall: CGFloat = useCyclesHousing ? (size.height * 0.1144) : (sideWall + min(4.8, tight * 0.017))
                    let opening = CGRect(
                        x: bounds.minX + sideWall,
                        y: bounds.minY + topWall,
                        width: max(24, bounds.width - sideWall * 2),
                        height: max(24, bounds.height - topWall - botWall)
                    )
                    let rGlass: CGFloat = useCyclesHousing ? max(8, size.width * 0.038) : max(8, max(10, max(12, min(32, tight * 0.115) - min(8.0, tight * 0.032) * 0.92) - min(7.5, tight * 0.030) * 0.92) - min(7.0, tight * 0.028) * 0.85)
                    let glassPath = Path(roundedRect: opening, cornerRadius: rGlass)

                    // Preview-only optical chamber layers — never mixed into rendered JPEG/DNG/Darkroom outputs.
                    var chamber = context
                    chamber.clip(to: glassPath)

                    // Layer 2a: 4-corner radial cosine vignette (center 80% pure).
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

                    // Layer 1 (inner depth): Deep feathered recessed baffle cast shadow on all 4 sides of the glass.
                    let shadowTop = min(19, opening.height * 0.17)
                    let shadowBot = min(14, opening.height * 0.13)
                    let shadowSide = min(16, opening.width * 0.15)
                    chamber.fill(
                        glassPath,
                        with: .linearGradient(
                            Gradient(colors: [.black.opacity(0.58), .black.opacity(0.20), .clear]),
                            startPoint: CGPoint(x: opening.midX, y: opening.minY),
                            endPoint: CGPoint(x: opening.midX, y: opening.minY + shadowTop)
                        )
                    )
                    chamber.fill(
                        glassPath,
                        with: .linearGradient(
                            Gradient(colors: [.black.opacity(0.38), .clear]),
                            startPoint: CGPoint(x: opening.midX, y: opening.maxY),
                            endPoint: CGPoint(x: opening.midX, y: opening.maxY - shadowBot)
                        )
                    )
                    chamber.fill(
                        glassPath,
                        with: .linearGradient(
                            Gradient(colors: [.black.opacity(0.46), .clear]),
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

                    // Layer 3: Soft, feathered curved spherical meniscus sky glow in upper-left glass corner (Screen, ±6pt parallax).
                    var grazing = chamber
                    grazing.blendMode = .screen
                    grazing.translateBy(x: -6 * tilt, y: 2 * tilt)
                    let meniscusCenter = CGPoint(x: opening.minX + opening.width * 0.08, y: opening.minY + opening.height * 0.06)
                    grazing.fill(
                        glassPath,
                        with: .radialGradient(
                            Gradient(stops: [
                                .init(color: .white.opacity(0.085 * gain), location: 0.00),
                                .init(color: .white.opacity(0.042 * gain), location: 0.35),
                                .init(color: .clear, location: 1.00)
                            ]),
                            center: meniscusCenter,
                            startRadius: 2,
                            endRadius: tight * 0.28
                        )
                    )

                    // Layer 4: Multi-coated interference iridescence strictly masked to top-left & bottom-right 16% corner arcs (center 80% strictly 0%).
                    let cornerExtent = tight * 0.165
                    for (corner, sign) in [
                        (CGPoint(x: opening.minX, y: opening.minY), CGFloat(1)),
                        (CGPoint(x: opening.maxX, y: opening.maxY), CGFloat(-1))
                    ] {
                        var coating = chamber
                        coating.blendMode = .screen
                        coating.translateBy(x: -9 * tilt, y: -3 * tilt)

                        let washCenter = CGPoint(x: corner.x + sign * cornerExtent * 0.18, y: corner.y + sign * cornerExtent * 0.18)
                        coating.fill(
                            glassPath,
                            with: .radialGradient(
                                Gradient(stops: [
                                    .init(color: Self.magenta.opacity(0.12 * gain), location: 0.00),
                                    .init(color: Self.amber.opacity(0.10 * gain), location: 0.36),
                                    .init(color: Self.jade.opacity(0.07 * gain), location: 0.66),
                                    .init(color: .clear, location: 1.00)
                                ]),
                                center: washCenter,
                                startRadius: 1,
                                endRadius: cornerExtent * 1.15
                            )
                        )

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
                                    .init(color: Self.magenta.opacity(0.095 * gain), location: 0.25),
                                    .init(color: Self.amber.opacity(0.09 * gain), location: 0.55),
                                    .init(color: Self.jade.opacity(0.078 * gain), location: 0.82),
                                    .init(color: .clear, location: 1.0)
                                ]),
                                startPoint: CGPoint(x: corner.x + sign * cornerExtent, y: corner.y),
                                endPoint: CGPoint(x: corner.x, y: corner.y + sign * cornerExtent)
                            ),
                            style: StrokeStyle(lineWidth: min(11, cornerExtent * 0.26), lineCap: .round)
                        )
                    }
                }

                // Layer 1 (3-Step Molded Recessed Housing):
                // QuickSnap B-Side uses Cycles 3D raytraced housing (qs_bezel_3d) overlaid without altering layout bounds;
                // A-Side Pro Camera uses aspect-adaptive Metal 2.5D SDF PBR shader (quicksnapBezelPBR).
                if useCyclesHousing {
                    Color.clear
                        .overlay {
                            Image("qs_bezel_3d")
                                .resizable()
                                .interpolation(.high)
                                .frame(width: size.width * 1.1590, height: size.height * 1.1723)
                                .allowsHitTesting(false)
                        }
                } else {
                    Rectangle()
                        .fill(.black)
                        .colorEffect(
                            ShaderLibrary.quicksnapBezelPBR(
                                .float2(Float(size.width), Float(size.height)),
                                .float(Float(clampedWear)),
                                .float(Float(tilt))
                            )
                        )
                }

                // Layer 5: Floating bright-line frame (1.9pt #EEF0F4 @ 84%, R6, soft glow, ±1.5pt parallax) + bold horizon pins.
                Canvas { context, size in
                    let tight = min(size.width, size.height)
                    guard tight > 72 else { return }
                    let sideWall: CGFloat = useCyclesHousing ? (size.width * 0.0829) : (min(8.0, tight * 0.032) + min(7.5, tight * 0.030) + min(7.0, tight * 0.028))
                    let topWall: CGFloat = useCyclesHousing ? (size.height * 0.0882) : sideWall
                    let botWall: CGFloat = useCyclesHousing ? (size.height * 0.1144) : (sideWall + min(4.8, tight * 0.017))
                    let opening = CGRect(
                        x: sideWall,
                        y: topWall,
                        width: max(24, size.width - sideWall * 2),
                        height: max(24, size.height - topWall - botWall)
                    )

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

                    let pinLen: CGFloat = 10.5
                    var levelPins = Path()
                    for (x, dir) in [(opening.minX + 2.5, CGFloat(1)), (opening.maxX - 2.5, CGFloat(-1))] {
                        levelPins.move(to: CGPoint(x: x, y: opening.midY))
                        levelPins.addLine(to: CGPoint(x: x + dir * pinLen, y: opening.midY))
                    }
                    brightLineCtx.stroke(
                        levelPins,
                        with: .color(.black.opacity(0.48)),
                        style: StrokeStyle(lineWidth: 3.8, lineCap: .round)
                    )
                    brightLineCtx.stroke(
                        levelPins,
                        with: .color(Self.opticWhite.opacity(level.latched ? 0.98 : 0.86)),
                        style: StrokeStyle(lineWidth: 2.0, lineCap: .round)
                    )
                }
            }
        }
        .overlay(alignment: .bottom) {
            Text(verbatim: String(format: "MULTI-COATED · SN %04d", serial))
                .font(.system(size: 9.0, weight: .medium, design: .monospaced))
                .tracking(0.85)
                .foregroundStyle(Self.serialInk)
                .shadow(color: .black.opacity(0.95), radius: 0.4, y: -0.5)
                .padding(.bottom, useCyclesHousing ? 16 : 10)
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
