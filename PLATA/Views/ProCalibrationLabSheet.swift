import PhotosUI
import SwiftUI
import UIKit

private enum CalibrationTab: String, CaseIterable, Identifiable {
    case curve   = "H&D 曲线"
    case grain   = "颗粒晶体"
    case optics  = "光学锐度"
    case spectra = "光谱调色"

    var id: String { rawValue }

    var localizedLabel: String {
        switch self {
        case .grain: return PlataL10n.translate("颗粒")
        default:     return PlataL10n.translate(rawValue)
        }
    }
}

private struct CalibrationShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// Hidden Pro Photographer Optical Calibration Bench (unlocked via 5 taps on version pill in Diagnostics).
/// Allows real-time tuning of every sensitometric, MTF/Callier, grain morphology, and spectral parameter
/// on any of the 6 built-in PLATA stocks, with one-tap JSON profile export & import.
struct ProCalibrationLabSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var recipeStore: RecipeStore
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared

    @State private var feedbackFailure: FeedbackFailure?
    @State private var selectedStockId: String = "street_400"
    @State private var activeFilter: OpticalColorFilter = .off
    @State private var activeTab: CalibrationTab = .curve
    @State private var loupeEnabled: Bool = false
    @State private var testImage: UIImage = PlataStarterPhoto.create()
    @State private var pickerItem: PhotosPickerItem?

    @State private var shareItem: CalibrationShareItem?
    @State private var showImportSheet: Bool = false
    @State private var importText: String = ""
    @State private var statusBanner: String?

    private var activeStock: FilmStock {
        recipeStore.stocks.first(where: { $0.id == selectedStockId }) ?? FilmStock.builtInStocks[2]
    }

    private var activeParams: DarkroomRecipeParams {
        activeStock.params
    }

    private var isStockModified: Bool {
        recipeStore.calibrationOverrides[selectedStockId] != nil
    }

    var body: some View {
        VStack(spacing: 0) {
            topHeader
            livePreviewSection
            stockSelectorStrip
            tabSelectorBar

            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    switch activeTab {
                    case .curve:
                        hdCurveSliders
                    case .grain:
                        grainSliders
                    case .optics:
                        opticsSliders
                    case .spectra:
                        spectralAndToningControls
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 20)
            }

            bottomActionDock
        }
        .background(PlataColors.anodizedChassis.ignoresSafeArea())
        .feedbackOnFailure($feedbackFailure)
        .preferredColorScheme(.dark)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    await MainActor.run {
                        testImage = img
                        HapticEngine.shared.filmLoadConfirm()
                        showStatus("已载入自定义标定样片")
                    }
                }
            }
        }
        .sheet(item: $shareItem) { item in
            ActivityShareSheet(fileURL: item.url)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showImportSheet) {
            importJSONSheet
        }
    }

    // MARK: - Top Header

    private var topHeader: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(PlataColors.crimsonAccent)
                .frame(width: 7, height: 7)
            Text("PRO CALIBRATION LAB")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .tracking(1.6)
                .foregroundStyle(PlataColors.engravedLabel)

            if isStockModified {
                Text("MOD")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(PlataColors.crimsonAccent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(PlataColors.crimsonAccent.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
            }

            Spacer()

            PhotosPicker(selection: $pickerItem, matching: .images) {
                HStack(spacing: 4) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 11, weight: .semibold))
                    Text("样片")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(PlataColors.satinSilverLight)
                .padding(.horizontal, 9)
                .frame(height: 30)
                .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(PlataColors.satinSilverDark, lineWidth: 0.8))
            }
            .buttonStyle(.plain)

            Button {
                HapticEngine.shared.keyClick()
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PlataColors.engravedLabel)
                    .frame(width: 30, height: 30)
                    .background(PlataColors.recessedWell, in: Circle())
                    .overlay(Circle().stroke(PlataColors.satinSilverDark, lineWidth: 0.8))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
    }

    // MARK: - Live Preview Bench

    private var livePreviewSection: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topLeading) {
                MonochromeMetalView(
                    sourceImage: testImage,
                    frameBridge: nil,
                    config: MonochromeRenderConfig(
                        params: activeParams,
                        filter: activeFilter,
                        bypassRaw: false,
                        zoom: loupeEnabled ? 2.2 : 1.0,
                        pan: .zero,
                        grainSeed: 73.0,
                        maxAutoGain: opticalPrefs.activeMaxAutoGain,
                        useSpectralLUT: opticalPrefs.spectralEngineEnabled
                    )
                )
                .frame(height: 210)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 0.9)
                )
                .onTapGesture(count: 2) {
                    HapticEngine.shared.switchSnap()
                    loupeEnabled.toggle()
                }

                // Top-left live optical readout pill
                HStack(spacing: 6) {
                    Text(activeStock.code)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                    Text("·")
                        .foregroundStyle(PlataColors.dimEngraving)
                    Text(opticalPrefs.spectralEngineEnabled ? "81-λ" : "3-CH")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PlataColors.satinSilverLight)
                    if loupeEnabled {
                        Text("· 1:1 2.2×")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(PlataColors.crimsonAccent)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 5))
                .padding(8)

                // Top-right 1:1 Loupe toggle button
                Button {
                    HapticEngine.shared.switchSnap()
                    loupeEnabled.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "scope")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(loupeEnabled ? "1:1 ON" : "1:1")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    }
                    .foregroundStyle(loupeEnabled ? .white : PlataColors.satinSilverLight)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        (loupeEnabled ? PlataColors.crimsonAccent.opacity(0.85) : Color.black.opacity(0.75)),
                        in: RoundedRectangle(cornerRadius: 5)
                    )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .topTrailing)
                .padding(8)

                if let statusBanner {
                    Text(statusBanner)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.86), in: Capsule())
                        .overlay(Capsule().stroke(PlataColors.crimsonAccent.opacity(0.75), lineWidth: 0.8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 8)
                }
            }

            // Quick filter preview strip
            HStack(spacing: 6) {
                ForEach(OpticalColorFilter.allCases) { f in
                    let isOn = activeFilter == f
                    Button {
                        HapticEngine.shared.dialTick()
                        activeFilter = f
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(f.glassColor)
                                .frame(width: 7, height: 7)
                                .overlay(Circle().stroke(Color.white.opacity(0.45), lineWidth: 0.5))
                            Text(f.rawValue)
                                .font(.system(size: 10, weight: isOn ? .bold : .medium, design: .monospaced))
                                .foregroundStyle(isOn ? .white : PlataColors.dimEngraving)
                        }
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(isOn ? PlataColors.anodizedDeckTop : PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(isOn ? PlataColors.satinSilverLight.opacity(0.65) : PlataColors.satinSilverDark.opacity(0.55), lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - Stock Selector Strip

    private var stockSelectorStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(FilmStock.builtInStocks) { base in
                    let isSelected = selectedStockId == base.id
                    let modified = recipeStore.calibrationOverrides[base.id] != nil
                    Button {
                        HapticEngine.shared.keyClick()
                        selectedStockId = base.id
                    } label: {
                        HStack(spacing: 4) {
                            if modified {
                                Circle()
                                    .fill(PlataColors.crimsonAccent)
                                    .frame(width: 5, height: 5)
                            }
                            Text(base.code)
                                .font(.system(size: 10.5, weight: isSelected ? .bold : .medium, design: .monospaced))
                                .foregroundStyle(isSelected ? .white : PlataColors.dimEngraving)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(
                            isSelected ? PlataColors.anodizedDeckTop : PlataColors.recessedWell,
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(isSelected ? PlataColors.crimsonAccent.opacity(0.85) : PlataColors.satinSilverDark.opacity(0.7), lineWidth: 0.9)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Parameter Group Tabs

    private var tabSelectorBar: some View {
        HStack(spacing: 6) {
            ForEach(CalibrationTab.allCases) { tab in
                let isOn = activeTab == tab
                Button {
                    HapticEngine.shared.keyClick()
                    activeTab = tab
                } label: {
                    Text(tab.localizedLabel)
                        .font(.system(size: 11, weight: isOn ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(isOn ? .white : PlataColors.dimEngraving)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(isOn ? PlataColors.anodizedDeckTop : PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 7))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(isOn ? PlataColors.satinSilverLight.opacity(0.5) : Color.white.opacity(0.08), lineWidth: 0.8)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    // MARK: - Parameter Sliders

    private func updateParam(_ mutate: (inout DarkroomRecipeParams) -> Void) {
        var next = activeParams
        mutate(&next)
        recipeStore.updateBuiltInCalibration(stockId: selectedStockId, params: next)
    }

    private func paramSlider(
        title: String,
        subtitle: String,
        value: Float,
        range: ClosedRange<Float>,
        format: String = "%.3f",
        onChange: @escaping (Float) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(PlataColors.engravedLabel)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(PlataColors.dimEngraving)
                }
                Spacer()
                Text(String(format: format, value))
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(PlataColors.satinSilverLight)
            }
            Slider(
                value: Binding(
                    get: { Double(value) },
                    set: { onChange(Float($0)) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            .tint(PlataColors.crimsonAccent)
        }
        .padding(11)
        .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.08), lineWidth: 0.7))
    }

    private var hdCurveSliders: some View {
        VStack(spacing: 9) {
            paramSlider(
                title: "BASE CONTRAST (Gbar)",
                subtitle: "乳剂基础反差斜率 · 默认约 0.78–1.38",
                value: activeParams.baseContrast,
                range: 0.55...1.85,
                format: "%.2f"
            ) { v in updateParam { $0.baseContrast = v } }

            paramSlider(
                title: "ASYMMETRY (nu)",
                subtitle: "趾部/肩部不对称度 · >1 舒展长趾，<1 压实死黑",
                value: activeParams.nu,
                range: 0.40...2.00,
                format: "%.2f"
            ) { v in updateParam { $0.nu = v } }

            paramSlider(
                title: "BLACK FLOOR (Dmin)",
                subtitle: "暗部黑位托底/底雾 · 0.003 死黑 / 0.052 烟熏雾",
                value: activeParams.blackFloor,
                range: 0.000...0.090
            ) { v in updateParam { $0.blackFloor = v } }

            paramSlider(
                title: "WHITE CEILING (Dmax Paper)",
                subtitle: "相纸高光肩部封顶 · 保留纸基质感",
                value: activeParams.whiteCeil,
                range: 0.880...1.000
            ) { v in updateParam { $0.whiteCeil = v } }

            paramSlider(
                title: "PIVOT EV",
                subtitle: "18% 灰中调曝光偏移 · 正值偏暗迫冲，负值偏亮",
                value: activeParams.pivotEV,
                range: -0.45...0.60,
                format: "%+.2f EV"
            ) { v in updateParam { $0.pivotEV = v } }
        }
    }

    private var grainSliders: some View {
        VStack(spacing: 9) {
            paramSlider(
                title: "GRAIN STRENGTH (RMS)",
                subtitle: "中灰银盐颗粒强度标准差",
                value: activeParams.grainStrength,
                range: 0.000...0.110
            ) { v in updateParam { $0.grainStrength = v } }

            paramSlider(
                title: "CRYSTAL SCALE",
                subtitle: "单粒银盐晶体物理直径 (@3000px 基准)",
                value: activeParams.grainSize,
                range: 0.65...3.20,
                format: "%.2f px"
            ) { v in updateParam { $0.grainSize = v } }

            paramSlider(
                title: "CLUMP MIX",
                subtitle: "粗聚团与微晶混合比例 · 高感卷更高",
                value: activeParams.grainClumpMix,
                range: 0.05...0.80,
                format: "%.2f"
            ) { v in updateParam { $0.grainClumpMix = v } }

            paramSlider(
                title: "CRYSTAL MORPHOLOGY",
                subtitle: "0.0 扁平片状晶体(丝滑) ↔ 1.0 立方体银粒(硬朗脆感)",
                value: activeParams.grainMorphology,
                range: 0.00...1.00,
                format: "%.2f"
            ) { v in updateParam { $0.grainMorphology = v } }

            paramSlider(
                title: "SHADOW FLOOR GRAIN",
                subtitle: "暗部相纸基底颗粒残留权重",
                value: activeParams.grainShadowFloor,
                range: 0.02...0.35,
                format: "%.2f"
            ) { v in updateParam { $0.grainShadowFloor = v } }
        }
    }

    private var opticsSliders: some View {
        VStack(spacing: 9) {
            paramSlider(
                title: "FILM RESOLUTION MTF SOFTNESS",
                subtitle: "颗粒前线性域柔化 · 抵消手机算法过锐，让画面由颗粒构成",
                value: activeParams.filmSoftness,
                range: 0.00...0.45,
                format: "%.2f"
            ) { v in updateParam { $0.filmSoftness = v } }

            paramSlider(
                title: "CALLIER Q-FACTOR BITE",
                subtitle: "金属银粒卡利尔散射 · 强化中灰密度区脆度",
                value: activeParams.callierQ,
                range: 0.00...0.38,
                format: "%.2f"
            ) { v in updateParam { $0.callierQ = v } }

            paramSlider(
                title: "ADJACENCY ACUTANCE (DoG)",
                subtitle: "显影边缘邻近效应微反差",
                value: activeParams.acutanceAmount,
                range: -0.20...0.45,
                format: "%+.2f"
            ) { v in updateParam { $0.acutanceAmount = v } }

            paramSlider(
                title: "HALATION GLOW",
                subtitle: "线性域双半径高光光晕强度",
                value: activeParams.halationGlow,
                range: 0.00...0.45,
                format: "%.2f"
            ) { v in updateParam { $0.halationGlow = v } }

            paramSlider(
                title: "HALATION THRESHOLD",
                subtitle: "高光溢光触发线性曝光阈值",
                value: activeParams.halationThresh,
                range: 0.55...1.30,
                format: "%.2f"
            ) { v in updateParam { $0.halationThresh = v } }
        }
    }

    private var spectralAndToningControls: some View {
        VStack(spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("81-λ CONTINUOUS SPECTRAL ATLAS")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(PlataColors.engravedLabel)
                    Text("关闭或修改下方 RGB 权重将切换为自定义三通道光谱")
                        .font(.system(size: 10))
                        .foregroundStyle(PlataColors.dimEngraving)
                }
                Spacer()
                MechanicalCameraLeverSwitch(
                    isOn: Binding(
                        get: { opticalPrefs.spectralEngineEnabled },
                        set: { next in
                            opticalPrefs.spectralEngineEnabled = next
                            HapticEngine.shared.switchSnap()
                            SoundEngine.shared.playSwitchSnap()
                        }
                    ),
                    label: "81-λ CONTINUOUS SPECTRAL ATLAS"
                )
            }
            .padding(11)
            .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.08), lineWidth: 0.7))

            paramSlider(
                title: "RED SENSITIVITY (wR)",
                subtitle: "红光灵敏度 · 自动归一化总和 = 1.0",
                value: activeParams.filmWeightR,
                range: 0.005...0.50,
                format: "%.3f"
            ) { v in updateNormalizedWeights(r: v, g: activeParams.filmWeightG, b: activeParams.filmWeightB) }

            paramSlider(
                title: "GREEN SENSITIVITY (wG)",
                subtitle: "绿光灵敏度 · 影响植被与亚洲肤色明度",
                value: activeParams.filmWeightG,
                range: 0.10...0.70,
                format: "%.3f"
            ) { v in updateNormalizedWeights(r: activeParams.filmWeightR, g: v, b: activeParams.filmWeightB) }

            paramSlider(
                title: "BLUE SENSITIVITY (wB)",
                subtitle: "蓝光灵敏度 · 影响天空明度与卤化银本征感色",
                value: activeParams.filmWeightB,
                range: 0.10...0.75,
                format: "%.3f"
            ) { v in updateNormalizedWeights(r: activeParams.filmWeightR, g: activeParams.filmWeightG, b: v) }

            // Default Paper Toning selector
            HStack(spacing: 8) {
                ForEach(PaperToning.allCases) { tone in
                    let isOn = activeParams.toning == tone
                    Button {
                        HapticEngine.shared.switchSnap()
                        updateParam { $0.toning = tone }
                    } label: {
                        Text("\(tone.rawValue) · \(tone.localizedTitle)")
                            .font(.system(size: 10.5, weight: isOn ? .bold : .medium, design: .monospaced))
                            .foregroundStyle(isOn ? .white : PlataColors.dimEngraving)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(isOn ? PlataColors.anodizedDeckTop : PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 7))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7)
                                    .stroke(isOn ? PlataColors.crimsonAccent.opacity(0.8) : PlataColors.satinSilverDark.opacity(0.6), lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func updateNormalizedWeights(r: Float, g: Float, b: Float) {
        let sum = max(r + g + b, 1e-4)
        updateParam {
            $0.filmWeightR = r / sum
            $0.filmWeightG = g / sum
            $0.filmWeightB = b / sum
        }
    }

    // MARK: - Bottom Action Dock

    private var bottomActionDock: some View {
        HStack(spacing: 8) {
            Button {
                HapticEngine.shared.switchSnap()
                recipeStore.resetBuiltInCalibration(stockId: selectedStockId)
                showStatus("已重置 \(activeStock.code) 出厂曲线")
            } label: {
                Text("重置本卷")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.satinSilverLight)
                    .frame(height: 44)
                    .padding(.horizontal, 12)
                    .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(PlataColors.satinSilverDark, lineWidth: 0.8))
            }
            .buttonStyle(.plain)

            Button {
                HapticEngine.shared.keyClick()
                importText = UIPasteboard.general.string ?? ""
                showImportSheet = true
            } label: {
                Text(l10n.tr("导入 JSON"))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(PlataColors.engravedLabel)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(PlataColors.satinSilverDark, lineWidth: 0.8))
            }
            .buttonStyle(.plain)

            Button {
                exportCalibrationProfile()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 12, weight: .semibold))
                    Text(l10n.tr("导出校准 JSON"))
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(PlataColors.crimsonAccent, in: RoundedRectangle(cornerRadius: 9))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .background(PlataColors.anodizedDeckBot)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.8)
        }
    }

    private var importJSONSheet: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text("粘贴专业摄影师导出的 Ag47 Calibration JSON，即可一键同步 6 款胶卷参数。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(PlataColors.dimEngraving)
                    .frame(maxWidth: .infinity, alignment: .leading)

                TextEditor(text: $importText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(PlataColors.satinSilverDark, lineWidth: 0.8))

                HStack(spacing: 10) {
                    Button(l10n.tr("取消")) {
                        showImportSheet = false
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 9))

                    Button("验证并导入") {
                        do {
                            let count = try recipeStore.importCalibrationJSON(importText)
                            HapticEngine.shared.filmLoadConfirm()
                            showImportSheet = false
                            showStatus("已导入 \(count) 款胶卷专业校准")
                        } catch {
                            showStatus("导入失败：\(error.localizedDescription)")
                        }
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(PlataColors.crimsonAccent, in: RoundedRectangle(cornerRadius: 9))
                }
            }
            .padding(16)
            .background(PlataColors.anodizedChassis.ignoresSafeArea())
            .navigationTitle(l10n.tr("导入专业校准 JSON"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }

    private func exportCalibrationProfile() {
        do {
            let json = try recipeStore.exportCalibrationJSON()
            let fmt = DateFormatter()
            fmt.dateFormat = "yyyyMMdd_HHmm"
            let filename = "Ag47_Calibration_v\(LaunchDiagnosticsLogger.appVersion)_\(fmt.string(from: Date())).json"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            try json.write(to: url, atomically: true, encoding: .utf8)
            HapticEngine.shared.filmLoadConfirm()
            shareItem = CalibrationShareItem(url: url)
        } catch {
            feedbackFailure = FeedbackFailure(.export, l10n.tr("导出失败，请重试"))
        }
    }

    private func showStatus(_ message: String) {
        statusBanner = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            if statusBanner == message {
                statusBanner = nil
            }
        }
    }
}
