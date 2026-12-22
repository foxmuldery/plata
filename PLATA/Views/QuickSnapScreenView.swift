import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// Only the owner of the current exposure can release it. A durable negative
/// may overlap the next shutter, but the old print still occupies a slot.
struct QuickSnapCaptureGate {
    private(set) var pendingNegative: UInt64?
    private(set) var outstanding = Set<UInt64>()

    func canStart(tier: DevicePerformanceTier) -> Bool {
        pendingNegative == nil && outstanding.count < min(2, tier.maxConcurrentCaptures)
    }

    mutating func begin(_ sequence: UInt64, tier: DevicePerformanceTier) -> Bool {
        guard canStart(tier: tier), outstanding.insert(sequence).inserted else { return false }
        pendingNegative = sequence
        return true
    }

    mutating func didCommitNegative(_ sequence: UInt64) {
        if pendingNegative == sequence { pendingNegative = nil }
    }

    mutating func finish(_ sequence: UInt64) {
        outstanding.remove(sequence)
        if pendingNegative == sequence { pendingNegative = nil }
    }
}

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
    static let defaultWideMainMM = 24
    static let fixedMidTeleStops = [35, 50, 75]

    let wideMainMM: Int
    private(set) var isFront: Bool
    private(set) var lastRear: Int

    /// Universal 4 rear stops (5 total slots with selfie `👤`): `[nativeWideMain, 35, 50, 75]`.
    var availableRearStops: [Int] { [wideMainMM, 35, 50, 75] }
    var slotCount: Int { 5 }
    var detent: Int {
        if isFront { return 0 }
        let idx = availableRearStops.firstIndex(of: lastRear)
            ?? (lastRear <= 30 && lastRear > 0 ? 0 : 1)
        return idx + 1
    }
    var rearTarget: Int? {
        guard !isFront else { return nil }
        if availableRearStops.contains(lastRear) { return lastRear }
        if lastRear <= 30 && lastRear > 0 { return wideMainMM }
        return 35
    }

    init(isFront: Bool, lastRear: Int, wideMainMM: Int = defaultWideMainMM) {
        let clampedWide = (20...30).contains(wideMainMM) ? wideMainMM : Self.defaultWideMainMM
        self.wideMainMM = clampedWide
        self.isFront = isFront
        let allowed = [clampedWide, 35, 50, 75]
        if allowed.contains(lastRear) {
            self.lastRear = lastRear
        } else if (20...30).contains(lastRear) {
            // Migrate legacy 24/28mm persisted values cleanly to the device's native 1× wide main lens.
            self.lastRear = clampedWide
        } else {
            self.lastRear = 35
        }
    }

    mutating func select(_ detent: Int) {
        guard (0...availableRearStops.count).contains(detent) else { return }
        isFront = detent == 0
        if !isFront { lastRear = availableRearStops[detent - 1] }
    }

    mutating func flip() { isFront.toggle() }
}

struct QuickSnapShutterGesture {
    /// Authentic ~2.8 full turns of fine-pitch M3 helical thread travel (supports continuous swirl or multi-stroke thumb twisting).
    static let requiredTravel: CGFloat = 260
    static let threadPitchPt: CGFloat = 11
    static let fullRotationDegrees: Double = 1008 // 2.8 full 360° revolutions

    private(set) var screw = false
    private(set) var travel: CGFloat = 0
    private var location = CGPoint.zero
    private var detents = 0
    private var toggled = false

    init(carriedTravel: CGFloat = 0) {
        let clamped = carriedTravel.isFinite ? min(max(carriedTravel, 0), Self.requiredTravel) : 0
        self.travel = clamped
        self.detents = Int(clamped / Self.threadPitchPt)
    }

    var progress: CGFloat { min(1, max(0, travel / Self.requiredTravel)) }

    mutating func update(translation: CGSize) -> (ticks: Int, toggleCap: Bool) {
        let point = CGPoint(x: translation.width, y: translation.height)
        guard point.x.isFinite, point.y.isFinite else { return (0, false) }
        let radial = hypot(point.x, point.y)
        if screw {
            travel = min(10_000, travel + hypot(point.x - location.x, point.y - location.y))
        } else if radial >= 10 {
            screw = true
            travel = min(10_000, travel + radial)
        }
        location = point
        let steps = Int(travel / Self.threadPitchPt)
        let newTicks = max(0, steps - detents)
        detents = max(detents, steps)
        let toggle = travel >= Self.requiredTravel && !toggled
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
    static let engravedSilver = Color(red: 214.0 / 255, green: 216.0 / 255, blue: 220.0 / 255) // #D6D8DC
    static let opticWhite = Color(red: 234.0 / 255, green: 236.0 / 255, blue: 239.0 / 255)    // #EAECEF refined satin silver-white
    static let mutedScale = Color(red: 162.0 / 255, green: 165.0 / 255, blue: 170.0 / 255)    // #A2A5AA engraved neutral silver
}

private struct QuickSnapMotionLayer<Content: View>: View {
    @ObservedObject var motion: QuickSnapMotion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder var content: (Double?, Float) -> Content

    var body: some View {
        let roll = motion.roll
        let tilt = !reduceMotion && roll?.isFinite == true ? Float(min(max((roll ?? 0) / 18, -1), 1)) : 0
        content(roll, tilt)
    }
}

@MainActor
struct QuickSnapScreenView: View {
    @ObservedObject var camera: CameraSessionManager
    @State private var opticalMotion = QuickSnapMotion()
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
    let motionActive: Bool
    let blackingOut: Bool
    let status: String?
    @ObservedObject private var l10n = PlataL10n.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var shutter = QuickSnapShutterGesture()
    @GestureState private var shutterTouched = false
    @State private var turns = 0.0
    @State private var carriedScrewTravel: CGFloat = 0
    @State private var screwResetTask: Task<Void, Never>?

    var body: some View {
        GeometryReader { g in
            let landscape = g.size.width > g.size.height
            let sideMargin: CGFloat = g.size.width < 350 ? 12 : 18
            let contentWidth = max(120, min(g.size.width - sideMargin * 2, landscape ? g.size.height * 1.18 : 460))
            // Bold, physical mechanical shutter centerpiece (94pt portrait / 72pt landscape inside 1.56x raytraced shadow canvas).
            let shutterSize: CGFloat = landscape ? 72 : (g.size.width < 350 ? 84 : 94)
            let shutterPad: CGFloat = shutterSize * 1.56
            let railWidth: CGFloat = min(
                contentWidth,
                (g.size.width < 350 ? 212 : 228)
            )
            let railHeight: CGFloat = 68
            let topOffset: CGFloat = landscape ? 4 : 6
            let shoulderRowHeight: CGFloat = 44
            let shoulderToFinder: CGFloat = landscape ? 4 : 10
            let bottomCleanMargin: CGFloat = landscape ? 8 : max(18, 26 - g.safeAreaInsets.bottom)

            // Classic 35mm optical viewfinder proportions: exact 2:3 portrait (outer 312:452) / exact 3:2 landscape (outer 444:320).
            let lowerDeckTarget = landscape
                ? max(shutterSize + railHeight + 16, shutterPad + railHeight + 4)
                : shutterSize + railHeight + 48
            let maxFinderHeight = max(120, g.size.height - topOffset - shoulderRowHeight - shoulderToFinder - lowerDeckTarget - bottomCleanMargin)
            let bezelAspect: CGFloat = landscape ? 1.387967 : 0.690162
            let finderHeight = min(maxFinderHeight, contentWidth / bezelAspect)
            let finderWidth = finderHeight * bezelAspect
            let shoulderWidth = max(finderWidth, min(contentWidth, 320))

            let remainingLower = max(shutterSize + railHeight + 24, g.size.height - topOffset - shoulderRowHeight - shoulderToFinder - finderHeight - bottomCleanMargin)
            let finderToShutterGap = landscape ? 6 : max(18, min(36, (remainingLower - shutterSize - railHeight) * 0.56))
            let shutterToRailGap = landscape ? 6 : max(16, min(30, remainingLower - finderToShutterGap - shutterSize - railHeight))

            let fullWidth = g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing
            let fullHeight = g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom

            ZStack {
                QuickSnapMotionLayer(motion: opticalMotion) { _, tilt in
                    Color.black
                        .colorEffect(
                            ShaderLibrary.quicksnapChassisPBR(
                                .float2(Float(fullWidth), Float(fullHeight)),
                                .float4(0, 0, 0, 0),
                                .float(0),
                                .float(tilt)
                            )
                        )
                        .ignoresSafeArea()
                }

                VStack(spacing: 0) {
                    Spacer().frame(height: topOffset)

                    shoulders
                        .frame(width: shoulderWidth, height: shoulderRowHeight)

                    Spacer().frame(height: shoulderToFinder)

                    finder(width: finderWidth, height: finderHeight, landscape: landscape)
                        .frame(width: finderWidth, height: finderHeight)

                    Spacer().frame(height: max(0, finderToShutterGap - (shutterPad - shutterSize) * 0.5))

                    shutterButton(diameter: shutterSize, canvasSize: shutterPad)

                    Spacer().frame(height: max(0, shutterToRailGap - (shutterPad - shutterSize) * 0.5))

                    lensRail
                        .frame(width: railWidth, height: railHeight)

                    Spacer(minLength: bottomCleanMargin)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .statusBarHidden(true)
        .onChange(of: scenePhase == .active && motionActive, initial: true) { _, active in
            if active { opticalMotion.start() } else { opticalMotion.stop() }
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
                HStack(spacing: 10) {
                    enamelDot
                    Text(verbatim: "Ag47")
                        .font(.system(size: 23.5, weight: .regular, design: .default))
                        .tracking(0.35)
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
        .frame(width: 9.5, height: 9.5)
    }

    // MARK: - Panel 02: Blender Cycles 3D Chamfered Housing + Live Odometer + Metal PBR Sapphire Dome

    private var counterWell: some View {
        let count = store.state.unreviewedQuickSnapCount
        let isSilent = count == 0
        // 56pt Cycles render canvas holds a 42.4pt physical chamfered bezel + unclipped Cycles raytraced shadow!
        let renderSize: CGFloat = 56
        let domeSize: CGFloat = 42
        return ZStack {
            // Blender Cycles 3D milled dark-anodized chamfered circular peephole housing + deep drum well
            Image("qs_counter_housing_3d")
                .resizable()
                .interpolation(.high)
                .frame(width: renderSize, height: renderSize)
                .allowsHitTesting(false)

            // Crisp 7-tooth graduated top & bottom scale-wheel ticks inside the 28pt sapphire aperture (Panel 02 spec!)
            Canvas { ctx, size in
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let wellR: CGFloat = 13.7
                let wellRect = CGRect(x: center.x - wellR, y: center.y - wellR, width: wellR * 2, height: wellR * 2)
                var cavity = ctx
                cavity.clip(to: Path(ellipseIn: wellRect))
                let tickSpecs: [(CGFloat, CGFloat)] = [
                    (-7.5, 2.3), (-5.0, 2.5), (-2.5, 2.5), (0.0, 4.0), (2.5, 2.5), (5.0, 2.5), (7.5, 2.3)
                ]
                var teeth = Path()
                for (dx, len) in tickSpecs {
                    let x = center.x + dx
                    teeth.move(to: CGPoint(x: x, y: wellRect.minY + 0.3))
                    teeth.addLine(to: CGPoint(x: x, y: wellRect.minY + 0.3 + len))
                    teeth.move(to: CGPoint(x: x, y: wellRect.maxY - 0.3))
                    teeth.addLine(to: CGPoint(x: x, y: wellRect.maxY - 0.3 - len))
                }
                cavity.stroke(
                    teeth,
                    with: .color(QuickSnapMetalPalette.opticWhite.opacity(0.68)),
                    style: StrokeStyle(lineWidth: 0.78, lineCap: .round)
                )
            }
            .frame(width: domeSize, height: domeSize)
            .allowsHitTesting(false)

            // Tall condensed mechanical odometer drum numerals (00 = 38% silent dim state; 01–99 = bright engraved silver-white)
            Text(verbatim: String(format: "%02d", count))
                .font(.system(size: 15.0, weight: .regular, design: .monospaced).monospacedDigit())
                .tracking(-0.4)
                .scaleEffect(x: 0.88, y: 1.04)
                .foregroundStyle(isSilent ? QuickSnapMetalPalette.opticWhite.opacity(0.38) : QuickSnapMetalPalette.opticWhite)
                .contentTransition(.numericText(countsDown: false))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: count)

            // Live 3D Convex Sapphire Magnifier Crystal Dome Reflection + Cylindrical Drum Curvature (Metal PBR)
            QuickSnapMotionLayer(motion: opticalMotion) { _, tilt in
                Rectangle()
                    .fill(.black)
                    .colorEffect(
                        ShaderLibrary.quicksnapCounterGlassPBR(
                            .float2(Float(domeSize), Float(domeSize)),
                            .float(tilt)
                        )
                    )
                    .frame(width: domeSize, height: domeSize)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: 44, height: 44)
    }

    // MARK: - Panel 01: Blender Cycles 3D Protruding 3-Step Optical Viewfinder Housing + Live Coated Optics

    private func finder(width: CGFloat, height: CGFloat, landscape: Bool) -> some View {
        let sideWall = width * (landscape ? 0.0568 : 0.0798)
        let topWall = height * (landscape ? 0.0778 : 0.0558)
        let botWall = height * (landscape ? 0.1027 : 0.0734)
        let innerW = max(24, width - sideWall * 2.0)
        let innerH = max(24, height - topWall - botWall)
        let innerR = max(8, min(width, height) * 0.0385)
        let innerOffsetY = (topWall - botWall) * 0.5

        return ZStack {
            // Live monochrome camera preview strictly clipped inside the sunken optical glass chamber
            MonochromeMetalView(
                sourceImage: camera.isUsingSimulatorFallback ? fallback : nil,
                frameBridge: camera.isUsingSimulatorFallback ? nil : camera.frameBridge,
                config: MonochromeRenderConfig(
                    params: stock.params,
                    filter: .off,
                    isoNoiseFactor: MonochromeRenderConfig.normalizedLiveISO(camera.currentISO)
                )
            )
            .frame(width: innerW, height: innerH)
            .clipShape(RoundedRectangle(cornerRadius: innerR, style: .continuous))
            .offset(y: innerOffsetY)

            // Interior multi-coated corner optics + Cycles 3D housing (overlay bleed) + bright-line brackets + engraved SN XXXX
            QuickSnapMotionLayer(motion: opticalMotion) { roll, _ in
                OpticalCoatedViewfinderOverlay(
                    wear: OpticalCoatedViewfinderOverlay.wearFraction(store.state.totalShutterCount),
                    serial: store.serial,
                    roll: roll,
                    ev100: camera.opticalMeterEV100,
                    hapticEnabled: true,
                    useCyclesHousing: true,
                    isLandscapeHousing: landscape
                )
            }
            .frame(width: width, height: height)

            if blackingOut {
                RoundedRectangle(cornerRadius: innerR, style: .continuous)
                    .fill(Color(red: 14.0 / 255, green: 15.0 / 255, blue: 18.0 / 255))
                    .frame(width: innerW, height: innerH)
                    .offset(y: innerOffsetY)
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
                        .padding(.bottom, 40)
                }
                .allowsHitTesting(false)
            }
        }
        .frame(width: width, height: height)
        .contentShape(RoundedRectangle(cornerRadius: 34, style: .continuous))
        .highPriorityGesture(TapGesture(count: 2).onEnded { onFlip() })
    }

    // MARK: - Panel 03: Blender Cycles 3D Dual-State CNC Shutter (Raised Concave Crimson Cap Height-Step vs Bare M3 Helical Bore)

    private func shutterButton(diameter: CGFloat, canvasSize: CGFloat) -> some View {
        let capOn = store.state.shutterCapInstalled
        let screwFrac = min(1.0, max(0.0, Double(max(shutter.travel, carriedScrewTravel) / QuickSnapShutterGesture.requiredTravel)))
        // Subtle 3D axial thread lift while unscrewing (1.00 -> 1.042) vs seating down while tightening (1.032 -> 1.00).
        let threadLiftScale: CGFloat = (shutter.screw || carriedScrewTravel > 0) && !reduceMotion
            ? (capOn ? (1.0 + 0.042 * screwFrac) : (1.0 + 0.032 * (1.0 - screwFrac)))
            : (shutterTouched && !shutter.screw && !reduceMotion ? 0.975 : 1.0)
        return Image(capOn ? "qs_shutter_state_a_3d" : "qs_shutter_state_b_3d")
            .resizable()
            .interpolation(.high)
            .frame(width: canvasSize, height: canvasSize)
            .rotationEffect(.degrees(turns))
            .scaleEffect(threadLiftScale)
            .animation(reduceMotion ? nil : .interactiveSpring(response: 0.16, dampingFraction: 0.82), value: threadLiftScale)
            .contentShape(Circle().inset(by: (canvasSize - diameter) * 0.5))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($shutterTouched) { _, state, _ in state = true }
                    .onChanged { value in
                        screwResetTask?.cancel()
                        if !shutter.screw && shutter.travel == 0 && carriedScrewTravel > 0 {
                            shutter = QuickSnapShutterGesture(carriedTravel: carriedScrewTravel)
                        }
                        let result = shutter.update(translation: value.translation)
                        if shutter.screw {
                            let frac = Double(shutter.progress)
                            turns = frac * QuickSnapShutterGesture.fullRotationDegrees * (store.state.shutterCapInstalled ? -1.0 : 1.0)
                        }
                        react(ticks: result.ticks, toggle: result.toggleCap, progress: Float(shutter.progress))
                    }
                    .onEnded { value in
                        let result = shutter.release(translation: value.translation)
                        react(ticks: result.ticks, toggle: result.toggleCap, progress: Float(shutter.progress))
                        if result.fire, canFire {
                            carriedScrewTravel = 0
                            turns = 0
                            onShutter()
                        } else if result.toggleCap || shutter.travel >= QuickSnapShutterGesture.requiredTravel {
                            carriedScrewTravel = 0
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.72)) {
                                turns = 0
                            }
                        } else if shutter.screw {
                            // Preserve multi-turn progress across consecutive thumb twists (auto-resets after 2.6s idle).
                            carriedScrewTravel = shutter.travel
                            screwResetTask?.cancel()
                            screwResetTask = Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(2600))
                                guard !Task.isCancelled else { return }
                                carriedScrewTravel = 0
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                                    turns = 0
                                }
                            }
                        }
                        shutter = QuickSnapShutterGesture()
                    }
            )
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(l10n.tr("快门"))
            .accessibilityAction { if canFire { onShutter() } }
            .accessibilityAction(named: Text(l10n.tr(capOn ? "卸下红帽" : "装上红帽"))) {
                react(ticks: 0, toggle: true, progress: 1.0)
            }
    }

    private func react(ticks: Int, toggle: Bool, progress: Float) {
        let tightening = !store.state.shutterCapInstalled
        if ticks > 0 {
            HapticEngine.shared.screwThreadStep(progress: progress, tightening: tightening)
            SoundEngine.shared.playScrewThreadTick(progress: progress, tightening: tightening)
        }
        if toggle {
            store.mutate { $0.shutterCapInstalled.toggle() }
            if store.state.shutterCapInstalled {
                HapticEngine.shared.screwCapSeatLock()
                SoundEngine.shared.playScrewCapToggle(installed: true)
            } else {
                HapticEngine.shared.screwCapPopOff()
                SoundEngine.shared.playScrewCapToggle(installed: false)
            }
        }
    }

    // MARK: - Panel 04: Blender Cycles 3D Milled Groove + 5 or 6 Chrome Steel Bearings + Sliding Brushed Stainless Sphere

    private var lensRail: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let stops = selected.availableRearStops
            let count = stops.count + 1
            let step = w / CGFloat(count)
            let labelRowHeight: CGFloat = 20.0
            let grooveCenterY: CGFloat = labelRowHeight + 21.5
            let targetBeadX: CGFloat = (CGFloat(selected.detent) + 0.5) * step
            // Cycles 5-detent groove canvas is 248x52pt (224pt 5-bearing slot span)
            let slotSpan: CGFloat = 224.0
            let canvasSpan: CGFloat = 248.0
            let grooveImgW = w * (canvasSpan / slotSpan)
            let grooveImgH = grooveImgW * (52.0 / canvasSpan)
            // Cycles silver sphere canvas is 64x64pt (22.6pt snug lathe-turned sphere + unclipped raytraced shadow)
            let beadImgSize = w * (64.0 / slotSpan)

            ZStack(alignment: .topLeading) {
                // Blender Cycles 3D deep CNC-milled capsule groove + 5 glossy black-chrome steel bearing spheres
                Image("qs_focal_groove_3d")
                    .resizable()
                    .interpolation(.high)
                    .frame(width: grooveImgW, height: grooveImgH)
                    .position(x: w * 0.5, y: grooveCenterY)
                    .allowsHitTesting(false)

                // Engraved label row: [hand-drawn 1.35pt geometric bust] | <wideMain> · 35 · 50 · 75
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { i in
                        let isActive = selected.detent == i
                        let labelColor = isActive ? QuickSnapMetalPalette.opticWhite : QuickSnapMetalPalette.mutedScale
                        Button { onSetDetent(i) } label: {
                            VStack(spacing: 0) {
                                Group {
                                    if i == 0 {
                                        selfieBustGlyph(color: labelColor)
                                            .frame(width: 16, height: 13.5)
                                    } else {
                                        Text(verbatim: String(stops[i - 1]))
                                            .font(.system(size: 16.5, weight: isActive ? .regular : .light, design: .rounded).monospacedDigit())
                                            .foregroundStyle(labelColor)
                                            .shadow(color: .black.opacity(0.9), radius: 0.4, y: -0.6)
                                    }
                                }
                                .frame(height: labelRowHeight)
                                Spacer(minLength: 0)
                            }
                            .frame(width: step, height: h)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(i == 0 ? l10n.tr("前置自拍") : "\(stops[i - 1]) mm")
                        .accessibilityAddTraits(isActive ? .isSelected : [])
                    }
                }

                // Vertical `|` separator + engraved `·` dots between focal labels.
                Canvas { ctx, _ in
                    var vbar = Path()
                    vbar.move(to: CGPoint(x: step, y: 2.5))
                    vbar.addLine(to: CGPoint(x: step, y: labelRowHeight - 2.5))
                    ctx.stroke(
                        vbar,
                        with: .color(QuickSnapMetalPalette.mutedScale.opacity(0.62)),
                        style: StrokeStyle(lineWidth: 1.15, lineCap: .round)
                    )
                    for idx in 2..<count {
                        let dotX = CGFloat(idx) * step
                        let dotRect = CGRect(x: dotX - 1.0, y: labelRowHeight * 0.5 - 1.0, width: 2.0, height: 2.0)
                        ctx.fill(Path(ellipseIn: dotRect), with: .color(QuickSnapMetalPalette.mutedScale.opacity(0.62)))
                    }
                }
                .allowsHitTesting(false)

                // Blender Cycles 3D proud lathe-turned brushed stainless-steel sphere + real raytraced shadow gliding with spring physics!
                Image("qs_focal_bead_3d")
                    .resizable()
                    .interpolation(.high)
                    .frame(width: beadImgSize, height: beadImgSize)
                    .position(x: targetBeadX, y: grooveCenterY)
                    .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.68), value: selected.detent)
                    .allowsHitTesting(false)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .local)
                    .onChanged { value in
                        onSetDetent(min(count - 1, max(0, Int(value.location.x / max(step, 1)))))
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
}

/// Animatable Metal PBR focal rail view so the proud stainless-steel sphere & its real cast shadow glide smoothly at 60/120fps.
private struct QuickSnapFocalRailPBRView: View, Animatable {
    let size: CGSize
    let grooveCenterY: CGFloat
    let grooveHeight: CGFloat
    var activeX: CGFloat
    let tiltX: Float

    nonisolated var animatableData: CGFloat {
        get { activeX }
        set { activeX = newValue }
    }

    var body: some View {
        Rectangle()
            .fill(.black)
            .colorEffect(
                ShaderLibrary.quicksnapFocalRailPBR(
                    .float2(Float(size.width), Float(size.height)),
                    .float(Float(grooveCenterY)),
                    .float(Float(grooveHeight)),
                    .float(Float(activeX)),
                    .float(tiltX)
                )
            )
    }
}

@MainActor
final class QuickSnapShutterAudio {
    static let shared = QuickSnapShutterAudio()

    private init() {
        SoundEngine.shared.prepareQuickShutter()
    }

    func play(capped: Bool, systemEnforcesShutterSound: Bool) {
        SoundEngine.shared.playQuickShutter(capped: capped, systemEnforcesShutterSound: systemEnforcesShutterSound)
    }
}

struct QuickSnapHardwareShutter: UIViewRepresentable {
    var enabled: Bool
    var onRelease: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        context.coordinator.enabled = enabled
        context.coordinator.callback = onRelease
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

    static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
        coordinator.enabled = false
        coordinator.callback = nil
        if #available(iOS 17.2, *), let interaction = coordinator.interaction as? AVCaptureEventInteraction {
            interaction.isEnabled = false
            view.removeInteraction(interaction)
        }
        coordinator.interaction = nil
    }

    @MainActor
    final class Coordinator {
        var enabled = false
        var callback: (() -> Void)?
        var interaction: AnyObject?
    }
}
