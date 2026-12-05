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
/// Matches Screen A's pristine matte anodized charcoal & satin machined silver aesthetic:
/// - Top: Leitz Focomat-style anodized enlarger head & pleated bellows
/// - Center: Flat 2D orthographic 4-blade steel darkroom easel with engraved millimeter ticks
/// - Bottom: Analog clock-face mechanical timer (ZERO digital LEDs), 4 recessed selector keys
///   (HIGHLIGHTS / SHADOWS / GRADE / GRAIN), ONE full-width machined knurled vernier slider (-5..+5),
///   3-position mechanical toning toggle (SILVER / SELENIUM / WARM), SAVE RECIPE, and crimson EXPOSE.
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
            // Top section: Enlarger head + navigation & photo import triggers
            enlargerTopSection

            // Middle section: Flat 2D orthographic 4-blade precision steel easel
            fourBladeEaselSection
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom section: Classical German mechanical darkroom instrument deck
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
            // Clean Focomat-style matte anodized enlarger head + pleated bellows + light cone
            VStack(spacing: 0) {
                // Machined chrome & matte-black head collar
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [PlataColors.anodizedChassis, PlataColors.satinSilverDark, PlataColors.anodizedChassis],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 96, height: 14)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(PlataColors.satinSilverMid.opacity(0.4), lineWidth: 0.8))

                // Pleated matte-black bellows
                VStack(spacing: 1.5) {
                    ForEach(0..<4, id: \.self) { idx in
                        let w = CGFloat(86 - idx * 4)
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color(white: 0.11))
                            .frame(width: w, height: 5.5)
                            .overlay(
                                RoundedRectangle(cornerRadius: 1.5)
                                    .stroke(Color.white.opacity(0.10), lineWidth: 0.6)
                            )
                    }
                }

                // Glowing lens aperture ring
                Capsule()
                    .fill(Color(white: 0.14))
                    .frame(width: 68, height: 9)
                    .overlay(
                        Capsule()
                            .stroke(PlataColors.activeKeyGlow.opacity(0.85), lineWidth: 1.4)
                    )

                // Soft cone of enlarger light
                TrapezoidCone()
                    .fill(
                        LinearGradient(
                            colors: [PlataColors.activeKeyGlow.opacity(0.20), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 170, height: 22)
            }
            .padding(.top, 4)

            // Corner navigation: Back to Camera (left) | Import Photo from Library (right)
            HStack {
                Button {
                    HapticEngine.shared.keyClick()
                    onBackToCamera()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("相机")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(PlataColors.engravedLabel)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(PlataColors.anodizedChassis, in: Capsule())
                    .overlay(Capsule().stroke(PlataColors.satinSilverDark, lineWidth: 0.8))
                }

                Spacer()

                PhotosPicker(selection: $pickerItem, matching: .images) {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 11))
                        Text("导入底片")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(PlataColors.engravedLabel)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(PlataColors.anodizedChassis, in: Capsule())
                    .overlay(Capsule().stroke(PlataColors.satinSilverDark, lineWidth: 0.8))
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
        }
    }

    private var fourBladeEaselSection: some View {
        GeometryReader { geo in
            ZStack {
                let bladeThickness: CGFloat = 14
                ZStack {
                    // Satin-steel 4-blade easel housing (flat 2D orthographic)
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [PlataColors.satinSilverMid, PlataColors.satinSilverDark, PlataColors.satinSilverMid],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .overlay { EaselMillimeterTicks() }
                        .overlay(
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .stroke(Color.white.opacity(0.22), lineWidth: 0.8)
                        )

                    // Flat 2D Metal monochrome photograph inside the 4 blades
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
                                .stroke(Color(white: 0.94), lineWidth: 6)
                                .padding(bladeThickness)
                        }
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

                    // Compact aspect & border toggle pill on bottom-right blade
                    HStack(spacing: 6) {
                        Button {
                            HapticEngine.shared.keyClick()
                            format = format.next()
                        } label: {
                            Text(format.rawValue)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(PlataColors.engravedLabel)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 3))
                        }

                        Button {
                            HapticEngine.shared.keyClick()
                            params.addDarkroomBorder.toggle()
                        } label: {
                            Text(params.addDarkroomBorder ? "留白边" : "满幅")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(params.addDarkroomBorder ? PlataColors.activeKeyGlow : PlataColors.dimEngraving)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 3))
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
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.82), in: Capsule())
                        .overlay(Capsule().stroke(PlataColors.crimsonAccent.opacity(0.7), lineWidth: 0.9))
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var mechanicalControlDeck: some View {
        VStack(spacing: 14) {
            // Row 1: Analog Clock-Face Mechanical Timer (left) + 4 Recessed Selector Keys (right)
            HStack(alignment: .center, spacing: 14) {
                AnalogMechanicalTimerDial(secondAngle: timerSecondAngle)
                    .frame(width: 68, height: 68)

                HStack(spacing: 7) {
                    ForEach(DarkroomDialKey.allCases) { key in
                        let selected = activeKey == key
                        Button {
                            HapticEngine.shared.keyClick()
                            activeKey = key
                        } label: {
                            VStack(spacing: 4) {
                                Text(key.rawValue)
                                    .font(.system(size: 7.5, weight: selected ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(selected ? PlataColors.engravedLabel : PlataColors.dimEngraving)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)

                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: selected
                                                ? [PlataColors.recessedWell, PlataColors.keyFaceBot]
                                                : [PlataColors.keyFaceTop, PlataColors.keyFaceBot],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(height: 36)
                                    .overlay {
                                        Text(key.chineseLabel)
                                            .font(.system(size: 11, weight: selected ? .semibold : .regular))
                                            .foregroundStyle(selected ? PlataColors.activeKeyGlow : PlataColors.dimEngraving)
                                    }
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .stroke(
                                                selected ? PlataColors.activeKeyGlow.opacity(0.85) : PlataColors.satinSilverDark.opacity(0.65),
                                                lineWidth: selected ? 1.5 : 1.0
                                            )
                                    )
                                    .shadow(color: selected ? PlataColors.activeKeyGlow.opacity(0.25) : .clear, radius: 5)
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)

            // Row 2: ONE Full-Width Precision Machined Knurled Horizontal Vernier Slider (-5 .. +5)
            PrecisionVernierSlider(value: activeBinding)
                .padding(.horizontal, 16)

            // Row 3: 3-Position Paper Toning Switch | SAVE RECIPE | Brushed-Aluminum Crimson EXPOSE
            HStack(alignment: .center, spacing: 12) {
                paperToningMechanicalSwitch

                Spacer(minLength: 4)

                // Save Custom Recipe back to Camera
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
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(PlataColors.engravedLabel)
                        Text("存为默认配方")
                            .font(.system(size: 8.5))
                            .foregroundStyle(PlataColors.dimEngraving)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(
                        LinearGradient(
                            colors: [PlataColors.keyFaceTop, PlataColors.recessedWell],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: Capsule()
                    )
                    .overlay(Capsule().stroke(PlataColors.satinSilverDark, lineWidth: 1.1))
                }
                .buttonStyle(.plain)

                // Single Brushed Aluminum Crimson-Ringed EXPOSE Print Button
                Button {
                    triggerDarkroomPrint()
                } label: {
                    ZStack {
                        Circle()
                            .fill(PlataColors.recessedWell)
                            .frame(width: 58, height: 58)
                        Circle()
                            .stroke(PlataColors.crimsonAccent, lineWidth: isExposing ? 3.5 : 2.5)
                            .frame(width: 52, height: 52)
                            .shadow(color: PlataColors.crimsonAccent.opacity(0.65), radius: 6)
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [PlataColors.satinSilverLight, PlataColors.satinSilverMid],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 44, height: 44)
                        Text(isExposing ? "..." : "EXPOSE")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(white: 0.12))
                    }
                }
                .buttonStyle(.plain)
                .disabled(isExposing)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .background(AnodizedDeckBackground())
    }

    private var paperToningMechanicalSwitch: some View {
        VStack(spacing: 3) {
            Text(params.toning.rawValue)
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(PlataColors.engravedLabel)
            HStack(spacing: 4) {
                ForEach(PaperToning.allCases) { tone in
                    let isOn = params.toning == tone
                    Button {
                        HapticEngine.shared.switchSnap()
                        params.toning = tone
                    } label: {
                        Text(tone.localizedTitle)
                            .font(.system(size: 9.5, weight: isOn ? .bold : .regular))
                            .foregroundStyle(isOn ? Color.black : PlataColors.dimEngraving)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 5)
                            .background(
                                isOn
                                    ? AnyShapeStyle(LinearGradient(colors: [PlataColors.satinSilverLight, PlataColors.satinSilverMid], startPoint: .top, endPoint: .bottom))
                                    : AnyShapeStyle(Color.clear),
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(PlataColors.recessedWell, in: Capsule())
            .overlay(Capsule().stroke(PlataColors.satinSilverDark, lineWidth: 1))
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

        // Sweep mechanical clock hand smoothly for authentic darkroom exposure ceremony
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

/// Braun / Leica-style white-on-black analog clock-face mechanical darkroom timer (ZERO digital LEDs).
private struct AnalogMechanicalTimerDial: View {
    var secondAngle: Double

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [PlataColors.satinSilverLight, PlataColors.satinSilverDark],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .fill(Color(white: 0.08))
                .padding(3)

            // 12 crisp white dial ticks
            ForEach(0..<12, id: \.self) { i in
                Rectangle()
                    .fill(i % 3 == 0 ? Color.white : Color.white.opacity(0.45))
                    .frame(width: i % 3 == 0 ? 1.4 : 0.8, height: i % 3 == 0 ? 6 : 3.5)
                    .offset(y: -25)
                    .rotationEffect(.degrees(Double(i) * 30))
            }

            // Hour / minute static reference hands
            Rectangle()
                .fill(Color.white.opacity(0.85))
                .frame(width: 1.6, height: 18)
                .offset(y: -7)
                .rotationEffect(.degrees(-45))

            // Thin crimson mechanical exposure second hand
            Rectangle()
                .fill(PlataColors.crimsonAccent)
                .frame(width: 1.2, height: 24)
                .offset(y: -8)
                .rotationEffect(.degrees(secondAngle))

            Circle()
                .fill(PlataColors.satinSilverLight)
                .frame(width: 5, height: 5)
        }
    }
}

/// Full-width machined satin-silver knurled horizontal vernier slider (-5 .. +5) for effortless mobile thumb control.
private struct PrecisionVernierSlider: View {
    @Binding var value: Float
    @State private var lastTickIndex: Int = 0

    var body: some View {
        VStack(spacing: 5) {
            // Exact -5 to +5 engraved scale numbers
            HStack {
                ForEach(-5...5, id: \.self) { num in
                    Text(num > 0 ? "+\(num)" : "\(num)")
                        .font(.system(size: 8.5, weight: Int(value.rounded()) == num ? .bold : .regular, design: .monospaced))
                        .foregroundStyle(Int(value.rounded()) == num ? PlataColors.activeKeyGlow : PlataColors.dimEngraving)
                        .frame(maxWidth: .infinity)
                }
            }

            GeometryReader { geo in
                let thumbW: CGFloat = 44
                let trackW = max(geo.size.width - thumbW, 1)
                let normalized = CGFloat((value + 5.0) / 10.0)
                let thumbX = normalized * trackW

                ZStack(alignment: .leading) {
                    // Recessed machined metal track well
                    Capsule()
                        .fill(PlataColors.recessedWell)
                        .frame(height: 12)
                        .overlay(Capsule().stroke(PlataColors.satinSilverDark.opacity(0.85), lineWidth: 1))

                    // Fine center zero index tick
                    Rectangle()
                        .fill(PlataColors.crimsonAccent.opacity(0.8))
                        .frame(width: 1.5, height: 14)
                        .offset(x: geo.size.width / 2 - 0.75)

                    // Chunky satin-silver knurled sliding thumb cap
                    KnurledMetalSurface(horizontal: true)
                        .frame(width: thumbW, height: 24)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(PlataColors.satinSilverLight.opacity(0.65), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.65), radius: 3, y: 2)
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
            let step: CGFloat = 8
            var x: CGFloat = 14
            var idx = 0
            while x < size.width - 14 {
                let len: CGFloat = (idx % 5 == 0) ? 7 : 4
                var p = Path()
                p.move(to: CGPoint(x: x, y: 2)); p.addLine(to: CGPoint(x: x, y: 2 + len))
                p.move(to: CGPoint(x: x, y: size.height - 2)); p.addLine(to: CGPoint(x: x, y: size.height - 2 - len))
                ctx.stroke(p, with: .color(Color.black.opacity(0.45)), lineWidth: 0.9)
                x += step; idx += 1
            }
            var y: CGFloat = 14; idx = 0
            while y < size.height - 14 {
                let len: CGFloat = (idx % 5 == 0) ? 7 : 4
                var p = Path()
                p.move(to: CGPoint(x: 2, y: y)); p.addLine(to: CGPoint(x: 2 + len, y: y))
                p.move(to: CGPoint(x: size.width - 2, y: y)); p.addLine(to: CGPoint(x: size.width - 2 - len, y: y))
                ctx.stroke(p, with: .color(Color.black.opacity(0.45)), lineWidth: 0.9)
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
