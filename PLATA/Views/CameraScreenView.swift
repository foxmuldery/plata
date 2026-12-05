import SwiftUI

/// Screen A — Precision Skeuomorphic Monochrome Fast-Shoot Camera (100% Free Forever).
/// Matches the Leica M11 Monochrom × Dieter Rams Braun aesthetic:
/// unobstructed live monochrome viewfinder, knurled film-stock wheel, 5 optical glass color filters,
/// machined aluminum crimson-dot shutter, and independent darkroom entry button.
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
            // Top technical readout bar (ISO · SHUTTER · EV)
            topTelemetryBar

            // Unobstructed monochrome live viewfinder (WYSIWYG crop)
            viewfinderSection
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Pristine machined anodized aluminum camera control deck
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
            Text("ISO \(recipeStore.selectedStock.iso)")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
            Spacer()
            Text(camera.shutterLabel)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(PlataColors.engravedLabel.opacity(0.85))
            Spacer()
            Button {
                HapticEngine.shared.dialTick()
                let nextEV: Float = camera.evBias >= 1.0 ? -1.0 : (camera.evBias + 0.5)
                camera.setExposureBias(nextEV)
            } label: {
                Text(String(format: "EV %+.1f", camera.evBias))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(abs(camera.evBias) > 0.05 ? PlataColors.activeKeyGlow : PlataColors.engravedLabel.opacity(0.85))
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var viewfinderSection: some View {
        GeometryReader { geo in
            ZStack {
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
                .frame(maxWidth: geo.size.width - 16, maxHeight: geo.size.height - 12)
                .overlay {
                    // Minimal Leica rangefinder corner frame lines
                    ViewfinderCornerGuides()
                }
                .overlay {
                    Color.black.opacity(shutterFlashOpacity)
                }
                .onTapGesture(count: 2) {
                    HapticEngine.shared.keyClick()
                    activeFormat = activeFormat.next()
                    showStatus("画幅 \(activeFormat.rawValue)")
                }

                if let statusBanner {
                    Text(statusBanner)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.black.opacity(0.76), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.8))
                        .transition(.opacity)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 14)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var cameraControlDeck: some View {
        VStack(spacing: 18) {
            // Upper row: Film-stock window + knurled rotary wheel (left) | 5 Optical Color Filters (right)
            HStack(alignment: .center, spacing: 14) {
                filmStockSelector
                Spacer(minLength: 4)
                opticalColorFilterBank
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)

            // Lower row: Red Darkroom Safelight button (left) | Brushed Aluminum Shutter (center) | Gallery Thumb (right)
            HStack(alignment: .center) {
                // Independent Darkroom entrance
                Button {
                    HapticEngine.shared.keyClick()
                    let img = latestThumb ?? starterPreview
                    onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, activeFormat)
                } label: {
                    ZStack {
                        Circle()
                            .fill(PlataColors.recessedWell)
                            .frame(width: 50, height: 50)
                            .overlay(Circle().stroke(PlataColors.satinSilverDark.opacity(0.8), lineWidth: 1.2))
                        Image(systemName: "light.beacon.max.fill")
                            .font(.system(size: 19, weight: .medium))
                            .foregroundStyle(PlataColors.crimsonAccent)
                            .shadow(color: PlataColors.crimsonAccent.opacity(0.55), radius: 6)
                    }
                }
                .accessibilityLabel("进入独立暗房")

                Spacer()

                // Precision machined brushed-aluminum shutter with crimson dot
                Button {
                    triggerShutter()
                } label: {
                    ZStack {
                        Circle()
                            .fill(PlataColors.recessedWell)
                            .frame(width: 82, height: 82)
                        Circle()
                            .fill(
                                AngularGradient(
                                    colors: [
                                        PlataColors.satinSilverMid,
                                        PlataColors.satinSilverLight,
                                        PlataColors.satinSilverDark,
                                        PlataColors.satinSilverLight,
                                        PlataColors.satinSilverMid
                                    ],
                                    center: .center
                                )
                            )
                            .frame(width: 72, height: 72)
                            .overlay(Circle().stroke(Color.black.opacity(0.45), lineWidth: 1.5))
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [PlataColors.satinSilverLight, PlataColors.satinSilverMid],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 54, height: 54)
                            .overlay(Circle().stroke(Color.black.opacity(0.28), lineWidth: 1))
                        Circle()
                            .fill(PlataColors.crimsonAccent)
                            .frame(width: 11, height: 11)
                            .shadow(color: Color.black.opacity(0.45), radius: 1, y: 1)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("拍摄黑白照片")

                Spacer()

                // Latest shot thumbnail -> opens directly in Darkroom
                Button {
                    HapticEngine.shared.keyClick()
                    let img = latestThumb ?? starterPreview
                    onOpenDarkroom(img, recipeStore.selectedStock, activeFilter, activeFormat)
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(PlataColors.recessedWell)
                            .frame(width: 50, height: 50)
                        if let thumb = latestThumb {
                            Image(uiImage: thumb)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 44, height: 44)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .saturation(0)
                        } else {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 16))
                                .foregroundStyle(PlataColors.dimEngraving)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(PlataColors.satinSilverDark.opacity(0.8), lineWidth: 1.2)
                    )
                }
                .accessibilityLabel("查看底片并进入暗房")
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 18)
        }
        .background(AnodizedDeckBackground())
    }

    private var filmStockSelector: some View {
        HStack(spacing: 0) {
            // Recessed film stock code window
            VStack(alignment: .leading, spacing: 2) {
                Text(recipeStore.selectedStock.code)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.engravedLabel)
                    .lineLimit(1)
                Text(recipeStore.selectedStock.isCustom ? "自定义" : recipeStore.selectedStock.displayName)
                    .font(.system(size: 9))
                    .foregroundStyle(recipeStore.selectedStock.isCustom ? PlataColors.activeKeyGlow : PlataColors.dimEngraving)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(width: 92, height: 42, alignment: .leading)
            .background(PlataColors.recessedWell)

            // Vertical knurled rotary wheel (drag vertically or tap to cycle stocks)
            KnurledMetalSurface(horizontal: false)
                .frame(width: 22, height: 42)
                .overlay(Rectangle().stroke(Color.black.opacity(0.6), lineWidth: 1))
        }
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(PlataColors.satinSilverDark, lineWidth: 1.2)
        )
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
                        .font(.system(size: 9.5, weight: activeFilter == f ? .bold : .regular, design: .monospaced))
                        .foregroundStyle(activeFilter == f ? PlataColors.engravedLabel : PlataColors.dimEngraving)
                        .frame(width: 34)
                }
            }
            HStack(spacing: 6) {
                ForEach(OpticalColorFilter.allCases) { f in
                    let isSelected = activeFilter == f
                    Button {
                        HapticEngine.shared.keyClick()
                        activeFilter = f
                        showStatus(f.localizedTitle)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(f.glassColor)
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Circle()
                                        .fill(
                                            RadialGradient(
                                                colors: [Color.white.opacity(0.35), .clear],
                                                center: .topLeading,
                                                startRadius: 1,
                                                endRadius: 12
                                            )
                                        )
                                )
                            if isSelected {
                                Circle()
                                    .stroke(PlataColors.satinSilverLight, lineWidth: 2.0)
                                    .frame(width: 27, height: 27)
                            }
                        }
                        .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(PlataColors.recessedWell, in: Capsule())
            .overlay(Capsule().stroke(PlataColors.satinSilverDark.opacity(0.8), lineWidth: 1))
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
                // Top-left
                p.move(to: CGPoint(x: pad, y: pad + len)); p.addLine(to: CGPoint(x: pad, y: pad)); p.addLine(to: CGPoint(x: pad + len, y: pad))
                // Top-right
                p.move(to: CGPoint(x: w - pad - len, y: pad)); p.addLine(to: CGPoint(x: w - pad, y: pad)); p.addLine(to: CGPoint(x: w - pad, y: pad + len))
                // Bottom-left
                p.move(to: CGPoint(x: pad, y: h - pad - len)); p.addLine(to: CGPoint(x: pad, y: h - pad)); p.addLine(to: CGPoint(x: pad + len, y: h - pad))
                // Bottom-right
                p.move(to: CGPoint(x: w - pad - len, y: h - pad)); p.addLine(to: CGPoint(x: w - pad, y: h - pad)); p.addLine(to: CGPoint(x: w - pad, y: h - pad - len))
            }
            .stroke(Color.white.opacity(0.45), lineWidth: 1.0)
        }
        .allowsHitTesting(false)
    }
}
