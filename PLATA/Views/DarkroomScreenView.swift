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

/// Screen B — Standalone Classical German Mechanical Silver-Halide Darkroom.
/// High-contrast clean skeuomorphic instrument deck matching Screen A:
/// - Top: Leitz Focomat-style machined enlarger head, ribbed heatsink & pleated bellows
/// - Center: Flat 2D orthographic 4-blade brushed stainless-steel easel with etched ruler & inner cast shadow
/// - Bottom: Glass-domed Braun analog mechanical timer (60 ticks, counterweight crimson hand, ZERO digital LEDs),
///   4 recessed mechanical piano keys with physical pressed travel, ONE full-width machined knurled vernier carriage,
///   3-position mechanical toning slider, SAVE RECIPE, and concentric lathe-turned crimson-ringed EXPOSE button.
struct DarkroomScreenView: View {
    @EnvironmentObject private var recipeStore: RecipeStore
    @EnvironmentObject private var storeManager: StoreManager

    @State var sourceImage: UIImage
    @State var baseStock: FilmStock
    @State var filter: OpticalColorFilter
    @State var format: EaselFormat
    @State private var params: DarkroomRecipeParams

    @State private var activeKey: DarkroomDialKey = .shadows
    @State private var zoom: Float = 1.0
    @State private var pan: SIMD2<Float> = .zero
    @State private var bypassRaw: Bool = false

    @State private var isExposing: Bool = false
    @State private var timerSecondAngle: Double = 0
    @State private var statusBanner: String?

    @State private var pickerItem: PhotosPickerItem?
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
            enlargerTopSection

            fourBladeEaselSection
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            mechanicalControlDeck
        }
        .background(PlataColors.pitchBlack.ignoresSafeArea())
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    await MainActor.run {
                        sourceImage = img
                        zoom = 1.0
                        pan = .zero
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
                savedParams.defaultFilter = filter
                let created = recipeStore.saveCustomRecipe(name: newRecipeName, basedOn: baseStock, params: savedParams)
                newRecipeName = ""
                HapticEngine.shared.shutterRelease()
                showStatus("已存为默认配方「\(created.code)」")
            }
        } message: {
            Text("保存后将直接出现在主相机胶卷滚轮中，出门即可一键快拍。")
        }
        .sheet(isPresented: $showPaywall) {
            DarkroomPaywallSheet()
                .environmentObject(storeManager)
        }
    }

    private var enlargerTopSection: some View {
        ZStack(alignment: .top) {
            // Focomat-style anodized aluminum enlarger head + ribbed lamp housing + pleated bellows + light cone
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [PlataColors.anodizedDeckBot, PlataColors.satinSilverDark, PlataColors.satinSilverMid.opacity(0.65), PlataColors.anodizedDeckBot],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 102, height: 15)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .stroke(Color.white.opacity(0.22), lineWidth: 0.7)
                    )

                // Pleated matte-black leatherette bellows with crisp fold highlights
                VStack(spacing: 1.5) {
                    ForEach(0..<4, id: \.self) { idx in
                        let w = CGFloat(90 - idx * 4)
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(
                                LinearGradient(
                                    colors: [Color(white: 0.16), Color(white: 0.08)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: w, height: 5.5)
                            .overlay(alignment: .top) {
                                Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.7)
                            }
                    }
                }

                // Precision enlarger lens ring with subtle warm tungsten slit
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [PlataColors.satinSilverDark, Color(white: 0.12)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 70, height: 9)
                    .overlay(
                        Capsule()
                            .stroke(PlataColors.activeKeyGlow.opacity(0.75), lineWidth: 1.2)
                    )

                // Soft enlarger projection cone
                TrapezoidCone()
                    .fill(
                        LinearGradient(
                            colors: [PlataColors.activeKeyGlow.opacity(0.18), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 180, height: 20)
            }
            .padding(.top, 5)

            // Corner hardware keys: Back to Camera (left) | Import Photo (right)
            HStack {
                Button {
                    HapticEngine.shared.keyClick()
                    onBackToCamera()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("相机")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(PlataColors.engravedLabel)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        LinearGradient(colors: [PlataColors.keyFaceTop, PlataColors.keyFaceBot], startPoint: .top, endPoint: .bottom),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .stroke(
                                LinearGradient(colors: [Color.white.opacity(0.22), Color.black.opacity(0.7)], startPoint: .top, endPoint: .bottom),
                                lineWidth: 1.0
                            )
                    )
                }
                .buttonStyle(MechanicalPressStyle())

                Spacer()

                PhotosPicker(selection: $pickerItem, matching: .images) {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 11))
                        Text("导入底片")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(PlataColors.engravedLabel)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(
                        LinearGradient(colors: [PlataColors.keyFaceTop, PlataColors.keyFaceBot], startPoint: .top, endPoint: .bottom),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule()
                            .stroke(
                                LinearGradient(colors: [Color.white.opacity(0.22), Color.black.opacity(0.7)], startPoint: .top, endPoint: .bottom),
                                lineWidth: 1.0
                            )
                    )
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
        }
    }

    private var fourBladeEaselSection: some View {
        GeometryReader { geo in
            ZStack {
                let bladeThickness: CGFloat = 15
                ZStack {
                    // Brushed stainless-steel 4-blade easel housing (flat 2D orthographic)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    PlataColors.satinSilverLight,
                                    PlataColors.satinSilverMid,
                                    PlataColors.satinSilverDark,
                                    PlataColors.satinSilverMid
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay { EaselMillimeterTicks() }
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .stroke(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.55), Color.black.opacity(0.65)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    ),
                                    lineWidth: 1.0
                                )
                        )
                        .shadow(color: .black.opacity(0.85), radius: 14, y: 6)

                    // Flat 2D Metal monochrome print sitting inside the 4 steel blades
                    MonochromeMetalView(
                        sourceImage: sourceImage,
                        livePixelBuffer: nil,
                        config: MonochromeRenderConfig(
                            params: params,
                            filter: filter,
                            bypassRaw: bypassRaw,
                            zoom: zoom,
                            pan: pan
                        )
                    )
                    .padding(bladeThickness)
                    .overlay {
                        if params.addDarkroomBorder {
                            Rectangle()
                                .stroke(Color(red: 0.95, green: 0.94, blue: 0.91), lineWidth: 6.5)
                                .padding(bladeThickness)
                        }
                    }
                    // Inner blade shadow cast onto the fiber paper
                    .overlay {
                        Rectangle()
                            .stroke(Color.black.opacity(0.75), lineWidth: 2.5)
                            .blur(radius: 1.5)
                            .padding(bladeThickness)
                            .allowsHitTesting(false)
                    }
                    .gesture(
                        MagnificationGesture()
                            .onChanged { scale in
                                zoom = Float(max(1.0, min(3.0, Double(zoom) * scale)))
                            }
                    )
                    .onLongPressGesture(minimumDuration: 0.25, pressing: { pressing in
                        bypassRaw = pressing
                    }, perform: {})

                    // Compact aspect & border toggle controls on bottom-right blade
                    HStack(spacing: 6) {
                        Button {
                            HapticEngine.shared.keyClick()
                            format = format.next()
                        } label: {
                            Text(format.rawValue)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(PlataColors.engravedLabel)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3.5)
                                .background(PlataColors.recessedWell.opacity(0.88), in: RoundedRectangle(cornerRadius: 3))
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.18), lineWidth: 0.6))
                        }

                        Button {
                            HapticEngine.shared.keyClick()
                            params.addDarkroomBorder.toggle()
                        } label: {
                            Text(params.addDarkroomBorder ? "留白边" : "满幅")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(params.addDarkroomBorder ? PlataColors.activeKeyGlow : PlataColors.dimEngraving)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 3.5)
                                .background(PlataColors.recessedWell.opacity(0.88), in: RoundedRectangle(cornerRadius: 3))
                                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.18), lineWidth: 0.6))
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(bladeThickness + 6)
                }
                .aspectRatio(format.ratio, contentMode: .fit)
                .frame(maxWidth: geo.size.width - 24, maxHeight: geo.size.height - 16)

                if let statusBanner {
                    Text(statusBanner)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(PlataColors.recessedWell.opacity(0.92), in: Capsule())
                        .overlay(Capsule().stroke(PlataColors.crimsonAccent.opacity(0.75), lineWidth: 0.9))
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var mechanicalControlDeck: some View {
        VStack(spacing: 14) {
            // Row 1: Glass-Domed Braun Analog Clock Timer + 4 Recessed Mechanical Piano Keys
            HStack(alignment: .center, spacing: 14) {
                AnalogMechanicalTimerDial(secondAngle: timerSecondAngle)
                    .frame(width: 72, height: 72)

                HStack(spacing: 7) {
                    ForEach(DarkroomDialKey.allCases) { key in
                        let selected = activeKey == key
                        Button {
                            HapticEngine.shared.keyClick()
                            withAnimation(.easeOut(duration: 0.14)) {
                                activeKey = key
                            }
                        } label: {
                            VStack(spacing: 4) {
                                Text(key.rawValue)
                                    .font(.system(size: 7.5, weight: selected ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(selected ? PlataColors.engravedLabel : PlataColors.dimEngraving)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)

                                ZStack(alignment: .top) {
                                    // Tactile Raised vs. Physically Depressed Mechanical Keycap
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: selected
                                                    ? [PlataColors.recessedWellDeep, PlataColors.keyFaceBot]
                                                    : [PlataColors.keyFaceTop, PlataColors.keyFaceMid, PlataColors.keyFaceBot],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .frame(height: 38)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .stroke(
                                                    LinearGradient(
                                                        colors: selected
                                                            ? [Color.black.opacity(0.95), Color.white.opacity(0.14)]
                                                            : [Color.white.opacity(0.24), Color.black.opacity(0.80)],
                                                        startPoint: .top,
                                                        endPoint: .bottom
                                                    ),
                                                    lineWidth: 1.0
                                                )
                                        )
                                        .shadow(color: selected ? .clear : Color.black.opacity(0.65), radius: 3, y: 2)

                                    // Warm tungsten indicator slit on active key
                                    Capsule()
                                        .fill(selected ? PlataColors.activeKeyGlow : Color.white.opacity(0.08))
                                        .frame(width: 14, height: 2)
                                        .padding(.top, 5)

                                    Text(key.chineseLabel)
                                        .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? PlataColors.engravedLabel : PlataColors.dimEngraving)
                                        .padding(.top, 14)
                                }
                                .offset(y: selected ? 1.2 : 0.0)
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)

            // Row 2: ONE Full-Width Precision Machined Knurled Vernier Slider (-5 .. +5)
            PrecisionVernierSlider(value: activeBinding)
                .padding(.horizontal, 16)

            // Row 3: 3-Position Paper Toning Mechanical Switch | SAVE RECIPE | Concentric Lathe-Turned EXPOSE
            HStack(alignment: .center, spacing: 12) {
                paperToningMechanicalSwitch

                Spacer(minLength: 4)

                Button {
                    HapticEngine.shared.keyClick()
                    if storeManager.isDarkroomUnlocked {
                        showSaveRecipeAlert = true
                    } else {
                        showPaywall = true
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text("SAVE RECIPE")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(PlataColors.engravedLabel)
                        Text("存为默认配方")
                            .font(.system(size: 8.5))
                            .foregroundStyle(PlataColors.dimEngraving)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 42)
                    .background(
                        LinearGradient(
                            colors: [PlataColors.keyFaceTop, PlataColors.keyFaceBot],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.24), Color.black.opacity(0.8)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.0
                            )
                    )
                    .shadow(color: .black.opacity(0.55), radius: 3, y: 2)
                }
                .buttonStyle(MechanicalPressStyle())

                // Concentric Lathe-Turned Brushed Aluminum Crimson-Ringed EXPOSE Print Button
                Button {
                    triggerDarkroomPrint()
                } label: {
                    ZStack {
                        Circle()
                            .fill(PlataColors.recessedWellDeep)
                            .frame(width: 62, height: 62)
                            .overlay(
                                Circle()
                                    .stroke(
                                        LinearGradient(
                                            colors: [Color.black.opacity(0.9), Color.white.opacity(0.16)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ),
                                        lineWidth: 1.2
                                    )
                            )

                        Circle()
                            .stroke(PlataColors.crimsonAccent, lineWidth: isExposing ? 3.5 : 2.4)
                            .frame(width: 54, height: 54)
                            .shadow(color: PlataColors.crimsonAccent.opacity(0.55), radius: 5)

                        LatheTurnedMetalCap(diameter: 46)

                        Text(isExposing ? "..." : "EXPOSE")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(white: 0.10))
                    }
                }
                .buttonStyle(MechanicalPressStyle(pressedScale: 0.94))
                .disabled(isExposing)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(AnodizedDeckBackground(showCornerScrews: true))
    }

    private var paperToningMechanicalSwitch: some View {
        VStack(spacing: 4) {
            Text(params.toning.rawValue)
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(PlataColors.dimEngraving)
            HStack(spacing: 3) {
                ForEach(PaperToning.allCases) { tone in
                    let isOn = params.toning == tone
                    Button {
                        HapticEngine.shared.switchSnap()
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                            params.toning = tone
                        }
                    } label: {
                        Text(tone.localizedTitle)
                            .font(.system(size: 9.5, weight: isOn ? .bold : .medium))
                            .foregroundStyle(isOn ? Color(white: 0.08) : PlataColors.dimEngraving)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background {
                                if isOn {
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [PlataColors.satinSilverBright, PlataColors.satinSilverMid],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .stroke(Color.white.opacity(0.55), lineWidth: 0.7)
                                        )
                                        .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .recessedMetalWell(cornerRadius: 7)
        }
    }

    private var activeBinding: Binding<Float> {
        Binding(
            get: {
                switch activeKey {
                case .highlights: return params.highlights
                case .shadows:    return params.shadows
                case .grade:      return params.grade
                case .grain:      return params.grain
                }
            },
            set: { newVal in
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
        HapticEngine.shared.shutterRelease()
        isExposing = true

        withAnimation(.easeInOut(duration: 0.65)) {
            timerSecondAngle += 360
        }

        let snapshotParams = params
        let snapshotFilter = filter
        let snapshotFormat = format
        let snapshotZoom = zoom
        let snapshotPan = pan
        let snapshotImg = sourceImage

        Task {
            try? await Task.sleep(nanoseconds: 550_000_000)
            let config = MonochromeRenderConfig(
                params: snapshotParams,
                filter: snapshotFilter,
                bypassRaw: false,
                zoom: snapshotZoom,
                pan: snapshotPan
            )
            if let printImg = MonochromeEngine.shared.renderFinalPrint(
                source: snapshotImg,
                format: snapshotFormat,
                config: config
            ) {
                try? await MonochromeEngine.shared.saveToPhotoLibrary(printImg)
                storeManager.recordDarkroomPrintUsed()
                let suffix = storeManager.isDarkroomUnlocked
                    ? "已冲印至相册"
                    : "已冲印至相册（剩余免费试印 \(storeManager.remainingFreePrints) 次）"
                showStatus(suffix)
            }
            isExposing = false
        }
    }

    private func showStatus(_ msg: String) {
        withAnimation(.easeOut(duration: 0.15)) { statusBanner = msg }
        Task {
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            await MainActor.run {
                withAnimation(.easeIn(duration: 0.25)) {
                    if statusBanner == msg { statusBanner = nil }
                }
            }
        }
    }
}

/// Braun-style white-on-black glass-domed analog clock-face mechanical timer (60 ticks + crimson counterweight hand).
private struct AnalogMechanicalTimerDial: View {
    var secondAngle: Double

    var body: some View {
        ZStack {
            // Chamfered satin-silver machined bezel
            Circle()
                .fill(
                    LinearGradient(
                        colors: [PlataColors.satinSilverBright, PlataColors.satinSilverMid, PlataColors.satinSilverDark],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: .black.opacity(0.7), radius: 4, y: 2)

            // Matte obsidian dial face
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(white: 0.11), Color(white: 0.05)],
                        center: .center,
                        startRadius: 2,
                        endRadius: 34
                    )
                )
                .padding(3.2)

            // 60 precision ticks (every 5th heavier, 12/3/6/9 longest)
            Canvas { ctx, size in
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let outerR = size.width / 2 - 5.5
                for i in 0..<60 {
                    let ang = (Double(i) / 60.0) * 2.0 * .pi - .pi / 2.0
                    let isQuarter = (i % 15 == 0)
                    let isFive = (i % 5 == 0)
                    let len: CGFloat = isQuarter ? 6.5 : (isFive ? 4.5 : 2.2)
                    let lw: CGFloat = isQuarter ? 1.5 : (isFive ? 1.0 : 0.55)
                    let alpha: Double = isQuarter ? 0.95 : (isFive ? 0.70 : 0.30)

                    var p = Path()
                    p.move(to: CGPoint(x: c.x + cos(ang) * outerR, y: c.y + sin(ang) * outerR))
                    p.addLine(to: CGPoint(x: c.x + cos(ang) * (outerR - len), y: c.y + sin(ang) * (outerR - len)))
                    ctx.stroke(p, with: .color(Color.white.opacity(alpha)), lineWidth: lw)
                }
            }

            // Static reference minute hand
            Rectangle()
                .fill(Color.white.opacity(0.85))
                .frame(width: 1.6, height: 17)
                .offset(y: -7)
                .rotationEffect(.degrees(-45))

            // Counterweighted crimson exposure second hand
            ZStack {
                Rectangle()
                    .fill(PlataColors.crimsonAccent)
                    .frame(width: 1.4, height: 30)
                    .offset(y: -9)
                Circle()
                    .fill(PlataColors.crimsonAccent)
                    .frame(width: 5.5, height: 5.5)
                Circle()
                    .fill(PlataColors.satinSilverBright)
                    .frame(width: 2.2, height: 2.2)
            }
            .rotationEffect(.degrees(secondAngle))

            // Subtle curved watch-crystal glass specular reflection
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.16), .clear, .clear],
                        startPoint: .topLeading,
                        endPoint: .center
                    )
                )
                .padding(3.5)
                .allowsHitTesting(false)
        }
    }
}

/// Full-width machined satin-silver knurled horizontal vernier carriage (-5 .. +5) with crimson hairline pointer.
private struct PrecisionVernierSlider: View {
    @Binding var value: Float
    @State private var lastTickIndex: Int = 0

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                ForEach(-5...5, id: \.self) { num in
                    Text(num > 0 ? "+\(num)" : "\(num)")
                        .font(.system(size: 8.5, weight: Int(value.rounded()) == num ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(
                            num == 0
                                ? PlataColors.crimsonAccent
                                : (Int(value.rounded()) == num ? PlataColors.activeKeyGlow : PlataColors.dimEngraving)
                        )
                        .frame(maxWidth: .infinity)
                }
            }

            GeometryReader { geo in
                let thumbW: CGFloat = 46
                let trackW = max(geo.size.width - thumbW, 1)
                let normalized = CGFloat((value + 5.0) / 10.0)
                let thumbX = normalized * trackW

                ZStack(alignment: .leading) {
                    // Deep recessed machined steel track well
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(PlataColors.recessedWellDeep)
                        .frame(height: 14)
                        .recessedMetalWell(cornerRadius: 6)

                    // Center crimson zero-detent groove
                    Rectangle()
                        .fill(PlataColors.crimsonAccent.opacity(0.85))
                        .frame(width: 1.5, height: 14)
                        .offset(x: geo.size.width / 2 - 0.75)

                    // Chunky 3D satin-silver knurled sliding vernier carriage
                    ZStack {
                        KnurledMetalSurface(horizontal: true)
                            .frame(width: thumbW, height: 26)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.75), PlataColors.satinSilverDark, Color.black.opacity(0.65)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ),
                                        lineWidth: 1.1
                                    )
                            )
                        // Center crimson hairline alignment index on carriage
                        Rectangle()
                            .fill(PlataColors.crimsonAccent)
                            .frame(width: 1.6, height: 10)
                            .offset(y: -8)
                    }
                    .shadow(color: .black.opacity(0.75), radius: 3.5, y: 2)
                    .offset(x: thumbX)
                }
                .frame(height: 28)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            let x = min(max(gesture.location.x - thumbW / 2, 0), trackW)
                            let nextVal = Float((x / trackW) * 10.0 - 5.0)
                            let tick = Int((nextVal * 2.0).rounded())
                            if tick != lastTickIndex {
                                lastTickIndex = tick
                                HapticEngine.shared.dialTick()
                            }
                            value = (nextVal * 10).rounded() / 10
                        }
                )
            }
            .frame(height: 28)
        }
    }
}

private struct EaselMillimeterTicks: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 7.5
            var x: CGFloat = 15
            var idx = 0
            while x < size.width - 15 {
                let len: CGFloat = (idx % 5 == 0) ? 7.5 : 4.0
                var p = Path()
                p.move(to: CGPoint(x: x, y: 2)); p.addLine(to: CGPoint(x: x, y: 2 + len))
                p.move(to: CGPoint(x: x, y: size.height - 2)); p.addLine(to: CGPoint(x: x, y: size.height - 2 - len))
                ctx.stroke(p, with: .color(Color.black.opacity(0.55)), lineWidth: 0.9)
                x += step; idx += 1
            }
            var y: CGFloat = 15; idx = 0
            while y < size.height - 15 {
                let len: CGFloat = (idx % 5 == 0) ? 7.5 : 4.0
                var p = Path()
                p.move(to: CGPoint(x: 2, y: y)); p.addLine(to: CGPoint(x: 2 + len, y: y))
                p.move(to: CGPoint(x: size.width - 2, y: y)); p.addLine(to: CGPoint(x: size.width - 2 - len, y: y))
                ctx.stroke(p, with: .color(Color.black.opacity(0.55)), lineWidth: 0.9)
                y += step; idx += 1
            }
        }
        .allowsHitTesting(false)
    }
}

private struct TrapezoidCone: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.width * 0.30, y: 0))
        p.addLine(to: CGPoint(x: rect.width * 0.70, y: 0))
        p.addLine(to: CGPoint(x: rect.width, y: rect.height))
        p.addLine(to: CGPoint(x: 0, y: rect.height))
        p.closeSubpath()
        return p
    }
}
