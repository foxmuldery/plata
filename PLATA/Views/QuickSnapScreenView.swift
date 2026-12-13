import AVFoundation
import AVKit
import SwiftUI
import UIKit

struct QuickSnapState: Codable, Equatable {
    var unreviewedQuickSnapCount = 0
    var totalShutterCount = 0
    var shutterCapInstalled = true
    var lastRearFocal = 35
    var lastQuickSnapID: String?

    mutating func recordDurableCapture(quickSnap: Bool, id: String? = nil) {
        if totalShutterCount < Int.max { totalShutterCount += 1 }
        guard quickSnap, let id, id != lastQuickSnapID else { return }
        unreviewedQuickSnapCount = min(99, unreviewedQuickSnapCount + 1)
        lastQuickSnapID = id
    }

    mutating func openLatest() { unreviewedQuickSnapCount = 0 }
}

struct QuickSnapFocalSelection: Equatable {
    static let rearStops = [24, 28, 35, 50]
    private(set) var isFront: Bool
    private(set) var lastRear: Int
    var detent: Int { isFront ? 0 : (Self.rearStops.firstIndex(of: lastRear) ?? 2) + 1 }
    var rearTarget: Int? { isFront ? nil : lastRear }

    init(isFront: Bool, lastRear: Int) {
        self.isFront = isFront
        self.lastRear = Self.rearStops.contains(lastRear) ? lastRear : 35
    }

    mutating func select(_ detent: Int) {
        guard (0...Self.rearStops.count).contains(detent) else { return }
        isFront = detent == 0
        if !isFront { lastRear = Self.rearStops[detent - 1] }
    }

    mutating func flip() { isFront.toggle() }
}

struct QuickSnapShutterGesture {
    private(set) var screw = false
    private(set) var travel: CGFloat = 0
    private var location = CGPoint.zero
    private var detents = 0
    private var toggled = false

    mutating func update(translation: CGSize) -> (ticks: Int, toggleCap: Bool) {
        let point = CGPoint(x: translation.width, y: translation.height)
        guard point.x.isFinite, point.y.isFinite else { return (0, false) }
        let radial = hypot(point.x, point.y)
        if screw {
            travel = min(10_000, travel + hypot(point.x - location.x, point.y - location.y))
        } else if radial >= 10 {
            screw = true
            travel = min(10_000, radial)
        }
        location = point
        let steps = Int(travel / 10)
        let newTicks = steps - detents
        detents = steps
        let toggle = travel >= 42 && !toggled
        toggled = toggled || toggle
        return (newTicks, toggle)
    }

    mutating func release(translation: CGSize) -> (fire: Bool, ticks: Int, toggleCap: Bool) {
        let update = update(translation: translation)
        return (!screw, update.ticks, update.toggleCap)
    }
}

@MainActor
final class QuickSnapStore: ObservableObject {
    static let shared = QuickSnapStore()
    nonisolated static let coatingKey = "ag47_optical_coating_enabled_v1"
    private static let stateKey = "ag47_quick_snap_state_v1"
    private static let serialKey = "ag47_optical_serial_v1"
    private let defaults: UserDefaults
    @Published private(set) var state: QuickSnapState
    let serial: Int

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.stateKey),
           var loaded = try? JSONDecoder().decode(QuickSnapState.self, from: data) {
            loaded.unreviewedQuickSnapCount = min(99, max(0, loaded.unreviewedQuickSnapCount))
            loaded.totalShutterCount = max(0, loaded.totalShutterCount)
            state = loaded
        } else { state = QuickSnapState() }
        if let stored = defaults.object(forKey: Self.serialKey) as? Int, (0...9999).contains(stored) {
            serial = stored
        } else {
            serial = Int(Date().timeIntervalSince1970.rounded(.down)) % 10_000
            defaults.set(serial, forKey: Self.serialKey)
        }
    }

    func mutate(_ update: (inout QuickSnapState) -> Void) {
        var next = state
        update(&next)
        guard next != state, let data = try? JSONEncoder().encode(next) else { return }
        defaults.set(data, forKey: Self.stateKey)
        state = next
    }
}

// MARK: - Cached Bead-Blasted Anodized Black-Paint Metal Chassis Texture

private enum QuickSnapChassisTexture {
    /// Fine bead-blasted cold-forged anodized monochrome grain (256×256, cached once).
    /// Produces realistic physical powder-coated / black-painted brass sheen at 1x without leather or plastic banding.
    static let tileImage: UIImage? = {
        let size = 256
        var pixels = [UInt8](repeating: 0, count: size * size)
        var seed: UInt64 = 0x4167_3437_1968_0047
        for i in 0..<(size * size) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let r1 = Int((seed >> 56) & 0xFF)
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let r2 = Int((seed >> 56) & 0xFF)
            // Triangular distribution centered around 128 for organic fine anodized matte grain.
            pixels[i] = UInt8(64 + ((r1 + r2) >> 2))
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(
                width: size,
                height: size,
                bitsPerComponent: 8,
                bitsPerPixel: 8,
                bytesPerRow: size,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: cg, scale: 2.0, orientation: .up)
    }()
}

// MARK: - Shared 8-Stop Circular Anisotropic Lathe-Turned Silver Palette

private enum QuickSnapMetalPalette {
    static let latheSilverStops: [Gradient.Stop] = [
        .init(color: Color(red: 238.0 / 255, green: 241.0 / 255, blue: 246.0 / 255), location: 0.000), // #EEF1F6
        .init(color: Color(red: 159.0 / 255, green: 166.0 / 255, blue: 178.0 / 255), location: 0.143), // #9FA6B2
        .init(color: Color(red: 220.0 / 255, green: 225.0 / 255, blue: 233.0 / 255), location: 0.286), // #DCE1E9
        .init(color: Color(red: 122.0 / 255, green: 129.0 / 255, blue: 141.0 / 255), location: 0.429), // #7A818D
        .init(color: Color(red: 242.0 / 255, green: 244.0 / 255, blue: 248.0 / 255), location: 0.571), // #F2F4F8
        .init(color: Color(red: 152.0 / 255, green: 160.0 / 255, blue: 172.0 / 255), location: 0.714), // #98A0AC
        .init(color: Color(red: 214.0 / 255, green: 220.0 / 255, blue: 229.0 / 255), location: 0.857), // #D6DCE5
        .init(color: Color(red: 238.0 / 255, green: 241.0 / 255, blue: 246.0 / 255), location: 1.000)  // #EEF1F6
    ]
    static let enamelRed = Color(red: 200.0 / 255, green: 35.0 / 255, blue: 44.0 / 255)      // #C8232C
    static let engravedSilver = Color(red: 218.0 / 255, green: 220.0 / 255, blue: 224.0 / 255) // #DADCE0
    static let opticWhite = Color(red: 238.0 / 255, green: 240.0 / 255, blue: 242.0 / 255)    // #EEF0F2
    static let mutedScale = Color(red: 176.0 / 255, green: 179.0 / 255, blue: 184.0 / 255)    // #B0B3B8 neutral engraved silver
}

@MainActor
struct QuickSnapScreenView: View {
    @ObservedObject var camera: CameraSessionManager
    @StateObject private var opticalMotion = QuickSnapMotion()
    @ObservedObject var store: QuickSnapStore
    let stock: FilmStock
    let fallback: UIImage?
    let selected: QuickSnapFocalSelection
    let onExit: () -> Void
    let onSettings: () -> Void
    let onReview: () -> Void
    let onSetDetent: (Int) -> Void
    let onFlip: () -> Void
    let onShutter: () -> Void
    let canFire: Bool
    let blackingOut: Bool
    let status: String?
    @ObservedObject private var l10n = PlataL10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var shutter = QuickSnapShutterGesture()
    @GestureState private var shutterTouched = false
    @State private var turns = 0.0

    var body: some View {
        GeometryReader { g in
            let landscape = g.size.width > g.size.height
            let sideMargin: CGFloat = g.size.width < 350 ? 12 : 18
            let contentWidth = max(120, min(g.size.width - sideMargin * 2, landscape ? g.size.height * 1.18 : 460))
            // Bold, physical mechanical shutter centerpiece (matching Benchmark Image 1 proportions).
            let shutterSize: CGFloat = landscape ? 72 : (g.size.width < 350 ? 86 : 98)
            let railWidth: CGFloat = min(contentWidth, g.size.width < 350 ? 222 : 246)
            let railHeight: CGFloat = 60
            let topOffset: CGFloat = landscape ? 4 : 14
            let shoulderRowHeight: CGFloat = 44
            let shoulderToFinder: CGFloat = landscape ? 4 : 16
            let bottomCleanMargin: CGFloat = landscape ? 10 : max(38, 44 - g.safeAreaInsets.bottom)

            // Classic pocket rangefinder frame proportions (matching Image 1 ~47-51% screen height, sculptural lower deck ~36%).
            let lowerDeckTarget = landscape
                ? shutterSize + railHeight + 16
                : max(shutterSize + railHeight + 84, g.size.height * 0.36)
            let maxFinderHeight = max(84, g.size.height - topOffset - shoulderRowHeight - shoulderToFinder - lowerDeckTarget - bottomCleanMargin)
            let finderWidth = landscape ? min(contentWidth, maxFinderHeight * 1.48) : contentWidth
            // Match Benchmark Image 1's composed, slightly horizontal / near-square classic rangefinder optical bezel (~0.90–0.96 H/W).
            let finderHeight = landscape ? maxFinderHeight : min(maxFinderHeight, finderWidth * 0.94)

            let remainingLower = max(shutterSize + railHeight + 28, g.size.height - topOffset - shoulderRowHeight - shoulderToFinder - finderHeight - bottomCleanMargin)
            let finderToShutterGap = landscape ? 6 : max(28, min(52, (remainingLower - shutterSize - railHeight - 32) * 0.56))
            let shutterToRailGap = landscape ? 6 : max(28, min(38, remainingLower - finderToShutterGap - shutterSize - railHeight))

            ZStack {
                chassisBackground.ignoresSafeArea()

                VStack(spacing: 0) {
                    Spacer().frame(height: topOffset)

                    shoulders
                        .frame(width: finderWidth, height: shoulderRowHeight)

                    Spacer().frame(height: shoulderToFinder)

                    finder
                        .frame(width: finderWidth, height: finderHeight)

                    Spacer().frame(height: finderToShutterGap)

                    shutterButton(diameter: shutterSize)

                    Spacer().frame(height: shutterToRailGap)

                    lensRail
                        .frame(width: railWidth, height: railHeight)

                    Spacer(minLength: bottomCleanMargin)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { opticalMotion.start() } else { opticalMotion.stop() }
        }
        .onDisappear { opticalMotion.stop() }
    }

    // MARK: - 1968 Bead-Blasted Matte-Black Anodized Cold-Forged Chassis

    private var chassisBackground: some View {
        ZStack {
            // Directional 11 o'clock studio sheen across neutral matte bead-blasted anodized black-painted brass (zero cool-blue cast).
            LinearGradient(
                stops: [
                    .init(color: Color(red: 52.0 / 255, green: 52.0 / 255, blue: 54.0 / 255), location: 0.00), // #343436 top-left studio light
                    .init(color: Color(red: 32.0 / 255, green: 32.0 / 255, blue: 34.0 / 255), location: 0.34), // #202022 mid anodized black metal
                    .init(color: Color(red: 22.0 / 255, green: 22.0 / 255, blue: 23.0 / 255), location: 0.68), // #161617
                    .init(color: Color(red: 15.0 / 255, green: 15.0 / 255, blue: 16.0 / 255), location: 1.00)  // #0F0F10 deep bottom-right shadow
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            // Soft upper-left studio bounce glow so the anodized body breathes like painted brass.
            RadialGradient(
                stops: [
                    .init(color: Color.white.opacity(0.06), location: 0.0),
                    .init(color: Color.clear, location: 1.0)
                ],
                center: UnitPoint(x: 0.14, y: 0.08),
                startRadius: 10,
                endRadius: 360
            )
            .allowsHitTesting(false)
            // Crisp bead-blasted anodized micro-grain texture visible at 1x (zero leather, zero plastic flatness).
            if let tile = QuickSnapChassisTexture.tileImage {
                Image(uiImage: tile)
                    .resizable(resizingMode: .tile)
                    .opacity(0.13)
                    .blendMode(.overlay)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Top Symmetrical Shoulders (Left • Ag47 + Right Sculpted Magnifier Counter)

    private var shoulders: some View {
        HStack(alignment: .center) {
            Button(action: onExit) {
                HStack(spacing: 9) {
                    enamelDot
                    Text(verbatim: "Ag47")
                        .font(.system(size: 22.5, weight: .regular, design: .default))
                        .tracking(0.4)
                        .foregroundStyle(QuickSnapMetalPalette.engravedSilver)
                        .shadow(color: .black.opacity(0.95), radius: 0.5, y: -0.9)
                        .shadow(color: .white.opacity(0.08), radius: 0.3, y: 0.5)
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.tr("返回专业相机"))
            .contextMenu { Button(l10n.tr("拍摄模式"), action: onSettings) }
            .accessibilityAction(named: Text(l10n.tr("拍摄模式"))) { onSettings() }

            Spacer()

            Button(action: onReview) {
                counterWell
                    .frame(width: 44, height: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(l10n.tr("查看最新快拍"))
            .accessibilityValue(String(store.state.unreviewedQuickSnapCount))
        }
    }

    private var enamelDot: some View {
        Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            // Recessed milled enamel socket with lower rim catchlight.
            ctx.fill(Path(ellipseIn: rect), with: .color(.black.opacity(0.92)))
            ctx.stroke(
                Path(ellipseIn: rect.insetBy(dx: 0.35, dy: 0.35)),
                with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.95), .white.opacity(0.20)]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                ),
                lineWidth: 0.7
            )
            let dotRect = rect.insetBy(dx: 1.0, dy: 1.0)
            ctx.fill(
                Path(ellipseIn: dotRect),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: Color(red: 236.0 / 255, green: 72.0 / 255, blue: 80.0 / 255), location: 0.0),
                        .init(color: QuickSnapMetalPalette.enamelRed, location: 0.48),
                        .init(color: Color(red: 112.0 / 255, green: 12.0 / 255, blue: 18.0 / 255), location: 1.0)
                    ]),
                    center: CGPoint(x: dotRect.minX + dotRect.width * 0.36, y: dotRect.minY + dotRect.height * 0.32),
                    startRadius: 0.2,
                    endRadius: dotRect.width * 0.72
                )
            )
            // Tiny glass enamel specular pinpoint.
            let glint = CGRect(x: dotRect.minX + dotRect.width * 0.24, y: dotRect.minY + dotRect.height * 0.18, width: 1.6, height: 1.2)
            ctx.fill(Path(ellipseIn: glint), with: .color(.white.opacity(0.45)))
        }
        .frame(width: 8.5, height: 8.5)
    }

    // MARK: - Panel 02: Flush-Recessed Sculpted Circular Magnifier Mechanical Frame Counter

    private var counterWell: some View {
        let count = store.state.unreviewedQuickSnapCount
        let isSilent = count == 0
        // 38pt outer sculpted chamfer bezel housing a 26.5pt magnifying odometer lens aperture (matches Image 1 & Panel 02).
        return ZStack {
            Canvas { ctx, size in
                let bounds = CGRect(origin: .zero, size: size)
                let center = CGPoint(x: bounds.midX, y: bounds.midY)

                // Outer milled recess shadow on chassis.
                ctx.fill(Path(ellipseIn: bounds), with: .color(.black.opacity(0.92)))

                // Sculpted sloped dark-anodized metal chamfer bezel ring (top-left bright rim -> dark bottom-right).
                let bezelRect = bounds.insetBy(dx: 1.3, dy: 1.3)
                ctx.fill(
                    Path(ellipseIn: bezelRect),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 78.0 / 255, green: 80.0 / 255, blue: 84.0 / 255), location: 0.0),
                            .init(color: Color(red: 28.0 / 255, green: 29.0 / 255, blue: 31.0 / 255), location: 0.44),
                            .init(color: Color(red: 13.0 / 255, green: 13.0 / 255, blue: 14.0 / 255), location: 0.76),
                            .init(color: Color(red: 62.0 / 255, green: 64.0 / 255, blue: 68.0 / 255), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: bezelRect.minX, y: bezelRect.minY),
                        endPoint: CGPoint(x: bezelRect.maxX, y: bezelRect.maxY)
                    )
                )
                ctx.stroke(
                    Path(ellipseIn: bezelRect.insetBy(dx: 0.55, dy: 0.55)),
                    with: .linearGradient(
                        Gradient(colors: [.white.opacity(0.34), .clear, .white.opacity(0.22)]),
                        startPoint: CGPoint(x: bezelRect.minX, y: bezelRect.minY),
                        endPoint: CGPoint(x: bezelRect.maxX, y: bezelRect.maxY)
                    ),
                    lineWidth: 0.95
                )

                // Inner chamfer lip dropping down into the #08090B odometer drum well (lower-right inner rim catches 11-o'clock light!).
                let innerRimRect = bounds.insetBy(dx: 4.8, dy: 4.8)
                ctx.fill(Path(ellipseIn: innerRimRect), with: .color(Color(red: 5.0 / 255, green: 6.0 / 255, blue: 7.0 / 255)))
                ctx.stroke(
                    Path(ellipseIn: innerRimRect.insetBy(dx: 0.45, dy: 0.45)),
                    with: .linearGradient(
                        Gradient(colors: [.black.opacity(0.95), .clear, .white.opacity(0.36)]),
                        startPoint: CGPoint(x: innerRimRect.minX, y: innerRimRect.minY),
                        endPoint: CGPoint(x: innerRimRect.maxX, y: innerRimRect.maxY)
                    ),
                    lineWidth: 1.05
                )

                // Deep #08090B drum cavity + crisp graduated scale-wheel teeth (top & bottom).
                let wellRect = bounds.insetBy(dx: 5.7, dy: 5.7)
                let wellPath = Path(ellipseIn: wellRect)
                ctx.fill(wellPath, with: .color(Color(red: 9.0 / 255, green: 9.0 / 255, blue: 10.0 / 255)))

                var cavity = ctx
                cavity.clip(to: wellPath)
                let tickSpecs: [(CGFloat, CGFloat)] = [(-6.4, 2.6), (-3.2, 2.6), (0.0, 3.8), (3.2, 2.6), (6.4, 2.6)]
                var teeth = Path()
                for (dx, len) in tickSpecs {
                    let x = center.x + dx
                    teeth.move(to: CGPoint(x: x, y: wellRect.minY + 0.4))
                    teeth.addLine(to: CGPoint(x: x, y: wellRect.minY + 0.4 + len))
                    teeth.move(to: CGPoint(x: x, y: wellRect.maxY - 0.4))
                    teeth.addLine(to: CGPoint(x: x, y: wellRect.maxY - 0.4 - len))
                }
                cavity.stroke(
                    teeth,
                    with: .color(QuickSnapMetalPalette.opticWhite.opacity(0.56)),
                    style: StrokeStyle(lineWidth: 0.85, lineCap: .round)
                )
            }

            // Monospaced engraved drum numerals (00 = 38% dim silent state; 01–99 = #EEF0F4 bright silver-white).
            Text(verbatim: String(format: "%02d", count))
                .font(.system(size: 13.5, weight: .medium, design: .monospaced).monospacedDigit())
                .foregroundStyle(isSilent ? QuickSnapMetalPalette.opticWhite.opacity(0.38) : QuickSnapMetalPalette.opticWhite)
                .contentTransition(.numericText(countsDown: false))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: count)

            // Cylindrical drum curvature darkening (top/bottom 25%) + 3D domed sapphire crystal lens reflections.
            Canvas { ctx, size in
                let wellRect = CGRect(origin: .zero, size: size).insetBy(dx: 5.7, dy: 5.7)
                let wellPath = Path(ellipseIn: wellRect)
                var clipped = ctx
                clipped.clip(to: wellPath)

                clipped.fill(
                    wellPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .black.opacity(0.72), location: 0.00),
                            .init(color: .black.opacity(0.20), location: 0.25),
                            .init(color: .clear, location: 0.36),
                            .init(color: .clear, location: 0.64),
                            .init(color: .black.opacity(0.20), location: 0.75),
                            .init(color: .black.opacity(0.72), location: 1.00)
                        ]),
                        startPoint: CGPoint(x: wellRect.midX, y: wellRect.minY),
                        endPoint: CGPoint(x: wellRect.midX, y: wellRect.maxY)
                    )
                )

                // Lush curved 35° convex magnifying glass specular highlight crescent (upper-left) + crisp lower-right bounce (Panel 02).
                let domeGloss = CGRect(
                    x: wellRect.minX + wellRect.width * 0.06,
                    y: wellRect.minY + wellRect.height * 0.05,
                    width: wellRect.width * 0.62,
                    height: wellRect.height * 0.38
                )
                clipped.fill(
                    Path(ellipseIn: domeGloss),
                    with: .linearGradient(
                        Gradient(colors: [.white.opacity(0.36), .white.opacity(0.11), .clear]),
                        startPoint: CGPoint(x: domeGloss.minX, y: domeGloss.minY),
                        endPoint: CGPoint(x: domeGloss.maxX, y: domeGloss.maxY)
                    )
                )
                var crescent = Path()
                crescent.addArc(
                    center: CGPoint(x: wellRect.midX, y: wellRect.midY),
                    radius: wellRect.width * 0.44,
                    startAngle: .degrees(194),
                    endAngle: .degrees(284),
                    clockwise: false
                )
                clipped.stroke(
                    crescent,
                    with: .linearGradient(
                        Gradient(colors: [.white.opacity(0.34), .clear]),
                        startPoint: CGPoint(x: wellRect.minX, y: wellRect.minY),
                        endPoint: CGPoint(x: wellRect.maxX, y: wellRect.midY)
                    ),
                    style: StrokeStyle(lineWidth: 2.8, lineCap: .round)
                )
                var lowerBounce = Path()
                lowerBounce.addArc(
                    center: CGPoint(x: wellRect.midX, y: wellRect.midY),
                    radius: wellRect.width * 0.44,
                    startAngle: .degrees(20),
                    endAngle: .degrees(80),
                    clockwise: false
                )
                clipped.stroke(
                    lowerBounce,
                    with: .color(.white.opacity(0.24)),
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
                )
            }
            .allowsHitTesting(false)
        }
        .frame(width: 38, height: 38)
        .shadow(color: .black.opacity(0.72), radius: 5, y: 3)
    }

    // MARK: - Panel 01: 5-Layer Coated Optical Viewfinder

    private var finder: some View {
        ZStack {
            MonochromeMetalView(
                sourceImage: camera.isUsingSimulatorFallback ? fallback : nil,
                frameBridge: camera.isUsingSimulatorFallback ? nil : camera.frameBridge,
                config: MonochromeRenderConfig(
                    params: stock.params,
                    filter: .off,
                    isoNoiseFactor: MonochromeRenderConfig.normalizedLiveISO(camera.currentISO)
                )
            )
            OpticalCoatedViewfinderOverlay(
                wear: OpticalCoatedViewfinderOverlay.wearFraction(store.state.totalShutterCount),
                serial: store.serial,
                roll: opticalMotion.roll,
                ev100: camera.opticalMeterEV100,
                hapticEnabled: true
            )
            if blackingOut {
                Color(red: 14.0 / 255, green: 15.0 / 255, blue: 18.0 / 255)
                    .allowsHitTesting(false)
            }
            if let status, !status.isEmpty {
                VStack {
                    Spacer()
                    Text(status)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(QuickSnapMetalPalette.opticWhite)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(.black.opacity(0.74)))
                        .padding(.bottom, 30)
                }
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        // Heavy sculptural 3D cast drop shadow beneath the protruding black-painted optical housing (matches Image 1).
        .shadow(color: .black.opacity(0.78), radius: 18, x: 3, y: 12)
        .shadow(color: .black.opacity(0.92), radius: 3.5, x: 0.5, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
        .highPriorityGesture(TapGesture(count: 2).onEnded { onFlip() })
        .background(QuickSnapHardwareShutter(enabled: canFire, onRelease: onShutter).frame(width: 0, height: 0))
    }

    // MARK: - Panel 03: Sculptural 3D CNC Machined Shutter (State A Concave Crimson Cap vs State B Bare M3 Plunger)

    private func shutterButton(diameter: CGFloat) -> some View {
        let capOn = store.state.shutterCapInstalled
        return Canvas { ctx, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerR = diameter * 0.5
            let scale = diameter / 96.0
            let twistRad = turns * .pi / 180.0
            let lightAngle: Double = -2.0943951 // 11 o'clock top-left studio light

            // 1. 3D Sculpted Tight Machined Pyramid CNC Knurled Outer Sleeve (78 crisp solid ridges — matches Image 1 & Panel 03!).
            let knurlCount = 78
            let ridgeTipR = outerR
            let ridgeValleyR = outerR - 2.6 * scale
            var knurlOutline = Path()
            for i in 0..<(knurlCount * 2) {
                let a = (Double(i) / Double(knurlCount * 2)) * (.pi * 2.0)
                let r = (i % 2 == 0) ? ridgeTipR : (ridgeTipR - 1.05 * scale)
                let pt = CGPoint(x: center.x + CGFloat(cos(a)) * r, y: center.y + CGFloat(sin(a)) * r)
                if i == 0 { knurlOutline.move(to: pt) } else { knurlOutline.addLine(to: pt) }
            }
            knurlOutline.closeSubpath()

            // Fill scalloped gear silhouette with directional 11-o'clock machined stainless metal gradient.
            ctx.fill(
                knurlOutline,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: Color(red: 234.0 / 255, green: 236.0 / 255, blue: 240.0 / 255), location: 0.00),
                        .init(color: Color(red: 162.0 / 255, green: 166.0 / 255, blue: 173.0 / 255), location: 0.36),
                        .init(color: Color(red: 94.0 / 255, green: 98.0 / 255, blue: 105.0 / 255), location: 0.72),
                        .init(color: Color(red: 52.0 / 255, green: 54.0 / 255, blue: 58.0 / 255), location: 1.00)
                    ]),
                    startPoint: CGPoint(x: center.x - outerR * 0.7, y: center.y - outerR * 0.8),
                    endPoint: CGPoint(x: center.x + outerR * 0.7, y: center.y + outerR * 0.8)
                )
            )

            // Draw individual 3D lit facet + shadowed groove flank on every knurled tooth for solid CNC relief!
            for i in 0..<knurlCount {
                let aCenter = (Double(i) / Double(knurlCount)) * (.pi * 2.0)
                let aHalf = (.pi / Double(knurlCount)) * 0.45
                let dir = (cos(aCenter - lightAngle) + 1.0) * 0.5 // 0 shadow .. 1 lit

                // Lit ridge facet
                let aLit = aCenter - aHalf * 0.45
                var litLine = Path()
                litLine.move(to: CGPoint(x: center.x + CGFloat(cos(aLit)) * ridgeValleyR, y: center.y + CGFloat(sin(aLit)) * ridgeValleyR))
                litLine.addLine(to: CGPoint(x: center.x + CGFloat(cos(aLit)) * (ridgeTipR - 0.15 * scale), y: center.y + CGFloat(sin(aLit)) * (ridgeTipR - 0.15 * scale)))
                let litVal = (124.0 + 128.0 * dir) / 255.0
                ctx.stroke(litLine, with: .color(Color(red: litVal, green: litVal, blue: min(1.0, litVal * 1.01))), lineWidth: 1.15 * scale)

                // Dark shadow valley flank
                let aDark = aCenter + aHalf
                var darkLine = Path()
                darkLine.move(to: CGPoint(x: center.x + CGFloat(cos(aDark)) * ridgeValleyR, y: center.y + CGFloat(sin(aDark)) * ridgeValleyR))
                darkLine.addLine(to: CGPoint(x: center.x + CGFloat(cos(aDark)) * (ridgeTipR - 0.85 * scale), y: center.y + CGFloat(sin(aDark)) * (ridgeTipR - 0.85 * scale)))
                let darkVal = (24.0 + 44.0 * dir) / 255.0
                ctx.stroke(darkLine, with: .color(Color(red: darkVal, green: darkVal, blue: darkVal * 1.04)), lineWidth: 0.95 * scale)
            }

            // 2. Sculpted Sloped Lathe-Brushed Silver Collar (seamless transition from knurled rim -> recessed inner socket).
            // Matches Image 1 & Panel 03: sleek, dimensional beveled silver collar (NOT a giant flat CD disc!).
            let collarOuterR = ridgeValleyR + 0.3 * scale
            let collarRect = CGRect(x: center.x - collarOuterR, y: center.y - collarOuterR, width: collarOuterR * 2, height: collarOuterR * 2)

            // 8-stop circular anisotropic lathe-brushed sweep gradient.
            ctx.fill(
                Path(ellipseIn: collarRect),
                with: .conicGradient(
                    Gradient(stops: QuickSnapMetalPalette.latheSilverStops),
                    center: center,
                    angle: .degrees(-40)
                )
            )
            // 3D directional ambient shading across the silver collar (bright upper-left shoulder, rich lower-right roll-off).
            ctx.fill(
                Path(ellipseIn: collarRect),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: .white.opacity(0.28), location: 0.0),
                        .init(color: .clear, location: 0.42),
                        .init(color: .black.opacity(0.36), location: 1.0)
                    ]),
                    startPoint: CGPoint(x: collarRect.minX, y: collarRect.minY),
                    endPoint: CGPoint(x: collarRect.maxX, y: collarRect.maxY)
                )
            )
            // Sloped inner bevel depression toward the center cap/plunger socket.
            ctx.fill(
                Path(ellipseIn: collarRect),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: .black.opacity(0.46), location: 0.62),
                        .init(color: .black.opacity(0.10), location: 0.78),
                        .init(color: .white.opacity(0.18), location: 0.91),
                        .init(color: .black.opacity(0.28), location: 1.00)
                    ]),
                    center: center,
                    startRadius: 0,
                    endRadius: collarOuterR
                )
            )
            // Ultra-fine concentric lathe turning micro-grooves on the silver collar.
            for step in 0..<11 {
                let gr = collarOuterR * (0.68 + CGFloat(step) * 0.029)
                let grect = CGRect(x: center.x - gr, y: center.y - gr, width: gr * 2, height: gr * 2)
                ctx.stroke(Path(ellipseIn: grect), with: .color(.black.opacity(step % 2 == 0 ? 0.065 : 0.03)), lineWidth: 0.35)
            }
            // Crisp specular shoulder edge separating knurling from brushed collar.
            ctx.stroke(
                Path(ellipseIn: collarRect.insetBy(dx: 0.5, dy: 0.5)),
                with: .linearGradient(
                    Gradient(colors: [.white.opacity(0.75), .clear, .black.opacity(0.42)]),
                    startPoint: CGPoint(x: collarRect.minX, y: collarRect.minY),
                    endPoint: CGPoint(x: collarRect.maxX, y: collarRect.maxY)
                ),
                lineWidth: 1.0 * scale
            )

            if capOn {
                // STATE A: Installed Sculptural 55pt Concave Dark-Crimson Anodized Cap (~57% of shutter diameter, matching Image 1 & Panel 03 Left!).
                let capOuterR = outerR * 0.58
                let socketR = capOuterR + 3.2 * scale

                // Deep recessed socket well casting real ambient occlusion shadow around the crimson cap.
                let socketRect = CGRect(x: center.x - socketR, y: center.y - socketR, width: socketR * 2, height: socketR * 2)
                ctx.fill(
                    Path(ellipseIn: socketRect),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 14.0 / 255, green: 5.0 / 255, blue: 6.0 / 255), location: 0.78),
                            .init(color: Color(red: 44.0 / 255, green: 14.0 / 255, blue: 16.0 / 255), location: 0.92),
                            .init(color: Color(red: 18.0 / 255, green: 19.0 / 255, blue: 22.0 / 255), location: 1.00)
                        ]),
                        center: center,
                        startRadius: capOuterR * 0.92,
                        endRadius: socketR
                    )
                )
                // Crisp outer socket bevel catchlight (bottom-right rim catches top-left light inside the recessed silver lip!).
                ctx.stroke(
                    Path(ellipseIn: socketRect.insetBy(dx: 0.4, dy: 0.4)),
                    with: .linearGradient(
                        Gradient(colors: [.black.opacity(0.75), .clear, .white.opacity(0.48)]),
                        startPoint: CGPoint(x: socketRect.minX, y: socketRect.minY),
                        endPoint: CGPoint(x: socketRect.maxX, y: socketRect.maxY)
                    ),
                    lineWidth: 1.0 * scale
                )

                // 120-tooth subtle anodized crimson micro-knurled outer skirt.
                let capTeeth = 120
                for i in 0..<capTeeth {
                    let a = (Double(i) / Double(capTeeth)) * (.pi * 2.0) + twistRad
                    let dir = (cos(a - lightAngle) + 1.0) * 0.5
                    let b = (i % 2 == 0) ? (0.42 + 0.48 * dir) : (0.12 + 0.18 * dir)
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + CGFloat(cos(a)) * (capOuterR - 1.5 * scale), y: center.y + CGFloat(sin(a)) * (capOuterR - 1.5 * scale)))
                    tick.addLine(to: CGPoint(x: center.x + CGFloat(cos(a)) * (capOuterR + 0.6 * scale), y: center.y + CGFloat(sin(a)) * (capOuterR + 0.6 * scale)))
                    ctx.stroke(
                        tick,
                        with: .color(Color(red: (74.0 + 138.0 * b) / 255.0, green: (8.0 + 24.0 * b) / 255.0, blue: (12.0 + 28.0 * b) / 255.0)),
                        lineWidth: 0.48 * scale
                    )
                }

                // 3D Raised Anodized Outer Rim Bezel of the Crimson Cap (convex lip catching bright warm-red light top-left!).
                let lipRect = CGRect(x: center.x - capOuterR, y: center.y - capOuterR, width: capOuterR * 2, height: capOuterR * 2)
                ctx.fill(
                    Path(ellipseIn: lipRect),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 232.0 / 255, green: 68.0 / 255, blue: 74.0 / 255), location: 0.00), // bright anodized lip highlight
                            .init(color: Color(red: 174.0 / 255, green: 26.0 / 255, blue: 32.0 / 255), location: 0.45),
                            .init(color: Color(red: 76.0 / 255, green: 8.0 / 255, blue: 12.0 / 255), location: 1.00)    // dark shadowed lower lip
                        ]),
                        startPoint: CGPoint(x: lipRect.minX, y: lipRect.minY),
                        endPoint: CGPoint(x: lipRect.maxX, y: lipRect.maxY)
                    )
                )

                // DEEP CONCAVE INVERTED BOWL DISH!
                // Top-left inner bowl wall DARK (#3E0508 -> #680B10); lower-right 4:45 inner concavity BRIGHT velvety crimson (#E44242)!
                let dishR = capOuterR - 2.2 * scale
                let dishRect = CGRect(x: center.x - dishR, y: center.y - dishR, width: dishR * 2, height: dishR * 2)
                let dishPath = Path(ellipseIn: dishRect)
                let phaseSin = CGFloat(sin(twistRad * 0.5))

                ctx.fill(
                    dishPath,
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 232.0 / 255, green: 68.0 / 255, blue: 66.0 / 255), location: 0.00), // luminous lower-right concavity bounce
                            .init(color: Color(red: 192.0 / 255, green: 34.0 / 255, blue: 38.0 / 255), location: 0.36), // #C02226 satin anodized crimson
                            .init(color: Color(red: 122.0 / 255, green: 14.0 / 255, blue: 18.0 / 255), location: 0.72), // shadowed upper-left curve
                            .init(color: Color(red: 64.0 / 255, green: 6.0 / 255, blue: 9.0 / 255), location: 1.00)    // #400609 deep top-left inner wall
                        ]),
                        center: CGPoint(
                            x: center.x + dishR * 0.44 - phaseSin * 4 * scale,
                            y: center.y + dishR * 0.46
                        ),
                        startRadius: 1,
                        endRadius: dishR * 1.62
                    )
                )

                // Clip inside dish: upper-left concave bowl cast shadow + fine concentric lathe micro-rings + rotational shimmer.
                var dishCtx = ctx
                dishCtx.clip(to: dishPath)
                // Strong directional concave bowl darkness across top-left inner wall (locks 3D concavity instantly!).
                dishCtx.fill(
                    dishPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .black.opacity(0.62), location: 0.00),
                            .init(color: .black.opacity(0.24), location: 0.34),
                            .init(color: .clear, location: 0.62),
                            .init(color: Color(red: 1.0, green: 0.52, blue: 0.48).opacity(0.18), location: 1.00)
                        ]),
                        startPoint: CGPoint(x: dishRect.minX, y: dishRect.minY),
                        endPoint: CGPoint(x: dishRect.maxX, y: dishRect.maxY)
                    )
                )
                dishCtx.fill(
                    dishPath,
                    with: .conicGradient(
                        Gradient(colors: [
                            .white.opacity(0.05),
                            .black.opacity(0.12),
                            .white.opacity(0.08),
                            .black.opacity(0.09),
                            .white.opacity(0.05)
                        ]),
                        center: center,
                        angle: .radians(twistRad - 0.55)
                    )
                )
                for ringIdx in 1...14 {
                    let rr = dishR * (CGFloat(ringIdx) / 14.5)
                    let rRect = CGRect(x: center.x - rr, y: center.y - rr, width: rr * 2, height: rr * 2)
                    dishCtx.stroke(
                        Path(ellipseIn: rRect),
                        with: .color(ringIdx % 2 == 0 ? .white.opacity(0.035) : .black.opacity(0.055)),
                        lineWidth: 0.4
                    )
                }
                // Cast shadow under the upper-left raised crimson rim onto the concave dish floor.
                dishCtx.stroke(
                    Path(ellipseIn: dishRect.insetBy(dx: 0.8, dy: 0.8)),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .black.opacity(0.68), location: 0.0),
                            .init(color: .clear, location: 0.50),
                            .init(color: Color(red: 1.0, green: 0.65, blue: 0.62).opacity(0.28), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: dishRect.minX, y: dishRect.minY),
                        endPoint: CGPoint(x: dishRect.maxX, y: dishRect.maxY)
                    ),
                    lineWidth: 3.0 * scale
                )
                // Razor-thin anodized outer lip gleam (0.75pt).
                ctx.stroke(
                    Path(ellipseIn: lipRect.insetBy(dx: 0.4, dy: 0.4)),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 250.0 / 255, green: 148.0 / 255, blue: 152.0 / 255).opacity(0.75),
                            .clear,
                            Color(red: 58.0 / 255, green: 5.0 / 255, blue: 8.0 / 255).opacity(0.70)
                        ]),
                        startPoint: CGPoint(x: lipRect.minX, y: lipRect.minY),
                        endPoint: CGPoint(x: lipRect.maxX, y: lipRect.maxY)
                    ),
                    lineWidth: 0.75
                )
            } else {
                // STATE B: Bare Domed Satin-Silver Plunger + 4-Layer Concentric M3 Cable-Release Bore (matches Panel 03 Right!).
                let plungerR = outerR * 0.635
                let gapR = plungerR + 2.1 * scale

                // Deep mechanical clearance trench around bare satin plunger.
                let gapRect = CGRect(x: center.x - gapR, y: center.y - gapR, width: gapR * 2, height: gapR * 2)
                ctx.fill(Path(ellipseIn: gapRect), with: .color(Color(red: 14.0 / 255, green: 15.0 / 255, blue: 17.0 / 255)))
                ctx.stroke(
                    Path(ellipseIn: gapRect.insetBy(dx: 0.4, dy: 0.4)),
                    with: .linearGradient(
                        Gradient(colors: [.black.opacity(0.88), .white.opacity(0.42)]),
                        startPoint: CGPoint(x: gapRect.minX, y: gapRect.minY),
                        endPoint: CGPoint(x: gapRect.maxX, y: gapRect.maxY)
                    ),
                    lineWidth: 0.9 * scale
                )

                // Layer 1: Soft domed satin-silver plunger with off-center (0.36, 0.30) radial highlight & fine satin lathe grain.
                let plungerRect = CGRect(x: center.x - plungerR, y: center.y - plungerR, width: plungerR * 2, height: plungerR * 2)
                ctx.fill(
                    Path(ellipseIn: plungerRect),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 244.0 / 255, green: 245.0 / 255, blue: 247.0 / 255), location: 0.00), // #F4F5F7
                            .init(color: Color(red: 206.0 / 255, green: 209.0 / 255, blue: 214.0 / 255), location: 0.44),
                            .init(color: Color(red: 168.0 / 255, green: 172.0 / 255, blue: 178.0 / 255), location: 0.76),
                            .init(color: Color(red: 108.0 / 255, green: 112.0 / 255, blue: 118.0 / 255), location: 1.00)
                        ]),
                        center: CGPoint(x: plungerRect.minX + plungerRect.width * 0.36, y: plungerRect.minY + plungerRect.height * 0.30),
                        startRadius: 1,
                        endRadius: plungerR * 1.38
                    )
                )
                for ringIdx in 4...13 {
                    let rr = plungerR * (CGFloat(ringIdx) / 14.0)
                    let rRect = CGRect(x: center.x - rr, y: center.y - rr, width: rr * 2, height: rr * 2)
                    ctx.stroke(Path(ellipseIn: rRect), with: .color(.black.opacity(ringIdx % 2 == 0 ? 0.045 : 0.02)), lineWidth: 0.35)
                }
                ctx.stroke(
                    Path(ellipseIn: plungerRect.insetBy(dx: 0.5, dy: 0.5)),
                    with: .linearGradient(
                        Gradient(colors: [.white.opacity(0.80), .clear, .black.opacity(0.42)]),
                        startPoint: CGPoint(x: plungerRect.minX, y: plungerRect.minY),
                        endPoint: CGPoint(x: plungerRect.maxX, y: plungerRect.maxY)
                    ),
                    lineWidth: 0.9 * scale
                )

                // Layer 2: Wide 45° tapered chamfer funnel (~24pt at 98pt shutter; top dark #22262C -> bottom bright #DFE4EC).
                let funnelR = 12.2 * scale
                let funnelRect = CGRect(x: center.x - funnelR, y: center.y - funnelR, width: funnelR * 2, height: funnelR * 2)
                ctx.fill(
                    Path(ellipseIn: funnelRect),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 28.0 / 255, green: 30.0 / 255, blue: 34.0 / 255), location: 0.0),
                            .init(color: Color(red: 112.0 / 255, green: 115.0 / 255, blue: 120.0 / 255), location: 0.48),
                            .init(color: Color(red: 232.0 / 255, green: 235.0 / 255, blue: 240.0 / 255), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: funnelRect.minX, y: funnelRect.minY),
                        endPoint: CGPoint(x: funnelRect.maxX, y: funnelRect.maxY)
                    )
                )

                // Layer 3: Deep black M3 bore cavity (~15.6pt #07080A).
                let boreR = 7.8 * scale
                let boreRect = CGRect(x: center.x - boreR, y: center.y - boreR, width: boreR * 2, height: boreR * 2)
                let borePath = Path(ellipseIn: boreRect)
                ctx.fill(borePath, with: .color(Color(red: 7.0 / 255, green: 7.0 / 255, blue: 8.0 / 255)))

                // Layer 4: Clipped inside bore — 5 staggered concentric helical M3 machined steel thread ridges catching 5-o'clock bounce.
                var boreCtx = ctx
                boreCtx.clip(to: borePath)
                let threadColor = Color(red: 178.0 / 255, green: 182.0 / 255, blue: 188.0 / 255)
                for tIndex in 0..<5 {
                    let frac = CGFloat(tIndex)
                    let tr = boreR * (0.92 - frac * 0.145)
                    let cx = center.x + (frac - 1.5) * 0.36 * scale
                    let cy = center.y + (0.25 + frac * 0.36) * scale
                    var threadArc = Path()
                    threadArc.addArc(
                        center: CGPoint(x: cx, y: cy),
                        radius: tr,
                        startAngle: .degrees(8 + turns * 0.6 + Double(tIndex) * 10),
                        endAngle: .degrees(172 + turns * 0.6 + Double(tIndex) * 10),
                        clockwise: false
                    )
                    boreCtx.stroke(
                        threadArc,
                        with: .color(threadColor.opacity(0.88 - Double(tIndex) * 0.14)),
                        style: StrokeStyle(lineWidth: 0.78 * scale, lineCap: .round)
                    )
                }

                // Subtle gunmetal/warm-brass mechanical striker floor pin at bore center.
                let pinR = 1.6 * scale
                let pinRect = CGRect(x: center.x - pinR, y: center.y - pinR, width: pinR * 2, height: pinR * 2)
                boreCtx.fill(
                    Path(ellipseIn: pinRect),
                    with: .radialGradient(
                        Gradient(colors: [
                            Color(red: 132.0 / 255, green: 122.0 / 255, blue: 106.0 / 255),
                            Color(red: 66.0 / 255, green: 62.0 / 255, blue: 56.0 / 255),
                            Color(red: 20.0 / 255, green: 20.0 / 255, blue: 22.0 / 255)
                        ]),
                        center: CGPoint(x: pinRect.midX - 0.3, y: pinRect.midY - 0.3),
                        startRadius: 0.1,
                        endRadius: pinR * 1.15
                    )
                )
            }
        }
        .frame(width: diameter, height: diameter)
        // Heavy directional 3D contact shadow onto anodized chassis (matches Image 1 & Panel 03).
        .shadow(color: .black.opacity(0.76), radius: 13, x: 2, y: 11)
        .shadow(color: .black.opacity(0.92), radius: 2.5, x: 0.5, y: 2.5)
        .scaleEffect(shutterTouched && !shutter.screw && !reduceMotion ? 0.975 : 1)
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($shutterTouched) { _, state, _ in state = true }
                .onChanged { value in
                    let result = shutter.update(translation: value.translation)
                    if shutter.screw {
                        turns = min(Double(shutter.travel) * 4.7, 200) * (store.state.shutterCapInstalled ? -1 : 1)
                    }
                    react(ticks: result.ticks, toggle: result.toggleCap)
                }
                .onEnded { value in
                    let result = shutter.release(translation: value.translation)
                    react(ticks: result.ticks, toggle: result.toggleCap)
                    if result.fire, canFire { onShutter() }
                    shutter = QuickSnapShutterGesture()
                    turns = 0
                }
        )
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(l10n.tr("快门"))
        .accessibilityAction { if canFire { onShutter() } }
        .accessibilityAction(named: Text(l10n.tr(capOn ? "卸下红帽" : "装上红帽"))) {
            react(ticks: 0, toggle: true)
        }
    }

    private func react(ticks: Int, toggle: Bool) {
        if ticks > 0 {
            for _ in 0..<min(ticks, 5) { HapticEngine.shared.dialTick() }
            SoundEngine.shared.playDetentTick()
        }
        if toggle {
            store.mutate { $0.shutterCapInstalled.toggle() }
            if store.state.shutterCapInstalled {
                HapticEngine.shared.filmLoadConfirm()
            } else {
                HapticEngine.shared.switchSnap()
            }
            SoundEngine.shared.playSwitchSnap()
        }
    }

    // MARK: - Panel 04: Sculptural 3D Plateless Dark-Milled 5-Detent Groove + Glossy Black Steel Bearings + Straddling Silver Bead

    private var lensRail: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let step = w / 5
            let labelRowHeight: CGFloat = 21.0
            let grooveHeight: CGFloat = 15.5 // Deep sculpted CNC pocket housing 10pt glossy black steel bearings (matches Image 1 & Panel 04!)
            let beadDiameter: CGFloat = 19.0 // Straddles slightly above & below the dark-milled groove edge
            let grooveTopY: CGFloat = labelRowHeight + 9.0
            let grooveCenterY: CGFloat = grooveTopY + grooveHeight * 0.5
            let grooveRect = CGRect(x: 3, y: grooveTopY, width: max(24, w - 6), height: grooveHeight)
            let grooveCorner = grooveHeight * 0.5

            ZStack(alignment: .topLeading) {
                // Sculptural dark-milled trough + 5 glossy black-chrome steel bearing balls (zero backing plate, zero red dots!).
                Canvas { ctx, _ in
                    let groovePath = Path(roundedRect: grooveRect, cornerRadius: grooveCorner)

                    // Crisp luminous lower machined lip catchlight along bottom rim (matches Panel 04!).
                    ctx.stroke(
                        Path(roundedRect: grooveRect.insetBy(dx: -0.5, dy: -0.5), cornerRadius: grooveCorner + 0.5),
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: .black.opacity(0.92), location: 0.0),
                                .init(color: .clear, location: 0.45),
                                .init(color: .white.opacity(0.28), location: 1.0)
                            ]),
                            startPoint: CGPoint(x: grooveRect.midX, y: grooveRect.minY),
                            endPoint: CGPoint(x: grooveRect.midX, y: grooveRect.maxY)
                        ),
                        lineWidth: 1.15
                    )

                    // Deep recessed CNC pocket fill (#060708).
                    ctx.fill(groovePath, with: .color(Color(red: 6.0 / 255, green: 6.0 / 255, blue: 7.0 / 255)))

                    var pocket = ctx
                    pocket.clip(to: groovePath)

                    // Strong top-wall downward cast shadow inside the milled trough + subtle bottom cavity bounce.
                    pocket.fill(
                        groovePath,
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: .black.opacity(0.96), location: 0.00),
                                .init(color: .black.opacity(0.68), location: 0.34),
                                .init(color: Color(red: 22.0 / 255, green: 23.0 / 255, blue: 25.0 / 255).opacity(0.55), location: 0.78),
                                .init(color: Color(red: 52.0 / 255, green: 54.0 / 255, blue: 58.0 / 255).opacity(0.50), location: 1.00)
                            ]),
                            startPoint: CGPoint(x: grooveRect.midX, y: grooveRect.minY),
                            endPoint: CGPoint(x: grooveRect.midX, y: grooveRect.maxY)
                        )
                    )

                    // 5 glossy 3D black-chrome steel bearing balls seated in recessed detent sockets (zero red dots!).
                    let ballR: CGFloat = 5.0
                    for i in 0..<5 {
                        let cx = (CGFloat(i) + 0.5) * step
                        let socketR = ballR + 1.3
                        pocket.fill(
                            Path(ellipseIn: CGRect(x: cx - socketR, y: grooveCenterY - socketR + 0.5, width: socketR * 2, height: socketR * 2)),
                            with: .color(.black.opacity(0.94))
                        )
                        let ballRect = CGRect(x: cx - ballR, y: grooveCenterY - ballR, width: ballR * 2, height: ballR * 2)
                        pocket.fill(
                            Path(ellipseIn: ballRect),
                            with: .radialGradient(
                                Gradient(stops: [
                                    .init(color: Color(red: 132.0 / 255, green: 136.0 / 255, blue: 142.0 / 255), location: 0.00),
                                    .init(color: Color(red: 42.0 / 255, green: 44.0 / 255, blue: 48.0 / 255), location: 0.36),
                                    .init(color: Color(red: 8.0 / 255, green: 9.0 / 255, blue: 10.0 / 255), location: 0.78),
                                    .init(color: Color(red: 48.0 / 255, green: 50.0 / 255, blue: 54.0 / 255), location: 1.00)
                                ]),
                                center: CGPoint(x: cx - ballR * 0.34, y: grooveCenterY - ballR * 0.34),
                                startRadius: 0.2,
                                endRadius: ballR * 1.25
                            )
                        )
                        // Razor-crisp chrome dome specular pinpoint (upper-left) matching Panel 04!
                        let glintRect = CGRect(x: cx - ballR * 0.50, y: grooveCenterY - ballR * 0.52, width: 2.5, height: 2.0)
                        pocket.fill(Path(ellipseIn: glintRect), with: .color(.white.opacity(0.78)))
                    }
                }
                .allowsHitTesting(false)

                // Engraved label row: [hand-drawn 1.4pt geometric bust] | 24 · 28 · 35 · 50
                HStack(spacing: 0) {
                    ForEach(0..<5) { i in
                        let isActive = selected.detent == i
                        let labelColor = isActive ? QuickSnapMetalPalette.opticWhite : QuickSnapMetalPalette.mutedScale
                        Button { onSetDetent(i) } label: {
                            VStack(spacing: 0) {
                                Group {
                                    if i == 0 {
                                        selfieBustGlyph(color: labelColor)
                                            .frame(width: 17, height: 14)
                                    } else {
                                        Text(verbatim: String(QuickSnapFocalSelection.rearStops[i - 1]))
                                            .font(.system(size: 17.0, weight: isActive ? .regular : .light, design: .rounded).monospacedDigit())
                                            .foregroundStyle(labelColor)
                                            .shadow(color: .black.opacity(0.9), radius: 0.4, y: -0.6)
                                    }
                                }
                                .frame(height: labelRowHeight)
                                Spacer(minLength: 0)
                            }
                            .frame(width: step, height: 60)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(i == 0 ? l10n.tr("前置自拍") : "\(QuickSnapFocalSelection.rearStops[i - 1]) mm")
                        .accessibilityAddTraits(isActive ? .isSelected : [])
                    }
                }

                // Vertical `|` separator + engraved `·` dots between 24 · 28 · 35 · 50.
                Canvas { ctx, _ in
                    var vbar = Path()
                    vbar.move(to: CGPoint(x: step, y: 2.5))
                    vbar.addLine(to: CGPoint(x: step, y: labelRowHeight - 2.5))
                    ctx.stroke(
                        vbar,
                        with: .color(QuickSnapMetalPalette.mutedScale.opacity(0.62)),
                        style: StrokeStyle(lineWidth: 1.15, lineCap: .round)
                    )
                    for idx in 2...4 {
                        let dotX = CGFloat(idx) * step
                        let dotRect = CGRect(x: dotX - 1.0, y: labelRowHeight * 0.5 - 1.0, width: 2.0, height: 2.0)
                        ctx.fill(Path(ellipseIn: dotRect), with: .color(QuickSnapMetalPalette.mutedScale.opacity(0.62)))
                    }
                }
                .allowsHitTesting(false)

                // Lathe-turned 16.5pt brushed stainless-steel sphere straddling above & below the dark-milled groove.
                latheSilverBead(diameter: beadDiameter)
                    .position(x: (CGFloat(selected.detent) + 0.5) * step, y: grooveCenterY)
                    .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.68), value: selected.detent)
                    .allowsHitTesting(false)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .local)
                    .onChanged { value in
                        onSetDetent(min(4, max(0, Int(value.location.x / max(step, 1)))))
                    }
            )
        }
    }

    /// Hand-drawn 1.35pt uniform-stroke round-cap geometric selfie bust outline (zero filled system SF symbols).
    private func selfieBustGlyph(color: Color) -> some View {
        Canvas { ctx, size in
            let stroke = StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round)
            let headR = size.height * 0.215
            let headCenter = CGPoint(x: size.width * 0.5, y: headR + 0.8)
            let headRect = CGRect(x: headCenter.x - headR, y: headCenter.y - headR, width: headR * 2, height: headR * 2)
            ctx.stroke(Path(ellipseIn: headRect), with: .color(color), style: stroke)

            var shoulders = Path()
            let shoulderY = size.height - 0.9
            let leftX = size.width * 0.12
            let rightX = size.width * 0.88
            shoulders.move(to: CGPoint(x: leftX, y: shoulderY))
            shoulders.addQuadCurve(
                to: CGPoint(x: size.width * 0.5, y: size.height * 0.56),
                control: CGPoint(x: leftX + 0.5, y: size.height * 0.58)
            )
            shoulders.addQuadCurve(
                to: CGPoint(x: rightX, y: shoulderY),
                control: CGPoint(x: rightX - 0.5, y: size.height * 0.58)
            )
            shoulders.closeSubpath()
            ctx.stroke(shoulders, with: .color(color), style: stroke)
        }
    }

    /// 16.5pt 3D lathe-turned brushed stainless-steel sphere with 8-stop circular sweep + dome specular + deep cast shadow.
    private func latheSilverBead(diameter: CGFloat) -> some View {
        Canvas { ctx, size in
            let rect = CGRect(origin: .zero, size: size)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let r = min(size.width, size.height) * 0.5

            ctx.fill(
                Path(ellipseIn: rect),
                with: .conicGradient(
                    Gradient(stops: QuickSnapMetalPalette.latheSilverStops),
                    center: center,
                    angle: .degrees(-38)
                )
            )
            // 3D spherical lighting envelope (bright top-left dome -> shadowed lower-right curvature).
            ctx.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: .white.opacity(0.55), location: 0.00),
                        .init(color: .white.opacity(0.12), location: 0.36),
                        .init(color: .clear, location: 0.58),
                        .init(color: .black.opacity(0.58), location: 1.00)
                    ]),
                    center: CGPoint(x: center.x - r * 0.32, y: center.y - r * 0.32),
                    startRadius: 0.5,
                    endRadius: r * 1.18
                )
            )
            // Concentric fine lathe turning rings on the bead.
            for idx in 1...4 {
                let rr = r * (CGFloat(idx) / 4.6)
                ctx.stroke(
                    Path(ellipseIn: CGRect(x: center.x - rr, y: center.y - rr, width: rr * 2, height: rr * 2)),
                    with: .color(.black.opacity(0.06)),
                    lineWidth: 0.35
                )
            }
            ctx.stroke(
                Path(ellipseIn: rect.insetBy(dx: 0.4, dy: 0.4)),
                with: .linearGradient(
                    Gradient(colors: [.white.opacity(0.75), .clear, .black.opacity(0.55)]),
                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                ),
                lineWidth: 0.7
            )
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: .black.opacity(0.88), radius: 4.0, x: 1, y: 3.0)
    }
}

@MainActor
final class QuickSnapShutterAudio {
    static let shared = QuickSnapShutterAudio()

    private let player: AVAudioPlayer?

    private init() {
        let url = Bundle.main.url(forResource: "shutter_release", withExtension: "wav", subdirectory: "Sounds")
            ?? Bundle.main.url(forResource: "shutter_release", withExtension: "wav")
        player = url.flatMap { try? AVAudioPlayer(contentsOf: $0) }
        player?.enableRate = true
        player?.prepareToPlay()
    }

    func play(capped: Bool, systemEnforcesShutterSound: Bool) {
        guard !systemEnforcesShutterSound, SoundEngine.shared.isSoundEnabled else { return }
        guard let player else { SoundEngine.shared.playShutter(); return }
        player.rate = capped ? 0.96 : 1.055
        player.volume = capped ? 0.79 : 0.95
        player.currentTime = 0
        player.play()
    }
}

struct QuickSnapHardwareShutter: UIViewRepresentable {
    var enabled: Bool
    var onRelease: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        guard #available(iOS 17.2, *) else { return view }
        let interaction = AVCaptureEventInteraction { [weak coordinator = context.coordinator] event in
            guard event.phase == .ended else { return }
            Task { @MainActor in
                guard let coordinator, coordinator.enabled else { return }
                coordinator.callback?()
            }
        }
        interaction.isEnabled = enabled
        view.addInteraction(interaction)
        context.coordinator.interaction = interaction
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.enabled = enabled
        context.coordinator.callback = onRelease
        if #available(iOS 17.2, *),
           let interaction = context.coordinator.interaction as? AVCaptureEventInteraction { interaction.isEnabled = enabled }
    }

    @MainActor
    final class Coordinator {
        var enabled = false
        var callback: (() -> Void)?
        var interaction: AnyObject?
    }
}
