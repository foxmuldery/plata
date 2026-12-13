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
        // Persist the count, wear, lens, cap and review identity as a single value.
        defaults.set(data, forKey: Self.stateKey)
        state = next
    }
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
            let rail: CGFloat = 60
            let width = min(g.size.width - 28, landscape ? g.size.height * 1.18 : 490)
            let shutterSize: CGFloat = landscape ? 65 : 84
            let reserved: CGFloat = 44 + shutterSize + rail + 34 + (landscape ? 6 : 18)
            let finderHeight = max(70, min(g.size.height - reserved, width * (landscape ? 0.76 : 1.28)))
            let finderWidth = max(100, min(width, finderHeight * (landscape ? 1.57 : 1.10)))
            VStack(spacing: landscape ? 2 : 6) {
                shoulders.frame(width: finderWidth)
                finder.frame(width: finderWidth, height: finderHeight)
                shutterButton(diameter: shutterSize)
                lensRail.frame(width: min(max(finderWidth, 220), width), height: rail)
                Spacer(minLength: 0)
                // This entire lower band has no gesture, view control or drawer.
                Color.clear.frame(height: max(0, 34 - g.safeAreaInsets.bottom)).allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Color(red: 14.0/255, green: 15.0/255, blue: 18.0/255).ignoresSafeArea())
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { opticalMotion.start() } else { opticalMotion.stop() }
        }
        .onDisappear { opticalMotion.stop() }
    }

    private var shoulders: some View {
        HStack {
            Button(action: onExit) {
                HStack(spacing: 5) {
                    Circle().fill(Color(red: 200.0/255, green: 35.0/255, blue: 44.0/255)).frame(width: 3.5, height: 3.5)
                    Text(verbatim: "Ag47").font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(red: 212.0/255, green: 216.0/255, blue: 223.0/255))
                        .shadow(color: .black, radius: 0, y: -1)
                }.frame(minWidth: 44, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(l10n.tr("返回专业相机"))
                .contextMenu { Button(l10n.tr("拍摄模式"), action: onSettings) }
                .accessibilityAction(named: Text(l10n.tr("拍摄模式"))) { onSettings() }
            Spacer()
            Button(action: onReview) { counterWell.frame(width: 44, height: 44, alignment: .trailing).contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.tr("查看最新快拍"))
                .accessibilityValue(String(store.state.unreviewedQuickSnapCount))
        }
    }

    private var counterWell: some View {
        ZStack {
            Circle().fill(Color.black).shadow(color: .white.opacity(0.13), radius: 0.35, y: 1)
            Circle().strokeBorder(Color(white: 0.19), lineWidth: 1.3)
            Text(verbatim: String(format: "%02d", store.state.unreviewedQuickSnapCount))
                .font(.system(size: 8.2, weight: .heavy, design: .monospaced))
                .foregroundStyle(.white)
                .contentTransition(.numericText(countsDown: false))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: store.state.unreviewedQuickSnapCount)
            Circle().trim(from: 0.54, to: 0.91)
                .stroke(Color.white.opacity(0.32), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                .rotationEffect(.degrees(15))
                .padding(2.2)
        }.frame(width: 20, height: 20)
    }

    private var finder: some View {
        ZStack {
            MonochromeMetalView(
                sourceImage: camera.isUsingSimulatorFallback ? fallback : nil,
                frameBridge: camera.isUsingSimulatorFallback ? nil : camera.frameBridge,
                config: MonochromeRenderConfig(params: stock.params, filter: .off,
                    isoNoiseFactor: MonochromeRenderConfig.normalizedLiveISO(camera.currentISO))
            )
            OpticalCoatedViewfinderOverlay(
                wear: OpticalCoatedViewfinderOverlay.wearFraction(store.state.totalShutterCount),
                serial: store.serial,
                roll: opticalMotion.roll,
                ev100: camera.opticalMeterEV100,
                hapticEnabled: true
            )
            if blackingOut {
                Color(red: 14.0/255, green: 15.0/255, blue: 18.0/255)
                    .allowsHitTesting(false)
            }
            if camera.authorizationDenied {
                Button(l10n.tr("前往系统设置")) {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
                .font(.system(size: 13, weight: .semibold)).padding(12)
                .background(Color.black.opacity(0.8), in: Capsule())
            } else if let status {
                Text(status).font(.system(size: 10, weight: .medium, design: .monospaced))
                    .padding(7).background(Color.black.opacity(0.65), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 18)
                    .allowsHitTesting(false)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .circular))
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onFlip)
        .accessibilityAction(named: Text(l10n.tr(selected.isFront ? "后置镜头" : "前置自拍"))) { onFlip() }
    }

    private func shutterButton(diameter: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color(white: 0.045)).shadow(color: .black, radius: 3, y: 3)
            Circle().fill(AngularGradient(colors: [Color(white: 0.35), Color(white: 0.84),
                                                   Color(white: 0.27), Color(white: 0.72), Color(white: 0.35)],
                                         center: .center)).padding(3)
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                var teeth = Path()
                for i in 0..<72 {
                    let a = Double(i) * 2 * .pi / 72
                    let outer = size.width * 0.46
                    let inner = size.width * 0.412
                    teeth.move(to: CGPoint(x: center.x + cos(a) * inner, y: center.y + sin(a) * inner))
                    teeth.addLine(to: CGPoint(x: center.x + cos(a) * outer, y: center.y + sin(a) * outer))
                }
                context.stroke(teeth, with: .color(.black.opacity(0.65)), lineWidth: 0.85)
            }.allowsHitTesting(false)
            Circle().fill(LinearGradient(colors: [Color(white: 0.81), Color(white: 0.39), Color(white: 0.64)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                .padding(diameter * 0.13)
                .overlay { Circle().stroke(Color.black.opacity(0.6), lineWidth: 1).padding(diameter * 0.13) }
            if store.state.shutterCapInstalled {
                Circle().fill(RadialGradient(colors: [Color(red: 0.42, green: 0.065, blue: 0.08),
                                                       Color(red: 184.0/255, green: 29.0/255, blue: 36.0/255),
                                                       Color(red: 0.27, green: 0.035, blue: 0.045)],
                                              center: .center, startRadius: 0, endRadius: diameter * 0.18))
                    .overlay(alignment: .top) {
                        Capsule().fill(Color.white.opacity(0.13)).frame(width: 5, height: 1).padding(.top, 2.5)
                    }
                    .frame(width: diameter * 0.354, height: diameter * 0.354)
                    .rotationEffect(.degrees(turns))
            } else {
                Circle().fill(Color(white: 0.08))
                    .overlay { Circle().strokeBorder(Color(white: 0.63), lineWidth: 1.1).padding(1.7) }
                    .overlay { Circle().strokeBorder(Color(white: 0.27), lineWidth: 0.7).padding(3.0) }
                    .frame(width: diameter * 0.16, height: diameter * 0.16)
                    .rotationEffect(.degrees(turns))
            }
        }
        .frame(width: diameter, height: diameter)
        .scaleEffect(shutterTouched && !shutter.screw && !reduceMotion ? 0.975 : 1)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .updating($shutterTouched) { _, state, _ in state = true }
            .onChanged { value in
                let result = shutter.update(translation: value.translation)
                if shutter.screw { turns = min(Double(shutter.travel) * 4.7, 200) * (store.state.shutterCapInstalled ? -1 : 1) }
                react(ticks: result.ticks, toggle: result.toggleCap)
            }
            .onEnded { value in
                let result = shutter.release(translation: value.translation)
                react(ticks: result.ticks, toggle: result.toggleCap)
                if result.fire, canFire { onShutter() }
                shutter = QuickSnapShutterGesture()
                turns = 0
            })
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(l10n.tr("快门"))
        .accessibilityAction { if canFire { onShutter() } }
        .accessibilityAction(named: Text(l10n.tr(store.state.shutterCapInstalled ? "卸下红帽" : "装上红帽"))) { react(ticks: 0, toggle: true) }
    }

    private func react(ticks: Int, toggle: Bool) {
        if ticks > 0 {
            for _ in 0..<min(ticks, 5) { HapticEngine.shared.dialTick() }
            SoundEngine.shared.playDetentTick()
        }
        if toggle {
            store.mutate { $0.shutterCapInstalled.toggle() }
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
        }
    }

    private var lensRail: some View {
        GeometryReader { proxy in
            let step = proxy.size.width / 5
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color(white: 0.034))
                    .overlay { RoundedRectangle(cornerRadius: 9).stroke(Color(white: 0.16), lineWidth: 0.7) }
                    .frame(height: 16)
                    .padding(.horizontal, 8)
                    .offset(y: 38)
                HStack(spacing: 0) {
                    ForEach(0..<5) { i in
                        Button { onSetDetent(i) } label: {
                            VStack(spacing: 7) {
                                Group {
                                    if i == 0 { Image(systemName: "person").font(.system(size: 12, weight: .light)) }
                                    else { Text(verbatim: String(QuickSnapFocalSelection.rearStops[i - 1])).font(.system(size: 13, weight: .light, design: .monospaced)) }
                                }.frame(height: 17).foregroundStyle(Color(white: 0.61))
                                Circle().fill(.black).overlay { Circle().stroke(Color(white: 0.15), lineWidth: 0.6) }
                                    .frame(width: 5, height: 5).padding(.top, 8)
                            }.frame(width: step, height: 54).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(i == 0 ? l10n.tr("前置自拍") : "\(QuickSnapFocalSelection.rearStops[i - 1]) mm")
                        .accessibilityAddTraits(selected.detent == i ? .isSelected : [])
                    }
                }
                Rectangle().fill(Color(white: 0.32)).frame(width: 1, height: 12)
                    .offset(x: step, y: 10).allowsHitTesting(false)
                Circle().fill(AngularGradient(colors: [Color(white: 0.52), Color(white: 0.94), Color(white: 0.36), Color(white: 0.52)], center: .center))
                    .overlay { Circle().stroke(Color(white: 0.81), lineWidth: 0.5) }
                    .frame(width: 11, height: 11)
                    .offset(x: (CGFloat(selected.detent) + 0.5) * step - 5.5, y: 40)
                    .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.68), value: selected.detent)
                    .allowsHitTesting(false)
            }
            .simultaneousGesture(DragGesture(minimumDistance: 8, coordinateSpace: .local)
                .onChanged { value in
                    onSetDetent(min(4, max(0, Int(value.location.x / max(step, 1)))))
                })
        }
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
