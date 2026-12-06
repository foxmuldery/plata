import PhotosUI
import SwiftUI

enum DarkroomDialKey: String, CaseIterable, Identifiable {
    case highlights = "HIGHLIGHTS"
    case shadows    = "SHADOWS"
    case grade      = "GRADE"
    case grain      = "GRAIN"

    var id: String { rawValue }

    var chineseLabel: String {
        switch self {
        case .highlights: return "高光"
        case .shadows:    return "低光"
        case .grade:      return "反差"
        case .grain:      return "颗粒"
        }
    }
}

/// Persisted custom darkroom memory preset slot (M1 / M2 / M3).
struct DarkroomMemorySlot: Codable, Equatable, Sendable {
    var slotIndex: Int
    var stockId: String
    var stockCode: String
    var filter: OpticalColorFilter
    var params: DarkroomRecipeParams
}

@MainActor
final class DarkroomMemoryStore: ObservableObject {
    static let shared = DarkroomMemoryStore()

    @Published private(set) var slots: [Int: DarkroomMemorySlot] = [:]
    private let storageKey = "plata_darkroom_memory_slots_v1"

    private init() {
        load()
    }

    func slot(_ index: Int) -> DarkroomMemorySlot? {
        slots[index]
    }

    func save(slotIndex: Int, stock: FilmStock, filter: OpticalColorFilter, params: DarkroomRecipeParams) {
        let entry = DarkroomMemorySlot(
            slotIndex: slotIndex,
            stockId: stock.id,
            stockCode: stock.code,
            filter: filter,
            params: params
        )
        slots[slotIndex] = entry
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([DarkroomMemorySlot].self, from: data) else {
            return
        }
        slots = Dictionary(uniqueKeysWithValues: decoded.map { ($0.slotIndex, $0) })
    }

    private func persist() {
        let list = slots.values.sorted { $0.slotIndex < $1.slotIndex }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}

/// Screen B — Standalone Classical German Mechanical Silver-Halide Column Enlarger Darkroom.
/// - Top: Cylindrical column enlarger head descending from top edge, brushed steel carrier, right-side focus rod & dual diamond-knurled wheels,
///   pleated matte-black bellows, glowing luminous ring lens aperture & volumetric projection beam.
/// - Center: Cross-lapped 4-blade brushed-steel darkroom easel with protruding ruler blades, 8 slotted steel screws & millimeter ticks.
/// - Bottom: Sculpted top-lit matte-black anodized aluminum bench console with:
///   * Top machined utility bar: Film Stock cartridge selector + Optical Glass Filter cycler + 3 custom memory presets (M1 / M2 / M3)
///   * Full-width 1×4 milled mechanical selector keys (HIGHLIGHTS / SHADOWS / GRADE / GRAIN)
///   * Full-width diamond-knurled horizontal vernier slider (-5..+5)
///   * 3-position physical sliding silver toning toggle (SILVER / SELENIUM / WARM), recessed SAVE RECIPE pill, and glowing crimson-ringed silver EXPOSE plunger.
struct DarkroomScreenView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var recipeStore: RecipeStore
    @EnvironmentObject private var storeManager: StoreManager
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var memoryStore = DarkroomMemoryStore.shared

    @State var sourceImage: UIImage
    @State var baseStock: FilmStock
    @State var filter: OpticalColorFilter
    @State var format: EaselFormat
    @State private var params: DarkroomRecipeParams

    @State private var activeKey: DarkroomDialKey = .shadows
    @State private var activeMemorySlot: Int? = nil
    @State private var negativeGrainSeed: Float = Float.random(in: 1.0...999.0)
    @State private var zoom: Float = 1.0
    @State private var pinchStartZoom: Float?
    @State private var pan: SIMD2<Float> = .zero
    @State private var dragStartPan: SIMD2<Float>?
    @State private var bypassRaw: Bool = false

    @State private var isExposing: Bool = false
    @State private var showZoneMap: Bool = false
    @State private var exportPreset: PrintExportPreset = .social1440
    @State private var enlargerLampFlare: Double = 0.28
    @State private var developingVeilOpacity: Double = 0.0
    @State private var statusBanner: String?

    @State private var pickerItem: PhotosPickerItem?
    @State private var showFilmCatalog: Bool = false
    @State private var showSaveRecipeAlert: Bool = false
    @State private var newRecipeName: String = ""
    @State private var showPaywall: Bool = false

    let onBackToCamera: () -> Void

    init(
        initialImage: UIImage,
        stock: FilmStock,
        filter: OpticalColorFilter,
        format: EaselFormat,
        onBackToCamera: @escaping () -> Void
    ) {
        _sourceImage = State(initialValue: initialImage)
        _baseStock = State(initialValue: stock)
        _filter = State(initialValue: filter)
        _format = State(initialValue: format)
        _params = State(initialValue: stock.params)
        self.onBackToCamera = onBackToCamera
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top section: Sculpted Column Enlarger Head + quiet frameless corner controls
            columnEnlargerHeadSection

            // Middle section: Cross-lapped 4-blade brushed-steel darkroom easel with 8 slotted screws
            fourBladeSteelEaselSection
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom section: Sculpted top-lit matte-black anodized aluminum darkroom bench console
            mechanicalControlDeck
        }
        // APCA zero-hue deep charcoal (#111111) prevents astigmatism halation & simultaneous-contrast shadow crush
        .background(Color(white: 0.067).ignoresSafeArea())
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    await MainActor.run {
                        sourceImage = img
                        negativeGrainSeed = Float.random(in: 1.0...999.0)
                        zoom = 1.0
                        pan = .zero
                        HapticEngine.shared.filmLoadConfirm()
                        SoundEngine.shared.playFilmLoad()
                        LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Imported external negative into darkroom")
                        showStatus("已载入新底片")
                    }
                }
            }
        }
        .alert("保存为默认胶卷配方", isPresented: $showSaveRecipeAlert) {
            TextField("例如：午后高反差 / 东京雨夜", text: $newRecipeName)
            Button("取消", role: .cancel) { newRecipeName = "" }
            Button("保存并同步至相机") {
                var savedParams = params
                savedParams.defaultFilter = .off
                let created = recipeStore.saveCustomRecipe(name: newRecipeName, basedOn: baseStock, params: savedParams)
                newRecipeName = ""
                HapticEngine.shared.filmLoadConfirm()
                SoundEngine.shared.playFilmLoad()
                LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Saved custom darkroom recipe: \(created.code)")
                showStatus("已存为默认配方「\(created.code)」")
            }
        } message: {
            Text("保存后将直接出现在主相机胶卷抽屉与胶卷清单中，出门即可一键快拍。")
        }
        .sheet(isPresented: $showPaywall) {
            DarkroomPaywallSheet()
                .environmentObject(storeManager)
        }
        .sheet(isPresented: $showFilmCatalog) {
            FilmCatalogSheet(
                userLatestPhoto: sourceImage,
                initialStockId: baseStock.id,
                activeFilter: filter,
                onSelectStock: { selected in
                    let keepBorder = params.addDarkroomBorder
                    baseStock = selected
                    var nextParams = selected.params
                    nextParams.addDarkroomBorder = keepBorder
                    params = nextParams
                    activeMemorySlot = nil
                    LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Switched darkroom emulsion to \(selected.code)")
                    showStatus("已换卷重洗 · \(selected.code)")
                }
            )
            .environmentObject(recipeStore)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Top Sculpted Column Enlarger Head (1:1 Reference Architecture)

    private var columnEnlargerHeadSection: some View {
        ZStack(alignment: .top) {
            // Volumetric optical projection light cone falling softly onto the 4-blade easel
            TrapezoidCone()
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(enlargerLampFlare), location: 0.0),
                            .init(color: Color.white.opacity(enlargerLampFlare * 0.32), location: 0.55),
                            .init(color: Color.clear, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 270, height: 64)
                .offset(y: 94)
                .allowsHitTesting(false)

            // Sculpted Enlarger Lamp House + Stainless Carrier + Right-Side Dual-Wheel Focus Rod + Pleated Bellows + Glowing Halo Lens
            ZStack(alignment: .top) {
                VStack(spacing: 0) {
                    // Upper cylindrical matte-black lamp housing emerging seamlessly from top bezel
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: Color(white: 0.09), location: 0.0),
                                    .init(color: Color(white: 0.24), location: 0.30),
                                    .init(color: Color(white: 0.14), location: 0.65),
                                    .init(color: Color(white: 0.06), location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 118, height: 22)

                    // Thin machined calibration scale ring
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.26), Color(white: 0.88), Color(white: 0.58), Color(white: 0.22)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 112, height: 4.5)

                    // Thick brushed stainless-steel negative carrier collar block
                    ZStack {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(
                                LinearGradient(
                                    stops: [
                                        .init(color: Color(white: 0.42), location: 0.0),
                                        .init(color: Color(white: 0.90), location: 0.25),
                                        .init(color: Color(white: 0.72), location: 0.58),
                                        .init(color: Color(white: 0.32), location: 1.0)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 122, height: 15)
                            .overlay {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .stroke(Color.white.opacity(0.35), lineWidth: 0.7)
                            }
                            .shadow(color: .black.opacity(0.85), radius: 3, y: 2)

                        // Recessed tiny engraved specification nameplate on right side of carrier
                        HStack {
                            Spacer()
                            Text("35mm · B&W")
                                .font(.system(size: 6.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(Color.black.opacity(0.68))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1.5)
                                .background(Color.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 1.5))
                                .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Color.black.opacity(0.28), lineWidth: 0.5))
                                .padding(.trailing, 8)
                        }
                        .frame(width: 122)
                    }

                    // 6-fold sculpted matte-black tapered accordion bellows
                    VStack(spacing: 0.8) {
                        ForEach(0..<6, id: \.self) { idx in
                            let w = CGFloat(106 - idx * 3)
                            ZStack {
                                RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(white: 0.06), Color(white: 0.20), Color(white: 0.08), Color(white: 0.04)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: w, height: 5.0)
                                Rectangle()
                                    .fill(Color.white.opacity(0.14))
                                    .frame(width: w - 4, height: 0.6)
                                    .offset(y: -1.8)
                            }
                        }
                    }

                    // Enlarging lens housing collar + glowing warm-white ring aperture
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.08), Color(white: 0.22), Color(white: 0.10)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 108, height: 15)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .stroke(Color.white.opacity(0.16), lineWidth: 0.7)
                            )

                        // Iconic glowing luminous oval aperture ring at lens exit
                        Capsule()
                            .stroke(
                                Color(red: 252.0 / 255.0, green: 248.0 / 255.0, blue: 238.0 / 255.0),
                                lineWidth: isExposing ? 3.2 : 2.3
                            )
                            .frame(width: 92, height: 9)
                            .shadow(color: Color.white.opacity(isExposing ? 0.95 : 0.65), radius: isExposing ? 12 : 6)
                            .offset(y: 6.5)
                    }
                }

                // Right-side machined vertical chrome focusing rail + upper & lower diamond-knurled focusing knobs!
                ZStack(alignment: .top) {
                    // Vertical steel guide rod
                    Rectangle()
                        .fill(LinearGradient(colors: [Color(white: 0.35), Color(white: 0.88), Color(white: 0.32)], startPoint: .leading, endPoint: .trailing))
                        .frame(width: 4, height: 54)
                        .offset(x: 68, y: 34)

                    // Upper coarse diamond-knurled focusing wheel
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(LinearGradient(colors: [Color(white: 0.82), Color(white: 0.30)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 10, height: 7)
                        DiamondKnurledRoller(scrollOffset: CGFloat(zoom * 22))
                            .frame(width: 16, height: 22)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.32), lineWidth: 0.7))
                            .shadow(color: .black.opacity(0.8), radius: 3, y: 2)
                    }
                    .offset(x: 72, y: 26)

                    // Lower fine diamond-knurled focusing wheel
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(LinearGradient(colors: [Color(white: 0.82), Color(white: 0.30)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 12, height: 5)
                        DiamondKnurledRoller(scrollOffset: CGFloat(zoom * 36))
                            .frame(width: 13, height: 14)
                            .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 2.5).stroke(Color.white.opacity(0.30), lineWidth: 0.6))
                            .shadow(color: .black.opacity(0.8), radius: 2, y: 1.5)
                    }
                    .offset(x: 68, y: 80)
                }
            }

            // Quiet frameless corner actions flanking the enlarger (zero visual fight with the enlarger head)
            HStack {
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    onBackToCamera()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .semibold))
                        Text("相机")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                    .frame(minWidth: 56, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回黑白相机")

                Spacer()

                PhotosPicker(selection: $pickerItem, matching: .images) {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 12))
                        Text("导入")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                    .frame(minWidth: 56, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("从相册导入底片")
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
        }
        .frame(height: 112, alignment: .top)
    }

    // MARK: - Cross-Lapped 4-Blade Brushed-Steel Darkroom Easel with 8 Slotted Screws

    private var fourBladeSteelEaselSection: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                ZStack {
                    let bladeThickness: CGFloat = 17
                    let overhang: CGFloat = 10

                    ZStack {
                        // Flat 2D Metal monochrome photograph clamped directly under the 4 steel ruler blades
                        ZStack {
                            MonochromeMetalView(
                                sourceImage: sourceImage,
                                frameBridge: nil,
                                config: MonochromeRenderConfig(
                                    params: params,
                                    filter: filter,
                                    bypassRaw: bypassRaw,
                                    zoom: zoom,
                                    pan: pan,
                                    grainSeed: negativeGrainSeed,
                                    maxAutoGain: opticalPrefs.activeMaxAutoGain,
                                    useSpectralLUT: opticalPrefs.spectralEngineEnabled,
                                    showZoneMap: showZoneMap
                                )
                            )

                            // Silver-halide developing veil clearing smoothly after exposure
                            Color(red: 236.0 / 255.0, green: 234.0 / 255.0, blue: 228.0 / 255.0)
                                .opacity(developingVeilOpacity)
                                .allowsHitTesting(false)

                            if params.addDarkroomBorder {
                                Rectangle()
                                    .stroke(Color(red: 243.0 / 255.0, green: 241.0 / 255.0, blue: 236.0 / 255.0), lineWidth: 8)
                                    .allowsHitTesting(false)
                            }

                            if bypassRaw {
                                Text("RAW ORIGINAL")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .tracking(1.0)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(Color.white.opacity(0.22), lineWidth: 0.7))
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                    .padding(8)
                                    .allowsHitTesting(false)
                            } else if params.triggersOpticalBlock(with: filter) {
                                Button {
                                    HapticEngine.shared.switchSnap()
                                    SoundEngine.shared.playFilterClick()
                                    filter = .y2
                                    activeMemorySlot = nil
                                    showStatus("已切至 Y2 黄镜 · 适配正色乳剂")
                                } label: {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(Color(red: 0.96, green: 0.64, blue: 0.14))
                                            .frame(width: 5.5, height: 5.5)
                                        Text("OPTICAL BLOCK · 切 Y2")
                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(Color(red: 0.98, green: 0.78, blue: 0.36))
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(Color(red: 0.96, green: 0.64, blue: 0.14).opacity(0.55), lineWidth: 0.8))
                                }
                                .buttonStyle(.plain)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                                .padding(.bottom, 8)
                            }

                            // Precision 1:1 Grain Check Loupe Badge when magnified (tap to snap back to 1.0x FIT)
                            if zoom > 1.05 && !bypassRaw {
                                Button {
                                    HapticEngine.shared.keyClick()
                                    SoundEngine.shared.playFilterClick()
                                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                        zoom = 1.0
                                        pan = .zero
                                    }
                                    showStatus("已复位满幅构图")
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "scope")
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(PlataColors.crimsonAccent)
                                        Text(String(format: "1:1 GRAIN · %.1f×", zoom))
                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .monospacedDigit()
                                            .foregroundStyle(.white)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).stroke(PlataColors.crimsonAccent.opacity(0.65), lineWidth: 0.8))
                                }
                                .buttonStyle(.plain)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .padding(.top, 8)
                                .padding(.leading, 8)
                            }
                        }
                        .padding(bladeThickness + overhang)
                        .simultaneousGesture(
                            MagnificationGesture()
                                .onChanged { scale in
                                    if pinchStartZoom == nil { pinchStartZoom = zoom }
                                    let nextZoom = max(1.0, min(3.0, (pinchStartZoom ?? 1.0) * Float(scale)))
                                    zoom = nextZoom
                                    let maxPan = max(0.0, (nextZoom - 1.0) / (2.0 * nextZoom))
                                    pan.x = min(max(pan.x, -maxPan), maxPan)
                                    pan.y = min(max(pan.y, -maxPan), maxPan)
                                }
                                .onEnded { _ in
                                    pinchStartZoom = nil
                                }
                        )
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 6)
                                .onChanged { value in
                                    guard zoom > 1.01 else { return }
                                    if dragStartPan == nil { dragStartPan = pan }
                                    let start = dragStartPan ?? .zero
                                    let easelSpan = max(min(geo.size.width, geo.size.height) - (bladeThickness + overhang) * 2, 120)
                                    let dx = Float(value.translation.width / easelSpan) / zoom
                                    let dy = Float(value.translation.height / easelSpan) / zoom
                                    let maxPan = min(0.45, (zoom - 1.0) / (2.0 * zoom))
                                    pan = SIMD2<Float>(
                                        min(max(start.x + dx, -maxPan), maxPan),
                                        min(max(start.y + dy, -maxPan), maxPan)
                                    )
                                }
                                .onEnded { _ in
                                    dragStartPan = nil
                                }
                        )
                        .onTapGesture(count: 2) {
                            HapticEngine.shared.keyClick()
                            SoundEngine.shared.playFilterClick()
                            if zoom > 1.05 || abs(pan.x) > 0.001 || abs(pan.y) > 0.001 {
                                withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                    zoom = 1.0
                                    pan = .zero
                                }
                                showStatus("已复位构图 · FIT")
                            } else {
                                withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                    zoom = 2.2
                                    pan = .zero
                                }
                                showStatus("1:1 银盐颗粒微距检验 · 2.2×")
                            }
                        }
                        .onLongPressGesture(minimumDuration: 0.22, pressing: { pressing in
                            if pressing != bypassRaw {
                                HapticEngine.shared.dialTick()
                                bypassRaw = pressing
                            }
                        }, perform: {})

                        // Cross-lapped 4-blade brushed-steel ruler frame with protruding ends & 8 slotted steel screws
                        CrossLappedSteelEaselFrame(bladeThickness: bladeThickness, overhang: overhang)
                            .allowsHitTesting(false)
                    }
                    .aspectRatio(format.ratio, contentMode: .fit)
                    .frame(maxWidth: geo.size.width - 14, maxHeight: geo.size.height - 6)

                    if let statusBanner {
                        Text(statusBanner)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(SculptedKeyBackground(cornerRadius: 16))
                            .overlay(Capsule().stroke(PlataColors.crimsonAccent.opacity(0.75), lineWidth: 0.9))
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            .frame(maxHeight: .infinity, alignment: .top)
                            .padding(.top, 4)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // Quiet frameless easel format, 1:1 loupe & border strip right above the aluminum bench
            HStack(spacing: 2) {
                ForEach(EaselFormat.allCases) { f in
                    let isOn = format == f
                    Button {
                        HapticEngine.shared.switchSnap()
                        SoundEngine.shared.playSwitchSnap()
                        withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                            format = f
                        }
                    } label: {
                        Text(f.rawValue)
                            .font(.system(size: 10.5, weight: isOn ? .bold : .regular, design: .monospaced))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(isOn ? Color.white : PlataColors.dimEngraving)
                            .padding(.horizontal, 5.5)
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 4)

                // Quick 1:1 Optical Grain Loupe toggle (matches physical darkroom grain focuser)
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playFilterClick()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        if zoom > 1.05 {
                            zoom = 1.0
                            pan = .zero
                        } else {
                            zoom = 2.2
                            pan = .zero
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "scope")
                            .font(.system(size: 10, weight: .semibold))
                        Text("1:1")
                            .font(.system(size: 10.5, weight: zoom > 1.05 ? .bold : .medium, design: .monospaced))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(zoom > 1.05 ? PlataColors.crimsonAccent : PlataColors.dimEngraving)
                    .padding(.horizontal, 6)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换 1 比 1 颗粒微距放大镜")

                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    showZoneMap.toggle()
                    showStatus(showZoneMap ? "亚当斯 Zone 0–X 六阶区域透视 · ON" : "区域透视 · OFF")
                } label: {
                    Text("Z")
                        .font(.system(size: 10.5, weight: showZoneMap ? .bold : .medium, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(showZoneMap ? Color(red: 1.0, green: 0.84, blue: 0.04) : PlataColors.dimEngraving)
                        .padding(.horizontal, 5)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换亚当斯区域曝光透视")

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    exportPreset = exportPreset.next()
                    showStatus("冲印规格 · \(exportPreset.rawValue) (\(exportPreset.longEdge)px)")
                } label: {
                    Text(exportPreset.rawValue)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(exportPreset == .archiveFull ? PlataColors.satinSilverLight : Color(red: 1.0, green: 0.84, blue: 0.04))
                        .padding(.horizontal, 4.5)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换冲印导出规格")

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        let nextMat = params.effectiveMatStyle.next()
                        params.matStyle = nextMat
                        params.addDarkroomBorder = (nextMat != .fullBleed)
                    }
                    showStatus("装裱 · \(params.effectiveMatStyle.localizedTitle)")
                } label: {
                    Text(params.effectiveMatStyle.rawValue)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(params.effectiveMatStyle != .fullBleed ? PlataColors.crimsonReadout : PlataColors.dimEngraving)
                        .padding(.horizontal, 5)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换装裱方式：满幅、博物馆卡纸或手工锉边黑框")
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - Bottom Pure Mechanical Sculpted Anodized Aluminum Bench Console

    private var mechanicalControlDeck: some View {
        VStack(spacing: 11) {
            // Row 0: Machined Film Emulsion Selector + Optical Contrast Filter Cycler + 3 Custom Memory Presets (M1 / M2 / M3)
            HStack(spacing: 8) {
                // Film Stock Re-Develop Cartridge Slot
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    showFilmCatalog = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "film")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(PlataColors.satinSilverMid)
                        Text(baseStock.code)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(PlataColors.dimEngraving)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(SculptedKeyBackground(cornerRadius: 8))
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(MachinedButtonStyle())
                .accessibilityLabel("更换暗房胶卷乳剂 \(baseStock.code)")

                // Enlarger Optical Contrast Filter Cycler (OFF / Y2 / O2 / R25 / G11)
                Button {
                    let all = OpticalColorFilter.allCases
                    let idx = all.firstIndex(of: filter) ?? 0
                    let next = all[(idx + 1) % all.count]
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        filter = next
                        activeMemorySlot = nil
                    }
                    showStatus("滤色镜 · \(next.localizedTitle)")
                } label: {
                    HStack(spacing: 5) {
                        OpticalGlassLensBead(filter: filter, diameter: 13)
                        Text(filter.rawValue)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(filter == .off ? PlataColors.engravedLabel : .white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 34)
                    .background(SculptedKeyBackground(cornerRadius: 8))
                    .frame(minHeight: 40)
                    .contentShape(Rectangle())
                }
                .buttonStyle(MachinedButtonStyle())
                .accessibilityLabel("切换光学滤色镜，当前 \(filter.localizedTitle)")

                // Darkroom Chemical Process Cycler (STD / 2-BATH / 2-TRAY / SPLIT)
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        params.chemistryMode = params.chemistryMode.next()
                        activeMemorySlot = nil
                    }
                    showStatus(params.chemistryMode.localizedTitle)
                } label: {
                    Text(params.chemistryMode.shortZh)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(
                            params.chemistryMode == .standard
                                ? PlataColors.engravedLabel
                                : Color(red: 1.0, green: 0.84, blue: 0.04)
                        )
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .frame(height: 34)
                        .background(
                            SculptedKeyBackground(
                                cornerRadius: 8,
                                isDepressed: params.chemistryMode != .standard,
                                isCrimsonAccented: false
                            )
                        )
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(MachinedButtonStyle())
                .accessibilityLabel("切换暗房化学工艺，当前 \(params.chemistryMode.localizedTitle)")

                Spacer(minLength: 2)

                // 3 Persisted Hardware Custom Memory Presets (M1 / M2 / M3)
                // Tap empty -> save current; Tap saved -> load; Long-press -> overwrite with current setup.
                HStack(spacing: 4) {
                    ForEach(1...3, id: \.self) { slotIdx in
                        let saved = memoryStore.slot(slotIdx)
                        let isSelected = activeMemorySlot == slotIdx && saved != nil
                        HStack(spacing: 3.5) {
                            Circle()
                                .fill(
                                    saved != nil
                                        ? (isSelected ? PlataColors.crimsonAccent : PlataColors.crimsonAccent.opacity(0.62))
                                        : Color.white.opacity(0.14)
                                )
                                .frame(width: 4.5, height: 4.5)
                                .shadow(color: isSelected ? PlataColors.crimsonAccent.opacity(0.85) : .clear, radius: 3)
                            Text("M\(slotIdx)")
                                .font(.system(size: 10, weight: saved != nil ? .bold : .medium, design: .monospaced))
                                .foregroundStyle(
                                    isSelected
                                        ? Color(red: 248.0 / 255.0, green: 234.0 / 255.0, blue: 198.0 / 255.0)
                                        : (saved != nil ? .white : PlataColors.dimEngraving)
                                )
                        }
                        .frame(width: 40, height: 32)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: isSelected
                                            ? [Color(white: 0.08), Color(white: 0.14)]
                                            : [Color(white: 0.21), Color(white: 0.11)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(
                                    isSelected
                                        ? Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0).opacity(0.88)
                                        : Color.white.opacity(saved != nil ? 0.18 : 0.08),
                                    lineWidth: isSelected ? 1.2 : 0.7
                                )
                        }
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            handleMemorySlotTap(slotIdx)
                        }
                        .onLongPressGesture(minimumDuration: 0.42) {
                            handleMemorySlotOverwrite(slotIdx)
                        }
                        .accessibilityLabel(
                            saved != nil
                                ? "暗房预设 M\(slotIdx) \(saved!.stockCode)，轻点套用，长按覆盖"
                                : "空暗房预设槽 M\(slotIdx)，轻点存入当前参数"
                        )
                    }
                }
                .padding(.horizontal, 4)
                .cncRecessedWell(cornerRadius: 10)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            // Row 1: Full-Width 1×4 Milled Soft-Touch Selector Keys (HIGHLIGHTS / SHADOWS / GRADE / GRAIN)
            VStack(spacing: 5) {
                HStack(spacing: 0) {
                    ForEach(DarkroomDialKey.allCases) { key in
                        let selected = activeKey == key
                        Text(key.rawValue)
                            .font(.system(size: 8.5, weight: selected ? .bold : .medium, design: .monospaced))
                            .foregroundStyle(selected ? Color.white : PlataColors.dimEngraving)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 4)

                HStack(spacing: 7) {
                    ForEach(DarkroomDialKey.allCases) { key in
                        let selected = activeKey == key
                        let val = valueFor(key)
                        Button {
                            HapticEngine.shared.keyClick()
                            SoundEngine.shared.playFilterClick()
                            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                activeKey = key
                            }
                        } label: {
                            ZStack(alignment: .topTrailing) {
                                VStack(spacing: 1.5) {
                                    Text(key.chineseLabel)
                                        .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? Color.white : PlataColors.dimEngraving)
                                    Text(String(format: "%+.1f", val))
                                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(selected ? Color(red: 248.0 / 255.0, green: 234.0 / 255.0, blue: 198.0 / 255.0) : PlataColors.satinSilverMid)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)

                                // Subtle 5px amber modified-parameter dot (replaces noisy text badges)
                                if abs(val) > 0.05 {
                                    Circle()
                                        .fill(Color(red: 1.0, green: 0.84, blue: 0.04))
                                        .frame(width: 5, height: 5)
                                        .padding(.top, 5)
                                        .padding(.trailing, 5)
                                }
                            }
                            .background {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: selected
                                                ? [Color(white: 0.08), Color(white: 0.14)]
                                                : [Color(white: 0.22), Color(white: 0.11)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(
                                        selected
                                            ? Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0).opacity(0.92)
                                            : Color.white.opacity(0.14),
                                        lineWidth: selected ? 1.5 : 0.75
                                    )
                            }
                            .shadow(
                                color: selected
                                    ? Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0).opacity(0.32)
                                    : Color.black.opacity(0.70),
                                radius: selected ? 6 : 3,
                                y: selected ? 0 : 2
                            )
                            .offset(y: selected ? 0.8 : 0)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(key.chineseLabel) \(key.rawValue)")
                        .accessibilityValue(String(format: "%+.1f", val))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(4)
                .cncRecessedWell(cornerRadius: 11)
            }
            .padding(.horizontal, 16)

            // Row 2: Full-Width Engraved Scale + Millimeter Sub-Ticks + Deep Track + 3D Diamond-Knurled Silver Thumb
            PrecisionVernierSlider(value: activeBinding, label: activeKey.chineseLabel)
                .padding(.horizontal, 16)

            // Row 3: 3-Position Physical Sliding Silver Toning Switch | Recessed SAVE RECIPE Pill | Brushed Silver Crimson-Ringed EXPOSE Plunger
            HStack(alignment: .center, spacing: 10) {
                physicalSlidingToningSwitch

                Spacer(minLength: 4)

                // Recessed Matte-Black Pill SAVE RECIPE Button
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    if storeManager.isDarkroomUnlocked {
                        showSaveRecipeAlert = true
                    } else {
                        showPaywall = true
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text("SAVE")
                        Text("RECIPE")
                    }
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .frame(width: 82, height: 42)
                    .background(SculptedKeyBackground(cornerRadius: 21))
                    .padding(3)
                    .cncRecessedWell(cornerRadius: 24)
                }
                .buttonStyle(MachinedButtonStyle())

                Spacer(minLength: 4)

                // Sculpted Brushed-Silver Circular EXPOSE Plunger with Glowing Crimson Inner Ring
                Button {
                    triggerDarkroomPrint()
                } label: {
                    ZStack {
                        // Deeply milled outer socket
                        Circle()
                            .fill(Color(white: 0.04))
                            .frame(width: 68, height: 68)
                            .overlay {
                                Circle()
                                    .stroke(
                                        LinearGradient(
                                            colors: [Color.black.opacity(0.95), Color.white.opacity(0.26)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1.5
                                    )
                            }

                        // Outer brushed silver aluminum rim
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.94), Color(white: 0.54), Color(white: 0.80)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 62, height: 62)
                            .shadow(color: .black.opacity(0.85), radius: 5, y: 3)

                        // Glowing crimson exposure indicator ring recessed inside silver bezel
                        Circle()
                            .stroke(
                                Color(red: 235.0 / 255.0, green: 36.0 / 255.0, blue: 44.0 / 255.0),
                                lineWidth: isExposing ? 4.2 : 3.2
                            )
                            .frame(width: 50, height: 50)
                            .shadow(color: PlataColors.crimsonAccent.opacity(isExposing ? 0.95 : 0.72), radius: isExposing ? 9 : 5)

                        // Brushed satin silver center plunger cap
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.84), Color(white: 0.56), Color(white: 0.72)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 43, height: 43)
                            .overlay(Circle().stroke(Color.white.opacity(0.45), lineWidth: 0.8))

                        Text(isExposing ? "..." : "EXPOSE")
                            .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                            .tracking(0.5)
                            .foregroundStyle(Color(white: 0.10))
                    }
                }
                .buttonStyle(MachinedShutterButtonStyle())
                .disabled(isExposing)
                .accessibilityLabel("曝光冲印并保存至相册")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .background(AnodizedDeckBackground(topHairline: true))
    }

    // MARK: - 3-Position Physical Sliding Brushed-Silver Mechanical Toning Switch

    private var physicalSlidingToningSwitch: some View {
        let idx: CGFloat = {
            switch params.toning {
            case .silver:   return 0
            case .selenium: return 1
            case .warm:     return 2
            }
        }()

        return VStack(spacing: 4) {
            Text(params.toning.rawValue)
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .tracking(1.0)
                .foregroundStyle(PlataColors.engravedLabel)

            // Deep milled horizontal pill trough with chunky brushed-silver sliding thumb lever
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.clear)
                    .frame(width: 112, height: 32)
                    .cncRecessedWell(cornerRadius: 16)

                // 3 tap zones (Silver | Selenium | Warm)
                HStack(spacing: 0) {
                    ForEach(PaperToning.allCases) { tone in
                        Button {
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                            withAnimation(PlataMotion.resolve(PlataMotion.detentSlide, reduceMotion: reduceMotion)) {
                                params.toning = tone
                            }
                        } label: {
                            Color.clear
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("相纸调色 \(tone.localizedTitle)")
                        .accessibilityAddTraits(params.toning == tone ? .isSelected : [])
                    }
                }
                .frame(width: 112, height: 40)

                // 3D Sculpted Vertical-Ridged Brushed Silver Sliding Actuator
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(white: 0.56), Color(white: 0.94), Color(white: 0.68), Color(white: 0.42)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 38, height: 26)
                    .overlay {
                        // Tactile center ridge grip lines
                        HStack(spacing: 3) {
                            ForEach(0..<3, id: \.self) { _ in
                                Rectangle()
                                    .fill(Color.black.opacity(0.42))
                                    .frame(width: 1.1, height: 14)
                                    .overlay(alignment: .trailing) {
                                        Rectangle().fill(Color.white.opacity(0.5)).frame(width: 0.6)
                                    }
                            }
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.55), lineWidth: 0.8)
                    }
                    .shadow(color: .black.opacity(0.85), radius: 4, y: 2)
                    .offset(x: 3 + idx * 34)
                    .allowsHitTesting(false)
            }
            .frame(width: 112, height: 34)

            HStack(spacing: 10) {
                ForEach(PaperToning.allCases) { tone in
                    Text(tone.localizedTitle)
                        .font(.system(size: 9.5, weight: params.toning == tone ? .bold : .regular))
                        .foregroundStyle(params.toning == tone ? PlataColors.satinSilverLight : PlataColors.dimEngraving)
                }
            }
        }
    }

    private func handleMemorySlotTap(_ slotIdx: Int) {
        if let saved = memoryStore.slot(slotIdx) {
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            if let matchedStock = recipeStore.stocks.first(where: { $0.id == saved.stockId }) {
                baseStock = matchedStock
            }
            filter = saved.filter
            params = saved.params
            activeMemorySlot = slotIdx
            LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Recalled memory preset M\(slotIdx) (\(saved.stockCode), \(saved.filter.rawValue))")
            showStatus("已套用 M\(slotIdx) · \(saved.stockCode) · \(saved.filter.rawValue)")
        } else {
            handleMemorySlotOverwrite(slotIdx)
        }
    }

    private func handleMemorySlotOverwrite(_ slotIdx: Int) {
        HapticEngine.shared.filmLoadConfirm()
        SoundEngine.shared.playFilmLoad()
        memoryStore.save(slotIndex: slotIdx, stock: baseStock, filter: filter, params: params)
        activeMemorySlot = slotIdx
        LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Saved memory preset M\(slotIdx) (\(baseStock.code), \(filter.rawValue))")
        showStatus("已存入 M\(slotIdx) · \(baseStock.code) · \(filter.rawValue)")
    }

    private func valueFor(_ key: DarkroomDialKey) -> Float {
        switch key {
        case .highlights: return params.highlights
        case .shadows:    return params.shadows
        case .grade:      return params.grade
        case .grain:      return params.grain
        }
    }

    private var activeBinding: Binding<Float> {
        Binding(
            get: { valueFor(activeKey) },
            set: { newVal in
                activeMemorySlot = nil
                switch activeKey {
                case .highlights: params.highlights = newVal
                case .shadows:    params.shadows = newVal
                case .grade:      params.grade = newVal
                case .grain:      params.grain = newVal
                }
            }
        )
    }

    private func triggerDarkroomPrint() {
        guard storeManager.canExportFromDarkroom else {
            showPaywall = true
            return
        }
        HapticEngine.shared.darkroomExposeStart()
        SoundEngine.shared.playDarkroomExpose()
        isExposing = true

        withAnimation(.easeOut(duration: 0.18)) {
            enlargerLampFlare = 0.82
        }

        let snapshotParams = params
        let snapshotFilter = filter
        let snapshotFormat = format
        let snapshotZoom = zoom
        let snapshotPan = pan
        let snapshotImg = sourceImage
        let snapshotSeed = negativeGrainSeed
        let snapshotMaxGain = opticalPrefs.activeMaxAutoGain
        let snapshotSpectral = opticalPrefs.spectralEngineEnabled
        let snapshotPreset = exportPreset
        let snapshotStockCode = baseStock.code
        let started = CFAbsoluteTimeGetCurrent()

        Task {
            try? await Task.sleep(nanoseconds: 580_000_000)

            withAnimation(.easeOut(duration: 0.24)) {
                enlargerLampFlare = 0.28
            }
            if !reduceMotion {
                developingVeilOpacity = 0.22
                withAnimation(.easeOut(duration: 0.42)) {
                    developingVeilOpacity = 0.0
                }
            }

            let config = MonochromeRenderConfig(
                params: snapshotParams,
                filter: snapshotFilter,
                bypassRaw: false,
                zoom: snapshotZoom,
                pan: snapshotPan,
                grainSeed: snapshotSeed,
                maxAutoGain: snapshotMaxGain,
                useSpectralLUT: snapshotSpectral,
                showHighlightZebra: false,
                exportGrainScaleBoost: snapshotPreset.grainScaleBoost
            )
            let printImg = await Task.detached(priority: .userInitiated) {
                MonochromeEngine.shared.renderFinalPrint(
                    source: snapshotImg,
                    format: snapshotFormat,
                    config: config,
                    longEdge: snapshotPreset.longEdge
                )
            }.value

            if let printImg {
                do {
                    let meta = PrintExportMetadata(
                        stockCode: snapshotStockCode,
                        filterCode: snapshotFilter.rawValue,
                        toningCode: snapshotParams.toning.rawValue,
                        preset: snapshotPreset
                    )
                    try await MonochromeEngine.shared.saveToPhotoLibrary(printImg, metadata: meta)
                    storeManager.recordDarkroomPrintUsed()
                    HapticEngine.shared.darkroomExposeComplete()
                    SoundEngine.shared.playDarkroomComplete()
                    let ms = Int(((CFAbsoluteTimeGetCurrent() - started) * 1000).rounded())
                    LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Exposed and saved print (\(snapshotPreset.rawValue) \(snapshotFormat.rawValue), \(snapshotParams.toning.rawValue)) in \(ms)ms")
                    let suffix = storeManager.isDarkroomUnlocked
                        ? "已冲印至相册 · \(snapshotPreset.rawValue)"
                        : "已冲印至相册（剩余免费试印 \(storeManager.remainingFreePrints) 次）"
                    showStatus(suffix)
                } catch {
                    LaunchDiagnosticsLogger.shared.log(category: "Darkroom", level: .error, "Darkroom photo library save failed: \(error.localizedDescription)")
                    showStatus("保存失败：请在系统设置允许相册权限")
                }
            } else {
                LaunchDiagnosticsLogger.shared.log(category: "Darkroom", level: .error, "Darkroom offscreen renderFinalPrint returned nil")
                showStatus("冲印渲染失败，请重试")
            }
            isExposing = false
        }
    }

    private func showStatus(_ msg: String) {
        withAnimation(PlataMotion.resolve(PlataMotion.toastEnter, reduceMotion: reduceMotion)) {
            statusBanner = msg
        }
        Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            await MainActor.run {
                withAnimation(PlataMotion.resolve(PlataMotion.toastExit, reduceMotion: reduceMotion)) {
                    if statusBanner == msg { statusBanner = nil }
                }
            }
        }
    }
}

// MARK: - Cross-Lapped 4-Blade Brushed-Steel Easel Frame with 8 Slotted Steel Screws

private struct CrossLappedSteelEaselFrame: View {
    let bladeThickness: CGFloat
    let overhang: CGFloat

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let bt = bladeThickness
            let ov = overhang

            // Brushed stainless steel gradients
            let hSteel = Gradient(stops: [
                .init(color: Color(white: 0.72), location: 0.0),
                .init(color: Color(white: 0.86), location: 0.25),
                .init(color: Color(white: 0.62), location: 0.65),
                .init(color: Color(white: 0.50), location: 1.0)
            ])
            let vSteel = Gradient(stops: [
                .init(color: Color(white: 0.68), location: 0.0),
                .init(color: Color(white: 0.82), location: 0.30),
                .init(color: Color(white: 0.56), location: 0.75),
                .init(color: Color(white: 0.46), location: 1.0)
            ])

            // 1. Horizontal Top & Bottom Steel Blades (protruding past vertical blades!)
            let topBlade = CGRect(x: 0, y: ov, width: w, height: bt)
            let botBlade = CGRect(x: 0, y: h - ov - bt, width: w, height: bt)
            for rect in [topBlade, botBlade] {
                let path = Path(roundedRect: rect, cornerRadius: 1.5)
                ctx.fill(path, with: .linearGradient(hSteel, startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
                ctx.stroke(path, with: .color(Color.black.opacity(0.65)), lineWidth: 0.8)
            }

            // 2. Vertical Left & Right Steel Blades (overlapping top/bottom with crisp cast shadows!)
            let leftBlade = CGRect(x: ov, y: 0, width: bt, height: h)
            let rightBlade = CGRect(x: w - ov - bt, y: 0, width: bt, height: h)
            for rect in [leftBlade, rightBlade] {
                // Soft shadow cast onto horizontal blades at intersections
                let shadowRect = rect.offsetBy(dx: 1.5, dy: 1.5)
                ctx.fill(Path(roundedRect: shadowRect, cornerRadius: 1.5), with: .color(Color.black.opacity(0.45)))

                let path = Path(roundedRect: rect, cornerRadius: 1.5)
                ctx.fill(path, with: .linearGradient(vSteel, startPoint: CGPoint(x: rect.minX, y: 0), endPoint: CGPoint(x: rect.maxX, y: 0)))
                ctx.stroke(path, with: .color(Color.black.opacity(0.65)), lineWidth: 0.8)
            }

            // 3. Engraved fine millimeter & 5mm ruler ticks along all 4 inner edges
            let innerL = ov + bt
            let innerR = w - ov - bt
            let innerT = ov + bt
            let innerB = h - ov - bt

            var x = innerL + 4
            var idx = 0
            while x < innerR - 4 {
                let len: CGFloat = (idx % 5 == 0) ? 7.0 : 3.8
                var p = Path()
                p.move(to: CGPoint(x: x, y: innerT)); p.addLine(to: CGPoint(x: x, y: innerT - len))
                p.move(to: CGPoint(x: x, y: innerB)); p.addLine(to: CGPoint(x: x, y: innerB + len))
                ctx.stroke(p, with: .color(Color.black.opacity(0.60)), lineWidth: idx % 5 == 0 ? 0.9 : 0.65)
                x += 3.5; idx += 1
            }

            var y = innerT + 4
            idx = 0
            while y < innerB - 4 {
                let len: CGFloat = (idx % 5 == 0) ? 7.0 : 3.8
                var p = Path()
                p.move(to: CGPoint(x: innerL, y: y)); p.addLine(to: CGPoint(x: innerL - len, y: y))
                p.move(to: CGPoint(x: innerR, y: y)); p.addLine(to: CGPoint(x: innerR + len, y: y))
                ctx.stroke(p, with: .color(Color.black.opacity(0.60)), lineWidth: idx % 5 == 0 ? 0.9 : 0.65)
                y += 3.5; idx += 1
            }

            // 4. Eight recessed machined slotted steel screws (4 corners + 4 blade midpoints)
            let screwPoints: [(CGPoint, Double)] = [
                (CGPoint(x: ov + bt * 0.5, y: ov + bt * 0.5), -35),
                (CGPoint(x: w - ov - bt * 0.5, y: ov + bt * 0.5), 42),
                (CGPoint(x: ov + bt * 0.5, y: h - ov - bt * 0.5), 25),
                (CGPoint(x: w - ov - bt * 0.5, y: h - ov - bt * 0.5), -50),
                (CGPoint(x: w * 0.5, y: ov + bt * 0.42), 15),
                (CGPoint(x: w * 0.5, y: h - ov - bt * 0.42), -20),
                (CGPoint(x: ov + bt * 0.42, y: h * 0.5), 68),
                (CGPoint(x: w - ov - bt * 0.42, y: h * 0.5), -62)
            ]

            for (pt, angleDeg) in screwPoints {
                let r: CGFloat = 4.2
                let screwRect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                ctx.fill(
                    Path(ellipseIn: screwRect),
                    with: .radialGradient(
                        Gradient(colors: [Color(white: 0.90), Color(white: 0.50), Color(white: 0.25)]),
                        center: CGPoint(x: pt.x - 1.2, y: pt.y - 1.2),
                        startRadius: 0.4,
                        endRadius: r * 1.2
                    )
                )
                ctx.stroke(Path(ellipseIn: screwRect), with: .color(Color.black.opacity(0.75)), lineWidth: 0.8)

                let rad = angleDeg * Double.pi / 180.0
                let dx = cos(rad) * (r * 0.72)
                let dy = sin(rad) * (r * 0.72)
                var slot = Path()
                slot.move(to: CGPoint(x: pt.x - dx, y: pt.y - dy))
                slot.addLine(to: CGPoint(x: pt.x + dx, y: pt.y + dy))
                ctx.stroke(slot, with: .color(Color.black.opacity(0.82)), lineWidth: 1.1)
            }
        }
        .drawingGroup()
    }
}

// MARK: - Full-Width Sculpted Vernier Slider (-5 .. +5) with Fine Sub-Ticks & Curved Diamond-Knurled Silver Thumb

private struct PrecisionVernierSlider: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var value: Float
    let label: String

    @State private var dragStartValue: Float?
    @State private var lastTickIndex: Int = 0
    @State private var wasAtZero: Bool = false
    @State private var boundaryRubberOffset: CGFloat = 0

    var body: some View {
        VStack(spacing: 4) {
            // Engraved -5 to +5 numbers + fine millimeter sub-ticks right above the milled track
            VStack(spacing: 2) {
                HStack(spacing: 0) {
                    ForEach(-5...5, id: \.self) { num in
                        let isNear = Int(value.rounded()) == num
                        Text(num > 0 ? "+\(num)" : "\(num)")
                            .font(.system(size: 10, weight: (isNear || num == 0) ? .bold : .regular, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(
                                num == 0
                                    ? PlataColors.crimsonReadout
                                    : (isNear ? Color.white : PlataColors.dimEngraving)
                            )
                            .frame(maxWidth: .infinity)
                    }
                }

                // Precision engraved vernier ruler sub-ticks
                Canvas { ctx, size in
                    let total = 50
                    for i in 0...total {
                        let x = 14 + (CGFloat(i) / CGFloat(total)) * (size.width - 28)
                        let isMajor = (i % 5 == 0)
                        let isZero = (i == total / 2)
                        let h: CGFloat = isZero ? 6.5 : (isMajor ? 5.0 : 2.8)
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: size.height - h))
                        p.addLine(to: CGPoint(x: x, y: size.height))
                        ctx.stroke(
                            p,
                            with: .color(isZero ? PlataColors.crimsonAccent : Color.white.opacity(isMajor ? 0.55 : 0.25)),
                            lineWidth: isZero ? 1.3 : (isMajor ? 0.9 : 0.6)
                        )
                    }
                }
                .frame(height: 7)
            }

            GeometryReader { geo in
                let thumbW: CGFloat = 48
                let trackW = max(geo.size.width - thumbW, 1)
                let normalized = CGFloat((value + 5.0) / 10.0)
                let thumbX = normalized * trackW + boundaryRubberOffset
                let isZero = abs(value) < 0.05

                ZStack(alignment: .leading) {
                    // Deeply milled horizontal black channel
                    Capsule()
                        .fill(Color.clear)
                        .frame(height: 11)
                        .cncRecessedWell(cornerRadius: 5.5)

                    // Center zero crimson notch mark inside channel
                    Rectangle()
                        .fill(PlataColors.crimsonAccent.opacity(isZero ? 1.0 : 0.72))
                        .frame(width: isZero ? 2.0 : 1.3, height: 11)
                        .offset(x: geo.size.width * 0.5 - 1.0)

                    // 3D Sculpted Curved Silver Thumb Cap with Diamond-Knurled Center Grip
                    HStack(spacing: 0) {
                        // Left curved satin-silver shoulder
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(LinearGradient(colors: [Color(white: 0.92), Color(white: 0.58)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 11, height: 24)
                            .offset(x: 4)

                        // Center diamond-knurled machined steel grip
                        DiamondKnurledRoller(scrollOffset: 0)
                            .frame(width: 26, height: 24)
                            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .stroke(Color.black.opacity(0.45), lineWidth: 0.8)
                            )

                        // Right curved satin-silver shoulder
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(LinearGradient(colors: [Color(white: 0.88), Color(white: 0.52)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 11, height: 24)
                            .offset(x: -4)
                    }
                    .frame(width: thumbW, height: 24)
                    .clipShape(Capsule())
                    .overlay {
                        Capsule()
                            .stroke(
                                isZero ? PlataColors.crimsonAccent.opacity(0.85) : Color.white.opacity(0.65),
                                lineWidth: 0.9
                            )
                    }
                    .shadow(color: .black.opacity(0.85), radius: 4, y: 2.5)
                    .offset(x: thumbX)
                }
                .frame(height: 38)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if dragStartValue == nil {
                                dragStartValue = value
                                wasAtZero = abs(value) < 0.05
                                lastTickIndex = Int((value * 2.0).rounded())
                            }
                            let start = dragStartValue ?? value
                            let rawNext = start + Float((gesture.translation.width / trackW) * 10.0)

                            if !reduceMotion {
                                if rawNext < -5.0 {
                                    let overshoot = CGFloat(rawNext + 5.0) * 14
                                    boundaryRubberOffset = max(-5, PlataMotion.rubberBand(overshoot: overshoot, dimension: 24))
                                } else if rawNext > 5.0 {
                                    let overshoot = CGFloat(rawNext - 5.0) * 14
                                    boundaryRubberOffset = min(5, PlataMotion.rubberBand(overshoot: overshoot, dimension: 24))
                                } else {
                                    boundaryRubberOffset = 0
                                }
                            }

                            var clamped = min(max(rawNext, -5.0), 5.0)

                            if abs(clamped) <= 0.18 {
                                clamped = 0.0
                                if !wasAtZero {
                                    wasAtZero = true
                                    lastTickIndex = 0
                                    HapticEngine.shared.vernierZeroDetent()
                                    SoundEngine.shared.playVernierZero()
                                }
                            } else {
                                wasAtZero = false
                                let tick = Int((clamped * 2.0).rounded())
                                if tick != lastTickIndex {
                                    lastTickIndex = tick
                                    HapticEngine.shared.dialTick()
                                    SoundEngine.shared.playDetentTick()
                                }
                            }
                            value = (clamped * 10).rounded() / 10
                        }
                        .onEnded { _ in
                            dragStartValue = nil
                            withAnimation(PlataMotion.resolve(PlataMotion.snapSettle, reduceMotion: reduceMotion)) {
                                boundaryRubberOffset = 0
                            }
                        }
                )
                .onTapGesture(count: 2) {
                    HapticEngine.shared.vernierZeroDetent()
                    SoundEngine.shared.playVernierZero()
                    withAnimation(PlataMotion.resolve(PlataMotion.snapSettle, reduceMotion: reduceMotion)) {
                        value = 0.0
                    }
                }
            }
            .frame(height: 38)
        }
        .accessibilityElement()
        .accessibilityLabel("\(label) 游标调节尺")
        .accessibilityValue(String(format: "%+.1f", value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(5.0, ((value + 0.5) * 10).rounded() / 10)
            case .decrement: value = max(-5.0, ((value - 0.5) * 10).rounded() / 10)
            @unknown default: break
            }
            HapticEngine.shared.dialTick()
        }
    }
}

private struct TrapezoidCone: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.width * 0.31, y: 0))
        p.addLine(to: CGPoint(x: rect.width * 0.69, y: 0))
        p.addLine(to: CGPoint(x: rect.width, y: rect.height))
        p.addLine(to: CGPoint(x: 0, y: rect.height))
        p.closeSubpath()
        return p
    }
}
