import SwiftUI

/// Screen A — Precision Skeuomorphic Monochrome Fast-Shoot Camera (100% Free Forever).
/// Matches the Leica M11 Monochrom × Dieter Rams Braun hardware aesthetic:
/// unobstructed live monochrome viewfinder, recessed glass film-stock window + cylindrical knurled wheel,
/// machined silver optical glass filter turret, concentric lathe-turned crimson-dot shutter, and darkroom entry.
struct CameraScreenView: View {
    @EnvironmentObject private var recipeStore: RecipeStore
    @EnvironmentObject private var negativeVault: NegativeVault

    @StateObject private var camera = CameraSessionManager()
    @State private var activeFilter: OpticalColorFilter = .r25
    @State private var activeFormat: EaselFormat = .fourThree
    @State private var shutterFlashOpacity: Double = 0
    @State private var statusBanner: String?
    @State private var starterPreview = PlataStarterPhoto.create()
    @State private var latestThumb: UIImage?
    @State private var wheelDragAccum: CGFloat = 0

    let onOpenDarkroom: (UIImage?, FilmStock, OpticalColorFilter, EaselFormat) -> Void

    var body: some View {
        VStack(spacing: 0) {
            topTelemetryBar

            viewfinderSection
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            cameraControlDeck
        }
        .background(PlataColors.pitchBlack.ignoresSafeArea())
        .onAppear {
            activeFilter = recipeStore.selectedStock.params.defaultFilter
            camera.start()
            if let latest = negativeVault.latestNegative {
                latestThumb = negativeVault.loadImage(for: latest)
            }
        }
        .onDisappear {
            camera.stop()
        }
        .onChange(of: recipeStore.selectedStockId) { _, _ in
            activeFilter = recipeStore.selectedStock.params.defaultFilter
        }
    }

    private var topTelemetryBar: some View {
        HStack {
            HStack(spacing: 6) {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color(red: 1.0, green: 0.42, blue: 0.40), PlataColors.crimsonAccent, PlataColors.crimsonDeep],
                            center: .topLeading,
                            startRadius: 0.5,
                            endRadius: 5
                        )
                    )
                    .frame(width: 6.5, height: 6.5)
                Text("PLATA")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .tracking(2.8)
                    .foregroundStyle(PlataColors.engravedLabel)
            }

            Spacer()

            Text("ISO \(recipeStore.selectedStock.iso) · \(camera.shutterLabel)")
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(PlataColors.dimEngraving)

            Spacer()

            Button {
                HapticEngine.shared.dialTick()
                let nextEV: Float = camera.evBias >= 1.0 ? -1.0 : (camera.evBias + 0.5)
                camera.setExposureBias(nextEV)
            } label: {
                Text(String(format: "EV %+.1f", camera.evBias))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(abs(camera.evBias) > 0.05 ? PlataColors.activeKeyGlow : PlataColors.engravedLabel.opacity(0.88))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .recessedMetalWell(cornerRadius: 4)
            }
            .buttonStyle(MechanicalPressStyle())
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 7)
        .background(
            LinearGradient(
                colors: [PlataColors.chassisTop, PlataColors.anodizedChassis],
                startPoint: .top,
                endPoint: .bottom
            )
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.black.opacity(0.85)).frame(height: 1)
            }
        )
    }

    private var viewfinderSection: some View {
        GeometryReader { geo in
            ZStack {
                // Machined recessed optical viewfinder housing
                MonochromeMetalView(
                    sourceImage: camera.isUsingSimulatorFallback ? starterPreview : nil,
                    livePixelBuffer: camera.livePixelBuffer,
                    config: MonochromeRenderConfig(
                        params: recipeStore.selectedStock.params,
                        filter: activeFilter,
                        bypassRaw: false,
                        zoom: 1.0,
                        pan: .zero
                    )
                )
                .aspectRatio(activeFormat.ratio, contentMode: .fit)
                .frame(maxWidth: geo.size.width - 18, maxHeight: geo.size.height - 14)
                .overlay { ViewfinderCornerGuides() }
                .overlay { Color.black.opacity(shutterFlashOpacity) }
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.black.opacity(0.9), Color.white.opacity(0.16)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.2
                        )
                )
                .shadow(color: .black.opacity(0.8), radius: 10, y: 4)
                .onTapGesture(count: 2) {
                    HapticEngine.shared.keyClick()
                    activeFormat = activeFormat.next()
                    showStatus("画幅 \(activeFormat.rawValue)")
                }

                if let statusBanner {
                    Text(statusBanner)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(PlataColors.recessedWell.opacity(0.92), in: Capsule())
                        .overlay(Capsule().stroke(PlataColors.satinSilverDark, lineWidth: 0.9))
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 14)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var cameraControlDeck: some View {
        VStack(spacing: 18) {
            // Upper row: Recessed Film-Stock Window + Cylindrical Knurled Wheel | 5 Machined Optical Glass Filters
            HStack(alignment: .center, spacing: 14) {
                filmStockSelector
                Spacer(minLength: 4)
                opticalColorFilterBank
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)

            // Lower row: Recessed Red Darkroom Button | Concentric Lathe-Turned Shutter | Recessed Film Vault Thumb
            HStack(alignment: .center) {
                Button {
                    HapticEngine.shared.keyClick()
                    let img = latestThumb ?? starterPreview
                    onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, activeFormat)
                } label: {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [PlataColors.recessedWellDeep, PlataColors.anodizedChassis],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 52, height: 52)
                            .overlay(
                                Circle()
                                    .stroke(
                                        LinearGradient(
                                            colors: [Color.black.opacity(0.85), Color.white.opacity(0.16)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ),
                                        lineWidth: 1.2
                                    )
                            )

                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.20, green: 0.12, blue: 0.12), Color(red: 0.11, green: 0.07, blue: 0.07)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: 42, height: 42)
                            .overlay(
                                Circle()
                                    .stroke(PlataColors.crimsonAccent.opacity(0.55), lineWidth: 1.0)
                            )

                        Image(systemName: "light.beacon.max.fill")
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(PlataColors.crimsonAccent)
                            .shadow(color: PlataColors.crimsonAccent.opacity(0.55), radius: 5)
                    }
                }
                .buttonStyle(MechanicalPressStyle())
                .accessibilityLabel("进入独立暗房")

                Spacer()

                // Precision Machined Brushed-Aluminum Shutter with Knurled Collar & Domed Enamel Red Dot
                Button {
                    triggerShutter()
                } label: {
                    ZStack {
                        // Deep milled shutter well
                        Circle()
                            .fill(PlataColors.recessedWellDeep)
                            .frame(width: 86, height: 86)
                            .overlay(
                                Circle()
                                    .stroke(
                                        LinearGradient(
                                            colors: [Color.black.opacity(0.9), Color.white.opacity(0.18)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ),
                                        lineWidth: 1.4
                                    )
                            )

                        // Outer machined knurled bezel ring
                        Circle()
                            .strokeBorder(
                                AngularGradient(
                                    colors: [
                                        PlataColors.satinSilverDark,
                                        PlataColors.satinSilverBright,
                                        PlataColors.satinSilverMid,
                                        PlataColors.satinSilverDark,
                                        PlataColors.satinSilverBright,
                                        PlataColors.satinSilverDark
                                    ],
                                    center: .center
                                ),
                                lineWidth: 5
                            )
                            .frame(width: 76, height: 76)
                            .shadow(color: .black.opacity(0.7), radius: 4, y: 2)

                        // Concentric lathe-turned shutter cap
                        LatheTurnedMetalCap(diameter: 62)
                            .shadow(color: .black.opacity(0.55), radius: 2, y: 1.5)

                        // Domed crimson Leica/Braun enamel dot
                        ZStack {
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [
                                            Color(red: 1.0, green: 0.45, blue: 0.42),
                                            PlataColors.crimsonAccent,
                                            PlataColors.crimsonDeep
                                        ],
                                        center: UnitPoint(x: 0.34, y: 0.30),
                                        startRadius: 1,
                                        endRadius: 7.5
                                    )
                                )
                                .frame(width: 12.5, height: 12.5)
                            Circle()
                                .stroke(Color.black.opacity(0.45), lineWidth: 0.7)
                                .frame(width: 12.5, height: 12.5)
                        }
                    }
                }
                .buttonStyle(MechanicalPressStyle(pressedScale: 0.94))
                .accessibilityLabel("拍摄黑白照片")

                Spacer()

                // Recessed negative thumbnail frame -> opens directly in Darkroom
                Button {
                    HapticEngine.shared.keyClick()
                    let img = latestThumb ?? starterPreview
                    onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, activeFormat)
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(PlataColors.recessedWellDeep)
                            .frame(width: 52, height: 52)
                        if let thumb = latestThumb {
                            Image(uiImage: thumb)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .saturation(0)
                        } else {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 16))
                                .foregroundStyle(PlataColors.dimEngraving)
                        }
                    }
                    .recessedMetalWell(cornerRadius: 7)
                }
                .buttonStyle(MechanicalPressStyle())
                .accessibilityLabel("查看底片并进入暗房")
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 18)
        }
        .background(AnodizedDeckBackground(showCornerScrews: true))
    }

    private var filmStockSelector: some View {
        HStack(spacing: 0) {
            // Beveled inset optical glass readout window
            ZStack(alignment: .leading) {
                LinearGradient(
                    colors: [Color(white: 0.04), Color(white: 0.075)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                // Subtle diagonal glass reflection sheen
                LinearGradient(
                    colors: [Color.white.opacity(0.10), .clear, .clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(recipeStore.selectedStock.code)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(PlataColors.engravedLabel)
                        .lineLimit(1)
                    Text(recipeStore.selectedStock.isCustom ? "自定义配方" : recipeStore.selectedStock.displayName)
                        .font(.system(size: 9))
                        .foregroundStyle(recipeStore.selectedStock.isCustom ? PlataColors.activeKeyGlow : PlataColors.dimEngraving)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
            }
            .frame(width: 96, height: 44)

            // Cylindrical 3D knurled stainless roller
            KnurledMetalSurface(horizontal: false)
                .frame(width: 24, height: 44)
                .overlay(
                    Rectangle()
                        .stroke(Color.black.opacity(0.7), lineWidth: 1)
                )
        }
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.black.opacity(0.85), PlataColors.satinSilverDark, Color.white.opacity(0.22)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.2
                )
        )
        .shadow(color: .black.opacity(0.55), radius: 3, y: 2)
        .onTapGesture { cycleFilmStock(step: 1) }
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    let delta = value.translation.height - wheelDragAccum
                    if abs(delta) >= 22 {
                        cycleFilmStock(step: delta > 0 ? 1 : -1)
                        wheelDragAccum = value.translation.height
                    }
                }
                .onEnded { _ in wheelDragAccum = 0 }
        )
    }

    private var opticalColorFilterBank: some View {
        VStack(spacing: 5) {
            HStack(spacing: 0) {
                ForEach(OpticalColorFilter.allCases) { f in
                    Text(f.rawValue)
                        .font(.system(size: 9, weight: activeFilter == f ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(activeFilter == f ? PlataColors.engravedLabel : PlataColors.dimEngraving)
                        .frame(width: 34)
                }
            }
            HStack(spacing: 6) {
                ForEach(OpticalColorFilter.allCases) { f in
                    let isSelected = activeFilter == f
                    Button {
                        HapticEngine.shared.keyClick()
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) {
                            activeFilter = f
                        }
                        showStatus(f.localizedTitle)
                    } label: {
                        ZStack {
                            // Machined silver filter retaining bezel
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: isSelected
                                            ? [PlataColors.satinSilverBright, PlataColors.satinSilverDark]
                                            : [PlataColors.satinSilverDark, Color(white: 0.14)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 28, height: 28)

                            // Physical colored optical glass element with meniscus sheen
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [f.glassColor.opacity(0.95), f.glassColor.opacity(0.65), Color.black.opacity(0.55)],
                                        center: UnitPoint(x: 0.42, y: 0.38),
                                        startRadius: 1,
                                        endRadius: 13
                                    )
                                )
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Circle()
                                        .trim(from: 0.56, to: 0.86)
                                        .stroke(Color.white.opacity(0.45), lineWidth: 1.4)
                                        .frame(width: 17, height: 17)
                                )
                        }
                        .shadow(color: isSelected ? Color.black.opacity(0.75) : .clear, radius: 2, y: 1)
                    }
                    .buttonStyle(MechanicalPressStyle())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .recessedMetalWell(cornerRadius: 19)
        }
    }

    private func cycleFilmStock(step: Int) {
        let all = recipeStore.stocks
        guard !all.isEmpty,
              let cur = all.firstIndex(where: { $0.id == recipeStore.selectedStockId }) else { return }
        let next = (cur + step + all.count) % all.count
        HapticEngine.shared.dialTick()
        recipeStore.selectStock(all[next].id)
        showStatus("\(all[next].code) · \(all[next].displayName)")
    }

    private func triggerShutter() {
        HapticEngine.shared.shutterRelease()
        withAnimation(.easeOut(duration: 0.06)) { shutterFlashOpacity = 0.85 }
        withAnimation(.easeIn(duration: 0.16).delay(0.06)) { shutterFlashOpacity = 0.0 }

        let stock = recipeStore.selectedStock
        let filter = activeFilter
        let format = activeFormat

        Task {
            guard let rawNegative = await camera.captureFullResolutionNegative() else { return }
            _ = negativeVault.saveNegative(image: rawNegative, stockId: stock.id, filter: filter, format: format)
            latestThumb = rawNegative

            let config = MonochromeRenderConfig(params: stock.params, filter: filter)
            if let printImage = MonochromeEngine.shared.renderFinalPrint(source: rawNegative, format: format, config: config) {
                try? await MonochromeEngine.shared.saveToPhotoLibrary(printImage)
                showStatus("已保存 · \(stock.code)")
            }
        }
    }

    private func showStatus(_ msg: String) {
        withAnimation(.easeOut(duration: 0.15)) { statusBanner = msg }
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await MainActor.run {
                withAnimation(.easeIn(duration: 0.25)) {
                    if statusBanner == msg { statusBanner = nil }
                }
            }
        }
    }
}

private struct ViewfinderCornerGuides: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let len: CGFloat = 18
            let pad: CGFloat = 12
            Path { p in
                p.move(to: CGPoint(x: pad, y: pad + len)); p.addLine(to: CGPoint(x: pad, y: pad)); p.addLine(to: CGPoint(x: pad + len, y: pad))
                p.move(to: CGPoint(x: w - pad - len, y: pad)); p.addLine(to: CGPoint(x: w - pad, y: pad)); p.addLine(to: CGPoint(x: w - pad, y: pad + len))
                p.move(to: CGPoint(x: pad, y: h - pad - len)); p.addLine(to: CGPoint(x: pad, y: h - pad)); p.addLine(to: CGPoint(x: pad + len, y: h - pad))
                p.move(to: CGPoint(x: w - pad - len, y: h - pad)); p.addLine(to: CGPoint(x: w - pad, y: h - pad)); p.addLine(to: CGPoint(x: w - pad, y: h - pad - len))
            }
            .stroke(Color.white.opacity(0.42), lineWidth: 0.9)
        }
        .allowsHitTesting(false)
    }
}
