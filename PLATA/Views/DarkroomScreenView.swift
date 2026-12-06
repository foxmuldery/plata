import PhotosUI
import StoreKit
import SwiftUI

enum DarkroomDialKey: String, CaseIterable, Identifiable {
    case highlights = "HIGHLIGHTS"
    case shadows    = "SHADOWS"
    case grade      = "GRADE"
    case grain      = "GRAIN"

    var id: String { rawValue }

    var chineseLabel: String {
        switch self {
        case .highlights: return PlataL10n.translate("高光")
        case .shadows:    return PlataL10n.translate("低光")
        case .grade:      return PlataL10n.translate("反差")
        case .grain:      return PlataL10n.translate("颗粒")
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

    func clear(_ slotIndex: Int) {
        slots.removeValue(forKey: slotIndex)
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
    @Environment(\.requestReview) private var requestReview
    @EnvironmentObject private var recipeStore: RecipeStore
    @EnvironmentObject private var storeManager: StoreManager
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared
    @ObservedObject private var memoryStore = DarkroomMemoryStore.shared

    @State var sourceImage: UIImage
    @State var baseStock: FilmStock
    @State var filter: OpticalColorFilter
    @State var format: EaselFormat
    @State private var params: DarkroomRecipeParams

    @State private var activeKey: DarkroomDialKey = .shadows
    @State private var activeMemorySlot: Int? = nil
    @State private var inspectingMemorySlot: Int? = nil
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

    // v1.4.5 Physical Linear-Domain Local Dodge & Burn (局部加减光)
    @State private var isDodgeBurnActive: Bool = false
    @State private var dbAction: DodgeBurnAction = .burn
    @State private var dbTool: DodgeBurnTool = .wand
    @State private var dbEdgeLock: Bool = true
    @State private var dbSixthStops: Int = 4          // 1..12 -> 1/6 EV .. 2.0 EV (default 4/6 EV = 0.67 stop)
    @State private var dbWandSizeIndex: Int = 1       // 0: 小(0.08), 1: 中(0.14), 2: 大(0.24)
    @State private var dbPrimitives: [DodgeBurnPrimitive] = []
    @State private var nextStrokeGroupId: Int = 1
    @State private var activeStrokeGroupId: Int = 0
    @State private var activeStrokeSeedLogLuma: Float = 0.0
    @State private var activeDragPrimitiveId: UUID? = nil
    @State private var lastWandUV: SIMD2<Float>? = nil
    @State private var isPaintingDB: Bool = false
    @State private var pinDBMaskOverlay: Bool = false

    @State private var pickerItem: PhotosPickerItem?
    @State private var showFilmCatalog: Bool = false
    @State private var showRecipeShareSheet: Bool = false
    @State private var recipeCardPreviewImage: UIImage?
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
        #if DEBUG
        if ProcessInfo.processInfo.environment["PLATA_LAUNCH_DARKROOM_DB"] == "1" {
            _isDodgeBurnActive = State(initialValue: true)
            _pinDBMaskOverlay = State(initialValue: true)
            _dbPrimitives = State(initialValue: [
                DodgeBurnPrimitive(
                    strokeGroupId: 1,
                    p0: SIMD2<Float>(0.5, 0.08),
                    p1: SIMD2<Float>(0.5, 0.42),
                    radius: 0.14,
                    deltaEV: -1.0,
                    seedLogLuma: 0.6,
                    tool: .linearGrad,
                    edgeLock: true
                ),
                DodgeBurnPrimitive(
                    strokeGroupId: 2,
                    p0: SIMD2<Float>(0.48, 0.56),
                    p1: SIMD2<Float>(0.68, 0.56),
                    radius: 0.20,
                    deltaEV: 0.67,
                    seedLogLuma: -0.2,
                    tool: .radialCard,
                    edgeLock: true
                )
            ])
        }
        #endif
        self.onBackToCamera = onBackToCamera
    }

    var body: some View {
        GeometryReader { rootGeo in
            let isLandscape = rootGeo.size.width > rootGeo.size.height

            Group {
                if isLandscape {
                    landscapeDarkroomBody(totalWidth: rootGeo.size.width, totalHeight: rootGeo.size.height)
                } else {
                    VStack(spacing: 0) {
                        // Top section: Sculpted Column Enlarger Head + quiet frameless corner controls
                        columnEnlargerHeadSection

                        // Middle section: Cross-lapped 4-blade brushed-steel darkroom easel with 8 slotted screws
                        fourBladeSteelEaselSection
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        // Bottom section: Sculpted top-lit matte-black anodized aluminum darkroom bench console
                        mechanicalControlDeck(isLandscape: false)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // APCA zero-hue deep charcoal (#111111) prevents astigmatism halation & simultaneous-contrast shadow crush
            .background(Color(white: 0.067).ignoresSafeArea())
            .overlay {
                if let slotIdx = inspectingMemorySlot {
                    memorySlotModalOverlay(slotIdx: slotIdx)
                }
            }
        }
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
                        dbPrimitives = []
                        isPaintingDB = false
                        activeDragPrimitiveId = nil
                        lastWandUV = nil
                        HapticEngine.shared.filmLoadConfirm()
                        SoundEngine.shared.playFilmLoad()
                        LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Imported external negative into darkroom")
                        showStatus(l10n.tr("已载入新底片"))
                    }
                }
            }
        }
        .sheet(isPresented: $showRecipeShareSheet) {
            RecipeShareSheet(
                baseStock: baseStock,
                activeFilter: filter,
                params: params,
                previewPrint: recipeCardPreviewImage,
                onRecipeSaved: { created in
                    LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Saved custom darkroom recipe: \(created.code)")
                    showStatus(l10n.trf("已存为默认配方「%@」", created.code))
                    if storeManager.shouldRequestGentleReview(isCustomRecipeSave: true) {
                        storeManager.markGentleReviewRequested()
                        requestReview()
                    }
                }
            )
            .environmentObject(recipeStore)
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
                    showStatus(l10n.trf("已换卷重洗 · %@", selected.code))
                }
            )
            .environmentObject(recipeStore)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Bespoke Landscape Silver-Gelatin Darkroom Workbench (Left Huge Easel | Right Anodized Bench)

    private func landscapeDarkroomBody(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
        let rightConsoleWidth = min(max(totalWidth * 0.49, 368), 400)
        return HStack(spacing: 0) {
            // Left Stage: Compact Enlarger Lamp Halo Header + Huge 4-Blade Steel Easel + Single-Line Format/D&B Strip
            VStack(spacing: 0) {
                landscapeCompactEnlargerHeader

                fourBladeSteelEaselSection
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right Stage: Sculpted Anodized Aluminum Mechanical Bench Console (vertical-centered, edge-to-edge aluminum bleed)
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    mechanicalControlDeck(isLandscape: true)
                        .frame(maxWidth: .infinity)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: totalHeight)
            }
            .frame(width: rightConsoleWidth)
            .frame(maxHeight: .infinity)
            .background(
                AnodizedDeckBackground(topHairline: false)
                    .ignoresSafeArea(edges: [.trailing, .top, .bottom])
            )
            .overlay(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.14)).frame(width: 0.8)
            }
        }
    }

    private var landscapeCompactEnlargerHeader: some View {
        HStack {
            Button {
                HapticEngine.shared.keyClick()
                SoundEngine.shared.playFilterClick()
                onBackToCamera()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text(l10n.t(.cameraBack))
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                .frame(minWidth: 52, minHeight: 36, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            // Compact machined enlarger aperture & glowing warm-white ring
            HStack(spacing: 8) {
                Capsule()
                    .stroke(
                        Color(red: 252.0 / 255.0, green: 248.0 / 255.0, blue: 238.0 / 255.0),
                        lineWidth: isExposing ? 2.6 : 1.8
                    )
                    .frame(width: 48, height: 7)
                    .shadow(color: Color.white.opacity(isExposing ? 0.95 : 0.55), radius: isExposing ? 9 : 4)

                Text("35mm · B&W")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(PlataColors.satinSilverMid)
            }

            Spacer()

            let importLabel = l10n.t(.importPhoto)
            PhotosPicker(selection: $pickerItem, matching: .images) {
                HStack(spacing: 4) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 11.5))
                    Text(importLabel)
                        .font(.system(size: 11.5, weight: .medium))
                }
                .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                .frame(minWidth: 52, minHeight: 36, alignment: .trailing)
                .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 36)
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
                        Text(l10n.t(.cameraBack))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                    .frame(minWidth: 56, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(l10n.t(.cameraBack))

                Spacer()

                let importLabel = l10n.t(.importPhoto)
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 12))
                        Text(importLabel)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
                    .frame(minWidth: 56, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(l10n.t(.importPhoto))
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
                                    showZoneMap: showZoneMap,
                                    dodgeBurnPrimitives: dbPrimitives,
                                    showDodgeBurnMask: (isPaintingDB || pinDBMaskOverlay) && !dbPrimitives.isEmpty
                                )
                            )

                            // v1.4.5 Single-Finger Physical Linear Dodge & Burn Touch Capture Overlay
                            if isDodgeBurnActive {
                                GeometryReader { photoGeo in
                                    Color.clear
                                        .contentShape(Rectangle())
                                        .gesture(
                                            DragGesture(minimumDistance: 0)
                                                .onChanged { value in
                                                    handleDodgeBurnDragChanged(
                                                        location: value.location,
                                                        viewSize: photoGeo.size
                                                    )
                                                }
                                                .onEnded { _ in
                                                    handleDodgeBurnDragEnded()
                                                }
                                        )
                                }

                                // Subtle darkroom safelight HUD badge inside top-right corner of easel
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(dbAction == .burn ? PlataColors.crimsonAccent : Color(red: 0.28, green: 0.66, blue: 0.96))
                                        .frame(width: 5, height: 5)
                                    Text("\(dbAction.labelZh) \(dbAction == .burn ? "-" : "+")\(dbSixthStops)/6 · \(dbTool.labelZh)")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.white.opacity(0.92))
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .stroke(
                                            (dbAction == .burn ? PlataColors.crimsonAccent : Color(red: 0.28, green: 0.66, blue: 0.96)).opacity(0.55),
                                            lineWidth: 0.7
                                        )
                                )
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                                .padding(.top, 8)
                                .padding(.trailing, 8)
                                .allowsHitTesting(false)
                            }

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
                                    showStatus(l10n.tr("已切至 Y2 黄镜 · 适配正色乳剂"))
                                } label: {
                                    HStack(spacing: 5) {
                                        Circle()
                                            .fill(Color(red: 0.96, green: 0.64, blue: 0.14))
                                            .frame(width: 5.5, height: 5.5)
                                        Text("OPTICAL BLOCK · Y2")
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
                                    showStatus(l10n.tr("已复位构图"))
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
                                    guard !isDodgeBurnActive, zoom > 1.01 else { return }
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
                            guard !isDodgeBurnActive else { return }
                            HapticEngine.shared.keyClick()
                            SoundEngine.shared.playFilterClick()
                            if zoom > 1.05 || abs(pan.x) > 0.001 || abs(pan.y) > 0.001 {
                                withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                    zoom = 1.0
                                    pan = .zero
                                }
                                showStatus(l10n.tr("已复位构图 · FIT"))
                            } else {
                                withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                    zoom = 2.2
                                    pan = .zero
                                }
                                showStatus("1:1 GRAIN · 2.2×")
                            }
                        }
                        .onLongPressGesture(minimumDuration: 0.22, pressing: { pressing in
                            guard !isDodgeBurnActive else { return }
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
                            .padding(.horizontal, 4.5)
                            .frame(minHeight: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer(minLength: 2)

                // v1.4.5 Physical Linear Local Dodge & Burn Workbench Toggle
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        isDodgeBurnActive.toggle()
                        if !isDodgeBurnActive {
                            isPaintingDB = false
                            pinDBMaskOverlay = false
                        }
                    }
                    showStatus(isDodgeBurnActive ? l10n.tr("DODGE & BURN · 物理线性加减光") : l10n.tr("返回暗房"))
                } label: {
                    let isDBLit = isDodgeBurnActive || !dbPrimitives.isEmpty
                    let dbTint: Color = isDodgeBurnActive
                        ? PlataColors.crimsonReadout
                        : (!dbPrimitives.isEmpty ? Color(red: 1.0, green: 0.84, blue: 0.04) : PlataColors.dimEngraving)
                    HStack(spacing: 3) {
                        if isDBLit {
                            Circle()
                                .fill(isDodgeBurnActive ? PlataColors.crimsonAccent : Color(red: 1.0, green: 0.84, blue: 0.04))
                                .frame(width: 4.5, height: 4.5)
                        }
                        Text(l10n.tr("加减"))
                            .font(.system(size: 10.5, weight: isDBLit ? .bold : .medium, design: .monospaced))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(dbTint)
                    .padding(.horizontal, 5)
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换局部加减光工作台")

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
                    showStatus(showZoneMap ? l10n.tr("亚当斯 Zone 0–X 六阶区域透视 · ON") : l10n.tr("区域透视 · OFF"))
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
                    showStatus("\(exportPreset.localizedLabel) (\(exportPreset.longEdge)px)")
                } label: {
                    Text(exportPreset == .social1440 ? "1440" : exportPreset.localizedLabel)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(exportPreset == .archiveFull ? PlataColors.satinSilverLight : Color(red: 1.0, green: 0.84, blue: 0.04))
                        .padding(.horizontal, 3.5)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("切换冲印导出规格")

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    opticalPrefs.dualCardExportEnabled.toggle()
                    showStatus(
                        opticalPrefs.dualCardExportEnabled
                            ? l10n.tr("双图流已开启 · 冲印将附带离线暗房配方卡")
                            : l10n.tr("纯单图模式 · 仅导出零水印洁净成片")
                    )
                } label: {
                    Text(opticalPrefs.dualCardExportEnabled ? "\(l10n.t(.dualCard))●" : l10n.t(.dualCard))
                        .font(.system(size: 10, weight: opticalPrefs.dualCardExportEnabled ? .bold : .medium, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(opticalPrefs.dualCardExportEnabled ? Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0) : PlataColors.dimEngraving)
                        .padding(.horizontal, 4.5)
                        .frame(minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("小红书一键双图流开关")
                .accessibilityValue(opticalPrefs.dualCardExportEnabled ? "开启，附带暗房配方卡" : "关闭，仅导洁净单图")

                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        let nextMat = params.effectiveMatStyle.next()
                        params.matStyle = nextMat
                        params.addDarkroomBorder = (nextMat != .fullBleed)
                    }
                    showStatus("\(l10n.tr("装裱")) · \(params.effectiveMatStyle.localizedTitle)")
                } label: {
                    Text(params.effectiveMatStyle.shortZh)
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

    private func mechanicalControlDeck(isLandscape: Bool) -> some View {
        let hPad: CGFloat = isLandscape ? 12 : 16
        let memSlotW: CGFloat = isLandscape ? 34 : 40
        return VStack(spacing: 11) {
            // Row 0: Machined Film Emulsion Selector + Optical Contrast Filter Cycler + 3 Custom Memory Presets (M1 / M2 / M3)
            HStack(spacing: isLandscape ? 5 : 8) {
                // Film Stock Re-Develop Cartridge Slot
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    showFilmCatalog = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "film")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(PlataColors.satinSilverMid)
                        Text(baseStock.code)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(PlataColors.dimEngraving)
                    }
                    .padding(.horizontal, isLandscape ? 8 : 10)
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
                    showStatus(l10n.trf("滤色镜 · %@", next.localizedTitle))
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
                        .frame(width: memSlotW, height: 32)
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
                            HapticEngine.shared.keyClick()
                            SoundEngine.shared.playFilterClick()
                            withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                                inspectingMemorySlot = slotIdx
                            }
                        }
                        .accessibilityLabel(
                            saved != nil
                                ? "暗房预设 M\(slotIdx) \(saved!.stockCode)，轻点查看并选择套用、覆盖或清空"
                                : "空暗房预设槽 M\(slotIdx)，轻点查看并存入当前参数"
                        )
                    }
                }
                .padding(.horizontal, 4)
                .cncRecessedWell(cornerRadius: 10)
            }
            .padding(.horizontal, hPad)
            .padding(.top, 10)

            if isDodgeBurnActive {
                // v1.4.5 Dedicated CNC Dodge & Burn Studio Bench (zero vertical easel shrinkage!)
                dodgeBurnStudioBench
                    .padding(.horizontal, 16)
                    .transition(.opacity)
            } else {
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
            }

            // Row 3: 3-Position Physical Sliding Silver Toning Switch | Recessed SAVE RECIPE Pill | Brushed Silver Crimson-Ringed EXPOSE Plunger
            HStack(alignment: .center, spacing: 10) {
                physicalSlidingToningSwitch

                Spacer(minLength: 4)

                // Recessed Matte-Black Pill SAVE / SHARE RECIPE Button
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    if storeManager.isDarkroomUnlocked {
                        let previewCfg = MonochromeRenderConfig(
                            params: params,
                            filter: filter,
                            bypassRaw: false,
                            zoom: zoom,
                            pan: pan,
                            grainSeed: negativeGrainSeed,
                            maxAutoGain: opticalPrefs.activeMaxAutoGain,
                            useSpectralLUT: opticalPrefs.spectralEngineEnabled,
                            dodgeBurnPrimitives: dbPrimitives
                        )
                        recipeCardPreviewImage = MonochromeEngine.shared.renderFinalPrint(
                            source: sourceImage,
                            format: format,
                            config: previewCfg,
                            longEdge: 640
                        )
                        showRecipeShareSheet = true
                    } else {
                        showPaywall = true
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text("RECIPE")
                        Text(l10n.t(.recipeCard))
                    }
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .frame(width: 82, height: 42)
                    .background(SculptedKeyBackground(cornerRadius: 21))
                    .padding(3)
                    .cncRecessedWell(cornerRadius: 24)
                }
                .buttonStyle(MachinedButtonStyle())
                .accessibilityLabel("保存默认胶卷配方或生成暗房配方卡分享")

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
        .background {
            if !isLandscape {
                AnodizedDeckBackground(topHairline: true)
            }
        }
    }

    // MARK: - v1.4.5 CNC Physical Linear Dodge & Burn Studio Bench

    private var dbWandRadius: Float {
        switch dbWandSizeIndex {
        case 0: return 0.08
        case 2: return 0.24
        default: return 0.14
        }
    }

    private var dbWandSizeLabel: String {
        switch dbWandSizeIndex {
        case 0: return l10n.tr("小笔")
        case 2: return l10n.tr("大笔")
        default: return l10n.tr("中笔")
        }
    }

    private var dbStrokeGroupCount: Int {
        Set(dbPrimitives.map(\.strokeGroupId)).count
    }

    private var dbEffectiveDeltaEV: Float {
        dbAction.evSign * (Float(dbSixthStops) / 6.0)
    }

    private var dodgeBurnStudioBench: some View {
        let burnRed = PlataColors.crimsonAccent
        let dodgeBlue = Color(red: 0.28, green: 0.66, blue: 0.96)
        let amber = Color(red: 1.0, green: 0.84, blue: 0.04)

        return VStack(spacing: 8) {
            // Header engraved caption
            HStack {
                Text(l10n.tr("DODGE & BURN · 物理线性加减光"))
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(PlataColors.engravedLabel)
                Spacer()
                Text(dbStrokeGroupCount > 0 ? "\(dbStrokeGroupCount) (\(dbPrimitives.count)/32)" : l10n.tr("单指在相纸上涂抹或拖拽"))
                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(dbStrokeGroupCount > 0 ? amber : PlataColors.dimEngraving)
            }
            .padding(.horizontal, 4)

            // Row A: Polarity (Burn / Dodge) + 3 Physical Tools (Wand / Linear Grad / Radial Card) + Edge-Lock
            HStack(spacing: 4) {
                ForEach(DodgeBurnAction.allCases) { act in
                    let selected = dbAction == act
                    let tint = (act == .burn) ? burnRed : dodgeBlue
                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        dbAction = act
                    } label: {
                        Text(act.labelZh)
                            .font(.system(size: 10.5, weight: selected ? .bold : .medium))
                            .foregroundStyle(selected ? Color.white : PlataColors.dimEngraving)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(selected ? tint.opacity(0.26) : Color(white: 0.14))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(selected ? tint.opacity(0.92) : Color.white.opacity(0.10), lineWidth: selected ? 1.3 : 0.7)
                            )
                    }
                    .buttonStyle(.plain)
                }

                ForEach(DodgeBurnTool.allCases) { tool in
                    let selected = dbTool == tool
                    Button {
                        HapticEngine.shared.keyClick()
                        SoundEngine.shared.playFilterClick()
                        dbTool = tool
                    } label: {
                        Text(tool.labelZh)
                            .font(.system(size: 10, weight: selected ? .bold : .regular))
                            .foregroundStyle(selected ? Color(red: 248.0 / 255.0, green: 234.0 / 255.0, blue: 198.0 / 255.0) : PlataColors.dimEngraving)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(selected ? Color(white: 0.08) : Color(white: 0.15))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(
                                        selected ? Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0).opacity(0.88) : Color.white.opacity(0.10),
                                        lineWidth: selected ? 1.2 : 0.7
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }

                // Seed-Luma Gaussian Edge-Lock Toggle
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    dbEdgeLock.toggle()
                    showStatus(dbEdgeLock ? l10n.tr("锁边光晕保护 · ON (同亮度亲和)") : l10n.tr("锁边保护 · OFF (自由柔边)"))
                } label: {
                    Text(l10n.tr("锁边"))
                        .font(.system(size: 10, weight: dbEdgeLock ? .bold : .regular))
                        .foregroundStyle(dbEdgeLock ? amber : PlataColors.dimEngraving)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(dbEdgeLock ? amber.opacity(0.16) : Color(white: 0.14))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(dbEdgeLock ? amber.opacity(0.75) : Color.white.opacity(0.10), lineWidth: dbEdgeLock ? 1.1 : 0.7)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(4)
            .cncRecessedWell(cornerRadius: 11)

            // Row B: 1/6 EV F-Stop Stepper + Brush Size + Safelight Mask + Undo / Clear / Done
            HStack(spacing: 5) {
                // 1/6 EV F-Stop Step Control (- / value / +)
                HStack(spacing: 0) {
                    Button {
                        if dbSixthStops > 1 {
                            dbSixthStops -= 1
                            HapticEngine.shared.dialTick()
                            SoundEngine.shared.playFilterClick()
                        }
                    } label: {
                        Text("−")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(dbSixthStops > 1 ? .white : PlataColors.dimEngraving.opacity(0.4))
                            .frame(width: 28, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Text("\(dbAction == .burn ? "-" : "+")\(dbSixthStops)/6")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(dbAction == .burn ? PlataColors.crimsonReadout : dodgeBlue)
                        .frame(width: 40, height: 34)
                        .lineLimit(1)

                    Button {
                        if dbSixthStops < 12 {
                            dbSixthStops += 1
                            HapticEngine.shared.dialTick()
                            SoundEngine.shared.playFilterClick()
                        }
                    } label: {
                        Text("+")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(dbSixthStops < 12 ? .white : PlataColors.dimEngraving.opacity(0.4))
                            .frame(width: 28, height: 34)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .background(SculptedKeyBackground(cornerRadius: 8))

                // Brush Size cycler (relevant for Wand; shows 拖拽 for Grad/Radial)
                Button {
                    guard dbTool == .wand else { return }
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    dbWandSizeIndex = (dbWandSizeIndex + 1) % 3
                } label: {
                    Text(dbTool == .wand ? dbWandSizeLabel : l10n.tr("拖拽"))
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(dbTool == .wand ? .white : PlataColors.dimEngraving)
                        .lineLimit(1)
                        .frame(height: 34)
                        .padding(.horizontal, 7)
                        .background(SculptedKeyBackground(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(dbTool != .wand)

                // Toggle Safelight Coverage Mask Preview
                Button {
                    HapticEngine.shared.keyClick()
                    SoundEngine.shared.playFilterClick()
                    pinDBMaskOverlay.toggle()
                } label: {
                    Text(l10n.tr("遮罩"))
                        .font(.system(size: 10, weight: pinDBMaskOverlay ? .bold : .medium))
                        .foregroundStyle(pinDBMaskOverlay ? PlataColors.crimsonReadout : PlataColors.engravedLabel)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(SculptedKeyBackground(cornerRadius: 8, isDepressed: pinDBMaskOverlay))
                }
                .buttonStyle(.plain)

                // Undo Last Stroke Group
                Button {
                    undoLastDodgeBurnStroke()
                } label: {
                    Text(l10n.tr("撤销"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(dbPrimitives.isEmpty ? PlataColors.dimEngraving.opacity(0.45) : .white)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(SculptedKeyBackground(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(dbPrimitives.isEmpty)

                // Clear All
                Button {
                    clearAllDodgeBurnStrokes()
                } label: {
                    Text(l10n.tr("清空"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(dbPrimitives.isEmpty ? PlataColors.dimEngraving.opacity(0.45) : PlataColors.engravedLabel)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(SculptedKeyBackground(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .disabled(dbPrimitives.isEmpty)

                // Done -> Return to Main Console
                Button {
                    HapticEngine.shared.switchSnap()
                    SoundEngine.shared.playSwitchSnap()
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        isDodgeBurnActive = false
                        isPaintingDB = false
                        pinDBMaskOverlay = false
                    }
                } label: {
                    Text(l10n.tr("完成"))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 34)
                        .background(SculptedKeyBackground(cornerRadius: 8, isDepressed: true, isCrimsonAccented: true))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(minHeight: 122)
    }

    private func viewPointToPhotoUV(_ point: CGPoint, viewSize: CGSize) -> SIMD2<Float> {
        let vw = max(Float(viewSize.width), 1.0)
        let vh = max(Float(viewSize.height), 1.0)
        let viewUV = SIMD2<Float>(Float(point.x) / vw, Float(point.y) / vh)
        let imgW = max(Float(sourceImage.size.width * sourceImage.scale), 1.0)
        let imgH = max(Float(sourceImage.size.height * sourceImage.scale), 1.0)
        let imgAspect = max(imgW / imgH, 0.001)
        let viewAspect = max(vw / vh, 0.001)
        var c = viewUV - SIMD2<Float>(repeating: 0.5)
        if viewAspect > imgAspect {
            c.y *= imgAspect / viewAspect
        } else {
            c.x *= viewAspect / imgAspect
        }
        c /= max(zoom, 1.0)
        c -= pan
        return SIMD2<Float>(
            min(max(c.x + 0.5, 0.0), 1.0),
            min(max(c.y + 0.5, 0.0), 1.0)
        )
    }

    private func appendDodgeBurnPrimitive(_ primitive: DodgeBurnPrimitive) {
        if dbPrimitives.count >= 32 {
            dbPrimitives.removeFirst()
        }
        dbPrimitives.append(primitive)
    }

    private func handleDodgeBurnDragChanged(location: CGPoint, viewSize: CGSize) {
        let uv = viewPointToPhotoUV(location, viewSize: viewSize)
        if !isPaintingDB {
            isPaintingDB = true
            activeStrokeGroupId = nextStrokeGroupId
            nextStrokeGroupId += 1
            activeStrokeSeedLogLuma = MonochromeEngine.shared.sampleSeedLogLuma(image: sourceImage, uv: uv)
            HapticEngine.shared.dialTick()

            switch dbTool {
            case .wand:
                let dot = DodgeBurnPrimitive(
                    strokeGroupId: activeStrokeGroupId,
                    p0: uv,
                    p1: uv,
                    radius: dbWandRadius,
                    deltaEV: dbEffectiveDeltaEV,
                    seedLogLuma: activeStrokeSeedLogLuma,
                    tool: .wand,
                    edgeLock: dbEdgeLock
                )
                appendDodgeBurnPrimitive(dot)
                lastWandUV = uv
                activeDragPrimitiveId = nil
            case .linearGrad:
                let grad = DodgeBurnPrimitive(
                    strokeGroupId: activeStrokeGroupId,
                    p0: uv,
                    p1: SIMD2<Float>(uv.x, min(uv.y + 0.04, 1.0)),
                    radius: 0.14,
                    deltaEV: dbEffectiveDeltaEV,
                    seedLogLuma: activeStrokeSeedLogLuma,
                    tool: .linearGrad,
                    edgeLock: dbEdgeLock
                )
                appendDodgeBurnPrimitive(grad)
                activeDragPrimitiveId = grad.id
            case .radialCard:
                let radial = DodgeBurnPrimitive(
                    strokeGroupId: activeStrokeGroupId,
                    p0: uv,
                    p1: uv,
                    radius: 0.12,
                    deltaEV: dbEffectiveDeltaEV,
                    seedLogLuma: activeStrokeSeedLogLuma,
                    tool: .radialCard,
                    edgeLock: dbEdgeLock
                )
                appendDodgeBurnPrimitive(radial)
                activeDragPrimitiveId = radial.id
            }
            return
        }

        // Ongoing drag update
        switch dbTool {
        case .wand:
            guard let prev = lastWandUV else {
                lastWandUV = uv
                return
            }
            let dist = hypot(uv.x - prev.x, uv.y - prev.y)
            let minStep = max(dbWandRadius * 0.45, 0.035)
            if dist >= minStep {
                let seg = DodgeBurnPrimitive(
                    strokeGroupId: activeStrokeGroupId,
                    p0: prev,
                    p1: uv,
                    radius: dbWandRadius,
                    deltaEV: dbEffectiveDeltaEV,
                    seedLogLuma: activeStrokeSeedLogLuma,
                    tool: .wand,
                    edgeLock: dbEdgeLock
                )
                appendDodgeBurnPrimitive(seg)
                lastWandUV = uv
            }
        case .linearGrad:
            if let id = activeDragPrimitiveId, let idx = dbPrimitives.firstIndex(where: { $0.id == id }) {
                dbPrimitives[idx].p1 = uv
            }
        case .radialCard:
            if let id = activeDragPrimitiveId, let idx = dbPrimitives.firstIndex(where: { $0.id == id }) {
                let p0 = dbPrimitives[idx].p0
                let r = min(max(hypot(uv.x - p0.x, uv.y - p0.y), 0.05), 0.78)
                dbPrimitives[idx].p1 = uv
                dbPrimitives[idx].radius = r
            }
        }
    }

    private func handleDodgeBurnDragEnded() {
        guard isPaintingDB else { return }
        isPaintingDB = false
        lastWandUV = nil
        activeDragPrimitiveId = nil
        HapticEngine.shared.keyClick()
    }

    private func undoLastDodgeBurnStroke() {
        guard let lastGroup = dbPrimitives.last?.strokeGroupId else { return }
        HapticEngine.shared.keyClick()
        SoundEngine.shared.playFilterClick()
        dbPrimitives.removeAll { $0.strokeGroupId == lastGroup }
        showStatus(l10n.tr("已撤销上一笔加减光"))
    }

    private func clearAllDodgeBurnStrokes() {
        guard !dbPrimitives.isEmpty else { return }
        HapticEngine.shared.switchSnap()
        SoundEngine.shared.playSwitchSnap()
        dbPrimitives.removeAll()
        showStatus(l10n.tr("已清空全部局部加减光"))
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
            showStatus(l10n.trf("已套用 M%@ · %@", "\(slotIdx)", "\(saved.stockCode) · \(saved.filter.rawValue)"))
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
        showStatus(l10n.trf("已存入 M%@ · %@", "\(slotIdx)", "\(baseStock.code) · \(filter.rawValue)"))
    }

    private func handleMemorySlotClear(_ slotIdx: Int) {
        HapticEngine.shared.switchSnap()
        SoundEngine.shared.playSwitchSnap()
        memoryStore.clear(slotIdx)
        if activeMemorySlot == slotIdx { activeMemorySlot = nil }
        LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Cleared memory preset M\(slotIdx)")
        showStatus(l10n.trf("已清空 M%@ 记忆槽", "\(slotIdx)"))
    }

    @ViewBuilder
    private func memorySlotModalOverlay(slotIdx: Int) -> some View {
        let saved = memoryStore.slot(slotIdx)
        ZStack {
            Color.black.opacity(0.68)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(PlataMotion.resolve(PlataMotion.stateSwap, reduceMotion: reduceMotion)) {
                        inspectingMemorySlot = nil
                    }
                }

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    HStack(spacing: 6) {
                        CrimsonPilotDot(size: 6, glow: saved != nil)
                        Text("MEMORY · M\(slotIdx)")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .tracking(1.2)
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Text(saved != nil ? l10n.tr("已存预设") : l10n.tr("空槽"))
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(saved != nil ? Color(red: 248.0 / 255.0, green: 234.0 / 255.0, blue: 198.0 / 255.0) : PlataColors.dimEngraving)
                }

                if let saved {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("\(saved.stockCode) · \(l10n.trf("滤镜 %@", saved.filter.rawValue))")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(.white)
                            Spacer()
                            Text(saved.params.toning.localizedTitle)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(PlataColors.satinSilverMid)
                        }
                        Text(l10n.trf("高光 %+.1f · 低光 %+.1f · 反差 %+.1f · 颗粒 %+.1f", Double(saved.params.highlights), Double(saved.params.shadows), Double(saved.params.grade), Double(saved.params.grain)))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(PlataColors.dimEngraving)
                        TonalZoneStrip(params: saved.params)
                    }
                    .padding(11)
                    .cncRecessedWell(cornerRadius: 9)

                    VStack(spacing: 8) {
                        Button {
                            handleMemorySlotTap(slotIdx)
                            inspectingMemorySlot = nil
                        } label: {
                            Text(l10n.trf("套用 M%@ 预设参数", "\(slotIdx)"))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(SculptedKeyBackground(cornerRadius: 9, isCrimsonAccented: true))
                        }
                        .buttonStyle(MachinedButtonStyle())

                        HStack(spacing: 8) {
                            Button {
                                handleMemorySlotOverwrite(slotIdx)
                                inspectingMemorySlot = nil
                            } label: {
                                Text(l10n.tr("用当前参数覆盖"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                                    .background(SculptedKeyBackground(cornerRadius: 9))
                            }
                            .buttonStyle(MachinedButtonStyle())

                            Button {
                                handleMemorySlotClear(slotIdx)
                                inspectingMemorySlot = nil
                            } label: {
                                Text(l10n.tr("清空"))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(PlataColors.dimEngraving)
                                    .frame(width: 78, height: 40)
                                    .background(SculptedKeyBackground(cornerRadius: 9))
                            }
                            .buttonStyle(MachinedButtonStyle())
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(l10n.trf("当前暗房参数将存入 M%@：", "\(slotIdx)"))
                            .font(.system(size: 11))
                            .foregroundStyle(PlataColors.dimEngraving)
                        Text("\(baseStock.code) · \(l10n.trf("滤镜 %@", filter.rawValue)) · \(params.toning.localizedTitle)")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                        Text(l10n.trf("高光 %+.1f · 低光 %+.1f · 反差 %+.1f · 颗粒 %+.1f", Double(params.highlights), Double(params.shadows), Double(params.grade), Double(params.grain)))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(PlataColors.satinSilverMid)
                    }
                    .padding(11)
                    .cncRecessedWell(cornerRadius: 9)

                    Button {
                        handleMemorySlotOverwrite(slotIdx)
                        inspectingMemorySlot = nil
                    } label: {
                        Text(l10n.trf("存入当前参数到 M%@", "\(slotIdx)"))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(SculptedKeyBackground(cornerRadius: 9, isCrimsonAccented: true))
                    }
                    .buttonStyle(MachinedButtonStyle())
                }
            }
            .padding(16)
            .frame(maxWidth: 332)
            .background(
                AnodizedDeckBackground(topHairline: true)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.18), lineWidth: 1.0)
            }
            .shadow(color: .black.opacity(0.92), radius: 24, y: 12)
        }
        .transition(.opacity)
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
        let snapshotStock = baseStock
        let snapshotStockCode = baseStock.code
        let snapshotDualCard = opticalPrefs.dualCardExportEnabled
        let snapshotDodgeBurn = dbPrimitives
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
                exportGrainScaleBoost: snapshotPreset.grainScaleBoost,
                dodgeBurnPrimitives: snapshotDodgeBurn,
                showDodgeBurnMask: false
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
                    if snapshotDualCard {
                        let cardPayload = PlataRecipePayload(
                            name: snapshotStock.displayName,
                            baseStockId: snapshotStock.isCustom ? PlataRecipePayload.inferBaseStockId(from: snapshotParams) : snapshotStock.id,
                            filter: snapshotFilter,
                            params: snapshotParams
                        )
                        let cardImg = DarkroomRecipeCardRenderer.renderCard(
                            payload: cardPayload,
                            previewPrint: printImg,
                            cardWidth: 1440,
                            cardHeight: 1920
                        )
                        let cardMeta = PrintExportMetadata(
                            stockCode: "\(snapshotStockCode) RECIPE",
                            filterCode: snapshotFilter.rawValue,
                            toningCode: snapshotParams.toning.rawValue,
                            preset: .social1440
                        )
                        try await MonochromeEngine.shared.saveToPhotoLibrary(cardImg, metadata: cardMeta)
                    }
                    storeManager.recordDarkroomPrintUsed()
                    HapticEngine.shared.darkroomExposeComplete()
                    SoundEngine.shared.playDarkroomComplete()
                    let ms = Int(((CFAbsoluteTimeGetCurrent() - started) * 1000).rounded())
                    LaunchDiagnosticsLogger.shared.log(category: "Darkroom", "Exposed and saved print (\(snapshotPreset.rawValue) \(snapshotFormat.rawValue), \(snapshotParams.toning.rawValue), dualCard=\(snapshotDualCard)) in \(ms)ms")
                    let baseMsg = snapshotDualCard
                        ? l10n.tr("双图流已存相册（成片 + 配方卡）")
                        : l10n.trf("已冲印至相册 · %@", snapshotPreset.localizedLabel)
                    let suffix = storeManager.isDarkroomUnlocked
                        ? baseMsg
                        : "\(baseMsg) · PAPER BOX \(storeManager.remainingFreePrints)/\(StoreManager.freeDarkroomTrialLimit)"
                    showStatus(suffix)
                    if storeManager.shouldRequestGentleReview(isCustomRecipeSave: false) {
                        storeManager.markGentleReviewRequested()
                        try? await Task.sleep(nanoseconds: 900_000_000)
                        requestReview()
                    }
                } catch {
                    LaunchDiagnosticsLogger.shared.log(category: "Darkroom", level: .error, "Darkroom photo library save failed: \(error.localizedDescription)")
                    showStatus(l10n.tr("导出失败：请开启相册写入权限"))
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
