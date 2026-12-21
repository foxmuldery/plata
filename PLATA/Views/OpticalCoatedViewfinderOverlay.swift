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
    private lazy var motion = CMMotionManager()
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
        if roll != nil { roll = nil }
    }
}

struct OpticalCoatedViewfinderOverlay: View {
    let wear: Double
    let serial: Int
    let roll: Double?
    let ev100: Double?
    let hapticEnabled: Bool
    var useCyclesHousing: Bool = false
    var isLandscapeHousing: Bool = false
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
            let tight = min(size.width, size.height)
            let s1 = min(2.0, tight * 0.0076)
            let s2 = min(1.8, tight * 0.0068)
            let s3 = min(1.7, tight * 0.0064)
            let sideWall: CGFloat = useCyclesHousing ? (size.width * (isLandscapeHousing ? 0.0568 : 0.0798)) : (s1 + s2 + s3)
            let topWall: CGFloat = useCyclesHousing ? (size.height * (isLandscapeHousing ? 0.0778 : 0.0558)) : sideWall
            let botWall: CGFloat = useCyclesHousing ? (size.height * (isLandscapeHousing ? 0.1027 : 0.0734)) : (sideWall + min(5.0, tight * 0.017))
            let opening = CGRect(
                x: sideWall,
                y: topWall,
                width: max(24, size.width - sideWall * 2),
                height: max(24, size.height - topWall - botWall)
            )
            let rOuter = min(11.0, tight * 0.038)
            let rStep2 = max(7.0, rOuter - s1 * 0.92)
            let rStep3 = max(5.5, rStep2 - s2 * 0.92)
            let rGlass: CGFloat = useCyclesHousing ? max(8, tight * 0.0385) : max(4.5, rStep3 - s3 * 0.85)

            ZStack {
                // Physical 3D Curved Optical Eyepiece Glass Shader (concave meniscus reflections, thick-glass edge refraction,
                // deep recessed baffle shadow & Fresnel multi-coated AR interference — 100% preview-only!)
                if tight > 72 {
                    Rectangle()
                        .fill(.black)
                        .colorEffect(
                            ShaderLibrary.quicksnapOpticalGlassPBR(
                                .float2(Float(size.width), Float(size.height)),
                                .float4(Float(opening.minX), Float(opening.minY), Float(opening.width), Float(opening.height)),
                                .float(Float(rGlass)),
                                .float(Float(tilt)),
                                .float(Float(gain))
                            )
                        )
                        .allowsHitTesting(false)
                }

                // Layer 1 (3-Step Machined Recessed Housing):
                // QuickSnap B-Side uses Cycles 3D raytraced housing (qs_bezel_3d) overlaid without altering layout bounds;
                // A-Side Pro Camera uses slim precision zero-leak Metal 2.5D SDF PBR shader (quicksnapBezelPBR).
                if useCyclesHousing {
                    Color.clear
                        .overlay {
                            Image(isLandscapeHousing ? "qs_bezel_3d_land" : "qs_bezel_3d")
                                .resizable()
                                .interpolation(.high)
                                .frame(
                                    width: size.width * (isLandscapeHousing ? 1.1211 : 1.1745),
                                    height: size.height * (isLandscapeHousing ? 1.1701 : 1.1189)
                                )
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
                    guard tight > 72 else { return }

                    var brightLineCtx = context
                    brightLineCtx.translateBy(x: -1.5 * tilt, y: 0)
                    let frameInset = min(13, tight * 0.048)
                    let frameRect = opening.insetBy(dx: frameInset, dy: frameInset)
                    let leg = min(26, tight * 0.13)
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
                .font(.system(size: useCyclesHousing ? 9.0 : 6.5, weight: .medium, design: .monospaced))
                .tracking(0.75)
                .foregroundStyle(Self.serialInk)
                .shadow(color: .black.opacity(0.95), radius: 0.4, y: -0.5)
                .padding(.bottom, useCyclesHousing ? 15 : 2.2)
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
