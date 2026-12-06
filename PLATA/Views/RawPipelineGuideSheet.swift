import SwiftUI

/// Dedicated German Precision Optical Manual explaining PLATA's 4 RAW / Capture Pipelines,
/// why smartphone ISP multi-frame oversharpening creates "plastic digital edges",
/// and letting photographers select their preferred pipeline directly inside Settings.
struct RawPipelineGuideSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var opticalPrefs = OpticalPreferences.shared
    @ObservedObject private var l10n = PlataL10n.shared

    let onModeChanged: (() -> Void)?

    init(onModeChanged: (() -> Void)? = nil) {
        self.onModeChanged = onModeChanged
    }

    private struct ModeSpec: Identifiable {
        var id: CaptureSourceMode { mode }
        let mode: CaptureSourceMode
        let tag: String
        let title: String
        let bestFor: String
        let sharpnessLabel: String
        let lowLightLabel: String
        let speedLabel: String
        let detail: String
    }

    private var specs: [ModeSpec] {
        [
            ModeSpec(
                mode: .autoRAW,
                tag: "DEFAULT",
                title: l10n.tr("AUTO RAW · 智能光学路由"),
                bestFor: l10n.tr("全天候街拍 / 日常默认首选"),
                sharpnessLabel: l10n.tr("零算法白边"),
                lowLightLabel: l10n.tr("暗光自动护噪"),
                speedLabel: l10n.tr("极快"),
                detail: l10n.tr("光线充足（ISO < 1200）自动直采 12MP 纯 Bayer RAW 绕开手机算法过锐；进入暗光高感场景自动切换 ProRAW 或防噪保护流，无需手动来回切换。")
            ),
            ModeSpec(
                mode: .bayerRAW,
                tag: "PURE",
                title: l10n.tr("纯 12MP Bayer RAW（零算法底片）"),
                bestFor: l10n.tr("晴天街拍 / 暗房深度二次冲印 / 纯粹胶片质感"),
                sharpnessLabel: l10n.tr("100% 零锐化"),
                lowLightLabel: l10n.tr("保留原始微噪"),
                speedLabel: "~50ms",
                detail: l10n.tr("彻底跳过手机多帧融合、局部色调映射与强力锐化，直取 CMOS 光电二极管线性原始数据，再由 PLATA 81-λ 光谱引擎与银盐颗粒接管成像。注：极暗夜景噪点会更原始，非支持机型自动优雅回退。")
            ),
            ModeSpec(
                mode: .proRAW,
                tag: "PRO",
                title: l10n.tr("线性 ProRAW（零局部映射）"),
                bestFor: l10n.tr("大光比逆光 / 夜景建筑 / iPhone Pro 机型"),
                sharpnessLabel: l10n.tr("绕开重度过锐"),
                lowLightLabel: l10n.tr("多帧降噪极强"),
                speedLabel: l10n.tr("中等"),
                detail: l10n.tr("保留多帧合成的超高动态范围与暗部干净信噪比，同时关闭局部硬拉反差与塑料白边；单张 DNG 体积较大（约 25–45 MB），仅在支持 ProRAW 的 Pro 机型启用。")
            ),
            ModeSpec(
                mode: .processed,
                tag: "LITE",
                title: l10n.tr("STANDARD · 标准光学流 + 双向反锐化"),
                bestFor: l10n.tr("高频抓拍 / 节省手机存储空间 / 老机型"),
                sharpnessLabel: l10n.tr("前端反锐化柔化"),
                lowLightLabel: l10n.tr("系统多帧降噪"),
                speedLabel: l10n.tr("最快 / 体积最小"),
                detail: l10n.tr("采用标准影像流，写入速度最快、占用空间最小。PLATA 会在 Metal 着色器前端主动施加物理双向平滑，柔化手机系统自带的生硬数码锐化边缘后再叠加银盐颗粒。")
            )
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    // Optical Signal-Path Comparison Diagram
                    signalPathDiagram

                    // Section header
                    HStack(spacing: 8) {
                        CrimsonPilotDot(size: 6)
                        Text(l10n.tr("SELECT PIPELINE · 点选切换当前采集模式"))
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .tracking(1.1)
                            .foregroundStyle(PlataColors.dimEngraving)
                    }
                    .padding(.top, 2)

                    // 4 Interactive Mode Dossier Cards
                    ForEach(specs) { spec in
                        modeCard(spec)
                    }

                    // Paired DNG Switch Card
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            CrimsonPilotDot(size: 6)
                            Text("ARCHIVAL DNG · 原生底片保存策略")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .tracking(1.1)
                                .foregroundStyle(PlataColors.dimEngraving)
                        }

                        HStack(spacing: 12) {
                            Image(systemName: "doc.badge.gearshape")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(PlataColors.satinSilverLight)
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(l10n.tr("相册同步保留 DNG 底片"))
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(PlataColors.engravedLabel)
                                Text(l10n.tr("启用 Bayer RAW / ProRAW 时配对写入无损 DNG"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(PlataColors.dimEngraving)
                                    .fixedSize(horizontal: false, vertical: true)
                            }

                            MechanicalCameraLeverSwitch(
                                isOn: Binding(
                                    get: { opticalPrefs.saveRawDNGToPhotos },
                                    set: { next in
                                        opticalPrefs.saveRawDNGToPhotos = next
                                        HapticEngine.shared.switchSnap()
                                        SoundEngine.shared.playSwitchSnap()
                                        onModeChanged?()
                                    }
                                ),
                                label: l10n.tr("相册同步保留 DNG 底片")
                            )
                        }
                        .padding(14)
                        .cncRecessedWell(cornerRadius: 11)
                    }

                    // Quick Decision Cheat Sheet
                    decisionCheatSheet
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(PlataColors.anodizedChassis.ignoresSafeArea())
            .navigationTitle(l10n.t(.rawPipelineTitle))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l10n.tr("完成")) { dismiss() }
                        .foregroundStyle(PlataColors.satinSilverLight)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var signalPathDiagram: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(l10n.tr("WHY RAW MATTERS · 为什么银盐黑白需要绕开手机算法锐化？"))
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0))

            Text("现代手机默认相机为了讨好直出观感，会对树叶、建筑边缘和皮肤施加激进的多帧锐化与局部提亮，转黑白后极易出现生硬的“数码塑料白边”。PLATA 的原生 RAW 管线让你在源头切入线性光域，把影像轮廓完全交还给银盐乳剂与颗粒。")
                .font(.system(size: 12))
                .foregroundStyle(PlataColors.engravedLabel.opacity(0.90))
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                pipelineDiagramRow(
                    badge: "手机默认",
                    badgeColor: PlataColors.dimEngraving,
                    steps: ["CMOS", "多帧强锐化", "局部提亮", "数码白边"]
                )
                pipelineDiagramRow(
                    badge: "PLATA RAW",
                    badgeColor: PlataColors.crimsonReadout,
                    steps: ["CMOS 线性光", "81-λ 光谱", "H&D 银盐曲线", "有机颗粒"]
                )
            }
            .padding(10)
            .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(14)
        .background(PlataColors.recessedWell, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 0.9)
        )
    }

    private func pipelineDiagramRow(badge: String, badgeColor: Color, steps: [String]) -> some View {
        HStack(spacing: 4) {
            Text(badge)
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(badgeColor)
                .frame(width: 62, alignment: .leading)
            ForEach(Array(steps.enumerated()), id: \.offset) { idx, step in
                if idx > 0 {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(PlataColors.dimEngraving)
                }
                Text(step)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(idx == steps.count - 1 ? badgeColor : PlataColors.satinSilverLight)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 0)
        }
    }

    private func modeCard(_ spec: ModeSpec) -> some View {
        let isSelected = opticalPrefs.captureSourceMode == spec.mode
        return Button {
            opticalPrefs.captureSourceMode = spec.mode
            HapticEngine.shared.switchSnap()
            SoundEngine.shared.playSwitchSnap()
            LaunchDiagnosticsLogger.shared.log(category: "Settings", "Selected RAW pipeline from guide: \(spec.mode.rawValue)")
            onModeChanged?()
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .center) {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(isSelected ? PlataColors.crimsonAccent : Color.white.opacity(0.18))
                            .frame(width: 8, height: 8)
                            .shadow(color: isSelected ? PlataColors.crimsonAccent.opacity(0.85) : .clear, radius: 4)
                        Text(spec.title)
                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                    Spacer()
                    Text(isSelected ? l10n.tr("已启用") : spec.tag)
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0) : PlataColors.dimEngraving)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            isSelected ? PlataColors.crimsonAccent.opacity(0.28) : Color.white.opacity(0.06),
                            in: Capsule()
                        )
                }

                Text(spec.detail)
                    .font(.system(size: 12))
                    .foregroundStyle(PlataColors.engravedLabel.opacity(0.84))
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)

                // 3-Metric Telemetry Row
                HStack(spacing: 6) {
                    metricChip(label: "边缘质感", value: spec.sharpnessLabel)
                    metricChip(label: "弱光表现", value: spec.lowLightLabel)
                    metricChip(label: "快门速度", value: spec.speedLabel)
                }

                Text("适用场景：\(spec.bestFor)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0).opacity(0.88))
            }
            .padding(14)
            .background(
                isSelected ? Color(white: 0.12) : PlataColors.recessedWell,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isSelected
                            ? Color(red: 245.0 / 255.0, green: 232.0 / 255.0, blue: 196.0 / 255.0).opacity(0.75)
                            : Color.white.opacity(0.11),
                        lineWidth: isSelected ? 1.3 : 0.8
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(spec.title)，\(isSelected ? "当前已选中" : "点按切换")")
    }

    private func metricChip(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9))
                .foregroundStyle(PlataColors.dimEngraving)
            Text(value)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(PlataColors.satinSilverLight)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.black.opacity(0.38), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var decisionCheatSheet: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("QUICK GUIDE · 一句话选型建议")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(PlataColors.dimEngraving)
            Text("• 不想折腾、白天黑夜通吃 → 选 AUTO RAW（默认）\n• 追求最纯粹无修饰的胶片颗粒 → 选 BAYER RAW\n• Pro 机型拍大光比逆光/夜景 → 选 ProRAW\n• 追求最省空间与极速连拍 → 选 STANDARD")
                .font(.system(size: 11.5))
                .foregroundStyle(PlataColors.satinSilverMid)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cncRecessedWell(cornerRadius: 11)
    }
}
