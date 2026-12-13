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
        // Persist count, wear, lens, cap and review identity atomically.
        defaults.set(data, forKey: Self.stateKey)
        state = next
    }
}

// MARK: - Cached Micro-Matte Anodized Cold-Forged Chassis Grain

private enum QuickSnapChassisTexture {
    /// Deterministic low-frequency monochrome micro-matte anodized grain tile (128×128, cached once).
    static let tileImage: UIImage? = {
        let size = 128
        var pixels = [UInt8](repeating: 0, count: size * size)
        var seed: UInt64 = 0x4167_3437_1968_0047
        for i in 0..<(size * size) {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let raw = UInt8((seed >> 56) & 0xFF)
            // Soften contrast into fine anodized cold-forged micro-grain.
            pixels[i] = UInt8(110 + (Int(raw) * 36) / 255)
        }
        // 1-pass box blur on a 2x2 neighborhood to create low-frequency anodized matte sheen.
        var soft = pixels
        for y in 0..<size {
            let y1 = (y + 1) % size
            for x in 0..<size {
                let x1 = (x + 1) % size
                let sum = Int(pixels[y * size + x]) + Int(pixels[y * size + x1])
                    + Int(pixels[y1 * size + x]) + Int(pixels[y1 * size + x1])
                soft[y * size + x] = UInt8(sum >> 2)
            }
        }
        guard let provider = CGDataProvider(data: Data(soft) as CFData),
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
                shouldInterpolate: true,
                intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: cg)
    }()
}

// MARK: - Shared Lathe-Turned 8-Stop Anisotropic Silver Palette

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
    static let engravedSilver = Color(red: 212.0 / 255, green: 216.0 / 255, blue: 223.0 / 255) // #D4D8DF
    static let opticWhite = Color(red: 238.0 / 255, green: 240.0 / 255, blue: 244.0 / 255)    // #EEF0F4
    static let mutedScale = Color(red: 156.0 / 255, green: 162.0 / 255, blue: 174.0 / 255)    // #9CA2AE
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
            let contentWidth = max(120, min(g.size.width - sideMargin * 2, landscape ? g.size.height * 1.16 : 460))
            let shutterSize: CGFloat = landscape ? 66 : (g.size.width < 350 ? 74 : 78)
            let railWidth: CGFloat = min(contentWidth, g.size.width < 350 ? 216 : 224)
            let railHeight: CGFloat = 46
            let topOffset: CGFloat = landscape ? 4 : 12
            let shoulderRowHeight: CGFloat = 44
            let shoulderToFinder: CGFloat = landscape ? 4 : 14
            let bottomCleanMargin: CGFloat = landscape ? 10 : max(38, 42 - g.safeAreaInsets.bottom)

            // Reserve calm lower anodized metal deck (~34% height in portrait).
            let lowerDeckTarget = landscape
                ? shutterSize + railHeight + 14
                : max(shutterSize + railHeight + 70, g.size.height * 0.34)
            let maxFinderHeight = max(80, g.size.height - topOffset - shoulderRowHeight - shoulderToFinder - lowerDeckTarget - bottomCleanMargin)
            let targetFinderHeight = landscape ? maxFinderHeight : min(maxFinderHeight, g.size.height * 0.53)
            let finderWidth = landscape ? min(contentWidth, targetFinderHeight * 1.52) : contentWidth
            let finderHeight = landscape ? targetFinderHeight : min(targetFinderHeight, finderWidth * 1.06)

            let remainingLower = max(shutterSize + railHeight + 24, g.size.height - topOffset - shoulderRowHeight - shoulderToFinder - finderHeight - bottomCleanMargin)
            let finderToShutterGap = landscape ? 6 : max(24, min(46, (remainingLower - shutterSize - railHeight - 28) * 0.58))
            let shutterToRailGap = landscape ? 6 : max(26, min(32, remainingLower - finderToShutterGap - shutterSize - railHeight))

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

    // MARK: - 1968 Black-Paint Cold-Forged Matte Chassis

    private var chassisBackground: some View {
        ZStack {
            LinearGradient(
                stops: [
                    .init(color: Color(red: 22.0 / 255, green: 24.0 / 255, blue: 28.0 / 255), location: 0.0), // #16181C (11 o'clock sheen)
                    .init(color: Color(red: 17.0 / 255, green: 19.0 / 255, blue: 23.0 / 255), location: 0.45), // #111317
                    .init(color: Color(red: 14.0 / 255, green: 15.0 / 255, blue: 18.0 / 255), location: 1.0)  // #0E0F12
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let tile = QuickSnapChassisTexture.tileImage {
                Image(uiImage: tile)
                    .resizable(resizingMode: .tile)
                    .opacity(0.035)
                    .blendMode(.overlay)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - Top Symmetrical Shoulders (Left • Ag47 + Right 20pt Magnifier Counter)

    private var shoulders: some View {
        HStack(alignment: .center) {
            Button(action: onExit) {
                HStack(spacing: 6) {
                    enamelDot
                    Text(verbatim: "Ag47")
                        .font(.system(size: 16.5, weight: .medium, design: .default))
                        .tracking(0.3)
                        .foregroundStyle(QuickSnapMetalPalette.engravedSilver)
                        .shadow(color: .black.opacity(0.9), radius: 0.4, y: -0.7)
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
            // Milled recess well around the enamel dot.
            ctx.fill(Path(ellipseIn: rect), with: .color(.black.opacity(0.85)))
            let dotRect = rect.insetBy(dx: 0.6, dy: 0.6)
            ctx.fill(
                Path(ellipseIn: dotRect),
                with: .radialGradient(
                    Gradient(colors: [
                        Color(red: 224.0 / 255, green: 52.0 / 255, blue: 62.0 / 255),
                        QuickSnapMetalPalette.enamelRed,
                        Color(red: 120.0 / 255, green: 14.0 / 255, blue: 20.0 / 255)
                    ]),
                    center: CGPoint(x: dotRect.midX - 0.8, y: dotRect.midY - 0.8),
                    startRadius: 0.2,
                    endRadius: dotRect.width * 0.65
                )
            )
            ctx.stroke(
                Path(ellipseIn: rect.insetBy(dx: 0.3, dy: 0.3)),
                with: .linearGradient(
                    Gradient(colors: [.black.opacity(0.9), .white.opacity(0.14)]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                ),
                lineWidth: 0.6
            )
        }
        .frame(width: 5.5, height: 5.5)
    }

    // MARK: - Panel 02: Flush-Recessed 4-Layer Circular Magnifier Counter (20pt Visual)

    private var counterWell: some View {
        let count = store.state.unreviewedQuickSnapCount
        let isSilent = count == 0
        return ZStack {
            // Layer 1 & 2: Milled aperture chamfer + deep #08090B drum cavity + 4 top/bottom micro scale-wheel teeth.
            Canvas { ctx, size in
                let bounds = CGRect(origin: .zero, size: size)
                let center = CGPoint(x: bounds.midX, y: bounds.midY)
                let outerR = min(size.width, size.height) * 0.5

                // Layer 1: 1pt chassis milled inner chamfer (dark #050608 top, 12% cool-white bottom catchlight).
                ctx.fill(Path(ellipseIn: bounds), with: .color(Color(red: 5.0 / 255, green: 6.0 / 255, blue: 8.0 / 255)))
                ctx.stroke(
                    Path(ellipseIn: bounds.insetBy(dx: 0.5, dy: 0.5)),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 5.0 / 255, green: 6.0 / 255, blue: 8.0 / 255), location: 0.0),
                            .init(color: .black.opacity(0.6), location: 0.45),
                            .init(color: QuickSnapMetalPalette.opticWhite.opacity(0.12), location: 1.0)
                        ]),
                        startPoint: CGPoint(x: bounds.midX, y: bounds.minY),
                        endPoint: CGPoint(x: bounds.midX, y: bounds.maxY)
                    ),
                    lineWidth: 1.0
                )

                // Layer 2a: #08090B deep odometer cavity.
                let wellRect = bounds.insetBy(dx: 1.3, dy: 1.3)
                let wellPath = Path(ellipseIn: wellRect)
                ctx.fill(wellPath, with: .color(Color(red: 8.0 / 255, green: 9.0 / 255, blue: 11.0 / 255)))

                // Layer 2b: 4 micro scale-wheel teeth (1.5pt) at top and bottom of drum cavity.
                var cavity = ctx
                cavity.clip(to: wellPath)
                let tickOffsets: [CGFloat] = [-3.6, -1.2, 1.2, 3.6]
                var teeth = Path()
                for dx in tickOffsets {
                    let x = center.x + dx
                    teeth.move(to: CGPoint(x: x, y: wellRect.minY + 0.6))
                    teeth.addLine(to: CGPoint(x: x, y: wellRect.minY + 2.1))
                    teeth.move(to: CGPoint(x: x, y: wellRect.maxY - 0.6))
                    teeth.addLine(to: CGPoint(x: x, y: wellRect.maxY - 2.1))
                }
                cavity.stroke(
                    teeth,
                    with: .color(QuickSnapMetalPalette.opticWhite.opacity(0.28)),
                    style: StrokeStyle(lineWidth: 0.6, lineCap: .round)
                )

                // Subtle inner metallic aperture rim.
                ctx.stroke(
                    Path(ellipseIn: wellRect),
                    with: .color(Color(white: 0.22).opacity(0.65)),
                    lineWidth: 0.6
                )
            }

            // Layer 3: Monospaced engraved drum digits (00 = 38% silent dim silver-gray; 01–99 = #EEF0F4).
            Text(verbatim: String(format: "%02d", count))
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced).monospacedDigit())
                .foregroundStyle(isSilent ? QuickSnapMetalPalette.opticWhite.opacity(0.38) : QuickSnapMetalPalette.opticWhite)
                .contentTransition(.numericText(countsDown: false))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: count)

            // Layer 2c & Layer 4: Top/bottom 25% cylindrical curvature darkening + 35° top-left convex lens specular crescent.
            Canvas { ctx, size in
                let wellRect = CGRect(origin: .zero, size: size).insetBy(dx: 1.3, dy: 1.3)
                let wellPath = Path(ellipseIn: wellRect)
                var clipped = ctx
                clipped.clip(to: wellPath)

                // Cylindrical drum curvature darkening (top 25% & bottom 25%).
                clipped.fill(
                    wellPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: .black.opacity(0.72), location: 0.00),
                            .init(color: .black.opacity(0.18), location: 0.25),
                            .init(color: .clear, location: 0.35),
                            .init(color: .clear, location: 0.65),
                            .init(color: .black.opacity(0.18), location: 0.75),
                            .init(color: .black.opacity(0.72), location: 1.00)
                        ]),
                        startPoint: CGPoint(x: wellRect.midX, y: wellRect.minY),
                        endPoint: CGPoint(x: wellRect.midX, y: wellRect.maxY)
                    )
                )

                // Layer 4: Top-left 35° crescent convex magnifier glass highlight (14% white fading to transparent).
                var crescent = Path()
                crescent.addArc(
                    center: CGPoint(x: wellRect.midX, y: wellRect.midY),
                    radius: wellRect.width * 0.44,
                    startAngle: .degrees(198),
                    endAngle: .degrees(292),
                    clockwise: false
                )
                clipped.stroke(
                    crescent,
                    with: .linearGradient(
                        Gradient(colors: [.white.opacity(0.16), .white.opacity(0.05), .clear]),
                        startPoint: CGPoint(x: wellRect.minX, y: wellRect.minY),
                        endPoint: CGPoint(x: wellRect.maxX * 0.85, y: wellRect.midY)
                    ),
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                )
                let lensSpot = CGRect(
                    x: wellRect.minX + wellRect.width * 0.14,
                    y: wellRect.minY + wellRect.height * 0.10,
                    width: wellRect.width * 0.44,
                    height: wellRect.height * 0.26
                )
                clipped.fill(
                    Path(ellipseIn: lensSpot),
                    with: .linearGradient(
                        Gradient(colors: [.white.opacity(0.14), .clear]),
                        startPoint: CGPoint(x: lensSpot.minX, y: lensSpot.minY),
                        endPoint: CGPoint(x: lensSpot.maxX, y: lensSpot.maxY)
                    )
                )
            }
            .allowsHitTesting(false)
        }
        .frame(width: 21, height: 21)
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
                        .padding(.bottom, 22)
                }
                .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.72), radius: 14, y: 8)
        .shadow(color: .black.opacity(0.88), radius: 2.5, y: 1.5)
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .highPriorityGesture(TapGesture(count: 2).onEnded { onFlip() })
        .background(QuickSnapHardwareShutter(enabled: canFire, onRelease: onShutter).frame(width: 0, height: 0))
    }

    // MARK: - Panel 03: Dual-State CNC Knurled Shutter (Installed Concave Crimson Cap vs Bare M3 Plunger)

    private func shutterButton(diameter: CGFloat) -> some View {
        let capOn = store.state.shutterCapInstalled
        return Canvas { ctx, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerR = diameter * 0.5
            let scale = diameter / 78.0
            let toothDepth: CGFloat = 3.5 * scale
            let toothInnerR = outerR - toothDepth
            // Seamless machined silver step from knurled sleeve directly into brushed silver collar (no ugly black gap!).
            let innerCollarR = toothInnerR - 0.6 * scale
            let twistRad = turns * .pi / 180.0
            let lightAngle: Double = -2.0943951 // 11 o'clock top-left directional light

            // Base metallic sleeve body beneath outer knurled teeth (silver-gray metallic base, never jet-black).
            let barrelRect = CGRect(x: center.x - outerR, y: center.y - outerR, width: outerR * 2, height: outerR * 2)
            ctx.fill(
                Path(ellipseIn: barrelRect),
                with: .linearGradient(
                    Gradient(colors: [
                        Color(red: 158.0 / 255, green: 164.0 / 255, blue: 174.0 / 255),
                        Color(red: 88.0 / 255, green: 94.0 / 255, blue: 104.0 / 255),
                        Color(red: 46.0 / 255, green: 50.0 / 255, blue: 58.0 / 255)
                    ]),
                    startPoint: CGPoint(x: barrelRect.minX, y: barrelRect.minY),
                    endPoint: CGPoint(x: barrelRect.maxX, y: barrelRect.maxY)
                )
            )

            // Deadline 1: 168 straight radial knurled micro-teeth (3.5pt deep, 0.6pt wide) × 11 o'clock top-light mask.
            let toothCount = 168
            for i in 0..<toothCount {
                let angle = (Double(i) / Double(toothCount)) * (.pi * 2.0)
                let cosA = cos(angle)
                let sinA = sin(angle)
                let directional = (cos(angle - lightAngle) + 1.0) * 0.5 // 0 (shadow side) .. 1 (11 o'clock lit)
                let isPeak = (i % 2 == 0)
                // Silver-on-silver CNC knurling: lit peaks #F4F6FA, shadow valleys #3A3F48 (no zebra moiré!).
                let mix = isPeak ? (0.48 + 0.52 * directional) : (0.14 + 0.34 * directional)
                let rCol = (58.0 + (244.0 - 58.0) * mix) / 255.0
                let gCol = (63.0 + (246.0 - 63.0) * mix) / 255.0
                let bCol = (72.0 + (250.0 - 72.0) * mix) / 255.0
                var tooth = Path()
                tooth.move(to: CGPoint(x: center.x + CGFloat(cosA) * toothInnerR, y: center.y + CGFloat(sinA) * toothInnerR))
                tooth.addLine(to: CGPoint(x: center.x + CGFloat(cosA) * outerR, y: center.y + CGFloat(sinA) * outerR))
                ctx.stroke(
                    tooth,
                    with: .color(Color(red: rCol, green: gCol, blue: bCol)),
                    style: StrokeStyle(lineWidth: 0.62, lineCap: .butt)
                )
            }

            // Hairline machined chamfer between outer knurling and lathe-brushed inner collar.
            let shoulderRect = CGRect(x: center.x - toothInnerR, y: center.y - toothInnerR, width: toothInnerR * 2, height: toothInnerR * 2)
            ctx.stroke(Path(ellipseIn: shoulderRect), with: .color(.black.opacity(0.45)), lineWidth: 0.8)

            // Inner lathe-brushed silver collar: 8-stop circular anisotropic AngularGradient.
            let collarRect = CGRect(x: center.x - innerCollarR, y: center.y - innerCollarR, width: innerCollarR * 2, height: innerCollarR * 2)
            ctx.fill(
                Path(ellipseIn: collarRect),
                with: .conicGradient(
                    Gradient(stops: QuickSnapMetalPalette.latheSilverStops),
                    center: center,
                    angle: .degrees(-35)
                )
            )
            // Subtle concave recessed silver shoulder shading toward the inner cap well (matches Panel 03).
            ctx.fill(
                Path(ellipseIn: collarRect),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: .black.opacity(0.28), location: 0.46),
                        .init(color: .clear, location: 0.66),
                        .init(color: .white.opacity(0.14), location: 0.90),
                        .init(color: .black.opacity(0.18), location: 1.00)
                    ]),
                    center: center,
                    startRadius: 0,
                    endRadius: innerCollarR
                )
            )
            // Ultra-fine concentric lathe turning micro-grooves.
            for step in 0..<10 {
                let gr = innerCollarR * (0.58 + CGFloat(step) * 0.04)
                let grect = CGRect(x: center.x - gr, y: center.y - gr, width: gr * 2, height: gr * 2)
                ctx.stroke(Path(ellipseIn: grect), with: .color(.black.opacity(step % 2 == 0 ? 0.055 : 0.025)), lineWidth: 0.35)
            }
            // Top-light metallic bevel catchlight on inner collar rim.
            ctx.stroke(
                Path(ellipseIn: collarRect.insetBy(dx: 0.4, dy: 0.4)),
                with: .linearGradient(
                    Gradient(colors: [.white.opacity(0.55), .clear, .black.opacity(0.35)]),
                    startPoint: CGPoint(x: collarRect.minX, y: collarRect.minY),
                    endPoint: CGPoint(x: collarRect.maxX, y: collarRect.maxY)
                ),
                lineWidth: 0.85
            )

            if capOn {
                // STATE A: Installed Concave Anodized Dark-Crimson Soft-Release Cap (34pt visual diameter).
                let capOuterR = diameter * (34.5 / 78.0) * 0.5
                let moatR = capOuterR + 1.8 * scale
                let moatRect = CGRect(x: center.x - moatR, y: center.y - moatR, width: moatR * 2, height: moatR * 2)
                ctx.fill(Path(ellipseIn: moatRect), with: .color(Color(red: 28.0 / 255, green: 6.0 / 255, blue: 8.0 / 255)))
                ctx.stroke(Path(ellipseIn: moatRect), with: .color(.black.opacity(0.75)), lineWidth: 1.1)

                // 120-tooth micro-knurling along the outer crimson cap rim.
                let capTeeth = 120
                for i in 0..<capTeeth {
                    let a = (Double(i) / Double(capTeeth)) * (.pi * 2.0) + twistRad
                    let dir = (cos(a - lightAngle) + 1.0) * 0.5
                    let bright = (i % 2 == 0) ? (0.40 + 0.50 * dir) : (0.14 + 0.22 * dir)
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + CGFloat(cos(a)) * (capOuterR - 1.3), y: center.y + CGFloat(sin(a)) * (capOuterR - 1.3)))
                    tick.addLine(to: CGPoint(x: center.x + CGFloat(cos(a)) * (capOuterR + 0.5), y: center.y + CGFloat(sin(a)) * (capOuterR + 0.5)))
                    ctx.stroke(
                        tick,
                        with: .color(Color(red: (84.0 + 130.0 * bright) / 255.0, green: (10.0 + 24.0 * bright) / 255.0, blue: (14.0 + 28.0 * bright) / 255.0)),
                        lineWidth: 0.42
                    )
                }

                // Deadline 2: CONCAVE INVERTED BOWL LIGHTING!
                // Top-inner wall DARK (#680B10) under 11 o'clock top light; bottom-inner bowl floor BRIGHT diffuse reflection (#D12A32).
                let dishR = capOuterR - 0.9
                let dishRect = CGRect(x: center.x - dishR, y: center.y - dishR, width: dishR * 2, height: dishR * 2)
                let dishPath = Path(ellipseIn: dishRect)
                let phaseSin = CGFloat(sin(twistRad * 0.5))
                ctx.fill(
                    dishPath,
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 90.0 / 255, green: 8.0 / 255, blue: 12.0 / 255), location: 0.00),   // deep top bowl shadow
                            .init(color: Color(red: 130.0 / 255, green: 14.0 / 255, blue: 20.0 / 255), location: 0.28), // #680B10 -> #A81820
                            .init(color: Color(red: 174.0 / 255, green: 24.0 / 255, blue: 32.0 / 255), location: 0.62), // matte crimson core
                            .init(color: Color(red: 214.0 / 255, green: 46.0 / 255, blue: 54.0 / 255), location: 1.00)  // #D12A32 bright lower bowl floor
                        ]),
                        startPoint: CGPoint(x: dishRect.midX - dishR * 0.22 + phaseSin * 3, y: dishRect.minY),
                        endPoint: CGPoint(x: dishRect.midX + dishR * 0.22 - phaseSin * 3, y: dishRect.maxY)
                    )
                )

                // Soft concave dish lathe spin sheen + subtle radial depth inside the dish.
                var dishCtx = ctx
                dishCtx.clip(to: dishPath)
                dishCtx.fill(
                    dishPath,
                    with: .conicGradient(
                        Gradient(colors: [
                            .white.opacity(0.05),
                            .black.opacity(0.11),
                            .white.opacity(0.08),
                            .black.opacity(0.09),
                            .white.opacity(0.05)
                        ]),
                        center: center,
                        angle: .radians(twistRad - 0.6)
                    )
                )
                // Inner rim depth shadow on upper bowl wall + soft lower bounce.
                dishCtx.stroke(
                    Path(ellipseIn: dishRect.insetBy(dx: 1.0, dy: 1.0)),
                    with: .linearGradient(
                        Gradient(colors: [.black.opacity(0.55), .clear, .white.opacity(0.18)]),
                        startPoint: CGPoint(x: dishRect.midX, y: dishRect.minY),
                        endPoint: CGPoint(x: dishRect.midX, y: dishRect.maxY)
                    ),
                    lineWidth: 2.2
                )

                // 0.75pt metallic anodized outer rim chamfer highlight.
                ctx.stroke(
                    Path(ellipseIn: dishRect),
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 242.0 / 255, green: 124.0 / 255, blue: 128.0 / 255).opacity(0.75),
                            Color(red: 184.0 / 255, green: 29.0 / 255, blue: 36.0 / 255).opacity(0.32),
                            Color(red: 78.0 / 255, green: 8.0 / 255, blue: 12.0 / 255).opacity(0.75)
                        ]),
                        startPoint: CGPoint(x: dishRect.minX, y: dishRect.minY),
                        endPoint: CGPoint(x: dishRect.maxX, y: dishRect.maxY)
                    ),
                    lineWidth: 0.75
                )
            } else {
                // STATE B: Bare Domed Satin-Silver Plunger + 4-Layer Concentric M3 Cable-Release Thread Hole (Panel 03 Right).
                let plungerR = 19.5 * scale
                let gapR = plungerR + 1.6 * scale
                ctx.fill(
                    Path(ellipseIn: CGRect(x: center.x - gapR, y: center.y - gapR, width: gapR * 2, height: gapR * 2)),
                    with: .color(Color(red: 16.0 / 255, green: 18.0 / 255, blue: 22.0 / 255))
                )

                // Layer 1: Gently domed satin-silver plunger with off-center (0.38, 0.32) radial highlight.
                let plungerRect = CGRect(x: center.x - plungerR, y: center.y - plungerR, width: plungerR * 2, height: plungerR * 2)
                ctx.fill(
                    Path(ellipseIn: plungerRect),
                    with: .radialGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 242.0 / 255, green: 244.0 / 255, blue: 248.0 / 255), location: 0.00), // #F2F4F8
                            .init(color: Color(red: 180.0 / 255, green: 188.0 / 255, blue: 198.0 / 255), location: 0.58), // #B4BCC6
                            .init(color: Color(red: 118.0 / 255, green: 125.0 / 255, blue: 137.0 / 255), location: 1.00)  // #767D89
                        ]),
                        center: CGPoint(x: plungerRect.minX + plungerRect.width * 0.38, y: plungerRect.minY + plungerRect.height * 0.32),
                        startRadius: 1,
                        endRadius: plungerR * 1.28
                    )
                )
                ctx.stroke(
                    Path(ellipseIn: plungerRect.insetBy(dx: 0.4, dy: 0.4)),
                    with: .linearGradient(
                        Gradient(colors: [.white.opacity(0.65), .black.opacity(0.35)]),
                        startPoint: CGPoint(x: plungerRect.minX, y: plungerRect.minY),
                        endPoint: CGPoint(x: plungerRect.maxX, y: plungerRect.maxY)
                    ),
                    lineWidth: 0.7
                )

                // Layer 2: 15pt 45° tapered chamfer funnel (top arc dark #22262C, bottom arc bright #DFE4EC).
                let funnelR = (15.0 * 0.5) * scale
                let funnelRect = CGRect(x: center.x - funnelR, y: center.y - funnelR, width: funnelR * 2, height: funnelR * 2)
                ctx.fill(
                    Path(ellipseIn: funnelRect),
                    with: .linearGradient(
                        Gradient(stops: [
                            .init(color: Color(red: 34.0 / 255, green: 38.0 / 255, blue: 44.0 / 255), location: 0.0),   // #22262C dark upper funnel
                            .init(color: Color(red: 110.0 / 255, green: 118.0 / 255, blue: 128.0 / 255), location: 0.5),
                            .init(color: Color(red: 223.0 / 255, green: 228.0 / 255, blue: 236.0 / 255), location: 1.0) // #DFE4EC bright lower funnel
                        ]),
                        startPoint: CGPoint(x: funnelRect.midX, y: funnelRect.minY),
                        endPoint: CGPoint(x: funnelRect.midX, y: funnelRect.maxY)
                    )
                )

                // Layer 3: 11pt deep black bore cavity (#07080A).
                let boreR = (11.0 * 0.5) * scale
                let boreRect = CGRect(x: center.x - boreR, y: center.y - boreR, width: boreR * 2, height: boreR * 2)
                let borePath = Path(ellipseIn: boreRect)
                ctx.fill(borePath, with: .color(Color(red: 7.0 / 255, green: 8.0 / 255, blue: 10.0 / 255)))

                // Layer 4: Clipped inside bore — 3 staggered off-center crescent silver-gray helical M3 thread arcs (0.5pt #8E96A3)
                // + 2.5pt #6E5332 dark antique-brass striker pin glint at bore floor.
                var boreCtx = ctx
                boreCtx.clip(to: borePath)
                let threadColor = Color(red: 142.0 / 255, green: 150.0 / 255, blue: 163.0 / 255) // #8E96A3
                for tIndex in 0..<3 {
                    let frac = CGFloat(tIndex)
                    let tr = boreR * (0.86 - frac * 0.19)
                    let cx = center.x + (frac - 1.0) * 0.45 * scale
                    let cy = center.y + (0.35 + frac * 0.42) * scale
                    var threadArc = Path()
                    threadArc.addArc(
                        center: CGPoint(x: cx, y: cy),
                        radius: tr,
                        startAngle: .degrees(20 + turns * 0.6 + Double(tIndex) * 14),
                        endAngle: .degrees(168 + turns * 0.6 + Double(tIndex) * 14),
                        clockwise: false
                    )
                    boreCtx.stroke(
                        threadArc,
                        with: .color(threadColor.opacity(0.82 - Double(tIndex) * 0.16)),
                        style: StrokeStyle(lineWidth: 0.55, lineCap: .round)
                    )
                }

                // 2.5pt dark antique-brass striker pin glint (#6E5332) at bore bottom center.
                let pinR = (2.5 * 0.5) * scale
                let pinRect = CGRect(x: center.x - pinR, y: center.y - pinR, width: pinR * 2, height: pinR * 2)
                boreCtx.fill(
                    Path(ellipseIn: pinRect),
                    with: .radialGradient(
                        Gradient(colors: [
                            Color(red: 145.0 / 255, green: 114.0 / 255, blue: 72.0 / 255),
                            Color(red: 110.0 / 255, green: 83.0 / 255, blue: 50.0 / 255), // #6E5332
                            Color(red: 36.0 / 255, green: 26.0 / 255, blue: 16.0 / 255)
                        ]),
                        center: CGPoint(x: pinRect.midX - 0.3, y: pinRect.midY - 0.3),
                        startRadius: 0.1,
                        endRadius: pinR * 1.1
                    )
                )
            }
        }
        .frame(width: diameter, height: diameter)
        // Double deep contact drop shadow (0 10pt 22pt rgba(0,0,0,0.68) + 0 2pt 4pt rgba(0,0,0,0.85)).
        .shadow(color: .black.opacity(0.68), radius: 11, y: 10)
        .shadow(color: .black.opacity(0.85), radius: 2, y: 2)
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

    // MARK: - Panel 04: Plateless Dark-Milled 5-Detent Narrow Groove (7pt Groove + 14.5pt Straddling Silver Bead)

    private var lensRail: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let step = w / 5
            let grooveHeight: CGFloat = 7.0
            let beadDiameter: CGFloat = 14.5
            let labelRowHeight: CGFloat = 15.0
            let grooveTopY: CGFloat = labelRowHeight + 9.0 // Engraved text sits 9pt above groove top.
            let grooveCenterY: CGFloat = grooveTopY + grooveHeight * 0.5
            let grooveRect = CGRect(x: 4, y: grooveTopY, width: max(20, w - 8), height: grooveHeight)

            ZStack(alignment: .topLeading) {
                // Dark-milled narrow groove + 5 pure-black steel ball dimples (zero silver plate, zero red dots).
                Canvas { ctx, _ in
                    let groovePath = Path(roundedRect: grooveRect, cornerRadius: 3.5)

                    // Bottom outer edge 0.6pt 13% white machined lip catchlight.
                    var bottomLip = Path()
                    bottomLip.move(to: CGPoint(x: grooveRect.minX + 3.5, y: grooveRect.maxY + 0.45))
                    bottomLip.addLine(to: CGPoint(x: grooveRect.maxX - 3.5, y: grooveRect.maxY + 0.45))
                    ctx.stroke(
                        bottomLip,
                        with: .color(.white.opacity(0.13)),
                        style: StrokeStyle(lineWidth: 0.6, lineCap: .round)
                    )

                    // Base milled pocket fill (#060709).
                    ctx.fill(groovePath, with: .color(Color(red: 6.0 / 255, green: 7.0 / 255, blue: 9.0 / 255)))

                    // Strong upper-inner shadow (inset 0 2pt 3pt rgba(0,0,0,0.95)).
                    var pocket = ctx
                    pocket.clip(to: groovePath)
                    pocket.fill(
                        groovePath,
                        with: .linearGradient(
                            Gradient(stops: [
                                .init(color: .black.opacity(0.95), location: 0.00),
                                .init(color: .black.opacity(0.55), location: 0.42),
                                .init(color: .clear, location: 0.78),
                                .init(color: .white.opacity(0.06), location: 1.00)
                            ]),
                            startPoint: CGPoint(x: grooveRect.midX, y: grooveRect.minY),
                            endPoint: CGPoint(x: grooveRect.midX, y: grooveRect.maxY)
                        )
                    )

                    // 5 pure-black steel ball detent dimples (3.8pt #030405 + crisp top-left specular pinpoint).
                    for i in 0..<5 {
                        let cx = (CGFloat(i) + 0.5) * step
                        let dimpleR: CGFloat = 1.9
                        let dimpleRect = CGRect(x: cx - dimpleR, y: grooveCenterY - dimpleR, width: dimpleR * 2, height: dimpleR * 2)
                        pocket.fill(
                            Path(ellipseIn: dimpleRect),
                            with: .radialGradient(
                                Gradient(colors: [
                                    Color(red: 44.0 / 255, green: 48.0 / 255, blue: 54.0 / 255),
                                    Color(red: 12.0 / 255, green: 14.0 / 255, blue: 17.0 / 255),
                                    Color(red: 3.0 / 255, green: 4.0 / 255, blue: 5.0 / 255)
                                ]),
                                center: CGPoint(x: cx - 0.65, y: grooveCenterY - 0.65),
                                startRadius: 0.1,
                                endRadius: dimpleR * 1.15
                            )
                        )
                        // Crisp upper-left 1px glint on each steel detent ball.
                        let glintRect = CGRect(x: cx - 0.95, y: grooveCenterY - 0.95, width: 1.05, height: 1.05)
                        pocket.fill(Path(ellipseIn: glintRect), with: .color(.white.opacity(0.45)))
                    }
                }
                .allowsHitTesting(false)

                // Engraved label row: [hand-drawn 1.2pt geometric bust] | 24 · 28 · 35 · 50
                HStack(spacing: 0) {
                    ForEach(0..<5) { i in
                        let isActive = selected.detent == i
                        let labelColor = isActive ? QuickSnapMetalPalette.opticWhite : QuickSnapMetalPalette.mutedScale
                        Button { onSetDetent(i) } label: {
                            VStack(spacing: 0) {
                                Group {
                                    if i == 0 {
                                        selfieBustGlyph(color: labelColor)
                                            .frame(width: 14, height: 11)
                                    } else {
                                        Text(verbatim: String(QuickSnapFocalSelection.rearStops[i - 1]))
                                            .font(.system(size: 13, weight: isActive ? .regular : .light, design: .monospaced).monospacedDigit())
                                            .foregroundStyle(labelColor)
                                            .shadow(color: .black.opacity(0.85), radius: 0.3, y: -0.5)
                                    }
                                }
                                .frame(height: labelRowHeight)
                                Spacer(minLength: 0)
                            }
                            .frame(width: step, height: 46)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(i == 0 ? l10n.tr("前置自拍") : "\(QuickSnapFocalSelection.rearStops[i - 1]) mm")
                        .accessibilityAddTraits(isActive ? .isSelected : [])
                    }
                }

                // Vertical `|` separator between selfie & 24 + subtle engraved `·` dots between 24 · 28 · 35 · 50.
                Canvas { ctx, _ in
                    let sepYTop: CGFloat = 2.0
                    let sepYBot: CGFloat = 13.0
                    var vbar = Path()
                    vbar.move(to: CGPoint(x: step, y: sepYTop))
                    vbar.addLine(to: CGPoint(x: step, y: sepYBot))
                    ctx.stroke(
                        vbar,
                        with: .color(QuickSnapMetalPalette.mutedScale.opacity(0.55)),
                        style: StrokeStyle(lineWidth: 1.0, lineCap: .round)
                    )
                    for idx in 2...4 {
                        let dotX = CGFloat(idx) * step
                        let dotRect = CGRect(x: dotX - 0.85, y: labelRowHeight * 0.5 - 0.85, width: 1.7, height: 1.7)
                        ctx.fill(Path(ellipseIn: dotRect), with: .color(QuickSnapMetalPalette.mutedScale.opacity(0.55)))
                    }
                }
                .allowsHitTesting(false)

                // Lathe-turned 14.5pt silver bead straddling above & below the 7pt narrow groove.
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

    /// Hand-drawn 1.2pt uniform-stroke round-cap geometric selfie bust outline (zero filled system SF symbols).
    private func selfieBustGlyph(color: Color) -> some View {
        Canvas { ctx, size in
            let stroke = StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round)
            let headR = size.height * 0.215
            let headCenter = CGPoint(x: size.width * 0.5, y: headR + 0.7)
            let headRect = CGRect(x: headCenter.x - headR, y: headCenter.y - headR, width: headR * 2, height: headR * 2)
            ctx.stroke(Path(ellipseIn: headRect), with: .color(color), style: stroke)

            var shoulders = Path()
            let shoulderY = size.height - 0.8
            let leftX = size.width * 0.14
            let rightX = size.width * 0.86
            shoulders.move(to: CGPoint(x: leftX, y: shoulderY))
            shoulders.addQuadCurve(
                to: CGPoint(x: size.width * 0.5, y: size.height * 0.58),
                control: CGPoint(x: leftX + 0.4, y: size.height * 0.60)
            )
            shoulders.addQuadCurve(
                to: CGPoint(x: rightX, y: shoulderY),
                control: CGPoint(x: rightX - 0.4, y: size.height * 0.60)
            )
            shoulders.closeSubpath()
            ctx.stroke(shoulders, with: .color(color), style: stroke)
        }
    }

    /// 14.5pt lathe-turned silver bead with 8-stop circular anisotropic brushed sweep + deep contact shadow.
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
                    angle: .degrees(-35)
                )
            )
            // Subtle dome curvature shading + top-left specular gleam.
            ctx.fill(
                Path(ellipseIn: rect),
                with: .radialGradient(
                    Gradient(stops: [
                        .init(color: .white.opacity(0.32), location: 0.0),
                        .init(color: .clear, location: 0.48),
                        .init(color: .black.opacity(0.38), location: 1.0)
                    ]),
                    center: CGPoint(x: center.x - r * 0.28, y: center.y - r * 0.28),
                    startRadius: 0.5,
                    endRadius: r * 1.12
                )
            )
            ctx.stroke(
                Path(ellipseIn: rect.insetBy(dx: 0.35, dy: 0.35)),
                with: .linearGradient(
                    Gradient(colors: [.white.opacity(0.70), .black.opacity(0.45)]),
                    startPoint: CGPoint(x: rect.minX, y: rect.minY),
                    endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                ),
                lineWidth: 0.65
            )
        }
        .frame(width: diameter, height: diameter)
        .shadow(color: .black.opacity(0.85), radius: 3.0, y: 2.0)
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
