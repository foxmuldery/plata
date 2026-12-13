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

    private static let metal = [0x14161A, 0x0F1115, 0x0A0B0E]
    private static let radii: [CGFloat] = [24, 19, 14, 14]
    private static let ink = Color(red: 238.0/255, green: 240.0/255, blue: 244.0/255)

    static func wearFraction(_ count: Int) -> Double {
        Double(min(max(count, 300), 3000) - 300) / 2700
    }

    static func glassGain(_ ev100: Double?) -> Double {
        guard let ev100, ev100.isFinite else { return 1 }
        return 0.5 + 0.5 * min(max((ev100 - 3)/5, 0), 1)
    }

    var body: some View {
        let t = reduceMotion ? 0 : CGFloat(min(max((roll ?? 0) / 8, -1), 1))
        let gain = Self.glassGain(ev100)
        Canvas { context, size in
            let tight = min(size.width, size.height)
            guard tight > 52 else { return }
            let bounds = CGRect(origin: .zero, size: size)
            let pitch = min(4.2, tight * 0.024)
            let opening = bounds.insetBy(dx: pitch * 3, dy: pitch * 3)
            let glass = Path(roundedRect: opening, cornerRadius: 14)
            let px = 1 / max(1, displayScale)

            // All light and wear is a viewfinder overlay, never a rendering input.
            var clipped = context
            clipped.clip(to: glass)
            for corner in [CGPoint(x: opening.minX, y: opening.minY),
                           CGPoint(x: opening.maxX, y: opening.minY),
                           CGPoint(x: opening.minX, y: opening.maxY),
                           CGPoint(x: opening.maxX, y: opening.maxY)] {
                clipped.fill(glass, with: .radialGradient(
                    Gradient(stops: [.init(color: .black.opacity(0.17), location: 0),
                                     .init(color: .black.opacity(0.085), location: 0.50),
                                     .init(color: .clear, location: 1)]),
                    center: corner, startRadius: 0, endRadius: tight * 0.46))
            }
            let shadowDepth = min(14, opening.height * 0.14)
            for (from, to) in [(opening.minY, opening.minY + shadowDepth), (opening.maxY, opening.maxY - shadowDepth)] {
                clipped.fill(glass, with: .linearGradient(Gradient(colors: [.black.opacity(0.22), .clear]),
                    startPoint: CGPoint(x: opening.midX, y: from), endPoint: CGPoint(x: opening.midX, y: to)))
            }
            clipped.blendMode = .screen
            var sky = clipped
            sky.translateBy(x: -6 * t, y: 0)
            let start = CGPoint(x: opening.minX - 12, y: opening.minY + opening.width * 0.41)
            let end = CGPoint(x: opening.minX + opening.width * 0.68, y: opening.minY - 2)
            var arch = Path()
            arch.move(to: start)
            arch.addQuadCurve(to: end, control: CGPoint(x: opening.minX + opening.width * 0.24, y: opening.minY + 2))
            for (width, alpha) in [(22.0, 0.010), (16.0, 0.016), (10.0, 0.022), (5.0, 0.026)] {
                sky.stroke(arch, with: .linearGradient(Gradient(colors: [.clear, .white.opacity(alpha * gain), .clear]),
                    startPoint: start, endPoint: end), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }

            var coating = clipped
            coating.translateBy(x: -9 * t, y: 2 * t)
            let radius = tight * 0.128
            for (x, y, sign) in [(opening.minX, opening.minY, CGFloat(1)),
                                 (opening.maxX, opening.maxY, CGFloat(-1))] {
                var arc = Path()
                arc.addArc(center: CGPoint(x: x - sign * radius * 0.27, y: y - sign * radius * 0.27),
                           radius: radius, startAngle: .degrees(sign > 0 ? 1 : 181),
                           endAngle: .degrees(sign > 0 ? 89 : 269), clockwise: false)
                let colors: [Color] = [
                    Color(red: 1, green: 94.0/255, blue: 158.0/255).opacity(0.09 * gain),
                    Color(red: 1, green: 179.0/255, blue: 92.0/255).opacity(0.08 * gain),
                    Color(red: 76.0/255, green: 224.0/255, blue: 179.0/255).opacity(0.09 * gain)
                ]
                coating.stroke(arc, with: .linearGradient(Gradient(colors: [.clear] + colors + [.clear]),
                    startPoint: CGPoint(x: x + sign * radius * 0.8, y: y),
                    endPoint: CGPoint(x: x, y: y + sign * radius * 0.8)),
                    style: StrokeStyle(lineWidth: min(8, radius * 0.22), lineCap: .round))
            }

            for i in 0..<3 {
                let inset = CGFloat(i) * pitch
                let o = bounds.insetBy(dx: inset, dy: inset)
                let inner = o.insetBy(dx: pitch, dy: pitch)
                var ring = Path(roundedRect: o, cornerRadius: Self.radii[i])
                ring.addPath(Path(roundedRect: inner, cornerRadius: Self.radii[i + 1]))
                let hex = Self.metal[i]
                let dark = Color(red: Double(hex >> 16 & 255)/255,
                                 green: Double(hex >> 8 & 255)/255, blue: Double(hex & 255)/255)
                context.fill(ring, with: .color(dark), style: FillStyle(eoFill: true))
                context.stroke(Path(roundedRect: o.insetBy(dx: px / 2, dy: px / 2), cornerRadius: Self.radii[i]),
                    with: .linearGradient(Gradient(colors: [.white.opacity(0.08), .clear, .clear]),
                        startPoint: CGPoint(x: o.midX, y: o.minY), endPoint: CGPoint(x: o.midX, y: o.maxY)), lineWidth: px)
            }
            if wear > 0 {
                context.stroke(Path(roundedRect: bounds.insetBy(dx: px, dy: px), cornerRadius: 24),
                               with: .color(Color(red: 140.0/255, green: 112.0/255, blue: 72.0/255).opacity(0.18 * wear)),
                               lineWidth: px * 0.5)
            }
            context.stroke(Path(roundedRect: opening.insetBy(dx: 0.75, dy: 0.75), cornerRadius: 13.25),
                           with: .color(Self.ink.opacity(0.11)), lineWidth: 1.5)

            let frame = opening.insetBy(dx: min(11, tight * 0.045), dy: min(11, tight * 0.045))
            let leg = min(22, tight * 0.12)
            let r = CGFloat(6)
            var marks = Path()
            for (x, y, sx, sy) in [(frame.minX, frame.minY, CGFloat(1), CGFloat(1)),
                                    (frame.maxX, frame.minY, CGFloat(-1), CGFloat(1)),
                                    (frame.minX, frame.maxY, CGFloat(1), CGFloat(-1)),
                                    (frame.maxX, frame.maxY, CGFloat(-1), CGFloat(-1))] {
                marks.move(to: CGPoint(x: x, y: y + sy * leg))
                marks.addLine(to: CGPoint(x: x, y: y + sy * r))
                marks.addQuadCurve(to: CGPoint(x: x + sx * r, y: y), control: CGPoint(x: x, y: y))
                marks.addLine(to: CGPoint(x: x + sx * leg, y: y))
            }
            context.stroke(marks, with: .color(Self.ink.opacity(0.09)), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
            context.stroke(marks, with: .color(Self.ink.opacity(0.82)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            var ticks = Path()
            for (x, direction) in [(frame.minX, CGFloat(1)), (frame.maxX, CGFloat(-1))] {
                ticks.move(to: CGPoint(x: x, y: frame.midY))
                ticks.addLine(to: CGPoint(x: x + direction * 3, y: frame.midY))
            }
            context.stroke(ticks, with: .color(Self.ink.opacity(level.latched ? 0.85 : 0.36)), lineWidth: 1.2)
        }
        .overlay(alignment: .bottom) {
            Text(verbatim: String(format: "MULTI-COATED · SN %04d", serial))
                .font(.system(size: 6, weight: .semibold, design: .monospaced))
                .tracking(0.65)
                .foregroundStyle(Color(red: 0.27, green: 0.28, blue: 0.3))
                .shadow(color: .black, radius: 0.4, y: -0.4)
                .padding(.bottom, 3)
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
